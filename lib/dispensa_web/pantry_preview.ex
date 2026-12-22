defmodule DispensaWeb.PantryPreview do
  @moduledoc """
  Transient state for the stock-only dialog. Keep just the displayed offer
  and filters on the socket. Only a fresh server-side plan can be saved.
  """
  alias Dispensa.{Costs, Kitchen}
  alias Dispensa.DynamicRecipes.Ingredients

  @slots Kitchen.slots()
  @modes ~w(schedule any instant express cook)
  @days ~w(0 1 2 3 4 5 6)

  def open(a) do
    date = if Date.before?(a.date, a.today), do: a.today, else: a.date
    meals = Kitchen.meals(a.b, Kitchen.week_id(date))
    day = Date.day_of_week(date) - 1

    slots =
      Enum.filter(~w(lunch dinner breakfast snack), fn slot ->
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
      food in [nil, ""] ->
        start(a, date, slot, time, p.swap, nil)

      is_binary(food) and Map.has_key?(a.b["stock"], food) ->
        start(a, date, slot, time, p.swap, food)

      true ->
        p
    end
  end

  def change(a, _), do: a.pantry

  def use_hint(%{pantry: p} = a), do: start(a, p.date, p.slot, p.hint, p.swap, p.food)

  def next(%{pantry: %{exhausted: true} = p} = a) do
    start(a, p.date, p.slot, p.time, p.swap, p.food)
  end

  def next(%{pantry: p} = a) do
    skipped = [p.offer.recipe["id"] | p.skip]

    case suggest(a, %{p | skip: skipped}) do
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

  defp start(a, date, slot, time, swap, food) do
    with_hint(a, query(a, date, slot, time, swap, food))
  end

  defp with_hint(a, %{reason: :unavailable, mode: mode} = p) when mode != "any" do
    case plan(a, %{p | mode: "any"}) do
      {:ok, offer, _} -> Map.put(p, :hint, offer.recipe["mode"])
      _ -> p
    end
  end

  defp with_hint(_, p), do: p

  # Keep the choice visible if the date moves past the expiry. The
  # planner will reject it instead of silently switching the ingredient.
  def foods(a, p) do
    planning =
      if p.week == a.week, do: a.planning, else: Costs.planning(a.b, a.foods, p.week, a.today)

    expiries = planning[:expiries] || %{}

    for {id, q} <- a.b["stock"],
        q > 0,
        f = a.foods[id],
        !a.b["foods"][id],
        a.b["ratings"][id] != 1,
        Ingredients.eligible?(f) do
      {id, expiries[id]}
    end
    |> Enum.sort_by(fn {id, expiry} -> {expiry, String.downcase(a.foods[id]["name"]), id} end)
  end

  defp query(a, date, slot, time, swap, food) do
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

  defp plan(a, p) do
    filters = {{p.day, p.slot}, p.mode, p.skip, p.food}
    Kitchen.stock_meal(a.b, p.week, a.foods, a.base_recipes, filters, a.today)
  end
end
