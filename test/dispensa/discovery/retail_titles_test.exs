defmodule Dispensa.Discovery.RetailTitlesTest do
  use ExUnit.Case, async: true

  alias Dispensa.Discovery.RetailTitles

  defp row(name, ingredients, sale \\ "") do
    %{"name" => name, "ingredients" => ingredients, "sales_name" => sale}
  end

  test "only seasoning advice verified by the composition is separated from the name" do
    for {title, advice, panel} <- [
          {"Zafferano, 3 bustine", ", Ideale per risotto, pesce e paella", "Zafferano"},
          {"Rosmarino in foglie", ". Ideale per carni", "Foglie di rosmarino essiccate"},
          {"Aneto, 8g", ", Ideale per uova e molluschi", "Aneto foglie essiccate"},
          {"Curry", ", Ideale per pollo", "Coriandolo, curcuma, pepe nero, sale"},
          {"Peperoncino", ", Adatto a carni e formaggi", "Peperoncino. Può contenere latte"}
        ] do
      product = row(title <> advice, panel)
      normalized = RetailTitles.normalize(product)
      assert normalized["name"] == title
      assert normalized["source_title"] == product["name"]
      assert normalized["ingredients"] == panel
      refute Map.has_key?(normalized, "source_sales_name")
      assert normalized == RetailTitles.normalize(normalized)
    end
  end

  test "a conflicting or missing panel and warnings are never removed along with advice" do
    name = "Rosmarino, ideale per carne e pesce"

    for product <- [
          row(name, ""),
          row(name, "Pepe"),
          row(name, "Rosmarino, miele"),
          row(name, "Rosmarino, estratto sconosciuto"),
          row(name <> ", non vegano", "Rosmarino"),
          Map.put(row(name, "Rosmarino"), "allergens", "Contiene latte"),
          Map.put(row(name, "Rosmarino"), "ingredients_checked", false)
        ] do
      assert product == RetailTitles.normalize(product)
    end
  end

  test "seasoning uses can occur in both fields without losing their original values" do
    name = "Insaporitore per carne e pesce bio"
    product = row(name, "Sale, rosmarino, aglio, salvia", name)
    result = RetailTitles.normalize(product)
    assert result["name"] == "Insaporitore alle erbe bio"
    assert result["sales_name"] == result["name"]
    assert result["source_title"] == name
    assert result["source_sales_name"] == name
    assert result == RetailTitles.normalize(result)

    citrus =
      row(
        "Insaporitore pesce",
        "Sale, scorza di limone, aglio, timo",
        "Miscela di sale ed erbe aromatiche"
      )

    assert RetailTitles.normalize(citrus)["name"] == "Insaporitore alle erbe e agrumi"
  end

  test "a vegetarian description cannot sanitize the actual composition" do
    sale = "Preparazione alimentare vegetale a base di soia"
    product = row("SALSICCIA", "Proteine di soia, acqua, olio, sale", sale)
    assert RetailTitles.normalize(product)["name"] == "Salsiccia vegetale di soia"

    for conflict <- [
          row("SALSICCIA", "Proteine di soia, uova", sale),
          row("SALSICCIA", "Proteine di soia, acqua"),
          row("SALSICCIA", "Sale, acqua", sale),
          row("Crema S/LATTE", "Nocciole, cacao"),
          row(
            "Torta",
            "Zucchero, gelatina, gelificante (pectine)",
            "Preparato per gelatina per torte"
          )
        ] do
      assert conflict == RetailTitles.normalize(conflict)
    end
  end

  test "abbreviated absence needs a matching label and gelling agents need a plant source" do
    product =
      row("Crema S/LATTE", "Zucchero, nocciole, cacao")
      |> Map.put("allergens", "Contiene: Nocciole Non contiene: Latte")

    assert RetailTitles.normalize(product)["name"] == "Crema senza latte"

    sale = "Preparato per gelatina per torte"
    panel = "Zucchero, amido, gelificante (carragenina)"
    result = RetailTitles.normalize(row("Gel", panel, sale))
    assert result["sales_name"] == "Gelificante per torte"
    assert result["source_sales_name"] == sale
    assert result["ingredients"] == panel
  end
end
