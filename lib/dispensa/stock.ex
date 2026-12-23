defmodule Dispensa.Stock do
  @moduledoc """
  Project pantry coverage without changing stock. A confirmed expiry applies
  to the current balance only. Later meals can still use a new purchase.
  """

  # Oil is in every kitchen and few people write it down. Once it has been
  # counted, even as finished, the number of the person is the right one.
  @staples %{"olio" => 1000}

  @doc "What a dish made with the pantry alone can use."
  def with_staples(stock), do: Map.merge(@staples, stock || %{})
  def staple?(id), do: is_map_key(@staples, id)

  @doc "What will still be at home on that day of the week: nothing of what expires before."
  def on_day(stock, day, %{expiries: expiries} = hints) when map_size(expiries) > 0 do
    day = max(day, hints[:first_day] || 0)
    for {id, until} <- expiries, until < day, into: stock, do: {id, 0}
  end

  def on_day(stock, _, _), do: stock

  def new(stock), do: %{left: stock, needed: %{}}

  # Manual quantities have two decimal places. Keep spare precision for
  # half packs without ordering an extra pack for floating-point residue.
  def quantity(value) when is_integer(value), do: value
  def quantity(value), do: Float.round(value, 6)

  def packs(need, pack) when is_number(pack) and pack > 0,
    do: ceil(Float.round(max(need, 0) / pack, 10))

  def packs(_, _), do: nil

  # Reserve only against the original stock, never against a hypothetical
  # purchase. Round to packs once after aggregating the outstanding amounts.
  def reserve(balance, items, day, hints) do
    today = max(day, hints[:first_day] || 0)
    expiries = hints[:expiries] || %{}

    Enum.reduce(items, balance, fn {id, qty}, %{left: left, needed: needed} ->
      count = Map.get(left, id, 0)
      expires = expiries[id]
      use = if is_integer(expires) and expires < today, do: 0, else: min(count, qty)
      left = if use > 0, do: Map.put(left, id, quantity(count - use)), else: left
      need = quantity(qty - use)
      needed = if need > 0, do: Map.update(needed, id, need, &quantity(&1 + need)), else: needed
      %{left: left, needed: needed}
    end)
  end
end
