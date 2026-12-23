defmodule Dispensa.PacksTest do
  use ExUnit.Case, async: true
  alias Dispensa.Packs

  @cans %{"name" => "Ceci in lattina, 3 × 240 g sgocciolati", "pack" => 720}

  test "packs, pieces of a multipack and grams describe the same stock" do
    assert Packs.units(@cans) == [{"pack", 720}, {"piece", 240}, {"base", 1}]
    assert Packs.amount(2, "piece", @cans) == 480
    assert Packs.amount(0.5, "pack", @cans) == 360
    assert Packs.amount(100, "base", @cans) == 100
    assert Packs.amount(100, nil, @cans) == 100
    assert Packs.amount(1, "other", @cans) == nil
    assert Packs.amount(nil, "pack", @cans) == nil
    assert Packs.piece(%{"name" => "Borlotti al vapore, tre lattine", "pack" => 420}) == 140
    refute Packs.piece(%{"name" => "Pasta 2 × 100 g", "pack" => 500})
  end

  test "a dish can use one of the two cans of edamame" do
    food = Dispensa.Kitchen.catalog("catalog")["edamame"]
    assert Packs.units(food) == [{"pack", 260}, {"piece", 130}, {"base", 1}]
    assert %{role: :edamame, eligible: true, piece: 130} = Dispensa.Bands.info(food)
  end

  test "a quantity is shown in packs only without odd fractions" do
    assert Packs.natural(1440, @cans) == "pack"
    assert Packs.natural(480, @cans) == "piece"
    assert Packs.natural(100, @cans) == "base"
    assert Packs.natural(0, @cans) == "pack"
    assert Packs.count(100, "pack", @cans) == 0.14
  end

  test "without a known pack only the weight is available" do
    for pack <- [nil, 0, ""],
        do: assert(Packs.units(%{"name" => "Sfuso", "pack" => pack}) == [{"base", 1}])
  end
end
