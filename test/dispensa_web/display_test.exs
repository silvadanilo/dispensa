defmodule DispensaWeb.DisplayTest do
  use ExUnit.Case, async: true
  alias DispensaWeb.{Display, ProductParts}

  test "a share of a piece or of a pack is written in good Italian" do
    info = %{piece: 200, role: :fruit}
    pack = %{"pack" => 200, "unit" => "g"}
    piece = Map.put(pack, "pack_estimated", true)

    assert Display.serving(piece, info, 100) == "mezzo pezzo, 100 g"
    assert Display.serving(piece, info, 300) == "un pezzo e mezzo, 300 g"
    assert Display.serving(pack, info, 100) == "mezza confezione, 100 g"
    assert Display.serving(pack, info, 300) == "una confezione e mezza, 300 g"
    assert Display.serving(pack, info, 50) == "un quarto, 50 g"
  end

  test "a shop that is also the brand is written once" do
    assert Display.brand_and_shops("Bio, Esselunga", ["Esselunga"]) == ["Bio", "Esselunga"]
    assert Display.brand_and_shops("Generico", ["Lidl"]) == ["Lidl"]
    assert Display.brand_and_shops(nil, []) == []

    food = %{"id" => "x", "brand" => "Esselunga, Kioene", "store" => "Esselunga"}
    assert ProductParts.place(food) == "Esselunga, Kioene"
  end

  test "product label uses the product's own name without trailing pack-size details" do
    burger = %{
      "name" => "Burger con verdure grigliate",
      "brand" => "Vemondo",
      "store" => "Lidl"
    }

    assert Display.label(burger, %{role: :soy_burger, band: "P", label: "burger vegetale"}) ==
             "Burger con verdure grigliate"

    assert Display.label(
             %{"name" => "Cotolette impanate vegetali, 2 × 100 g"},
             %{role: :patty, band: "P", label: "cotolette"}
           ) == "Cotolette impanate vegetali"

    assert Display.label(
             %{"name" => "La Crème gusto vaniglia (2 × 115 g)"},
             %{role: :plant_dessert, band: "C", label: "budino vegetale"}
           ) == "La Crème gusto vaniglia"

    assert Display.label(
             %{"name" => "Edamame in lattina, 2 × 130 g sgocciolati"},
             %{role: :edamame, band: "P", label: "edamame"}
           ) == "Edamame in lattina"

    assert Display.label(
             %{"name" => "I Pronti, ceci con olio EVO"},
             %{role: :legume, band: "P", label: "ceci"}
           ) == "I Pronti, ceci con olio EVO"

    assert Display.label(
             %{"name" => "   "},
             %{role: :legume, band: "P", label: "ceci"}
           ) == "Ceci"
  end
end
