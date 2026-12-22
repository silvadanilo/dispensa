defmodule DispensaWeb.PantryPreview do
  @moduledoc """
  Transient state for the stock-only dialog. Keep just the displayed offer
  and filters on the socket. Only a fresh server-side plan can be saved.
  """
  alias Dispensa.{Costs, Kitchen, PantryShortage}
  alias Dispensa.DynamicRecipes.Ingredients

  @slots Kitchen.slots()
  @priority ~w(lunch dinner breakfast snack)
  @modes ~w(schedule any instant express cook)
  @days ~w(0 1 2 3 4 5 6)
  @limits [5, 10, 15, 20, 30, 45, 60]
  @by_value Map.new(@limits, &{Integer.to_string(&1), &1})

  def limits, do: @limits

  def open(a) do
    date = if Date.before?(a.date, a.today), do: a.today, else: a.date
    meals = Kitchen.meals(a.b, Kitchen.week_id(date))
    day = Date.day_of_week(date) - 1

    slots =
      Enum.filter(@priority, fn slot ->
        meal = meals[Kitchen.key({day, slot})]
        !meal["pin"] and !meal["done"]
      end)

    # From the pantry alone there is no chosen slot yet. Prefer one
    # that can really be prepared, retaining each scheduled time.
    Enum.reduce_while(slots, nil, fn slot, first ->
      candidate = query(a, date, slot, "schedule", false, nil)

      case candidate.reason do
        :unavailable -> {:cont, first || candidate}
        _ -> {:halt, candidate}
      end
    end)
    |> case do
      nil -> start(a, date, "lunch", "schedule", false, nil)
      p -> with_hint(a, p)
    end
  end

  def swap(a, mode), do: start(a, a.date, a.slot, mode, true, nil)

  def change(%{pantry: p} = a, %{"day" => day, "slot" => slot, "time" => time} = filters)
      when day in @days and slot in @slots and time in @modes do
    date = Date.add(p.monday, String.to_integer(day))
    food = Map.get(filters, "use_food", p.food)

    cond do
      food not in [nil, ""] and not selectable?(a, food) ->
        p

      filters["max_total"] not in [nil, ""] and not is_map_key(@by_value, filters["max_total"]) ->
        p

      true ->
        total =
          if Map.has_key?(filters, "max_total"),
            do: @by_value[filters["max_total"]],
            else: p.max_total

        start(a, date, slot, time, p.swap, if(food != "", do: food), total)
    end
  end

  def change(a, _), do: a.pantry

  def use_hint(%{pantry: %{hint: :more_time} = p} = a),
    do: start(a, p.date, p.slot, p.time, p.swap, p.food)

  def use_hint(%{pantry: %{hint: :other_slot} = p} = a),
    do: start(a, p.date, p.other_slot, p.time, false, p.food, p.max_total)

  def use_hint(%{pantry: p} = a),
    do: start(a, p.date, p.slot, p.hint, p.swap, p.food, p.max_total)

  def next(%{pantry: %{exhausted: true} = p} = a) do
    start(a, p.date, p.slot, p.time, p.swap, p.food, p.max_total)
  end

  def next(%{pantry: p} = a) do
    skipped = [p.offer.recipe["id"] | p.skip]
    seen = MapSet.put(p.seen, Enum.sort(Map.keys(p.offer.items)))

    case suggest(a, %{p | skip: skipped, seen: seen}) do
      %{reason: :unavailable} -> %{p | exhausted: true}
      result -> result
    end
  end

  def confirm(%{pantry: %{offer: offer} = p} = a) when not is_nil(offer) do
    case plan(a, p) do
      {:ok, ^offer, draft} ->
        path = ["weeks", p.week, "meals", Kitchen.key({p.day, p.slot}), "pin"]
        {:ok, put_in(draft, path, true)}

      _ ->
        :changed
    end
  end

  defp start(a, date, slot, time, swap, food, total \\ nil) do
    with_hint(a, query(a, date, slot, time, swap, food, total))
  end

  # Suggest changing only one constraint and only after checking that
  # the proposed change really leaves a dish for the selected product.
  defp with_hint(a, %{reason: :unavailable} = p) do
    if p.food && !supported?(a, p.food) do
      Map.put(p, :unsupported, true)
    else
      case time_hint(a, p) do
        %{hint: _} = with_alternative ->
          with_alternative

        _ ->
          shortage =
            PantryShortage.explain(a.b, p.week, a.foods, a.base_recipes, request(p), a.today)

          Map.put(p, :shortage, shortage)
      end
    end
  end

  defp with_hint(_, p), do: p

  defp supported?(a, food) do
    map_size(Ingredients.group(Map.take(a.foods, [food]), a.b["foods"], true)) > 0 or
      Enum.any?(a.base_recipes, fn {_, r} ->
        is_map(r["pantry"]) and Map.has_key?(r["items"], food)
      end)
  end

  defp time_hint(a, p) do
    case p.mode != "any" && plan(a, %{p | mode: "any"}) do
      {:ok, offer, _} ->
        Map.put(p, :hint, offer.recipe["mode"])

      _ ->
        case p.max_total && plan(a, %{p | max_total: nil}) do
          {:ok, offer, _} ->
            Map.merge(p, %{hint: :more_time, required_total: offer.recipe["total"]})

          _ ->
            slot_hint(a, p)
        end
    end
  end

  # A swap is already tied to one particular meal. Only suggest a
  # different slot when starting from home with a mandatory product.
  defp slot_hint(a, %{swap: false, food: food} = p) when is_binary(food) do
    Enum.find_value(@priority -- [p.slot], p, fn slot ->
      candidate = query(a, p.date, slot, p.time, false, food, p.max_total)
      if candidate.offer, do: Map.merge(p, %{hint: :other_slot, other_slot: slot})
    end)
  end

  defp slot_hint(_, p), do: p

  defp selectable?(a, id) do
    is_binary(id) and (a.b["stock"][id] || 0) > 0 and not Map.has_key?(a.b["foods"], id) and
      a.b["ratings"][id] != 1 and Ingredients.eligible?(a.foods[id])
  end

  # Keep the choice visible if the date moves past the expiry. The
  # planner will reject it instead of silently switching the ingredient.
  def foods(a, p) do
    planning =
      if p.week == a.week, do: a.planning, else: Costs.planning(a.b, a.foods, p.week, a.today)

    expiries = planning[:expiries] || %{}

    for {id, _} <- a.b["stock"], selectable?(a, id) do
      {id, expiries[id]}
    end
    |> Enum.sort_by(fn {id, expiry} -> {expiry, String.downcase(a.foods[id]["name"]), id} end)
  end

  defp query(a, date, slot, time, swap, food, total \\ nil) do
    week = Kitchen.week_id(date)
    day = Date.day_of_week(date) - 1
    k = {day, slot}
    scheduled = Kitchen.meal_mode(a.b, week, k)
    current = Kitchen.meals(a.b, week)[Kitchen.key(k)]

    suggest(a, %{
      date: date,
      monday: Date.beginning_of_week(date),
      week: week,
      day: day,
      slot: slot,
      food: food,
      max_total: total,
      seen: MapSet.new(),
      time: time,
      mode: if(time == "schedule", do: scheduled, else: time),
      scheduled: scheduled,
      skip: if(swap, do: List.wrap(current["id"]), else: []),
      swap: swap
    })
  end

  defp suggest(a, p) do
    p = Map.merge(p, %{exhausted: false, ref: to_string(System.unique_integer([:positive]))})

    case plan(a, p) do
      {:ok, offer, _} -> Map.merge(p, %{offer: offer, reason: nil})
      {:error, reason} -> Map.merge(p, %{offer: nil, reason: reason})
    end
  end

  defp request(p),
    do: p |> Map.take([:mode, :skip, :food, :max_total, :seen]) |> Map.put(:key, {p.day, p.slot})

  defp plan(a, p),
    do: Kitchen.stock_meal(a.b, p.week, a.foods, a.base_recipes, request(p), a.today)
end
