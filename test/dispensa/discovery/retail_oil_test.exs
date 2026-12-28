defmodule Dispensa.Discovery.RetailOilTest do
  use ExUnit.Case, async: true

  alias Dispensa.Discovery.{PublicProduct, Retail, RetailOil, RetailReference, Screen}

  @mechanical "Olio d'oliva di categoria superiore ottenuto direttamente dalle olive e unicamente mediante procedimenti meccanici"
  @refined "Olio di oliva composto di oli di oliva raffinati e oli di oliva vergini. Olio contenente esclusivamente oli di oliva che hanno subito un processo di raffinazione e oli ottenuti direttamente dalle olive"

  defp oil(fields \\ %{}) do
    Map.merge(
      %{
        "name" => "Olio extravergine di oliva 750 ml",
        "sales_name" => @mechanical,
        "unit" => "ml",
        "nutrition_basis" => "100ml",
        "fat" => 91.6,
        "protein" => 0,
        "carbs" => 0,
        "kcal" => 824
      },
      fields
    )
  end

  test "the pure olive oil role supports measured gram and millilitre bases" do
    assert RetailOil.identify(oil()) == {:oil, "olio di oliva"}

    gram =
      oil(%{
        "name" => "Olio extra vergine di oliva",
        "unit" => "g",
        "fat" => 100,
        "kcal" => 900,
        "nutrition_basis" => "100g"
      })

    assert RetailOil.identify(gram) == {:oil, "olio di oliva"}
    assert {:oil, _} = gram |> Map.delete("nutrition_basis") |> RetailOil.identify()

    refute RetailOil.identify(%{gram | "unit" => "ml", "nutrition_basis" => "100ml"})
    refute RetailOil.identify(oil(%{"unit" => "g", "nutrition_basis" => "100g"}))
  end

  test "a legal description can confirm an abbreviated title and an olive-only blend" do
    for category <- ~w(category retail_category) do
      item =
        oil(%{
          category => "Dispensa / Olio di oliva",
          "name" => "OLIO D'OLIVA LATTA",
          "sales_name" => @refined
        })

      assert {:oil, _} = RetailOil.identify(item)
      refute RetailOil.identify(Map.put(item, category, "Dispensa / Olio di semi"))
    end

    assert {:oil, _} = RetailOil.identify(oil(%{"name" => "Olio EVO 100% Italiano"}))
    refute RetailOil.identify(oil(%{"name" => "Olio EVO", "sales_name" => @refined}))
  end

  test "title, panel and description must agree and describe only olive oil" do
    assert {:oil, _} =
             RetailOil.identify(oil(%{"ingredients" => "Olio di oliva. Può contenere latte"}))

    for field <- ~w(name sales_name ingredients),
        value <- [
          "Olio extra vergine di oliva spray",
          "Olio di oliva con estratto di rosmarino",
          "Olio di oliva e girasole",
          "Olio di sansa di oliva",
          "Olio extravergine di oliva, aromi naturali",
          "Olio di oliva, miele",
          "Olio di oliva 97%, aroma, limone",
          "Tonno in olio di oliva",
          "Condimento a base di olio di oliva"
        ] do
      refute RetailOil.identify(oil(%{field => value})), "#{field}: #{value}"
    end
  end

  test "unknown, estimated, contradictory or incomplete facts do not qualify" do
    for fields <- [
          %{"unit" => nil},
          %{"unit_inferred" => true},
          %{"estimated" => true},
          %{"protein" => nil},
          %{"carbs" => 1},
          %{"salt" => 1},
          %{"saturated" => 94},
          %{"kcal" => 900},
          %{"nutrition_basis" => "100g"},
          %{"nutrition_issue" => "ambiguous"},
          %{"sales_name_conflict" => true},
          %{"ingredients_checked" => false},
          %{"ingredients" => "Vedere etichetta"},
          %{"allergens" => "Contiene uova"}
        ] do
      refute RetailOil.identify(oil(fields)), inspect(fields)
    end
  end

  defp unheaded(fields) do
    Map.merge(
      %{
        "name" => "Olio extra vergine di oliva fruttato",
        "description" =>
          "Olio extravergine di oliva. Miscela di oli di oliva originari dell'Unione Europea",
        "ingredients" => "",
        "quantity" => "1 l",
        "unit" => "g",
        "unit_inferred" => true,
        "estimated" => true,
        "nutrition_note" => "Base di 100 g presunta.",
        "fat" => 91.6,
        "protein" => 0,
        "carbs" => 0,
        "salt" => 0,
        "saturated" => 14.1,
        "kcal" => 824,
        "dataset" => "sample",
        "external_id" => "bottle",
        "store" => "Tigros",
        "source" => "https://example.org/olio"
      },
      fields
    )
  end

  test "the same bottle can have a table per mass or per volume, without converting nutrients" do
    for {attrs, unit, pack} <- [
          {%{}, "ml", 1000},
          {%{"quantity" => "0,75 L", "fat" => 92, "kcal" => 828}, "ml", 750},
          {%{"quantity" => "50 cl", "fat" => 92}, "ml", 500},
          {%{"quantity" => "750ml", "fat" => 99.9, "kcal" => 899}, "g", nil},
          {%{"name" => "Olio di oliva", "description" => @refined, "fat" => 100, "kcal" => 900},
           "g", nil}
        ] do
      input = unheaded(attrs)
      row = Retail.normalize(input)
      assert row == Retail.normalize(row)
      assert row["unit"] == unit and row["pack"] == pack
      assert row["quantity"] == input["quantity"]
      assert row["nutrition_basis"] == "100" <> unit
      assert row["nutrition_note"] =~ "100 #{unit} dedotta"
      assert row["nutrition_note"] =~ "0,915"
      assert row["estimated"] and row["unit_inferred"] and row["oil_basis_inferred"]
      for k <- ~w(kcal protein carbs fat salt saturated), do: assert(row[k] === input[k])
      decision = Retail.classify(row, PublicProduct.assess_retail(row))
      assert decision.stage == :classified
      card = decision.food |> Jason.encode!() |> Jason.decode!()
      assert {:oil, "olio di oliva"} = RetailReference.form(card)
      assert card["unit"] == unit and card["pack"] == pack
      assert Screen.unlisted?(card)
      assert Dispensa.DynamicRecipes.Ingredients.sound_form?(card)
      refute RetailReference.form(Map.put(card, "fat", 95))
      refute RetailReference.form(Map.put(card, "quantity", "1 kg"))
      refute RetailReference.form(Map.put(card, "description", "Condimento al limone"))
    end
  end

  test "an oil label or panel can confirm the title, even without a description" do
    for attrs <- [
          %{"sales_name" => @mechanical},
          %{"ingredients" => "Olio extravergine di oliva. Può contenere tracce di latte"},
          %{"name" => "Olio extravergine d'oliva novello", "sales_name" => "Olio di oliva"}
        ] do
      row = unheaded(attrs) |> Map.delete("description")
      assert %{"oil_basis_inferred" => true} = RetailOil.normalize_basis(row)
    end
  end

  test "a bottle, a flag or a plausible panel cannot stand in for the full evidence" do
    for attrs <- [
          %{"unit" => "ml"},
          %{"unit_inferred" => false},
          %{"estimated" => false},
          %{"nutrition_basis" => "100g"},
          %{"nutrition_issue" => "ambiguous"},
          %{"nutrition_checked" => false},
          %{"nutrition_note" => "Per porzione"},
          %{"generic_nutrition_fields" => ["fat"]},
          %{"pack" => 1000},
          %{"quantity" => nil},
          %{"quantity" => "500 g"},
          %{"quantity" => "2 x 500 ml"},
          %{"quantity" => "1.000 ml"},
          %{"name" => "Olio di oliva LT 3"},
          %{"name" => "Olio di oliva 750 ml"},
          %{"fat" => 94, "kcal" => 846},
          %{"fat" => 100},
          %{"carbs" => 1},
          %{"salt" => 1},
          %{"protein" => nil},
          %{"description" => ""},
          %{"description" => "Miscela di oli vegetali"},
          %{"description" => "Olio di oliva aromatizzato al tartufo"},
          %{"category" => "Oli di semi"},
          %{"sales_name" => "Condimento all'olio d'oliva"},
          %{"ingredients" => "Olio di oliva, burro"},
          %{"allergens" => "Contiene latte"},
          %{"name" => "Olio extravergine di oliva spray"},
          %{"vegan" => false},
          %{"personal" => true},
          %{"receipt_confirmation" => true},
          %{"retail_hold" => true},
          %{"manual_only" => true}
        ] do
      row = unheaded(attrs)
      assert row == RetailOil.normalize_basis(row), inspect(attrs)
      refute RetailOil.identify(Map.put(row, "oil_basis_inferred", true))
    end
  end
end
