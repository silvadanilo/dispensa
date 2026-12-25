# Which foods the menus never use. Run it when the catalogue grows:
#
#     mix run --no-start scripts/unused_foods.exs --weeks 24 --shops Esselunga,Tigros
#
# It needs no database, no network and no model. For each kind of food it says what
# to do: a kind without a card in `Dispensa.Functions` cannot enter a dish written
# by function, one with a card but in no dish may need a line in priv/schemes.json.
alias Dispensa.{Bands, Functions, Ideas, Kitchen, Kitchens, Menu, Schemes}

{opts, _} = OptionParser.parse!(System.argv(), strict: [weeks: :integer, shops: :string])
weeks = opts[:weeks] || 24
shops = String.split(opts[:shops] || "Esselunga,KoRo,Lidl,Tigros", ",", trim: true)

Application.put_env(:dispensa, Menu, [])
Bands.start()
foods = Kitchen.catalog("catalog")
recipes = Kitchen.catalog("recipes")
week = "2027-01-11"
today = Date.from_iso8601!(week)

sold =
  for {_, food, info} <- Functions.usable(foods),
      food["store"] in shops,
      info.band in ~w(P V B U),
      reduce: %{},
      do: (kinds -> Map.update(kinds, info.family, [info], &[info | &1]))

body = Kitchens.planned(Kitchen.initial(), %{"stores" => shops}, today, Kitchens.fields())

used =
  1..weeks
  |> Task.async_stream(
    fn seed ->
      body =
        body
        |> put_in(["weeks", week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})
        |> Kitchen.fill_missing(week, foods, recipes, today)

      known = Map.merge(recipes, body["recipes"])

      for {key, meal} <- Kitchen.meals(body, week),
          key =~ ~r/lunch|dinner/,
          {id, _} <- Kitchen.items(meal, known),
          do: Bands.info(foods[id]).family
    end,
    timeout: :infinity
  )
  |> Enum.flat_map(fn {:ok, families} -> families end)
  |> MapSet.new()

named =
  for idea <- Ideas.all() ++ Map.values(Schemes.all()),
      item <- idea["items"],
      choice <- [item | item["or"] || []],
      into: MapSet.new(),
      do: Bands.info(foods[choice["id"]]).family

never = sold |> Map.keys() |> Enum.reject(&(&1 in used)) |> Enum.sort()

IO.puts("Tipi di alimento in #{Enum.join(shops, ", ")}: #{map_size(sold)}")
IO.puts("Usati in #{weeks} settimane simulate: #{map_size(sold) - length(never)}")

for family <- never do
  functions = sold[family] |> Enum.flat_map(&Functions.of/1) |> Enum.uniq() |> Enum.sort()

  note =
    cond do
      functions == [] -> "nessuna scheda"
      family not in named -> "scheda #{Enum.join(functions, ", ")}, ma nessun piatto"
      true -> "ha dei piatti, non ancora di turno"
    end

  IO.puts("  #{family} (#{length(sold[family])} prodotti): #{note}")
end

IO.puts("\nRuoli di tutto il catalogo senza scheda, composti solo dal motore:")

for {role, ids} <- Functions.without() |> Enum.sort_by(&(-length(elem(&1, 1)))) do
  IO.puts("  #{role}: #{length(ids)} prodotti")
end
