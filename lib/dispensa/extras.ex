defmodule Dispensa.Extras do
  @moduledoc """
  What was eaten outside the menu: a pizza with friends, a beer, a biscuit.

  Each entry belongs to a date and keeps the estimate it was logged with. An
  entry can take the place of a planned meal: the slot is then closed as
  `"libero"`, the planned dish is remembered to undo the choice, and nothing
  is taken from the pantry. Entries count in the day, in the averages and in
  the menus still to be eaten.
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
    entries = for entry <- entries, do: entry(entry, slot)

    body
    |> Map.put_new("extras", %{})
    |> update_in(["extras", Date.to_iso8601(date)], &((&1 || []) ++ entries))
    |> close(date, slot)
  end

  defp entry(entry, slot) do
    entry
    |> Map.take(~w(name amount source low high) ++ @macros)
    |> Map.merge(%{"id" => Product.uid(), "slot" => slot})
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

    case gone do
      [%{"slot" => slot}] when is_binary(slot) ->
        if Enum.any?(rest, &(&1["slot"] == slot)), do: body, else: reopen(body, date, slot)

      _ ->
        body
    end
  end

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
