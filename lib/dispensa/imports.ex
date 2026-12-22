defmodule Dispensa.Imports do
  @moduledoc """
  Private reconciliation. A preview is ephemeral. Each explicit command updates
  just one kitchen document and is committed with Kitchen.save/2's version check.
  No original file, OCR transcript, source identifier or shared food is written.
  """
  alias Dispensa.{Product, Stores}
  alias Dispensa.Imports.Review

  def history(body), do: body["imports"] || %{}
  def entry(body, ref), do: history(body)[ref] || %{}
  def aliases(body), do: body["receipt_aliases"] || %{}

  # A receipt is immutable. Keep the buyer's selection on the private
  # entry, so changing it never alters the printed total or fingerprint.
  def personal_links(item) do
    Map.drop(item["links"] || %{}, Map.keys(item["for_others"] || %{}))
  end

  # Fill in missing purchase metadata under the original reference. Never
  # re-record the receipt or infer store aliases from existing links.
  def set_store(body, ref, store) do
    receipt = entry(body, ref)["receipt"]

    cond do
      not is_map(receipt) ->
        reject("Spesa non trovata.")

      store not in Stores.retailers() ->
        reject("Scegli un supermercato dall’elenco.")

      receipt["store"] == store ->
        {:ok, body}

      receipt["store"] in [nil, ""] ->
        {:ok, put_in(body, ["imports", ref, "receipt", "store"], store)}

      true ->
        reject("Il supermercato è già stato confermato.")
    end
  end

  def set_date(body, ref, date) do
    receipt = entry(body, ref)["receipt"]

    cond do
      not is_map(receipt) ->
        reject("Spesa non trovata.")

      not (is_binary(date) and byte_size(date) == 10 and valid_date?(date)) ->
        reject("Controlla la data dello scontrino.")

      receipt["date"] == date ->
        {:ok, body}

      receipt["date"] in [nil, ""] ->
        {:ok, put_in(body, ["imports", ref, "receipt", "date"], date)}

      true ->
        reject("La data è già stata confermata.")
    end
  end

  def forget_alias(body, key) when is_binary(key) do
    if Map.has_key?(aliases(body), key) do
      {:ok, Map.put(body, "receipt_aliases", Map.delete(aliases(body), key))}
    else
      reject("Abbreviazione non trovata.")
    end
  end

  def forget_alias(_, _), do: reject("Abbreviazione non trovata.")

  def set_others(body, ref, flags) when is_map(flags) do
    item = entry(body, ref)
    previous = item["for_others"] || %{}
    keys = MapSet.new(item["receipt"]["lines"] || [], & &1["key"])

    valid =
      Enum.all?(flags, fn {key, value} ->
        value == true and is_binary(key) and key in keys
      end)

    changed = Enum.filter(Map.keys(previous) ++ Map.keys(flags), &(previous[&1] != flags[&1]))
    locked = Enum.any?(changed, fn key -> item["changes"][item["links"][key]] != nil end)

    cond do
      !item["receipt"] or not valid or locked -> reject("Controlla i prodotti già caricati.")
      previous == flags -> {:ok, body}
      true -> put(body, ref, %{"for_others" => flags})
    end
  end

  defp put(body, ref, attrs) do
    item =
      Map.merge(entry(body, ref), attrs) |> Map.put_new("created", System.system_time(:second))

    {:ok, Map.put(body, "imports", Map.put(history(body), ref, item))}
  end

  defp reject(message), do: {:error, message}

  # Similar photos can yield different OCR. Flag a matching net total or
  # substantial overlap within a plausible date/store window, never silently
  # merge independent purchases.
  def similar(body, ref, doc, rows) do
    names = tokens(rows)
    total = doc["receipt"]["total_cents"]
    date = doc["receipt"]["date"]
    store = doc["receipt"]["store"] || doc["receipt"]["store_hint"]

    for {id, item} <- history(body),
        id != ref,
        same_window?(date, item["receipt"]["date"]),
        same_store?(store, item["receipt"]["store"]),
        (is_integer(total) and item["receipt"]["total_cents"] == total) or
          overlap?(names, item["products"] || []),
        do: item
  end

  defp same_window?(a, b) when is_binary(a) and is_binary(b) do
    with {:ok, da} <- Date.from_iso8601(a),
         {:ok, db} <- Date.from_iso8601(b) do
      abs(Date.diff(da, db)) <= 14
    else
      _ -> true
    end
  end

  defp same_window?(_, _), do: true

  defp same_store?(a, b) when is_binary(a) and a != "" and is_binary(b) and b != "", do: a == b
  defp same_store?(_, _), do: true

  defp tokens(rows) do
    rows
    |> Enum.map(fn r ->
      r.product["barcode"] ||
        String.replace(String.downcase(r.product["name"]), ~r/[^\p{L}0-9]/u, "")
    end)
    |> Enum.uniq()
  end

  defp overlap?([], _), do: false
  defp overlap?(_, []), do: false

  defp overlap?(a, b) do
    la = length(a)
    lb = length(b)
    common = MapSet.size(MapSet.intersection(MapSet.new(a), MapSet.new(b)))
    2 * common >= max(min(la, lb), div(max(la, lb) + 1, 2))
  end

  def record(body, ref, doc, rows, store, date, distinct) do
    cond do
      entry(body, ref)["receipt"] != nil ->
        reject("Spesa già registrata. Nessuna modifica.")

      not is_map(doc["receipt"]) or not Review.totals(doc).valid? ->
        reject("Correggi le righe e il totale dello scontrino.")

      not valid_date?(date) or not valid_store?(store) ->
        reject("Controlla la data e il supermercato.")

      not distinct and similar(body, ref, doc, rows) != [] ->
        reject("C’è una spesa simile. Conferma che si tratta di una diversa.")

      true ->
        receipt =
          Map.take(doc["receipt"], ~w(currency lines total_cents))
          |> Map.merge(%{"date" => blank(date), "store" => blank(store)})

        put(body, ref, %{
          "receipt" => receipt,
          "products" => tokens(rows),
          "receipt_scan" => Dispensa.Imports.Resume.scan?(doc)
        })
    end
  end

  defp valid_store?(store), do: store in [nil, ""] or store in Stores.retailers()
  defp blank(value) when value in [nil, ""], do: nil
  defp blank(value), do: value
  defp valid_date?(v) when v in [nil, ""], do: true

  defp valid_date?(v) when is_binary(v) and byte_size(v) == 10,
    do: match?({:ok, _}, Date.from_iso8601(v))

  defp valid_date?(_), do: false

  def link(body, ref, row, food, store, remember, pack_confirmed \\ false) do
    item = entry(body, ref)
    old = item["links"][row.key]
    barcode = row.product["barcode"]

    names =
      if remember && valid_store?(store) && blank(store),
        do: Enum.map(row.lines, &Review.alias_key(store, &1["raw"])),
        else: []

    saved = aliases(body)

    cond do
      row.match == :excluded or row.product["expense_only"] == true or
        item["expense_only"][row.key] == true or item["for_others"][row.key] == true or
          !is_map(food) ->
        reject("Scegli una scheda da collegare.")

      barcode && food["barcode"] != barcode ->
        reject("Codice diverso o mancante. Verifica il retro della confezione.")

      row.product["unit"] && row.product["unit"] != food["unit"] &&
          !(is_nil(food["unit"]) && match?(%{"id" => "raw-" <> _}, food)) ->
        reject("Le unità non coincidono. Verifica il formato.")

      remember && row.product["pack"] && food["pack"] && row.product["pack"] != food["pack"] ->
        reject("Formati discordanti. Impossibile memorizzare questa abbreviazione.")

      (old && item["changes"][old]) || item["changes"][food["id"]] ->
        reject("La scorta è già stata confermata con questa scheda.")

      remember &&
          (names == [] or nil in names or
             (item["receipt"]["store"] && item["receipt"]["store"] != store)) ->
        reject("Conferma il negozio prima di memorizzare l’abbreviazione.")

      Enum.any?(names, &(saved[&1] not in [nil, food["id"]])) ->
        reject("Abbreviazione già collegata a un altro prodotto. Collega senza memorizzarla.")

      true ->
        next =
          if names == [],
            do: body,
            else:
              Map.put(
                body,
                "receipt_aliases",
                Map.merge(saved, Map.new(names, &{&1, food["id"]}))
              )

        links = Map.put(item["links"] || %{}, row.key, food["id"])
        # Never backfill the cost of an old purchase from a later pack size.
        basis =
          if pack_confirmed in [true, :one_per_line] and is_number(food["pack"]) and
               compatible_pack?(row.product, food) do
            basis = Map.take(food, ~w(pack unit))

            if pack_confirmed == :one_per_line and uncounted?(row) do
              Map.put(basis, "one_per_line", true)
            else
              basis
            end
          end

        prices = Map.put(item["price_basis"] || %{}, row.key, basis)
        put(next, ref, %{"links" => links, "price_basis" => prices})
    end
  end

  def uncounted?(row),
    do: row.lines != [] and Enum.all?(row.lines, &is_nil(&1["packages"]))

  def compatible_pack?(product, food) do
    pack = food["pack"]

    (is_nil(product["pack"]) or product["pack"] == pack) and
      (is_nil(product["receipt_g"]) or (food["unit"] == "g" and product["receipt_g"] == pack)) and
      product["label_review_required"] != true and
      is_nil(product["drained_g"]) and is_nil(product["net_g"]) and
      is_nil(food["drained_g"]) and is_nil(food["net_g"])
  end

  # Treat distinct angles or receipt descriptions linked to the same food as
  # one physical stock line. Visible containers are a lower bound, never a sum.
  def inventory(body, ref, rows, foods) do
    item = entry(body, ref)

    rows
    |> Enum.reject(&(&1.match == :excluded || item["for_others"][&1.key]))
    |> Enum.group_by(&item["links"][&1.key])
    |> Enum.flat_map(fn {id, parts} ->
      food = foods[id]

      if food && !item["changes"][id] do
        counts =
          for r <- parts, r.lines != [] do
            if item["price_basis"][r.key]["one_per_line"] == true and uncounted?(r),
              do: length(r.lines),
              else: r.packages
          end

        bought = if counts != [] and nil not in counts, do: Enum.sum(counts)

        seen =
          parts |> Enum.map(& &1.visible) |> Enum.reject(&is_nil/1) |> Enum.max(fn -> nil end)

        pack = food["pack"]

        compatible = Enum.all?(parts, &compatible_pack?(&1.product, food))

        confirmed =
          is_number(pack) and compatible and
            Enum.all?(parts, fn r ->
              basis = item["price_basis"][r.key]
              basis["pack"] == pack and basis["unit"] == food["unit"]
            end)

        [
          %{
            id: id,
            food: food,
            pack: if(compatible, do: pack),
            count: seen || bought,
            bought: bought,
            receipt_only: counts != [] and Enum.all?(parts, &(&1.observations == [])),
            confirmed_pack: confirmed,
            visible: seen,
            current: body["stock"][id] || 0
          }
        ]
      else
        []
      end
    end)
    |> Enum.sort_by(& &1.food["name"])
  end

  # The form specifies an actual quantity, never a delta or a document id.
  def changes(inventory, values, allow_purchase) when is_map(values) do
    ids = MapSet.new(inventory, & &1.id)

    valid =
      Enum.all?(values, fn {id, p} ->
        MapSet.member?(ids, id) and is_map(p) and is_binary(p["quantity"])
      end)

    chosen =
      for row <- inventory,
          params = values[row.id],
          is_map(params),
          params["quantity"] not in [nil, ""],
          do: change(row, params, allow_purchase)

    cond do
      not valid -> reject("Quantità o prodotto non validi.")
      chosen == [] -> reject("Inserisci almeno una quantità confermata.")
      :error in chosen -> reject("Controlla quantità, unità, lotto, ripiano e scadenza.")
      true -> {:ok, Map.new(chosen)}
    end
  end

  def changes(_, _, _), do: reject("Quantità non valide.")

  defp change(row, p, allow_purchase) do
    qty = Product.number(p["quantity"], 0, 1_000_000)
    multiplier = if p["unit"] == "pack", do: row.pack, else: 1
    add = p["mode"] == "add"

    with true <- is_number(qty) and is_number(multiplier) and multiplier > 0,
         true <- p["unit"] in ["pack", row.food["unit"]],
         true <-
           p["mode"] == "count" or
             (allow_purchase and add and
                (is_integer(row.bought) or
                   (row.receipt_only and p["unit"] == row.food["unit"]))),
         true <- p["unit"] != "pack" or (is_integer(qty) and p["opened"] != "yes"),
         true <- valid_date?(p["expiry"]) and p["opened"] in [nil, "yes", "no", ""],
         true <-
           Enum.all?(
             [p["shelf"], p["lot"]],
             &(is_nil(&1) or (is_binary(&1) and byte_size(&1) <= 100))
           ),
         target = Product.round_qty(qty * multiplier + if(add, do: row.current, else: 0)),
         true <- target <= 1_000_000 do
      details =
        Map.take(p, ~w(lot expiry shelf opened)) |> Map.reject(fn {_, v} -> v in [nil, ""] end)

      {row.id,
       Map.merge(details, %{
         "before" => row.current,
         "after" => target,
         "delta" => Product.round_qty(target - row.current),
         "unit" => row.food["unit"]
       })}
    else
      _ -> :error
    end
  end

  # Only a staged server-side preview can be passed here.
  def apply_changes(body, ref, rows, changes, distinct, file \\ %{}) do
    item = entry(body, ref)
    linked = Map.values(personal_links(item))

    if not distinct and similar(body, ref, file, rows) != [] do
      reject("Controlla se hai già contato queste confezioni.")
    else
      if map_size(changes) > 0 and
           Enum.all?(changes, fn {id, c} ->
             id in linked && !item["changes"][id] && (body["stock"][id] || 0) == c["before"]
           end) do
        stock = Map.merge(body["stock"], Map.new(changes, fn {id, c} -> {id, c["after"]} end))

        put(Map.put(body, "stock", stock), ref, %{
          "changes" => Map.merge(item["changes"] || %{}, changes),
          "products" => tokens(rows)
        })
      else
        reject("Scorte già aggiornate o anteprima scaduta. Rileggi le quantità.")
      end
    end
  end

  def undo(body, ref) do
    item = entry(body, ref)
    active = Map.reject(item["changes"] || %{}, fn {_, c} -> c["undone"] == true end)

    after_undo =
      Map.new(active, fn {id, c} ->
        {id, Product.round_qty((body["stock"][id] || 0) - c["delta"])}
      end)

    cond do
      active == %{} ->
        reject("Nessun movimento da annullare.")

      Enum.any?(after_undo, fn {_, q} -> q < 0 or q > 1_000_000 end) ->
        reject("Parte della scorta è già stata usata. Verifica le quantità prima di annullare.")

      true ->
        next = Map.put(body, "stock", Map.merge(body["stock"], after_undo))
        changes = Map.new(item["changes"], fn {id, c} -> {id, Map.put(c, "undone", true)} end)
        put(next, ref, %{"changes" => changes})
    end
  end
end
