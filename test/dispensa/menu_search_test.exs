defmodule Dispensa.MenuSearchTest do
  @moduledoc """
  What depends on how long the menu is searched. The other tests search much less
  than the app, enough to check the rules but not how good a week is: these use
  the search of the app, and run alone because that setting is shared.
  """
  use ExUnit.Case, async: false

  alias Dispensa.{Kitchen, Kitchens, Menu, Stores}

  # A future Monday: every day of the week is still to eat.
  @today ~D[2027-01-11]
  @week "2027-01-11"

  setup_all do
    short = Application.get_env(:dispensa, Menu)
    Application.put_env(:dispensa, Menu, [])
    on_exit(fn -> Application.put_env(:dispensa, Menu, short) end)
    %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
  end

  # What is eaten at each meal of a week for a person who has accepted a plan.
  defp week(c, stock) do
    body = Kitchen.initial() |> Kitchens.planned(%{}, @today) |> Map.put("stock", stock)
    body = Kitchen.compose(body, @week, c.foods, c.recipes, @today)
    known = Map.merge(c.recipes, body["recipes"])
    for {key, meal} <- Kitchen.meals(body, @week), do: {key, Kitchen.items(meal, known)}
  end

  test "fresh food already at home is used before it goes off", c do
    stock = %{"tofu-affumicato" => 540, "tg-bonduelle-ratatouille" => 750}
    meals = week(c, stock)

    for {id, home} <- stock do
      used = Enum.sum(for {_, items} <- meals, q = items[id], do: q)
      assert used >= home * 0.6, "#{id}: #{used} g su #{home}"
    end
  end

  test "a favourite product gets a turn without stock or a vote on a particular recipe", c do
    id = "cotolette-vemondo"

    # Lidl is a preferred shop in the first case, an extra stop in the second.
    for shops <- [Stores.defaults(:home)["preferred"], ~w(Esselunga Tigros)] do
      body =
        Kitchen.initial()
        |> Kitchens.planned(%{"stores" => shops}, @today)
        |> Kitchen.rating("ratings", id, 5, c.recipes, @today)
        |> put_in(["weeks", @week], %{"meals" => %{}, "modes" => %{}, "seed" => 1})

      assert body["stock"] == %{} and body["recipe_ratings"] == %{}
      week = Kitchen.compose(body, @week, c.foods, c.recipes, @today)
      known = Map.merge(c.recipes, week["recipes"])
      meals = Kitchen.meals(week, @week)
      assert map_size(meals) == 28
      portions = for {_, meal} <- meals, q = Kitchen.items(meal, known)[id], do: q
      assert portions != []
      assert Enum.all?(portions, &(&1 in [100, 200]))
    end
  end

  test "lunches and dinners hardly ever repeat in a week, and never on the same day", c do
    meals =
      Map.new(week(c, %{}), fn {key, items} -> {key, items |> Map.keys() |> Enum.sort()} end)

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
