# Input: one historical followup row per line as JSON. Re-read the actual
# verdict from the source index and all nutritional data from OFF.
defmodule SpesaVegRecheck do
  alias Dispensa.{MenuForms, Stores}
  alias Dispensa.Discovery.{ArchivePhotos, Index, Screen}

  # Review of this specific OFF extract. A per-serving or prepared value cannot
  # stand for 100 g of the packaged product, even with a positive vegan verdict.
  @review %{
    "8003170071872" => "Verificare se 197 kcal si riferiscono alla busta di 40 g.",
    "8019730048765" => "Confrontare le 164,4 kcal dei salatini con la porzione in etichetta.",
    "8017596120755" => "Controllare i 15 g di proteine e 36,7 g di grassi dei carciofi.",
    "8033520534511" => "Distinguere brodo pronto da granulato, 4 kcal.",
    "8004990115760" => "Distinguere le foglie di tè dalla bevanda preparata, 1 kcal.",
    "8032793921011" => "Olio con 99,9 g di grassi per 100 ml, controllare la base."
  }

  def run([folder, dest]) do
    photos = Jason.decode!(File.read!("priv/discovery/spesaveg_photos.json"))

    tables =
      Map.new(
        Jason.decode!(File.read!("priv/discovery/spesaveg_tables.json")),
        &{&1["barcode"], &1}
      )

    read = &File.read!(Path.join(folder, &1))

    {:ok, index} =
      Index.parse(String.trim_trailing(read.("spesaveg.csv")) <> "\n" <> read.("extra.csv"))

    raw =
      Map.new(File.stream!(Path.join(folder, "off.jsonl")), fn line ->
        p = Jason.decode!(line)
        {p["code"], p}
      end)

    existing =
      for file <- ["priv/catalog.json" | Path.wildcard("priv/products/*.json")],
          Path.basename(file) != "spesaveg_confermati.json",
          f <- Jason.decode!(File.read!(file)),
          key <- [f["barcode"], f["id"]],
          into: MapSet.new(),
          do: key

    results =
      for line <- IO.stream(:stdio, :line),
          row = Jason.decode!(line),
          row["esito"] in ~w(Ingredienti Unità) or
            row["motivo_iniziale"] == "Lista incompleta o troncata" or
            Map.has_key?(photos, row["ean"]),
          code = row["ean"] do
        true = code not in existing and ("off-" <> code) not in existing
        r = Map.fetch!(index, code)
        true = row["verdetto"] == r["verdict"]
        p = raw[code]

        result =
          cond do
            @review[code] ->
              {:review, %{"reason" => @review[code]}}

            t = tables[code] ->
              {^code, _} = Dispensa.Discovery.Carrefour.listing(t["source"])
              true = t["source"] == row["carrefour"]

              t
              |> Map.merge(%{
                "id" => "cf-" <> code,
                "brand" => r["brand"],
                "store" => r["store"],
                "also_at" => r["also_at"],
                "index_source" => r["source"],
                "estimated" => false,
                "evidence" => "spesaveg",
                "ingredients" => "",
                "spesaveg_verdict" => r["verdict"],
                "nutrition_note" =>
                  t["nutrition_note"] <>
                    " Idoneità vegana da SpesaVeg. Lista ingredienti assente."
              })
              |> Screen.admit()

            photo = photos[code] ->
              {raw, basis} = ArchivePhotos.with_table(p, code, photos)
              true = basis in ~w(g ml)
              true = abs(photo["kj"] - photo["values"]["kcal"] * 4.184) <= photo["kj"] * 0.05
              # Only the table heading determines the basis. No conversion of packs.
              pack =
                photo["pack"] ||
                  if(Dispensa.Barcode.unit(p) == basis,
                    do: Dispensa.Barcode.draft(p, code)["pack"]
                  )

              raw =
                Map.merge(raw, %{
                  "quantity" => nil,
                  "product_quantity_unit" => basis,
                  "product_quantity" => pack
                })

              with {:ok, card} <-
                     Screen.from_off(r, Jason.encode!(%{"status" => 1, "product" => raw})) do
                note =
                  [
                    card["nutrition_note"],
                    "Tabella letta sulla foto OFF per 100 #{basis}.",
                    photo["note"]
                  ]
                  |> Enum.reject(&is_nil/1)
                  |> Enum.join(" ")

                fields = %{
                  "nutrition_note" => note,
                  "nutrition_source" => ArchivePhotos.url(code, photos)
                }

                {:ok, card |> Map.merge(fields) |> Map.merge(Map.take(photo, ["drained_g"]))}
              end

            p ->
              Screen.from_off(r, Jason.encode!(%{"status" => 1, "product" => p}))

            true ->
              :missing
          end

        case result do
          {:ok, food} ->
            f =
              Map.merge(food, %{
                "archive" => true,
                "manual_only" => true,
                "added_at" => DateTime.to_unix(~U[2026-12-25 00:00:00Z]),
                "index_stores" => Stores.outlets(r),
                "off_categories" => p["categories_tags"],
                "off_vegan_tag" => "en:vegan" in (p["labels_tags"] || []),
                "nutrition_revision" => p["last_modified_t"]
              })

            {code, f, MenuForms.barriers(f)}

          {:review, fields} ->
            {code, nil, fields["reason"]}

          :missing ->
            {code, nil, "Manca la scheda OFF"}

          :blocked ->
            {code, nil, "Conflitto esplicito con OFF"}
        end
      end

    products = for {_, f, []} <- results, do: f
    true = Enum.uniq_by(products, & &1["barcode"]) == products
    File.write!(dest, "[\n" <> Enum.map_join(products, ",\n", &Jason.encode!/1) <> "\n]\n")
    for {code, _, reason} <- results, do: IO.puts(Jason.encode!([code, reason]))
  end
end

SpesaVegRecheck.run(System.argv())
