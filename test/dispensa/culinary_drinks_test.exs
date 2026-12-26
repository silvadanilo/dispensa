defmodule Dispensa.CulinaryDrinksTest do
  use ExUnit.Case, async: true

  alias Dispensa.Culinary.Drinks

  defp classify(name, text, fields \\ %{}, tags \\ []) do
    food =
      Map.merge(
        %{"archive" => true, "unit" => "ml", "kcal" => 38, "fat" => 0.1, "pack" => 500},
        fields
      )

    Drinks.classify(food, String.downcase(name), String.downcase(text), MapSet.new(tags))
  end

  test "recognizes translated aqueous fruit drinks and tea" do
    assert classify("bevanda frizzante", "eau, jus d'orange, sucre, gaz carbonique") ==
             [beverage: "bibita alla frutta"]

    assert classify("arancia rossa", "Wasser, Orangensaft, Zucker, Kohlensäure") ==
             [beverage: "bibita alla frutta"]

    assert classify("Tè", "Infusion de thé déthéiné (eau, thé), sucre, jus de citron") ==
             [beverage: "tè freddo"]

    assert classify("Pomelo", "Succo di pompelmo bianco da concentrato, vitamina C.") ==
             [fruit_juice: "succo di frutta"]

    assert classify("Original appelsin", "100 % appelsinjuice - fra konsentrat.") ==
             [fruit_juice: "succo di frutta"]
  end

  test "uses category and composition to distinguish plant drinks" do
    assert classify(
             "Orzo bio",
             "Acqua, orzo italiano 15%, olio di semi di girasole, sale marino",
             %{},
             ["en:plant-based-milk-alternatives"]
           ) ==
             [drink: "orzo"]

    assert classify("Bebida de arroz", "Agua, arroz, aceite, sal marina") == [drink: "riso"]

    assert classify("Kokos", "Wasser, Kokosmilch, Reis", %{}, [
             "en:coconut-based-drinks",
             "en:plant-based-creams-for-cooking"
           ]) == []
  end

  test "recognizes condiments and concentrated syrups at their own role" do
    assert classify("Olio", "olio di mais", %{"kcal" => 828, "fat" => 92}) == [
             oil: "olio di mais"
           ]

    assert classify("Seasoning for Sushi Rice", "Acqua, aceto di riso, zucchero, sale", %{
             "kcal" => 166
           }) ==
             [vinegar: "condimento agrodolce"]

    assert classify("Salsa tabasco", "Aceto di alcool, peperoncini rossi piccanti, sale", %{
             "kcal" => 16
           }) ==
             [spice: "peperoncino piccante"]

    assert classify("Sciroppo di mango", "Zucchero, acqua, succo di mango da concentrato", %{
             "kcal" => 347
           }) ==
             [soluble: "concentrato per bibita"]
  end

  test "keeps unsuitable or uncertain unit and preparation out" do
    drink = "Acqua, zucchero, succo di arancia"
    assert classify("Bibita", drink, %{"unit" => "g"}) == []
    assert classify("Bibita", drink, %{"unit_inferred" => true}) == []
    assert classify("Preparato in polvere", drink) == []
    assert classify("Bibita", drink, %{}, ["en:energy-drinks"]) == []
    assert classify("Corona Extra", "Acqua, malto d'orzo, granoturco, luppolo") == []
    assert classify("Kozel Premium Lager", "Acqua, malto d'orzo, luppolo") == []
    assert classify("Succo", "Succo di limone, vitamina C") == []
    assert classify("Gocce dolcificanti", "Acqua, sucralosio, acesulfame K") == []
    assert classify("Bibita", "Acqua, succo di frutta, zucchero, caffeina") == []
  end
end
