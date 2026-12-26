defmodule Dispensa.ComposerFixtures do
  @moduledoc "Shared real composer searches for synthetic pantry tests."
  alias Dispensa.{DynamicRecipes, Kitchen}
  alias Dispensa.DynamicRecipes.Ingredients

  @week "2026-12-21"
  @today ~D[2026-12-22]

  def roles(food), do: food |> group() |> Map.keys() |> Enum.sort()
  def group(food), do: Ingredients.group(%{food["id"] => food}, %{}, true)

  def composed(foods, stock) do
    kitchen = Map.put(Kitchen.initial(), "stock", stock)

    for {_, r} <- DynamicRecipes.candidates(foods, kitchen, true), r["composed"], do: r
  end

  def propose(foods, stock, slot) do
    kitchen = Map.put(Kitchen.initial(), "stock", stock)
    change = {:swap, {1, slot}, "any", true}

    with {:ok, next} <- Kitchen.generate(kitchen, @week, foods, %{}, change, @today) do
      meal = Kitchen.meals(next, @week)["1-#{slot}"]
      {next["recipes"][meal["id"]], meal["items"]}
    end
  end
end
