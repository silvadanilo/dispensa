defmodule Dispensa.Discovery.RetailOilTest do
  use ExUnit.Case, async: true

  alias Dispensa.Discovery.RetailOil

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
end
