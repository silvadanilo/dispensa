defmodule Dispensa.Imports.Batch do
  @moduledoc """
  A single confirmation for the selected, fixed-format receipt items.
  All amounts and identities come from the server's review. Saving the
  receipt, its links and the stock deltas requires one Kitchen.save/2.
  """
  alias Dispensa.{Barcode, Imports}
  alias Dispensa.Imports.{Resume, Review}

  @invalid "La selezione non è più valida. Ricontrolla i prodotti prima di aggiungerli."
  @weighed ~r/(?:\b(?:sfus[oaie]|peso|ett[oi]|kg)\b|\/\s*(?:kg|etto)|\d\s*kg\b|\d[.,]\d+\s*(?:g|l)\b)/iu

  def options(body, ref, rows, foods) do
    item = Imports.entry(body, ref)

    options = candidates(body, item, rows, foods)
    eligible = MapSet.new(options, & &1.key)
    # A movement closes the whole food on this receipt. Do not lose an
    # already linked loose or uncertain line by loading only its fixed packs.
    manual = MapSet.new(for {key, id} <- item["links"] || %{}, key not in eligible, do: id)
    Enum.reject(options, &(&1.id in manual))
  end

  defp candidates(body, item, rows, foods) do
    for row <- rows,
        row.match != :excluded and row.product["expense_only"] != true,
        !item["expense_only"][row.key],
        row.lines != [] and row.observations == [],
        id = item["links"][row.key] || unique_candidate(row),
        !item["changes"][id],
        food = foods[id],
        same_format?(item["price_basis"][row.key], food),
        valid_pack?(body, row, food),
        count = pack_count(row),
        current = body["stock"][id] || 0,
        total = current + count * food["pack"],
        total <= 1_000_000 do
      %{
        id: id,
        key: row.key,
        before: current,
        after: total,
        count: count,
        pack: food["pack"],
        unit: food["unit"],
        row: row
      }
    end
  end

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
      food["manual_only"] != true and is_nil(food["duplicate_of"]) and
      food["vegan"] != false and food["verdict"] not in ["blocked", "review"] and
      not Barcode.blocked?(food["name"]) and not Barcode.blocked?(food["ingredients"]) and
      food["unit"] in ["g", "ml"] and is_number(food["pack"]) and food["pack"] > 0 and
      Imports.compatible_pack?(row.product, food) and
      not Enum.any?(row.lines, &Regex.match?(@weighed, &1["raw"]))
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
    available = options(body, ref, rows, foods)
    chosen = Enum.filter(available, &(&1.key in keys))
    ids = MapSet.new(chosen, & &1.id)

    with true <- Resume.scan?(doc) and Review.totals(doc).valid?,
         true <- length(chosen) == length(keys),
         true <- Enum.all?(available, &(&1.id not in ids or &1.key in keys)),
         {:ok, saved} <- record_or_resume(body, ref, doc, rows, opts),
         {:ok, linked} <- link_selected(saved, ref, chosen, foods),
         inventory = Imports.inventory(linked, ref, Enum.map(chosen, & &1.row), foods),
         true <- length(inventory) == MapSet.size(ids),
         {:ok, changes} <- Imports.changes(inventory, purchases(inventory), true) do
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
    with {:ok, next} <- Imports.record(body, ref, doc, rows, opts.store, opts.date, opts.distinct) do
      Enum.reduce_while(Map.get(opts, :expenses, []), {:ok, next}, fn key, {:ok, acc} ->
        case expense(acc, ref, Enum.find(rows, &(&1.key == key)), true) do
          {:ok, _} = ok -> {:cont, ok}
          error -> {:halt, error}
        end
      end)
    end
  end

  defp link_selected(body, ref, chosen, foods) do
    Enum.reduce_while(chosen, {:ok, body}, fn %{id: id, row: row}, {:ok, acc} ->
      confirmation = if Imports.uncounted?(row), do: :one_per_line, else: true

      case Imports.link(acc, ref, row, foods[id], nil, false, confirmation) do
        {:ok, _} = ok -> {:cont, ok}
        error -> {:halt, error}
      end
    end)
  end

  defp purchases(items) do
    Map.new(items, fn item ->
      {item.id, %{"mode" => "add", "unit" => "pack", "quantity" => to_string(item.bought)}}
    end)
  end

  # Expense-only is local to this receipt. Never change the card, price
  # of the original line, aliases for a shop, or an existing movement.
  def expense(body, ref, %{key: key} = row, enabled) when is_boolean(enabled) do
    item = Imports.entry(body, ref)
    id = item["links"][key]
    lines = item["receipt"]["lines"] || []

    if is_binary(key) and Enum.any?(lines, &(&1["key"] == key)) and
         row.product["expense_only"] != true and is_nil(item["changes"][id]) do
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
