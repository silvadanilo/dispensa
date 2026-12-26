defmodule Dispensa.DiscoverFixtures do
  @moduledoc "Shared synthetic kitchens and search helpers for the real discovery engine."
  import ExUnit.Assertions
  alias Dispensa.{Discover, Kitchen, Kitchens}

  @today ~D[2027-01-13]
  @week "2027-01-11"
  @friday ~D[2027-01-15]

  def context do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    empty = Kitchens.planned(Kitchen.initial(), %{}, @today)
    planned = Kitchen.compose(empty, @week, foods, recipes, @today)
    %{foods: foods, recipes: recipes, empty: empty, body: planned, liked: eats(planned)}
  end

  # Somebody who eats yogurt with cocoa.
  def eats(body, id \\ "yogurt-cacao") do
    for day <- 0..1, reduce: put_in(body, ["recipe_ratings", id], 5) do
      body ->
        put_in(body, ["weeks", @week, "meals", "#{day}-snack"], %{"id" => id, "done" => true})
    end
  end

  def find(c, body, intent, options \\ []) do
    {slot, options} = Keyword.pop(options, :slot, "snack")
    {date, options} = Keyword.pop(options, :date, @friday)
    # The proposal sheet searches for reuse separately, only for the dish on screen.
    options = Keyword.put_new(options, :reuse, false)
    Discover.find(body, date, slot, c.foods, c.recipes, @today, intent, options)
  end

  def dishes(c, body, intent, options \\ []) do
    assert {:ok, %{dishes: dishes}} = find(c, body, intent, options)
    dishes
  end

  def items(%{meal: meal, recipe: recipe}), do: meal["items"] || recipe["items"]
end
