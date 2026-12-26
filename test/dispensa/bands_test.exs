defmodule Dispensa.BandsTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Bands, Kitchen}

  test "manual products are grouped by use even with concentrated dry macros" do
    foods = Kitchen.catalog("catalog")

    for {band, codes} <- [
          {"T",
           ~w(8008956077659 8052462860090 8002330013059 8004263912959 8005476013471 5410126116953)},
          {"C",
           ~w(8001120025517 8019730011226 8019730076713 5410126116236 5410126486438 5410126666038 5410126716016)}
        ],
        code <- codes do
      food = Map.fetch!(foods, "off-" <> code)
      assert %{band: ^band, eligible: false, role: nil} = Bands.info(food)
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
