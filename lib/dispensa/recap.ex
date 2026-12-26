defmodule Dispensa.Recap do
  @moduledoc """
  One week of the diary, told without AI: what was eaten each day next to the
  plan, the averages of the days logged in full and at most one thing to try
  next week.

  A day is logged in full by the rule of `Dispensa.Balance`, and only those days
  enter the averages. A meal out with nothing written has no known energy. The
  targets are those of the plan in use now, for past weeks too.

  Salt is a soft limit, as who trains may need more of it: it is reported and
  never turned into advice.
  """
  alias Dispensa.{Balance, Costs, Extras, Kitchen, Plan}

  # A day is close to the plan within this share of its energy target.
  @near 0.10
  # Protein and fibre are worth a word below this share of their target.
  @short 0.90
  # Days logged in full that an average needs before it says something.
  @enough 3
  # Extras declare no fibre: above this share of the energy the average says little.
  @unknown_fibre 0.15
  # Times a meal has to be missing in a week to be worth a word.
  @often 2
  # Votes from «Ogni tanto» up are worth showing, from «Spesso» up repeating.
  @liked 3
  @loved 4

  @doc "The share of the energy target within which a day is close to the plan."
  def near, do: @near

  @doc """
  The week that starts on `monday`, seen from `today`:

    * `:days`, seven of them: `:state` is `:full`, `:partial`, `:empty` or
      `:future`; `:kcal` and `:protein` are what the diary holds, `:target` the
      plan of that day, `:missing` the meals without a mark and `:near?` is set
      for the full days only
    * `:full` and `:near`, how many days are logged in full and close to the plan
    * `:average`, over the full days, or nil
    * `:weight`, the change in kg of the background weight, or nil
    * `:dishes` and `:new_dishes`, different lunches and dinners, and those never
      logged before; the latter is nil without an earlier diary
    * `:best`, the dish of the week with the highest vote, or nil
    * `:extras`, their number and energy
    * `:spent`, cents of the receipts of the week, or nil
    * `:advice`, one of `{:protein | :fiber | :meal | :repeat, facts}`, or nil
    * `:logged?`, whether the diary holds anything at all for the week
  """
  def week(body, foods, recipes, %Date{} = monday, %Date{} = today) do
    days = for i <- 0..6, do: day(body, foods, recipes, Date.add(monday, i), today)
    full = Enum.filter(days, &(&1.state == :full))
    dishes = Balance.cooked(body, recipes, monday, 7) |> Enum.uniq()
    extras = for d <- days, d.state != :future, e <- Extras.on(body, d.date), do: e

    recap = %{
      monday: monday,
      sunday: Date.add(monday, 6),
      today: today,
      current?: Date.beginning_of_week(today) == monday,
      days: days,
      logged?: Enum.any?(days, & &1.logged?),
      full: length(full),
      near: Enum.count(full, & &1.near?),
      average: average(full),
      weight: weight(body, monday, today),
      dishes: length(dishes),
      new_dishes: new_dishes(body, dishes, monday),
      best: best(body, dishes),
      extras: %{count: length(extras), kcal: Extras.total(extras).kcal},
      spent: Costs.spent(body, monday)
    }

    Map.put(recap, :advice, advice(recap))
  end

  @doc """
  The week to show first: the current one once it has three full days, otherwise
  the previous one if the diary holds anything of it, otherwise nil.
  """
  def latest(body, foods, recipes, %Date{} = today) do
    monday = Date.beginning_of_week(today)
    this = week(body, foods, recipes, monday, today)

    if this.full >= @enough do
      this
    else
      previous = week(body, foods, recipes, Date.add(monday, -7), today)
      if previous.logged?, do: previous
    end
  end

  # ------------------------------------------------------------------ days

  defp day(body, foods, recipes, date, today) do
    target = Plan.target(body, date)

    base = %{
      date: date,
      target: target.kcal,
      protein_target: target.protein,
      fiber_target: target.fiber,
      kcal: 0,
      protein: 0,
      totals: nil,
      missing: [],
      near?: nil,
      logged?: false,
      extras_kcal: 0
    }

    if Date.after?(date, today) do
      Map.put(base, :state, :future)
    else
      day = Balance.day(body, foods, recipes, date)
      extras = Extras.on(body, date)
      logged? = extras != [] or :eaten in Map.values(day.meals)
      missing = missing(body, date, day)

      state =
        cond do
          day.full? -> :full
          logged? or Enum.any?(missing, & &1.out?) -> :partial
          true -> :empty
        end

      %{
        base
        | kcal: day.totals.kcal,
          protein: day.totals.protein,
          totals: day.totals,
          missing: missing,
          logged?: logged?,
          near?: if(day.full?, do: abs(day.totals.kcal - target.kcal) <= @near * target.kcal),
          extras_kcal: Extras.total(extras).kcal
      }
      |> Map.put(:state, state)
    end
  end

  defp missing(body, date, day) do
    week = Kitchen.week_id(date)
    weekday = Date.day_of_week(date) - 1
    meals = Kitchen.meals(body, week)
    usual = Kitchen.weekly_modes(body)

    for slot <- Kitchen.slots(), day.meals[slot] == :unknown do
      %{
        slot: slot,
        after_dinner?: Kitchen.after_dinner?(meals[Kitchen.key({weekday, slot})]),
        out?: Kitchen.meal_mode(body, week, {weekday, slot}) == "out",
        usual_out?: usual[{weekday, slot}] == "out"
      }
    end
  end

  # ----------------------------------------------------------------- figures

  defp average([]), do: nil

  defp average(full) do
    full
    |> Enum.map(& &1.totals)
    |> Balance.average()
    |> Map.merge(%{
      target_kcal: mean(full, & &1.target),
      target_protein: mean(full, & &1.protein_target),
      target_fiber: mean(full, & &1.fiber_target),
      extras_kcal: mean(full, & &1.extras_kcal)
    })
  end

  defp mean(list, value), do: Enum.sum(Enum.map(list, value)) / length(list)

  # The line through the weigh-ins, from the Monday to the last measure of the
  # week. It needs the trend of `Balance`, a measure on each side of the week's
  # start and one late enough to say something of the week.
  defp weight(body, monday, today) do
    finish = Enum.min([Date.add(monday, 6), today], Date)

    with %{} <- Balance.trend(body, finish) do
      points =
        for {date, _} = p <- Balance.weights(body), Date.diff(finish, date) in 0..34, do: p

      line = Balance.line(points)
      {last, level} = List.last(line)

      with true <- Date.diff(last, monday) >= 3,
           start when is_number(start) <- at(line, monday) do
        level - start
      else
        _ -> nil
      end
    end
  end

  # The line at a date, between the two measures around it.
  defp at(line, date) do
    {before, later} = Enum.split_while(line, fn {day, _} -> not Date.after?(day, date) end)

    with {from, a} <- List.last(before),
         [{to, b} | _] <- later do
      a + (b - a) * Date.diff(date, from) / Date.diff(to, from)
    else
      _ -> nil
    end
  end

  defp new_dishes(body, dishes, monday) do
    first = Kitchen.week_id(monday)

    before =
      for {week, %{"meals" => meals}} <- body["weeks"] || %{},
          week < first,
          {key, %{"done" => true, "id" => id} = meal} <- meals,
          String.ends_with?(key, ["lunch", "dinner"]) and not Extras.free?(meal),
          into: MapSet.new(),
          do: id

    if MapSet.size(before) > 0,
      do: Enum.count(dishes, fn {id, _} -> not MapSet.member?(before, id) end)
  end

  defp best(body, dishes) do
    ratings = body["recipe_ratings"] || %{}

    for({id, name} <- dishes, vote = ratings[id], is_integer(vote) and vote >= @liked) do
      %{id: id, name: name, vote: vote}
    end
    |> Enum.sort_by(&{-&1.vote, &1.name})
    |> List.first()
  end

  # ------------------------------------------------------------------ advice

  # One thing at most, the most useful first.
  defp advice(recap),
    do: protein(recap) || fiber(recap) || meal(recap) || repeat(recap)

  defp protein(%{average: %{days: days} = a, days: all}) when days >= @enough do
    if a.protein < @short * a.target_protein do
      lowest = all |> Enum.filter(&(&1.state == :full)) |> Enum.min_by(& &1.protein)

      {:protein,
       %{
         days: days,
         average: a.protein,
         target: a.target_protein,
         lowest: lowest.date,
         value: lowest.protein
       }}
    end
  end

  defp protein(_), do: nil

  defp fiber(%{average: %{days: days} = a}) when days >= @enough do
    if a.fiber < @short * a.target_fiber and a.extras_kcal <= @unknown_fibre * a.kcal,
      do: {:fiber, %{days: days, average: a.fiber, target: a.target_fiber}}
  end

  defp fiber(_), do: nil

  # A day with nothing at all was not logged: it says nothing of one meal. Today
  # is not over, and a meal out of the usual week is already known.
  defp meal(%{days: days, today: today}) do
    gaps =
      for d <- days,
          Date.before?(d.date, today),
          m <- d.missing,
          d.logged? or m.out?,
          not m.usual_out?,
          do: {m.slot, d.date, m.out?}

    gaps
    |> Enum.group_by(&elem(&1, 0))
    |> Enum.filter(fn {_, list} -> length(list) >= @often end)
    |> Enum.sort_by(fn {slot, list} ->
      {-length(list), Enum.find_index(~w(dinner lunch breakfast snack), &(&1 == slot))}
    end)
    |> case do
      [{slot, list} | _] ->
        {:meal,
         %{
           slot: slot,
           dates: Enum.map(list, &elem(&1, 1)),
           out: Enum.count(list, &elem(&1, 2))
         }}

      [] ->
        nil
    end
  end

  defp repeat(%{best: %{vote: vote} = best}) when vote >= @loved, do: {:repeat, best}
  defp repeat(_), do: nil
end
