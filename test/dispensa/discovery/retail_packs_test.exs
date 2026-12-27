defmodule Dispensa.Discovery.RetailPacksTest do
  use ExUnit.Case, async: true

  alias Dispensa.Discovery.RetailPacks
  alias Dispensa.Packs

  defp food(role, name), do: %{"name" => name, "roles" => [[role, role]], "unit" => "g"}

  test "patty size is checked against a separate mass, never a piece count alone" do
    burger = food("patty", "Burger vegetali 2 × 100 g")
    row = %{"quantity" => "200", "unit_of_measure" => "g"}
    result = RetailPacks.prepare(burger, row)
    assert %{"whole_pieces" => true, "piece_count" => 2, "pack" => 200} = result
    assert Packs.piece(result) == 100
    assert RetailPacks.prepare(result, row) == result
    assert RetailPacks.prepare(burger, %{row | "quantity" => "100"}) == burger
    assert RetailPacks.prepare(burger, %{row | "unit_of_measure" => "ml"}) == burger
    assert RetailPacks.prepare(burger, %{}) == burger
  end

  test "the slug confirms individually wrapped pieces with the same total as the label" do
    cones = food("ice_cream", "Coni gelato alla soia 4 pezzi")

    row = %{
      "quantity" => "300g (4 x 75g)",
      "source" => "https://example.org/gelato-4-pezzi-300g-4-x-75g-123456/"
    }

    result = RetailPacks.prepare(cones, row)
    assert %{"whole_pieces" => true, "piece_count" => 4, "pack" => 300} = result
    assert Packs.piece(result) == 75
    assert result["pack_source"] == row["source"]
    assert RetailPacks.prepare(cones, Map.delete(row, "quantity")) == result
    assert RetailPacks.prepare(cones, %{row | "quantity" => "320g (4 x 80g)"}) == cones

    assert RetailPacks.prepare(cones, %{row | "source" => "https://example.org/p-320g-4-x-80g/"}) ==
             cones

    for name <- ["Coni gelato 3 pezzi", "Gelato in vaschetta"] do
      item = food("ice_cream", name)
      assert RetailPacks.prepare(item, row) == item
    end
  end

  test "a cube count describes a divisible pack, not a mandatory serving" do
    cubes = food("stock_cube", "Dado vegetale")
    row = %{"quantity" => "100 g 10 PZ"}
    result = RetailPacks.prepare(cubes, row)
    assert result["pack"] == 100
    assert Packs.piece(result) == 10
    refute result["whole_pieces"]
    assert RetailPacks.prepare(cubes, %{"quantity" => "10 g 10 PZ"}) == cubes
    liquid = food("stock_cube", "Dado liquido")
    assert RetailPacks.prepare(liquid, row) == liquid
  end

  test "no density or yield is assumed for a bottle with conflicting units" do
    bottle = food("dip", "Salsa dolce 270 ml") |> Map.put("pack", 215.0)
    assert RetailPacks.prepare(bottle, %{})["pack"] == nil
    grams = %{bottle | "name" => "Salsa dolce 215 g"}
    assert RetailPacks.prepare(grams, %{}) == grams
    ml = %{bottle | "unit" => "ml"}
    assert RetailPacks.prepare(ml, %{}) == ml
  end

  test "do not reinterpret stock, protected foods or uncertain yields" do
    for flag <- [
          %{"manual_only" => true},
          %{"id" => "my-test"},
          %{"personal" => true},
          %{"retail_hold" => true},
          %{"weight_basis" => "edible"},
          %{"weight_basis" => "drained"},
          %{"weight_basis" => "pulp"},
          %{"sale_pack" => 500},
          %{"pack" => 400},
          %{"drained_g" => 120},
          %{"piece_count" => 3}
        ] do
      food = Map.merge(food("patty", "Burger 2 pezzi"), flag)
      assert RetailPacks.prepare(food, %{"quantity" => "200g (2 x 100g)"}) == food
    end
  end
end
