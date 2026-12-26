defmodule Dispensa.CulinaryFormsTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Culinary.Forms, Packs}

  defp food(name, ingredients, attrs) do
    Map.merge(
      %{
        "name" => name,
        "ingredients" => ingredients,
        "archive" => true,
        "unit" => "g",
        "kcal" => 350,
        "protein" => 2,
        "carbs" => 80,
        "fat" => 2
      },
      Map.new(attrs)
    )
  end

  defp classify(food) do
    name = food["name"] |> String.downcase() |> String.replace(~r/[_’'–-]/u, " ")

    Forms.classify(
      food,
      name,
      String.downcase(food["ingredients"]),
      MapSet.new(food["off_categories"] || [])
    )
  end

  test "the entire panel and preparation state matter even for identical ingredient names" do
    assert [dry_grain: _] = classify(food("Cereali", "100% Organic Hulled Millet", []))
    assert [bran: _] = classify(food("Bio-Haferkleie", "Haferkleie", []))
    assert [] = classify(food("Cereali", "Organic hulled millet, zucchero", []))
    assert [] = classify(food("Fiocchi di miglio", "Miglio decorticato", []))
    assert [] = classify(food("Miglio precotto", "Miglio decorticato", %{"kcal" => 89}))
    assert [] = classify(food("Dolce", "Haferkleie, farina, zucchero", []))
  end

  test "identifies soft dried fruit in French while preserving the edible package" do
    f =
      food(
        "Mélange fruits moelleux",
        "abricots secs entiers dénoyautés réhydratés, dattes sèches réhydratées, sorbate de potassium",
        %{"kcal" => 200.0, "pack" => 200}
      )

    assert classify(f) == [dried_fruit: "frutta essiccata reidratata"]
    assert Forms.prepare(f, :dried_fruit) == f
    assert classify(Map.put(f, "ingredients", f["ingredients"] <> ", sirop de sucre")) == []

    assert classify(Map.put(f, "ingredients", f["ingredients"] <> ", jus de pomme")) == []
    assert classify(Map.put(f, "kcal", 60)) == []
  end

  test "an oil remains measured in grams even when the seller gives a volume" do
    f =
      food("Olio di mais 110 cl", "Olio di semi di mais, vitamine E, B6", %{
        "kcal" => 900.0,
        "carbs" => 0.0,
        "protein" => 0.0,
        "fat" => 100.0
      })

    assert classify(f) == [oil: "olio"]
    assert Forms.prepare(f, :oil)["unit"] == "g"
    refute Map.has_key?(Forms.prepare(f, :oil), "pack")
    assert classify(Map.put(f, "ingredients", "Olio di semi di mais, aroma di tartufo")) == []
    assert classify(Map.put(f, "unit", "ml")) == []
  end

  test "uses an independently documented weight of one candy when package size is unknown" do
    f =
      food(
        "Caramella morbida alla fragola",
        "sciroppo di glucosio, zucchero, succo di fragola, farina di frumento",
        %{
          "serving_g" => 4,
          "nutrition_note" => "Foto dell'etichetta: 4 g per caramella.",
          "pack" => nil
        }
      )

    assert classify(f) == [candy: "caramelle"]
    prepared = Forms.prepare(f, :candy)
    assert prepared["whole_pieces"]
    assert Packs.piece(prepared) == 4
    assert Packs.amount(3, "piece", prepared) == 12
    refute prepared["pack"]

    refute Forms.prepare(Map.put(f, "nutrition_note", "5 g per caramella"), :candy)[
             "whole_pieces"
           ]

    assert classify(Map.put(f, "ingredients", f["ingredients"] <> ", gomma base")) == []

    assert Packs.piece(%{
             "pack" => 160,
             "piece_count" => 20,
             "serving_g" => 16,
             "whole_pieces" => true
           }) == 8
  end

  test "recognises balsamic confectionery from its panel and commercial form" do
    f =
      food(
        "Mentolo ed eucalipto",
        "Zucchero, sciroppo di glucosio, mentolo, olio essenziale di eucalyptus",
        %{"kcal" => 388, "carbs" => 95}
      )

    assert classify(f) == [candy: "caramelle"]
    assert classify(Map.put(f, "name", "Integratore mentolo")) == []
  end

  test "distinguishes a spreadable cocoa and pulse cream from a dry mix" do
    f =
      food(
        "Protein Cream con legumi e cacao",
        "miscela di farine di legumi, concentrato proteico da pisello, olio di girasole, cacao, trealosio",
        %{"kcal" => 436, "protein" => 22, "carbs" => 33, "fat" => 20}
      )

    assert classify(f) == [sweet_spread: "crema dolce al cacao e legumi"]
    assert classify(Map.put(f, "name", "Preparato per crema proteica")) == []
  end

  test "keeps the conservative default unit for a named plant beverage" do
    f =
      food("Barista alla mandorla", "acqua, mandorle, zucchero", %{
        "off_categories" => ["en:milk-substitutes"],
        "kcal" => 26,
        "protein" => 0.7,
        "carbs" => 2.6,
        "fat" => 1.4
      })

    assert classify(f) == [drink: "mandorla"]
    assert Forms.prepare(f, :drink)["unit"] == "g"
    assert classify(Map.put(f, "ingredients", "")) == []
    assert classify(Map.put(f, "name", "Concentrato barista alla mandorla")) == []
  end

  test "distinguishes a ready corn snack from a frozen or raw product" do
    f =
      food(
        "Mais Snack Pomodoro & Basilico",
        "Mais* 75%, Oli vegetali (girasole), pomodoro, sale",
        %{"kcal" => 461, "protein" => 6.4, "fat" => 16.3, "carbs" => 71.1}
      )

    assert classify(f) == [crackers: "snack di mais"]
    assert classify(Map.put(f, "name", "Mais Snack surgelato")) == []
  end

  test "a preserve rich in oil is classified in a small dose as the sold mixture" do
    f =
      food(
        "Legumi e ortaggi in olio",
        "Ortaggi e funghi in proporzione variabile 60,7% (borlotti, olive, funghi), olio di semi di girasole, sale",
        %{"kcal" => 374, "fat" => 37, "protein" => 3.1, "carbs" => 5.2}
      )

    assert classify(f) == [savory_spread: "legumi e ortaggi sott’olio"]

    prepared =
      f
      |> Map.put("roles", [["savory_spread", "legumi e ortaggi sott’olio"]])
      |> Forms.prepare(:savory_spread)

    assert prepared["weight_basis"] == "as_sold"
    assert classify(Map.put(f, "weight_basis", "drained")) == []
    assert classify(Map.put(f, "fat", 25)) == []
  end

  test "a frozen deep-fry-only potato cannot enter the oven technique on its form alone" do
    f =
      food("Fiammifero professional surgelate", "Patate, olio di semi di girasole 4,6%", %{
        "kcal" => 145,
        "protein" => 2.6,
        "carbs" => 22,
        "fat" => 4.6
      })

    assert classify(f) == []
  end
end
