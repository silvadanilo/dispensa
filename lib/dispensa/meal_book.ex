defmodule Dispensa.MealBook do
  @moduledoc """
  Private meal portions for manual reuse. The diary remains the source of
  recent meals. A favourite or draft never owns stock or a diary entry.
  """
  alias Dispensa.{Extras, Happened, Kitchen, Product}

  def favourites(body), do: body["meal_favourites"] || []
  def drafts(body), do: body["meal_drafts"] || []

  def pending(body, date) do
    Enum.filter(drafts(body), &(&1["date"] == Date.to_iso8601(date)))
  end

  def summary(rows), do: Enum.map_join(rows, ", ", & &1["name"])
  def snapshot(items), do: Enum.map(items, &Happened.entry/1)

  defp key(rows) do
    Enum.sort(
      for row <- rows do
        {row["food"] || row["product_id"] || row["name"], row["qty"] || row["amount"],
         row["kcal"]}
      end
    )
  end

  def favourite(body, rows), do: Enum.find(favourites(body), &(key(&1["rows"]) == key(rows)))

  def save_favourite(body, rows, slot, name) do
    existing = favourite(body, rows)
    id = existing["id"] || Product.uid()
    record = %{"id" => id, "name" => name, "rows" => clean(rows), "slot" => slot}
    Map.put(body, "meal_favourites", [record | Enum.reject(favourites(body), &(&1["id"] == id))])
  end

  def save_draft(body, rows, date, slot, id) do
    record = %{
      "id" => id || Product.uid(),
      "date" => Date.to_iso8601(date),
      "name" => summary(rows),
      "rows" => clean(rows),
      "slot" => slot
    }

    Map.put(body, "meal_drafts", [record | Enum.reject(drafts(body), &(&1["id"] == id))])
  end

  def remove(body, field, id) when field in ["meal_favourites", "meal_drafts"] do
    Map.put(body, field, Enum.reject(body[field] || [], &(&1["id"] == id)))
  end

  defp clean(rows), do: Enum.map(rows, &Map.drop(&1, ~w(id slot used meal_id)))

  # Old entries have no batch ID. A single replaced slot identifies a meal,
  # whereas two unassigned entries on the same day need not belong together.
  defp group(row), do: row["meal_id"] || row["slot"] || row["id"]

  def logged(body, date, id) do
    rows = Extras.on(body, date)

    if row = Enum.find(rows, &(&1["id"] == id)) do
      selected = Enum.filter(rows, &(group(&1) == group(row)))
      record(selected, date)
    end
  end

  defp record([first | _] = rows, date) do
    %{
      "id" => first["id"],
      "name" => summary(rows),
      "date" => Date.to_iso8601(date),
      "slot" => first["slot"],
      "rows" => rows,
      "logged" => true
    }
  end

  defp on(body, date) do
    rows = Extras.on(body, date)
    groups = Enum.group_by(rows, &group/1)
    rows |> Enum.reverse() |> Enum.uniq_by(&group/1) |> Enum.map(&record(groups[group(&1)], date))
  end

  def recent(body, today, foods, recipes) do
    0..89
    |> Stream.flat_map(fn ago ->
      date = Date.add(today, -ago)
      on(body, date) ++ from_menu(body, date, foods, recipes)
    end)
    |> Stream.uniq_by(&key(&1["rows"]))
    |> Enum.take(24)
  end

  defp from_menu(body, date, foods, recipes) do
    meals = Kitchen.meals(body, Kitchen.week_id(date))

    for slot <- Enum.reverse(Kitchen.slots()),
        meal = meals[Kitchen.key({Date.day_of_week(date) - 1, slot})],
        meal["done"] == true,
        not Extras.free?(meal),
        items = Kitchen.items(meal, recipes),
        map_size(items) > 0,
        Enum.all?(items, fn {id, qty} -> is_map(foods[id]) and qty > 0 end) do
      rows = for {id, qty} <- items, do: Happened.entry(Happened.from_label(foods[id], nil, qty))

      %{
        "id" => "#{date}-#{slot}",
        "name" => Kitchen.recipe(meal, recipes)["name"] || summary(rows),
        "rows" => rows,
        "slot" => slot,
        "date" => Date.to_iso8601(date)
      }
    end
  end

  def duplicate?(body, date, rows, foods, recipes) do
    target = key(rows)

    Enum.any?(
      on(body, date) ++ from_menu(body, date, foods, recipes),
      &(key(&1["rows"]) == target)
    )
  end

  # Only an in-memory copy is reversed while editing. On confirmation, the
  # ordinary kitchen version check covers the replacement and its stock.
  def before(body, {:edit, entry}) do
    date = Date.from_iso8601!(entry["date"])
    Enum.reduce(entry["rows"], body, &Extras.remove(&2, date, &1["id"]))
  end

  def before(body, _), do: body

  def finish(body, {:draft, entry}), do: remove(body, "meal_drafts", entry["id"])
  def finish(body, _), do: body

  # Editing yesterday's diary after restocking must not consume a new pack
  # for the part of the serving that wasn't available yesterday.
  def debits(items, {:edit, entry}) do
    for item <- items do
      old = if item.n < 0, do: Enum.at(entry["rows"], -item.n - 1)

      if item[:food] && item.food == old["food"] && old["take_stock"] != false &&
           is_number(old["qty"]) do
        qty = Product.round_qty(item.qty * item.factor)
        debit = min(qty, (old["used"] || 0) + max(0, qty - old["qty"]))
        Map.put(item, :debit, debit)
      else
        item
      end
    end
  end

  def debits(items, _), do: items

  # Nutrients belong to the saved portion, even when the source has changed.
  # Recover the original unit scale for the portion editor without parsing
  # the label or looking up a similar product by name.
  def restore(row, foods) do
    portion = row["portion"] || %{}
    product = row["food"] || row["product_id"]

    size =
      cond do
        row["qty"] -> row["qty"]
        product && portion["size"] -> portion["size"] * (portion["factor"] || 1)
        true -> portion["size"]
      end

    available = product && foods[product] && is_number(size) && size > 0
    id = if available, do: row["food"]
    factor = if product, do: 1, else: portion["factor"] || 1

    base =
      for {k, v} <- Map.take(row, ~w(kcal protein carbs fat low high)),
          is_number(v),
          into: %{},
          do: {k, v / factor}

    %{
      type: :food,
      name: row["name"],
      amount: row["amount"] || "",
      source: row["source"],
      food: id,
      qty: if(id, do: size),
      product_id: if(available && !id, do: product),
      meal: false,
      base: base,
      factor: factor,
      serving_size: size,
      serving_unit: portion["unit"],
      includes: portion["includes"] || [],
      pieces: portion["pieces"],
      unavailable: is_binary(product) and !available
    }
  end
end
