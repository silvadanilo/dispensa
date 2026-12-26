defmodule Dispensa.MenuRecipeRatingsTest do
  @moduledoc "Weekly variety and repeated recipe preferences with the real catalogue."
  use ExUnit.Case, async: true
  import Dispensa.MenuFixtures
  alias Dispensa.{Dishes, Kitchen, Kitchens}

  @today ~D[2027-01-11]
  @week "2027-01-11"
  @main ~w(lunch dinner)

  setup_all do: context()

  # A dish the person cooks, voted from the page of the recipe.
  defp vote(body, c, items, stars) do
    known = Map.merge(c.recipes, body["recipes"])
    body = body |> empty(1) |> Dishes.put(@today, "dinner", items, c.foods, known, pin: false)
    put_in(body, ["recipe_ratings", Kitchen.meals(body, @week)["0-dinner"]["id"]], stars)
  end

  # How many times the products of a dish are on the same plate, whatever is added.
  defp served(c, body, items) do
    wanted = Map.keys(items)
    Enum.count(dishes(c, body), fn {_, _, plate} -> wanted -- Map.keys(plate) == [] end)
  end

  test "a dish voted «Preferito» returns every week, wherever its products are sold", c do
    items = %{"sedanini" => 60, "tofu-affumicato" => 180, "tg-bonduelle-ratatouille" => 375}

    for {stores, seed} <- [{[], 1}, {["Lidl", "Tigros"], 2}, {["Esselunga", "Tigros"], 3}] do
      body = Kitchens.planned(Kitchen.initial(), %{"stores" => stores}, @today)
      voted = body |> vote(c, items, 5) |> empty(seed)
      assert served(c, compose(c, voted), items) in 1..4, inspect(stores)

      # A refused dish never comes back, whatever else is liked.
      refused = body |> vote(c, items, 1) |> empty(seed)
      assert served(c, compose(c, refused), items) == 0
    end
  end

  test "many favourites take turns, week after week", c do
    favourites = [
      %{"tempeh" => 150, "tg-primia-misto-funghi-trifolati" => 190, "patate-pronte" => 125},
      %{"burger-melanzane" => 200, "fagiolini" => 200},
      %{"tempeh" => 150, "beamy-pure-legumi" => 80},
      %{"tg-garden-gourmet-polpette-vegetali-con-verdure" => 200, "fagiolini" => 200},
      %{"sedanini" => 60, "tofu-affumicato" => 180, "tg-bonduelle-ratatouille" => 375}
    ]

    body = Enum.reduce(favourites, c.body, &vote(&2, c, &1, 5))

    seen =
      for seed <- 1..4 do
        week = compose(c, empty(body, seed))
        found = for items <- favourites, served(c, week, items) > 0, do: items
        assert found != []
        # The other meals of the week stay different from each other.
        mains = for {_, slot, items} <- dishes(c, week), slot in @main, do: Map.keys(items)
        assert length(Enum.uniq(mains)) >= 7
        found
      end

    assert seen |> Enum.concat() |> Enum.uniq() |> length() >= 3
  end
end
