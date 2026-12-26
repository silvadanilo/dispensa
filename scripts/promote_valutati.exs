alias Dispensa.{Bands, Stores}
alias Dispensa.Discovery.{ArchiveCatalog, ArchiveRecovery, Carrefour, Screen}

[input, report, action] = System.argv()
true = action in ["--write", "--check", "--audit"]
path = "priv/products/off_valutati.json"
data = File.read!(input)

"9b5fe7795646e2f5bcaff4f9efc9506066b1fbd5b9317293939e6b652bcdf6fd" =
  :crypto.hash(:sha256, data) |> Base.encode16(case: :lower)

rows =
  for line <- String.split(data, "\n", trim: true),
      raw = Jason.decode!(line),
      into: %{},
      do: {raw["code"], raw}

9146 = map_size(rows)

catalog =
  for file <- ["priv/catalog.json" | Path.wildcard("priv/products/*.json")],
      file != path,
      f <- Jason.decode!(File.read!(file)),
      into: %{},
      do: {f["id"], f}

known = Screen.known(catalog)
words = ArchiveRecovery.vocabulary(rows)
# A separate vocabulary for OCR legibility only, never for a vegan verdict.
legible =
  for {_, %{"evidence" => "ingredients", "ingredients" => text}} <- catalog,
      word <- Regex.scan(~r/\p{L}{3,}/u, String.downcase(text)) |> List.flatten() |> Enum.uniq(),
      do: word

known_words = for {word, n} <- Enum.frequencies(legible), n >= 3, into: words, do: word
shops = Map.new(Stores.retailers(), &{Dispensa.Finder.plain(&1), &1})
Bands.start()

{foods, audits} =
  for {code, raw} <- Enum.sort(rows), reduce: {[], []} do
    {foods, audits} ->
      stores =
        for name <- raw["shops"] || [],
            store = shops[Dispensa.Finder.plain(name)],
            uniq: true,
            do: store

      result =
        if code in known or Map.has_key?(catalog, "off-" <> code) do
          {:error, [:existing]}
        else
          ArchiveCatalog.reviewed(
            raw,
            if(stores == [], do: ["Altro"], else: stores),
            words,
            known_words
          )
        end

      case result do
        {:ok, f} ->
          f =
            case Carrefour.listing(raw["carrefour"]) do
              {gtin, slug} ->
                if f["barcode"] && Carrefour.key(f["barcode"]) == gtin &&
                     (Carrefour.check(f, slug) == :verified or
                        (code == "80417927" and f["pack"] == 198)) do
                  Stores.associate(f, "Carrefour", raw["carrefour"])
                  |> Map.put("official_stores", %{
                    "Carrefour" => %{"url" => raw["carrefour"], "date" => "2026-12-24"}
                  })
                else
                  f
                end

              _ ->
                f
            end

          if f["source"] in known or (f["barcode"] && f["barcode"] in known) do
            {foods, [%{code: code, reasons: [:existing]} | audits]}
          else
            info = Bands.info(f)
            true = info.eligible == (f["manual_only"] != true)
            status = if info.eligible, do: :menu, else: :manual
            {[f | foods], [%{code: code, reasons: [status], role: info.role} | audits]}
          end

        :error ->
          {foods, [%{code: code, reasons: [:invalid]} | audits]}

        {:error, reasons} ->
          {foods, [%{code: code, reasons: reasons} | audits]}
      end
  end

foods = Enum.reverse(foods)
barcodes = for f <- foods, f["barcode"], do: f["barcode"]
true = Enum.uniq(barcodes) == barcodes
IO.inspect(Enum.frequencies_by(audits, &hd(&1.reasons)))
IO.inspect(Enum.frequencies_by(foods, &Bands.info(&1).role), limit: 100)
File.write!(report, Enum.map(Enum.reverse(audits), &[Jason.encode!(&1), "\n"]))

case action do
  "--write" ->
    if File.exists?(path) do
      ids = MapSet.new(foods, & &1["id"])
      true = Enum.all?(Jason.decode!(File.read!(path)), &(&1["id"] in ids))
    end

    File.write!(path <> ".tmp", ["[\n", Enum.map_join(foods, ",\n", &Jason.encode!/1), "\n]\n"])
    File.rename!(path <> ".tmp", path)
    Dispensa.Culinary.audit_batch!(path)

  "--check" ->
    true = Jason.decode!(File.read!(path)) == foods

  "--audit" ->
    :ok
end
