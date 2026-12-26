defmodule Dispensa.SweetsFixtures do
  @moduledoc "Shared synthetic kitchens and redraw helpers for sweetness and novelty."
  import ExUnit.Assertions
  alias Dispensa.{Bands, Kitchen, Kitchens, Sweets}

  @today ~D[2027-01-11]
  @week "2027-01-11"

  def catalog do
    %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
  end

  def with_week(c) do
    Map.put(c, :usual_week, composed(kitchen(), c))
  end

  def curated do
    c = catalog()
    foods = Map.reject(c.foods, fn {_, food} -> food["archive"] == true end)
    %{c | foods: foods}
  end

  def kitchen(more \\ %{}),
    do: Kitchen.initial() |> Kitchens.planned(%{}, @today) |> Map.merge(more)

  def composed(body, c, seed \\ 3, week \\ @week) do
    body
    |> put_in(["weeks", week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})
    |> Kitchen.fill_missing(week, c.foods, c.recipes, Date.from_iso8601!(week))
  end

  def snacks(body, c, week \\ @week) do
    known = Map.merge(c.recipes, body["recipes"])

    for {key, meal} <- Kitchen.meals(body, week), String.ends_with?(key, "-snack") do
      {key, meal, Sweets.kind(Kitchen.recipe(meal, known), Kitchen.items(meal, known), c.foods)}
    end
  end

  def count(body, c), do: Enum.count(snacks(body, c), &elem(&1, 2))

  def food(c, role),
    do: Enum.find_value(c.foods, fn {id, f} -> Bands.info(f).role == role && id end)

  # Each meal of the week composed again by itself, as after a «Mai».
  # Each one is a whole search: few seeds are enough.
  def again(body, c, week, keys, seeds) do
    for key <- keys, seed <- seeds do
      {_, open} = pop_in(body, ["weeks", week, "meals", key])
      open = put_in(open, ["weeks", week, "seed"], 10 * seed)
      filled = Kitchen.fill_missing(open, week, c.foods, c.recipes, Date.from_iso8601!(week))
      assert Kitchen.meals(filled, week)[key]
      {key, filled}
    end
  end
end
