# MIX_ENV=test mix run --no-start scripts/verify_pantry.exs [--misses] [--scale] [--sparse] [--products] [--diagnose] [--additions]
# Synthetic pantries derived from the bundled data. No connection or writes.
defmodule VerifyPantry do
  alias Dispensa.{DynamicRecipes, Kitchen, Planner}
  alias Dispensa.DynamicRecipes.{Ingredients, Pantry, Templates}

  @today ~D[2026-12-22]
  @week Kitchen.week_id(@today)

  def run do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    kitchen = Kitchen.initial()
    false = kitchen["targets"]["set"]
    diagnose? = "--diagnose" in System.argv()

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

          reason =
            if diagnose? and scenario == :missing and is_nil(meal),
              do: diagnose(kitchen, foods, recipes, slot, mode, stock)

          %{slot: slot, mode: mode, meal: meal, reason: reason}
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

      if diagnose? and scenario == :missing do
        results
        |> Enum.reject(& &1.meal)
        |> Enum.frequencies_by(& &1.reason)
        |> IO.inspect(label: "Prove sui casi senza proposta")
      end
    end

    if "--scale" in System.argv(), do: scale(kitchen, foods, recipes)

    if "--sparse" in System.argv() or diagnose?,
      do: sparse(kitchen, foods, recipes, 1..100, diagnose?)

    if diagnose?, do: sparse(kitchen, foods, recipes, 1001..1100, true)
    if "--products" in System.argv(), do: products(kitchen, foods)
    if "--additions" in System.argv(), do: additions(kitchen, foods)
  end

  # Counterfactuals for synthetic failures only. Keep the product IDs
  # and meal slot fixed. Do not treat a successful retry as coverage.
  defp diagnose(kitchen, foods, recipes, slot, mode, stock) do
    available = Map.put(kitchen, "stock", stock)
    more = Map.put(kitchen, "stock", abundant(stock))
    time = propose(available, foods, recipes, slot, "any")
    quantity = propose(more, foods, recipes, slot, mode)

    cond do
      time && quantity -> :either
      time -> :time
      quantity -> :quantity
      propose(more, foods, recipes, slot, "any") -> :both
      map_size(stock) < 2 -> :one_product
      true -> :no_match
    end
  end

  defp abundant(stock), do: Map.new(stock, fn {id, q} -> {id, max(q, 2000)} end)

  # Take nested samples directly from all catalogue IDs, independent
  # of the recipe book. For loose foods assume a synthetic 250 g/ml.
  defp sparse(kitchen, foods, recipes, seeds, diagnose?) do
    known =
      for {_, r} <- recipes,
          is_map(r["pantry"]),
          {id, _} <- r["items"],
          into: MapSet.new(recognized(foods)),
          do: id

    for size <- [8, 16, 32] do
      rows =
        for seed <- seeds do
          stock =
            foods
            |> Enum.sort_by(fn {id, _} -> {:erlang.phash2({seed, id}), id} end)
            |> Enum.take(size)
            |> Map.new(fn {id, f} -> {id, f["pack"] || 250} end)

          body = Map.put(kitchen, "stock", stock)

          meals =
            for slot <- Kitchen.slots(),
                do: %{slot: slot, meal: propose(body, foods, recipes, slot, "any")}

          reason =
            cond do
              Enum.any?(meals, & &1.meal) ->
                :covered

              not diagnose? ->
                :unknown

              Enum.count(stock, fn {id, _} -> id in known end) < 2 ->
                :few_recognized

              true ->
                more = Map.put(body, "stock", abundant(stock))

                if Enum.any?(Kitchen.slots(), &propose(more, foods, recipes, &1, "any")),
                  do: :quantity,
                  else: :no_match
            end

          %{meals: meals, reason: reason}
        end

      IO.inspect(
        %{
          first_seed: seeds.first,
          products: size,
          kitchens: length(rows),
          at_least_one: Enum.count(rows, &(&1.reason == :covered)),
          slots: summarize(Enum.flat_map(rows, & &1.meals), :slot)
        },
        label: "Campione indipendente dal ricettario"
      )

      if diagnose?, do: IO.inspect(Enum.frequencies_by(rows, & &1.reason), label: "Esiti")
    end
  end

  defp recognized(foods) do
    for {_, products} <- Ingredients.group(foods, %{}, true),
        {food, _} <- products,
        uniq: true,
        do: food["id"]
  end

  # For one variant per technique find the smallest still usable sets
  # of its ingredients. An extra product should not make them unusable.
  # This checks feasibility, not the ranking or identity of the winner.
  defp additions(kitchen, foods) do
    ids = Enum.sort(recognized(foods))
    stock = Map.new(ids, &{&1, 2000})
    all = DynamicRecipes.candidates(foods, Map.put(kitchen, "stock", stock), true)
    families = Templates.all() ++ Pantry.extras()

    checks =
      for t <- families do
        sample =
          all
          |> Map.values()
          |> Enum.filter(&(&1["template"] == t.id))
          |> Enum.min_by(& &1["id"])

        key = {1, hd(t.slots)}
        opts = %{requested: [key], modes: %{key => t.mode}}

        feasible = fn amounts ->
          body = Map.put(kitchen, "stock", amounts)
          recipes = DynamicRecipes.candidates(foods, body, true, opts)
          Enum.any?(recipes, fn {_, r} -> r["template"] == t.id end)
        end

        valid =
          for subset <- subsets(Enum.sort(sample["items"])),
              length(subset) >= 2,
              amounts = Map.new(subset),
              feasible.(amounts),
              do: amounts

        true = valid != []

        minimal =
          Enum.reject(valid, fn amounts ->
            Enum.any?(valid, fn other ->
              other != amounts and Map.take(amounts, Map.keys(other)) == other
            end)
          end)

        for amounts <- minimal, id <- ids, not is_map_key(amounts, id), reduce: 0 do
          count ->
            unless feasible.(Map.put(amounts, id, 2000)) do
              raise "Tecnica persa con una scorta in più: #{inspect({t.id, amounts, id})}"
            end

            count + 1
        end
      end

    IO.inspect({length(families), Enum.sum(checks)}, label: "Tecniche e aggiunte controllate")
  end

  defp subsets([]), do: [[]]
  defp subsets([head | tail]), do: for(rest <- subsets(tail), x <- [[], [head]], do: x ++ rest)

  # Force one recognized product at a time in a very full pantry.
  # No curated fallback, so the role and candidate caps are exercised.
  defp products(kitchen, foods) do
    ids = Enum.sort(recognized(foods))

    body = Map.put(kitchen, "stock", Map.new(foods, fn {id, _} -> {id, 2000} end))

    missing =
      Enum.reject(ids, fn id ->
        Enum.any?(~w(lunch breakfast snack dinner), fn slot ->
          case Kitchen.stock_meal(body, @week, foods, %{}, {{1, slot}, "any", [], id}, @today) do
            {:ok, offer, draft} ->
              true = Map.fetch!(offer.items, id) > 0

              true =
                offer.items ==
                  Kitchen.items(Kitchen.meals(draft, @week)["1-#{slot}"], draft["recipes"])

              check(body, draft, foods, %{}, slot, "any")

            {:error, :unavailable} ->
              false
          end
        end)
      end)

    IO.inspect(%{recognized: length(ids), missing: missing}, label: "Prodotto da usare")
  end

  # Stress the candidate limits using a deliberately unrealistic pantry.
  # Each product has abundant stock, including all compatible alternatives.
  defp scale(kitchen, foods, recipes) do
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
      {:ok, next} -> check(body, next, foods, recipes, slot, mode)
      {:error, _} -> nil
    end
  end

  defp check(body, next, foods, recipes, slot, mode) do
    stock = body["stock"]
    ^stock = next["stock"]
    all = Map.merge(recipes, next["recipes"])
    meals = Kitchen.meals(next, @week)
    1 = map_size(meals)
    meal = Map.fetch!(meals, Kitchen.key({1, slot}))
    r = Map.fetch!(all, meal["id"])
    true = slot in r["slots"]
    true = Planner.fits_mode?(%{mode: r["mode"]}, mode)
    true = Planner.suggestible?(r, foods)
    true = Planner.stocked?(Kitchen.items(meal, all), stock)
    [] = Kitchen.shopping(meals, all, foods, stock)
    r
  end
end

VerifyPantry.run()
