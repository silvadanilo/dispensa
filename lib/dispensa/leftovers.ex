defmodule Dispensa.Leftovers do
  @moduledoc """
  What stays open of the packs that a dish starts, once the other meals had
  their part, and a dish of the next two days that can finish it.

  Nothing here is written: the second dish is a suggestion, and it exists only
  when the search of the menus finds it for that meal, with the same rules and
  in the quantity that is left. The catalogue does not say how long an opened
  pack keeps, so everything carries `storage: :unknown`: the label decides.
  """
  alias Dispensa.{Bands, Costs, Extras, Kitchen, Offers, Product, Stock, Stores, Times, Tools}

  @days 2
  @main ~w(lunch dinner)
  # The meals to look into: each one is a search.
  @meals 3
  # Pieces that share one tray: opening it opens all of them.
  @tray ~w(patty strips soy_burger microwave_burger falafel slices)a

  @doc """
  The perishable packs left open by `items` in a meal, as
  `%{id, left, free, storage}`: `left` are the grams in the pack after this dish,
  `free` those that no other meal of the next two weeks counts on. `kitchen` holds
  `:body`, `:foods`, `:recipes`, `:today`, and `:stock`, what is at home for that day.
  """
  def left(kitchen, date, slot, items) do
    %{body: body, foods: foods, recipes: recipes, today: today, stock: stock} = kitchen
    twice? = Kitchen.replaces_lunch?(body, date, slot)
    others = kitchen[:reserved] || Kitchen.reserved(body, recipes, today, own(body, date, slot))

    for {id, qty} <- items,
        food = foods[id],
        info = Bands.info(food),
        info.perishable,
        size = if(info.role in @tray, do: food["pack"], else: info.piece),
        is_number(size) and size > 0,
        have = stock[id] || 0,
        qty = if(twice?, do: 2 * qty, else: qty),
        left = open(have, qty, size),
        left >= size / 10 do
      free = max(min(open(have, qty + (others[id] || 0), size), left), 0)
      %{id: id, left: round_down(left), free: round_down(free), storage: :unknown}
    end
  end

  # A doubled dinner is the lunch of the day after too.
  defp own(body, date, slot) do
    if Kitchen.replaces_lunch?(body, date, slot),
      do: [{date, slot}, Kitchen.follower(date)],
      else: [{date, slot}]
  end

  # Packs are bought whole, and those still sealed can wait: only the last one
  # opened is a leftover. A part of a pack at home may be all there is.
  defp open(have, need, size) do
    bought = Stock.packs(need - have, size) * size
    rest = Stock.quantity(have + bought - need)
    rest - size * Float.floor(rest / size + 0.0)
  end

  defp round_down(q), do: Product.round_qty(q)

  @doc """
  For each dish, the meal of the next two days that can use what it leaves, or nil.
  Each dish has `:recipe`, `:items`, `:leftovers`, those of `left/4`, and
  `:unknown_tools`. Returns a map by id of the recipe of
  `%{date, slot, id, qty, name, recipe, meal, missing, storage}`.

  The meal is not logged, pinned, closed or already cooked, and does not use that
  food yet. One search for each meal answers for all the dishes together.
  """
  def reuse(kitchen, date, slot, dishes) do
    # A doubled dinner takes both its portions.
    times = if Kitchen.replaces_lunch?(kitchen.body, date, slot), do: 2, else: 1

    free =
      for dish <- dishes, %{id: id, free: q} <- dish.leftovers, q > 0, reduce: %{} do
        acc -> Map.update(acc, id, q, &max(&1, q))
      end

    if free == %{} do
      %{}
    else
      found =
        kitchen
        |> open_meals(date, slot)
        |> Task.async_stream(&search(kitchen, &1, free), timeout: :infinity)
        |> Enum.flat_map(fn {:ok, list} -> list end)

      for dish <- dishes,
          taken = Map.new(dish.items, fn {id, qty} -> {id, times * qty} end),
          use = Enum.find_value(found, &fits(kitchen, &1, %{dish | items: taken}, {date, slot})),
          into: %{},
          do: {dish.recipe["id"], use}
    end
  end

  defp open_meals(%{body: body, recipes: recipes, today: today}, date, slot) do
    # The day of the first dish: a snack can be after dinner.
    slots = Kitchen.day_slots(body, Kitchen.week_id(date), Date.day_of_week(date) - 1)
    order = slots |> Enum.with_index() |> Map.new(fn {{s, _}, i} -> {s, i} end)
    known = Map.merge(recipes, body["recipes"] || %{})

    for i <- 0..@days,
        day = Date.add(date, i),
        s <- @main,
        i > 0 or order[s] > order[slot],
        not Date.before?(day, today),
        week = Kitchen.week_id(day),
        k = {Date.day_of_week(day) - 1, s},
        meal = Kitchen.meals(body, week)[Kitchen.key(k)] || %{},
        meal["done"] != true and meal["pin"] != true and is_nil(meal["ready"]),
        not Extras.free?(meal) and not Kitchen.doubled?(body, day, s),
        not Times.closed?(Kitchen.meal_mode(body, week, k)) do
      {day, s, week, Kitchen.key(k), Kitchen.items(meal, known)}
    end
    |> Enum.take(@meals)
  end

  defp search(%{body: body, foods: foods, recipes: recipes, today: today} = kitchen, meal, free) do
    {day, slot, week, key, now} = meal

    # A meal that already has that food is counted among the others.
    free = Map.drop(free, Map.keys(now))
    stock = if free == %{}, do: %{}, else: Offers.at_home(body, foods, day, today)

    if free == %{} do
      []
    else
      body
      |> Kitchen.ideas(week, key, foods, recipes, today,
        count: 12,
        with: [MapSet.new(Map.keys(free))],
        at_most: free,
        home: kitchen[:home] == true,
        ask_tools: true
      )
      |> Enum.map(&Map.merge(&1, %{date: day, slot: slot, stock: stock}))
    end
  end

  defp fits(%{body: body, home: home} = kitchen, dish, first, {date, _} = place) do
    items = first.items
    use = Kitchen.items(dish.meal, %{dish.recipe["id"] => dish.recipe})
    pack = Enum.find(first.leftovers, &(is_map_key(use, &1.id) and use[&1.id] <= &1.free))

    # What the first dish takes is not there for the second, at home or still to
    # buy. Its leftover is, also when the pack was bought.
    stock =
      if pack do
        items
        |> Enum.reduce(dish.stock, fn {id, qty}, stock ->
          Map.update(stock, id, 0, &max(&1 - qty, 0))
        end)
        |> Map.put(pack.id, pack.free)
      end

    cond do
      is_nil(pack) or expired?(kitchen, pack.id, items, date, dish.date) ->
        nil

      home and not Offers.stocked?(use, stock) ->
        nil

      not supplied?(kitchen, use, items, dish, place) ->
        nil

      Tools.to_confirm(body, dish.recipe) -- first.unknown_tools != [] ->
        nil

      dish.recipe["name"] == first.recipe["name"] ->
        nil

      true ->
        dish
        |> Map.take([:date, :slot, :recipe, :meal])
        |> Map.merge(%{
          id: pack.id,
          qty: use[pack.id],
          name: dish.recipe["name"],
          missing: Offers.lacking(use, stock),
          storage: pack.storage
        })
    end
  end

  # A shop left out sells nothing more: its products must be enough for the first
  # dish, for the other meals and for this one.
  defp supplied?(%{body: body, foods: foods} = kitchen, use, items, dish, {date, slot}) do
    case Enum.filter(use, fn {id, _} -> Stores.stock_only?(foods[id], body["stores"]) end) do
      [] ->
        true

      bound ->
        places = [{dish.date, dish.slot} | own(body, date, slot)]
        others = Kitchen.reserved(body, kitchen.recipes, kitchen.today, places)

        Enum.all?(bound, fn {id, qty} ->
          left = (dish.stock[id] || 0) - (items[id] || 0) - (others[id] || 0)
          Stock.quantity(left) >= Stock.quantity(qty)
        end)
    end
  end

  # A date read on a receipt holds for the pack at home, not for one to buy.
  defp expired?(%{body: body, foods: foods, today: today, stock: stock}, id, items, first, day) do
    (stock[id] || 0) >= items[id] and
      case Costs.planning(body, foods, Kitchen.week_id(first), today)[:expiries][id] do
        nil -> false
        until -> Date.diff(day, Date.from_iso8601!(Kitchen.week_id(first))) > until
      end
  end
end
