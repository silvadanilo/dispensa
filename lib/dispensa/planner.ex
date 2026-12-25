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

  alias Dispensa.{Barcode, Intake, MealKind, Portions, Rules, Stock, Stores, Taste}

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
    use_whole: %{},
    taste: Taste.none(),
    # The rules of `Dispensa.Rules` that hold at the meal of the search.
    tastes: [],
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
    automatic?(recipe) and
      Enum.all?(recipe["items"], fn {id, _} -> suggestible_food?(id, foods[id]) end)
  end

  @doc "Apply the same rules as suggestible?/2 once per distinct product in this request."
  def suggestible_recipes(recipes, foods) do
    candidates = Enum.filter(recipes, &automatic?/1)

    valid =
      candidates
      |> Enum.flat_map(&Map.keys(&1["items"]))
      |> Enum.uniq()
      |> Enum.filter(&suggestible_food?(&1, foods[&1]))
      |> MapSet.new()

    Enum.filter(candidates, fn r ->
      Enum.all?(r["items"], fn {id, _} -> MapSet.member?(valid, id) end)
    end)
  end

  # `proposed` marks an invented dish that the person likes, or an idea, for one
  # search only.
  defp automatic?(recipe) do
    (recipe["proposed"] == true or
       (recipe["mode"] != "manual" and not personal?(recipe["id"]))) and
      recipe["vegan"] != false and recipe["slots"] not in [nil, []]
  end

  # `cooked_in_recipe` marks a reviewed catalogue product whose only role
  # includes its mandatory cooking, such as a dry purée mix.
  def suggestible_food?(id, item) when is_map(item) do
    {base_foods, suggestible} = base_suggestible()

    case Map.fetch(base_foods, id) do
      {:ok, ^item} -> MapSet.member?(suggestible, id)
      _ -> compute_suggestible_food?(id, item)
    end
  end

  def suggestible_food?(_, _), do: false

  defp compute_suggestible_food?(id, item) do
    is_map(item) and not personal?(id) and item["manual_only"] != true and
      (not Dispensa.Discovery.Screen.requires_cooking?(item) or item["cooked_in_recipe"] == true) and
      item["vegan"] != false and item["verdict"] not in ["blocked", "review"] and
      not Barcode.blocked?(item["name"]) and not Barcode.blocked?(item["ingredients"])
  end

  defp base_suggestible do
    key = {__MODULE__, :base_suggestible}

    case :persistent_term.get(key, nil) do
      nil ->
        foods = Dispensa.Kitchen.catalog("catalog")

        suggestible =
          for {id, item} <- foods,
              compute_suggestible_food?(id, item),
              into: MapSet.new(),
              do: id

        pair = {foods, suggestible}
        :persistent_term.put(key, pair)
        pair

      pair ->
        pair
    end
  end

  defp personal?("my-" <> _), do: true
  defp personal?(_), do: false

  @doc "Return the selected recipe and actual quantities for each slot."
  def portion_plan(foods, recipes, opts) do
    opts = Map.merge(@defaults, Map.new(opts))
    locks = Map.take(opts.locks, @slots)
    ratio = if opts.adaptive, do: Portions.ratio(opts.kcal, opts.protein)

    all =
      recipes
      |> Enum.filter(fn r -> Enum.all?(r["items"], fn {id, _} -> Map.has_key?(foods, id) end) end)
      |> Map.new(&{&1["id"], &1})

    servings =
      for r <- suggestible_recipes(Map.values(all), foods),
          fits_total?(r["total"], opts[:max_total]),
          stock <- [if(opts.stock_only, do: opts.stock)],
          items <- Portions.options(r, foods, ratio, stock, opts.use_whole),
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
          choices = eligible(servings, key, for_day(opts, elem(key, 0))),
          choices != [],
          do: {key, choices}

    # On the first pass, target only the share represented by filled slots.
    # This also handles partial days when an entire category is unavailable.
    plan =
      Enum.reduce(0..4, pinned, fn pass, plan ->
        domains
        |> Enum.sort_by(fn {key, _} -> :erlang.phash2({opts.seed, pass, key}) end)
        |> Enum.reduce(plan, fn {key, choices}, plan ->
          context = context(Map.delete(plan, key), key, opts)
          local = for_day(%{opts | stock: context.balance.left}, elem(key, 0))
          penalties = budget_penalties(choices, context.balance.needed, foods, local)

          meal =
            Enum.min_by(choices, fn m ->
              extra = Map.get(penalties, {m.id, m.items}, 0.0)
              {cost(m, context, key, local) + extra, m.id, m.items}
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
      dish: r["original_id"] || r["id"],
      family: r["template"],
      composed: r["composed"] == true,
      lead: lead_food(foods, r["items"]),
      slots: r["slots"] || [],
      mode: r["mode"],
      pizza: r["pizza"] == true,
      items: r["items"],
      reserved: r["items"],
      # Pack formats are constant across all days and optimisation passes.
      products: for({id, q} <- r["items"], do: {id, q, foods[id]["pack"]}),
      macros: totals(foods, r["items"]),
      nutrients: Intake.totals(foods, r["items"], ~w(salt fiber)),
      excluded: 1 in [recipe_vote | votes],
      # «Meno spesso» waits like «Solo se serve»: after every other dish.
      fallback:
        2 in [recipe_vote | votes] or
          Rules.points(Rules.matches(opts.tastes, r, r["items"], foods)) > 0,
      elsewhere: elsewhere,
      available: opts.stock_only or not opts.stores["strict"] or elsewhere == [],
      preference:
        reward(recipe_vote) + learned(recipe_vote, r, foods, opts) +
          Enum.sum(Enum.map(votes, &reward/1)) / max(length(ids), 1) -
          if(gluten and opts.gluten, do: 0.9, else: 0.0)
    }
  end

  # Count the main source of energy by product, not the heaviest
  # ingredient (often a liquid). A stable ID breaks exact ties.
  defp lead_food(foods, items) do
    case Enum.max_by(items, fn {id, q} -> {foods[id]["kcal"] * q, id} end, fn -> nil end) do
      {id, _} -> id
      nil -> nil
    end
  end

  # A direct vote is certain. Only an unrated dish needs an estimate.
  defp learned(nil, recipe, foods, opts), do: Taste.affinity(opts.taste, recipe, foods)
  defp learned(_, _, _, _), do: 0.0

  defp reward(5), do: 2.5
  defp reward(4), do: 1.4
  defp reward(nil), do: 0.12
  defp reward(_), do: 0.0

  def fits_mode?(meal, mode),
    do: mode in [nil, "any", meal.mode] or (mode == "express" and meal.mode == "instant")

  # An explicit deadline includes waiting, cooling and reheating. An
  # unknown duration cannot be relied on to meet that deadline.
  def fits_total?(_, nil), do: true
  def fits_total?(minutes, limit), do: is_integer(minutes) and minutes > 0 and minutes <= limit

  def stocked?(items, stock) do
    Enum.all?(items, fn {id, quantity} -> Stock.quantity(Map.get(stock, id, 0)) >= quantity end)
  end

  defp eligible(meals, {_, slot} = key, opts) do
    avoid = Map.get(opts.avoid, key, [])
    mode = Map.get(opts.modes, key, "any")

    choices =
      Enum.filter(meals, fn m ->
        slot in m.slots and m.id not in avoid and not m.excluded and m.available and
          fits_mode?(m, mode) and
          (not m.composed or MealKind.enough?(slot, m.macros)) and
          (not opts.stock_only or
             ((is_nil(opts[:use_food]) or Map.has_key?(m.items, opts[:use_food])) and
                stocked?(m.items, opts.stock)))
      end)

    choices = prefer(choices, &(not &1.fallback))
    choices = if opts.stock_only, do: prefer_tailored(choices, slot), else: choices

    if opts.pizza do
      prefer(choices, &(&1.pizza == (key == {2, "dinner"})))
    else
      choices
    end
  end

  # Reviewed techniques come before a composition. At lunch and dinner a
  # composition can still replace a tailored dish too small for a meal.
  defp prefer_tailored(choices, slot) do
    ranks = Enum.group_by(choices, &{MealKind.of(slot, &1.macros) == :light, &1.composed})
    if ranks == %{}, do: [], else: ranks |> Enum.min_by(&elem(&1, 0)) |> elem(1)
  end

  defp prefer(items, condition) do
    case Enum.filter(items, condition) do
      [] -> items
      subset -> subset
    end
  end

  defp context(plan, {day, slot}, opts) do
    share = @shares[slot]

    initial = %{
      daily: @zero,
      known_salt: nil,
      known_fiber: nil,
      weekly: @zero,
      day_share: share,
      week_share: share,
      balance: Stock.new(opts.stock),
      repeats: %{},
      families: %{},
      other_main: nil,
      today: MapSet.new(),
      adjacent: MapSet.new()
    }

    Enum.reduce(plan, initial, fn {{d, s}, meal}, acc ->
      acc = %{
        acc
        | weekly: add(acc.weekly, meal.macros),
          week_share: acc.week_share + @shares[s],
          balance: Stock.reserve(acc.balance, meal.reserved, d, opts),
          repeats: Map.update(acc.repeats, meal.dish, 1, &(&1 + 1)),
          families: count_family(acc.families, meal.family, abs(d - day))
      }

      cond do
        d == day ->
          %{
            acc
            | daily: add(acc.daily, meal.macros),
              known_salt: known_sum(acc.known_salt, meal.nutrients["salt"].value),
              known_fiber: known_sum(acc.known_fiber, meal.nutrients["fiber"].value),
              day_share: acc.day_share + @shares[s],
              other_main:
                if(slot in ~w(lunch dinner) and s in ~w(lunch dinner),
                  do: meal.lead,
                  else: acc.other_main
                ),
              today: MapSet.put(acc.today, meal.dish)
          }

        abs(d - day) == 1 ->
          %{acc | adjacent: MapSet.put(acc.adjacent, meal.dish)}

        true ->
          acc
      end
    end)
  end

  # Distinct products need not imply a different cooking experience.
  # Encourage alternating techniques, while allowing a repeat when needed.
  defp count_family(families, nil, _), do: families

  defp count_family(families, family, distance) do
    penalty =
      case distance do
        0 -> 6.0
        1 -> 1.4
        _ -> 0.35
      end

    Map.update(families, family, penalty, &(&1 + penalty))
  end

  # A fresh purchase remains possible unless a swap requires pantry stock.
  defp for_day(opts, day) do
    %{opts | stock: Stock.on_day(opts.stock, day, opts)}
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

  defp budget_penalties(choices, needed, foods, opts) do
    # Compare only the extra whole packs required by a choice. Already
    # consumed locks have empty reservations and have no further cost.
    existing =
      for {id, qty} <- needed, price = opts.prices[id], reduce: 0 do
        sum -> sum + purchase(price, foods[id]["pack"], qty)
      end

    available = max(0, opts.remaining - existing)

    scores =
      for meal <- choices, into: %{} do
        extra =
          Enum.reduce_while(meal.products, 0, fn {id, qty, pack}, total ->
            prior = Map.get(needed, id, 0)
            missing = qty - Map.get(opts.stock, id, 0)
            price = opts.prices[id]

            cond do
              missing <= 0 ->
                {:cont, total}

              is_nil(price) ->
                {:halt, nil}

              true ->
                delta = purchase(price, pack, prior + missing) - purchase(price, pack, prior)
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
    do: Dispensa.Costs.total(price, Stock.packs(need, pack) * pack)

  defp cost(m, c, key, opts) do
    daily = nutrients(add(c.daily, m.macros), c.day_share, opts)
    weekly = nutrients(add(c.weekly, m.macros), c.week_share, opts)
    repeats = Map.get(c.repeats, m.id, 0)

    variety =
      Map.get(c.families, m.family, 0.0) + 0.65 * repeats * repeats +
        if(m.lead && m.lead == c.other_main, do: 2.0, else: 0.0) +
        if(MapSet.member?(c.today, m.id), do: 16.0, else: 0.0) +
        if(MapSet.member?(c.adjacent, m.id), do: 2.0, else: 0.0)

    packs =
      Enum.reduce(m.products, 0.0, fn {id, amount, pack}, sum ->
        previous = Map.get(c.balance.needed, id, 0)
        covered = min(amount, Map.get(opts.stock, id, 0))
        benefit = covered / max(amount, 1)

        sum + 0.6 * (waste(previous + amount - covered, pack) - waste(previous, pack)) -
          benefit * (1 + urgency(id, key, opts))
      end)

    # A small deterministic tie breaker also allows alternate weekly menus.
    jitter = :erlang.phash2({opts.seed, key, m.id}, 1000) / 2500
    # Charge a preference cost only for products that would need a purchase.
    trips =
      Enum.count(m.elsewhere, fn id ->
        m.items[id] > Map.get(opts.stock, id, 0)
      end)

    # Keep meal sizes near their share of the day. Otherwise an arbitrary
    # oversized snack could compensate for a light breakfast.
    size =
      if opts.adaptive,
        do: square((m.macros.kcal / (opts.kcal * @shares[elem(key, 1)]) - 1) / 0.3),
        else: 0.0

    recent = Taste.recent(opts.taste, m.dish, m.family, elem(key, 0))

    daily + 5.0 * weekly + variety + recent + packs - m.preference + jitter + 3.5 * trips + size +
      limits(m.nutrients, c, opts)
  end

  defp known_sum(nil, b), do: b
  defp known_sum(a, nil), do: a
  defp known_sum(a, b), do: a + b

  # Salt is a soft limit: a day may go over it by a third and cost nothing.
  @salty_day 1.3

  # A known subtotal can establish that salt is over a ceiling or fiber
  # has reached a minimum. Unknowns don't prove either nutrient is low.
  defp limits(_, _, %{salt: nil, fiber: nil}), do: 0.0

  defp limits(data, c, opts) do
    salt = known_sum(c.known_salt, data["salt"].value)
    fiber = known_sum(c.known_fiber, data["fiber"].value)

    excess =
      if is_number(opts.salt) and opts.salt > 0 and is_number(salt),
        do: square(max(salt / opts.salt - @salty_day, 0) * 2),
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
    # Give sustained macro gaps more weight across several days. Label
    # energy and energy from the three macros need not agree. Keep the
    # original daily scoring and the unconfirmed profile unchanged.
    {energy, protein, carbs, fat} =
      if target.adaptive and share > 1.000001,
        do: {0.03, 0.06, 0.10, 0.10},
        else: {0.055, 0.13, 0.23, 0.30}

    (square((amount.kcal - target.kcal * share) / max(target.kcal * energy, 1)) +
       square((amount.protein - target.protein * share) / max(target.protein * protein, 1)) +
       square((amount.carbs - target.carbs * share) / max(target.carbs * carbs, 1)) +
       square((amount.fat - target.fat * share) / max(target.fat * fat, 1))) / max(share, 1)
  end

  defp square(x), do: x * x
end
