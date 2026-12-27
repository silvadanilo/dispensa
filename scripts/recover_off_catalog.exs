defmodule RecoverOffCatalog do
  @moduledoc "Complement the retailer snapshot with unlisted OFF identities, including incomplete labels."
  alias Dispensa.{Barcode, Catalog, Stores}

  alias Dispensa.Discovery.{
    Index,
    ArchivePhotos,
    ArchiveRecovery,
    ArchiveRefusals,
    PublicProduct,
    Retail,
    Screen
  }

  @negative ~w(en:non-vegan en:non-vegetarian)
  @animals ~w(en:milk en:eggs en:fish en:crustaceans en:molluscs)
  @excluded ~r/(?:meals-with-meat|insects|meats?|fishes|seafood|pet-food|cat-food|dog-food|alcoholic-beverages|bee-products|egg-pasta|cheeses|dietary-supplements|baby-food|energy-drinks|cosmetics|dairies|charcuteries|honey|butters|protein-powders|food-supplements|wines|beers)\b/iu
  @food ~r/^en:(?:plant-based-foods|cereals|pastas|legumes|breads|sauces|soups|snacks|chocolates|biscuits|meals|desserts|condiments|tofu|tempeh|spices|nuts|spreads|breakfasts|fruits|vegetables|edible-oils|non-alcoholic-beverages|coffees|teas|meat-analogues)\b/iu
  @avoid ~r/\b(?:mealworm|insett\w*|grillo|proteine del siero|protei(?:n|ne) in polvere|creatina|gummies|multivitamin\w*|collagene|vitamina [a-z]\d*|compresse|capsule vegetali|cani|gatti|detersiv\w*|pomata|bagno|labbra|corpo|shower|shampoo|dentifricio|soap|trattamento|sciroppo per|probiotic\w*|integrator\w*|drenante|alimentazione animale|salmone|sarde|alici|gamber\w*|tonno|granchio|lardo|bovino|seppie|cozze|vongole|arrosto di|latticini)\b/iu
  def key(c), do: String.trim_leading(c, "0")

  def run(input, dir, out) do
    File.mkdir!(out)
    read = fn type -> File.read!("#{dir}/#{type}.json") |> Jason.decode!() end
    retail = read.("retail")
    pending = read.("pending")
    base = for {file, f} <- Catalog.source_cards(), Path.basename(file) != "retail.json", do: f
    all = base ++ retail ++ pending

    reserved =
      for f <- all,
          c <- [f["barcode"], String.replace_prefix(f["id"], "off-", "")],
          is_binary(c),
          into: MapSet.new(),
          do: key(c)

    reserved =
      for line <- File.stream!("#{dir}/audit.jsonl"),
          into: reserved,
          do: Jason.decode!(line)["id"]

    reserved =
      for update <- read.("updates"), c = update["fields"]["barcode"], into: reserved, do: key(c)

    seen = Screen.known(Map.new(all, &{&1["id"], &1}))

    spesa = Index.snapshot()

    results =
      File.stream!(input)
      |> Stream.chunk_every(300)
      |> Task.async_stream(
        fn lines ->
          for line <- lines do
            f = Jason.decode!(line)
            c = f["code"]

            {status, card} =
              cond do
                Barcode.normalize(c) != c or is_nil(c) -> {:invalid, nil}
                key(c) in reserved -> {:covered_or_retail, nil}
                true -> assess(f, seen, spesa[c])
              end

            {c, status, card}
          end
        end,
        timeout: :infinity
      )
      |> Enum.flat_map(fn {:ok, list} -> list end)

    {cards, _} =
      Enum.reduce(results, {[], reserved}, fn
        {_, _, nil}, acc ->
          acc

        {c, status, f}, {list, known} ->
          if key(c) in known,
            do: {list, known},
            else: {[{status, f} | list], MapSet.put(known, key(c))}
      end)

    # Positive retailer-independent evidence can exist even if OFF has no row.
    off_codes = MapSet.new(results, fn {c, _, _} -> key(c) end)

    absent =
      for {c, record} <- Enum.sort(spesa),
          key(c) not in reserved,
          key(c) not in off_codes,
          Barcode.normalize(c) == c,
          is_nil(ArchiveRefusals.reason(c)),
          {:pending, f} <- [spesa_card(record, seen)],
          do: {:pending, f}

    IO.inspect(length(absent), label: "SpesaVeg senza OFF")
    cards = Enum.map(absent ++ cards, &Dispensa.Discovery.RetailLabels.complete/1)
    IO.inspect(Enum.frequencies_by(results, &elem(&1, 1)))

    for {kind, original} <- [retail: retail, pending: pending] do
      added = for {^kind, f} <- Enum.reverse(cards), do: f

      File.write!("#{out}/#{kind}.json", [
        "[\n",
        Enum.map_join(original ++ added, ",\n", &Jason.encode!/1),
        "\n]\n"
      ])
    end

    File.write!(
      "#{out}/off.tsv",
      Enum.map(results, fn {code, status, _} -> [code, "\t", Atom.to_string(status), "\n"] end)
    )
  end

  defp spesa_card(r, seen) do
    name = r["name"]

    if name =~ @avoid or
         name =~
           ~r/\b(?:doccia|igienica|energy|strong|baby snack|cocktail|limoncello|amaro|x-bolt|carta|vini?|liqueur|shampoo|sapone|gel mani|verso natura conad|alla frutta$|frutti rossi$)\b/iu or
         Barcode.blocked?(name) or ArchiveRecovery.animal?(name) or Screen.known?(seen, r) do
      {:review, nil}
    else
      {:pending,
       r
       |> Map.delete("verdict")
       |> Map.merge(%{
         "id" => "public-" <> r["barcode"],
         "ingredients" => "",
         "unit" => "g",
         "unit_inferred" => true,
         "manual_only" => true,
         "retail_hold" => true,
         "archive" => true,
         "added_at" => 1_798_329_600,
         "evidence" => "spesaveg",
         "spesaveg_verdict" => r["verdict"],
         "storage" => "unknown",
         "nutrition_issue" => "missing_table",
         "nutrition_note" => "SpesaVeg · ODbL. Lista ingredienti assente. Tabella da verificare."
       })}
    end
  end

  def assess(p, seen, spesa) do
    labels = List.wrap(p["labels_tags"])
    tags = List.wrap(p["ingredients_analysis_tags"])
    cats = List.wrap(p["categories_tags"])
    allergens = List.wrap(p["allergens_tags"])
    panel = p["ingredients_text"] || ""
    name = p["product_name"] || ""
    vegan = Retail.off_vegan?(p)
    analysed = "en:vegan" in tags
    food = Enum.any?(cats, &(&1 =~ @food))

    staple =
      is_nil(spesa) and panel == "" and List.wrap(p["ingredients_text_all"]) == [] and
        Dispensa.Discovery.StapleEvidence.off_staple?(p)

    plant_panel =
      panel != "" and "en:plant-based-foods" in cats and
        p["ingredients_n"] in 1..10 and p["unknown_ingredients_n"] in [0, nil]

    single = panel != "" and Retail.matching_staple?(name, panel)
    declared = name =~ ~r/\b(?:vegan(?:ok|[oaie])?|100% vegetale)\b/iu

    cond do
      is_nil(spesa) and
          not (single or staple or vegan or analysed or declared or plant_panel or
                   (food and panel == "")) ->
        {:no_proof, nil}

      "en:meals-with-fish" in cats ->
        {:conflict, nil}

      name == "" or not is_nil(ArchiveRefusals.reason(p["code"])) ->
        {:identity, nil}

      Enum.any?(labels ++ tags, &(&1 in @negative)) or Enum.any?(allergens, &(&1 in @animals)) or
        Enum.any?(cats, &(&1 =~ @excluded)) or name =~ @avoid ->
        {:conflict, nil}

      Enum.any?(
        p["ingredients_text_all"] ++ p["product_name_all"] ++ p["generic_name_all"],
        &(ArchiveRecovery.animal?(&1) or Barcode.blocked?(&1))
      ) ->
        {:animal, nil}

      true ->
        {p, photo} = ArchivePhotos.with_table(p, p["code"])

        row =
          Barcode.draft(p, p["code"])
          |> Map.drop(~w(verdict reason))
          |> Map.merge(%{
            "store" => List.first(p["shops"]) || "Altro",
            "category" => Enum.join(cats, " "),
            "allergens" => Enum.join(allergens, ", "),
            "nutrition_issue" => "review"
          })

        d = PublicProduct.assess(row)
        reason = Retail.evidence(row, d)

        cond do
          reason in [:protected, :identity, :destination, :animal, :alcohol, :incomplete] ->
            {reason, nil}

          Screen.known?(seen, row) ->
            {:possible_duplicate, nil}

          panel == "" and Retail.ambiguous_staple?(name, cats) and
            not (vegan or declared) and is_nil(spesa) ->
            {:ambiguous_category, nil}

          single or staple or
            (plant_panel and reason == :panel and PublicProduct.compatible?(panel)) or
            (food and panel == "" and List.wrap(p["ingredients_text_all"]) == [] and
               Dispensa.Discovery.OffProof.staple_type(p) == "dry_durum_pasta" and
               name =~
                 ~r/^(?:bio )?(?:penne|spaghetti|fusilli|rigatoni|tortiglioni|linguine|sedanini|bucatini|farfalle|paccheri|mezze penne|mezze maniche|ditalini|vermicelli|maccheroni|elicoidali|capellini|pasta di semola di grano duro)(?: rigat[ei]| integrali| lisce| bio| n[°. ]*?\d+)*$/iu) or
            (reason == :simple and food and Retail.staple_title?(name) and
               List.wrap(p["ingredients_text_all"]) == []) or
            (reason == :panel and
               (vegan or declared or (analysed and PublicProduct.compatible?(panel)))) or
              ((declared or vegan) and food and panel == "") ->
            build(row, p, photo)

          not is_nil(spesa) and (panel == "" or reason in [:panel, :claim]) ->
            spesa_card(spesa, seen)

          true ->
            {:review, nil}
        end
    end
  end

  def build(row, p, photo) do
    inferred = is_nil(photo) and Barcode.missing_unit?(p)
    unit = photo || if inferred, do: "g", else: Barcode.unit(p)

    # Some OFF records carry the energy of one spoon of oil in the 100 g column.
    inconsistent =
      (p["ingredients_text_all"] == [] and
         Dispensa.Discovery.StapleEvidence.whole_food?(row["name"]) and
         Dispensa.Discovery.StapleEvidence.suspect_table?(row)) or
        (row["name"] =~ ~r/^(?:bio )?olio\b/iu and is_number(row["fat"]) and row["fat"] < 85) or
        Enum.sum(for k <- ~w(protein carbs fat fiber salt), is_number(row[k]), do: row[k]) > 104

    safe =
      not inconsistent and unit in ["g", "ml"] and p["data_quality_errors_tags"] in [nil, []] and
        p["conflict"] != true and
        (inferred or Barcode.serving_matches?(p, unit)) and Screen.valid_macros?(row) and
        (row["sugars"] || 0) <= row["carbs"] + 1 and (row["saturated"] || 0) <= row["fat"] + 1

    absent = row["ingredients"] == ""
    shops = Enum.filter(p["shops"], &(&1 in Stores.retailers()))

    note =
      [
        if(photo, do: "Tabella letta sulla foto OFF di questa revisione."),
        if(absent, do: "Lista ingredienti assente. Controlla la confezione."),
        if(inferred, do: "Base di 100 g presunta."),
        if(not safe, do: "Tabella da verificare su Open Food Facts.")
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.join(" ")

    card =
      row
      |> Map.drop(["category"])
      |> Map.merge(%{
        "id" => "public-" <> p["code"],
        "archive" => true,
        "manual_only" => true,
        "retail_hold" => true,
        "added_at" => 1_798_329_600,
        "off_revision" => p["last_modified_t"],
        "nutrition_revision" => if(photo, do: p["last_modified_t"]),
        "nutrition_source" => row["source"],
        "nutrition_note" => note,
        "unit_inferred" => inferred,
        "estimated" => inferred,
        "unit" => unit || "g",
        "pack" => if(not inferred and unit == row["unit"], do: row["pack"]),
        "evidence" => if(absent, do: "label", else: "ingredients"),
        "store" => List.first(shops) || "Altro",
        "also_at" => Map.new(Enum.drop(shops, 1), &{&1, row["source"]}),
        "nutrition_issue" => if(not safe, do: "ambiguous"),
        "storage" =>
          if(
            "en:frozen-foods" in List.wrap(p["categories_tags"]) or
              row["name"] =~ ~r/\bsurgelat[aoie]$/iu, do: "frozen", else: "unknown"),
        "storage_estimated" => true,
        "storage_source" => row["source"]
      })

    {if(safe, do: :retail, else: :pending), card}
  end
end

apply(RecoverOffCatalog, :run, System.argv())
