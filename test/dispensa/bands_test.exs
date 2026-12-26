defmodule Dispensa.BandsTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Bands, Kitchen}

  test "manual products are grouped by use even with concentrated dry macros" do
    foods = Kitchen.catalog("catalog")

    food = Map.fetch!(foods, "off-8052462860090")
    assert %{band: "T", eligible: false, role: nil} = Bands.info(food)

    for code <- ~w(8001120025517 8019730011226 8019730076713) do
      food = Map.fetch!(foods, "off-" <> code)
      assert %{band: "C", eligible: true, role: :soluble} = Bands.info(food)
    end

    for code <- ~w(5410126116236 5410126486438 5410126666038 5410126716016) do
      food = Map.fetch!(foods, "off-" <> code)
      assert %{band: "D", eligible: true, role: :pastry} = Bands.info(food)
    end
  end

  test "flavour words do not replace the food's own category" do
    for {name, band} <- [
          {"Pane all’aglio nero", "B"},
          {"Biscotti al cacao zuccherato", "C"},
          {"Proteine al caffè", "P"}
        ] do
      food = %{
        "name" => name,
        "archive" => true,
        "manual_only" => true,
        "kcal" => 350,
        "protein" => 70,
        "carbs" => 10,
        "fat" => 3
      }

      assert Bands.info(food).band == band
    end
  end
end
