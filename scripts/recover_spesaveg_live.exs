# Offline replay of public OFF responses for exact positive SpesaVeg codes.
# Writes only the chosen output, never a catalogue or database.
alias Dispensa.{Barcode, Kitchen, Stores, MenuForms}
alias Dispensa.Discovery.{Index, Screen}

[folder, input, output] = System.argv()

{:ok, index} =
  Index.parse(
    String.trim_trailing(File.read!(Path.join(folder, "spesaveg.csv"))) <>
      "\n" <> File.read!(Path.join(folder, "extra.csv"))
  )

foods = Kitchen.catalog("catalog")
codes = MapSet.new(for {_, f} <- foods, f["barcode"], do: String.trim_leading(f["barcode"], "0"))
ids = MapSet.new(Map.keys(foods))

results =
  for line <- File.stream!(input),
      raw = Jason.decode!(line),
      code = raw["_queried"],
      is_binary(code),
      Barcode.normalize(code) == code,
      not MapSet.member?(codes, String.trim_leading(code, "0")),
      not MapSet.member?(ids, "off-" <> code),
      record = index[code] do
    result = Screen.from_off(record, Jason.encode!(Map.drop(raw, ["_queried"])))

    case result do
      {:ok, food} ->
        p = raw["product"]

        f =
          Map.merge(food, %{
            "archive" => true,
            "manual_only" => true,
            "added_at" => DateTime.to_unix(~U[2026-12-26 00:00:00Z]),
            "index_stores" => Stores.outlets(record),
            "off_categories" => p["categories_tags"],
            "off_vegan_tag" => "en:vegan" in (p["labels_tags"] || []),
            "nutrition_revision" => p["last_modified_t"]
          })

        {code, f, MenuForms.barriers(f)}

      {:review, fields} ->
        {code, nil, fields["reason"]}

      other ->
        {code, nil, inspect(other)}
    end
  end

rows = for {_, f, []} <- results, do: f
true = Enum.uniq_by(rows, & &1["barcode"]) == rows
File.write!(output, "[\n" <> Enum.map_join(rows, ",\n", &Jason.encode!/1) <> "\n]\n")

for {code, _, reason} <- results, do: IO.puts(Jason.encode!([code, reason]))
