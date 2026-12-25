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
end
