defmodule Dispensa.Planner do
  @moduledoc """
  Deterministic, in-memory weekly menu planner.

  Keys are `{day, slot}` with Monday = 0. Locks (including actual meals) are
  immutable. Candidate filters apply to new meals only. An unavailable slot
  stays empty rather than reintroducing a rejected food.

  The optimizer uses coordinate descent: try all eligible replacements for
  one meal at a time, in a seeded order. Nutrients are scored both locally and
  across the whole week. The result is a suggestion, not an exact optimum.
  """

  alias Dispensa.Stores

  @zero %{kcal: 0.0, protein: 0.0, carbs: 0.0, fat: 0.0}
  @shares %{"breakfast" => 0.25, "lunch" => 0.31, "snack" => 0.14, "dinner" => 0.30}
  @slots for day <- 0..6, slot <- Map.keys(@shares), do: {day, slot}
  @defaults %{
    kcal: 2400,
    protein: 130,
    carbs: 290,
    fat: 80,
    ratings: %{},
    recipe_ratings: %{},
    modes: %{},
    locks: %{},
    pizza: true,
    seed: 0,
    avoid: %{},
    stock: %{},
    stock_only: false,
    stores: %{"preferred" => [], "strict" => false},
    consumed_keys: []
  }

  @doc "Calculate unrounded totals using each food's grams or millilitres per 100."
  def totals(foods, items) do
    Enum.reduce(items, @zero, fn {id, quantity}, sum ->
      food = Map.fetch!(foods, id)
      factor = quantity / 100

      %{
        kcal: sum.kcal + food["kcal"] * factor,
        protein: sum.protein + food["protein"] * factor,
        carbs: sum.carbs + food["carbs"] * factor,
        fat: sum.fat + food["fat"] * factor
      }
    end)
  end

  @doc """
  Return a map of slots to recipe IDs. Pass food and recipe ratings separately.
  `:avoid` maps slots to IDs to skip for this run, e.g. for a one-meal swap.
  To swap only one meal, lock all other slots.

  `:stock_only` checks each new portion against the pantry as it stands now.
  It does not reserve stock for future meals. `:consumed_keys` identifies
  logged locks that have already been deducted from the pantry.
  """
  def generate(foods, recipes, opts \\ %{}) do
    opts = Map.merge(@defaults, Map.new(opts))
    locks = Map.take(opts.locks, @slots)

    all =
      recipes
      |> Enum.filter(fn r -> Enum.all?(r["items"], fn {id, _} -> Map.has_key?(foods, id) end) end)
      |> Map.new(fn r -> {r["id"], prepare(r, foods, opts)} end)

    pinned =
      for {key, id} <- locks, meal = all[id], into: %{} do
        # Keep macros and preferences for consumed meals but skip their stock.
        {key, if(key in opts.consumed_keys, do: %{meal | items: %{}}, else: meal)}
      end

    domains =
      for key <- @slots,
          not Map.has_key?(locks, key),
          choices = eligible(Map.values(all), key, opts),
          choices != [],
          do: {key, choices}

    # On the first pass, target only the share represented by filled slots.
    # This also handles partial days when an entire category is unavailable.
    plan =
      Enum.reduce(0..4, pinned, fn pass, plan ->
        domains
        |> Enum.sort_by(fn {key, _} -> :erlang.phash2({opts.seed, pass, key}) end)
        |> Enum.reduce(plan, fn {key, choices}, plan ->
          context = context(Map.delete(plan, key), key)

          meal =
            Enum.min_by(choices, fn m ->
              {cost(m, context, key, foods, opts), m.id}
            end)

          Map.put(plan, key, meal)
        end)
      end)

    Map.merge(Map.new(plan, fn {k, m} -> {k, m.id} end), locks)
  end

  defp prepare(r, foods, opts) do
    ids = Map.keys(r["items"])
    elsewhere = Stores.outside_items(r["items"], foods, opts.stores["preferred"])
    votes = Enum.map(ids, &opts.ratings[&1])
    recipe_vote = opts.recipe_ratings[r["id"]]
    gluten = Enum.any?(ids, fn id -> foods[id]["gluten"] == true end)

    %{
      id: r["id"],
      slots: r["slots"] || [],
      mode: r["mode"],
      pizza: r["pizza"] == true,
      items: r["items"],
      macros: totals(foods, r["items"]),
      excluded: 1 in [recipe_vote | votes],
      fallback: 2 in [recipe_vote | votes],
      elsewhere: elsewhere,
      available:
        if(opts.stock_only,
          do:
            Enum.all?(r["items"], fn {id, quantity} -> Map.get(opts.stock, id, 0) >= quantity end),
          else: not opts.stores["strict"] or elsewhere == []
        ),
      preference:
        reward(recipe_vote) + Enum.sum(Enum.map(votes, &reward/1)) / max(length(ids), 1) -
          if(gluten, do: 0.9, else: 0.0)
    }
  end

  defp reward(5), do: 2.5
  defp reward(4), do: 1.4
  defp reward(nil), do: 0.12
  defp reward(_), do: 0.0

  defp eligible(meals, {_, slot} = key, opts) do
    avoid = Map.get(opts.avoid, key, [])
    mode = Map.get(opts.modes, key, "any")

    choices =
      Enum.filter(meals, fn m ->
        slot in m.slots and m.id not in avoid and not m.excluded and m.available and
          (mode in [nil, "any", m.mode] or (mode == "express" and m.mode == "instant"))
      end)

    choices = prefer(choices, &(not &1.fallback))

    if opts.pizza do
      prefer(choices, &(&1.pizza == (key == {2, "dinner"})))
    else
      choices
    end
  end

  defp prefer(items, condition) do
    case Enum.filter(items, condition) do
      [] -> items
      subset -> subset
    end
  end

  defp context(plan, {day, slot}) do
    share = @shares[slot]

    initial = %{
      daily: @zero,
      weekly: @zero,
      day_share: share,
      week_share: share,
      used: %{},
      repeats: %{},
      today: MapSet.new(),
      adjacent: MapSet.new()
    }

    Enum.reduce(plan, initial, fn {{d, s}, meal}, acc ->
      acc = %{
        acc
        | weekly: add(acc.weekly, meal.macros),
          week_share: acc.week_share + @shares[s],
          used: Map.merge(acc.used, meal.items, fn _, x, y -> x + y end),
          repeats: Map.update(acc.repeats, meal.id, 1, &(&1 + 1))
      }

      cond do
        d == day ->
          %{
            acc
            | daily: add(acc.daily, meal.macros),
              day_share: acc.day_share + @shares[s],
              today: MapSet.put(acc.today, meal.id)
          }

        abs(d - day) == 1 ->
          %{acc | adjacent: MapSet.put(acc.adjacent, meal.id)}

        true ->
          acc
      end
    end)
  end

  defp cost(m, c, key, foods, opts) do
    daily = nutrients(add(c.daily, m.macros), c.day_share, opts)
    weekly = nutrients(add(c.weekly, m.macros), c.week_share, opts)
    repeats = Map.get(c.repeats, m.id, 0)

    variety =
      0.65 * repeats * repeats +
        if(MapSet.member?(c.today, m.id), do: 16.0, else: 0.0) +
        if(MapSet.member?(c.adjacent, m.id), do: 2.0, else: 0.0)

    packs =
      Enum.reduce(m.items, 0.0, fn {id, amount}, sum ->
        previous = Map.get(c.used, id, 0) - Map.get(opts.stock, id, 0)
        benefit = min(amount, max(-previous, 0)) / max(amount, 1)
        pack = foods[id]["pack"]
        sum + 0.6 * (waste(previous + amount, pack) - waste(previous, pack)) - benefit
      end)

    # A small deterministic tie breaker also allows alternate weekly menus.
    jitter = :erlang.phash2({opts.seed, key, m.id}, 1000) / 2500
    # Charge a preference cost only for products that would need a purchase.
    trips =
      Enum.count(m.elsewhere, fn id ->
        Map.get(c.used, id, 0) + m.items[id] > Map.get(opts.stock, id, 0)
      end)

    daily + 5.0 * weekly + variety + packs - m.preference + jitter + 3.5 * trips
  end

  defp waste(used, pack) when is_number(pack) and pack > 0 and used > 0 do
    count = used / pack
    ceil(count) - count
  end

  defp waste(_, _), do: 0.0

  defp add(a, b) do
    %{
      kcal: a.kcal + b.kcal,
      protein: a.protein + b.protein,
      carbs: a.carbs + b.carbs,
      fat: a.fat + b.fat
    }
  end

  # Normalize by the amount of the week already assigned. A small miss is
  # tolerated daily; repeated misses in the same direction cost much more.
  defp nutrients(amount, share, target) do
    (square((amount.kcal - target.kcal * share) / max(target.kcal * 0.055, 1)) +
       square((amount.protein - target.protein * share) / max(target.protein * 0.13, 1)) +
       square((amount.carbs - target.carbs * share) / max(target.carbs * 0.23, 1)) +
       square((amount.fat - target.fat * share) / max(target.fat * 0.30, 1))) / max(share, 1)
  end

  defp square(x), do: x * x
end
