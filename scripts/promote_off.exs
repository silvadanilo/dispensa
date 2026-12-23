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
{foods, counts} = ArchiveCatalog.build(items, links, reviews, catalog)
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
    File.write!(path <> ".tmp", output)
    File.rename!(path <> ".tmp", path)

  ["--check"] ->
    if Jason.decode!(File.read!(path)) != foods, do: raise("Catalogo da rigenerare")

  [] ->
    IO.puts("Solo verifica. Aggiungi --write per aggiornare #{path}.")
end
