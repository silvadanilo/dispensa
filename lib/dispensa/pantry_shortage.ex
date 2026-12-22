defmodule Dispensa.PantryShortage do
  @moduledoc """
  Explain an empty result when just one existing quantity prevents a meal.
  No offer, instructions or kitchen draft leave this diagnostic.
  """
  alias Dispensa.{Costs, DynamicRecipes, Kitchen, Planner, Portions, Stock}

  # Bound the cost even when a large pantry contains many tiny remainders.
  @checks 3

  def explain(body, week, foods, recipes, request, today) do
    %{key: {day, _} = key, mode: mode, skip: skip} = request
    hints = Costs.planning(body, foods, week, today)
    usable = Stock.on_day(body["stock"], day, hints)
    positive = Map.filter(usable, fn {_, qty} -> qty > 0 end)

    if map_size(positive) >= 2 and (is_nil(request.food) or Map.has_key?(positive, request.food)) do
      opts =
        Map.merge(hints, %{
          requested: [key],
          modes: %{key => mode},
          avoid: %{key => skip},
          use_food: request.food,
          max_total: request.max_total,
          seen: request[:seen]
        })

      # Look for techniques using these exact products regardless of dose.
      # Use the real expiry information above, before changing any quantity.
      capacity = Map.new(positive, fn {id, qty} -> {id, max(qty, 1000)} end)
      probe = %{body | "stock" => capacity}
      candidates = DynamicRecipes.expand(recipes, foods, probe, true, opts)

      candidates
      |> shortages(positive, request)
      |> Enum.take(@checks)
      |> Enum.find_value(fn {id, needed} ->
        stock = Map.put(positive, id, needed)
        adjusted = %{body | "stock" => stock}

        # Verify the exact threshold through the ordinary planner. It still
        # applies time, votes, availability, roles, rounding and locked meals.
        case Kitchen.stock_meal(adjusted, week, foods, recipes, request, today) do
          {:ok, %{items: %{^id => ^needed}, recipe: recipe}, _} ->
            if single_shortage(recipe, positive) == {id, needed} and is_nil(recipe["pairs"]) do
              %{id: id, have: positive[id], needed: needed, name: recipe["name"]}
            end

          _ ->
            nil
        end
      end)
    end
  end

  defp shortages(candidates, positive, %{key: {_, slot}} = request) do
    for {id, r} <- candidates,
        slot in (r["slots"] || []),
        id not in request.skip,
        Planner.fits_mode?(%{mode: r["mode"]}, request.mode),
        Planner.fits_total?(r["total"], request.max_total),
        is_nil(request.food) or Map.has_key?(r["items"], request.food),
        {food, _} = short <- [single_shortage(r, positive)],
        Map.has_key?(positive, food),
        uniq: true do
      short
    end
    |> Enum.sort_by(fn {id, needed} -> {1 - positive[id] / needed, id} end)
  end

  defp single_shortage(recipe, positive) do
    whole = recipe["whole"] || []
    fixed = recipe["pizza"] == true and is_nil(recipe["template"])

    missing =
      for {id, base} <- recipe["items"],
          minimum = if(fixed or id in whole, do: base, else: Portions.minimum(id, base)),
          (positive[id] || 0) < minimum,
          do: {id, minimum}

    case missing do
      [one] -> one
      _ -> nil
    end
  end
end
