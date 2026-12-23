defmodule Dispensa.Dishes do
  @moduledoc """
  Writes in the calendar a dish whose products changed: one piece replaced, a
  quantity corrected, something added. The same products keep the same dish;
  other products make another one, with its own name, time and votes.
  """
  alias Dispensa.{Bands, DynamicRecipes, Kitchen, Pairings, Planner, Plates, Product}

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
        recipe = compose(items, slot, foods, recipes[meal["id"]] || %{})
        body = keep(body, recipe)
        meal = %{"id" => recipe["id"], "items" => items, "pin" => pin}

        body
        |> Kitchen.put_meal(date, slot, meal, Map.put(recipes, recipe["id"], recipe))
        |> Kitchen.prune_dynamic_recipes()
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
        "total" => base["total"],
        "steps" => []
      }
    end
  end

  @doc """
  How many different plates the pantry allows: kinds of protein, vegetable and
  base that go together, counted once for each kind, plus the ready dishes.
  """
  def possible(body, foods) do
    table = Pairings.table()

    kinds =
      for {id, qty} <- body["stock"] || %{},
          food = foods[id],
          body["ratings"][id] != 1,
          info = Bands.info(food),
          Plates.role?(info.role),
          qty >= smallest(food, info),
          uniq: true,
          do: {info.band, info.family}

    of = fn band -> for {^band, family} <- kinds, do: family end
    good = fn a, b -> Pairings.score(table, a, b) >= 0 end

    plates =
      for p <- of.("P"), v <- of.("V"), good.(p, v), b <- [nil | of.("B")] do
        is_nil(b) or (good.(p, b) and good.(v, b))
      end

    Enum.count(plates, & &1) + length(of.("U"))
  end

  defp smallest(food, info), do: food |> Plates.sizes(info) |> Enum.min(fn -> 0 end)

  # The three products that weigh the most, energy first.
  defp name(pieces) do
    pieces
    |> Enum.sort_by(fn {food, _, qty} -> -(food["kcal"] || 0) * qty end)
    |> Enum.take(3)
    |> Enum.map_join(", ", fn {food, info, _} -> String.downcase(Bands.name(food, info)) end)
    |> then(&(String.upcase(String.first(&1)) <> String.slice(&1, 1..88//1)))
  end
end
