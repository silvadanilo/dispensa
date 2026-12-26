# What the automatic menus cannot compose, whatever the search does. Read-only.
#
#   MIX_ENV=test mix run --no-start scripts/coverage.exs [ricette-vere.json]
#
# Without a file: the kinds of food with many products and no place in any automatic
# dish. With the list of the real recipes (never in the repository): the pairs of foods
# that are common there and that no plate can hold, with the reason.
alias Dispensa.{Bands, Breakfasts, Kitchen, Pairings, Planner, Plates}

Bands.start()
foods = Kitchen.catalog("catalog")
index = Bands.index(foods)
table = Pairings.table()
usable = for {id, f} <- foods, i = index[id], i.eligible, Planner.suggestible_food?(id, f), do: i
light = MapSet.new(Breakfasts.roles())

in_recipe =
  for {_, r} <- Kitchen.catalog("recipes"),
      {id, _} <- r["items"],
      i = index[id],
      into: MapSet.new(),
      do: i.role

IO.puts(
  "Kinds without a place in the dishes that are composed (products, in a written recipe or not):"
)

usable
|> Enum.frequencies_by(& &1.role)
|> Enum.reject(fn {role, _} -> Plates.role?(role) or role in light end)
|> Enum.sort_by(&(-elem(&1, 1)))
|> Enum.each(fn {role, n} ->
  IO.puts("  #{role} #{n} #{if role in in_recipe, do: "recipe", else: "NEVER"}")
end)

with [file | _] <- System.argv() do
  places =
    for i <- usable, i.band in ~w(P V B T U), Plates.role?(i.role), reduce: %{} do
      acc -> Map.update(acc, i.family, MapSet.new([i]), &MapSet.put(&1, i))
    end

  dishes =
    for %{"kind" => kind, "taste" => "savoury"} = r <- file |> File.read!() |> Jason.decode!(),
        kind in ~w(piatto insalata),
        do: Enum.uniq(r["forms"])

  alone = dishes |> List.flatten() |> Enum.frequencies()
  pairs = for d <- dishes, a <- d, b <- d, a < b, do: {a, b}

  reason = fn a, b ->
    cond do
      Pairings.score(table, a, b) <= -2 -> "they clash in pairings.json"
      Enum.any?(for x <- places[a], y <- places[b], do: Plates.together?(x, y, table)) -> nil
      true -> "no plate holds both"
    end
  end

  rows =
    for {{a, b}, n} <- Enum.frequencies(pairs),
        n >= 10,
        is_map_key(places, a) and is_map_key(places, b),
        n * length(dishes) >= 1.3 * alone[a] * alone[b],
        do: {n, a, b, reason.(a, b)}

  missing = Enum.filter(rows, &elem(&1, 3))
  IO.puts("\nCommon pairs: #{length(rows)}, without a place: #{length(missing)}")
  for {n, a, b, why} <- Enum.sort(missing, :desc), do: IO.puts("  #{n} #{a} + #{b}: #{why}")
end
