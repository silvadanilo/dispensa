defmodule Dispensa.DynamicRecipes do
  @moduledoc """
  Compose a bounded set of dishes from the shared catalogue. The kitchen
  archives only selected variants. Retired variants remain readable for
  history and ratings but never re-enter the planner through the archive.
  """
  alias Dispensa.{Costs, Equivalents, Planner, Portions, Stock, Stores, Substitutions, Trials}
  alias Dispensa.DynamicRecipes.{Composer, Ingredients, Pantry, Remainders, Templates}

  @per_role 4
  @per_family 12

  def expand(recipes, foods, body, stock_only \\ false, opts \\ %{}) do
    archived =
      Map.new(body["recipes"], fn
        {id, %{"template" => _} = r} -> {id, %{r | "slots" => []}}
        pair -> pair
      end)

    recipes
    |> Map.reject(fn {_, r} -> r["template"] != nil end)
    |> Map.merge(archived)
    |> reviewed_for_stock(stock_only, body, foods)
    |> Map.merge(candidates(foods, body, stock_only, opts))
    |> respect_stock_votes(stock_only, body, opts)
  end

  # A curated dish can also be constructed from the same pantry products.
  # For one requested slot, do not reintroduce a vetoed or replaced dish
  # under a second ID merely by changing its portions. Keep locked records.
  defp respect_stock_votes(recipes, true, body, %{requested: [{_, slot} = key]} = opts) do
    skipped = get_in(opts, [:avoid, key]) || []
    vetoes = for {id, 1} <- body["recipe_ratings"], do: id

    excluded =
      for id <- skipped ++ vetoes,
          r = body["recipes"][id] || recipes[id],
          slot in (r["slots"] || []),
          into: opts[:seen] || MapSet.new(),
          do: Enum.sort(Map.keys(r["items"]))

    if MapSet.size(excluded) == 0 do
      recipes
    else
      Map.new(recipes, fn {id, r} ->
        if MapSet.member?(excluded, Enum.sort(Map.keys(r["items"]))),
          do: {id, Map.put(r, "slots", [])},
          else: {id, r}
      end)
    end
  end

  defp respect_stock_votes(recipes, _, _, _), do: recipes

  # Older curated directions can call for unlisted spices. An empty
  # pantry map means the original directions were checked as written.
  # Keep unreviewed records readable for locked meals.
  defp reviewed_for_stock(recipes, false, _, _), do: recipes

  defp reviewed_for_stock(recipes, true, body, foods) do
    # Apply the same product gates even when following curated steps.
    allowed =
      for {id, q} <- body["stock"],
          q > 0 and not Map.has_key?(body["foods"], id),
          foods[id]["id"] == id and Ingredients.eligible?(foods[id]),
          into: MapSet.new(),
          do: id

    Map.new(recipes, fn {id, r} ->
      stocked =
        is_map(r["pantry"]) and
          Enum.all?(r["items"], fn {item, _} -> MapSet.member?(allowed, item) end)

      {id, if(stocked, do: r, else: Map.put(r, "slots", []))}
    end)
  end

  def remember(body, recipe) do
    if recipe["template"] do
      update_in(
        body["recipes"],
        &Map.put_new(
          &1,
          recipe["id"],
          recipe |> Trials.untimed() |> Map.drop(~w(fit proposed))
        )
      )
    else
      body
    end
  end

  def candidates(foods, body, stock_only \\ false, opts \\ %{}) do
    requested = Enum.reject(opts[:requested] || [], &opts[:locks][&1])
    context = context(body, stock_only, requested, opts)

    {templates, products} =
      if stock_only do
        ids = for {id, q} <- context.stock, q > 0, context.ratings[id] != 1, do: id
        {Templates.all() ++ Pantry.extras() ++ Composer.all(), Map.take(foods, ids)}
      else
        {Templates.all() ++ Pantry.weekly(), foods}
      end

    groups = Ingredients.group(products, body["foods"], stock_only)
    to_buy = if stock_only, do: [], else: Pantry.to_buy(body, opts[:ask_tools] == true)
    templates = templates ++ to_buy

    # No other weekly technique uses these, and most have no weekly role.
    groups =
      if to_buy == [] do
        groups
      else
        sweet =
          foods
          |> Ingredients.group(body["foods"], true)
          |> Map.take(~w(silken maple cocoa chocolate)a)

        Map.merge(groups, sweet)
      end

    context =
      Map.merge(context, %{foods: products, use_roles: roles_for(groups, context.use_food)})

    templates = Enum.filter(templates, &relevant?(&1, requested, opts))
    context = weekly_choices(templates, groups, context)

    for base <- templates,
        {id, template, parts} <- family(base, groups, context),
        into: %{} do
      proof = if template[:proof], do: %{"proof" => template.proof}, else: %{}

      case body["recipes"][id] do
        nil ->
          {id, Map.merge(Templates.build(template, id, parts), proof)}

        # Saved before the recipes said which tools and how much work they need.
        saved ->
          # The proof is the one found now, not the one saved with the recipe.
          {id, template |> Templates.details() |> Map.merge(saved) |> Map.merge(proof)}
      end
    end
  end

  defp roles_for(_, nil), do: nil

  defp roles_for(groups, id) do
    for {role, options} <- groups, Enum.any?(options, fn {f, _} -> f["id"] == id end), do: role
  end

  # Skip unrelated combinations before multiplying pack choices. A bowl
  # can also use edamame as an extra outside the ordinary list of roles.
  defp uses_role?(_, nil), do: true

  defp uses_role?(template, roles) do
    is_map_key(template, :structure) or (template.id == "bowl" and :edamame in roles) or
      Enum.any?(template.roles, fn {role, _} -> role in roles end)
  end

  defp family(base, groups, context) do
    layouts =
      cond do
        is_map_key(base, :structure) -> Composer.layouts(base, groups, context)
        context.stock_only -> Pantry.adapt(base, groups, context)
        true -> [base]
      end

    eligible_layouts =
      for layout <- layouts,
          uses_role?(layout, context.use_roles),
          Enum.all?(layout.roles, fn {role, _} -> Map.has_key?(groups, role) end),
          do: layout

    context =
      case eligible_layouts do
        [_, _ | _] ->
          keys =
            for(
              layout <- eligible_layouts,
              {role, amount} <- layout.roles,
              do: {layout, role, amount}
            )
            |> Enum.uniq_by(fn {layout, role, amount} -> {layout.id, role, amount} end)

          cache =
            Map.new(keys, fn {layout, role, amount} ->
              {{layout.id, role, amount}, compute_ranked(layout, groups, role, amount, context)}
            end)

          Map.put(context, :ranked_cache, cache)

        _ ->
          context
      end

    for layout <- eligible_layouts,
        {template, parts} <- realize(layout, groups, context),
        Planner.fits_total?(Templates.total(template, parts), context.max_total),
        not already_shown?(parts, context.seen),
        is_nil(context.use_food) or Enum.any?(parts, &(&1.id == context.use_food)),
        id = candidate_id(template, parts, context),
        template <- proven(template, parts, context) do
      {id, template, parts}
    end
    |> Enum.sort_by(fn {id, _, parts} ->
      vote = context.recipe_ratings[id]
      votes = [vote | Enum.map(parts, & &1.vote)]

      {Enum.any?(parts, & &1.unavailable), 1 in votes, 2 in votes, -(vote || 0),
       Enum.sum(Enum.map(parts, & &1.index)), id}
    end)
    |> Enum.uniq_by(fn {_, _, parts} -> Enum.map(parts, &same_food/1) end)
    |> Enum.take(@per_family)
  end

  # Templates name these ingredients by role. Keep the highest ranked
  # suitable product when the only difference would be the package.
  defp same_food(%{role: role})
       when role in [:soy_sauce, :sauce, :oil, :oats, :tomato, :olives, :soffritto],
       do: role

  defp same_food(%{role: :hummus} = part), do: part.variant
  defp same_food(part), do: part.label

  defp already_shown?(_, nil), do: false

  defp already_shown?(parts, seen),
    do: MapSet.member?(seen, Enum.sort(Enum.flat_map(parts, &Remainders.ids/1)))

  # A swap without an approved recipe behind it is not proposed, saved or not.
  # The saved recipe stays in the archive, for the meals that have it.
  defp proven(%{swapped: [_ | _] = swapped} = template, parts, context) do
    results = Substitutions.technique(template, parts, swapped, context)

    if Substitutions.confirmed?(results),
      do: [Map.put(template, :proof, Substitutions.proof(results))],
      else: []
  end

  defp proven(template, _, _), do: [template]

  defp avoided?(id, context), do: Enum.any?(context.avoid, fn {_, ids} -> id in ids end)

  # Previews include all modes. During planning skip the families that
  # cannot fit any requested meal, especially for single-meal swaps.
  defp relevant?(_, _, opts) when not is_map_key(opts, :requested), do: true

  # `:skip` names the techniques that something else composes for this request.
  defp relevant?(template, requested, opts) do
    template.id not in (opts[:skip] || []) and
      Planner.fits_total?(Templates.least(template), opts[:max_total]) and
      Enum.any?(requested, fn {_, slot} = key ->
        slot in template.slots and Planner.fits_mode?(template, opts.modes[key])
      end)
  end

  defp context(body, stock_only, requested, opts) do
    first = Enum.min(Enum.map(requested, &elem(&1, 0)), fn -> 0 end)
    day = max(first, opts[:first_day] || 0)

    %{
      stock: Stock.on_day(body["stock"], day, opts),
      stock_only: stock_only,
      corpus: opts[:corpus],
      # For shopping requests too, shortlist the exact pack before grouping
      # identical labels. The planner still checks votes, shops and exclusions.
      use_food: opts[:use_food],
      max_total: opts[:max_total],
      seen: opts[:seen],
      seed: opts[:seed],
      day: day,
      prices: opts[:prices] || %{},
      unit_prices: opts[:unit_prices] || opts[:prices] || %{},
      familiar: opts[:familiar] || MapSet.new(),
      remaining: opts[:remaining],
      expiries: opts[:expiries] || %{},
      avoid: opts[:avoid] || %{},
      avoid_ids: opts[:avoid_ids] || MapSet.new(),
      stores: body["stores"],
      likes: opts[:likes] || MapSet.new(),
      ratings: body["ratings"],
      recipe_ratings: body["recipe_ratings"],
      targets: body["targets"],
      ratio: Portions.ratio(body["targets"])
    }
  end

  # Use the first list of roles whose actual products are compatible.
  defp realize(%{fallbacks: fallbacks} = layout, groups, context) do
    Enum.find_value([layout.roles | fallbacks], [], fn roles ->
      template = %{layout | roles: roles}

      case variants(template, groups, context) do
        [] -> nil
        found -> Enum.map(found, &{template, &1})
      end
    end)
  end

  defp realize(template, groups, context),
    do: Enum.map(variants(template, groups, context), &{template, &1})

  # A composition multiplies role pairs, so two products for each side of the
  # core and one per garnish keep the search bounded in a full pantry. The
  # rules between products apply before that limit: a clashing one never
  # hides another that fits.
  defp variants(%{core: core} = template, groups, context) do
    ranked =
      for {role, amount} <- template.roles,
          do: {role, ranked(template, groups, role, amount, context)}

    {main, extras} = Enum.split_with(ranked, fn {role, _} -> role in core end)

    choices =
      for {role, options} <- main do
        others = for {other, options} <- main, other != role, do: options

        options
        |> Enum.filter(fn option ->
          Enum.all?(others, fn many -> Enum.any?(many, &Composer.compatible?([option, &1])) end)
        end)
        |> shortlist(true, 2)
      end

    for dish <- combinations(choices),
        distinct_products?(dish),
        Composer.compatible?(dish),
        parts <- with_extras([dish], extras, context),
        do: parts
  end

  defp variants(template, groups, context) do
    choices =
      for {role, amount} <- template.roles do
        context[:weekly_choices][{template.id, role, amount}] ||
          choices(template, groups, role, amount, context)
      end

    dishes = with_topping(combinations(choices), template.id, groups, context)

    for dish <- dishes,
        parts = Pantry.finish(template, dish),
        distinct_products?(parts),
        Templates.compatible?(template.id, parts),
        do: parts
  end

  # Within a week the same role has the same products in the same order.
  # Share only the short list, and only for identical label and swap rules.
  # Pantry substitutions and shopping suggestions have extra constraints.
  defp weekly_choices(_, _, %{stock_only: true} = context), do: context

  defp weekly_choices(templates, groups, context) do
    labels =
      Map.new(groups, fn {role, items} ->
        {role, Enum.uniq(Enum.map(items, &elem(&1, 1)))}
      end)

    requests =
      for t <- templates,
          !t[:to_buy],
          uses_role?(t, context.use_roles),
          Enum.all?(t.roles, fn {role, _} -> Map.has_key?(groups, role) end),
          {role, amount} <- t.roles do
        allowed = Enum.filter(labels[role], &Templates.accepts?(t.id, role, &1))
        {{role, amount, alternatives?(t, context), allowed}, t}
      end

    shared =
      for {{role, amount, _, _}, [first, _ | _] = family} <-
            Enum.group_by(requests, &elem(&1, 0), &elem(&1, 1)),
          list = choices(first, groups, role, amount, context),
          template <- family,
          into: %{},
          do: {{template.id, role, amount}, list}

    Map.put(context, :weekly_choices, shared)
  end

  defp choices(template, groups, role, amount, context) do
    template
    |> ranked(groups, role, amount, context)
    |> shortlist(alternatives?(template, context), @per_role)
  end

  defp alternatives?(template, context) do
    # With no vote or swap targeting a particular variant, only the best
    # pack of each label can win. Stock-only swaps can depend on rounding.
    prefix = "auto-#{template.id}-"

    context.stock_only or context.avoid != %{} or
      Enum.any?(context.recipe_ratings, fn {id, _} -> String.starts_with?(id, prefix) end)
  end

  defp ranked(template, groups, role, amount, %{ranked_cache: cache} = context) do
    case Map.fetch(cache, {template.id, role, amount}) do
      {:ok, list} -> list
      :error -> compute_ranked(template, groups, role, amount, context)
    end
  end

  defp ranked(template, groups, role, amount, context),
    do: compute_ranked(template, groups, role, amount, context)

  defp compute_ranked(template, groups, role, amount, context) do
    Pantry.options(template, groups, role, amount, context)
    |> Enum.map(fn {food, label} -> option(role, food, label, amount, context) end)
    |> Enum.reject(&(context.stock_only and &1.unavailable))
    |> Equivalents.order(context.foods, context, :recipe)
  end

  defp distinct_products?(parts), do: length(Enum.uniq_by(parts, & &1.id)) == length(parts)

  # For each flavour, the best garnish that fits what is already in the dish.
  # A poorly rated one is not worth adding, unless explicitly requested.
  defp with_extras(dishes, extras, context) do
    Enum.reduce(extras, dishes, fn {_, options}, dishes ->
      flavours =
        options
        |> Enum.reject(&(&1.vote in [1, 2] and &1.id != context.use_food))
        |> Enum.with_index(&Map.put(&1, :index, &2))
        |> Enum.group_by(& &1.flavour)
        |> Map.values()

      for parts <- dishes,
          options <- flavours,
          extra =
            Enum.find(options, fn option ->
              dish = parts ++ [option]
              distinct_products?(dish) and Composer.compatible?(dish)
            end),
          do: parts ++ [extra]
    end)
  end

  # Limit each flavour separately so that several chocolate cereals
  # cannot crowd out the only option compatible with a mango base.
  defp shortlist(options, alternatives?, limit) do
    ranked =
      options
      |> Enum.group_by(& &1.flavour)
      |> Enum.flat_map(fn {_, group} ->
        # A lower-priority flavour must not replace an acceptable alternate
        # pack, e.g. after vetoing the recipe that used the first pack.
        group
        |> Enum.chunk_by(&{&1.unavailable, &1.vote == 1, &1.vote == 2})
        |> Enum.flat_map(fn tier ->
          distinct = Enum.uniq_by(tier, & &1.variant)
          Enum.uniq_by(distinct ++ tier, & &1.id)
        end)
        |> Enum.take(limit)
      end)
      |> Enum.sort_by(& &1.rank)
      |> Enum.with_index(&Map.put(&1, :index, &2))

    if alternatives?, do: ranked, else: Enum.uniq_by(ranked, &{&1.flavour, &1.variant})
  end

  # Only the highest-ranked ready topping may double a bowl candidate.
  # Keep the plain variant even when the topping is in stock.
  defp with_topping(combinations, "bowl", groups, context) do
    topping =
      Map.get(groups, :edamame, [])
      |> Enum.map(fn {food, label} -> option(:edamame, food, label, 100, context) end)
      |> Equivalents.order(context.foods, context, :recipe)
      |> List.first()

    if topping && !topping.unavailable && topping.vote != 1 do
      extra = Map.put(topping, :index, 0)
      Enum.flat_map(combinations, fn parts -> [parts, parts ++ [extra]] end)
    else
      combinations
    end
  end

  defp with_topping(combinations, _, _, _), do: combinations

  # A procedure update with the same ingredients and base doses must
  # not bypass a veto or offer the same meal back during a swap.
  defp candidate_id(template, parts, context) do
    items = Enum.map(parts, &Remainders.signature/1)
    digest = :crypto.hash(:sha256, Jason.encode!(items)) |> Base.url_encode64(padding: false)
    version = Templates.version(template, parts)
    id = "auto-#{template.id}-v#{version}-#{digest}"

    retired =
      version > 1 and
        Enum.any?(1..(version - 1), fn v ->
          old = "auto-#{template.id}-v#{v}-#{digest}"
          context.recipe_ratings[old] == 1 or avoided?(old, context)
        end)

    unless retired or avoided?(id, context), do: id
  end

  defp combinations([]), do: [[]]

  defp combinations([choices | rest]) do
    tails = combinations(rest)
    for choice <- choices, tail <- tails, do: [choice | tail]
  end

  # Rank rather than discard blocked choices here so the UI can explain a
  # gap. Planner checks eligibility again on the final rounded quantities.
  defp option(role, f, label, amount, context) do
    id = Map.fetch!(f, "id")
    second = Map.get(f, :second)
    amount = Portions.base(role, f, amount)
    prefs = context.stores
    outside = Stores.outside?(f, Map.get(prefs, "preferred", []))

    stock =
      Stock.quantity(Map.get(context.stock, id, 0)) +
        if(second, do: Stock.quantity(Map.get(context.stock, second, 0)), else: 0)

    vote = Remainders.vote(f, context) || if(id in context.likes, do: 4)

    unavailable =
      if context.stock_only,
        do: stock < Portions.minimum(role, id, amount),
        else: Map.get(prefs, "strict") and outside

    expiry =
      if second,
        do: min(Map.get(context.expiries, id), Map.get(context.expiries, second)),
        else: Map.get(context.expiries, id)

    urgent = stock > 0 and is_integer(expiry) and expiry in context.day..(context.day + 2)
    cost = pack_cost(f, amount - stock, context)

    # When a target is set, break otherwise equal ties in favour of foods
    # that close the protein gap. Leave the final meal score to the planner.
    gap =
      case context.ratio do
        {_, target} -> max(0.0, target - Map.fetch!(f, "protein") / max(1, Map.fetch!(f, "kcal")))
        nil -> 0.0
      end

    priority =
      {id != context.use_food, unavailable, vote == 1, vote == 2, not urgent, stock < amount,
       stock == 0, -(vote || 3), outside, cost}

    flavour = Templates.flavour(role, f)
    variant = Equivalents.variant(role, label, f)

    %{
      id: id,
      second: second,
      role: role,
      label: Equivalents.hummus_label(variant, label),
      name: Map.fetch!(f, "name"),
      minutes: Map.get(f, "minutes"),
      flavour: flavour,
      variant: {variant, flavour},
      priority: priority,
      amount: amount,
      vote: vote,
      unavailable: unavailable,
      rank: {priority, gap, turn(f, context), id}
    }
  end

  # Many brands are worth the same. The weekly menu takes them in turns, so
  # that one week does not always look like the previous one.
  defp turn(f, %{seed: seed, stock_only: false}) when is_integer(seed),
    do: :erlang.phash2({seed, f["id"]})

  defp turn(f, _), do: -(f["added_at"] || 0)

  defp pack_cost(_, need, _) when need <= 0, do: 0
  defp pack_cost(_, _, %{remaining: nil}), do: 0

  defp pack_cost(f, need, context) do
    if price = context.prices[f["id"]] do
      purchase = Stock.packs(need, f["pack"]) * f["pack"]
      max(0, Costs.total(price, purchase) - context.remaining)
    else
      :unknown
    end
  end
end
