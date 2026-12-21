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

  alias Dispensa.{Barcode, Intake, Portions, Stores}

  @zero %{kcal: 0.0, protein: 0.0, carbs: 0.0, fat: 0.0}
  @shares %{"breakfast" => 0.25, "lunch" => 0.31, "snack" => 0.14, "dinner" => 0.30}
  @slots for day <- 0..6, slot <- Map.keys(@shares), do: {day, slot}
  @defaults %{
    kcal: 2400,
    protein: 130,
    carbs: 290,
    fat: 80,
    fiber: nil,
    salt: nil,
    adaptive: false,
    gluten: true,
    ratings: %{},
    recipe_ratings: %{},
    modes: %{},
    locks: %{},
    requested: @slots,
    pizza: true,
    seed: 0,
    avoid: %{},
    stock: %{},
    prices: %{},
    remaining: nil,
    first_day: 0,
    expiries: %{},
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
  `:requested` limits new proposals to the slots being edited. Locks outside
  that set still contribute to totals without filling unrelated empty slots.

  `:stock_only` checks each new portion against the pantry as it stands now.
  It does not reserve stock for future meals. `:consumed_keys` identifies
  logged locks that have already been deducted from the pantry.
  """
  def generate(foods, recipes, opts \\ %{}) do
    plan = portion_plan(foods, recipes, opts)

    Map.merge(
      Map.new(plan, fn {k, m} -> {k, m.id} end),
      Map.take(Map.new(opts)[:locks] || %{}, @slots)
    )
  end

  # New proposals only. Keep personal foods and recipes accessible for
  # explicit edits and include pinned/logged meals in all nutritional totals.
  # Personal ids predate the manual_only flag.
  def suggestible?(recipe, foods) do
    recipe["mode"] != "manual" and not personal?(recipe["id"]) and
      recipe["vegan"] != false and recipe["slots"] not in [nil, []] and
      Enum.all?(recipe["items"], fn {id, _} -> suggestible_food?(id, foods[id]) end)
  end

  def suggestible_food?(id, item) do
    is_map(item) and not personal?(id) and item["manual_only"] != true and
      not Dispensa.Discovery.Screen.requires_cooking?(item) and
      item["vegan"] != false and item["verdict"] not in ["blocked", "review"] and
      not Barcode.blocked?(item["name"]) and not Barcode.blocked?(item["ingredients"])
  end

  defp personal?("my-" <> _), do: true
  defp personal?(_), do: false

  @doc "Return the selected recipe and actual quantities for each slot."
  def portion_plan(foods, recipes, opts) do
    opts = Map.merge(@defaults, Map.new(opts))
    locks = Map.take(opts.locks, @slots)
    ratio = if opts.adaptive, do: {opts.kcal / @defaults.kcal, opts.protein / opts.kcal}

    all =
      recipes
      |> Enum.filter(fn r -> Enum.all?(r["items"], fn {id, _} -> Map.has_key?(foods, id) end) end)
      |> Map.new(&{&1["id"], &1})

    servings =
      for r <- Map.values(all),
          suggestible?(r, foods),
          items <- Portions.options(r, foods, ratio),
          do: prepare(Map.put(r, "items", items), foods, opts)

    pinned =
      for {key, id} <- locks, recipe = all[id], into: %{} do
        meal = prepare(recipe, foods, opts)
        # Keep macros and preferences for consumed meals but skip their stock.
        {key, if(key in opts.consumed_keys, do: %{meal | reserved: %{}}, else: meal)}
      end

    domains =
      for key <- opts.requested,
          not Map.has_key?(locks, key),
          choices = eligible(servings, key, opts),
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

          local = for_day(opts, elem(key, 0))
          penalties = budget_penalties(choices, context.used, foods, local)

          meal =
            Enum.min_by(choices, fn m ->
              extra = Map.get(penalties, {m.id, m.items}, 0.0)
              {cost(m, context, key, foods, local) + extra, m.id, m.items}
            end)

          Map.put(plan, key, meal)
        end)
      end)

    Map.new(plan, fn {k, m} -> {k, Map.take(m, [:id, :items])} end)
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
      reserved: r["items"],
      macros: totals(foods, r["items"]),
      nutrients: Intake.totals(foods, r["items"], ~w(salt fiber)),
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
          if(gluten and opts.gluten, do: 0.9, else: 0.0)
    }
  end

  defp reward(5), do: 2.5
  defp reward(4), do: 1.4
  defp reward(nil), do: 0.12
  defp reward(_), do: 0.0

  @doc "Explain a gap in the automatic menu using the same filters as the planner."
  def missing_reason(foods, recipes, slot, mode, opts) do
    opts = Map.merge(@defaults, Map.take(opts, [:ratings, :recipe_ratings, :stores]))

    candidates =
      for r <- recipes,
          slot in (r["slots"] || []),
          suggestible?(r, foods),
          do: prepare(r, foods, opts)

    available = Enum.filter(candidates, & &1.available)
    accepted = Enum.reject(available, & &1.excluded)

    cond do
      candidates == [] -> :catalog
      available == [] -> :stores
      accepted == [] -> :ratings
      not Enum.any?(accepted, &fits_mode?(&1, mode)) -> :time
      true -> nil
    end
  end

  defp fits_mode?(meal, mode),
    do: mode in [nil, "any", meal.mode] or (mode == "express" and meal.mode == "instant")

  defp eligible(meals, {_, slot} = key, opts) do
    avoid = Map.get(opts.avoid, key, [])
    mode = Map.get(opts.modes, key, "any")

    choices =
      Enum.filter(meals, fn m ->
        slot in m.slots and m.id not in avoid and not m.excluded and m.available and
          fits_mode?(m, mode)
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
      known_salt: nil,
      known_fiber: nil,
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
          used: Map.merge(acc.used, meal.reserved, fn _, x, y -> x + y end),
          repeats: Map.update(acc.repeats, meal.id, 1, &(&1 + 1))
      }

      cond do
        d == day ->
          %{
            acc
            | daily: add(acc.daily, meal.macros),
              known_salt: known_sum(acc.known_salt, meal.nutrients["salt"].value),
              known_fiber: known_sum(acc.known_fiber, meal.nutrients["fiber"].value),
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

  # Expiry affects only the incentive to use an existing pack. A product can
  # still be bought fresh, and a locked meal is never moved or rewritten.
  defp for_day(%{expiries: expiries} = opts, _) when map_size(expiries) == 0, do: opts

  defp for_day(opts, day) do
    expired = for {id, until} <- opts.expiries, until < max(day, opts.first_day), do: id
    %{opts | stock: Map.drop(opts.stock, expired)}
  end

  defp urgency(id, {day, _}, opts) do
    case opts.expiries[id] do
      until when is_integer(until) and day >= opts.first_day and until >= day ->
        max(0, 0.9 - 0.3 * (until - day))

      _ ->
        0.0
    end
  end

  defp budget_penalties(_, _, _, %{prices: prices}) when map_size(prices) == 0, do: %{}

  defp budget_penalties(choices, used, foods, opts) do
    # Compare only the extra whole packs required by a choice. Already
    # consumed locks have empty reservations and have no further cost.
    existing =
      for {id, qty} <- used, price = opts.prices[id], reduce: 0 do
        sum -> sum + purchase(price, foods[id]["pack"], qty - Map.get(opts.stock, id, 0))
      end

    available = max(0, opts.remaining - existing)

    scores =
      for meal <- choices, into: %{} do
        extra =
          Enum.reduce_while(meal.items, 0, fn {id, qty}, total ->
            prior = Map.get(used, id, 0) - Map.get(opts.stock, id, 0)
            price = opts.prices[id]
            pack = foods[id]["pack"]

            cond do
              prior + qty <= 0 ->
                {:cont, total}

              is_nil(price) ->
                {:halt, nil}

              true ->
                delta = purchase(price, pack, prior + qty) - purchase(price, pack, prior)
                {:cont, total + delta}
            end
          end)

        # Soft, bounded influence only when the projected spend exceeds
        # budget. Missing prices never give a discount over priced choices.
        penalty = if extra, do: 1.5 * (1 - 1 / (1 + max(0, extra - available) / 150))
        {{meal.id, meal.items}, penalty}
      end

    worst = scores |> Map.values() |> Enum.reject(&is_nil/1) |> Enum.max(fn -> 0.0 end)
    Map.new(scores, fn {id, value} -> {id, value || worst} end)
  end

  defp purchase(price, pack, need),
    do: Dispensa.Costs.total(price, ceil(max(need, 0) / pack) * pack)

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

        sum + 0.6 * (waste(previous + amount, pack) - waste(previous, pack)) -
          benefit * (1 + urgency(id, key, opts))
      end)

    # A small deterministic tie breaker also allows alternate weekly menus.
    jitter = :erlang.phash2({opts.seed, key, m.id}, 1000) / 2500
    # Charge a preference cost only for products that would need a purchase.
    trips =
      Enum.count(m.elsewhere, fn id ->
        Map.get(c.used, id, 0) + m.items[id] > Map.get(opts.stock, id, 0)
      end)

    # Keep meal sizes near their share of the day. Otherwise an arbitrary
    # oversized snack could compensate for a light breakfast.
    size =
      if opts.adaptive,
        do: square((m.macros.kcal / (opts.kcal * @shares[elem(key, 1)]) - 1) / 0.3),
        else: 0.0

    daily + 5.0 * weekly + variety + packs - m.preference + jitter + 3.5 * trips + size +
      limits(m.nutrients, c, opts)
  end

  defp known_sum(nil, b), do: b
  defp known_sum(a, nil), do: a
  defp known_sum(a, b), do: a + b

  # A known subtotal can establish that salt is over a ceiling or fiber
  # has reached a minimum. Unknowns don't prove either nutrient is low.
  defp limits(data, c, opts) do
    salt = known_sum(c.known_salt, data["salt"].value)
    fiber = known_sum(c.known_fiber, data["fiber"].value)

    excess =
      if is_number(opts.salt) and opts.salt > 0 and is_number(salt),
        do: square(max(salt - opts.salt, 0) / opts.salt * 4),
        else: 0.0

    progress =
      if is_number(opts.fiber) and opts.fiber > 0 and is_number(fiber),
        do: min(fiber / opts.fiber, 1),
        else: 0.0

    excess - progress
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
