defmodule Dispensa.Imports.Batch do
  @moduledoc """
  A single confirmation for the selected, fixed-format receipt items.
  All amounts and identities come from the server's review. Saving the
  receipt, its links and the stock deltas requires one Kitchen.save/2.
  """
  alias Dispensa.{Barcode, Imports, Stores}
  alias Dispensa.Imports.{Identities, Resume, Review}

  @invalid "La selezione non è più valida. Ricontrolla i prodotti prima di aggiungerli."
  @weighed ~r/(?:\b(?:sfus[oaie]|peso|ett[oi]|kg)\b|\/\s*(?:kg|etto)|\d\s*kg\b|\d[.,]\d+\s*(?:g|l)\b)/iu

  # A choice is ephemeral. Only the server's own candidates for this row
  # can be selected; the receipt and store aliases are left untouched.
  def variants(body, ref, rows, foods) do
    alternatives =
      candidates(body, Imports.entry(body, ref), rows, foods)
      |> Enum.filter(& &1.ask)
      |> Enum.group_by(& &1.key)

    for row <- rows, choices = alternatives[row.key] do
      %{
        key: row.key,
        name: row.product["name"],
        count: hd(choices).count,
        ids: Enum.map(choices, & &1.id)
      }
    end
  end

  def options(body, ref, rows, foods, choices \\ %{}) do
    item = Imports.entry(body, ref)

    options =
      candidates(body, item, rows, foods)
      |> Enum.filter(fn c ->
        if c.ask, do: choices[c.key] == c.id, else: !Map.has_key?(choices, c.key)
      end)

    eligible = MapSet.new(options, & &1.key)
    # A movement closes the whole food on this receipt. Do not lose an
    # already linked loose or uncertain line by loading only its fixed packs.
    review_keys = MapSet.new(for r <- rows, r.match != :excluded, do: r.key)

    manual =
      MapSet.new(
        for {key, id} <- Imports.personal_links(item),
            key in review_keys,
            key not in eligible,
            do: id
      )

    Enum.reject(options, &(&1.id in manual))
  end

  defp candidates(body, item, rows, foods) do
    for row <- rows,
        row.match != :excluded and row.product["expense_only"] != true,
        !item["expense_only"][row.key],
        !item["for_others"][row.key],
        row.lines != [] and row.observations == [],
        id <- candidate_ids(item["links"][row.key], row),
        !item["changes"][id],
        food = foods[id],
        same_format?(item["price_basis"][row.key], food),
        id == food["id"] and valid_pack?(body, row, food),
        count = pack_count(row),
        current = body["stock"][id] || 0,
        total = current + count * food["pack"],
        total <= 1_000_000 do
      %{
        id: id,
        ask: needs_choice?(item["links"][row.key], row, food),
        key: row.key,
        before: current,
        after: total,
        count: count,
        pack: food["pack"],
        net_g: food["net_g"],
        drained_g: food["drained_g"],
        unit: food["unit"],
        row: row
      }
    end
  end

  # A saved link already records the user's manual choice. An unambiguous
  # alias also requires their explicit opt-in for this particular store.
  # Both still pass the pack checks and the final stock confirmation.
  defp needs_choice?(id, _, %{"id" => id}), do: false
  defp needs_choice?(_, %{match: :alias, candidates: [id]}, %{"id" => id}), do: false
  defp needs_choice?(_, %{match: :suggestion}, _), do: true
  defp needs_choice?(_, %{identities: [_ | _]}, _), do: true
  defp needs_choice?(_, _, %{"receipt_confirmation" => true}), do: true
  defp needs_choice?(_, row, food), do: food["manual_only"] == true or length(row.candidates) > 1

  defp candidate_ids(id, _) when is_binary(id), do: [id]

  defp candidate_ids(_, %{candidates: [_, _ | _] = ids, product: p, match: match})
       when match in [:uncertain, :suggestion] do
    if is_nil(p["barcode"]) and is_nil(p["barcode_candidate"]), do: ids, else: []
  end

  defp candidate_ids(_, row), do: List.wrap(unique_candidate(row))

  defp unique_candidate(%{candidates: [id], product: p, match: match}) do
    if match != :none and is_nil(p["barcode_candidate"]) and
         (is_nil(p["barcode"]) or match == :barcode),
       do: id
  end

  defp unique_candidate(_), do: nil

  defp same_format?(nil, _), do: true

  defp same_format?(basis, food),
    do: basis["pack"] == food["pack"] and basis["unit"] == food["unit"]

  defp valid_pack?(body, row, food) do
    id = food["id"]

    is_binary(id) and is_nil(body["foods"][id]) and not String.starts_with?(id, "my-") and
      (food["manual_only"] != true or food["requires_cooking"] == true or
         food["receipt_confirmation"] == true) and
      is_nil(food["duplicate_of"]) and
      food["vegan"] != false and food["verdict"] not in ["blocked", "review"] and
      not Barcode.blocked?(food["name"]) and not Barcode.blocked?(food["ingredients"]) and
      food["unit"] in ["g", "ml"] and is_number(food["pack"]) and food["pack"] > 0 and
      (Imports.compatible_pack?(row.product, food) or drained_pack?(row, food)) and
      not Enum.any?(row.lines, &Regex.match?(@weighed, &1["raw"]))
  end

  # A confirmed drained-only pack can be added in its edible unit. Never
  # choose between two weights without a printed match, or infer a price basis.
  defp drained_pack?(row, food) do
    pack = food["pack"]

    food["unit"] == "g" and food["drained_g"] == pack and
      unique_candidate(row) == food["id"] and
      Imports.compatible_pack?(row.product, Map.take(food, ~w(pack unit))) and
      ((is_nil(food["net_g"]) and food["receipt_confirmation"] == true) or
         (is_number(food["net_g"]) and food["net_g"] > pack and
            Enum.all?(row.lines, &Review.receipt_grams?(&1, pack))))
  end

  defp pack_count(row) do
    cond do
      is_integer(row.packages) and row.packages > 0 -> row.packages
      Imports.uncounted?(row) -> length(row.lines)
      true -> nil
    end
  end

  # A single stock movement is keyed by food. Present all descriptions
  # mapping to that food as a unit, including nonadjacent lines.
  def groups(options) do
    by_id = Enum.group_by(options, & &1.id)

    for first <- Enum.uniq_by(options, & &1.id) do
      parts = by_id[first.id]
      count = Enum.sum(Enum.map(parts, & &1.count))

      Map.merge(first, %{
        keys: Enum.map(parts, & &1.key),
        descriptions: Enum.map_join(parts, " · ", & &1.row.product["name"]),
        count: count,
        after: first.before + count * first.pack
      })
    end
  end

  def commit(body, ref, doc, rows, foods, keys, opts) when is_list(keys) and keys != [] do
    available = options(body, ref, rows, foods, Map.get(opts, :choices, %{}))
    chosen = Enum.filter(available, &(&1.key in keys))
    ids = MapSet.new(chosen, & &1.id)
    remember = Map.get(opts, :remember, %{})

    with true <- Resume.scan?(doc) and Review.totals(doc).valid?,
         true <- length(chosen) == length(keys),
         true <- Enum.all?(available, &(&1.id not in ids or &1.key in keys)),
         {:ok, saved} <- record_or_resume(body, ref, doc, rows, opts),
         store = Imports.entry(saved, ref)["receipt"]["store"],
         true <- valid_aliases?(remember, chosen, foods, store),
         {:ok, linked} <- link_selected(saved, ref, chosen, foods, store, remember),
         inventory = Imports.inventory(linked, ref, Enum.map(chosen, & &1.row), foods),
         true <- length(inventory) == MapSet.size(ids),
         {:ok, changes} <- Imports.changes(inventory, purchases(chosen), true) do
      Imports.apply_changes(linked, ref, rows, changes, opts.distinct, doc)
    else
      {:error, _} = error -> error
      _ -> {:error, @invalid}
    end
  end

  def commit(_, _, _, _, _, _, _), do: {:error, "Seleziona almeno un prodotto."}

  defp record_or_resume(body, ref, doc, rows, opts) do
    item = Imports.entry(body, ref)

    case item["receipt"] do
      nil ->
        if Review.fingerprint(doc) == ref,
          do: record(body, ref, doc, rows, opts),
          else: {:error, @invalid}

      receipt ->
        if Resume.eligible?(item, ref) and receipt["lines"] == doc["receipt"]["lines"] and
             receipt["total_cents"] == doc["receipt"]["total_cents"],
           do: {:ok, body},
           else: {:error, @invalid}
    end
  end

  def record(body, ref, doc, rows, opts) do
    with {:ok, saved} <-
           Imports.record(body, ref, doc, rows, opts.store, opts.date, opts.distinct),
         {:ok, next} <- record_expenses(saved, ref, rows, Map.get(opts, :expenses, [])),
         {:ok, private} <- Imports.set_others(next, ref, Map.get(opts, :others, %{})) do
      Identities.remember_links(private, ref, rows, opts.store)
    end
  end

  defp record_expenses(body, ref, rows, keys) do
    Enum.reduce_while(keys, {:ok, body}, fn key, {:ok, acc} ->
      case expense(acc, ref, Enum.find(rows, &(&1.key == key)), true) do
        {:ok, _} = ok -> {:cont, ok}
        error -> {:halt, error}
      end
    end)
  end

  # Bind each opt-in to a selected variant, not just its row. Never learn
  # an automatic suggestion, another store's card or an unchecked item.
  defp valid_aliases?(remember, chosen, foods, store) when is_map(remember) do
    eligible =
      for %{ask: true, key: key, id: id} <- chosen,
          store in Stores.retailers(),
          store in Stores.outlets(foods[id]),
          into: %{},
          do: {key, id}

    Map.take(eligible, Map.keys(remember)) == remember
  end

  defp valid_aliases?(_, _, _, _), do: false

  defp link_selected(body, ref, chosen, foods, store, remember) do
    Enum.reduce_while(chosen, {:ok, body}, fn %{id: id, row: row}, {:ok, acc} ->
      confirmation = if Imports.uncounted?(row), do: :one_per_line, else: true

      case Imports.link(acc, ref, row, foods[id], store, remember[row.key] == id, confirmation) do
        {:ok, _} = ok -> {:cont, ok}
        error -> {:halt, error}
      end
    end)
  end

  defp purchases(chosen) do
    Map.new(groups(chosen), fn item ->
      # For drained packs inventory has no pack multiplier or price basis.
      # Add precisely the grams offered in the server-side preview.
      {unit, qty} =
        if item.drained_g, do: {"g", item.count * item.pack}, else: {"pack", item.count}

      {item.id, %{"mode" => "add", "unit" => unit, "quantity" => to_string(qty)}}
    end)
  end

  # Expense-only is local to this receipt. Never change the card, price
  # of the original line, aliases for a shop, or an existing movement.
  def expense(body, ref, %{key: key} = row, enabled) when is_boolean(enabled) do
    item = Imports.entry(body, ref)
    id = item["links"][key]
    lines = item["receipt"]["lines"] || []

    if is_binary(key) and Enum.any?(lines, &(&1["key"] == key)) and
         row.product["expense_only"] != true and !item["for_others"][key] and
         is_nil(item["changes"][id]) do
      flags = item["expense_only"] || %{}

      updated =
        if enabled do
          item
          |> Map.put("expense_only", Map.put(flags, key, true))
          |> Map.put("links", Map.delete(item["links"] || %{}, key))
          |> Map.put("price_basis", Map.delete(item["price_basis"] || %{}, key))
        else
          Map.put(item, "expense_only", Map.delete(flags, key))
        end

      {:ok, put_in(body, ["imports", ref], updated)}
    else
      {:error, @invalid}
    end
  end

  def expense(_, _, _, _), do: {:error, @invalid}
end
