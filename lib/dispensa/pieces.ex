defmodule Dispensa.Pieces do
  @moduledoc """
  A dish seen as pieces, each of which can be changed on its own.

  `Dispensa.Menu` fills whole weeks. Here the person replaces one piece of one
  meal, because they feel like something else or a product was not at the shop.
  The alternatives take the same place on the plate, start from what is at home
  or already on the shopping list, and their quantity keeps the energy of the
  meal. The rules of the automatic proposals still apply: vegan screen, votes of
  "Mai", foods avoided in the plan, strict shops, clashing pairs.

  With `home: true` in the kitchen only what is at home is a choice, in the
  quantities that are there.
  """
  alias Dispensa.{
    Bands,
    Costs,
    Equivalents,
    Ideas,
    Kitchen,
    Menu,
    Pairings,
    Plan,
    Planner,
    Plates,
    Portions,
    Product,
    Rules,
    Season,
    Stock,
    Stores,
    Tools
  }

  alias Dispensa.DynamicRecipes.Components

  @limit 12

  # What replaces what in breakfasts and snacks, where the band is too broad.
  @groups [
    ~w(oats flakes porridge_mix cereal puffed rusks)a,
    ~w(sweet_bread bread rusks)a,
    ~w(yogurt coffee_yogurt plant_dessert)a,
    # A cream of silken tofu is a recipe of its own, not a yogurt of the same energy.
    ~w(silken)a,
    ~w(drink choc_drink orange_juice)a,
    ~w(fruit_juice orange_juice)a,
    ~w(chestnuts)a,
    ~w(banana fruit fresh_fruit puree)a,
    ~w(peanut nut_spread nuts cashews pistachios seeds)a,
    ~w(jam compote sweet_spread maple dates dried_fruit crunchy_fruit chocolate cocoa)a,
    ~w(protein_powder crispies)a,
    ~w(bar biscuit cookies cakes choc_cakes chocolate)a,
    ~w(crackers chips trail_mix savory_nuts roasted_chickpeas roasted_broad_beans roasted_soy)a
  ]

  @doc "The pieces of a dish in the order they appear on the plate."
  def list(items, foods) do
    for {id, qty} <- items, food = foods[id] do
      %{id: id, food: food, info: Bands.info(food), qty: qty}
    end
    # A soup or a pizza is the dish: it comes before what goes beside it.
    |> Enum.sort_by(
      &{&1.info.band != "U", Bands.order(&1.info.band), -energy(&1.food, &1.qty), &1.id}
    )
  end

  @doc """
  The products that can take the place of `id`, best first. `kitchen` holds
  `:body`, `:foods`, `:basket` (products already needed this week), `:minutes`
  (the limit of the meal, or nil) and `:month`. With `:place`, `{date, slot}`, the
  tastes of `Dispensa.Rules` for that meal hold too, and no change brings back a dish that
  they exclude or that was voted «Mai». With `:recipe`, the dish of these items, a
  change that keeps the steps of an idea is judged by those steps.
  """
  def alternatives(kitchen, items, id) do
    kitchen = Map.put(kitchen, :change, {items, id})

    case kitchen.foods[id] do
      nil -> []
      food -> ranked(kitchen, Map.delete(items, id), Bands.info(food), {food, items[id]})
    end
  end

  @doc """
  The products to slide through in the place of `id`, itself included. `known`
  is the list the person is already looking at: its order stays, what clashes
  with another piece changed meanwhile leaves, and what is possible now follows.
  """
  def choices(kitchen, items, id, known \\ nil) do
    rest = Map.delete(items, id)
    context = kitchen |> Map.put(:change, {items, id}) |> context(rest)

    kept =
      for new <- known || [id],
          food = kitchen.foods[new],
          new == id or
            (not is_map_key(rest, new) and suits?(context, new, food, Bands.info(food))),
          do: new

    if length(kept) >= @limit + 1 or is_nil(kitchen.foods[id]) do
      kept
    else
      # Another brand of something already in the list is no news.
      kinds = if known, do: Enum.map(kept, &kind(kitchen.foods[&1])), else: []
      old = kitchen.foods[id]

      more =
        for option <- options(context, rest, Bands.info(old), old["id"]),
            option.id not in kept,
            option.home or option.basket or kind(option.food) not in kinds,
            do: option.id

      kept ++ Enum.take(more, @limit + 1 - length(kept))
    end
  end

  @doc "Group the current kitchen once for all the sliding pieces of one meal."
  def prepare_tracks(%{foods: foods, body: body} = kitchen) do
    index = Bands.index(foods)
    likes = Plan.named(foods, body["plan"]["favour"], index)

    # Keep this index local to the calculation. Personal and changed cards
    # are classified from this kitchen, never added to shared data.
    groups =
      for {id, info} <- index, info.eligible, reduce: %{} do
        acc -> Map.update(acc, {info.band, info.role}, [id], &[id | &1])
      end

    kitchen |> prepare(likes) |> Map.put(:track_groups, groups)
  end

  @doc "What all the choices of a kitchen share: read once, it serves many pieces."
  def prepare(%{body: body, foods: foods} = kitchen),
    do: prepare(kitchen, Plan.named(foods, body["plan"]["favour"]))

  defp prepare(%{body: body, foods: foods} = kitchen, likes) do
    Map.merge(kitchen, %{
      table: kitchen[:pairings] || Pairings.table(),
      avoid: Plan.excluded(foods, body["plan"]),
      likes: likes,
      targets: body["targets"],
      unit_prices: Costs.unit_prices(body, foods, kitchen[:today] || Date.utc_today()),
      basket: kitchen[:basket] || MapSet.new(),
      stores: body["stores"],
      unusable: Tools.unusable_roles(body)
    })
  end

  @doc "Products to add in a band the dish does not have yet, for a lunch or a dinner."
  def additions(kitchen, items, "S") do
    case for(%{info: %{band: "T"}} <- list(items, kitchen.foods), do: true) do
      [_] -> ranked(kitchen, items, %{band: "S", role: nil}, nil)
      _ -> []
    end
  end

  def additions(kitchen, items, band) when band in ~w(P L V W B T),
    do: ranked(kitchen, items, %{band: band, role: nil}, nil)

  def additions(_, _, _), do: []

  @doc """
  The bands a plate could still receive. A soup or a ready meal is complete.
  "L" stands for a second protein beside the one that is there, "W" for a second
  vegetable, where the first one can share the plate, and "S" for a second condiment.
  """
  def open_bands(items, foods) do
    infos = for piece <- list(items, foods), do: piece.info
    bands = for info <- infos, do: info.band
    second = if Enum.count(bands, &(&1 == "P")) == 1, do: ["L"], else: []

    more =
      case Enum.filter(infos, &(&1.band == "V")) do
        [first] -> if Plates.second_role?(first.role), do: ["W"], else: []
        _ -> []
      end

    finish =
      case Enum.filter(infos, &(&1.band == "T")) do
        [first] ->
          families = for info <- infos, info.band != "T", do: info.family
          if Plates.takes_finish?(first, families, Pairings.table()), do: ["S"], else: []

        _ ->
          []
      end

    if "U" in bands or "C" in bands,
      do: [],
      else: (~w(P V B T) -- bands) ++ second ++ more ++ finish
  end

  @doc "The dish with `id` replaced by another product, in the quantity that fits."
  def replace(kitchen, items, id, new) do
    with %{} = food <- kitchen.foods[new],
         %{} = old <- kitchen.foods[id],
         false <- is_map_key(items, new) do
      rest = Map.delete(items, id)
      info = portion_info(kitchen, rest, Bands.info(food), {old, items[id]})
      qty = quantity(kitchen, food, info, {old, items[id]})
      Map.put(rest, new, qty)
    else
      _ -> items
    end
  end

  def add(kitchen, items, new) do
    case kitchen.foods[new] do
      nil ->
        items

      food ->
        info = portion_info(kitchen, items, Bands.info(food), nil)
        Map.put_new(items, new, quantity(kitchen, food, info, nil))
    end
  end

  # Legumes beside another protein come in the serving of a side. So does any
  # second protein that is added, unless it joins only legumes: it leads then.
  # Of two vegetables the one with less of its usual serving is the second, and stays
  # it when it changes: 100 g of salad are a full serving, 125 g of tomatoes are not.
  defp portion_info(kitchen, others, %{band: "V"} = info, old) do
    shares =
      for {id, qty} <- others,
          food = kitchen.foods[id],
          is_number(qty),
          other = Bands.info(food),
          other.band == "V",
          do: Plates.share(other, qty)

    second? =
      shares != [] and Plates.second_role?(info.role) and
        case old do
          {food, qty} when is_number(qty) ->
            Plates.share(Bands.info(food), qty) < Enum.max(shares)

          _ ->
            old == nil
        end

    if second?, do: Map.put(info, :second, true), else: info
  end

  # Beside another condiment this one is the second, unless it takes the place of a
  # full serving.
  defp portion_info(kitchen, others, %{band: "T"} = info, old) do
    second? =
      Enum.any?(others, &follows_touch?(kitchen, &1, info.role)) and
        case old do
          nil -> true
          {food, qty} -> is_number(qty) and qty <= (Plates.most(Bands.info(food).role) || 0)
        end

    if second?, do: Map.put(info, :finish, true), else: info
  end

  defp portion_info(kitchen, others, info, old) do
    proteins = proteins(kitchen, others)

    side? =
      info.band == "P" and proteins != [] and
        (Plates.side_role?(info.role) or (old == nil and main_protein?(proteins)))

    if side?, do: Map.put(info, :side, true), else: info
  end

  # Whether the product `item` is a condiment that one of `role` can follow.
  defp follows_touch?(kitchen, {id, _}, role) do
    with %{} = food <- kitchen.foods[id],
         %{band: "T"} = first <- Bands.info(food) do
      Plates.follows?(role, first.role)
    else
      _ -> false
    end
  end

  defp proteins(kitchen, items) do
    for {id, _} <- items, food = kitchen.foods[id], info = Bands.info(food), info.band == "P" do
      info
    end
  end

  defp main_protein?(proteins), do: Enum.any?(proteins, &(not Plates.side_role?(&1.role)))

  # --------------------------------------------------------------- choice

  defp ranked(kitchen, rest, wanted, old) do
    context = context(kitchen, rest)
    old_id = if old, do: elem(old, 0)["id"]

    for option <- options(context, rest, wanted, old_id) do
      info = portion_info(kitchen, rest, option.info, old)
      Map.put(option, :qty, quantity(kitchen, option.food, info, old))
    end
  end

  defp candidates(%{track_groups: groups, foods: foods}, wanted) do
    for {{band, role}, ids} <- groups,
        same_place?(%{band: band, role: role}, wanted),
        id <- ids,
        do: {id, Map.fetch!(foods, id)}
  end

  defp candidates(kitchen, _), do: kitchen.foods

  # Ranking does not depend on quantity. Only calculate servings for rows
  # actually returned to a caller that needs them.
  defp options(context, rest, wanted, old_id) do
    legumes_first? = wanted.band == "L" and main_protein?(proteins(context, rest))

    for {id, food} <- candidates(context, wanted),
        not is_map_key(rest, id),
        id != old_id,
        info = Bands.info(food),
        is_map_key(context, :track_groups) or same_place?(info, wanted),
        wanted.band != "L" or info.family not in context.others,
        suits?(context, id, food, info) do
      home = (context.body["stock"][id] || 0) > 0
      score = score(context, id, food, info)
      priority = {legumes_first? and not Plates.side_role?(info.role), -score}

      %{
        id: id,
        food: food,
        info: info,
        home: home,
        basket: id in context.basket,
        score: score,
        priority: priority,
        rank: {priority, id}
      }
    end
    # Equivalents only reorders packs within a priority. Once a tier
    # fills the list, no lower tier needs a variant or a price comparison.
    |> Enum.group_by(& &1.priority)
    |> Enum.sort_by(&elem(&1, 0))
    |> Stream.flat_map(fn {_, tier} ->
      tier
      |> Enum.map(fn %{info: info, food: food} = option ->
        Map.put(option, :variant, Equivalents.variant(info.role, info.label, food))
      end)
      |> Equivalents.order(context.foods, context, :direct)
    end)
    |> distinct(context[:limit] || @limit)
  end

  # What a choice depends on: the kitchen and the other pieces of the dish.
  defp context(kitchen, rest) do
    kitchen = if is_map_key(kitchen, :likes), do: kitchen, else: prepare(kitchen)
    others = for {id, _} <- rest, food = kitchen.foods[id], do: {food, Bands.info(food)}

    timing = for {food, info} <- others, Plates.role?(info.role), do: Plates.timing(food, info)
    limit = if is_integer(kitchen[:minutes]), do: max(kitchen.minutes, Plates.hands(timing))

    Map.merge(kitchen, %{
      tastes: Rules.at(kitchen.body, kitchen[:place]),
      refused: Rules.refused_plates(kitchen.body, kitchen[:place]),
      never: never(kitchen.body, kitchen[:place]),
      beside: beside(kitchen, others),
      rest: Map.keys(rest),
      items: rest,
      others: for({_, info} <- others, do: info.family),
      pieces: placed(for {_, info} <- others, do: info),
      timing: timing,
      hands_limit: limit
    })
  end

  # The pieces by band. Of two condiments the first one is the one that counts.
  defp placed(infos) do
    pieces = Map.new(infos, &{&1.band, {&1, nil}})

    case Enum.filter(infos, &(&1.band == "T")) do
      [] -> pieces
      touches -> Map.put(pieces, "T", {first_touch(touches), nil})
    end
  end

  defp first_touch(touches), do: Enum.min_by(touches, &Plates.touch_rank/1)

  # The vegetable and the condiment that a new one has to go with. A written recipe can
  # have two that no plate would mix: changing one of them does not add a rule.
  defp beside(kitchen, others) do
    before = with({_, id} <- kitchen[:change], do: kitchen.foods[id])

    for band <- ~w(V T),
        [other] <- [for({_, %{band: ^band} = info} <- others, do: info)],
        before == nil or pair?(band, Bands.info(before), other, kitchen.table),
        into: %{},
        do: {band, other}
  end

  defp pair?("V", a, b, table), do: Plates.second_of?(a, b, table)

  defp pair?("T", a, b, table),
    do: Plates.finish_of?(a, b, table) or Plates.finish_of?(b, a, table)

  # The products of the dishes voted «Mai» for a meal like this, as in `Dispensa.Menu`.
  defp never(_, nil), do: []

  defp never(body, {_, slot}) do
    for {id, 1} <- body["recipe_ratings"] || %{},
        %{"items" => %{} = items} = recipe <-
          [body["recipes"][id] || Kitchen.catalog("recipes")[id]],
        slot in (recipe["slots"] || []),
        do: items |> Map.keys() |> Enum.sort()
  end

  defp suits?(context, id, food, info) do
    counts =
      case info.band == "T" && context.beside["T"] do
        %{} = other -> first_touch([info, other])
        _ -> info
      end

    pieces = Map.put(context.pieces, info.band, {counts, nil})

    Plates.accompaniments_fit?(pieces) and mixes?(context, info) and
      allowed?(context, id, food, info) and fits_time?(context, food, info) and
      not Enum.any?(pairs(context, info), &(&1 <= -2))
  end

  defp mixes?(%{beside: %{"V" => first}, table: table}, %{band: "V"} = info),
    do: info.family != first.family and Plates.second_of?(info, first, table)

  # A new second condiment follows the first. One that changes can also lead.
  defp mixes?(%{beside: %{"T" => other}, table: table} = context, %{band: "T"} = info) do
    info.family != other.family and
      if(context[:change],
        do: pair?("T", info, other, table),
        else:
          Plates.finish_of?(info, other, table) and
            Plates.finish_suits?(info, List.delete(context.others, other.family), table)
      )
  end

  # Alone, ketchup or capers only take the place of one of their kind.
  defp mixes?(context, %{band: "T"} = info) do
    not Plates.finish_only?(info.role) or
      with {_, id} <- context[:change],
           %{} = before <- context.foods[id] do
        Plates.finish_only?(Bands.info(before).role)
      else
        _ -> false
      end
  end

  defp mixes?(_, _), do: true

  defp pairs(context, info),
    do: for(other <- context.others, other, do: Pairings.score(context.table, info.family, other))

  # In a plate every product of the band competes, as in the menu. Elsewhere
  # only what plays the same part, such as a yogurt for a yogurt.
  defp same_place?(info, %{role: nil, band: "L"}),
    do: info.band == "P" and Plates.role?(info.role)

  defp same_place?(info, %{role: nil, band: "W"}),
    do: info.band == "V" and Plates.second_role?(info.role)

  defp same_place?(info, %{role: nil, band: "S"}),
    do: info.band == "T" and Plates.follower?(info.role)

  defp same_place?(info, %{role: nil, band: band}),
    do: info.band == band and Plates.role?(info.role)

  defp same_place?(info, wanted) do
    if Plates.role?(wanted.role) and wanted.role not in [:bread] do
      info.band == wanted.band and Plates.role?(info.role)
    else
      info.role != nil and
        Enum.any?(@groups, &(wanted.role in &1 and info.role in &1))
    end
  end

  defp allowed?(context, id, food, info) do
    body = context.body

    info.eligible and Planner.suggestible_food?(id, food) and
      body["ratings"][id] != 1 and id not in context.avoid and
      info.role not in context.unusable and
      not unwanted?(context, id, food, info) and
      Rules.plate(context.refused, [id | context.rest]) == [] and
      (context.never == [] or Enum.sort([id | context.rest]) not in context.never) and
      (not stock_only?(context, food) or enough?(context, food, served(context, info)))
  end

  # Another brand in a dish of the book of ideas leaves its steps: smoked tofu cut
  # for a wrap is not the diced one of a plate.
  defp unwanted?(%{tastes: []}, _, _, _), do: false

  defp unwanted?(%{tastes: tastes, foods: foods} = context, id, food, info) do
    case Rules.about?(tastes, food, info) && idea(context, id) do
      %{} = recipe ->
        rules = Enum.filter(tastes, &(&1["about"] in Rules.kinds(info, food)))
        match?({:out, _}, Rules.verdict(rules, recipe, %{id => 0}, slot(context), foods))

      false ->
        false

      nil ->
        Rules.keeps_out?(tastes, food, info)
    end
  end

  defp slot(%{place: {_, slot}}), do: slot

  defp idea(%{recipe: %{} = recipe, change: {items, old}, foods: foods} = context, new) do
    if slot(context) in ~w(lunch dinner),
      do: Ideas.change(recipe, items, items |> Map.delete(old) |> Map.put(new, 0), foods)
  end

  defp idea(_, _), do: nil

  defp stock_only?(kitchen, food),
    do: kitchen[:home] == true or Stores.stock_only?(food, kitchen.body["stores"])

  defp at_home(body, food), do: Stock.with_staples(body["stock"])[food["id"]] || 0

  # A side, a second vegetable or condiment needs less than a full serving.
  defp served(%{foods: foods, items: rest} = context, info) do
    old = with {items, id} <- context[:change], do: {foods[id], items[id]}
    portion_info(context, rest, info, old)
  end

  # At home, and enough for a serving.
  defp enough?(%{body: body}, food, info) do
    stock = at_home(body, food)

    if Plates.role?(info.role),
      do: stock > 0 and servings(body, food, info, true) != [],
      else: stock >= 0.5 * usual(info.role)
  end

  # A plate already longer than the time of the meal must not get any longer.
  defp fits_time?(%{hands_limit: limit, timing: others}, food, info) when is_integer(limit) do
    not Plates.role?(info.role) or
      Plates.hands([Plates.timing(food, info) | others]) <= limit
  end

  defp fits_time?(_, _, _), do: true

  # The same unit of the menu: one more product to buy is worth about ten.
  defp score(context, id, food, info) do
    body = context.body
    vote = body["ratings"][id] || if(id in context.likes, do: 4)
    stock = body["stock"][id] || 0

    3 * Enum.sum(pairs(context, info)) +
      if(stock > 0, do: 11, else: 0) +
      if(id in context.basket, do: 8, else: 0) +
      Enum.at([0, 0, -6, 0, 5, 9], vote || 0) +
      if(Stores.outside?(food, context.stores["preferred"]) and stock <= 0, do: -10, else: 0) +
      if(food["estimated"] == true, do: -1.5, else: 0) +
      if(Season.in_season?(food, info, context[:month]), do: 0, else: -5) -
      Rules.weight(context.tastes, food, info)
  end

  @variant_roles [:hummus, :tofu, :ready_tofu, :herb_tofu, :falafel, :tempeh, :strips, :patty]
  defp kind(food) do
    info = Bands.info(food)

    if info.role in @variant_roles,
      do: Equivalents.variant(info.role, info.label, food),
      else: info.family
  end

  # Two brands of the same thing are one choice, unless both are at hand.
  defp distinct(options, limit) do
    options
    |> Stream.transform(MapSet.new(), fn option, seen ->
      key = if option.info.role in @variant_roles, do: option.variant, else: option.info.family

      if key in seen and not (option.home or option.basket),
        do: {[], seen},
        else: {[option], MapSet.put(seen, key)}
    end)
    |> Enum.take(limit)
  end

  # ------------------------------------------------------------- quantity

  # A plate uses halves, thirds or whole packs. The size closest to the energy
  # of the piece it replaces wins, for a vegetable the one closest in weight.
  defp quantity(kitchen, food, info, old) do
    if Plates.role?(info.role) and (old == nil or main?(old)) do
      sizes =
        case servings(kitchen.body, food, info, stock_only?(kitchen, food)) do
          [] -> servings(kitchen.body, food, info, false)
          sizes -> sizes
        end

      case old do
        nil -> Enum.at(sizes, middle(sizes, food, info))
        {before, qty} -> Enum.min_by(sizes, &distance(&1, food, info, before, qty))
      end
    else
      dose = dose(food, info, old, whole?(kitchen.body, food))
      stock = at_home(kitchen.body, food)

      if stock_only?(kitchen, food) and stock > 0,
        do: min(dose, Product.round_qty(stock)),
        else: dose
    end
  end

  # A side, and what is counted whole, start from the smaller of the two middle
  # servings.
  defp middle(sizes, food, info) do
    if info[:side] || food["whole_pieces"],
      do: div(length(sizes) - 1, 2),
      else: div(length(sizes), 2)
  end

  defp whole?(body, food), do: is_map_key(body["use_whole"] || %{}, food["id"])

  defp servings(body, food, info, home?) do
    whole = whole?(body, food)
    sizes = Plates.sizes(food, info, scale(body), whole)
    if home?, do: Plates.at_home(sizes, food, info, at_home(body, food), whole), else: sizes
  end

  defp main?({food, _}), do: Plates.role?(Bands.info(food).role)

  defp distance(size, _, %{band: "V"}, _, qty), do: abs(size - qty)

  defp distance(size, food, %{band: "P"}, before, qty) do
    protein = abs(value(food, "protein", size) - value(before, "protein", qty))
    abs(energy(food, size) - energy(before, qty)) + 6 * protein
  end

  defp distance(size, food, _, before, qty), do: abs(energy(food, size) - energy(before, qty))

  # Breakfasts and snacks: the usual dose, moved towards the same energy.
  defp dose(%{"serving_g" => grams}, _, nil, _), do: grams

  defp dose(food, info, old, whole) do
    usual = usual(info.role)
    pack = info.piece

    target =
      case old do
        {before, qty} when is_number(qty) ->
          per_gram = energy(food, 1)
          if per_gram > 0, do: energy(before, qty) / per_gram, else: usual

        _ ->
          usual
      end

    wanted = target |> max(usual * 0.6) |> min(usual * 1.5)

    cond do
      whole && Portions.whole_pack(food) -> Portions.whole_pack(food)
      is_number(pack) and pack <= usual * 1.6 and pack >= usual * 0.5 -> Product.round_qty(pack)
      wanted < 20 -> max(round(wanted), 1)
      true -> round(wanted / 5) * 5
    end
  end

  @known MapSet.new(Components.roles())
  defp usual(role), do: if(role in @known, do: Components.fetch!(role).dose, else: 60)

  defp scale(body), do: (body["targets"]["kcal"] || 2100) / 2100

  defp energy(food, qty), do: value(food, "kcal", qty)

  defp value(food, key, qty) do
    case food[key] do
      n when is_number(n) -> n * qty / 100
      _ -> 0.0
    end
  end

  @doc "The energy share a meal should have, from the plan. Used to describe a dish."
  def target(body, slot) do
    shares = body["plan"]["shares"]
    share = if shares, do: shares[slot] / 100, else: Menu.shares()[slot]
    round((body["targets"]["kcal"] || 0) * share)
  end
end
