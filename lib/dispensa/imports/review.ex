defmodule Dispensa.Imports.Review do
  @moduledoc """
  Read-only reconciliation. Only the authenticated kitchen's catalog and
  confirmed aliases are passed in. Neither a hint nor a photographed pack
  represents a confirmed identity, quantity or vegan verdict.
  """

  alias Dispensa.Imports.{Document, ReceiptLabels}
  alias Dispensa.{Discovery, Kitchen, Stores}

  defdelegate parse(bytes), to: Document

  # A newer export may append more observations and products. They do
  # not turn the same source receipt into a second purchase.
  def fingerprint(%{"receipt" => %{} = receipt, "sources" => sources}) do
    # Store recognition was added after the first scans. A new hint must
    # still reopen the old purchase and all of its links and movements.
    receipt =
      if receipt["source"] == "scan" and sources == %{"scan" => "OCR"},
        do: Map.merge(receipt, %{"store_hint" => nil, "store_verified" => false}),
        else: receipt

    digest({sources[receipt["source"]], receipt})
  end

  def fingerprint(doc), do: digest(doc)

  defp digest(doc) do
    :crypto.hash(:sha256, :erlang.term_to_binary(doc, [:deterministic]))
    |> Base.encode16(case: :lower)
  end

  def totals(doc) do
    lines = get_in(doc, ["receipt", "lines"]) || []
    paid = sum(lines, "paid_cents")

    %{
      gross: sum(lines, "gross_cents"),
      discount: sum(lines, "discount_cents"),
      paid: paid,
      valid?: is_nil(doc["receipt"]) or paid == doc["receipt"]["total_cents"]
    }
  end

  defp sum(lines, field), do: Enum.reduce(lines, 0, fn line, total -> total + line[field] end)

  def rows(doc, foods, aliases, store) do
    lines = Enum.group_by(get_in(doc, ["receipt", "lines"]) || [], & &1["key"])
    observations = Enum.group_by(doc["observations"] || [], & &1["key"])
    catalog = index(foods)

    for p <- doc["products"] do
      key = p["key"]
      bought = Map.get(lines, key, [])
      seen = Map.get(observations, key, [])
      {match, candidates} = resolve(p, bought, catalog, aliases, store)

      %{
        key: key,
        product: p,
        lines: bought,
        observations: seen,
        paid: if(bought != [], do: sum(bought, "paid_cents")),
        packages:
          if(bought != [] and Enum.all?(bought, & &1["packages"]), do: sum(bought, "packages")),
        # Overlapping photos are lower bounds on the same containers.
        visible: Enum.max_by(seen, &(&1["visible"] || 0), fn -> nil end)["visible"],
        match: match,
        candidates: candidates,
        warnings: warnings(p, seen, match, foods[List.first(candidates)])
      }
    end
  end

  def alias_key(store, raw) do
    # A leading purchase multiplier varies from one receipt to the next.
    raw = String.replace(raw || "", ~r/^\s*\d{1,4}\s*[x×]\s+/iu, "")

    with shop when shop != "" <- normalize(store),
         description when description != "" <- normalize(raw) do
      shop <> ":" <> description
    else
      _ -> nil
    end
  end

  # Filter name-based receipt candidates before ranking, not after
  # picking a winner. Exact barcodes and confirmed store aliases retain
  # their identity even when store coverage in the catalogue is incomplete.
  defp at_store?(food, store),
    do: store not in Stores.retailers() or store in Stores.outlets(food)

  # A manual lookup can explicitly use the entire catalogue by omitting
  # the retailer. Query terms may occur in different fields.
  def search(foods, query, store, candidates) do
    terms = words(query) |> Enum.map(&search_term/1)

    results =
      for {id, food} <- foods, terms != [], at_store?(food, store) do
        outlets = Stores.outlets(food)
        name = normalize(food["name"])

        fields =
          [name, food["brand"], food["barcode"], food["ingredients"] | outlets] ++
            (food["article_codes"] || [])

        text = fields |> Enum.join(" ") |> normalize()
        missing = Enum.reject(terms, &String.contains?(text, &1))

        if missing == [] or (id in candidates and missing == ["bio"] and length(terms) > 1) do
          rank =
            {id not in candidates, store not in outlets, missing != [],
             -Enum.count(terms, &String.contains?(name, &1)), name, id}

          {rank, food}
        end
      end

    results
    |> Enum.reject(&is_nil/1)
    |> Enum.sort()
    |> Enum.take(15)
    |> Enum.map(&elem(&1, 1))
  end

  defp search_term(term) when term in ~w(lattina lattine scatola scatole),
    do: ["lattin", "scatol"]

  defp search_term(term), do: term

  defp index(foods) do
    bundled = Kitchen.catalog("catalog")

    cond do
      map_size(foods) < map_size(bundled) ->
        build_index(foods)

      foods === bundled ->
        base_index(:bundled, bundled)

      true ->
        # Live receipt reviews see the bundled cards with their verified
        # shops attached. Reuse that index when only new products were added.
        base_foods = Discovery.base_snapshot_data().foods
        base_idx = base_index(:snapshot, base_foods)

        if foods === base_foods do
          base_idx
        else
          patch_index(foods, base_foods, base_idx) ||
            patch_index(foods, bundled, base_index(:bundled, bundled)) ||
            build_index(foods)
        end
    end
  end

  defp patch_index(foods, base_foods, base_idx) do
    {added, modified?} =
      Enum.reduce_while(foods, {[], false}, fn {id, f}, {added, _} ->
        case Map.fetch(base_foods, id) do
          {:ok, ^f} -> {:cont, {added, false}}
          {:ok, _} -> {:halt, {added, true}}
          :error -> {:cont, {[{id, f} | added], false}}
        end
      end)

    if modified? or map_size(foods) - length(added) != map_size(base_foods) do
      nil
    else
      Enum.reduce(added, base_idx, fn {id, f}, acc ->
        card = %{food: f, brand: normalize(f["brand"]), words: words(f["name"])}
        cards = Map.put(acc.cards, id, card)

        codes =
          case f["barcode"] do
            nil -> acc.codes
            code -> Map.update(acc.codes, code, [id], &[id | &1])
          end

        names =
          Enum.reduce(card.words, acc.names, fn token, m ->
            Map.update(m, token, [id], &[id | &1])
          end)

        heads =
          case card.words do
            [head | _] ->
              Enum.reduce(head_keys(head), acc.heads, fn key, m ->
                Map.update(m, key, [id], &[id | &1])
              end)

            _ ->
              acc.heads
          end

        %{cards: cards, codes: codes, names: names, heads: heads}
      end)
    end
  end

  defp base_index(kind, foods) do
    key = {__MODULE__, :base_index, kind}

    case :persistent_term.get(key, nil) do
      nil -> tap(build_index(foods), &:persistent_term.put(key, &1))
      index -> index
    end
  end

  defp build_index(foods) do
    cards =
      Map.new(foods, fn {id, f} ->
        {id, %{food: f, brand: normalize(f["brand"]), words: words(f["name"])}}
      end)

    by_code = for {id, card} <- cards, code = card.food["barcode"], do: {code, id}
    by_name = for {id, card} <- cards, token <- card.words, do: {token, id}
    by_head = for {id, %{words: [head | _]}} <- cards, key <- head_keys(head), do: {key, id}
    group = fn pairs -> Enum.group_by(pairs, &elem(&1, 0), &elem(&1, 1)) end
    %{cards: cards, codes: group.(by_code), names: group.(by_name), heads: group.(by_head)}
  end

  # With at most one substituted character, at least one of the first
  # two pairs still agrees. Avoid comparing each line with the full catalog.
  defp head_keys(<<a::binary-size(2), b::binary-size(2), _::binary>>), do: [{0, a}, {2, b}]
  defp head_keys(short), do: [short]

  defp resolve(%{"expense_only" => true}, _, _, _, _), do: {:excluded, []}

  defp resolve(p, lines, index, aliases, store) do
    codes = Map.get(index.codes, p["barcode"], [])

    local =
      for line <- lines,
          key = alias_key(store, line["raw"]),
          id = aliases[key],
          Map.has_key?(index.cards, id),
          uniq: true,
          do: id

    brand = normalize(p["brand"])
    words = words(p["name"])

    cond do
      codes != [] ->
        exact(:barcode, codes, index.cards, p, brand, words)

      local != [] ->
        exact(:alias, local, index.cards, p, brand, words)

      brand == "" and lines != [] and is_nil(p["barcode"]) and is_nil(p["barcode_candidate"]) ->
        receipt_matches(p, index, store)

      true ->
        similar(p, index, brand, words, if(lines != [], do: store))
    end
  end

  # On a till slip, the brand can precede or follow the description.
  # A weight or abbreviated token is only evidence for the review. Never
  # change the source line, infer stock, or promote a guess to an alias.
  @measure ~r/\b(kg|gr|gp|g|ml|cl)\s*(\d{1,5})\b|\b(\d{1,5})\s*(kg|gr|gp|g|ml|cl)\b/u

  # For drained packs, require a single printed weight on each original
  # line. The till multiplier is a count, not a second weight. Reject
  # other numbers, including a decimal split by punctuation normalization.
  def receipt_grams?(line, grams) do
    raw = line["raw"]
    name = if line["packages"], do: String.replace(raw, ~r/^\d{1,4}\s*[x×]\s+/iu, ""), else: raw
    text = normalize(name)

    measure(text) == {"g", grams} and
      not Regex.match?(~r/\d/u, String.replace(text, @measure, " "))
  end

  defp measure(text) do
    case Regex.scan(@measure, text) do
      [] -> nil
      [[_, unit, count]] -> receipt_size(unit, count)
      [[_, "", "", count, unit]] -> receipt_size(unit, count)
      _ -> :ambiguous
    end
  end

  defp receipt_matches(p, index, store) do
    text =
      p["name"]
      |> String.replace(~r/\b([0158]{1,2})[,.)]\s*(?=\p{L}{2})/u, "\\1")
      |> normalize()

    size = measure(text)
    description = String.replace(text, @measure, " ") |> String.trim()

    case rank_receipt(p, index, store, description, size) do
      {:none, []} = miss when is_tuple(size) ->
        # A clipped brand initial can be printed twice by OCR. Prefer a
        # literal two-letter match and only retry directly after a weight.
        # Do not change the original text, fingerprint or saved alias.
        case Regex.split(@measure, text) do
          [name, <<32, c, c>>] when c in ?a..?z ->
            rank_receipt(p, index, store, String.trim(name) <> " " <> <<c>>, size)

          _ ->
            miss
        end

      result ->
        result
    end
  end

  defp rank_receipt(p, index, store, description, size) do
    initial = if size && Regex.match?(~r/\s[a-z]\z/, description), do: String.last(description)
    # A serif I is often read as T or 1 in the grade before "scelta".
    # Never rewrite the purchased label or turn an explicit I/II into III.
    tokens =
      description
      |> String.replace(~r/\b(?:iti|i1i|1ii|ii1) (?=scel)/u, "iii ")
      |> words()
      |> Enum.map(&ReceiptLabels.glyphs/1)

    ids =
      for token <- tokens,
          key <- head_keys(token),
          id <- Map.get(index.heads, key, []),
          at_store?(index.cards[id].food, store),
          uniq: true,
          do: id

    ranked =
      for id <- ids,
          card = index.cards[id],
          size == nil or size == {card.food["unit"], card.food["pack"]},
          # A nominal bakery weight cannot identify a specific variety.
          card.food["pack_estimated"] != true or card.words -- tokens == [],
          is_nil(initial) or String.starts_with?(card.brand, initial),
          not incompatible?(p, "", card),
          score = receipt_score(tokens, card, size) do
        preferred = store in Stores.outlets(card.food) and not is_nil(store)
        {-score, not preferred, length(card.words), id}
      end

    case Enum.sort(ranked) do
      [] ->
        case canned_suggestions(p, index, ids, store, tokens, size) do
          [] -> {:none, []}
          suggestions -> {:suggestion, suggestions}
        end

      [{best, _, _, _} | _] = hits ->
        # A weaker, misspelled alternative should not compete with an
        # exact description. Equal evidence still needs a variant check.
        ids = for {^best, _, _, id} <- hits, do: id
        {:uncertain, Enum.take(ids, 5)}
    end
  end

  # Till descriptions of canned pulses may use a crop and a variety
  # instead of the packaging. Require the exact head word, check the
  # ingredients for the crop, and leave the format, such as 2 × 130 g, to the
  # shopper.
  @can_words ~w(lattina scatola barattolo sgocciolati sgocciolate sgocciolato sgocciolata)
  defp canned_suggestions(p, index, ids, store, tokens, size) do
    matches =
      for id <- ids,
          card = index.cards[id],
          [head | _] <- [card.words],
          head in tokens and byte_size(head) >= 5,
          store in [nil, ""] or store in Dispensa.Stores.outlets(card.food),
          is_nil(size) or size == {card.food["unit"], card.food["pack"]},
          not incompatible?(p, "", card),
          Enum.any?(card.words, &(&1 in @can_words)),
          Enum.reject(card.words -- @can_words, &(&1 =~ ~r/\A(?:\d+|g|x)\z/)) -- tokens == [],
          [crop] <- [(tokens -- card.words) -- ~w(bio biologico biologica)],
          crop in ~w(soia fagioli legumi) and crop in words(card.food["ingredients"]),
          do: id

    matches |> Enum.sort() |> Enum.take(5)
  end

  # A damaged R in the Italian "GR" abbreviation may read as P.
  defp receipt_size("kg", n), do: {"g", String.to_integer(n) * 1000}
  defp receipt_size("cl", n), do: {"ml", String.to_integer(n) * 10}
  defp receipt_size("ml", n), do: {"ml", String.to_integer(n)}
  defp receipt_size(_, n), do: {"g", String.to_integer(n)}

  # Require the actual product term, not just an ingredient or the brand.
  # Every meaningful token must be accounted for, including a variant.
  defp receipt_score(tokens, %{words: [head | _] = name, brand: brand}, size)
       when length(tokens) in 1..16 do
    if Enum.any?(tokens, &(term_score(&1, head, false) >= 2)) and
         (length(tokens) > 1 or size != nil or name == tokens or byte_size(head) >= 9) do
      last = List.last(tokens)

      {scores, _} =
        Enum.map_reduce(tokens, name ++ String.split(brand), fn token, remaining ->
          {score, word} =
            remaining
            |> Enum.map(&{term_score(token, &1, token == last), &1})
            |> Enum.max(fn -> {0, nil} end)

          {score, List.delete(remaining, word)}
        end)

      if 0 not in scores and Enum.max(scores) >= 3, do: Enum.sum(scores)
    end
  end

  defp receipt_score(_, _, _), do: nil

  defp term_score(term, term, _), do: 4

  defp term_score(term, word, last) do
    n = byte_size(term)

    cond do
      (n >= 4 or (last and n >= 2)) and String.starts_with?(word, term) -> 3
      n >= 5 and byte_size(word) >= n and one_error?(term, binary_part(word, 0, n)) -> 2
      true -> 0
    end
  end

  defp one_error?(<<x, xs::binary>>, <<x, ys::binary>>), do: one_error?(xs, ys)
  defp one_error?(<<_, xs::binary>>, <<_, xs::binary>>), do: true
  defp one_error?(_, _), do: false

  defp exact(type, [id], cards, p, brand, words) do
    card = cards[id]
    # An abbreviation on a receipt may not resemble the product's full name.
    conflict =
      incompatible?(p, brand, card) or
        (type == :alias and p["barcode"] != nil) or
        (type == :barcode and words != [] and words -- card.words == words and
           not Regex.match?(~r/\A(?:ean|codice|barcode|prodotto|\d)/i, p["name"]))

    {if(conflict, do: :uncertain, else: type), [id]}
  end

  defp exact(_, ids, _, _, _, _), do: {:uncertain, ids |> Enum.sort() |> Enum.take(5)}

  # Use hints only to order candidates independently supported by words
  # and format. No name-based match can resolve a conflicting known GTIN.
  defp similar(p, index, brand, words, store) do
    hints = [p["catalog_id_hint"] | p["candidates"] || []]

    matches =
      for token <- words, id <- Map.get(index.names, token, []), uniq: true, do: id

    ranked =
      for id <- matches,
          card = index.cards[id],
          at_store?(card.food, store),
          not incompatible?(p, brand, card),
          is_nil(p["barcode_candidate"]) or is_nil(card.food["barcode"]) or
            p["barcode_candidate"] == card.food["barcode"],
          same_product?(words, brand, card) or label_match?(p, card.food) or
            partial_name?(p, words, brand, card) do
        likely =
          brand != "" and brand == card.brand and equivalent?(words, card.words) and
            not Regex.match?(~r/probabil|…|\.\.\./iu, p["name"]) and
            p["label_review_required"] != true and
            is_nil(p["barcode"]) and is_nil(p["barcode_candidate"])

        {likely, length(words) - length(words -- card.words), id in hints, id}
      end
      |> Enum.sort_by(fn {likely, count, hint, id} -> {not likely, -count, not hint, id} end)
      |> Enum.take(5)

    case ranked do
      [] -> {:none, []}
      [{true, _, _, id}] -> {:likely, [id]}
      list -> {:uncertain, Enum.map(list, &elem(&1, 3))}
    end
  end

  # Long, matching ingredient lists can identify a possible variant even
  # when the photograph did not capture the brand. Never auto-link it.
  defp label_match?(p, food) do
    is_binary(p["ingredients"]) and byte_size(p["ingredients"]) >= 40 and
      p["per_100_g"]["kcal"] == food["kcal"] and
      normalize(p["ingredients"]) == normalize(food["ingredients"])
  end

  defp partial_name?(p, words, brand, card) do
    shared = Enum.filter(words, &(&1 in card.words))

    descriptive =
      shared --
        ~w(salsa misto mix crema preparato preparazione bio vegetale vapore pronto piatto confezione)

    cond do
      descriptive == [] ->
        false

      brand != "" and brand == card.brand and Regex.match?(~r/probabil|…|\.\.\./iu, p["name"]) ->
        true

      brand != "" ->
        false

      words != [] and Enum.take(card.words, length(words)) == words ->
        length(words) >= 2 or String.length(hd(words)) >= 9

      p["pack"] != nil and p["pack"] == card.food["pack"] ->
        length(shared) >= 2 or Enum.any?(descriptive, &(String.length(&1) >= 7))

      true ->
        false
    end
  end

  # Sharing a cooking method ("al vapore") or ingredient ("pomodoro") is
  # insufficient. A brand on an OCR line can be part of the name itself.
  defp same_product?(a, brand, %{brand: other, words: b}) do
    generic = ~w(salsa misto mix crema preparato preparazione bio vegetale vapore fagioli)
    brand_on_line = other != "" and String.split(other) -- a == []
    a = if brand == "" and brand_on_line, do: a -- String.split(other), else: a

    cond do
      a == [] ->
        false

      Enum.sort(a) == Enum.sort(b) ->
        true

      brand == "" and not brand_on_line ->
        false

      "bio" in a and "bio" not in b ->
        false

      "sale" in a != "sale" in b ->
        false

      length(a) >= 2 and a -- b == [] ->
        true

      true ->
        Enum.find(a, &(&1 not in generic)) in b and
          Enum.find(b, &(&1 not in generic)) in a
    end
  end

  defp equivalent?(a, b) do
    neutral = ~w(bio classica naturale fermentazione)
    a == b or (a -- neutral != [] and Enum.sort(a -- neutral) == Enum.sort(b -- neutral))
  end

  defp incompatible?(p, brand, %{brand: other, food: f}) do
    different?(p["barcode"], f["barcode"]) or different?(p["unit"], f["unit"]) or
      different?(p["pack"], f["pack"]) or different?(p["receipt_g"], f["pack"]) or
      (different?(p["net_g"], f["pack"]) and p["drained_g"] != f["pack"]) or
      (brand != "" and other != "" and brand != other and
         not String.starts_with?(other, brand <> " "))
  end

  defp different?(a, b), do: not is_nil(a) and not is_nil(b) and a != b

  defp words(name) do
    normalize(name)
    |> String.split()
    |> Enum.reject(
      &(&1 in ~w(di da con al del alla in per il lo una gli le nel probabile probabili) or
          String.length(&1) < 2)
    )
    |> Enum.uniq()
  end

  defp normalize(s) do
    (s || "")
    |> String.downcase()
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{M}+/u, "")
    |> String.replace(~r/[^\p{L}\d]+/u, " ")
    |> String.trim()
  end

  defp warnings(_p, _seen, :excluded, _food), do: ["Solo storico della spesa."]

  defp warnings(p, seen, match, food) do
    nutrients = p["per_100_g"] || %{}

    [
      if(p["barcode_candidate"],
        do: "Codice ipotizzato. Leggi il codice sulla confezione prima di confermare."
      ),
      if(match == :none, do: "Prova il nome completo o controlla il codice sulla confezione."),
      if(match == :suggestion,
        do: "Controlla sulla confezione la variante e il peso sgocciolato prima di collegarla."
      ),
      if(match == :uncertain,
        do: "Verifica marca, variante e codice a barre prima di collegare la scheda."
      ),
      if(p["pack"] == nil, do: "Conferma il formato prima di convertire in grammi o millilitri."),
      if(p["drained_g"], do: "Controlla se i valori si riferiscono al peso netto o sgocciolato."),
      if(food && food["nutrition_note"], do: food["nutrition_note"]),
      if(p["requires_cooking"], do: p["label_instructions"] || "Da cuocere prima del consumo."),
      if(p["label_review_required"],
        do: "Il retro è da rileggere. Verifica la tabella nutrizionale."
      ),
      if(
        is_number(nutrients["kcal"]) and is_number(nutrients["kj"]) and
          abs(nutrients["kcal"] * 4.184 - nutrients["kj"]) > max(5, nutrients["kj"] * 0.03),
        do: "Controlla l’energia in kcal e kJ sul retro della confezione."
      ),
      if(length(seen) > 1,
        do: "Più foto dello stesso prodotto. Verifica il conteggio senza sommare le immagini."
      ),
      if(food && Enum.any?(comparison(p, food), &(&1.status == :conflict)),
        do: "Alcuni campi differiscono dalla scheda. I dati del catalogo restano invariati."
      )
    ]
    |> Enum.reject(&is_nil/1)
  end

  @identity [
    {"name", "Nome"},
    {"brand", "Marca"},
    {"barcode", "Codice a barre"},
    {"nutrition_basis", "Base dei valori"},
    {"pack", "Formato"},
    {"unit", "Unità"},
    {"net_g", "Netto (g)"},
    {"drained_g", "Sgocciolato (g)"},
    {"receipt_g", "Scontrino (g)"},
    {"ingredients", "Ingredienti"}
  ]
  @nutrition [
    {"kcal", "Energia (kcal)"},
    {"kj", "Energia (kJ)"},
    {"fat", "Grassi"},
    {"saturated", "Saturi"},
    {"carbs", "Carboidrati"},
    {"sugars", "Zuccheri"},
    {"fiber", "Fibre"},
    {"protein", "Proteine"},
    {"salt", "Sale"}
  ]

  def comparison(product, food) do
    data = Map.merge(product, product["per_100_g"] || %{})

    for {field, label} <- @identity ++ @nutrition,
        field not in ~w(net_g drained_g receipt_g kj nutrition_basis) or data[field] != nil or
          food[field] != nil do
      a = if data[field] != "", do: data[field]
      b = if food[field] != "", do: food[field]

      status =
        cond do
          a == nil and b == nil -> :missing
          a == nil -> :catalog
          b == nil -> :incoming
          a == b -> :same
          is_binary(a) and is_binary(b) and normalize(a) == normalize(b) -> :same
          true -> :conflict
        end

      %{field: label, incoming: a, catalog: b, status: status}
    end
  end
end
