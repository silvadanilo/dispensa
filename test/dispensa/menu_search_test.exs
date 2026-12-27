defmodule Dispensa.MenuSearchTest do
  @moduledoc """
  What depends on how long the menu is searched. The other tests search much less
  than the app, enough to check the rules but not how good a week is: these use
  the search of the app with settings isolated to each test.
  """
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Greens, Kitchen, Kitchens, Menu, Times}

  # A future Monday: every day of the week is still to eat.
  @today ~D[2027-01-11]
  @week "2027-01-11"

  setup_all do
    Dispensa.TestOptions.put(Menu, [])
    c = %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
    Map.put(c, :empty_weeks, for(seed <- 1..3, do: week(c, %{}, seed)))
  end

  setup do: Dispensa.TestOptions.put(Menu, [])

  # What is eaten at each meal of a week for a person who has accepted a plan.
  defp week(c, stock, seed \\ 1) do
    body =
      Kitchen.initial()
      |> Kitchens.planned(%{}, @today)
      |> Map.put("stock", stock)
      |> put_in(["weeks", @week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})

    body = Kitchen.compose(body, @week, c.foods, c.recipes, @today)
    known = Map.merge(c.recipes, body["recipes"])
    for {key, meal} <- Kitchen.meals(body, @week), do: {key, Kitchen.items(meal, known)}
  end

  test "fresh food already at home is used before it goes off", c do
    stock = %{"tofu-affumicato" => 540, "tg-bonduelle-ratatouille" => 750}
    # A single draw can go either way whenever the catalogue or the pairings change:
    # over 64 seeds the average is 650 g of ratatouille out of 750. Look at eight.
    weeks = for seed <- 1..8, do: week(c, stock, seed)

    for {id, home} <- stock do
      used = for meals <- weeks, do: Enum.sum(for {_, items} <- meals, q = items[id], do: q)
      assert Enum.sum(used) / length(used) >= home * 0.6, "#{id}: #{inspect(used)} g su #{home}"
    end
  end

  test "little time brings prepared vegetables, more time mostly fresh ones", c do
    body = Kitchens.planned(Kitchen.initial(), %{}, @today)

    # One plate more or less can decide a single week: look at three.
    kinds =
      for week <- c.empty_weeks,
          {key, items} <- week,
          [day, slot] = String.split(key, "-"),
          slot in ~w(lunch dinner),
          time = Kitchen.meal_mode(body, @week, {String.to_integer(day), slot}),
          {id, _} <- items,
          kind = Greens.kind(c.foods[id], Bands.info(c.foods[id])),
          do: {Greens.hurry?(Times.limit(time)), kind}

    count = fn hurry?, kind -> Enum.count(kinds, &(&1 == {hurry?, kind})) end
    assert count.(true, :prepared) >= 9
    assert count.(true, :fresh) <= 3
    assert count.(false, :fresh) > count.(false, :prepared)

    # What is at home is used also when there is little time.
    meals = week(c, %{"fr-broccoli" => 600, "tofu-affumicato" => 360, "sedanini" => 500})
    assert Enum.any?(meals, fn {_, items} -> is_map_key(items, "fr-broccoli") end)
  end

  test "lunches and dinners hardly ever repeat in a week, and never on the same day", c do
    meals =
      Map.new(hd(c.empty_weeks), fn {key, items} -> {key, items |> Map.keys() |> Enum.sort()} end)

    days = for day <- 0..6, do: {meals["#{day}-lunch"], meals["#{day}-dinner"]}
    for {lunch, dinner} <- days, do: assert(lunch != dinner)

    mains = Enum.flat_map(days, &Tuple.to_list/1)
    assert Enum.all?(mains)
    assert mains |> Enum.uniq() |> length() >= 11
  end

  test "a week is varied also without the written recipes", c do
    {:ok, body} = Kitchen.generate(Kitchen.initial(), @week, c.foods, %{}, :all, @today)

    for {slot, least} <- [{"breakfast", 2}, {"lunch", 5}, {"dinner", 5}] do
      ids = for i <- 0..6, do: Kitchen.meals(body, @week)["#{i}-#{slot}"]["id"]
      assert ids |> Enum.uniq() |> length() >= least
    end
  end
end
