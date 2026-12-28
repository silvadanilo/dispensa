defmodule ImportRetail do
  alias Dispensa.{Barcode, Catalog, Stores}
  alias Dispensa.Discovery.{Retail, RetailStaples, PublicProduct, Screen, ArchiveRecovery}
  @main ~w(kcal protein carbs fat)
  @nutrients @main ++ ~w(fiber sugars saturated salt)
  @meta ~w(limits macro_upper_bounds energy_correction source_title source_sales_name ingredients_source storage storage_source storage_estimated sales_name allergens unit_inferred source_code vegan_statement label_photo panel_source panel_revision vegan_source pack_source)
  def key(c), do: String.trim_leading(c, "0")
  def index(f), do: if(f["barcode"], do: key(f["barcode"]), else: f["id"])

  def run(input, parquet, dir) do
    File.mkdir!(dir)

    base =
      for {path, f} <- Catalog.source_cards(),
          Path.basename(path) != "retail.json",
          into: %{},
          do: {f["id"], f}

    codes = base |> Map.values() |> Enum.filter(& &1["barcode"]) |> Enum.group_by(&index/1)

    urls =
      base
      |> Map.values()
      |> Enum.filter(&is_binary(&1["source"]))
      |> Enum.group_by(& &1["source"])

    rows =
      input
      |> File.stream!()
      |> Enum.map(&Jason.decode!/1)
      |> Dispensa.Discovery.RetailLabels.expand()
      |> Enum.map(&Retail.normalize/1)
      |> Dispensa.Discovery.RetailCollisions.separate()

    wanted = MapSet.new(for r <- rows, c = Barcode.normalize(r["barcode"]), do: c)

    records = if parquet == "--stores-only", do: [], else: File.stream!(parquet)

    off =
      for l <- records,
          p = Jason.decode!(l),
          p["code"] in wanted,
          into: %{},
          do: {p["code"], p}

    retailer_panels =
      for r <- rows,
          Retail.retailer_panel?(r),
          c = Barcode.normalize(r["barcode"]),
          into: MapSet.new(),
          do: key(c)

    checked =
      rows
      |> Enum.chunk_every(150)
      |> Task.async_stream(
        fn rs ->
          Enum.map(rs, fn r ->
            d = PublicProduct.assess_retail(r)
            reason = Retail.evidence(r, d)

            with :unknown <- reason,
                 false <- Retail.retailer_panel?(r),
                 code when is_binary(code) <- d.food["barcode"],
                 false <- key(code) in retailer_panels,
                 filled when is_map(filled) <-
                   Retail.corroborated_panel(r, off[code]),
                 checked = PublicProduct.assess_retail(filled),
                 status when status in [:approved, :panel, :claim, :unknown] <-
                   Retail.evidence(filled, checked) do
              {filled, checked, if(filled["vegan_source"], do: :claim, else: :panel)}
            else
              _ -> {r, d, reason}
            end
          end)
        end,
        timeout: :infinity
      )
      |> Enum.flat_map(fn {:ok, a} -> a end)

    groups =
      checked
      |> Enum.group_by(fn {r, d, _} ->
        case {d.food["barcode"], urls[r["source"]]} do
          {nil, [%{"barcode" => code}]} when is_binary(code) -> key(code)
          _ -> if d.food["id"], do: index(d.food), else: r["source"]
        end
      end)

    decisions =
      groups
      |> Enum.sort()
      |> Enum.map(fn {k, rs} ->
        by_source =
          rs
          |> Enum.flat_map(fn {r, _, _} -> urls[r["source"]] || [] end)
          |> Enum.uniq_by(& &1["id"])

        # A retailer can reuse a product URL for a new GTIN or pack.
        {row, decision, _} = hd(rs)

        result =
          if is_nil(codes[k]) and decision.food["barcode"] != nil and
               Enum.any?(by_source, &(&1["barcode"] != nil and index(&1) != k)) do
            {:conflict, row}
          else
            decide(rs, codes[k] || by_source, off, base)
          end

        {k, result}
      end)

    accepted =
      for {k, {type, _}} <- decisions, type in [:known, :updates], into: MapSet.new(), do: k

    aliases =
      for {r, d, evidence} <- checked,
          evidence in [:claim, :approved, :simple, :panel],
          code = d.food["barcode"],
          key(code) in accepted,
          [target] <- [codes[key(code)]],
          [legacy] <- [urls[r["source"]]],
          is_nil(legacy["barcode"]),
          Retail.same_pack?(target, legacy),
          Retail.corroborates?(target, r),
          into: %{},
          do: {legacy["id"], target["id"]}

    File.write!("#{dir}/aliases.json", Jason.encode!(aliases))

    for type <- [:retail, :pending, :updates] do
      list = for {_, {^type, f}} <- decisions, do: f

      if length(list) != MapSet.size(MapSet.new(list, & &1["id"])),
        do: raise("Identità duplicate nel lotto #{type}")

      write_cards("#{dir}/#{type}.json", list)
    end

    if parquet == "--stores-only" do
      # A split supersedes the old combined card even when every new
      # article was refused. Never carry over stale cross-store links.
      split =
        for r <- rows,
            is_nil(r["barcode"]),
            c = Barcode.normalize(r["source_code"]),
            into: MapSet.new(),
            do: key(c)

      snapshot(dir, decisions, split)
    end

    storage = File.read!("priv/storage.json") |> Jason.decode!()

    audit =
      Enum.map(decisions, fn {k, {type, f}} ->
        # Join judgments by the original identifiers even for a refusal,
        # an invalid barcode or an update to a differently named reference.
        articles =
          for {row, _, _} <- Map.fetch!(groups, k) do
            Map.take(
              row,
              ~w(dataset external_id source_code nutrition_issue storage storage_estimated)
            )
          end

        catalog_id = if type in [:retail, :pending, :known, :updates], do: f["id"]

        entry = %{
          id: k,
          status: type,
          name: f["name"],
          catalog_id: catalog_id,
          articles: articles
        }

        entry = Map.merge(entry, usage(type, f, base, storage))

        case type do
          :conflict ->
            old =
              for card <- urls[f["source"]] || [], do: Map.take(card, ~w(barcode name pack unit))

            Map.merge(entry, %{
              store: f["store"],
              source: f["source"],
              barcode: f["barcode"],
              previous: old
            })

          status when status in [:identity_conflict, :off_animal] ->
            p = off[Barcode.normalize(f["barcode"])] || %{}

            Map.merge(entry, %{
              store: f["store"],
              source: f["source"],
              barcode: f["barcode"],
              brand: f["brand"],
              off_name: p["product_name"],
              off_brands: p["brands"]
            })

          _ ->
            entry
        end
      end)

    for {file, entries} <- [
          {"audit", audit},
          {"identity_conflicts",
           Enum.filter(audit, &(&1.status in [:identity_conflict, :conflict]))}
        ] do
      lines =
        Enum.map(entries, fn entry ->
          # Atom ordering depends on VM load order. Keep the report byte-stable.
          fields = Map.new(entry, fn {k, v} -> {Atom.to_string(k), v} end)
          [Jason.encode!(fields), "\n"]
        end)

      File.write!("#{dir}/#{file}.jsonl", lines)
    end

    IO.inspect(Enum.frequencies_by(decisions, fn {_, {t, _}} -> t end))
  end

  # A store-only refresh cannot reconstruct the independent supplements.
  # Keep them separate from decisions and reuse a prior table only if the
  # same listing, ingredients and pack still match. Never reapply an old
  # approval over a contrary panel.
  defp snapshot(dir, decisions, split) do
    previous =
      for {type, path} <- [
            retail: "priv/products/retail.json",
            pending: "priv/retail/pending.json"
          ],
          f <- Jason.decode!(File.read!(path)),
          do: {type, f}

    old = Map.new(previous, fn {type, f} -> {index(f), {type, f}} end)
    statuses = Map.new(decisions)

    refreshed =
      for {key, {type, f}} <- decisions, type in [:retail, :pending] do
        case old[key] do
          {:retail, %{"nutrition_source" => "https://it.openfoodfacts.org/" <> _} = prior} ->
            # Compare declared fields only. A generic estimate is never a
            # competing measured panel or evidence that the sale pack changed.
            estimate =
              f["estimated"] == true and
                (is_binary(f["retail_reference"]) or
                   (f["weight_basis"] == "edible" and
                      f["nutrition_source"] == RetailStaples.identify(f) and
                      is_binary(f["nutrition_source"])))

            listing =
              if estimate, do: Dispensa.Discovery.RetailReference.as_sold(f), else: f

            if (type == :pending or estimate) and same_listing?(prior, listing),
              do: {:retail, prior},
              else: {type, f}

          _ ->
            {type, f}
        end
      end

    retained =
      for {type, f} <- previous,
          index(f) not in split,
          keep_previous?(f, statuses[index(f)]),
          do: {type, f}

    cards = refreshed ++ Enum.map(retained, &Dispensa.Discovery.RetailLabels.complete/1)
    true = length(cards) == MapSet.size(MapSet.new(cards, fn {_, f} -> index(f) end))
    File.mkdir!("#{dir}/catalog")

    for type <- [:retail, :pending] do
      foods = for {^type, f} <- cards, do: f

      {extra, stores} =
        Enum.split_with(foods, &(&1["off_revision"] != nil or &1["spesaveg_verdict"] != nil))

      write_cards("#{dir}/catalog/#{type}.json", Enum.sort_by(stores, &index/1) ++ extra)
    end
  end

  # A photographed variant must be authorised again by the current listing.
  defp keep_previous?(%{"review_source" => _, "spesaveg_verdict" => _}, nil), do: true
  defp keep_previous?(%{"review_source" => _}, _), do: false
  defp keep_previous?(_, nil), do: true

  defp keep_previous?(prior, {:unknown, current}) do
    (is_binary(prior["vegan_source"]) or is_binary(prior["panel_source"])) and
      not Retail.retailer_panel?(current) and
      Enum.all?(~w(source name brand sales_name), &(prior[&1] == current[&1]))
  end

  defp keep_previous?(_, _), do: false

  defp same_listing?(prior, current) do
    Enum.all?(
      ~w(id source name brand ingredients allergens sales_name),
      &(prior[&1] == current[&1])
    ) and
      current["unit"] in [nil, prior["unit"]] and
      (prior["pack"] || prior["sale_pack"]) == current["pack"] and
      Enum.all?(
        @main,
        &(is_nil(current[&1]) or (is_number(prior[&1]) and abs(prior[&1] - current[&1]) <= 0.1))
      )
  end

  defp write_cards(path, list) do
    File.write!(path, ["[\n", Enum.map_join(list, ",\n", &Jason.encode!/1), "\n]\n"])
  end

  # Apply the same storage and label precedence as Catalog before asking the
  # menu engine. An update itself only contains changed fields, not a product.
  defp usage(kind, f, base, storage) when kind in [:retail, :known, :updates] do
    id = f["id"]
    {raw, update} = if kind == :updates, do: {Map.fetch!(base, id), f}, else: {f, nil}
    card = raw |> Catalog.with_storage(storage, update) |> Dispensa.MenuForms.apply_to()
    food = if update, do: Retail.apply_updates(%{id => card}, %{id => update})[id], else: card
    info = Dispensa.Bands.info(food)

    %{
      usage: if(info.eligible, do: :automatic, else: :manual),
      role: info.role,
      storage: food["storage"]
    }
  end

  defp usage(:pending, f, _, _), do: %{usage: :pending, storage: f["storage"]}
  defp usage(_, _, _, _), do: %{usage: :excluded}

  def decide(rs, existing, off, base) do
    {r, d, _} = hd(rs)

    eligible =
      Enum.filter(rs, fn {_, _, reason} -> reason in [:approved, :claim, :panel, :simple] end)

    cond do
      Enum.any?(rs, fn {_, _, why} -> why in [:animal, :destination, :protected, :alcohol] end) ->
        {Enum.find_value(rs, fn {_, _, w} ->
           if w in [:animal, :destination, :protected, :alcohol], do: w
         end), r}

      length(existing) > 1 ->
        {:duplicate, r}

      existing != [] ->
        update(hd(existing), rs)

      exclusion = Retail.off_exclusion(Enum.map(rs, &elem(&1, 0)), off[d.food["barcode"]]) ->
        {exclusion, r}

      eligible == [] ->
        {elem(hd(rs), 2), r}

      true ->
        {row, decision, why} =
          Enum.min_by(eligible, fn {f, d, _} ->
            {d.stage != :classified, not valid(f), f["ingredients"] == "", f["source"]}
          end)

        create(row, decision, why, rs, off[d.food["barcode"]], base)
    end
  end

  def valid(f), do: is_nil(f["nutrition_issue"]) and Screen.valid_macros?(f)

  # A description may be unusable as culinary evidence while still naming
  # the exact existing item. In that case add only the store, never its data.
  defp exact_listing?(r, d, f) do
    is_binary(f["barcode"]) and f["barcode"] == r["barcode"] and
      :description in d.reasons and :identity not in d.reasons and
      r["name"] == f["name"] and Retail.same_pack?(r, f)
  end

  # For an old listing without a GTIN require the original URL and full
  # table. A quantity like "500 g 1" needs confirmation from a second store.
  defp confirmed_pack?(r, f, rs) do
    Retail.same_pack?(r, f) or
      (is_nil(r["pack"]) and is_number(f["pack"]) and f["pack"] == round(f["pack"]) and
         f["unit"] in ["g", "ml"] and
         (r["quantity"] || "") =~
           ~r/^\s*#{round(f["pack"])}\s*#{f["unit"]}(?:\s+1|\s+\d+\s+porzioni)?\s*$/iu and
         Retail.same_pack?(Map.put(r, "pack", f["pack"]), f) and
         Enum.any?(rs, fn {other, _, why} ->
           other["store"] != r["store"] and other["barcode"] == r["barcode"] and
             why in [:claim, :approved, :panel, :simple] and Retail.same_pack?(other, f)
         end))
  end

  def update(f, rs) do
    links =
      for {r, d, w} <- rs,
          w != :identity or exact_listing?(r, d, f),
          r["store"] not in Stores.outlets(f),
          into: %{},
          do: {r["store"], r["source"]}

    attrs =
      for {r, _, w} <- rs, w != :identity, reduce: %{} do
        acc ->
          close =
            valid(r) and r["unit"] == f["unit"] and
              Enum.all?(@main, fn k ->
                is_number(f[k]) and abs(r[k] - f[k]) <= max(0.1, f[k] * 0.03)
              end)

          fields =
            ~w(sales_name allergens brand label_photo) ++
              if(close, do: ~w(fiber sugars salt saturated), else: []) ++
              if(
                close and f["weight_basis"] in [nil, "net"] and r["weight_basis"] in [nil, "net"],
                do: ["pack"],
                else: []
              ) ++
              if w in [:approved, :panel] and r["ingredients"] != "",
                do: ["ingredients"],
                else: []

          additions =
            for k <- fields,
                f[k] in [nil, ""],
                r[k] not in [nil, ""],
                not (k == "brand" and r[k] =~ ~r/^animale\b/iu and
                       (r["source_title"] || r["name"]) =~ ~r/senza gelatina\b/iu),
                into: %{},
                do: {k, r[k]}

          additions =
            if f["storage"] in [nil, "unknown"] and r["storage"] not in [nil, "unknown"],
              do: Map.merge(additions, Map.take(r, ~w(storage storage_source storage_estimated))),
              else: additions

          Map.merge(additions, acc)
      end

    gtin =
      Enum.find_value(rs, fn {r, d, w} ->
        if is_nil(f["barcode"]) and w in [:claim, :approved, :simple, :panel] and
             r["source"] == f["source"] and confirmed_pack?(r, f, rs), do: d.food["barcode"]
      end)

    attrs = if gtin, do: Map.put(attrs, "barcode", gtin), else: attrs

    if (links != %{} or attrs != %{}) and (is_binary(f["barcode"]) or is_binary(gtin)),
      do:
        {:updates,
         %{
           "id" => f["id"],
           "barcode" => f["barcode"],
           "original_source" => if(gtin, do: f["source"]),
           "fields" => attrs,
           "stores" => links,
           "sources" => for({r, _, _} <- rs, is_binary(r["source"]), do: r["source"])
         }},
      else: {:known, f}
  end

  def enrich(f, rs, off, base) do
    replacement = Enum.find_value(rs, fn {r, _, _} -> if valid(r), do: r end)

    cond do
      valid(f) ->
        f

      f["nutrition_issue"] in ~w(drained_basis prepared_basis ambiguous) ->
        f

      replacement != nil and f["unit"] == replacement["unit"] ->
        replace_table(f, replacement)

      off != nil and not Screen.conflicting?(off) and
        not ArchiveRecovery.animal?(off["ingredients_text"] || "") and
        off["data_quality_errors_tags"] in [nil, []] and off["conflict"] != true and
          Barcode.unit(off) == f["unit"] ->
        t = Barcode.draft(off, off["code"])

        if Screen.valid_macros?(t) and Barcode.serving_matches?(off, f["unit"]) and
             Enum.all?(@main, fn k -> is_nil(f[k]) or abs(f[k] - t[k]) <= 0.1 end),
           do: replace_table(f, t),
           else: RetailStaples.estimate(f, base)

      true ->
        RetailStaples.estimate(f, base)
    end
  end

  def replace_table(f, t),
    do:
      f
      |> Map.drop(@nutrients)
      |> Map.merge(Map.take(t, @nutrients))
      |> Map.merge(%{
        "nutrition_issue" => nil,
        "nutrition_source" => t["source"],
        "nutrition_note" => "Tabella recuperata per codice da " <> t["source"]
      })

  def create(r, d, why, rs, off, base) do
    f = enrich(r, rs, off, base)
    d = if f == r, do: d, else: PublicProduct.assess_retail(f)
    d = Retail.classify(f, d)

    food =
      d.food
      |> Map.merge(Map.take(f, @meta ++ ~w(nutrition_source weight_basis sale_pack)))
      |> Map.put("article_codes", [r["external_id"]])
      |> Map.put("added_at", 1_798_329_600)

    food =
      Enum.reduce(rs, food, fn {other, _, _}, a ->
        if is_binary(other["source"]),
          do: Stores.associate(a, other["store"], other["source"]),
          else: a
      end)

    food =
      if f["review_source"] do
        Map.merge(
          food,
          Map.take(
            f,
            ~w(review_source review_published review_checked ingredients_source piece_count)
          )
        )
      else
        food
      end

    food = if food["ingredients"] != "", do: Map.delete(food, "vegan_claim"), else: food
    food = if r["dataset"] == "fresh", do: Map.put(food, "asin", r["external_id"]), else: food

    cond do
      d.stage == :classified and d.attempted != [:recipe_only] and
          (food["ingredients"] != "" or Screen.unlisted?(food)) ->
        {:retail, food}

      true ->
        food =
          food
          |> Map.drop(~w(roles menu_form))
          |> Map.merge(%{
            "manual_only" => true,
            "archive" => true,
            "retail_hold" => true,
            "evidence" => to_string(why),
            "nutrition_issue" => f["nutrition_issue"]
          })

        food =
          if f["nutrition_issue"] == "drained_basis",
            do:
              Map.merge(food, %{
                "pack" => nil,
                "weight_basis" => "drained",
                "nutrition_note" =>
                  "Valori per 100 g di prodotto sgocciolato. Peso della confezione da verificare."
              }),
            else: food

        food =
          if food["ingredients"] == "" do
            Map.merge(food, %{
              "evidence" => "label",
              "nutrition_note" =>
                String.trim(
                  (food["nutrition_note"] || "") <>
                    " Lista ingredienti assente. Verifica la confezione."
                )
            })
          else
            food
          end

        if valid(f) or (f["nutrition_issue"] == "drained_basis" and Screen.valid_macros?(f)),
          do: {:retail, food},
          else: {:pending, food}
    end
  end
end

apply(ImportRetail, :run, System.argv())
