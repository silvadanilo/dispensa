defmodule Dispensa.IdeasMenuTest do
  @moduledoc "Integration of written ideas with the complete menu search."
  use ExUnit.Case, async: true
  import Dispensa.IdeasFixtures
  alias Dispensa.{Ideas, Kitchen, Menu, Planner, Taste, Times}

  @today ~D[2027-01-11]
  @week "2027-01-11"

  setup_all do: catalog()

  test "an idea already on the table is the same one with other brands", ctx do
    Dispensa.TestOptions.put(Dispensa.Menu, [])

    {ideas, _} = ideas(body(), ctx.foods)
    recipe = ideas["idea-polenta-lenticchie-funghi-trifolati"]
    other = %{Map.delete(recipe, "proposed") | "id" => recipe["id"] <> "-altra"}

    # Pinned with its own servings, and loved: the week does not repeat it.
    pinned = %{"id" => other["id"], "items" => other["items"], "pin" => true}
    week = %{"meals" => %{"0-dinner" => pinned}, "modes" => %{}, "seed" => 1}

    body =
      %{"recipes" => %{other["id"] => other}, "recipe_ratings" => %{other["id"] => 5}}
      |> body()
      |> put_in(["weeks", @week], week)

    filled = Kitchen.fill_missing(body, @week, ctx.foods, ctx.recipes, @today)
    meals = Kitchen.meals(filled, @week)
    assert map_size(meals) == 28

    same =
      for {k, m} <- meals, filled["recipes"][m["id"]]["template"] == recipe["template"], do: k

    assert same == ["0-dinner"]

    # Another dish instead of it is not the same idea again.
    key = {0, "dinner"}

    opts = %{
      requested: [key],
      avoid: %{key => [other["id"]]},
      stores: body["stores"],
      only: &(&1.id == recipe["id"])
    }

    assert Menu.choices(ctx.foods, [recipe, other], opts, 5) == []
    assert [_ | _] = Menu.choices(ctx.foods, [recipe, other], %{opts | avoid: %{}}, 5)

    eaten = put_in(week, ["meals", "0-dinner", "done"], true)
    taste = Taste.build(put_in(body, ["weeks", @week], eaten), %{}, ctx.foods, @week)
    assert Taste.recent(taste, recipe["template"], nil, 1) > 1
  end

  test "who has five minutes finds ideas to put together", %{foods: foods} = ctx do
    quick = for %{"minutes" => 5} = idea <- Ideas.all(), do: idea
    assert length(quick) >= 12

    for idea <- quick do
      items = Map.new(idea["items"], &{&1["id"], &1["g"]})
      totals = Planner.totals(foods, items)
      assert round(totals.kcal) in 550..800, idea["name"]
      assert totals.protein >= 25, idea["name"]
      refute Enum.join(idea["steps"], " ") =~ ~r/padella|forno|less[ao]|rosola/i, idea["name"]
    end

    modes = for day <- 0..6, slot <- ~w(lunch dinner), into: %{}, do: {"#{day}-#{slot}", "5"}
    body = body(%{"weekly_modes" => modes})
    week = %{"meals" => %{}, "modes" => %{}, "seed" => 1}
    body = put_in(body, ["weeks", @week], week)
    Dispensa.TestOptions.put(Dispensa.Menu, [])
    body = Kitchen.fill_missing(body, @week, foods, ctx.recipes, @today)

    ideas =
      for {_, meal} <- Kitchen.meals(body, @week),
          recipe = body["recipes"][meal["id"]],
          Ideas.idea?(recipe),
          do: recipe

    assert length(ideas) >= 2
    assert Enum.all?(ideas, &(Times.needed(&1) <= 5 and &1["total"] <= 15))
  end

  test "a favourite idea with two brands is one favourite", %{foods: foods} = ctx do
    # The brand voted some weeks ago and the one proposed today.
    {ideas, _} = ideas(body(), foods)
    now = ideas["idea-sedanini-ratatouille-tofu-affumicato"]
    old = Map.merge(now, %{"id" => "idea-sedanini-old", "slots" => []})

    opts = %{
      requested: [{0, "lunch"}],
      minutes: %{{0, "lunch"} => 5},
      recipe_ratings: %{now["id"] => 5, old["id"] => 5},
      seed: 1,
      kcal: 2100,
      protein: 100
    }

    recipes = [now, old | Map.values(ctx.recipes)]
    assert [%{dish: dish, pieces: nil}] = Menu.remembered(foods, recipes, opts)
    assert dish == now["id"]
  end

  test "with the pantry alone the seasoning is not taken for granted", ctx do
    {ideas, _} = ideas(body(), ctx.foods)
    recipe = ideas["idea-piadina-calda-cotoletta-hummus-cavolo-cappuccio-aceto"]
    assert ["Ti servono anche: aceto di mele, pepe nero." | steps] = recipe["steps"]

    week = %{"meals" => %{}, "modes" => %{}, "seed" => 1}
    body = put_in(body(%{"stock" => recipe["items"]}), ["weeks", @week], week)

    asked = [home: true, minutes: :any, count: 50]
    offers = Kitchen.ideas(body, @week, "0-dinner", ctx.foods, ctx.recipes, @today, asked)

    assert %{meal: meal} = Enum.find(offers, &(&1.recipe["name"] == recipe["name"]))
    shown = Kitchen.recipe(meal, %{meal["id"] => recipe})

    assert ["Se li hai, usa anche: aceto di mele, pepe nero. Altrimenti saltali." | ^steps] =
             shown["steps"]
  end

  test "a week has some ideas, each of them once, and keeps its recipes", ctx do
    body = put_in(body(), ["weeks", @week], %{"meals" => %{}, "modes" => %{}, "seed" => 1})
    # The search of the app: the short one of the tests depends on chance.
    Dispensa.TestOptions.put(Dispensa.Menu, [])

    body = Kitchen.fill_missing(body, @week, ctx.foods, ctx.recipes, @today)

    ideas =
      for {key, meal} <- Kitchen.meals(body, @week),
          recipe = body["recipes"][meal["id"]],
          Ideas.idea?(recipe) do
        assert String.ends_with?(key, ["lunch", "dinner"])
        recipe["template"]
      end

    assert length(ideas) in 2..5
    assert Enum.uniq(ideas) == ideas
  end
end
