defmodule Dispensa.Imports.Review do
  @moduledoc """
  Read-only reconciliation. Only the authenticated kitchen's catalog and
  confirmed aliases are passed in. Neither a hint nor a photographed pack
  represents a confirmed identity, quantity or vegan verdict.
  """

  alias Dispensa.Imports.Document

  defdelegate parse(bytes), to: Document

  # A newer export may append more observations and products. They do
  # not turn the same source receipt into a second purchase.
  def fingerprint(%{"receipt" => %{} = receipt, "sources" => sources}) do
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

  defp index(foods) do
    cards =
      Map.new(foods, fn {id, f} ->
        {id, %{food: f, brand: normalize(f["brand"]), words: words(f["name"])}}
      end)

    by_code = for {id, card} <- cards, code = card.food["barcode"], do: {code, id}
    by_name = for {id, card} <- cards, token <- card.words, do: {token, id}
    group = fn pairs -> Enum.group_by(pairs, &elem(&1, 0), &elem(&1, 1)) end
    %{cards: cards, codes: group.(by_code), names: group.(by_name)}
  end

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
      codes != [] -> exact(:barcode, codes, index.cards, p, brand, words)
      local != [] -> exact(:alias, local, index.cards, p, brand, words)
      true -> similar(p, index, brand, words)
    end
  end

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
  defp similar(p, index, brand, words) do
    hints = [p["catalog_id_hint"] | p["candidates"] || []]

    matches =
      for token <- words, id <- Map.get(index.names, token, []), uniq: true, do: id

    ranked =
      for id <- matches,
          card = index.cards[id],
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
      if(match == :none, do: "Fotografa il codice a barre e il retro della confezione."),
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
