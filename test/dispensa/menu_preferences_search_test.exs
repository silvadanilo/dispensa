defmodule Dispensa.MenuPreferencesSearchTest do
  @moduledoc "Product preferences exercised with the complete catalogue and production search budget."
  alias Dispensa.{Bands, Kitchen, Kitchens, Menu, Plates, Stores}
  use ExUnit.Case, async: true
  import Dispensa.MenuSearchFixtures

  @today ~D[2027-01-11]

  setup_all do: %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
  setup do: Dispensa.TestOptions.put(Menu, [])

  test "a favourite product gets a turn without stock or a vote on a particular recipe", c do
    preferred = Stores.defaults(:home)["preferred"]
    # Lidl can be a preferred shop or an extra stop. Falafel can vary
    # in weight, while the cutlets must stay whole.
    for {id, shops, sizes} <- [
          {"cotolette-vemondo", preferred, [100, 200]},
          {"cotolette-vemondo", ~w(Esselunga Tigros), [100, 200]},
          {"off-4056289451893", preferred, 90..150}
        ] do
      body =
        Kitchen.initial()
        |> Kitchens.planned(%{"stores" => shops}, @today)
        |> Kitchen.rating("ratings", id, 5, c.recipes, @today)

      assert body["stock"] == %{} and body["recipe_ratings"] == %{}

      # Nine weeks in ten have it: one draw alone can miss.
      weeks =
        for {meals, known} <- redraws(c, body, 3),
            do: for({_, meal} <- meals, q = Kitchen.items(meal, known)[id], do: q)

      assert Enum.count(weeks, &(&1 != [])) >= 2, "#{id}: #{inspect(weeks)}"
      assert Enum.all?(Enum.concat(weeks), &(&1 in sizes))
    end
  end

  test "the labelled falafel can be picked before a first vote at a preferred shop", c do
    id = "off-4056289451893"
    shops = Stores.defaults(:home)["preferred"]
    body = Kitchens.planned(Kitchen.initial(), %{"stores" => shops}, @today)
    refute body["ratings"][id]
    food = c.foods[id]
    assert Enum.all?(Plates.sizes(food, Bands.info(food)), &(&1 in 90..150))

    # About two weeks in five have it: keep the original search limit, but
    # stop once an unvoted falafel is actually chosen. The voted-product test
    # above also checks the portions across several weeks.
    portions =
      Enum.find_value(1..12, fn seed ->
        {meals, known} = redraw(c, body, seed)
        found = for {_, meal} <- meals, q = Kitchen.items(meal, known)[id], do: q
        if found != [], do: found
      end)

    assert [_ | _] = portions
    assert Enum.all?(portions, &(&1 in 90..150))
  end
end
