defmodule Dispensa.CulinarySavouryTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Culinary.Savoury, FoodProfile, Kitchen, MenuForms}

  test "condiment variants keep the pairing family of the finishing ingredient" do
    for {role, label, family} <- [
          {:vinegar, "condimento agrodolce", "aceto"},
          {:vinegar, "aceto bianco", "aceto"},
          {:capers, "frutti di cappero", "capperi"}
        ] do
      assert Bands.family(role, label) == family
      assert family in Dispensa.Pairings.families()
    end
  end

  test "recognises multiple category encodings but never infers freezing from a cut" do
    for category <- [
          "en:Vegetables - Prepared/Processed (Frozen)",
          "en:vegetables-unprepared-unprocessed-frozen",
          "en:Verdure surgelate"
        ] do
      tags = Savoury.frozen_tags(MapSet.new([category]))
      assert "en:frozen-foods" in tags

      assert [frozen_vegetable: _] =
               Savoury.frozen(
                 "taccole",
                 "fagiolini verdi piatti. può contenere sedano.",
                 26.0,
                 tags
               )

      assert [] =
               Savoury.frozen(
                 "taccole in pastella",
                 "fagiolini verdi piatti, farina",
                 118.0,
                 tags
               )
    end

    refute "en:frozen-foods" in Savoury.frozen_tags(MapSet.new(["en:vegetables"]))
  end

  test "pie dough needs both the form and an ingredient panel" do
    tags = MapSet.new(["en:pie-dough", "en:raw-doughs"])
    assert Savoury.pastry_sheet?("sfoglia ai semi", "farina di frumento, acqua, olio, semi", tags)

    refute Savoury.pastry_sheet?(
             "sfoglia ai semi",
             "farina di frumento, acqua, olio, semi",
             MapSet.new()
           )

    refute Savoury.pastry_sheet?("sfoglia al cacao", "farina, acqua, olio, zucchero", tags)
  end

  test "dry starter with yeast is distinct from flour and nutritional yeast" do
    f = %{"archive" => true, "unit" => "g", "kcal" => 350}

    assert [baking_starter: _] =
             Savoury.classify(
               f,
               "lievito madre",
               "lievito naturale di farina, lievito secco",
               MapSet.new()
             )

    assert [] = Savoury.classify(f, "lievito madre", "farina di frumento", MapSet.new())

    assert [yeast: _] =
             Savoury.classify(
               f,
               "lievito alimentare in scaglie",
               "lievito alimentare",
               MapSet.new()
             )
  end

  test "a cooking requirement cannot be satisfied by plain bread" do
    food = Kitchen.catalog("catalog")["off-8024370061234"]
    assert %{eligible: true, role: :bake_bread} = info = Bands.info(food)
    assert food["requires_cooking"] and food["cooked_in_recipe"]
    assert FoodProfile.describe(food, info).portion > 0
    assert MenuForms.apply_to(food) == food
    assert %{stage: :personal} = MenuForms.decision(%{food | "id" => "my-bread"})
  end

  test "frozen escarole is cooked, while butternut keeps the roasting technique" do
    foods = Kitchen.catalog("catalog")
    assert %{eligible: true, role: :frozen_vegetable} = Bands.info(foods["off-3083681145014"])
    assert %{eligible: true, role: :roasted_squash} = Bands.info(foods["off-3083681141948"])
  end
end
