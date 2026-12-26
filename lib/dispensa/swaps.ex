defmodule Dispensa.Swaps do
  @moduledoc """
  One product of the coming days replaced by another in every dish that uses
  it. Asked for at the shop, when something is missing, or suggested once a
  week when it brings the averages closer to the plan.
  """
  alias Dispensa.{Bands, Dishes, Kitchen, Pieces, Planner, Stores, Substitutions, Times}

  @doc "The dishes still to eat that use a product, as `{date, slot, meal}`."
  def uses(body, recipes, today, days, id) do
    for {date, slot, meal} <- Kitchen.window(body, today, days),
        meal["done"] != true,
        is_map_key(Kitchen.items(meal, recipes), id),
        do: {date, slot, meal}
  end

  @doc """
  What can take its place in all of those dishes, best first. A product that
  clashes with one of them is left out.
  """
  def options(kitchen, recipes, today, days, id, limit \\ 6) do
    kitchen = if is_map_key(kitchen, :likes), do: kitchen, else: Pieces.prepare(kitchen)

    lists =
      for {date, slot, meal} <- uses(kitchen.body, recipes, today, days, id) do
        kitchen
        |> Map.merge(%{
          minutes: Times.limit(time(kitchen.body, date, slot)),
          month: date.month,
          place: {date, slot},
          recipe: recipes[meal["id"]],
          limit: 40
        })
        |> Pieces.alternatives(Kitchen.items(meal, recipes), id)
      end

    case lists do
      [] ->
        []

      [first | rest] ->
        for option <- first,
            others = Enum.map(rest, &Enum.find(&1, fn o -> o.id == option.id end)),
            Enum.all?(others),
            covered?(kitchen, recipes, today, days, id, option) do
          total = Enum.sum(Enum.map([option | others], & &1.score))
          Map.put(option, :score, total / (length(others) + 1))
        end
        |> Enum.sort_by(&{-&1.score, &1.id})
        |> Enum.take(limit)
        |> Enum.map(&Map.put(&1, :note, note(kitchen, recipes, today, days, id, &1.id)))
    end
  end

  # A portion can fit every dish separately and still be short for the
  # whole list. Preview the same swap, including a second lunch just beyond
  # the window, and let the basket account for existing uses and expiries.
  defp covered?(%{body: body, foods: foods}, recipes, today, days, old, option) do
    if Stores.stock_only?(option.food, body["stores"]) do
      last = Date.add(today, days - 1)

      doubled =
        Enum.any?(uses(body, recipes, last, 1, old), fn {date, slot, _} ->
          Kitchen.replaces_lunch?(body, date, slot)
        end)

      after_swap = apply(body, foods, recipes, today, days, old, option.id)

      basket =
        Kitchen.basket(after_swap, foods, recipes, today, if(doubled, do: days + 1, else: days))

      not Enum.any?(basket.rows, &(&1.id == option.id))
    else
      true
    end
  end

  @doc "«abbinamento da verificare» when a swap puts an untried tofu in a dish, else nil."
  def note(kitchen, recipes, today, days, old, new) do
    Enum.find_value(uses(kitchen.body, recipes, today, days, old), fn {_, slot, meal} ->
      items = Kitchen.items(meal, recipes)
      recipe = dish(kitchen.body, recipes, meal)
      Substitutions.note(recipe, items, old, new, kitchen.foods, slot)
    end)
  end

  # A swap nobody asked for needs an approved recipe in every dish it changes.
  defp proven?(kitchen, recipes, today, days, old, new) do
    Enum.all?(uses(kitchen.body, recipes, today, days, old), fn {_, slot, meal} ->
      items = Kitchen.items(meal, recipes)
      recipe = dish(kitchen.body, recipes, meal)

      case Substitutions.in_dish(recipe, items, old, new, kitchen.foods, slot, kitchen[:corpus]) do
        nil -> true
        result -> result.status == :confirmed
      end
    end)
  end

  defp dish(body, recipes, meal), do: body["recipes"][meal["id"]] || recipes[meal["id"]]

  defp time(body, date, slot),
    do: Kitchen.meal_mode(body, Kitchen.week_id(date), {Date.day_of_week(date) - 1, slot})

  @doc "Replace a product in the coming dishes. Pinned dishes change too: the person asked."
  def apply(body, foods, recipes, today, days, old, new) do
    kitchen = %{body: body, foods: foods}

    for {date, slot, _} <- uses(body, recipes, today, days, old), reduce: body do
      body ->
        known = Map.merge(recipes, body["recipes"] || %{})
        key = Kitchen.key({Date.day_of_week(date) - 1, slot})
        meal = Kitchen.meals(body, Kitchen.week_id(date))[key]
        items = Kitchen.items(meal, known)

        # A lunch cooked the evening before changes together with its dinner.
        if is_map_key(items, old) do
          items = Pieces.replace(kitchen, items, old, new)
          Dishes.put(body, date, slot, items, foods, known, pin: meal["pin"] == true)
        else
          body
        end
    end
  end

  # -------------------------------------------------------------- suggestion

  @reasons [
    # kind, field, smallest daily change worth a mention
    {:salt, "salt", 0.3},
    {:fiber, "fiber", 2.0},
    {:protein, "protein", 5.0}
  ]

  @doc """
  The one swap worth trying this week, or nil: it lowers salt when it is above
  the target, raises fibre or protein when they are below, or brings in
  something never tried that goes well with the rest.
  """
  def suggestion(kitchen, recipes, today, days, ids) do
    kitchen = Pieces.prepare(kitchen)
    averages = averages(kitchen, recipes, today, days)

    candidates =
      for id <- ids,
          food = kitchen.foods[id],
          Bands.info(food).band in ~w(P V B U),
          option <- options(kitchen, recipes, today, days, id, 12),
          option.score > 0,
          proven?(kitchen, recipes, today, days, id, option.id),
          uses = uses(kitchen.body, recipes, today, days, id),
          gain = gain(kitchen, recipes, days, id, option.id, uses, averages),
          do:
            Map.merge(gain, %{old: id, new: option.id, meals: length(uses), score: option.score})

    candidates
    |> Enum.sort_by(&{-&1.weight, -&1.score, &1.new})
    |> List.first()
  end

  defp gain(kitchen, recipes, days, old, new, uses, averages) do
    found =
      for {kind, field, least} <- @reasons,
          needed?(kind, averages, kitchen.body),
          change = change(kitchen, recipes, days, old, new, uses, field),
          good = if(kind == :salt, do: -change, else: change),
          good >= least do
        before = averages[field]
        %{kind: kind, weight: good / least, before: before, after: before + change}
      end

    cond do
      found != [] ->
        Enum.max_by(found, & &1.weight)

      novel?(kitchen.body, new) and different?(kitchen.foods, old, new) ->
        %{kind: :new, weight: 0.5, before: nil, after: nil}

      true ->
        nil
    end
  end

  # Another brand of the same thing is no novelty.
  defp different?(foods, old, new) do
    [a, b] = for id <- [old, new], do: foods[id] |> Bands.name(Bands.info(foods[id])) |> words()
    MapSet.disjoint?(a, b)
  end

  defp words(name) do
    for word <- name |> String.downcase() |> String.split(~r/[^\p{L}]+/u, trim: true),
        String.length(word) > 3,
        into: MapSet.new(),
        do: String.slice(word, 0, 5)
  end

  # One salty day is not a reason, a week well above the reference is.
  defp needed?(:salt, averages, _), do: averages["salt"] > 5.5
  defp needed?(:fiber, averages, _), do: averages["fiber"] < 30

  defp needed?(:protein, averages, body),
    do: averages["protein"] < (body["targets"]["protein"] || 0) - 3

  # Daily difference, and only when both labels declare the value.
  defp change(kitchen, recipes, days, old, new, uses, field) do
    a = kitchen.foods[old][field]
    b = kitchen.foods[new][field]

    if is_number(a) and is_number(b) do
      total =
        for {_, _, meal} <- uses, reduce: 0.0 do
          total ->
            items = Kitchen.items(meal, recipes)
            after_swap = Pieces.replace(kitchen, items, old, new)
            total + (b * (after_swap[new] || 0) - a * items[old]) / 100
        end

      total / days
    end
  end

  defp novel?(body, id) do
    is_nil(body["ratings"][id]) and (body["stock"][id] || 0) <= 0 and
      not Enum.any?(body["weeks"], fn {_, week} ->
        Enum.any?(week["meals"], fn {_, meal} -> is_map_key(meal["used"] || %{}, id) end)
      end)
  end

  @doc "Daily averages of the dishes still planned, from the values that are declared."
  def averages(kitchen, recipes, today, days) do
    meals = Kitchen.window(kitchen.body, today, days)
    count = meals |> Enum.map(&elem(&1, 0)) |> Enum.uniq() |> length() |> max(1)

    for field <- ~w(salt fiber protein), into: %{} do
      total =
        for {_, _, meal} <- meals,
            {id, qty} <- Kitchen.items(meal, recipes),
            value = kitchen.foods[id][field],
            is_number(value),
            reduce: 0.0,
            do: (total -> total + value * qty / 100)

      {field, total / count}
    end
  end

  @doc "Whether the products of a dish are all still suggestible."
  def suggestible?(items, foods),
    do: Enum.all?(items, fn {id, _} -> foods[id] && Planner.suggestible_food?(id, foods[id]) end)
end
