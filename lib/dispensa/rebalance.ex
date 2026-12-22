defmodule Dispensa.Rebalance do
  @moduledoc """
  Suggest how to adjust the rest of a day after an unplanned meal was logged.

  Only meals after the last logged one can change, and never pinned meals or
  past days. The result is a preview: nothing is saved until it is confirmed.
  """
  alias Dispensa.{
    Costs,
    DynamicRecipes,
    Kitchen,
    Menu,
    Pairings,
    Plan,
    Planner,
    Stock,
    Taste,
    Times
  }

  @slots Kitchen.slots()
  # The daily tolerances the weekly planner uses for each nutrient.
  @tolerance %{kcal: 0.055, protein: 0.13, carbs: 0.23, fat: 0.30}

  @doc "Slots that may still change on `date`, in the order they are eaten."
  def open_slots(body, date, today) do
    meals = day_meals(body, date)
    last = last_logged(meals)

    if Date.compare(date, today) == :lt or is_nil(last) do
      []
    else
      week = Kitchen.week_id(date)
      day = Date.day_of_week(date) - 1

      for slot <- Enum.drop(@slots, last + 1),
          !meals[slot]["done"] and !meals[slot]["pin"],
          not Times.closed?(Kitchen.meal_mode(body, week, {day, slot})),
          do: slot
    end
  end

  @doc """
  Compare the planned day with a replanned one. Returns the kitchen body to
  save on confirmation, or `:none`, `:balanced` or `:unavailable`.
  """
  def propose(body, date, foods, recipes, today, stock_only \\ false) do
    slots = open_slots(body, date, today)
    recipes = Map.merge(recipes, body["recipes"])
    before = day_totals(body, date, foods, recipes)
    deviation = deviation(before, body["targets"])

    cond do
      slots == [] ->
        {:error, :none}

      deviation <= 1 ->
        {:error, :balanced}

      true ->
        hints = Costs.planning(body, foods, Kitchen.week_id(date), today)
        next = replan(body, date, slots, foods, recipes, hints, stock_only)
        known = Map.merge(recipes, next["recipes"])
        total = day_totals(next, date, foods, known)
        rows = rows(body, next, date, slots, foods, known, hints)

        if rows != [] and deviation(total, body["targets"]) < deviation do
          {:ok,
           %{
             date: date,
             body: Kitchen.prune_dynamic_recipes(next),
             rows: rows,
             before: before,
             total: total,
             stock_only: stock_only,
             assumed: assumed(day_meals(body, date))
           }}
        else
          {:error, :unavailable}
        end
    end
  end

  # Reserve all the other meals of this day, including those which may end
  # up without a replacement. Never insert an empty key for a missing meal.
  defp replan(body, date, slots, foods, recipes, hints, true) do
    Enum.reduce(slots, body, fn slot, current ->
      plan(current, date, [slot], foods, recipes, hints, true)
    end)
  end

  defp replan(body, date, slots, foods, recipes, hints, false),
    do: plan(body, date, slots, foods, recipes, hints, false)

  # Plan this day alone: earlier or later days must not be made up for here.
  # A dish without an eligible replacement stays as it was.
  defp plan(body, date, slots, foods, recipes, hints, stock_only) do
    week = Kitchen.week_id(date)
    day = Date.day_of_week(date) - 1
    meals = day_meals(body, date)
    known = Map.merge(recipes, body["recipes"])

    stock =
      if stock_only do
        available(body["stock"], meals, slots, known, day, hints)
      else
        upcoming_balance(body, date, known, hints)
      end

    targets = body["targets"]

    {locks, snapshots} =
      for {slot, meal} <- meals, slot not in slots, reduce: {%{}, []} do
        {locks, snapshots} ->
          id = "rebalance-" <> slot

          recipe = %{
            "id" => id,
            "original_id" => meal["id"],
            "template" => known[meal["id"]]["template"],
            "slots" => [],
            "items" => Kitchen.items(meal, known)
          }

          {Map.put(locks, {day, slot}, id), [recipe | snapshots]}
      end

    opts =
      %{
        kcal: targets["kcal"],
        protein: targets["protein"],
        carbs: targets["carbs"],
        fat: targets["fat"],
        salt: targets["salt"],
        fiber: targets["fiber"],
        gluten: Map.get(targets, "gluten", true),
        adaptive: targets["set"] == true,
        pizza: targets["pizza"],
        ratings: body["ratings"],
        recipe_ratings: body["recipe_ratings"],
        use_whole: body["use_whole"] || %{},
        taste: Taste.build(body, recipes, foods, week),
        stores: body["stores"],
        stock: stock,
        requested: Enum.map(slots, &{day, &1}),
        locks: locks,
        consumed_keys: for({key, _} <- locks, stock_only or meals[elem(key, 1)]["done"], do: key),
        avoid: neighbours(body, date, slots),
        seed: body["weeks"][week]["seed"]
      }
      |> Map.merge(hints)

    times = Map.new(slots, &{{day, &1}, Kitchen.meal_mode(body, week, {day, &1})})

    {plan, recipes} =
      if stock_only do
        # One slot at a time, so its limit is the only one that applies.
        limit = times |> Map.values() |> Enum.map(&Times.limit/1) |> Enum.min()

        opts =
          Map.merge(opts, %{
            stock_only: true,
            max_total: limit,
            modes: Map.new(times, fn {key, _} -> {key, "any"} end)
          })

        recipes = DynamicRecipes.expand(recipes, foods, %{body | "stock" => stock}, true, opts)
        {Planner.portion_plan(foods, Map.values(recipes) ++ snapshots, opts), recipes}
      else
        opts =
          opts
          |> Map.merge(Plan.options(body, foods))
          |> Map.merge(%{
            minutes: Map.new(times, fn {key, time} -> {key, Times.limit(time)} end),
            modes: Map.new(times, fn {key, _} -> {key, "any"} end),
            pairings: Pairings.table(),
            month: date.month
          })

        recipes = DynamicRecipes.expand(recipes, foods, %{body | "stock" => stock}, false, opts)
        result = Menu.plan(foods, Map.values(recipes) ++ snapshots, opts)
        {result.meals, Map.merge(recipes, result.recipes)}
      end

    for slot <- slots,
        serving = plan[{day, slot}],
        serving.id != meals[slot]["id"] or serving.items != Kitchen.items(meals[slot], known),
        reduce: body do
      acc ->
        recipe = recipes[serving.id]
        meal = Kitchen.planned_meal(recipe, serving, stock_only)

        acc
        |> put_in(["weeks", week, "meals", Kitchen.key({day, slot})], meal)
        |> DynamicRecipes.remember(recipe)
    end
  end

  # What the other upcoming meals of the week already need.
  defp upcoming_balance(body, date, recipes, hints) do
    monday = Date.beginning_of_week(date)

    balance =
      for i <- hints.first_day..6,
          other = Date.add(monday, i),
          other != date,
          {_, meal} <- day_meals(body, other),
          !meal["done"],
          reduce: Stock.new(body["stock"]) do
        acc -> Stock.reserve(acc, Kitchen.items(meal, recipes), i, hints)
      end

    Stock.on_day(balance.left, Date.day_of_week(date) - 1, hints)
  end

  # Logged meals have already been taken out of the pantry.
  defp available(stock, meals, changes, recipes, day, hints) do
    balance =
      for {slot, meal} <- meals, slot not in changes, !meal["done"], reduce: Stock.new(stock) do
        acc -> Stock.reserve(acc, Kitchen.items(meal, recipes), day, hints)
      end

    Stock.on_day(balance.left, day, hints)
  end

  # Do not repeat a dish from the day before or after, unless it was already here.
  defp neighbours(body, date, slots) do
    near =
      for step <- [-1, 1], {_, meal} <- day_meals(body, Date.add(date, step)), do: meal["id"]

    meals = day_meals(body, date)
    Map.new(slots, &{{Date.day_of_week(date) - 1, &1}, near -- [meals[&1]["id"]]})
  end

  # Up to 1 when the whole day is about as close as the planner tolerates.
  defp deviation(totals, targets) do
    for {key, tolerance} <- @tolerance, target = targets[to_string(key)], reduce: 0 do
      sum -> sum + ((totals[key] - target) / max(target * tolerance, 1)) ** 2
    end
  end

  defp day_meals(body, date) do
    meals = Kitchen.meals(body, Kitchen.week_id(date))
    day = Date.day_of_week(date) - 1
    for slot <- @slots, meal = meals[Kitchen.key({day, slot})], into: %{}, do: {slot, meal}
  end

  defp last_logged(meals) do
    @slots
    |> Enum.with_index()
    |> Enum.filter(fn {slot, _} -> meals[slot]["done"] end)
    |> Enum.map(&elem(&1, 1))
    |> Enum.max(fn -> nil end)
  end

  # Earlier meals that were never logged still count as planned.
  defp assumed(meals) do
    for slot <- Enum.take(@slots, last_logged(meals)),
        meal = meals[slot],
        !meal["done"],
        do: slot
  end

  defp day_totals(body, date, foods, recipes),
    do: Planner.totals(foods, Kitchen.sum(day_meals(body, date), recipes))

  defp rows(body, next, date, slots, foods, recipes, hints) do
    old = day_meals(body, date)
    new = day_meals(next, date)
    day = Date.day_of_week(date) - 1
    changes = Enum.filter(slots, &(old[&1] != new[&1]))
    stock = available(body["stock"], new, changes, recipes, day, hints)

    {rows, _} =
      Enum.map_reduce(changes, stock, fn slot, stock ->
        items = Kitchen.items(new[slot], recipes)
        %{left: left, needed: needed} = Stock.reserve(Stock.new(stock), items, day, hints)
        missing = for {id, _} <- needed, do: foods[id]["name"]
        previous = Kitchen.items(old[slot], recipes)

        {%{
           slot: slot,
           before: summary(old[slot], previous, foods, recipes),
           after: summary(new[slot], items, foods, recipes),
           items: items,
           missing: Enum.sort(missing)
         }, left}
      end)

    rows
  end

  defp summary(meal, items, foods, recipes),
    do: %{
      name: Kitchen.recipe(meal, recipes)["name"] || "Pasto da scegliere",
      totals: Planner.totals(foods, items)
    }
end
