alias Dispensa.Discovery.ArchiveCatalog

[input | opts] = System.argv()
path = "priv/products/off_auto.json"

catalog =
  for file <- ["priv/catalog.json" | Path.wildcard("priv/products/*.json")],
      file != path,
      food <- Jason.decode!(File.read!(file)),
      into: %{},
      do: {food["id"], food}

%{"items" => items} =
  "priv/discovery/off-20261222.json.gz" |> File.read!() |> :zlib.gunzip() |> Jason.decode!()

links = Jason.decode!(File.read!("priv/discovery/off-shops-20261222.json"))
codes = MapSet.new(items, & &1["code"])
12_563 = length(items)
12_563 = MapSet.size(codes)

reviews =
  for line <- File.stream!(input),
      %{"barcode" => code, "raw" => raw} = Jason.decode!(line),
      MapSet.member?(codes, code),
      reduce: %{} do
    acc ->
      if Map.has_key?(acc, code) or code != raw["code"],
        do: raise("Dati OFF discordanti: #{code}")

      Map.put(acc, code, raw)
  end

12_563 = map_size(reviews)
{foods, results} = ArchiveCatalog.audit(items, links, reviews, catalog)
counts = Enum.frequencies_by(Map.values(results), & &1.status)
IO.inspect(counts, label: "Esito delle 12.563 schede")
IO.inspect(Enum.frequencies_by(foods, & &1["evidence"]), label: "Evidenza")
IO.inspect(Enum.count(foods, & &1["unit_inferred"]), label: "Unità dedotta")
IO.inspect(Enum.count(foods, &(&1["brand"] == "")), label: "Marca assente")
IO.inspect(Enum.count(foods, &is_nil(&1["pack"])), label: "Formato sconosciuto")
IO.inspect(Enum.count(foods, &is_number(&1["drained_g"])), label: "Peso sgocciolato")
IO.inspect(Enum.frequencies(Enum.flat_map(foods, &Dispensa.Stores.outlets/1)), label: "Negozi")
IO.inspect(Enum.frequencies_by(foods, &Dispensa.Bands.info(&1).role), label: "Ruoli")
output = "[\n" <> Enum.map_join(foods, ",\n", &Jason.encode!/1) <> "\n]\n"

case opts do
  ["--write"] ->
    # A newly recognised duplicate must never silently displace an ID that
    # can already be in someone's stock, diary or votes.
    if File.exists?(path) do
      kept = MapSet.new(foods, & &1["id"])
      missing = for f <- Jason.decode!(File.read!(path)), f["id"] not in kept, do: f["id"]

      if missing != [],
        do: raise("Verifica i codici rimossi prima di rigenerare: #{inspect(missing)}")
    end

    File.write!(path <> ".tmp", output)
    File.rename!(path <> ".tmp", path)
    Dispensa.Culinary.audit_batch!(path)

  ["--check"] ->
    if Jason.decode!(File.read!(path)) != foods, do: raise("Catalogo da rigenerare")

  ["--audit", destination] ->
    by_code = Map.new(Map.values(catalog), &{&1["barcode"], &1})

    by_code =
      Enum.reduce(foods, by_code, &Map.put(&2, String.replace_prefix(&1["id"], "off-", ""), &1))

    lines =
      for item <- Enum.sort_by(items, & &1["code"]) do
        code = item["code"]
        raw = Map.fetch!(reviews, code)
        food = by_code[code]
        # These are observations on the source, not additional vetoes.
        missing =
          for key <- ~w(brand unit pack ingredients kcal protein fat carbs),
              item[key] in [nil, ""],
              do: key

        entry =
          Map.merge(Map.fetch!(results, code), %{
            code: code,
            name: item["name"],
            brand: item["brand"],
            missing: missing,
            warning: item["reason"],
            unknown: raw["unknown_ingredients_n"],
            mark: Dispensa.Discovery.ArchiveForms.mark(raw["labels_tags"] || []),
            conflict: Dispensa.Discovery.Screen.conflicting?(raw),
            quality: raw["data_quality_errors_tags"] || [],
            role: food && Dispensa.Bands.info(food).role,
            inferred: food["unit_inferred"] == true,
            reading: food["nutrition_note"],
            source: "https://it.openfoodfacts.org/product/" <> code
          })

        [entry |> Enum.sort() |> Jason.OrderedObject.new() |> Jason.encode!(), "\n"]
      end

    File.write!(destination, lines)

  [] ->
    IO.puts("Solo verifica. Aggiungi --write per aggiornare #{path}.")
end
