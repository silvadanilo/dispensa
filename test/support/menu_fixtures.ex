defmodule Dispensa.MenuFixtures do
  @moduledoc "Shared synthetic menu context for weekly quality and preference tests."
  alias Dispensa.{Kitchen, Kitchens, Planner}

  @today ~D[2027-01-11]
  @week "2027-01-11"
  @keys for day <- 0..6, slot <- Kitchen.slots(), do: {day, slot}

  def context do
    %{
      foods: Kitchen.catalog("catalog"),
      recipes: Kitchen.catalog("recipes"),
      body: Kitchens.planned(Kitchen.initial(), %{}, @today)
    }
  end

  def with_week(c) do
    Map.put(c, :week, compose(c, c.body))
  end

  def curated(c) do
    foods = Map.reject(c.foods, fn {_, food} -> food["archive"] == true end)
    %{c | foods: foods}
  end

  def compose(c, body), do: Kitchen.compose(body, @week, c.foods, c.recipes, @today)

  # Every dish of the week as `{day, slot, items}`.
  def dishes(c, body) do
    known = Map.merge(c.recipes, body["recipes"])

    for {day, slot} = k <- @keys,
        meal = Kitchen.meals(body, @week)[Kitchen.key(k)],
        do: {day, slot, Kitchen.items(meal, known)}
  end

  def products(dishes), do: for({_, _, items} <- dishes, {id, _} <- items, uniq: true, do: id)

  def per_day(c, dishes) do
    for day <- 0..6 do
      for {^day, _, items} <- dishes, reduce: %{kcal: 0, protein: 0} do
        sum ->
          totals = Planner.totals(c.foods, items)
          %{kcal: sum.kcal + totals.kcal, protein: sum.protein + totals.protein}
      end
    end
  end

  def empty(body, seed),
    do: put_in(body, ["weeks", @week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})
end
