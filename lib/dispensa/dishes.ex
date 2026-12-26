defmodule Dispensa.Dishes do
  @moduledoc """
  Writes in the calendar a dish whose products changed: one piece replaced, a
  quantity corrected, something added. The same products keep the same dish;
  other products make another one, with its own name, time and votes.
  """
  alias Dispensa.{Bands, Cookbook, DynamicRecipes, Ideas, Kitchen, Planner, Plates, Product}
  alias Dispensa.{Substitutions, Trials}

  @doc """
  Save `items` as the dish of a slot. It stays there unless `pin: false`. A
  logged meal belongs to the diary and does not change.
  """
  def put(body, date, slot, items, foods, recipes, opts \\ []) do
    week = Kitchen.week_id(date)
    key = Kitchen.key({Date.day_of_week(date) - 1, slot})
    meal = Kitchen.meals(body, week)[key] || %{}
    before = Kitchen.items(meal, recipes)
    pin = Keyword.get(opts, :pin, true)

    cond do
      meal["done"] ->
        body

      Map.keys(items) == Map.keys(before) ->
        meal = Map.merge(meal, %{"items" => items, "pin" => pin})
        Kitchen.put_meal(body, date, slot, meal, recipes)

      true ->
        base = recipes[meal["id"]] || %{}
        # Another brand in a dish of the book of ideas leaves its name and steps,
        # also those written for what is at home.
        idea = if slot in ~w(lunch dinner), do: Ideas.change(base, before, items, foods)
        # A real recipe keeps its title and its link in the same way.
        kept = idea || Cookbook.change(base, items, foods)
        recipe = kept || compose(items, slot, foods, base)
        body = keep(body, recipe)
        home = if idea && meal["pantry"], do: %{"pantry" => Ideas.pantry(idea)}, else: %{}
        meal = Map.merge(home, %{"id" => recipe["id"], "items" => items, "pin" => pin})
        meal = Map.merge(meal, proof(base, before, items, foods, slot))

        body
        |> Kitchen.put_meal(date, slot, meal, Map.put(recipes, recipe["id"], recipe))
        |> Kitchen.prune_dynamic_recipes()
    end
  end

  # One product in the place of another that an approved recipe proves.
  defp proof(recipe, before, items, foods, slot) do
    with [old] <- Map.keys(before) -- Map.keys(items),
         [new] <- Map.keys(items) -- Map.keys(before),
         %{status: :confirmed} = result <-
           Substitutions.in_dish(recipe, before, old, new, foods, slot) do
      %{"proof" => Substitutions.proof([{new, result}])}
    else
      _ -> %{}
    end
  end

  defp keep(body, %{"mode" => "manual"} = recipe),
    do: put_in(body, ["recipes", recipe["id"]], recipe)

  defp keep(body, recipe), do: DynamicRecipes.remember(body, recipe)

  @doc "The recipe for some products: a plate when the rules know it, a personal dish otherwise."
  def compose(items, slot, foods, base) do
    pieces = for {id, qty} <- items, food = foods[id], do: {food, Bands.info(food), qty}

    if slot in ~w(lunch dinner) and
         Enum.all?(pieces, fn {_, info, _} -> Plates.role?(info.role) end) and
         Enum.all?(pieces, fn {food, _, _} -> Planner.suggestible_food?(food["id"], food) end) do
      Plates.recipe(pieces)
    else
      %{
        "id" => Product.uid(),
        "name" => name(pieces),
        "items" => items,
        "mode" => "manual",
        "slots" => [slot],
        "pizza" => false,
        # Not the minutes the first dish took here: this one was never cooked.
        "total" => Trials.stated(base),
        "steps" => []
      }
    end
  end

  # The three products that weigh the most, energy first.
  defp name(pieces) do
    pieces
    |> Enum.sort_by(fn {food, _, qty} -> -(food["kcal"] || 0) * qty end)
    |> Enum.take(3)
    |> Enum.map_join(", ", fn {food, info, _} -> String.downcase(Bands.name(food, info)) end)
    |> then(&(String.upcase(String.first(&1)) <> String.slice(&1, 1..88//1)))
  end
end
