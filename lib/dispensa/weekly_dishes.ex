defmodule Dispensa.WeeklyDishes do
  @moduledoc """
  One recipe and its portions per weekday and meal, private to the kitchen.
  A weekly choice is applied before planning, never recorded as eaten. A pin
  on a particular date, on the other hand, belongs only to that occurrence.
  """
  alias Dispensa.{Kitchen, Planner, Times}

  def all(body), do: body["weekly_dishes"] || %{}

  # Older kitchens only stored a preference for pizza, without a recipe ID.
  # Reuse a pizza already chosen for that evening where possible. Never turn
  # the old owner's pre-consultation defaults into a new kitchen's choices.
  def migrate(%{"targets" => %{"pizza" => enabled} = targets} = body) do
    body = put_in(body, ["targets"], Map.delete(targets, "pizza"))

    if enabled == true and targets["set"] == true and is_nil(all(body)["2-dinner"]) do
      recipes = Map.merge(Kitchen.catalog("recipes"), body["recipes"] || %{})

      saved =
        (body["weeks"] || %{})
        |> Enum.sort(:desc)
        |> Enum.find_value(fn {_, plan} ->
          meal = plan["meals"]["2-dinner"]
          recipe = recipes[meal["id"]]

          if recipe["pizza"] == true and !meal["ready"],
            do: %{"id" => recipe["id"], "items" => recipe["items"]}
        end)

      default =
        if Kitchen.weekly_modes(body)[{2, "dinner"}] == "15",
          do: "pizza-piadina",
          else: "pizza-rossa"

      rule = saved || %{"id" => default, "items" => recipes[default]["items"]}
      Map.put(body, "weekly_dishes", Map.put(all(body), "2-dinner", rule))
    else
      body
    end
  end

  def migrate(body), do: body

  def key(date, slot), do: Kitchen.key({Date.day_of_week(date) - 1, slot})

  def matches?(body, date, slot, meal, recipes) do
    rule = all(body)[key(date, slot)]
    is_map(rule) and rule["id"] == meal["id"] and rule["items"] == Kitchen.items(meal, recipes)
  end

  def remove(body, key), do: Map.put(body, "weekly_dishes", Map.delete(all(body), key))

  @doc "Use a recipe or a specific serving. Never copy a log, pin, or second portion."
  def put(body, {day, slot} = place, meal, foods, recipes, today) do
    known = Map.merge(body["recipes"] || %{}, recipes)
    rule = meal |> Map.take(~w(id proof pantry)) |> Map.put("items", Kitchen.items(meal, known))
    date = Date.add(today, Integer.mod(day - Date.day_of_week(today) + 1, 7))

    with true <- day in 0..6 and slot in Kitchen.slots(),
         true <- eligible?(body, rule, foods, known, date, slot) do
      key = Kitchen.key(place)
      next = Map.put(body, "weekly_dishes", Map.put(all(body), key, rule))
      # Existing menus change only in this cell, with the same constraints as
      # future menus. Keep the rest of each shopping list and day intact.
      updated =
        for {week, _} <- body["weeks"], week >= Kitchen.week_id(today), reduce: next do
          acc ->
            date = Date.add(Date.from_iso8601!(week), day)
            old = Kitchen.meals(acc, week)[key]
            mode = Kitchen.meal_mode(acc, week, place)

            if !old["pin"] && !old["done"] &&
                 applies?(acc, rule, foods, known, date, slot, mode, today) do
              Kitchen.put_meal(acc, date, slot, rule, known)
            else
              acc
            end
        end

      {:ok, updated}
    else
      _ ->
        {:error,
         "Questo piatto non è disponibile per il pasto scelto. Controlla prodotti, preferenze e attrezzatura."}
    end
  end

  @doc "Resolve eligible recipes for the optimiser, preserving all other locks."
  def locks(body, week, requested, times, locked, foods, recipes, today) do
    monday = Date.from_iso8601!(week)

    for {day, slot} = place <- requested,
        !Map.has_key?(locked, place),
        rule = all(body)[Kitchen.key(place)],
        date = Date.add(monday, day),
        applies?(body, rule, foods, recipes, date, slot, times[place], today) do
      {place, rule}
    end
  end

  defp applies?(body, rule, foods, recipes, date, slot, mode, today) do
    old = Kitchen.meals(body, Kitchen.week_id(date))[key(date, slot)]

    (is_nil(today) or not Date.before?(date, today)) and not Times.closed?(mode) and
      is_nil(old["ready"]) and not Kitchen.doubled?(body, date, slot) and
      eligible?(body, rule, foods, recipes, date, slot) and
      Planner.fits_total?(
        Times.needed(recipes[rule["id"]] || body["recipes"][rule["id"]]),
        Times.limit(mode)
      )
  end

  # Also check the exact products of a customised plate. Even an explicitly
  # chosen recipe cannot promote a personal-only product to an automatic menu.
  def eligible?(body, rule, foods, recipes, date, slot) do
    with %{} = recipe <- recipes[rule["id"]] || body["recipes"][rule["id"]],
         true <- slot in (recipe["slots"] || []),
         %{} = items when map_size(items) > 0 <- rule["items"] || recipe["items"] do
      checked = Map.merge(recipe, %{"items" => items, "proposed" => true, "mode" => "weekly"})

      Planner.suggestible?(checked, foods) and
        Kitchen.available?(body, checked, foods, {date, slot})
    else
      _ -> false
    end
  end
end
