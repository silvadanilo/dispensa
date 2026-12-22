# MIX_ENV=test mix run --no-start scripts/verify_recipes.exs [--stores] [--scale] [--validation]
# Only bundled data and synthetic kitchens. No Repo, network or user session.
defmodule VerifyRecipes do
  alias Dispensa.{DynamicRecipes, Kitchen, Planner, Stores}

  @shops ~w(Esselunga Lidl Tigros)
  @modes ~w(any instant express cook)
  @start ~D[2026-12-21]
  @targets [{1800, 90, 60}, {2400, 130, 80}, {3000, 150, 100}]

  def run do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    body = Kitchen.initial()
    candidates = DynamicRecipes.candidates(foods, body)
    IO.inspect({map_size(foods), map_size(recipes)}, label: "Prodotti e ricette curate")
    IO.inspect(Enum.frequencies_by(Map.values(candidates), & &1["template"]), label: "Varianti")

    products = ingredient_ids(candidates)
    extra = MapSet.difference(products, ingredient_ids(recipes))

    IO.inspect({MapSet.size(products), MapSet.size(extra)},
      label: "Prodotti nelle varianti e quanti mancano nelle ricette curate"
    )

    IO.inspect(median_ms(fn -> DynamicRecipes.candidates(foods, body) end),
      label: "Varianti (ms)"
    )

    kitchen = Map.put(body, "stores", %{"strict" => true, "preferred" => @shops})

    verify(body, foods, recipes, @shops, @start, @targets)

    if "--validation" in System.argv() do
      IO.puts("Secondo campione · 4 profili, 4 settimane, 4 catene")

      verify(body, foods, recipes, @shops ++ ["KoRo"], ~D[2027-03-08], [
        {1650, 83, 55},
        {2150, 95, 78},
        {2650, 158, 85},
        {3200, 165, 108}
      ])
    end

    for adaptive <- [false, true] do
      input = put_in(kitchen, ["targets", "set"], adaptive)

      time =
        median_ms(fn ->
          Kitchen.generate(input, Kitchen.week_id(@start), foods, recipes, :all, @start)
        end)

      IO.inspect(time, label: "Settimana (ms), porzioni adattive #{adaptive}")
    end

    if "--stores" in System.argv(), do: stores(body, foods, recipes)
    if "--scale" in System.argv(), do: scale(body, foods)
  end

  defp verify(body, foods, recipes, shops, start, profiles) do
    kitchen = Map.put(body, "stores", %{"strict" => true, "preferred" => shops})

    for mode <- @modes do
      plans =
        for(
          {energy, protein, fat} <- profiles,
          offset <- 0..3,
          do: {energy, protein, fat, offset}
        )
        |> Task.async_stream(
          fn {energy, protein, fat, offset} ->
            week = Date.add(start, offset * 7) |> Date.to_iso8601()

            targets =
              Map.merge(kitchen["targets"], %{
                "kcal" => energy,
                "protein" => protein,
                "fat" => fat,
                "carbs" => (energy - 9 * fat - 4 * protein) / 4,
                "set" => true
              })

            input = Map.put(kitchen, "targets", targets)
            {:ok, next} = Kitchen.generate(input, week, foods, recipes, {:week, mode}, start)
            check(next, week, foods, recipes, mode, shops)
          end,
          timeout: :infinity
        )
        |> Enum.map(fn {:ok, plan} -> plan end)

      IO.inspect(
        %{
          menus: length(plans),
          distinct: range(plans, :distinct),
          dynamic: range(plans, :dynamic),
          families: range(plans, :families),
          label_gap_kcal_per_day: mean(plans, :label_gap),
          fibre_kcal_per_day: mean(plans, :fibre_kcal),
          kcal_error_pct: mean(plans, :kcal_error),
          protein_error_pct: mean(plans, :protein_error),
          carbs_error_pct: mean(plans, :carbs_error),
          carbs_with_fibre_error_pct: mean(plans, :fibre_carbs_error),
          fat_error_pct: mean(plans, :fat_error)
        },
        label: mode
      )

      days = Enum.flat_map(plans, & &1.daily)

      IO.inspect(
        %{
          days: length(days),
          kcal_error_pct: mean(days, :kcal_error),
          protein_error_pct: mean(days, :protein_error),
          carbs_error_pct: mean(days, :carbs_error),
          carbs_with_fibre_error_pct: mean(days, :fibre_carbs_error),
          fat_error_pct: mean(days, :fat_error),
          same_dynamic_main: Enum.count(days, & &1.same_main),
          same_lead_product: Enum.count(days, & &1.same_lead),
          same_lead_across_techniques: Enum.count(days, & &1.shared_lead)
        },
        label: mode <> " (giorni)"
      )
    end
  end

  # Synthetic duplicates deliberately exercise the expensive, compatible path.
  # The real catalogue would screen duplicates before accepting discoveries.
  defp scale(body, foods) do
    inputs =
      foods
      |> DynamicRecipes.Ingredients.group(%{})
      |> Map.values()
      |> List.flatten()
      |> Enum.uniq_by(fn {f, _} -> f["id"] end)

    for copies <- [4, 40] do
      synthetic =
        for {f, _} <- inputs, n <- 1..copies, into: foods do
          id = "sample-#{n}-#{f["id"]}"
          {id, Map.put(f, "id", id)}
        end

      expected = DynamicRecipes.candidates(synthetic, body)
      true = map_size(expected) <= 12 * length(DynamicRecipes.Templates.all())
      ms = median_ms(fn -> ^expected = DynamicRecipes.candidates(synthetic, body) end)

      IO.inspect({map_size(synthetic), map_size(expected), ms},
        label: "Prova sintetica (prodotti, varianti, ms)"
      )
    end
  end

  defp stores(body, foods, recipes) do
    week = Kitchen.week_id(@start)

    IO.puts(
      "Filtro esclusivo, pasti su 28 e piatti distinti. Ordine: " <> Enum.join(@modes, ", ")
    )

    for shop <- Stores.retailers() do
      kitchen = Map.put(body, "stores", %{"strict" => true, "preferred" => [shop]})

      counts =
        for mode <- @modes do
          {:ok, next} = Kitchen.generate(kitchen, week, foods, recipes, {:week, mode}, @start)
          meals = Kitchen.meals(next, week)
          all = Map.merge(recipes, next["recipes"])
          dishes = audit(meals, foods, all, mode, [shop])
          for day <- 0..6, do: Map.fetch!(meals, Kitchen.key({day, "breakfast"}))
          ^next = Kitchen.fill_missing(next, week, foods, recipes, @start)
          "#{map_size(meals)} (#{length(Enum.uniq_by(dishes, & &1["id"]))})"
        end

      IO.puts(shop <> "  " <> Enum.join(counts, " / "))
    end
  end

  defp ingredient_ids(recipes) do
    recipes |> Enum.flat_map(fn {_, r} -> Map.keys(r["items"]) end) |> MapSet.new()
  end

  defp audit(meals, foods, recipes, mode, shops) do
    for {key, meal} <- meals do
      [_, slot] = String.split(key, "-", parts: 2)
      recipe = Map.fetch!(recipes, meal["id"])
      true = slot in recipe["slots"]

      true =
        mode in ["any", recipe["mode"]] or (mode == "express" and recipe["mode"] == "instant")

      true = Planner.suggestible?(recipe, foods)
      [] = Stores.outside_items(Kitchen.items(meal, recipes), foods, shops)
      recipe
    end
  end

  defp check(body, week, foods, recipes, mode, shops) do
    recipes = Map.merge(recipes, body["recipes"])
    meals = Kitchen.meals(body, week)
    28 = map_size(meals)
    dishes = audit(meals, foods, recipes, mode, shops)

    totals = totals(foods, Kitchen.sum(meals, recipes))
    dynamic = Enum.filter(dishes, & &1["template"])

    daily =
      for day <- 0..6 do
        day_meals =
          for slot <- Kitchen.slots(), into: %{} do
            {slot, Map.fetch!(meals, Kitchen.key({day, slot}))}
          end

        lunch = recipes[day_meals["lunch"]["id"]]["template"]
        dinner = recipes[day_meals["dinner"]["id"]]["template"]
        # Compare actual servings, counting the highest energy contribution.
        lead = fn slot ->
          Kitchen.items(day_meals[slot], recipes)
          |> Enum.max_by(fn {id, q} -> {foods[id]["kcal"] * q, id} end)
          |> elem(0)
        end

        totals = totals(foods, Kitchen.sum(day_meals, recipes))
        same_lead = lead.("lunch") == lead.("dinner")

        Map.merge(errors(totals, body["targets"], 1), %{
          same_main: lunch != nil and lunch == dinner,
          same_lead: same_lead,
          shared_lead: same_lead and lunch != nil and dinner != nil and lunch != dinner
        })
      end

    # The synthetic profiles allocate all energy to three macros.
    # Catalogue energy is independent. Measure the signed difference
    # without changing any label, servings or preferences.
    macro_energy = 4 * (totals.protein + totals.carbs) + 9 * totals.fat

    Map.merge(errors(totals, body["targets"], 7), %{
      daily: daily,
      label_gap: (totals.kcal - macro_energy) / 7,
      fibre_kcal: 2 * totals.fibre / 7,
      distinct: length(Enum.uniq_by(dishes, & &1["id"])),
      dynamic: length(dynamic),
      families: length(Enum.uniq_by(dynamic, & &1["template"]))
    })
  end

  # Missing fibre counts as zero: the energy it explains is a lower bound.
  defp totals(foods, items) do
    fibre =
      for {id, q} <- items, reduce: 0.0, do: (sum -> sum + (foods[id]["fiber"] || 0) * q / 100)

    Map.put(Planner.totals(foods, items), :fibre, fibre)
  end

  # Labels count 2 kcal per gram of fibre. The carbohydrate target is the
  # energy left by protein and fat at 4 kcal per gram, so two grams of fibre
  # take the place of one gram of carbohydrate.
  defp errors(totals, targets, days) do
    %{
      kcal_error: abs(totals.kcal / (days * targets["kcal"]) - 1) * 100,
      protein_error: abs(totals.protein / (days * targets["protein"]) - 1) * 100,
      carbs_error: abs(totals.carbs / (days * targets["carbs"]) - 1) * 100,
      fibre_carbs_error:
        abs((totals.carbs + totals.fibre / 2) / (days * targets["carbs"]) - 1) * 100,
      fat_error: abs(totals.fat / (days * targets["fat"]) - 1) * 100
    }
  end

  defp range(rows, key), do: Enum.min_max(Enum.map(rows, &Map.fetch!(&1, key)))

  defp mean(rows, key),
    do: Float.round(Enum.sum(Enum.map(rows, &Map.fetch!(&1, key))) / length(rows), 2)

  defp median_ms(fun) do
    fun.()
    samples = for _ <- 1..11, do: elem(:timer.tc(fun), 0)
    Float.round(Enum.at(Enum.sort(samples), 5) / 1000, 1)
  end
end

VerifyRecipes.run()
