defmodule Dispensa.Costs do
  @moduledoc """
  Estimates from the current kitchen's linked purchases only.

  Prices are weighted by the purchased quantity and include line discounts.
  The selected meals and the outstanding list have different bases: consumed
  quantities versus whole packs still needed after subtracting stock.
  """
  alias Dispensa.{Imports, Kitchen}

  @budget "weekly_shopping_cents"
  def budget(body), do: body[@budget]

  def set_budget(body, ""), do: {:ok, Map.delete(body, @budget)}

  def set_budget(body, value) when is_binary(value) and byte_size(value) <= 16 do
    trimmed = String.trim(value)

    cond do
      trimmed == "" ->
        {:ok, Map.delete(body, @budget)}

      byte_size(trimmed) <= 8 and Regex.match?(~r/\A\d{1,5}(?:[.,]\d{1,2})?\z/, trimmed) ->
        [euros | fraction] = String.split(trimmed, [".", ","])
        digits = String.pad_trailing(List.first(fraction, ""), 2, "0")
        {:ok, Map.put(body, @budget, String.to_integer(euros <> digits))}

      true ->
        :error
    end
  end

  def set_budget(_, _), do: :error

  def amount(nil), do: ""

  def amount(cents) when is_integer(cents) do
    sign = if cents < 0, do: "-", else: ""
    n = abs(cents)
    "#{sign}#{div(n, 100)},#{String.pad_leading(to_string(rem(n, 100)), 2, "0")}"
  end

  def euro(nil), do: "—"
  def euro(cents), do: amount(cents) <> " €"

  def summary(body, foods, recipes, monday, day, range, shopping, hints \\ %{}) do
    start = Date.to_iso8601(monday)
    {receipts, spent, prices} = history(body, foods, start, monday)
    meals = Kitchen.meals(body, start)

    consumed =
      meals
      |> Enum.filter(fn {key, m} ->
        m["done"] == true and selected?(String.first(key), to_string(day), range)
      end)
      |> Kitchen.sum(recipes)
      |> estimate(prices)

    needed = outstanding(shopping, prices)
    budget = budget(body)

    week =
      if range == "week" or is_nil(budget) do
        needed
      else
        meals
        |> Kitchen.upcoming(hints)
        |> Kitchen.shopping(recipes, foods, body["stock"], [], hints)
        |> outstanding(prices)
      end

    %{
      spent: spent,
      undated: Enum.count(receipts, fn {_, receipt} -> is_nil(receipt["date"]) end),
      consumed: consumed,
      needed: needed,
      prices: prices,
      budget: budget,
      week: week,
      balance: if(budget, do: budget - spent - (week.cents || 0))
    }
  end

  def personal_cents(receipt, others) do
    for line <- receipt["lines"], others[line["key"]] == true, reduce: receipt["total_cents"] do
      total -> total - line["paid_cents"]
    end
  end

  def product_price(body, food, today) do
    id = food["id"]
    {_, _, prices} = history(body, %{id => food}, Date.to_iso8601(today), Date.add(today, -6))
    prices[id]
  end

  def unit_prices(body, foods, today) do
    {_, _, prices} = history(body, foods, Date.to_iso8601(today), Date.add(today, -6))
    prices
  end

  @doc "What was paid for oneself in the week of a Monday, or nil without a dated receipt."
  def spent(body, %Date{} = monday) do
    receipts = receipts(body, Date.add(monday, 6))
    start = Date.to_iso8601(monday)

    if Enum.any?(receipts, fn {_, r} -> is_binary(r["date"]) and r["date"] >= start end),
      do: paid(receipts, start)
  end

  defp history(body, foods, start, monday) do
    receipts = receipts(body, Date.add(monday, 6))
    {receipts, paid(receipts, start), prices(receipts, foods)}
  end

  defp receipts(body, finish) do
    finish = Date.to_iso8601(finish)

    for {_, entry} <- Imports.history(body),
        %{"currency" => "EUR"} = receipt <- [entry["receipt"]],
        is_nil(receipt["date"]) or receipt["date"] <= finish,
        do: {entry, receipt}
  end

  defp paid(receipts, start) do
    for {entry, %{"date" => date} = receipt} <- receipts,
        is_binary(date) and date >= start,
        reduce: 0 do
      total -> total + personal_cents(receipt, entry["for_others"])
    end
  end

  @doc "Read-only hints for planning and shopping, anchored to the local day."
  def planning(body, foods, week, today) do
    monday = Date.from_iso8601!(week)
    first = max(0, Date.diff(today, monday))

    if first > 6 do
      %{}
    else
      budget = budget(body)
      {_, spent, prices} = history(body, foods, week, monday)
      hints = %{first_day: first, expiries: expiries(body, foods, monday), unit_prices: prices}

      if is_integer(budget) do
        Map.merge(hints, %{prices: prices, remaining: max(0, budget - spent)})
      else
        hints
      end
    end
  end

  # A single aggregate stock number cannot identify which of several lots
  # remains. Never infer that a changed balance came from a specific lot.
  defp expiries(body, foods, monday) do
    active =
      for {_, entry} <- Imports.history(body),
          {id, change} <- entry["changes"] || %{},
          change["undone"] != true,
          do: {id, change}

    for {id, [{_, c}]} <- Enum.group_by(active, &elem(&1, 0)),
        is_binary(c["expiry"]),
        {:ok, expiry} <- [Date.from_iso8601(c["expiry"])],
        c["after"] == body["stock"][id] and is_number(c["after"]) and c["after"] > 0,
        c["unit"] == foods[id]["unit"],
        into: %{},
        do: {id, Date.diff(expiry, monday)}
  end

  defp selected?(key, day, "today"), do: key == day
  defp selected?(key, day, "rest"), do: key >= day
  defp selected?(_, _, _), do: true

  defp outstanding(shopping, prices) do
    shopping |> Enum.map(&{&1.id, &1.buy}) |> estimate(prices)
  end

  defp estimate(items, prices) do
    rows = for {id, quantity} <- items, do: total(prices[id], quantity)
    known = Enum.reject(rows, &is_nil/1)
    amount = if rows == [] or known != [], do: Enum.sum(known)
    %{cents: amount, missing: length(rows) - length(known)}
  end

  def total(nil, _), do: nil
  def total(price, quantity), do: round(price.paid * quantity / price.quantity)

  @doc """
  Compare similar products when there is a budget: the known price of a pack in
  cents, `:unknown` after every price. Without a budget they are all equal.
  """
  def rank(food, %{remaining: cents, prices: prices}) when is_number(cents) do
    case prices[food["id"]] do
      nil -> :unknown
      price -> total(price, food["pack"] || price.quantity)
    end
  end

  def rank(_, _), do: 0

  # A receipt is not a stock movement. Undated purchases can inform estimates
  # but must never count as money spent in a particular calendar week.
  defp prices(receipts, foods) do
    totals =
      for {item, receipt} <- receipts,
          line <- receipt["lines"],
          key = line["key"],
          !item["for_others"][key],
          id = item["links"][key],
          food = foods[id],
          basis = item["price_basis"][key],
          comparable?(food, basis),
          count = line["packages"] || if(basis["one_per_line"] == true, do: 1),
          is_integer(count) and count > 0,
          reduce: %{} do
        acc ->
          qty = count * basis["pack"]
          paid = line["paid_cents"]
          Map.update(acc, id, {paid, qty}, fn {p, q} -> {p + paid, q + qty} end)
      end

    Map.new(totals, fn {id, {paid, quantity}} ->
      food = foods[id]
      price = %{paid: paid, quantity: quantity}
      protein = food["protein"]

      protein_cost =
        if is_number(protein) and protein > 0 and food["estimated"] != true do
          total(price, 3000 / protein)
        end

      {id,
       Map.merge(price, %{
         per_unit: total(price, 1000),
         unit: if(food["unit"] == "g", do: "kg", else: "l"),
         protein: protein_cost
       })}
    end)
  end

  defp comparable?(food, basis) do
    is_number(basis["pack"]) and basis["pack"] > 0 and basis["pack"] == food["pack"] and
      basis["unit"] in ~w(g ml) and basis["unit"] == food["unit"] and
      is_nil(food["drained_g"]) and is_nil(food["net_g"])
  end
end
