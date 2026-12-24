# MIX_ENV=test mix run --no-start scripts/verify_menu.exs [--seeds 4]
# Whole weeks for made-up people, with the bundled catalogue and nothing at
# home. No Repo, network or user session. The tests search less than the app:
# here the search is the one of the app.
defmodule VerifyMenu do
  alias Dispensa.{Bands, Greens, Kitchen, Kitchens, Menu, Planner, Times}

  @today ~D[2027-01-11]
  @week "2027-01-11"

  @people [
    {"2.450 kcal, Esselunga e Tigros", %{}},
    {"2.100 kcal, Esselunga e Tigros", %{"kcal" => 2100, "protein" => 130}},
    {"2.450 kcal, solo Lidl", %{"stores" => ["Lidl"], "only_stores" => true}}
  ]

  def run(args) do
    {options, _} = OptionParser.parse!(args, strict: [seeds: :integer])
    seeds = options[:seeds] || 4
    Application.put_env(:dispensa, Menu, [])
    Bands.start()
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")

    for {name, change} <- @people do
      IO.puts("\n#{name}")

      weeks =
        1..seeds
        |> Task.async_stream(&week(&1, change, foods, recipes), timeout: :infinity)
        |> Enum.map(fn {:ok, week} -> week end)

      for week <- weeks, do: report("  seme #{week.seed}", week)
      report("  media", average(weeks))
    end
  end

  defp week(seed, change, foods, recipes) do
    body =
      Kitchen.initial()
      |> Kitchens.planned(change, @today)
      |> put_in(["weeks", @week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})

    {time, body} =
      :timer.tc(fn -> Kitchen.fill_missing(body, @week, foods, recipes, @today) end)

    known = Map.merge(recipes, body["recipes"])
    meals = for {key, meal} <- Kitchen.meals(body, @week), do: {key, Kitchen.items(meal, known)}

    need =
      for {_, items} <- meals, {id, q} <- items, reduce: %{} do
        need -> Map.update(need, id, q, &(&1 + q))
      end

    days = for day <- 0..6, do: day(meals, "#{day}-", foods)
    wanted = body["plan"]["days"]
    main = for {key, items} <- meals, main?(key), do: items |> Map.keys() |> Enum.sort()

    # Fresh vegetables among all, in the meals with little time and in the others.
    greens = fn hurry? ->
      kinds =
        for {key, items} <- meals,
            main?(key),
            [day, slot] = String.split(key, "-"),
            minutes = Times.limit(Kitchen.meal_mode(body, @week, {String.to_integer(day), slot})),
            Greens.hurry?(minutes) == hurry?,
            {id, _} <- items,
            info = Bands.info(foods[id]),
            info.band == "V",
            do: Greens.kind(foods[id], info)

      100 * Enum.count(kinds, &(&1 == :fresh)) / max(length(kinds), 1)
    end

    %{
      seed: seed,
      hurry: greens.(true),
      calm: greens.(false),
      meals: length(meals),
      products: map_size(need),
      packs: Enum.sum(for {id, q} <- need, do: packs(Bands.info(foods[id]), q)),
      left: Enum.sum(for {id, q} <- need, do: left(Bands.info(foods[id]), q)),
      dishes: main |> Enum.uniq() |> length(),
      week: 100 * abs(Enum.sum(for d <- days, do: d.kcal) / Enum.sum(wanted) - 1),
      day: 100 * Enum.max(for {d, goal} <- Enum.zip(days, wanted), do: abs(d.kcal / goal - 1)),
      protein: 100 * Enum.min(for d <- days, do: d.protein) / body["targets"]["protein"],
      ms: time / 1000
    }
  end

  defp day(meals, prefix, foods) do
    for {key, items} <- meals, String.starts_with?(key, prefix), reduce: %{kcal: 0, protein: 0} do
      sum ->
        totals = Planner.totals(foods, items)
        %{kcal: sum.kcal + totals.kcal, protein: sum.protein + totals.protein}
    end
  end

  defp main?(key), do: String.ends_with?(key, ["lunch", "dinner"])

  # Loose products, and those whose weight is unknown, count as one.
  defp packs(%{piece: nil}, _), do: 1
  defp packs(%{piece: piece}, q), do: ceil(Float.round(q / piece, 3))

  # What stays open at the end of the week and does not keep.
  defp left(%{perishable: true, piece: piece} = info, q) when is_number(piece),
    do: packs(info, q) * piece - q

  defp left(_, _), do: 0

  defp average(weeks) do
    for key <- Map.keys(hd(weeks)), into: %{} do
      {key, Enum.sum(Enum.map(weeks, & &1[key])) / length(weeks)}
    end
  end

  defp report(label, w) do
    IO.puts(
      "#{label}: #{n(w.meals)} pasti, #{n(w.products)} prodotti, #{n(w.packs)} confezioni, " <>
        "#{round(w.left)} g deperibili aperti, #{n(w.dishes)} piatti diversi su 14, " <>
        "settimana #{n(w.week)}%, giorno più lontano #{n(w.day)}%, " <>
        "proteine del giorno più basso #{round(w.protein)}%, " <>
        "verdura fresca #{round(w.hurry)}% con poco tempo e #{round(w.calm)}% con calma, " <>
        "#{round(w.ms)} ms"
    )
  end

  defp n(number), do: number |> Kernel.*(1.0) |> Float.round(1)
end

VerifyMenu.run(System.argv())
