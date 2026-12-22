defmodule Dispensa.Rebalance do
  @moduledoc """
  Suggest how to adjust the rest of a day after an unplanned meal was logged.

  Only meals after the last logged one can change, and never pinned meals or
  past days. The result is a preview: nothing is saved until it is confirmed.
  """
  alias Dispensa.{Costs, DynamicRecipes, Kitchen, Planner}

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
      for slot <- Enum.drop(@slots, last + 1),
          meal = meals[slot],
          !meal["done"] and !meal["pin"],
          do: slot
    end
  end

  @doc """
  Compare the planned day with a replanned one. Returns the kitchen body to
  save on confirmation, or `:none`, `:balanced` or `:unavailable`.
  """
  def propose(body, date, foods, recipes, today, stock_only \\ false) do
    slots = open_slots(body, date, today)
    before = day_totals(body, date, foods, recipes)
    deviation = deviation(before, body["targets"])

    cond do
      slots == [] ->
        {:error, :none}

      deviation <= 1 ->
        {:error, :balanced}

      true ->
        next = replan(body, date, slots, foods, recipes, today, stock_only)
        known = Map.merge(recipes, next["recipes"])
        total = day_totals(next, date, foods, known)
        rows = rows(body, next, date, slots, foods, known)

        if rows != [] and deviation(total, body["targets"]) < deviation do
          {:ok,
           %{
             date: date,
             body: next,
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

  # Plan this day alone: earlier or later days must not be made up for here.
  # A dish without an eligible replacement stays as it was.
  defp replan(body, date, slots, foods, recipes, today, stock_only) do
    week = Kitchen.week_id(date)
    day = Date.day_of_week(date) - 1
    meals = day_meals(body, date)
    recipes = DynamicRecipes.expand(recipes, foods, body, stock_only)
    targets = body["targets"]

    {locks, snapshots} =
      for {slot, meal} <- meals, slot not in slots, reduce: {%{}, []} do
        {locks, snapshots} ->
          id = "rebalance-" <> slot
          recipe = %{"id" => id, "slots" => [], "items" => Kitchen.items(meal, recipes)}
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
        stores: body["stores"],
        stock: if(stock_only, do: body["stock"], else: free_stock(body, date, today, recipes)),
        stock_only: stock_only,
        requested: Enum.map(slots, &{day, &1}),
        locks: locks,
        consumed_keys: for({slot, meal} <- meals, meal["done"], do: {day, slot}),
        modes: Map.new(slots, &{{day, &1}, Kitchen.meal_mode(body, week, {day, &1})}),
        avoid: neighbours(body, date, slots),
        seed: body["weeks"][week]["seed"]
      }
      |> Map.merge(Costs.planning(body, foods, week, today))

    plan = Planner.portion_plan(foods, Map.values(recipes) ++ snapshots, opts)

    for slot <- slots, serving = plan[{day, slot}], reduce: body do
      acc ->
        recipe = recipes[serving.id]

        meal =
          if serving.items == recipe["items"],
            do: %{"id" => serving.id},
            else: %{"id" => serving.id, "items" => serving.items}

        acc
        |> put_in(["weeks", week, "meals", Kitchen.key({day, slot})], meal)
        |> DynamicRecipes.remember(recipe)
    end
  end

  # Leave aside what the other upcoming meals of the week already need.
  defp free_stock(body, date, today, recipes) do
    week = Kitchen.week_id(date)
    monday = Date.from_iso8601!(week)

    reserved =
      for i <- 0..6,
          other = Date.add(monday, i),
          other != date and Date.compare(other, today) != :lt,
          {_, meal} <- day_meals(body, other),
          !meal["done"],
          reduce: %{} do
        acc -> Kitchen.add(acc, Kitchen.items(meal, recipes))
      end

    Map.new(body["stock"], fn {id, qty} -> {id, max(qty - Map.get(reserved, id, 0), 0)} end)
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

  defp rows(body, next, date, slots, foods, recipes) do
    old = day_meals(body, date)
    new = day_meals(next, date)

    {rows, _} =
      Enum.flat_map_reduce(slots, body["stock"], fn slot, stock ->
        items = Kitchen.items(new[slot], recipes)
        missing = for {id, qty} <- items, Map.get(stock, id, 0) < qty, do: foods[id]["name"]
        left = Map.new(stock, fn {id, have} -> {id, max(have - Map.get(items, id, 0), 0)} end)
        previous = Kitchen.items(old[slot], recipes)

        if old[slot]["id"] == new[slot]["id"] and previous == items do
          {[], left}
        else
          {[
             %{
               slot: slot,
               before: summary(old[slot], previous, foods, recipes),
               after: summary(new[slot], items, foods, recipes),
               items: items,
               missing: Enum.sort(missing)
             }
           ], left}
        end
      end)

    rows
  end

  defp summary(meal, items, foods, recipes),
    do: %{name: recipes[meal["id"]]["name"], totals: Planner.totals(foods, items)}
end
