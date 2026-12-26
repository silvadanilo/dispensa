# The automatic menus compared with the real recipes. No Repo, network or model.
#
#   MIX_ENV=test mix run --no-start scripts/coverage.exs [ricette.json] [--update] [--all]
#
# Without a file the counts of test/fixtures/food_pairs.tsv are used. With the private
# list of the recipes (never in the repository) its counts are used instead, and
# --update writes them in the fixture. --seeds changes how many weeks are composed for
# each person and month (4), --all prints every row. About a minute on four cores.
alias Dispensa.{Bands, Breakfasts, Coverage, Kitchen, Menu, Pairings, Plates}

{opts, args} =
  OptionParser.parse!(System.argv(), strict: [update: :boolean, all: :boolean, seeds: :integer])

in_recipe =
  for {_, r} <- Kitchen.catalog("recipes"),
      {id, _} <- r["items"],
      i = index[id],
      into: MapSet.new(),
      do: i.role

preparations =
  Dispensa.DynamicRecipes.Preparations.all() |> Enum.flat_map(&Keyword.keys(&1.roles))

IO.puts(
  "Kinds without a place in the dishes that are composed (products, in a written recipe or not):"
)

usable
|> Enum.frequencies_by(& &1.role)
|> Enum.reject(fn {role, _} -> Plates.role?(role) or role in light end)
|> Enum.sort_by(&(-elem(&1, 1)))
|> Enum.each(fn {role, n} ->
  use =
    cond do
      role in preparations -> "dedicated preparation"
      role in in_recipe -> "recipe"
      true -> "NEVER"
    end

  IO.puts("  #{role} #{n} #{use}")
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

counts = if records, do: Coverage.count(records), else: Coverage.read()
# A list without amounts says nothing about proportions.
measured = if records, do: Coverage.ratios(records), else: %{}
ratios = if measured == %{}, do: Coverage.read_ratios(), else: measured

if opts[:update] do
  if args == [], do: raise("--update needs the file of the recipes")
  Coverage.write(counts)
  IO.puts("Scritto #{Coverage.fixture()}")

  if measured != %{} do
    Coverage.write_ratios(measured)
    IO.puts("Scritto #{Coverage.ratios_fixture()}")
  end
end

# The search of the app, not the short one of the tests.
Application.put_env(:dispensa, Menu, [])
Bands.start()
foods = Kitchen.catalog("catalog")
recipes = Kitchen.catalog("recipes")
kinds = Coverage.kinds(foods)
table = Pairings.table()

people = [
  %{},
  %{"stores" => ["Esselunga", "KoRo", "Lidl", "Tigros"]},
  %{"stores" => ["Lidl"], "only_stores" => true},
  %{"minutes" => "15"}
]

months = [~D[2027-01-11], ~D[2027-04-12], ~D[2027-07-12], ~D[2027-10-11]]
seeds = opts[:seeds] || 4

dishes =
  for(person <- people, monday <- months, seed <- 1..seeds, do: {person, monday, seed})
  |> Task.async_stream(
    fn {person, monday, seed} -> Coverage.week(person, seed, monday, foods, recipes) end,
    timeout: :infinity
  )
  |> Enum.flat_map(fn {:ok, dishes} -> dishes end)

show = fn title, rows, line ->
  limit = if opts[:all], do: length(rows), else: 8
  IO.puts("\n#{title}: #{length(rows)}")
  for row <- Enum.take(rows, limit), do: IO.puts("  " <> line.(row))
  if length(rows) > limit, do: IO.puts("  … altre #{length(rows) - limit} con --all")
end

one = &Float.round(&1 * 1.0, 1)
examples = fn names -> names |> Enum.uniq() |> Enum.take(2) |> Enum.join(" · ") end

IO.puts("#{counts.recipes} ricette, #{length(dishes)} pranzi e cene proposti")

show.("ASSURDE (proposte, quasi mai cucinate)", Coverage.absurd(dishes, counts), fn r ->
  "#{r.a} + #{r.b}: #{r.times} piatti, attese #{one.(r.expected)}, viste #{r.observed}. " <>
    examples.(r.names)
end)

show.(
  "MANCANTI (cucinate spesso, mai proposte)",
  Coverage.missing(dishes, counts, kinds, table),
  fn {n, a, b} ->
    "#{a} + #{b}: #{n} ricette, attese #{one.(Coverage.expected(counts, a, b))}"
  end
)

show.("PIATTI senza nessuna coppia vista in una ricetta", Coverage.unseen(dishes, counts), fn
  {main, names} ->
    "#{Enum.join(main, " + ")}: #{length(names)} #{if length(names) == 1, do: "volta", else: "volte"}. " <>
      examples.(names)
end)

show.(
  "Coppie comuni che nessun piatto può contenere",
  Coverage.unheld(counts, kinds, table),
  fn
    {n, a, b, :clash} -> "#{a} + #{b}: #{n} ricette, stonano in pairings.json"
    {n, a, b, :no_plate} -> "#{a} + #{b}: #{n} ricette, nessun piatto le tiene insieme"
  end
)

two = &:erlang.float_to_binary(&1 * 1.0, decimals: 2)

show.(
  "PROPORZIONI lontane dalle ricette (grammi da ricetta: secchi i cereali, cotti i legumi)",
  Coverage.disproportionate(dishes, ratios),
  fn r ->
    {low, middle, high} = r.band
    other = if r.b == "*", do: "il resto", else: r.b
    way = if r.way == :little, do: "poco", else: "tanto"

    plate =
      r.grams |> Enum.sort() |> Enum.map_join(", ", fn {f, g} -> "#{f} #{round(g)}" end)

    "#{way} #{r.a} su #{other}: #{r.times} piatti, #{two.(r.value)} contro " <>
      "#{two.(low)}–#{two.(high)} (mediana #{two.(middle)}, #{r.recipes} ricette). " <>
      "#{examples.(r.names)} [#{plate}]"
  end
)

judged = fn {a, b, e, o, score} ->
  "#{a} + #{b}: attese #{one.(e)}, viste #{o}, voto #{score}"
end

show.("Voti alti che quasi nessuno cucina", Coverage.favoured(counts, table), judged)
show.("Voti bassi su coppie che si cucinano", Coverage.avoided(counts, table), judged)

light = MapSet.new(Breakfasts.roles())

placeless =
  for {role, n} <-
        for({_, i} <- Bands.index(foods), i.eligible, do: i.role) |> Enum.frequencies(),
      n >= 10,
      not Plates.role?(role) and role not in light,
      do: "#{role} #{n}"

IO.puts("\nRuoli senza posto nei piatti composti: #{placeless |> Enum.sort() |> Enum.join(", ")}")
