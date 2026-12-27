defmodule Dispensa.Discovery.RetailReferenceTest do
  use ExUnit.Case, async: true
  alias Dispensa.Discovery.{PublicProduct, Retail, RetailReference, RetailStaples, Screen}
  alias Dispensa.Culinary.Label

  defp row(name, attrs \\ %{}) do
    Map.merge(
      %{
        "name" => name,
        "unit" => "g",
        "ingredients" => "",
        "pack" => 250,
        "store" => "Tigros",
        "source" => "https://example.org/food",
        "dataset" => "tigros",
        "external_id" => "sample",
        "nutrition_issue" => "missing_table"
      },
      attrs
    )
  end

  defp classified(row) do
    estimated = RetailStaples.estimate(row, %{})
    decision = Retail.classify(estimated, PublicProduct.assess_retail(estimated))
    assert decision.stage == :classified, inspect({row, decision.reasons})
    food = decision.food |> Jason.encode!() |> Jason.decode!()
    assert Label.staple(food) != []
    assert Screen.unlisted?(food)
    assert Dispensa.DynamicRecipes.Ingredients.sound_form?(food)
    food
  end

  test "fresh fruit uses an edible estimate once and keeps the unconverted pack" do
    for {name, ref} <- [
          {"Kiwi verdi", "fr-kiwi"},
          {"Lime", "fr-lime"},
          {"Zucca Delica", "fr-zucca"}
        ] do
      f = classified(row(name))
      assert f["retail_reference"] == ref
      assert f["weight_basis"] == "edible"
      assert f["sale_pack"] == 250 and is_nil(f["pack"])
      assert f["estimated"] and is_nil(f["barcode"])
      assert RetailReference.as_sold(f)["pack"] == 250
      assert is_nil(RetailReference.as_sold(f)["kcal"])
      assert f["ingredients"] == ""

      for {k, v} <- [
            {"name", "Gelato al kiwi"},
            {"weight_basis", "drained"},
            {"sales_name", "Latte"},
            {"ingredients", "Uova"},
            {"personal", true},
            {"fat", 99},
            {"nutrition_source", "invented"}
          ] do
        assert Label.staple(Map.put(f, k, v)) == []
      end
    end
  end

  test "only a missing table allows estimates and a personal item is never promoted" do
    r = row("Kiwi")

    for {key, value} <- [
          {"kcal", 0},
          {"fiber", 0},
          {"protein", 0.3},
          {"nutrition_issue", "ambiguous"},
          {"nutrition_issue", "drained_basis"},
          {"nutrition_issue", "prepared_basis"},
          {"weight_basis", "drained"},
          {"nutrition_basis", "100ml"},
          {"personal", true},
          {"receipt_confirmation", true},
          {"manual_only", true},
          {"id", "my-local"},
          {"ingredients_checked", false},
          {"nutrition_checked", false},
          {"sales_name_conflict", true},
          {"vegan", false},
          {"verdict", "blocked"},
          {"retail_hold", true}
        ] do
      item = Map.put(r, key, value)
      assert RetailStaples.estimate(item, %{}) == item, key
    end

    for attrs <- [%{"allergens" => "Contiene latte"}, %{"ingredients" => "Kiwi, miele"}] do
      item = RetailReference.estimate(Map.merge(r, attrs))
      refute PublicProduct.assess_retail(item).stage == :classified
    end
  end

  test "an espresso serving has its own volume and no assumed yield from dry grams" do
    espresso =
      row("Espresso 10 capsule", %{
        "unit_inferred" => true,
        "pack" => 53,
        "sales_name" => "Miscela di caffè torrefatto e macinato",
        "ingredients" => "Può contenere tracce di latte"
      })

    f = classified(espresso)
    assert f["roles"] == [["coffee", "caffè espresso"]]
    assert f["unit"] == "ml" and is_nil(f["unit_inferred"]) and is_nil(f["pack"])
    assert f["as_sold_nutrition"] == %{"unit" => "g", "pack" => 53}
    assert f["kcal"] == 9 and f["nutrition_source"] =~ "171891"
    assert %{"unit" => "g", "pack" => 53} = RetailReference.as_sold(f)
    assert Label.staple(Map.put(f, "pack", 53)) == []

    for {key, value} <- [
          {"name", "Caffè lungo Nespresso"},
          {"name", "Espresso solubile"},
          {"name", "Cappuccino espresso"},
          {"sales_name", "Caffè tostato macinato con zucchero"},
          {"ingredients", "Caffè, latte"},
          {"sales_name", "Preparato per bevanda con caffè tostato e macinato"},
          {"category", "Gelati"},
          {"storage", "fridge"},
          {"unit", "ml"}
        ] do
      changed = Map.put(espresso, key, value)
      assert RetailReference.estimate(changed) == changed
    end
  end

  test "the type of tea and the filter must be confirmed" do
    tea =
      row("Tè verde 20 filtri", %{"sales_name" => "Tè verde", "ingredients" => "Tè verde sencha"})

    assert %{"roles" => [["infusion", "tè verde"]], "unit" => "ml", "kcal" => 1} = classified(tea)

    for {k, v} <- [
          {"ingredients", "Tè nero"},
          {"name", "Black tea 20 filtri"},
          {"name", "Tè verde freddo"},
          {"name", "Tè verde matcha 20 filtri"},
          {"name", "Tè verde"},
          {"ingredients", "Tè verde e zucchero"}
        ] do
      changed = Map.put(tea, k, v)
      assert RetailReference.estimate(changed) == changed
    end
  end

  test "dry pasta and spices keep their actual pack, role and nutrient source" do
    pasta =
      row("Tortiglioni n°83", %{
        "category" => "Dispensa / Pasta / Pasta",
        "ingredients" => "Semola di grano duro; acqua",
        "sales_name" => "Pasta di semola di grano duro"
      })

    assert %{
             "roles" => [["pasta", _]],
             "kcal" => 350,
             "pack" => 250,
             "nutrition_source" => "pasta"
           } = classified(pasta)

    herb =
      row("Rosmarino foglie", %{
        "category" => "Dispensa / Spezie",
        "sales_name" => "Rosmarino foglie essiccato",
        "pack" => 12
      })

    assert %{"roles" => [["spice", _]], "kcal" => 331, "fiber" => 42.6, "pack" => 12} =
             classified(herb)
  end

  test "a declared pasta table is used verbatim, never substituted by an estimate" do
    pasta =
      row("Tortiglioni n°83", %{
        "category" => "Dispensa / Pasta / Pasta",
        "ingredients" => "Semola di grano duro; acqua",
        "sales_name" => "Pasta di semola di grano duro",
        "nutrition_issue" => nil,
        "kcal" => 359,
        "protein" => 13,
        "carbs" => 71,
        "fat" => 2
      })

    assert RetailReference.estimate(pasta) == pasta
    f = classified(pasta)
    assert f["kcal"] == 359 and f["protein"] == 13 and f["pack"] == 250
    refute f["estimated"]

    assert is_nil(
             RetailReference.declared(
               Map.merge(pasta, %{"kcal" => 40, "carbs" => 8, "protein" => 1, "fat" => 0.5})
             )
           )
  end
end
