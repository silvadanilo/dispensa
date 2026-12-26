defmodule Dispensa.CulinaryBakeryTest do
  use ExUnit.Case, async: true
  alias Dispensa.Culinary.Bakery

  defp classify(name, panel, tags, attrs \\ %{}) do
    food =
      Map.merge(
        %{
          "archive" => true,
          "unit" => "g",
          "kcal" => 400,
          "protein" => 8,
          "carbs" => 70,
          "fat" => 8,
          "sugars" => 12,
          "ingredients" => panel,
          "name" => name
        },
        attrs
      )

    Bakery.classify(food, String.downcase(name), String.downcase(panel), MapSet.new(tags))
  end

  test "specific rusk and breadstick categories recover a neutral commercial name" do
    panel = "Farina di frumento, lievito naturale, olio di semi di girasole, sale"
    assert classify("Marca", panel, ["en:rusks"]) == [rusks: "fette biscottate"]
    assert classify("Marca", panel, ["en:breadsticks"]) == [crackers: "grissini"]
    assert classify("Marca", panel, ["en:breads"]) == []
    assert classify("Impasto per fette", panel, ["en:rusks"]) == []
  end

  test "recognises extruded legume crispbreads and savoury puffs" do
    assert classify("Fette di ceci", "Lenticchie 60%, piselli 28%, farina di riso", [
             "en:extruded-crispbreads"
           ]) ==
             [crackers: "sfoglie croccanti"]

    assert classify("Paff al pomodoro", "Farina di mais, olio di girasole, carota, pomodoro", [
             "en:snacks"
           ]) ==
             [crackers: "snack soffiato"]

    assert classify("Preparato Paff", "Farina di mais, olio di girasole, pomodoro", ["en:snacks"]) ==
             []
  end

  test "interprets a cereal bar using both category and ingredient panel" do
    assert classify("Mix", "Semi di girasole, arachidi, cereale croccante, sciroppo", ["en:bars"]) ==
             [bar: "barretta di cereali e frutta"]

    assert classify("Mix", "Semi di girasole, arachidi, cereale croccante, sciroppo", []) == []

    assert classify(
             "Square",
             "Farina di farro, sciroppo di riso, succo di uva, sale",
             ["en:bars"],
             %{"sugars" => 1.1}
           ) == []

    assert classify("Mix", "Semi di girasole, arachidi, cereale croccante, sciroppo", [
             "en:bars",
             "en:dietary-supplements"
           ]) == []
  end

  test "identifies ready chocolate pieces without treating pure cocoa butter as chocolate" do
    nutrition = %{"kcal" => 560, "fat" => 35, "carbs" => 50}

    assert classify(
             "Cioccolato extra",
             "Zucchero, pasta di cacao, burro di cacao",
             ["en:dark-chocolates"],
             nutrition
           ) ==
             [chocolate: "cioccolato"]

    assert classify(
             "Cioccolato extra",
             "Zucchero, pasta di cacao, burro di cacao, liquore",
             ["en:dark-chocolates"],
             nutrition
           ) == []

    assert classify("Wafers", "Cocoa butter", ["en:chocolates"], nutrition) == []
  end

  test "accepts a ready chilled dessert with specific category, but not a baking mix" do
    nutrition = %{"kcal" => 145, "carbs" => 28, "fat" => 3}
    panel = "Agua, arroz, cacao, gelificante carragenato"

    assert classify("Postre de arroz cacao", panel, ["en:non-dairy-desserts"], nutrition) ==
             [plant_dessert: "dessert vegetale"]

    assert classify(
             "Preparato dessert",
             panel,
             ["en:non-dairy-desserts", "en:dessert-mixes"],
             nutrition
           ) == []
  end

  test "a sweet coating or gift package must agree with the candy panel" do
    assert classify(
             "Borsetta",
             "Zucchero, sciroppo di glucosio, polpa di frutta, gelificante: pectine",
             [],
             %{"kcal" => 365, "carbs" => 90, "protein" => 0.1, "fat" => 0.1}
           ) == [candy: "caramelle"]

    assert classify("Jelly beans", "Zucchero, amido di mais, gelatina", [], %{
             "kcal" => 365,
             "carbs" => 90,
             "protein" => 0.1,
             "fat" => 0.1
           }) == []

    assert classify("Jelly beans", "Zucchero, sciroppo di glucosio, amido, aromi", [], %{
             "kcal" => 365,
             "carbs" => 90,
             "protein" => 0.1,
             "fat" => 0.1
           }) == [candy: "caramelle"]
  end

  test "surface ethanol packaging treatment is compatible with a ready bread" do
    attrs = %{"kcal" => 250, "fat" => 3, "carbs" => 47}

    panel =
      "Pane di tipo O, farina di grano tenero, acqua, lievito, olio, sale. Trattato con alcool etilico."

    assert classify("American sandwich integrale", panel, [], attrs) == [
             bread: "pane da sandwich"
           ]

    assert classify("American sandwich integrale", panel <> " Liquore.", [], attrs) == []
  end

  test "bran sticks are breakfast cereal without relying on a logo" do
    assert classify("Bran sticks", "Crusca di frumento, zucchero, farina, malto", [], %{
             "kcal" => 328,
             "fat" => 5,
             "carbs" => 41
           }) == [cereal: "cereali alla crusca"]

    assert classify("Crusca di frumento", "Crusca di frumento, zucchero", [], %{
             "kcal" => 328,
             "fat" => 5,
             "carbs" => 41
           }) == []
  end

  test "multilingual ready cereal wafers and rolls need matching ingredients" do
    attrs = %{"kcal" => 362, "fat" => 3, "carbs" => 69}

    assert classify("Roggenwaffel", "Segale integrale 99%, sale marino", [], attrs) == [
             cakes: "gallette di cereali"
           ]

    assert classify("Roggenwaffel", "Farina di grano, zucchero", [], attrs) == []
    attrs = %{"kcal" => 306, "fat" => 6, "carbs" => 51}

    assert classify("Hot Dog weizenbrötchen", "Weizenmehl, Zucker, Hefe, Salz", [], attrs) == [
             bread: "panino morbido"
           ]

    assert classify("Hot Dog weizenbrötchen", "Proteine di piselli, acqua, sale", [], attrs) == []
  end

  test "a candy denomination in ingredients establishes the format without a clear name" do
    attrs = %{"kcal" => 359, "carbs" => 83, "protein" => 2, "fat" => 1.5}

    panel =
      "Caramelle morbide assortite alla frutta, Ingredienti: zucchero, sciroppo di glucosio, farina di frumento"

    assert classify("Marca", panel, [], attrs) == [candy: "caramelle"]
    assert classify("Marca", panel <> ", geiatina alimentare", [], attrs) == []
  end

  test "distinguishes baked sweets from uncooked pastry" do
    panel = "Farina di frumento, olio di girasole, zucchero"
    assert classify("Palmine", panel, ["en:confectioneries"]) == [cookies: "ventagli di sfoglia"]
    assert classify("Palmine", panel, ["en:confectioneries", "en:raw-doughs"]) == []
  end
end
