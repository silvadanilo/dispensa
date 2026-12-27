defmodule Dispensa.Extras do
  @moduledoc """
  What was eaten outside the menu: a pizza with friends, a beer, a biscuit.

  Each entry belongs to a date and keeps the estimate it was logged with. An
  entry can take the place of a planned meal: the slot is then closed as
  `"libero"` and the planned dish is remembered to undo the choice. Only a
  product of this kitchen, with `"food"` and `"qty"`, leaves the pantry. Entries
  count in the day, in the averages and in the menus still to be eaten.
  """
  alias Dispensa.{Kitchen, Product}

  @free "libero"
  @macros ~w(kcal protein carbs fat)

  @doc "The ID of a planned slot that something else has replaced."
  def free, do: @free
  def free?(meal), do: is_map(meal) and meal["id"] == @free

  def on(body, %Date{} = date), do: (body["extras"] || %{})[Date.to_iso8601(date)] || []

  @doc "Add estimates to a day. With a slot, the first one replaces the planned meal."
  def add(body, %Date{} = date, entries, slot \\ nil) do
    meal_id = Product.uid()

    {entries, body} =
      Enum.map_reduce(entries, body, fn row, body ->
        entry = entry(row, slot, meal_id)
        if row["take_stock"] == false, do: {entry, body}, else: take(entry, body, row["debit"])
      end)

    body
    |> Map.put_new("extras", %{})
    |> update_in(["extras", Date.to_iso8601(date)], &((&1 || []) ++ entries))
    |> close(date, slot)
  end

  # What was at home is remembered in the entry, to give it back.
  defp take(%{"food" => id, "qty" => qty} = entry, body, debit)
       when is_binary(id) and is_number(qty) do
    used = Product.round_qty(min(body["stock"][id] || 0, debit || qty))

    if used > 0,
      do: {Map.put(entry, "used", used), update_in(body, ["stock", id], &left(&1, used))},
      else: {entry, body}
  end

  defp take(entry, body, _), do: {entry, body}
  defp left(stock, used), do: Product.round_qty(stock - used)

  defp entry(entry, slot, meal_id) do
    entry
    |> Map.take(~w(name amount source low high food qty portion product_id take_stock) ++ @macros)
    |> Map.merge(%{"id" => Product.uid(), "meal_id" => meal_id, "slot" => slot})
  end

  defp close(body, _, nil), do: body

  defp close(body, date, slot) do
    week = Kitchen.week_id(date)
    key = Kitchen.key({Date.day_of_week(date) - 1, slot})
    meal = Kitchen.meals(body, week)[key]

    cond do
      is_nil(body["weeks"][week]) or free?(meal) or meal["done"] ->
        body

      true ->
        closed = %{"id" => @free, "items" => %{}, "done" => true, "used" => %{}, "was" => meal}
        # What was eaten instead of a snack after dinner was eaten after dinner.
        closed = Map.merge(closed, Map.take(meal || %{}, ["after_dinner"]))
        put_in(body, ["weeks", week, "meals", key], closed)
    end
  end

  @doc "Remove an entry. The last one of a replaced meal brings the planned dish back."
  def remove(body, %Date{} = date, id) do
    day = Date.to_iso8601(date)
    {gone, rest} = body |> on(date) |> Enum.split_with(&(&1["id"] == id))

    body =
      if rest == [],
        do: update_in(body, [Access.key("extras", %{})], &Map.delete(&1, day)),
        else: put_in(body, ["extras", day], rest)

    body = Enum.reduce(gone, body, &give_back/2)

    case gone do
      [%{"slot" => slot}] when is_binary(slot) ->
        if Enum.any?(rest, &(&1["slot"] == slot)), do: body, else: reopen(body, date, slot)

      _ ->
        body
    end
  end

  defp give_back(%{"food" => id, "used" => used}, body),
    do: Map.update!(body, "stock", &Kitchen.add(&1, %{id => used}))

  defp give_back(_, body), do: body

  @doc "Put the planned dish back in a slot that was closed as eaten elsewhere."
  def reopen(body, date, slot) do
    week = Kitchen.week_id(date)
    key = Kitchen.key({Date.day_of_week(date) - 1, slot})

    case Kitchen.meals(body, week)[key] do
      %{"id" => @free, "was" => %{} = meal} ->
        put_in(body, ["weeks", week, "meals", key], meal)

      %{"id" => @free} ->
        update_in(body, ["weeks", week, "meals"], &Map.delete(&1, key))

      _ ->
        body
    end
  end

  def totals(body, %Date{} = date), do: total(on(body, date))

  def total(entries) do
    Map.new(@macros, fn key ->
      {String.to_existing_atom(key), entries |> Enum.map(&(&1[key] || 0)) |> Enum.sum()}
    end)
  end

  @doc "Totals by weekday for a week, only for the days with something to count."
  def week(body, week) do
    monday = Date.from_iso8601!(week)

    for day <- 0..6, entries = on(body, Date.add(monday, day)), entries != [], into: %{} do
      {day, total(entries)}
    end
  end
end
