defmodule Dispensa.MenuSearchFixtures do
  @moduledoc "Repeated menu draws for tests using the production search budget."
  import ExUnit.Assertions
  alias Dispensa.Kitchen
  @week "2027-01-11"
  @today ~D[2027-01-11]

  # A preference gives a product a turn, not a place in every redraw.
  def redraws(c, body, count) do
    for seed <- 1..count, do: redraw(c, body, seed)
  end

  def redraw(c, body, seed) do
    week =
      body
      |> put_in(["weeks", @week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})
      |> Kitchen.fill_missing(@week, c.foods, c.recipes, @today)

    meals = Kitchen.meals(week, @week)
    assert map_size(meals) == 28
    {meals, Map.merge(c.recipes, week["recipes"])}
  end
end
