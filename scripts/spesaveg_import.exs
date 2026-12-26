# Offline only. The site supplement fills holes in the CSV, never a conflicting verdict.
defmodule SpesaVegImport do
  alias Dispensa.{Barcode, Finder, MenuForms, Stores}
  alias Dispensa.Discovery.{ArchiveRecovery, Carrefour, Index}

  def run([folder, action]) when action in ["--write", "--check"] do
    read = &File.read!(Path.join(folder, &1))
    csv = String.trim_trailing(read.("spesaveg.csv"))
    {:ok, index} = Index.parse(csv <> "\n" <> read.("extra.csv"))
    site = Jason.decode!(read.("site.json"))
    sources = Jason.decode!(read.("codes.json"))
    labels = Jason.decode!(File.read!("priv/discovery/spesaveg_labels.json"))
    path = "priv/products/spesaveg.json"

    known =
      for file <- ["priv/catalog.json" | Path.wildcard("priv/products/*.json")],
          # Rebuild the first SpesaVeg batch independently of the later
          # retailer supplement. Reject duplicate admissions across batches.
          file not in [
            path,
            "priv/products/carrefour_spesaveg.json",
            "priv/products/spesaveg_confermati.json"
          ],
          f <- Jason.decode!(File.read!(file)),
          key <- [f["barcode"], f["id"]],
          into: MapSet.new(),
          do: key

    raw =
      Map.new(File.stream!(Path.join(folder, "off.jsonl")), fn line ->
        p = Jason.decode!(line)
        {p["code"], Map.put(p, "alerts", p["categories_tags"] || [])}
      end)

    words = ArchiveRecovery.vocabulary(raw)

    missing =
      for {code, rows} <- Enum.sort(sources), code not in known do
        r = index[code]
        verdict = Enum.map(rows, & &1["verdict"]) |> Enum.uniq()

        {f, reason} =
          cond do
            Barcode.normalize(code) != code ->
              {nil, "Codice non valido"}

            ("off-" <> code) in known ->
              {nil, "Pagina già presente con altro codice"}

            verdict not in [["label"], ["ingredients"]] ->
              {nil, "Esito dubbio, da verificare o discordante"}

            !r ->
              {nil, "Nome, catena o identità da verificare nell’indice"}

            labels[code] ->
              official(r, labels[code])

            !raw[code] ->
              {nil, "Nessuna scheda attiva per il codice nell’estratto OFF"}

            true ->
              evaluate(r, raw[code], words)
          end

        product =
          if f do
            Map.merge(f, %{
              "id" => "off-" <> code,
              "barcode" => code,
              "archive" => true,
              "manual_only" => true,
              "added_at" => DateTime.to_unix(~U[2026-12-25 00:00:00Z]),
              "index_source" => r["source"],
              "store" => r["store"],
              "also_at" => r["also_at"],
              "index_stores" => Stores.outlets(r)
            })
          end

        after_import = if product, do: MenuForms.apply_to(product)

        state =
          cond do
            !product -> "manca"
            after_import["manual_only"] -> "aggiunto manuale"
            true -> "aggiunto con ruolo"
          end

        {product,
         [
           code,
           hd(rows)["name"],
           hd(rows)["brand"],
           Enum.join(verdict, " | "),
           if(site[code], do: "solo pagina", else: "CSV"),
           state,
           reason,
           "https://spesaveg.com/prodotto/" <> code,
           raw[code]["product_name"],
           if(("off-" <> code) in known, do: "off-" <> code),
           rows |> Enum.map(& &1["chain"]) |> Enum.uniq() |> Enum.join(" | ")
         ]}
      end

    IO.inspect(Enum.frequencies_by(missing, fn {_, r} -> Enum.at(r, 5) end))
    IO.inspect(Enum.frequencies_by(missing, fn {_, r} -> Enum.at(r, 6) end), limit: 35)
    products = for {p, _} <- missing, p, do: p
    later = Jason.decode!(File.read!("priv/products/carrefour_spesaveg.json"))

    true =
      MapSet.disjoint?(MapSet.new(products, & &1["barcode"]), MapSet.new(later, & &1["barcode"]))

    content = "[\n" <> Enum.map_join(products, ",\n", &Jason.encode!/1) <> "\n]\n"
    export(path, content, action)

    rows = [
      ~w(codice nome marca verdetto fonte esito motivo pagina nome_OFF id_pagina_gia_presente catene_segnalate)
      | Enum.map(missing, &elem(&1, 1))
    ]

    report =
      "\uFEFF" <>
        Enum.map_join(rows, "", fn row -> Enum.map_join(row, ";", &escape/1) <> "\n" end)

    export("docs/spesaveg-mancanti.csv", report, action)
    if action == "--write", do: Dispensa.Culinary.audit_batch!(path)
  end

  defp export(path, data, "--write"), do: File.write!(path, data)
  defp export(path, data, "--check"), do: ^data = File.read!(path)

  defp escape(value) do
    s = to_string(value) |> String.replace(~r/[\r\n]+/, " ") |> String.replace("\"", "\"\"")
    prefix = if s =~ ~r/^\s*[=+@-]/, do: "'", else: ""
    "\"" <> prefix <> s <> "\""
  end

  defp official(r, food) do
    {code, slug} = Carrefour.listing(food["source"])
    true = code == r["barcode"] and r["store"] == "Carrefour" and r["verdict"] == "label"
    :verified = Carrefour.check(food, slug)
    [] = MenuForms.barriers(food)
    {food, "Scheda Carrefour"}
  end

  defp tokens(name) do
    Finder.plain(name || "")
    |> String.split()
    |> Enum.reject(
      &(&1 in ~w(con senza alla alle agli del della vegan vegano bio) or String.length(&1) < 3)
    )
    |> MapSet.new()
  end

  defp evaluate(r, p, words) do
    code = r["barcode"]

    item = %{
      "code" => code,
      "name" => r["name"],
      "brand" => r["brand"] || "",
      "shops" => Stores.outlets(r),
      "allergens" => Enum.join(p["allergens_tags"] || [], ", "),
      "traces" => Enum.join(p["traces_tags"] || [], ", ")
    }

    tags = (p["labels_tags"] || []) ++ (p["ingredients_analysis_tags"] || [])

    cond do
      Enum.any?(p["panels"], &ArchiveRecovery.animal?/1) or Barcode.blocked?(p["product_name"]) or
          Enum.any?(tags, &(&1 in ~w(en:non-vegan en:non-vegetarian))) ->
        {nil, "Conflitto su ingredienti, nome o analisi OFF"}

      Enum.any?(
        p["alerts"],
        &(&1 in ~w(en:pet-food en:dog-food en:cat-food en:bee-products en:dietary-supplements))
      ) ->
        {nil, "Destinazione d’uso incompatibile"}

      Enum.any?(
        p["data_quality_errors_tags"] || [],
        &(String.starts_with?(&1, "en:nutrition") and
              not String.contains?(&1, ["-prepared-", "-serving-"]))
      ) ->
        {nil, "Incoerenza nutrizionale OFF"}

      MapSet.disjoint?(tokens(r["name"]), tokens(p["product_name"])) ->
        {nil, "Confrontare le denominazioni per lo stesso codice"}

      true ->
        case ArchiveRecovery.read(item, p, words, spesaveg: r["verdict"] == "ingredients") do
          {:ok, f, _} ->
            f =
              Map.merge(f, %{
                "source" => "https://it.openfoodfacts.org/product/" <> code,
                "off_categories" => p["alerts"],
                "off_vegan_tag" => "en:vegan" in (p["labels_tags"] || []),
                "nutrition_revision" => p["last_modified_t"]
              })

            case MenuForms.barriers(Map.merge(f, %{"archive" => true, "barcode" => code})) do
              [] -> {f, "Controlli OFF superati"}
              reasons -> {nil, explain(reasons)}
            end

          {:error, reasons} ->
            {nil, explain(reasons)}
        end
    end
  end

  defp explain(reasons) do
    Enum.map_join(reasons, " | ", fn r ->
      case if(is_tuple(r), do: elem(r, 0), else: r) do
        :no_ingredients ->
          "Mancano ingredienti o riscontro vegano"

        :only_vegan_tag ->
          "Solo tag vegano, manca conferma"

        :unread_words ->
          "Ingredienti da rileggere"

        :missing_nutrition ->
          "Tabella nutrizionale incompleta"

        :panel ->
          "Lista incompleta o troncata"

        :nutrition ->
          "Nutrizione da riconciliare"

        :uncertain_additive ->
          "Verificare origine degli ingredienti"

        :animal_allergen ->
          "Allergene da chiarire"

        :alcohol ->
          "Bevanda alcolica"

        :unit ->
          "Unità mancante"

        :unit_conflict ->
          "Unità discordanti"

        :infusion ->
          "Resa in infusione incerta"

        :supplement ->
          "Integratore"

        :read_and_refused ->
          "Scarto esplicito in archivio"

        :no_energy ->
          "Energia assente o nulla"

        :vegan ->
          "Conflitto nel controllo vegano"

        n when n in [:mass, :base_implausible, :salt_implausible, :energy] ->
          "Controllare la tabella per 100 g/ml"

        other ->
          to_string(other)
      end
    end)
  end
end

SpesaVegImport.run(System.argv())
