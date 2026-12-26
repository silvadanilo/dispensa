defmodule Dispensa.DynamicRecipes.Remainders do
  @moduledoc """
  Combine at most two partly used products for one culinary role. No new
  food enters the catalogue. Both IDs are scored, debited and restored.
  """
  alias Dispensa.Stock

  # Same form and same label only. Separate cooking times, seasonings,
  # different flavourings and indivisible portions rule out most roles.
  @roles ~w(legume pulse edamame corn drink sauce tomato carrot banana fruit)a
  @seasoned ~r/\b(aglio|cipoll\w*|olio|spezi\w*|pepe\w*|curry|pesto|cacao|cioccolat\w*|vaniglia|caramello|caff[eè])\b/iu
  @min_part 10

  def choices({ready, partial}, role, minimum, context) do
    if role in @roles and minimum >= 2 * @min_part and partial != [] do
      # Two plant drinks can use the same label while one is weighed in
      # grams and the other measured in millilitres. Never sum unlike units.
      key = fn {food, label} -> {label, food["unit"]} end

      # Don't split a serving that can come from one pack unless the
      # user explicitly asked to finish a smaller one.
      complete =
        for {f, _} = option <- ready,
            context.ratings[f["id"]] != 2,
            into: MapSet.new(),
            do: key.(option)

      pairs =
        for {key, group} <- Enum.group_by(partial, key),
            pair = pick(group, key, complete, ready, minimum, context),
            do: pair

      ready ++ pairs
    else
      ready
    end
  end

  defp pick(group, {label, unit} = key, complete, ready, minimum, c) do
    required = Enum.any?(group, fn {f, _} -> f["id"] == c.use_food end)

    if required or not MapSet.member?(complete, key) do
      options = if required, do: group ++ ready, else: group

      ranked =
        for {f, ^label} <- options,
            f["unit"] == unit,
            qty(c.stock, f["id"]) >= @min_part,
            not Regex.match?(@seasoned, f["ingredients"]),
            do: f

      ranked =
        ranked
        |> Enum.sort_by(fn f ->
          id = f["id"]
          {id != c.use_food, c.ratings[id] == 2, c.expiries[id], -qty(c.stock, id), id}
        end)
        |> Enum.uniq_by(fn f -> f["barcode"] || f["id"] end)

      preferred = Enum.reject(ranked, &(c.ratings[&1["id"]] == 2 and &1["id"] != c.use_food))
      cover(preferred, minimum, required, label, c) || cover(ranked, minimum, required, label, c)
    end
  end

  # In priority order, find the first pack that could cover the minimum
  # together with the largest, then the best remaining partner. Linear
  # after sorting, even if a retailer adds many packs of the same item.
  defp cover([_, _ | _] = products, minimum, required, label, c) do
    amount = fn f -> qty(c.stock, f["id"]) end
    largest = products |> Enum.map(amount) |> Enum.max()
    first = Enum.find(products, &(amount.(&1) + largest >= minimum))

    with true <- not is_nil(first) and (not required or first["id"] == c.use_food),
         second when not is_nil(second) <-
           Enum.find(products, &(&1 != first and amount.(&1) + amount.(first) >= minimum)) do
      {Map.put(first, :second, second["id"]), label}
    else
      _ -> nil
    end
  end

  defp cover(_, _, _, _, _), do: nil

  def vote(food, context) do
    if context.ratings[food[:second]] == 2, do: 2, else: context.ratings[food["id"]]
  end

  def ids(%{second: second, id: id}) when is_binary(second), do: Enum.sort([id, second])
  def ids(%{id: id}), do: [id]

  def signature(%{second: second} = p) when is_binary(second), do: [ids(p), p.amount]
  def signature(p), do: [p.id, p.amount]

  # The canonical serving is independent of today's quantities. Store
  # the two product IDs and the nominal total, exactly as with a single
  # product. The meal will keep the actual allocation from split/3.
  def attach(r, parts) do
    case for(p <- parts, p[:second], do: [p.id, p.second]) do
      [] ->
        r

      pairs ->
        items =
          for [a, b] <- pairs, reduce: r["items"] do
            items ->
              total = items[a]
              Map.merge(items, %{a => div(total, 2), b => total - div(total, 2)})
          end

        step =
          "Per gli ingredienti in due confezioni misura le due dosi separatamente, poi uniscile. Per le conserve usa il peso sgocciolato."

        Map.merge(r, %{"items" => items, "pairs" => pairs, "steps" => [step | r["steps"]]})
    end
  end

  # Fit proportions (including batter and sauce ratios) at the role
  # level. Round each available quantity down before adding, never up.
  def combined(r, stock, pairs) do
    {base, available} =
      for [a, b] <- pairs, reduce: {r["items"], stock} do
        {items, available} ->
          base = items |> Map.delete(b) |> Map.put(a, items[a] + items[b])
          {base, Map.put(available, a, qty(stock, a) + qty(stock, b))}
      end

    {r |> Map.delete("pairs") |> Map.put("items", base), available}
  end

  def split(serving, stock, pairs) do
    for [a, b] <- pairs, reduce: serving do
      items ->
        total = items[a]
        {first, second} = if qty(stock, a) <= qty(stock, b), do: {a, b}, else: {b, a}
        amount = min(qty(stock, first), total - @min_part)
        Map.merge(items, %{first => amount, second => total - amount})
    end
  end

  defp qty(stock, id), do: floor(Stock.quantity(stock[id] || 0))
end
