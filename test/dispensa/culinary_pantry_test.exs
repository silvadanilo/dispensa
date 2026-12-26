defmodule Dispensa.CulinaryPantryTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, FoodProfile, Kitchen, MenuForms, Portions, Stock}
  alias Dispensa.Culinary.{Drinks, Pantry}
  alias Dispensa.Discovery.ArchiveRecovery
  alias Dispensa.DynamicRecipes.Remainders

  test "saffron powder is neither seasoned rice nor an ordinary gram of spice" do
    f = %{"archive" => true, "unit" => "g", "kcal" => 310}
    tags = MapSet.new(["en:powdered-saffron"])
    assert [saffron: _] = Pantry.classify(f, "zafferano bio", "zafferano", tags)
    assert [] = Pantry.classify(f, "zafferano", "riso, zafferano", tags)
    assert [] = Pantry.classify(f, "zafferano in pistilli", "zafferano", MapSet.new())
    id = "off-8005500120458"
    food = Kitchen.catalog("catalog")[id]
    assert %{eligible: true, role: :saffron} = info = Bands.info(food)
    assert FoodProfile.describe(food, info).portion == 0.1
    assert Dispensa.Invention.Checks.portion(food) == %{massimo: 0.1}
    assert DispensaWeb.Display.serving(food, info, 0.1) =~ "0,1 g"
    refute Portions.whole_pack(food)

    recipe =
      Portions.link_products(%{"template" => "riso-zafferano", "items" => %{id => 0.1}}, [
        %{role: :saffron, id: id}
      ])

    for ratio <- [{0.62, 0.05}, {1.8, 0.04}, nil] do
      assert [%{^id => 0.1}] = Portions.options(recipe, %{id => food}, ratio, %{id => 0.1})
      assert [] = Portions.options(recipe, %{id => food}, ratio, %{id => 0.09})
    end

    stock = Stock.reserve(Stock.new(%{id => 0.52}), %{id => 0.1}, 0, %{})
    assert stock.left[id] == 0.42
    assert Stock.packs(0.5, 0.52) == 1
    assert Stock.packs(0.6, 0.52) == 2
  end

  test "frozen potatoes alone do not establish oven instructions" do
    tags = MapSet.new(["en:frozen-potatoes"])

    for n <- ["fiammifero surgelate", "patate solo in padella", "surgelate"] do
      assert [] = Dispensa.Culinary.Savoury.frozen(n, "patate, olio", 150, tags)
    end

    assert [oven_potatoes: _] =
             Dispensa.Culinary.Savoury.frozen("patate da forno", "patate, olio", 150, tags)
  end

  test "noodles distinguish plain dry, hydrated and seasoned instant preparations" do
    dry = %{"archive" => true, "unit" => "g", "kcal" => 350, "fat" => 1, "carbs" => 71}
    tags = MapSet.new(["en:noodles"])

    assert [dry_noodles: _] =
             Pantry.classify(dry, "soba", "farina di grano, grano saraceno", tags)

    assert [] = Pantry.classify(dry, "soba", "farina di grano, olio, aromi", tags)

    assert [udon: _] =
             Pantry.classify(
               %{dry | "kcal" => 145},
               "ramen noodles",
               "acqua, farina di frumento, sale",
               tags
             )
  end

  test "edamame with pods keep sale pack separate from edible quantity" do
    food = Kitchen.catalog("catalog")["cf-8053369400419"]
    assert %{eligible: true, role: :cooked_edamame} = info = Bands.info(food)
    assert food["sale_pack"] == 170
    assert food["pack"] == nil
    assert food["estimated"]
    assert FoodProfile.describe(food, info).basis == "parte edibile"
    assert MenuForms.apply_to(food) == food
    assert %{stage: :personal} = MenuForms.decision(%{food | "id" => "my-edamame"})
  end

  test "weighed drinks need corroboration and cannot combine with volumes" do
    f = %{"archive" => true, "unit" => "g", "unit_inferred" => true, "kcal" => 47, "fat" => 0.5}
    assert [drink: "soia"] = Drinks.classify(f, "soia", "acqua, soia 8%, sale", MapSet.new())
    assert [] = Drinks.classify(f, "soia", "acqua, soia, fermenti", MapSet.new())
    assert [] = Drinks.classify(f, "soia", "acqua, soia", MapSet.new(["en:dietary-supplements"]))

    item = fn id, unit ->
      {%{"id" => id, "unit" => unit, "ingredients" => "acqua, soia"}, "soia"}
    end

    c = %{use_food: "a", stock: %{"a" => 80, "b" => 80}, ratings: %{}, expiries: %{}}
    assert [] = Remainders.choices({[], [item.("a", "g"), item.("b", "ml")]}, :drink, 140, c)

    assert [{%{second: "b"}, "soia"}] =
             Remainders.choices({[], [item.("a", "g"), item.("b", "g")]}, :drink, 140, c)
  end

  test "animal ingredients in other languages and OCR do not become candy or protein bars" do
    for animal <- ["υδρόλυμα κολλαγόνου", "αποβουτυρωμένο γάλα σε σκόνη"] do
      assert ArchiveRecovery.animal?("zucchero, " <> animal)
      refute ArchiveRecovery.animal?("zucchero, E471, aromi. Può contenere " <> animal)
    end

    foods = Kitchen.catalog("catalog")
    refute ArchiveRecovery.animal?("κακάο. Μπορεί να περιέχει γάλα σε σκόνη")
    refute Map.has_key?(foods, "off-4056489884880")
    candy = foods["off-8710800119094"]
    refute Bands.info(candy).eligible
    assert :vegan in MenuForms.barriers(candy)

    refute :vegan in MenuForms.barriers(%{
             candy
             | "ingredients" => "Zucchero. Può contenere geiatina alimentare"
           })

    assert %{eligible: true, role: :cereal} = Bands.info(foods["off-8414472104142"])
  end

  test "rich and lean ready salads have different servings" do
    for {id, grams} <- [{"cf-8006862008644", 130}, {"off-8009320042518", 75}] do
      food = Kitchen.catalog("catalog")[id]
      assert %{eligible: true, role: :dressed_salad} = info = Bands.info(food)
      assert FoodProfile.describe(food, info).portion == grams
      assert Portions.base(info.role, food, 130) == grams
    end
  end
end
