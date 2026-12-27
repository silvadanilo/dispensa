defmodule Dispensa.Balance do
  @moduledoc """
  What the scale and the diary say together: where the weight is going, how
  much energy the person really uses and one small correction of the plan.

  A single weigh-in moves by one or two kilos with water and salt, so every
  figure here comes from a line through four weeks. The energy used is the
  energy eaten on the days logged in full, minus what the weight explains at
  about 7,700 kcal for each kilo. It is an estimate for adults without medical
  conditions, and the limits in `Dispensa.Wellness` always win.
  """
  alias Dispensa.{Extras, Kitchen, Plan, Planner}

  @window 28
  @kcal_per_kg 7700
  # The smallest correction worth making and the largest in one go.
  @least 50
  @most 150

  @doc "The weigh-ins of a kitchen, oldest first."
  def weights(body) do
    for {day, %{"weight" => kg}} when is_number(kg) <- body["progress"] || %{},
        {:ok, date} <- [Date.from_iso8601(day)] do
      {date, kg}
    end
    |> Enum.sort_by(&elem(&1, 0), Date)
  end

  @doc """
  The direction of the last four weeks: `:now` in kg, `:weekly` in kg a week.
  Nil until there are six weigh-ins over two weeks, the last one recent.
  """
  def trend(body, %Date{} = today) do
    points = for {date, _} = p <- weights(body), Date.diff(today, date) in 0..(@window - 1), do: p

    with [{first, _} | _] when length(points) >= 6 <- points,
         {last, _} = List.last(points),
         true <- Date.diff(last, first) >= 14 and Date.diff(today, last) <= 10 do
      {level, slope} = fit(points, last, fn _ -> 1.0 end)
      %{now: level, weekly: slope * 7, from: first, to: last, count: length(points)}
    else
      _ -> nil
    end
  end

  @doc """
  A smooth line through the weigh-ins, one value for each of their dates. Each
  value is a straight line fitted on the days around it, so the last one does
  not lag behind as an average would.
  """
  def line(points) do
    for {date, _} <- points do
      near = fn other ->
        distance = abs(Date.diff(other, date)) / 15
        if distance < 1, do: :math.pow(1 - :math.pow(distance, 3), 3), else: 0.0
      end

      {level, _} = fit(points, date, near)
      {date, level}
    end
  end

  # Weighted least squares: the value at `at` and the change for each day.
  defp fit(points, at, weight) do
    rows = for {date, kg} <- points, w = weight.(date), w > 0, do: {Date.diff(date, at), kg, w}
    total = rows |> Enum.map(&elem(&1, 2)) |> Enum.sum()
    x = Enum.sum(for {x, _, w} <- rows, do: x * w) / total
    y = Enum.sum(for {_, y, w} <- rows, do: y * w) / total
    spread = Enum.sum(for {xi, _, w} <- rows, do: w * (xi - x) * (xi - x))

    slope =
      if spread > 0.5,
        do: Enum.sum(for {xi, yi, w} <- rows, do: w * (xi - x) * (yi - y)) / spread,
        else: 0.0

    {y - slope * x, slope}
  end

  @doc """
  Daily averages of what was eaten on the days logged in full. A meal out has
  no known energy, so its day does not count. Fibre and salt are declared by
  most labels only: they are a lower bound.
  """
  def intake(body, foods, recipes, %Date{} = today, days \\ @window) do
    average(
      for i <- 0..(days - 1),
          day = day(body, foods, recipes, Date.add(today, -i)),
          day.full?,
          do: day.totals
    )
  end

  @doc "The average of each value over some days, with how many they are. Nil for none."
  def average([]), do: nil

  def average(totals) do
    count = length(totals)
    sums = Enum.reduce(totals, fn day, acc -> Map.merge(acc, day, fn _, a, b -> a + b end) end)
    sums |> Map.new(fn {key, total} -> {key, total / count} end) |> Map.put(:days, count)
  end

  @doc """
  What the diary knows of one day:

    * `:meals`, each slot as `:eaten`, `:skipped` or `:unknown`
    * `:totals`, the energy and nutrients of the meals logged and of the extras
    * `:full?`, whether the whole day is logged, so that the totals can be averaged
  """
  def day(body, foods, recipes, %Date{} = date) do
    week = Kitchen.week_id(date)
    weekday = Date.day_of_week(date) - 1
    meals = Kitchen.meals(body, week)

    states =
      for slot <- Kitchen.slots() do
        meal = meals[Kitchen.key({weekday, slot})]

        state =
          cond do
            is_map(meal) and meal["done"] == true -> :eaten
            Kitchen.meal_mode(body, week, {weekday, slot}) == "skip" -> :skipped
            true -> :unknown
          end

        {slot, state, meal}
      end

    start = Map.merge(Extras.totals(body, date), %{fiber: 0.0, salt: 0.0})

    totals =
      for {_, :eaten, meal} <- states, not Extras.free?(meal), reduce: start do
        acc ->
          items =
            Map.filter(Kitchen.items(meal, recipes), fn {id, _} -> is_map_key(foods, id) end)

          foods
          |> Planner.totals(items)
          |> Map.take(~w(kcal protein carbs fat)a)
          |> Map.merge(%{fiber: sum(foods, items, "fiber"), salt: sum(foods, items, "salt")})
          |> Map.merge(acc, fn _, a, b -> a + b end)
      end

    states = Map.new(states, fn {slot, state, _} -> {slot, state} end)

    %{
      meals: states,
      totals: totals,
      full?: :unknown not in Map.values(states) and :eaten in Map.values(states)
    }
  end

  defp sum(foods, items, field) do
    for {id, qty} <- items, value = foods[id][field], is_number(value), reduce: 0.0 do
      total -> total + value * qty / 100
    end
  end

  @doc """
  The one correction the last four weeks justify, or why there is none:

    * `{:change, %{kcal, from, used, delta}}`
    * `{:steady, %{used}}` when the plan already works
    * `{:wait, reason}` with `:weights` or `:diary` when data are missing,
      `:agreed` when the values come from a professional, or `{:corrected, date}`
      until the weeks after the last correction can speak
    * `{:odd, %{used}}` when the figures disagree too much to be trusted
    * `{:review, message}` when the profile needs a professional
  """
  def proposal(body, foods, recipes, %Date{} = today) do
    with %{} = plan <- body["plan"] || :none,
         :ok <- open(plan, today),
         {:profile, %{} = profile} <- {:profile, body["profile"]},
         {:trend, %{} = trend} <- {:trend, trend(body, today)},
         {:intake, %{days: days} = intake} when days >= 14 <-
           {:intake, intake(body, foods, recipes, today)},
         fields = Map.put(profile, "weight", Float.round(trend.now, 1)),
         {:ok, limits} <- Plan.limits(fields, measured: true) do
      used = intake.kcal - trend.weekly / 7 * @kcal_per_kg
      correct(plan, limits, used)
    else
      :none -> {:wait, :plan}
      {:closed, reason} -> {:wait, reason}
      {:profile, _} -> {:wait, :plan}
      {:trend, _} -> {:wait, :weights}
      {:intake, _} -> {:wait, :diary}
      {:error, message} -> {:review, message}
    end
  end

  # Values agreed elsewhere are never touched. Otherwise one correction at a
  # time: the next one waits for new weigh-ins and meals.
  defp open(%{"source" => "concordato"}, _), do: {:closed, :agreed}

  defp open(%{"source" => "andamento", "decided_on" => day} = plan, today) do
    until = day |> Date.from_iso8601!() |> Date.add(plan["review_days"] || 14)
    if Date.compare(today, until) == :lt, do: {:closed, {:corrected, until}}, else: :ok
  end

  defp open(_, _), do: :ok

  defp correct(plan, limits, used) do
    maintenance = plan["maintenance"] || limits["mantenimento"]
    current = plan["kcal"]
    # The distance from the energy used that the plan had decided.
    wanted = used + (current - maintenance)
    step = (wanted - current) |> max(-@most) |> min(@most)
    kcal = round((current + step) / 10) * 10
    kcal = kcal |> max(limits["kcal_min"]) |> min(limits["kcal_max"])

    cond do
      abs(used - limits["mantenimento"]) > limits["mantenimento"] * 0.25 ->
        {:odd, %{used: round(used)}}

      abs(kcal - current) < @least ->
        {:steady, %{used: round(used)}}

      true ->
        {:change, %{kcal: kcal, from: current, used: round(used), delta: kcal - current}}
    end
  end

  @doc "How often each dish was cooked in the last weeks, the usual ones first."
  def dishes(body, recipes, %Date{} = today, days \\ 56) do
    body
    |> cooked(recipes, Date.add(today, 1 - days), days)
    |> Enum.frequencies()
    |> Enum.map(fn {{id, name}, count} -> %{id: id, name: name, count: count} end)
    |> Enum.sort_by(&{-&1.count, &1.name})
  end

  @doc "The lunches and dinners logged from a date, as `{id, name}`, one for each meal."
  def cooked(body, recipes, %Date{} = from, days) do
    for {_, slot, meal} <- Kitchen.window(body, from, days),
        slot in ~w(lunch dinner),
        meal["done"] == true and not Extras.free?(meal),
        %{"id" => id, "name" => name} <- [Kitchen.recipe(meal, recipes)],
        do: {id, name}
  end
end
