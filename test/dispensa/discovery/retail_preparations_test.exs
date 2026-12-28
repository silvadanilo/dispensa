defmodule Dispensa.Discovery.RetailPreparationsTest do
  use ExUnit.Case, async: true

  alias Dispensa.Discovery.{PublicProduct, Retail}
  alias Dispensa.DynamicRecipes.Preparations
  alias Dispensa.{MenuEvidence, Packs, Portions}

  defp assess(name, ingredients, fields \\ %{}) do
    row =
      %{
        "dataset" => "shop",
        "store" => "Tigros",
        "external_id" => "test",
        "source" => "https://example.org/item",
        "name" => name,
        "ingredients" => ingredients,
        "unit" => "g",
        "unit_inferred" => true,
        "estimated" => true,
        "kcal" => 370,
        "protein" => 10,
        "carbs" => 60,
        "fat" => 10
      }
      |> Map.merge(fields)
      |> Retail.normalize()

    Retail.classify(row, PublicProduct.assess_retail(row))
  end

  test "flatbreads can report rounded individual weights and a precise total" do
    bread = "Farina di grano, acqua, olio, sale, lievito, emulsionante: E471"
    classify = fn size -> assess("Focacce all'olio", bread, %{"quantity" => size}) end

    assert %{stage: :classified, attempted: [:flatbread], food: food} =
             classify.("200 g (6 × 33,3 g)")

    assert food["pack"] == 200 and food["piece_count"] == 6
    assert Packs.piece(food) == 200 / 6
    assert Portions.base(:flatbread, food, 90) == 100
    assert is_nil(classify.("200 g (6 × 34,1 g)").food["pack"])
    refute assess("Focacce all'olio", bread <> ", latte").stage == :classified
  end

  test "dry noodle and pasta soups have dedicated preparations including their own seasoning" do
    noodles = "Noodles istantanei 90% (farina di grano, olio, sale), brodo 10% (sale, carote)"
    name = "Noodles gusto verdure"

    assert %{stage: :classified, attempted: [:noodle_soup], food: food} =
             assess(name, noodles, %{"pack" => 65})

    assert Portions.base(:noodle_soup, food, 70) == 65

    for mod <- [
          %{"nutrition_issue" => "prepared_basis"},
          %{"personal" => true},
          %{"kcal" => 130, "carbs" => 25, "protein" => 3, "fat" => 2}
        ] do
      refute assess(name, noodles, mod).stage == :classified
    end

    refute assess("Yakisoba noodles", noodles <> ", salsa").stage == :classified
    refute assess(name, noodles <> ", pollo").stage == :classified

    assert %{stage: :classified, attempted: [:pasta_soup]} =
             assess("Minestrina alle verdure", "Pasta (semola di grano), sedano, sale, cipolla")

    for role <- [:noodle_soup, :pasta_soup] do
      recipe = Enum.find(Preparations.all(), &Keyword.has_key?(&1.roles, role))
      assert recipe.roles[role] > 0
      refute Enum.any?([:stock_cube, :broth, :salt], &Keyword.has_key?(recipe.roles, &1))
      assert elem(recipe.directions, 1) |> Enum.join(" ") =~ "acqua"
    end

    assert Enum.all?([:fresh_vegetable, :cook_veg], fn role ->
             Enum.any?(Preparations.all(), &Keyword.has_key?(&1.roles, role))
           end)
  end

  test "seasoned seed mixes are toppings, plain isotonic drinks are served by weight" do
    assert %{stage: :classified, attempted: [:savory_seeds]} =
             assess(
               "Mix di semi per insalate",
               "Semi di zucca sgusciati, mandorle, pomodori secchi, sale"
             )

    panel = "Acqua, zucchero, maltodestrine, sali minerali, aroma naturale"
    nutrition = %{"kcal" => 24, "protein" => 0, "carbs" => 6, "fat" => 0}
    name = "Bevanda isotonica al limone"

    assert %{stage: :classified, attempted: [:beverage], food: %{"unit" => "g"}} =
             assess(name, panel, nutrition)

    refute assess(name, panel <> ", caffeina", nutrition).stage == :classified
    refute assess(name <> " in polvere", panel, nutrition).stage == :classified
  end

  test "a sweet coating or a cocoa drink powder cannot act as a plain ingredient" do
    for {role, name} <- [nuts: "confetti alla mandorla", cocoa: "preparato per bevanda al cacao"] do
      assert MenuEvidence.refine(
               [{role, name}],
               %{"public_label" => true},
               name,
               "zucchero",
               MapSet.new()
             ) == []
    end
  end
end
