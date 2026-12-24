# MIX_ENV=test mix run --no-start scripts/verify_pantry.exs [--misses] [--scale] [--sparse] [--products] [--diagnose] [--additions] [--typical] [--validation] [--samples-only]
# Synthetic pantries derived from the bundled data. No connection or writes.
defmodule VerifyPantry do
  alias Dispensa.{DynamicRecipes, Kitchen, MealKind, Planner, Times}
  alias Dispensa.DynamicRecipes.{Composer, Ingredients, Pantry, Templates}

  @today ~D[2026-12-22]
  @week Kitchen.week_id(@today)

  def run do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    kitchen = Kitchen.initial()
    false = kitchen["targets"]["set"]
    diagnose? = "--diagnose" in System.argv()

    scenarios =
      if "--samples-only" in System.argv(), do: [], else: ~w(full partial missing any_time)a

    for scenario <- scenarios do
      cases =
        for {id, r} <- Enum.sort(recipes),
            stock <- stocks(scenario, r["items"]),
            do: {id, r, stock}

      results =
        parallel(cases, fn {id, r, stock} ->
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
        end)

      found = Enum.filter(results, & &1.meal)
      variants = Enum.filter(found, & &1.meal["template"])

      IO.inspect(
        %{
          cases: length(results),
          covered: length(found),
          generated: length(variants),
          techniques: length(Enum.uniq_by(variants, & &1.meal["template"])),
          kinds: kinds(results),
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

    # Samples never read while writing the grammar. Do not tune on them.
    if "--validation" in System.argv() do
      sparse(kitchen, foods, recipes, 5001..5200, true)
      typical(kitchen, foods, recipes, 6001..6200)
    end

    if "--typical" in System.argv(), do: typical(kitchen, foods, recipes, 1..200)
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
        parallel(seeds, fn seed ->
          stock = foods |> shuffled(seed) |> Enum.take(size) |> packs()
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
        end)

      report(rows, seeds, size, "Campione indipendente dal ricettario")

      if diagnose?, do: IO.inspect(Enum.frequencies_by(rows, & &1.reason), label: "Esiti")
    end
  end

  # A household does not own random products: it has something from each
  # shelf. The shelves read names only, never the roles of the generator.
  # The mix is an assumption, useful to compare versions, not a survey.
  @shelves [
    starch:
      {2,
       ~r/^(pasta|penne|spaghetti|fusilli|riso|basmati|farro|orzo|quinoa|cous ?cous|bulgur|pane|pan |gnocchi|patate|piadin|gallette|cracker)/iu},
    protein:
      {2,
       ~r/^(ceci|fagioli|lenticchie|cannellini|borlotti|piselli|edamame|tofu|tempeh|hummus|burger|falafel|polpett|cotolett|straccetti)/iu},
    vegetable:
      {1,
       ~r/(spinaci|broccol|zucchin|fagiolini|carot|insalat|pomodorini|funghi|champignon|carciof|minestr|verdur)/iu},
    breakfast:
      {1,
       ~r/^(yogurt|soia|bevanda|fiocchi|cereali|granola|muesli|cruesli|corn flakes|biscotti|fette)/iu},
    sweet:
      {1,
       ~r/^(banana|mela|mele|pere|arance|kiwi|lamponi|mandorle|noci|nocciole|datteri|confettura|crema)/iu},
    condiment:
      {1,
       ~r/^(olio|passata|polpa|pelati|sugo|pesto|salsa|tamari|succo di limone|lievito|olive|tahin)/iu}
  ]

  defp typical(kitchen, foods, recipes, seeds) do
    for servings <- [1, 2] do
      rows =
        parallel(seeds, fn seed ->
          order = shuffled(foods, seed)

          stock =
            for({_, {count, name}} <- @shelves, do: pick(order, name, count * servings))
            |> List.flatten()
            |> packs()

          body = Map.put(kitchen, "stock", stock)

          meals =
            for slot <- Kitchen.slots(),
                do: %{slot: slot, meal: propose(body, foods, recipes, slot, "any")}

          %{meals: meals, reason: if(Enum.any?(meals, & &1.meal), do: :covered)}
        end)

      report(rows, seeds, 8 * servings, "Dispensa con un prodotto per ripiano")
    end
  end

  defp pick(order, name, count) do
    order |> Enum.filter(fn {_, f} -> f["name"] =~ name end) |> Enum.take(count)
  end

  defp shuffled(foods, seed),
    do: Enum.sort_by(foods, fn {id, _} -> {:erlang.phash2({seed, id}), id} end)

  defp packs(products), do: Map.new(products, fn {id, f} -> {id, f["pack"] || 250} end)

  defp report(rows, seeds, size, label) do
    meals = Enum.flat_map(rows, & &1.meals)

    IO.inspect(
      %{
        first_seed: seeds.first,
        products: size,
        kitchens: length(rows),
        at_least_one: Enum.count(rows, &(&1.reason == :covered)),
        complete_meal:
          Enum.count(rows, fn row ->
            Enum.any?(row.meals, &(&1.meal && &1.meal["kind"] == :complete))
          end),
        slots: summarize(meals, :slot),
        kinds: kinds(meals)
      },
      label: label
    )
  end

  # Complete meals, light meals, breakfasts and snacks are counted apart.
  # `composed` tells how many proposals come from the grammar.
  defp kinds(rows) do
    found = for %{meal: meal} <- rows, meal, do: meal

    found
    |> Enum.frequencies_by(& &1["kind"])
    |> Map.put(:composed, Enum.count(found, & &1["composed"]))
  end

  defp parallel(items, fun) do
    items
    |> Task.async_stream(fun, timeout: :infinity, ordered: true)
    |> Enum.map(fn {:ok, result} -> result end)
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
    families = techniques()

    checks =
      parallel(families, fn t ->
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
      end)

    IO.inspect({length(families), Enum.sum(checks)}, label: "Tecniche e aggiunte controllate")
  end

  defp subsets([]), do: [[]]
  defp subsets([head | tail]), do: for(rest <- subsets(tail), x <- [[], [head]], do: x ++ rest)

  # Force one recognized product at a time in a very full pantry.
  # No curated fallback, so the role and candidate caps are exercised.
  defp products(kitchen, foods) do
    ids = Enum.sort(recognized(foods))

    body = Map.put(kitchen, "stock", Map.new(foods, fn {id, _} -> {id, 2000} end))

    offered =
      parallel(ids, fn id ->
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

    missing = for {id, false} <- Enum.zip(ids, offered), do: id

    IO.inspect(%{recognized: length(ids), missing: missing}, label: "Prodotto da usare")
  end

  defp techniques, do: Templates.all() ++ Pantry.extras() ++ Composer.all()

  # Stress the candidate limits using a deliberately unrealistic pantry.
  # Each product has abundant stock, including all compatible alternatives.
  defp scale(kitchen, foods, recipes) do
    candidates = length(techniques())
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
    # Kitchen.generate/6 turns the old modes into a deadline. An instant
    # dish also fits an unrestricted "cook" slot.
    true = Planner.fits_total?(r["total"], Times.limit(mode))
    true = Planner.suggestible?(r, foods)
    true = Planner.stocked?(Kitchen.items(meal, all), stock)
    [] = Kitchen.shopping(meals, all, foods, stock)
    macros = Planner.totals(foods, Kitchen.items(meal, all))
    Map.put(r, "kind", MealKind.of(slot, macros))
  end
end

VerifyPantry.run()
