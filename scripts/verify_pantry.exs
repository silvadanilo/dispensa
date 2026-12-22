# MIX_ENV=test mix run --no-start scripts/verify_pantry.exs [--misses] [--scale]
# Synthetic pantries derived from the bundled recipes. No connection or writes.
defmodule VerifyPantry do
  alias Dispensa.{Kitchen, Planner}

  @today ~D[2026-12-22]
  @week Kitchen.week_id(@today)

  def run do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    kitchen = Kitchen.initial()
    false = kitchen["targets"]["set"]

    for scenario <- [:full, :partial, :missing, :any_time] do
      results =
        for {id, r} <- Enum.sort(recipes),
            stock <- stocks(scenario, r["items"]) do
          slot = hd(r["slots"])
          mode = if scenario == :any_time, do: "any", else: r["mode"]
          meal = propose(Map.put(kitchen, "stock", stock), foods, recipes, slot, mode)

          if !meal && "--misses" in System.argv() do
            IO.inspect({id, mode, Map.keys(stock)}, label: "Nessuna proposta")
          end

          %{slot: slot, mode: mode, meal: meal}
        end

      found = Enum.filter(results, & &1.meal)
      variants = Enum.filter(found, & &1.meal["template"])

      IO.inspect(
        %{
          cases: length(results),
          covered: length(found),
          generated: length(variants),
          techniques: length(Enum.uniq_by(variants, & &1.meal["template"])),
          slots: summarize(results, :slot),
          modes: summarize(results, :mode)
        },
        label: to_string(scenario)
      )
    end

    if "--scale" in System.argv() do
      scale(kitchen, foods, recipes)
    end
  end

  # Stress the candidate limits using a deliberately unrealistic pantry.
  # Each product has abundant stock, including all compatible alternatives.
  defp scale(kitchen, foods, recipes) do
    alias Dispensa.DynamicRecipes
    alias DynamicRecipes.{Pantry, Templates}
    candidates = length(Templates.all()) + length(Pantry.extras())
    stock = Map.new(foods, fn {id, _} -> {id, 2000} end)
    b = Map.put(kitchen, "stock", stock)
    dishes = DynamicRecipes.candidates(foods, b, true)
    ^candidates = map_size(Enum.frequencies_by(Map.values(dishes), & &1["template"]))
    true = map_size(dishes) <= 12 * candidates
    IO.inspect({candidates, map_size(dishes)}, label: "Tecniche e varianti disponibili")

    for set <- [false, true] do
      body = put_in(b, ["targets", "set"], set)
      run = fn -> propose(body, foods, recipes, "lunch", "any") end
      result = run.()
      true = is_map(result)

      durations =
        for _ <- 1..11 do
          {time, ^result} = :timer.tc(run)
          time
        end

      median = Enum.at(Enum.sort(durations), 5)

      IO.inspect(Float.round(median / 1000, 1),
        label: "Pranzo, tutte le scorte, obiettivi #{set} (ms)"
      )
    end
  end

  defp summarize(rows, key) do
    for {value, group} <- Enum.group_by(rows, &Map.fetch!(&1, key)), into: %{} do
      {value, {Enum.count(group, & &1.meal), length(group)}}
    end
  end

  # Simulate one partly used serving, rounding up to a whole g or ml.
  defp stocks(:full, items), do: [items]
  defp stocks(:partial, items), do: [Map.new(items, fn {id, q} -> {id, ceil(q * 0.85)} end)]
  defp stocks(:any_time, items), do: stocks(:missing, items)
  defp stocks(:missing, items), do: for(id <- Map.keys(items), do: Map.delete(items, id))

  defp propose(body, foods, recipes, slot, mode) do
    key = {1, slot}
    change = {:swap, key, mode, true}

    case Kitchen.generate(body, @week, foods, recipes, change, @today) do
      {:ok, next} ->
        stock = body["stock"]
        ^stock = next["stock"]
        all = Map.merge(recipes, next["recipes"])
        meals = Kitchen.meals(next, @week)
        1 = map_size(meals)
        meal = Map.fetch!(meals, Kitchen.key(key))
        r = Map.fetch!(all, meal["id"])
        true = slot in r["slots"]
        true = Planner.fits_mode?(%{mode: r["mode"]}, mode)
        true = Planner.suggestible?(r, foods)
        true = Planner.stocked?(Kitchen.items(meal, all), stock)
        [] = Kitchen.shopping(meals, all, foods, stock)
        r

      {:error, _} ->
        nil
    end
  end
end

VerifyPantry.run()
