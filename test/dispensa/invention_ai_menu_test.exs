defmodule Dispensa.InventionAiMenuTest do
  use ExUnit.Case, async: true, group: :owner_ai
  import Dispensa.FakeAi
  import Dispensa.InventionFixtures
  alias Dispensa.{Invention, Kitchen, Kitchens, Repo}
  alias Ecto.Adapters.SQL.Sandbox

  @today ~D[2026-12-23]

  setup do
    owner = Sandbox.start_owner!(Repo, shared: false)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    :ok
  end

  test "an invented dish that the person likes comes back in the menus" do
    simulate(invents())
    meal = meal()
    {:ok, chat} = Invention.reply(:home, asked(), meal)
    # Exercise the production search budget. The shortened test search
    # can stop before it resolves the competition between favourite meals.
    Dispensa.TestOptions.put(Dispensa.Menu, [])

    dish = Map.put(hd(last(chat)["dishes"]), "id", "my-golosa")
    chosen = Invention.remember(meal.body, dish)
    vote = fn body, value -> put_in(body["recipe_ratings"], %{dish["id"] => value}) end
    week = "2027-01-11"
    recipes = Kitchen.catalog("recipes")

    draw = fn body, seed, foods ->
      body = put_in(body, ["weeks", week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})
      body = Kitchen.fill_missing(body, week, foods, recipes, ~D[2027-01-11])
      for {key, %{"id" => id} = m} <- Kitchen.meals(body, week), id == dish["id"], do: {key, m}
    end

    served = &draw.(&1, 1, meal.foods)

    # Choosing it once is not enough, and a low vote takes it away.
    assert Invention.liked(chosen) == {%{}, %{}}
    assert served.(chosen) == []
    assert Invention.liked(vote.(chosen, 3)) == {%{}, %{}}

    # «Preferito» is there, only at lunch or dinner, in sensible servings
    loved = vote.(chosen, 5)
    # and once a week. A repeat costs a lot but is not forbidden: one draw in
    # sixteen has it, so look at three.
    weeks = for seed <- 1..3, do: draw.(loved, seed, meal.foods)
    assert Enum.all?(weeks, &(length(&1) in 1..2))
    assert Enum.count(weeks, &match?([_], &1)) >= 2
    found = Enum.concat(weeks)

    for {key, m} <- found do
      assert String.ends_with?(key, ["lunch", "dinner"])
      items = m["items"] || dish["items"]
      assert Map.keys(items) == Map.keys(dish["items"])

      for {id, q} <- items,
          do: assert(q / dish["items"][id] >= 0.6 and q / dish["items"][id] <= 1.5)
    end

    # A saved dish counts as «Spesso» until it has a vote.
    {:ok, saved} = Invention.save(meal.body, dish, @today)
    assert {%{}, %{}} != Invention.liked(saved)
    assert Invention.liked(saved) |> elem(1) == %{dish["id"] => 4}
    assert Invention.liked(vote.(saved, 2)) == {%{}, %{}}

    # The rules of the proposals hold: never a refused or a personal product.
    curated = curated_meal(%{}, "lunch").foods
    assert draw.(put_in(loved["ratings"], %{"sedanini" => 1}), 1, curated) == []
    mine = put_in(loved, ["recipes", dish["id"], "items", "my-buono"], 100)
    mine = put_in(mine["foods"], %{"my-buono" => Kitchens.food("my-buono", %{})})
    assert draw.(mine, 1, curated) == []

    # A dish composed by hand stays out, one invented before the mark does not.
    old = update_in(chosen, ["recipes", dish["id"]], &Map.delete(&1, "invented"))
    assert map_size(elem(Invention.liked(vote.(old, 5)), 0)) == 1
    by_hand = put_in(old, ["recipes", dish["id"], "steps"], [])
    assert Invention.liked(vote.(by_hand, 5)) == {%{}, %{}}

    # Among the dishes to choose from, a saved one is only in its list.
    ask = %{home: false, with: [], query: ""}

    found =
      Dispensa.Offers.find(saved, @today, "lunch", meal.foods, saved["recipes"], @today, ask)

    ids = for {list, offers} <- found, o <- offers, o.recipe["id"] == dish["id"], do: list
    assert ids == [:saved]
  end

  test "an invented breakfast comes back in the menus at breakfast only, once a week" do
    Dispensa.TestOptions.put(Dispensa.Menu, steps: 15_000)
    week = "2027-01-11"

    for {slot, style} <- [{"breakfast", "dolce"}, {"snack", "goloso"}] do
      simulate(creams([style]))
      meal = curated_meal(%{"stock" => morning()}, slot)
      {:ok, chat} = Invention.reply(:home, asked("Un’idea", slot), meal)
      dish = Map.put(hd(last(chat)["dishes"]), "id", "my-crema-#{slot}")
      {:ok, saved} = Invention.save(meal.body, dish, @today)
      loved = put_in(saved["recipe_ratings"], %{dish["id"] => 5})

      draw = fn body, seed ->
        body = put_in(body, ["weeks", week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})
        recipes = Kitchen.catalog("recipes")
        body = Kitchen.fill_missing(body, week, meal.foods, recipes, ~D[2027-01-11])
        meals = Kitchen.meals(body, week)
        assert map_size(meals) == 28
        for {key, %{"id" => id}} <- meals, id == dish["id"], do: key
      end

      for seed <- 1..2 do
        assert [key] = draw.(loved, seed)
        assert String.ends_with?(key, slot)
      end

      assert draw.(put_in(loved["recipe_ratings"], %{dish["id"] => 1}), 1) == []
      # A breakfast of five minutes does not enter one that takes longer.
      long = put_in(loved, ["recipes", dish["id"], "total"], 40)
      assert draw.(long, 1) == []
    end
  end
end
