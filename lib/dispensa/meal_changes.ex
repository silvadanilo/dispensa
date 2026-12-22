defmodule Dispensa.MealChanges do
  @moduledoc """
  Private, explicit changes to pending meals. Only the server creates a preview.
  Saving a usual amount never mutates a product, recipe or future menu.
  """
  alias Dispensa.{Kitchen, Product}

  @slots %{
    "colazione" => "breakfast",
    "pranzo" => "lunch",
    "merenda" => "snack",
    "cena" => "dinner"
  }
  @pending "Scegli un pasto presente e ancora da registrare."
  @ambiguous "Indica un ingrediente preciso. Se ci sono più varianti scegli dal modulo."
  @examples "Prova «Scambia pranzo e cena» oppure correggi l’ingrediente dal modulo."

  def usual(body, id, foods) do
    case get_in(body, ["habitual_portions", id]) do
      %{"amount" => q, "unit" => unit} when is_number(q) and q > 0 and q <= 10_000 ->
        if foods[id]["unit"] == unit, do: q

      _ ->
        nil
    end
  end

  def preview(body, date, foods, recipes, attrs) do
    week = Kitchen.week_id(date)
    day = Date.day_of_week(date) - 1
    meals = Map.new(Kitchen.slots(), &{&1, Kitchen.meals(body, week)[Kitchen.key({day, &1})]})

    with {:ok, action} <- parse(attrs, meals, recipes, foods),
         {:ok, pairs, portion} <- change(action, meals, body, recipes, foods) do
      rows =
        for {slot, updated} <- pairs do
          %{
            key: Kitchen.key({day, slot}),
            slot: slot,
            before: meals[slot],
            after: Map.put(updated, "pin", true)
          }
        end

      {:ok, %{week: week, rows: rows, portion: portion}}
    end
  end

  def apply_preview(body, preview, remember?) do
    body =
      Enum.reduce(preview.rows, body, fn row, b ->
        put_in(b, ["weeks", preview.week, "meals", row.key], row.after)
      end)

    if remember? and preview.portion != nil do
      %{id: id, amount: q, unit: unit} = preview.portion
      put_in(body, [Access.key("habitual_portions", %{}), id], %{"amount" => q, "unit" => unit})
    else
      body
    end
  end

  defp change(%{"slot" => a, "swap" => b}, meals, _, _, _) do
    cond do
      a == b -> {:error, "Scegli due pasti diversi."}
      pending?(meals[a]) and pending?(meals[b]) -> {:ok, [{a, meals[b]}, {b, meals[a]}], nil}
      true -> {:error, @pending}
    end
  end

  defp change(%{"slot" => slot, "from" => from} = p, meals, body, recipes, foods) do
    m = meals[slot]
    to = if p["to"] in [nil, ""], do: from, else: p["to"]

    with true <- pending?(m),
         items when is_map(items) <- Kitchen.items(m, recipes),
         true <- Map.has_key?(items, from),
         %{"unit" => unit} = food when unit in ~w(g ml) <- foods[to] do
      qty =
        case p["qty"] do
          "usual" ->
            usual(body, to, foods)

          q when q in [nil, ""] and from != to ->
            if foods[from]["unit"] == unit, do: items[from]

          q when is_binary(q) and byte_size(q) <= 16 ->
            Product.number(q, 0.01, 10_000)

          _ ->
            nil
        end

      cond do
        to != from and (body["ratings"][to] == 1 or !is_nil(food["duplicate_of"])) ->
          {:error, "Prodotto escluso o duplicato. Scegline un altro."}

        to != from and Map.has_key?(items, to) ->
          {:error, "Ingrediente già presente. Correggi la sua quantità dal menù."}

        p["unit"] not in [nil, unit] or is_nil(qty) ->
          {:error, "Indica una quantità valida in #{unit} per #{food["name"]}."}

        true ->
          next = items |> Map.delete(from) |> Map.put(to, qty)
          {:ok, [{slot, Map.put(m, "items", next)}], %{id: to, amount: qty, unit: unit}}
      end
    else
      _ -> {:error, @pending}
    end
  end

  defp change(_, _, _, _, _), do: {:error, @examples}
  defp pending?(m), do: is_map(m) and !m["done"]

  # A deliberately small grammar. Ambiguity never picks the first variant.
  defp parse(%{"message" => text, "slot" => slot}, meals, recipes, foods)
       when is_binary(text) and byte_size(text) <= 1_200 do
    text =
      text
      |> String.downcase()
      |> String.trim()
      |> String.trim_trailing(".")
      |> String.replace(~r/\s+/u, " ")

    swap = ~r/^(?:scambia|inverti) (?:la |il )?(\w+) (?:con|e) (?:la |il )?(\w+)$/u

    case Regex.run(swap, text) do
      [_, a, b] ->
        {:ok, %{"slot" => @slots[a], "swap" => @slots[b]}}

      nil ->
        case Regex.run(~r/^a (colazione|pranzo|merenda|cena)[,:]? (.+)$/u, text) do
          [_, name, rest] -> parse_food(rest, @slots[name], meals, recipes, foods)
          nil -> parse_food(text, slot, meals, recipes, foods)
        end
    end
  end

  defp parse(%{"message" => _}, _, _, _), do: {:error, @examples}
  defp parse(p, _, _, _), do: {:ok, p}

  defp parse_food(text, slot, meals, recipes, foods) do
    if pending?(meals[slot]) do
      here = Map.take(foods, Map.keys(Kitchen.items(meals[slot], recipes)))

      replacement =
        Regex.run(
          ~r/^(?:sostituisci|cambia) (.+?) con (?:(\d+(?:[.,]\d+)?) *(g|grammi|ml|millilitri) (?:di )?)?(.+)$/u,
          text
        )

      correction =
        Regex.run(
          ~r/^(?:porta |correggi |metti )?(.+?) a (\d+(?:[.,]\d+)?) *(g|grammi|ml|millilitri)$/u,
          text
        )

      quantity =
        Regex.run(
          ~r/^(?:usa |metti )?(\d+(?:[.,]\d+)?) *(g|grammi|ml|millilitri) (?:di )?(.+)$/u,
          text
        )

      usual = Regex.run(~r/^(?:usa )?(?:la )?porzione abituale di (.+)$/u, text)

      cond do
        replacement ->
          [_, old, qty, unit, new] = replacement

          with {:ok, from} <- identify(old, here),
               {:ok, to} <- identify(new, foods) do
            {:ok,
             %{"slot" => slot, "from" => from, "to" => to, "qty" => qty, "unit" => unit(unit)}}
          end

        correction ->
          [_, name, qty, unit] = correction
          portion(slot, name, qty, unit, here)

        quantity ->
          [_, qty, unit, name] = quantity
          portion(slot, name, qty, unit, here)

        usual ->
          portion(slot, List.last(usual), "usual", "", here)

        true ->
          {:error, @examples}
      end
    else
      {:error, @pending}
    end
  end

  defp portion(slot, name, qty, unit, here) do
    with {:ok, id} <- identify(name, here) do
      {:ok, %{"slot" => slot, "from" => id, "qty" => qty, "unit" => unit(unit)}}
    end
  end

  defp unit(""), do: nil
  defp unit(u) when u in ["g", "grammi"], do: "g"
  defp unit(_), do: "ml"

  defp identify(raw, foods) do
    name =
      raw
      |> String.replace(~r/^(?:(?:i|il|lo|la|le|gli)\s+|l['’]\s*)/u, "")
      |> words()

    candidates =
      for {id, f} <- foods,
          is_nil(f["duplicate_of"]),
          label = words("#{f["name"]} #{f["brand"]}"),
          name != [] and (name == [f["barcode"]] or Enum.all?(name, &(&1 in label))),
          do: id

    case candidates do
      [id] -> {:ok, id}
      _ -> {:error, @ambiguous}
    end
  end

  defp words(s) do
    s
    |> String.downcase()
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{M}/u, "")
    |> String.split(~r/[^\p{L}\d]+/u, trim: true)
  end
end
