defmodule Dispensa.Discovery.RetailGenericTest do
  use ExUnit.Case, async: true

  alias Dispensa.Culinary.Label
  alias Dispensa.Discovery.{PublicProduct, Retail, RetailReference, RetailStaples}
  alias Dispensa.GenericNutrition

  defp row(name, attrs) do
    Map.merge(
      %{
        "name" => name,
        "unit" => "g",
        "unit_inferred" => true,
        "nutrition_issue" => "missing_table",
        "pack" => 250,
        "ingredients" => "",
        "source" => "https://example.org/prodotto",
        "nutrition_source" => "https://example.org/prodotto",
        "dataset" => "eurospin",
        "store" => "Eurospin",
        "external_id" => "sample"
      },
      attrs
    )
  end

  defp estimate(row), do: RetailStaples.estimate(row, %{})

  test "a fresh retail item with no panel or GTIN survives classification and reload" do
    raw = row("Germogli di soia", %{"description" => "GERMOGLI DI SOIA 250g"})
    estimated = estimate(raw)
    assert estimated["retail_reference"] == "simple"
    assert estimated["generic_nutrition_fields"] == ~w(kcal protein carbs fat fiber)
    assert estimated["nutrition_source"] == estimated["generic_nutrition_source"]
    assert estimated["nutrition_source"] != raw["source"]
    assert estimated["unit_inferred"] and estimated["estimated"]
    assert estimated["weight_basis"] == "edible"
    assert estimated["sale_pack"] == 250 and is_nil(estimated["pack"])
    assert estimate(estimated) == estimated

    decision = Retail.classify(estimated, PublicProduct.assess_retail(estimated))
    assert decision.stage == :classified
    food = decision.food |> Jason.encode!() |> Jason.decode!()
    assert Label.staple(food) == [fresh_vegetable: "germogli"]
    assert estimate(food) == food
    assert RetailReference.as_sold(food)["pack"] == 250
    assert is_nil(RetailReference.as_sold(food)["kcal"])

    for {field, value} <- [
          {"unit", "ml"},
          {"nutrition_basis", "100ml"},
          {"weight_basis", "drained"},
          {"pack", 250},
          {"kcal", 56},
          {"generic_nutrition_fields", ~w(kcal carbs fat fiber)},
          {"generic_nutrition_source", "alterata"},
          {"nutrition_source", "alterata"},
          {"retail_category", "Gelati"},
          {"ingredients", "Germogli di soia, latte"},
          {"sales_name", "Germogli di soia cotti"},
          {"personal", true}
        ] do
      assert Label.staple(Map.put(food, field, value)) == [], field
    end
  end

  test "a partial label retains its source and declared zero, only absent fields are estimated" do
    raw =
      row("Catalogna", %{
        "nutrition_issue" => "missing_macros",
        "unit_inferred" => false,
        "nutrition_basis" => "100g",
        "kcal" => 24,
        "fat" => 0,
        "salt" => 0
      })

    estimated = estimate(raw)
    assert estimated["generic_nutrition_fields"] == ~w(protein carbs fiber)
    assert estimated["nutrition_source"] == raw["nutrition_source"]
    assert estimated["generic_nutrition_source"] =~ "169992"
    assert estimated["kcal"] == 24 and estimated["fat"] == 0 and estimated["salt"] == 0
    assert estimated["protein"] == 1.7
    assert estimate(estimated) == estimated
    sold = RetailReference.as_sold(estimated)
    assert sold["kcal"] == 24 and sold["fat"] == 0 and is_nil(sold["protein"])

    food = Map.put(estimated, "public_label", true)
    assert Label.staple(food) == [fresh_vegetable: "cicoria"]
    assert Label.staple(Map.put(food, "kcal", 250)) == []

    for fields <- [
          %{"unit_inferred" => true},
          %{"nutrition_basis" => "100ml"},
          %{"nutrition_issue" => "missing_table"},
          %{"macro_upper_bounds" => %{"protein" => 0.5}},
          %{"kcal" => 250},
          %{"sugars" => 10},
          %{"saturated" => 0.5},
          %{"protein" => 1.7, "carbs" => 0.7}
        ] do
      item = Map.merge(raw, fields)
      assert estimate(item) == item, inspect(fields)
    end
  end

  test "traces are kept verbatim while a mixture or a declared animal allergen stops estimation" do
    panel = "Noci sgusciate. Può contenere tracce di latte e uova."
    raw = row("Noci sgusciate", %{"ingredients" => panel, "allergens" => "Tracce di latte"})
    assert %{"retail_reference" => "simple", "ingredients" => ^panel} = estimate(raw)

    for attrs <- [
          %{"ingredients" => "Noci, miele"},
          %{"ingredients" => "Noci, zucchero"},
          %{"ingredients_n" => 2},
          %{"allergens" => "Contiene latte"}
        ] do
      item = Map.merge(raw, attrs)
      assert estimate(item) == item
    end
  end

  test "a simple name never overrules restrictions, a conflicting aisle, or cooking" do
    for attrs <- [
          %{"personal" => true},
          %{"id" => "my-abc"},
          %{"manual_only" => true},
          %{"receipt_confirmation" => true},
          %{"vegan" => false},
          %{"verdict" => "review"},
          %{"retail_hold" => true},
          %{"ingredients_checked" => false},
          %{"drained_g" => 100},
          %{"nutrition_issue" => "prepared_basis"},
          %{"nutrition_basis" => "100ml"},
          %{"omega3" => 0},
          %{"category" => "Gelati / Gusti alla frutta"},
          %{"retail_category" => "Pasta ripiena"},
          %{"storage" => "frozen"},
          %{"description" => "Verdure già cotte al vapore"},
          %{"category" => "Verdura cotta"},
          %{"sales_name" => "Catalogna lessata"}
        ] do
      item = row("Catalogna", attrs)
      assert GenericNutrition.for_retail(item) == item, inspect(attrs)
      assert estimate(item) == item, inspect(attrs)
    end
  end

  test "dry beans retain the dry sale weight and are not interchangeable with cooked beans" do
    dry = row("Fagioli borlotti", %{"category" => "Legumi secchi", "weight_basis" => "net"})
    estimated = estimate(dry)
    assert estimated["retail_reference"] == "simple"
    assert estimated["pack"] == 250 and estimated["weight_basis"] == "net"
    assert estimated["kcal"] == 305
    assert Label.staple(Map.put(estimated, "public_label", true)) == [dry_beans: "fagioli secchi"]

    for attrs <- [
          %{"category" => "Legumi cotti"},
          %{"sales_name" => "Fagioli borlotti al vapore"},
          %{"description" => "Fagioli in salamoia"}
        ] do
      item = Map.merge(dry, attrs)
      assert estimate(item) == item
    end
  end
end
