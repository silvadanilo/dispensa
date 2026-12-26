# Compare two --all runs including an optional new lot. The CSV
# contains the first failing gate, independent overlaps and suggested work.
defmodule MenuReport do
  alias Dispensa.{Kitchen, MenuForms}
  alias Dispensa.Discovery.{ArchiveRefusals, Screen}

  @fix %{
    cocoa_butter:
      {"Grasso da fondere in preparazione dolce",
       "Aggiungere una ricetta di cioccolato o un dolce che preveda una dose di burro di cacao fuso."},
    taco:
      {"Guscio da farcire",
       "Verificare il peso per pezzo e aggiungere un ripieno di legumi e ortaggi con istruzioni per scaldare i gusci."},
    confirmation:
      {"Identità o variante da confermare",
       "Verificare codice e variante sulla confezione prima di proporre il prodotto."},
    alcohol:
      {"Bevanda alcolica o riferimento da verificare",
       "Mantenere manuale. Riesaminare solo con evidenza di una variante analcolica."},
    vegan:
      {"Conflitto nel controllo vegano",
       "Controllare nome e lista sulla confezione, distinguendo omonimi e tracce. Mantenere escluso se contiene ingredienti animali."},
    panel:
      {"Prova o testo incompleto",
       "Recuperare la lista completa o una dichiarazione vegana verificabile e correggere eventuali troncamenti."},
    nutrition:
      {"Energia e macro da riconciliare",
       "Verificare valori per 100 g/ml, polioli e fibre sull’etichetta. Conservare solo dati documentati."},
    unit:
      {"Unità o tabella non confermata",
       "Verificare unità e tabella nutrizionale della variante."},
    cooking:
      {"Cottura non garantita",
       "Acquisire istruzioni e tempo di cottura, limitare alle tecniche che li rispettano."},
    eligibility:
      {"Forma riconosciuta ma controlli non superati",
       "Verificare fonte, formato, testo e coerenza tra nome e ingredienti prima dell’abilitazione."},
    formula:
      {"Preparato senza ricetta verificata",
       "Verificare dosi di acqua e altri ingredienti, resa e tempi. Aggiungere una ricetta completa."},
    drink:
      {"Uso della bevanda o del liquido incerto",
       "Distinguere bevanda pronta, estratto e concentrato. Verificare unità e diluizione."},
    serving:
      {"Stato o resa non identificati",
       "Verificare se secco, cotto o in conserva e indicare peso edibile e trattamento."},
    snack:
      {"Formato di spuntino non identificato",
       "Verificare porzione, dolce o salato e consumo diretto prima di abbinarlo."},
    flavour:
      {"Condimento da caratterizzare",
       "Verificare se salsa, crema o aroma e stabilire una dose compatibile con il piatto."},
    staple:
      {"Base o tecnica di cottura incerta",
       "Verificare formato, tempi e peso di partenza e aggiungere la relativa preparazione."},
    label_only:
      {"Denominazione insufficiente senza lista degli ingredienti",
       "Cercare sull’etichetta la denominazione di vendita e le istruzioni della variante. Il solo marchio vegano non indica come usarla."},
    supplement:
      {"Integratore o funzione diversa da un alimento per il pasto",
       "Controllare la destinazione d’uso. Lasciare manuale se si tratta di un integratore o di un prodotto con dosaggio specifico."},
    chewing:
      {"Prodotto da masticare",
       "Mantenere manuale se gomma da masticare. Verificare che non sia una caramella prima di proporre un dessert."},
    alternative:
      {"Consistenza o impiego del sostituto vegetale da verificare",
       "Verificare base e consistenza e distinguere prodotto da affettare, spalmare, fondere o cuocere."},
    other:
      {"Funzione gastronomica non riconosciuta",
       "Verificare la denominazione di vendita e l’uso in etichetta. Aggiungere un sinonimo o una tecnica solo se confermati."},
    no_meal:
      {"Nessuna proposta valida",
       "Rivedere dosi, abbinamenti e disponibilità del ruolo nelle quattro occasioni."}
  }

  # These hints only organise review of unrecognised products. They are
  # never used as evidence that a food is edible, ready, or vegan.
  defp review(f) do
    n = String.downcase(f["name"])

    cond do
      f["fat"] >= 95 and n =~ ~r/cacao butter|cocoa butter|burro di cacao/ ->
        :cocoa_butter

      n =~ ~r/^taco shells?\b/ ->
        :taco

      Screen.requires_cooking?(f) ->
        :cooking

      MenuForms.classify(f) != [] ->
        :eligibility

      n =~ ~r/chewing|da masticare|bubble gum|spearmint/ ->
        :chewing

      n =~
          ~r/integratore|brucia grassi|lassativ|energy drink|isotonic|oxyshred|inulina|energy gel/ ->
        :supplement

      n =~
          ~r/filante|vegg?arella|gondino|formagg|spalmabil|mozz[ae]|cheese|affettat|macinat[oa] veg|alternativa (al|vege)|burger|cotolett/ ->
        :alternative

      n =~
          ~r/preparat|impast|mix per|lievito|in polvere|farina|granular|addensant|powder|proteine?\\b|glutin[ei]|amido|spray|pectina|kuzu/ ->
        :formula

      f["unit"] == "ml" or n =~ ~r/caff[eè]|drink|succo|sciropp|tisan|bevanda|infuso|estratto/ ->
        :drink

      n =~
          ~r/crema|salsa|oli[ov]|piccant|spezi|tartuf|pepe|dolcific|zenzero|burro|pat[eèé]|aroma|tabasc|spalm|zafferano|margarina|tahini|miso|cannella|curcuma|vaniglia|origano|sale |menta |basilic|paprika|mix per/ ->
        :flavour

      n =~
          ~r/frutt|mel[ae]|mirtill|castagn|ananas|mandorl|mango|fave|ceci|legum|pisell|fagiol|verdur|ortagg|carciof|mais|cuori|insalata|pomodor|cocco|semi|secc[ho]|zucca|barbabietol|limon|mandarin|pisell|radicchio|anacard|noc[ie]|pistacchi|aranc|cilieg|cipoll|germogl|fung[oh]|olive|melanzan|carot|pomodor|fragol|fagiol|nocciol|legum|nuts?|fruit|seeds?|berry|cranberr|berries|edamam|spinac|prugn|albicocc|pesche|kaki|pere |cherry|strawberr|mandorl|kiwi/ ->
        :serving

      n =~
          ~r/grano|pasta|riso|cereali|orzo|avena|quinoa|pane|noodle|fiocchi|pizza|lenticch|pur[eè]|soia|tofu|patat|farro|basmati|riso|r[yi]ce|bulgur|oat|lentil|grain|mais|zuppa|cous|focacc|bread|tramezz|risveglio|polent|fresell|gran[oi]|brodo|sfogli|burger|lievit|polpett|broth|soup/ ->
        :staple

      n =~
          ~r/snack|sweet|dolc|bisc|choc|cioc|cacao|caram|liquiriz|gum\b|croccant|barrett|tort|gelat|granola|cake|wafer|fruit.tella|gomm|gelee|gummy|mint\b|patatin|tarall|crack|cookie|croissant|chips|pop ?corn|candy|toffee|puff|muffin|gomme|bites|cacao|caram|liquoric|crostat|pop |crocchi|crostin|waffle/ ->
        :snack

      f["ingredients"] in [nil, ""] ->
        :label_only

      true ->
        :other
    end
  end

  defp read(path, foods, removed \\ MapSet.new()) do
    rows =
      File.stream!(path)
      |> Enum.map(&Jason.decode!/1)
      |> Enum.reject(&MapSet.member?(removed, &1["id"]))

    true = length(rows) == map_size(foods)
    true = Enum.all?(rows, &Map.has_key?(&1, "role_without_flag"))
    idx = Map.new(rows, &{&1["id"], &1})
    true = map_size(idx) == map_size(foods)
    idx
  end

  defp previous(f, b) do
    cond do
      b["added"] -> "assente"
      b["dish"] -> "pasto"
      b["manual"] -> "manual_only"
      b["eligible"] -> "idoneo senza proposta"
      Screen.requires_cooking?(f) -> "cottura"
      true -> "senza ruolo idoneo"
    end
  end

  defp row(f, b, a) do
    true = b["new"] == a["new"]
    old = previous(f, b)
    barriers = if a["dish"], do: [], else: MenuForms.barriers(f)

    why =
      cond do
        a["dish"] -> []
        a["eligible"] -> [:no_meal]
        barriers == [] -> [review(f)]
        true -> barriers
      end

    {reason, fix} = Map.get(@fix, List.first(why), {"", ""})

    flags =
      for {flag, true} <- [
            manual_only: b["manual"],
            unclassified: !b["added"] and !b["eligible"] and !b["role_without_flag"],
            ingredients_gate: b["ingredients_pass"] == false,
            manual_with_role: b["manual"] && b["role_without_flag"] != nil,
            no_meal: b["eligible"] and !b["dish"],
            empty_panel: f["ingredients"] == "",
            cooking: Screen.requires_cooking?(f),
            inferred_unit: f["unit_inferred"] == true,
            estimated: f["estimated"] == true,
            missing_fiber: is_nil(f["fiber"]),
            missing_salt: is_nil(f["salt"]),
            missing_sugars: is_nil(f["sugars"]),
            missing_saturated: is_nil(f["saturated"]),
            no_pack: is_nil(f["pack"]) and is_nil(f["sale_pack"]),
            no_store: f["store"] in [nil, "", "Altro"],
            basic_macro_check: not Screen.valid_macros?(f)
          ],
          do: flag

    %{
      id: f["id"],
      lot:
        cond do
          String.starts_with?(f["id"], "cf-") -> "Carrefour"
          b["added"] == true and f["evidence"] == "spesaveg" -> "SpesaVeg"
          b["added"] == true and String.starts_with?(f["id"], "off-") -> "OFF"
          b["added"] -> "nuovo lotto"
          a["new"] -> "nuovo"
          true -> "precedente"
        end,
      previous: old,
      flags: flags,
      why: why,
      ok: a["dish"] != nil,
      reviewed_hold:
        f["archive"] == true and String.trim(f["nutrition_note"] || "") != "" and
          String.trim(f["source_panel"] || "") != "" and
          ((f["ingredients_checked"] == false and :panel in why) or
             (f["nutrition_checked"] == false and :nutrition in why)),
      data: [
        f["id"],
        f["barcode"],
        f["name"],
        f["brand"],
        f["store"],
        f["unit"],
        f["source"],
        f["evidence"],
        f["nutrition_note"],
        a["role"],
        a["dish"]["slot"],
        a["dish"]["name"],
        a["dish"]["amount"],
        reason,
        fix,
        "",
        Enum.join(f["off_categories"] || [], " | "),
        case f["off_vegan_tag"] do
          true -> "presente"
          false -> "assente"
          _ -> ""
        end,
        f["ingredients"],
        f["pack"],
        f["weight_basis"]
      ]
    }
  end

  defp escaped(value) do
    text = to_string(value) |> String.replace(~r/[\r\n]+/, " ") |> String.replace("\"", "\"\"")
    prefix = if text =~ ~r/^\s*[=+@-]/, do: "'", else: ""
    "\"" <> prefix <> text <> "\""
  end

  defp line(values), do: [Enum.map_join(values, ";", &escaped/1), "\n"]

  defp export(path, rows) do
    File.open!(path, [:write], fn out ->
      IO.binwrite(out, [
        "\uFEFF",
        line(
          ~w(catalogo prima indicatori dopo cause id ean prodotto marca negozio unita fonte evidenza note ruolo occasione piatto dose motivo soluzione commento categorie_off tag_vegano_off ingredienti formato_utilizzabile base_peso)
        )
      ])

      for r <- rows do
        cols = [
          r.lot,
          r.previous,
          Enum.join(r.flags, " | "),
          if(r.ok, do: "pasto", else: "escluso"),
          Enum.join(r.why, " | ")
        ]

        IO.binwrite(out, line(cols ++ r.data))
      end
    end)
  end

  def run([before, result, prefix]) do
    foods = Kitchen.catalog("catalog")
    prior = File.stream!(before) |> Enum.map(&Jason.decode!/1)
    baseline = Enum.map(prior, & &1["id"])
    removed = Enum.reject(prior, &Map.has_key?(foods, &1["id"]))

    # A formerly imported card may disappear only with a documented refusal.
    true = Enum.all?(removed, &is_binary(ArchiveRefusals.reason(&1["code"])))

    if removed != [] do
      File.write!(
        prefix <> "-rimossi.csv",
        [
          line(~w(id ean motivo)),
          Enum.map(removed, fn r ->
            line([r["id"], r["code"], ArchiveRefusals.reason(r["code"])])
          end)
        ]
      )
    end

    b = read(before, Map.take(foods, baseline), MapSet.new(removed, & &1["id"]))

    lots =
      for name <-
            ~w(spesaveg carrefour_spesaveg spesaveg_confermati off_recuperati carrefour_recuperati carrefour_limiti carrefour_estesi off_estesi carrefour_sgocciolati off_foto_recuperati spesaveg_live spesaveg_riesame_20261226 carrefour_riesame_20261226 off_foto_riesame_20261226),
          do: Jason.decode!(File.read!("priv/products/#{name}.json")) |> MapSet.new(& &1["id"])

    added = MapSet.difference(MapSet.new(Map.keys(foods)), MapSet.new(baseline))
    # Only complete, documented batches may be absent from an older audit.
    true = MapSet.subset?(added, Enum.reduce(lots, &MapSet.union/2))
    true = Enum.all?(lots, &(MapSet.disjoint?(&1, added) or MapSet.subset?(&1, added)))
    a = read(result, foods)

    rows =
      for {id, f} <- Enum.sort(foods),
          do:
            row(
              f,
              Map.get(b, id, %{"added" => true, "eligible" => false, "new" => false}),
              Map.fetch!(a, id)
            )

    missing = Enum.reject(rows, & &1.ok)
    export(prefix <> "-tutti.csv", rows)
    export(prefix <> "-esclusi.csv", missing)
    export(prefix <> "-recuperati.csv", Enum.filter(rows, &(&1.ok and &1.previous != "pasto")))
    IO.inspect(Enum.frequencies_by(rows, &{&1.lot, &1.previous, &1.ok}), label: "Confronto")
    IO.inspect(Enum.frequencies_by(missing, &hd(&1.why)), label: "Prima causa residua")
    IO.inspect(Enum.frequencies_by(missing, & &1.why), label: "Intersezioni residue")

    IO.inspect(
      Enum.reject(rows, &(&1.previous in ["pasto", "assente"]))
      |> Enum.flat_map(& &1.flags)
      |> Enum.frequencies(),
      label: "Indicatori iniziali sovrapposti"
    )

    regressions = Enum.filter(missing, &(&1.previous == "pasto"))
    export(prefix <> "-sospesi.csv", regressions)
    true = Enum.all?(regressions, & &1.reviewed_hold)
  end
end

MenuReport.run(System.argv())
