defmodule Dispensa.StoreCoverageTest do
  use ExUnit.Case, async: true

  alias Dispensa.Kitchen

  @week "2026-12-21"
  @monday ~D[2026-12-21]

  test "a chain with only Base products still fills the week" do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    stores = %{"strict" => true, "preferred" => ["Aldi"]}
    body = Map.put(Kitchen.initial(), "stores", stores)

    {:ok, planned} = Kitchen.generate(body, @week, foods, recipes, {:week, "any"}, @monday)

    assert planned |> Kitchen.meals(@week) |> map_size() == 28
  end

  test "branded products keep their provenance and never invent a pack" do
    foods = Kitchen.catalog("catalog")
    branded = "priv/products/marchi.json" |> File.read!() |> Jason.decode!()
    assert branded != []

    for %{"id" => id} <- branded do
      food = Map.fetch!(foods, id)
      assert String.ends_with?(food["source"], "/" <> food["barcode"])
      assert food["pack"] == nil or food["pack"] > 0
    end
  end
end
