# The "off" part of priv/storage.json, from Open Food Facts answers.
#
#     mix run --no-start scripts/storage.exs codes > codes.json
#     python3 -I scripts/storage.py fetch codes.json DIR
#     mix run --no-start scripts/storage.exs build DIR
#
# The rules are in Dispensa.Storage. Codes absent from the input keep their
# value; "reviewed" is written by hand and never touched.

path = "priv/storage.json"

case System.argv() do
  ["codes"] ->
    first = ~r/verdur|legum|zupp|minestr|vellutat|ceci|fagiol|lenticch|pisell|edamame|spinac/iu

    Dispensa.Catalog.load()
    |> Map.values()
    |> Enum.filter(&is_binary(&1["barcode"]))
    |> Enum.sort_by(&{not Regex.match?(first, &1["name"]), &1["barcode"]})
    |> Enum.map(& &1["barcode"])
    |> Enum.uniq()
    |> Jason.encode!()
    |> IO.puts()

  ["build", folder] ->
    old = path |> File.read!() |> Jason.decode!()

    # Extracts already in the repository, then the downloaded answers.
    tags =
      "priv/discovery/menu_tags.json"
      |> File.read!()
      |> Jason.decode!()
      |> Enum.map(fn {code, [name, _, categories]} ->
        {code, %{"product_name" => name, "categories_tags" => categories}}
      end)

    extract =
      "priv/discovery/off-20261222.json.gz"
      |> File.read!()
      |> :zlib.gunzip()
      |> Jason.decode!()
      |> Map.fetch!("items")
      |> Enum.map(
        &{&1["code"],
         %{"product_name" => &1["product_name"], "categories_tags" => &1["alerts"] || []}}
      )

    pages =
      for file <- Path.wildcard(Path.join(folder, "*.json")),
          p <- Jason.decode!(File.read!(file))["products"] || [],
          do: {p["code"], p}

    singles =
      for file <- Path.wildcard(Path.join(folder, "*.jsonl")),
          line <- File.stream!(file),
          # The last line may still be in writing.
          {:ok, %{"asked" => code, "product" => %{} = p}} <- [Jason.decode(line)],
          do: {code, p}

    # A later answer for the same code replaces the earlier ones.
    answers = Map.new(tags ++ extract ++ pages ++ singles)

    off =
      Enum.reduce(answers, old["off"], fn {code, p}, off ->
        case Dispensa.Storage.from_off(p) do
          nil -> Map.delete(off, code)
          value -> Map.put(off, code, value)
        end
      end)

    # Only the codes of bundled products.
    known =
      for file <- ["priv/catalog.json" | Path.wildcard("priv/products/*.json")],
          %{"barcode" => code} <- Jason.decode!(File.read!(file)),
          into: MapSet.new(),
          do: code

    lines = fn map ->
      map
      |> Enum.sort()
      |> Enum.map_join(",\n", fn {key, value} ->
        "    #{Jason.encode!(key)}: #{Jason.encode!(value)}"
      end)
    end

    off = Map.filter(off, fn {code, _} -> code in known end)

    File.write!(path, """
    {
      "checked": #{Jason.encode!(Date.to_iso8601(Date.utc_today()))},
      "off": {
    #{lines.(off)}
      },
      "reviewed": {
    #{lines.(old["reviewed"])}
      }
    }
    """)

    IO.puts("#{map_size(off)} codes, #{map_size(old["reviewed"])} reviewed")

  _ ->
    IO.puts("usage: mix run --no-start scripts/storage.exs codes | build DIR")
end
