defmodule Dispensa.Menu do
  @moduledoc """
  Plan the week starting from the packs, not from 28 separate dishes.

  A lunch or a dinner is a plate of pieces (`Dispensa.Plates`) or one of the
  reviewed recipes. Beside a protein and a vegetable a plate can have a small
  serving of legumes, kept under the band "L", a second vegetable ("W") and,
  after its condiment, a second one ("S"). Breakfasts and snacks are whole
  dishes. The search moves one piece at a time and weighs, in the same unit of
  measure:

  * how close each day and the whole week are to the plan of the consultation,
    with what was eaten outside the menu (`opts.extras`) already counted;
  * how many products have to be bought, and what would be left open;
  * how well the pieces go together, and what the person voted;
  * the variety between one meal and the next.

  One more product to buy is worth 10 points. A slightly better pairing never
  justifies a longer shopping list on its own, a real improvement of the diet
  does. The search is a simulated annealing with a fixed number of steps and a
  seed: the same request always gives the same menu. It is a good menu and not
  a proven optimum.

  Hard rules are never traded: locked meals, votes of "Mai", the vegan screen,
  the time available, strict shops, clashing pairs.
  """
  alias Dispensa.{
    Bands,
    Cookbook,
    Costs,
    Equivalents,
    Greens,
    Habits,
    Ideas,
    MealKind,
    Novelty,
    Pairings,
    Planner,
    Plates,
    Portions,
    Rules,
    Schemes,
    Season,
    Stock,
    Sweets,
    Taste,
    Times
  }

  alias Dispensa.DynamicRecipes.Pantry

  @slots ~w(breakfast lunch snack dinner)
  @main ~w(lunch dinner)
  @index Map.new(Enum.with_index(@slots))
  # What a combination known as a whole is worth, beyond its pairs.
  @classic 6.0
  # Legumes beside a protein have to be worth it: they are not on every plate.
  @side 3.0
  @shares %{"breakfast" => 0.25, "lunch" => 0.31, "snack" => 0.14, "dinner" => 0.30}
  @zero {0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0}
  # Snacks that are sweet, of which from a packet, variants and discoveries.
  @wanted {0, 0, 0, 0}
  @classes {__MODULE__, :classes}
  # What a plate is, and then what is beside it.
  @leading %{"U" => 0, "P" => 1, "L" => 2, "V" => 3, "W" => 4, "B" => 5}

  @defaults %{
    kcal: 2400,
    protein: 130,
    carbs: 290,
    fat: 80,
    fiber: nil,
    salt: nil,
    gluten: false,
    adaptive: true,
    ratings: %{},
    recipe_ratings: %{},
    use_whole: %{},
    use_soon: %{},
    likes: MapSet.new(),
    wishes: [],
    taste: nil,
    pairings: nil,
    stock: %{},
    stores: %{"preferred" => [], "strict" => false},
    requested: nil,
    locks: %{},
    consumed_keys: [],
    closed: %{},
    mirror: %{},
    extras: %{},
    minutes: %{},
    shares: @shares,
    day_factor: %{},
    variety: "media",
    breakfast: "dolce",
    familiar: MapSet.new(),
    avoid: %{},
    avoid_ids: MapSet.new(),
    prices: %{},
    remaining: nil,
    first_day: 0,
    month: nil,
    expiries: %{},
    seed: 0,
    steps: nil,
    home: false,
    reserved: %{},
    unusable: MapSet.new(),
    at_most: %{},
    must: [],
    only: nil,
    search: false,
    rules: [],
    sweets: nil,
    novelty: nil
  }

  # How often a product may come back in the main meals of a week, how many
  # different proteins, vegetables and bases are expected.
  @variety %{
    "bassa" => %{
      max: 4,
      p: 4,
      v: 4,
      b: 3,
      breakfast: 1,
      snack: 1,
      recipes: 1,
      ideas: 2,
      functions: 1
    },
    "media" => %{
      max: 3,
      p: 5,
      v: 5,
      b: 4,
      breakfast: 3,
      snack: 2,
      recipes: 2,
      ideas: 3,
      functions: 2
    },
    "alta" => %{
      max: 2,
      p: 7,
      v: 7,
      b: 5,
      breakfast: 4,
      snack: 3,
      recipes: 3,
      ideas: 4,
      functions: 3
    }
  }

  # `ideas` are the dishes of the book, `functions` those written by function.
  # What a week without one of them misses: enough
  # for the two or three products that only that dish needs.
  @idea 30.0

  def shares, do: @shares

  # The daily amount of vegetables and fruit recommended by the WHO, in grams.
  @greens 400

  @doc """
  Fill `opts.requested`. `recipes` are the whole dishes that may be used, with
  the snapshots of the locked meals. `opts.mirror` maps a meal to another one
  that receives the same dish, when the person cooks twice as much. Returns the
  servings by `{day, slot}` and the plates composed here, by ID.
  """
  def plan(foods, recipes, opts) do
    ctx = prepare(foods, recipes, opts)
    state = start(ctx)

    state =
      if ctx.free == {} do
        state
      else
        rng = :rand.seed_s(:exsss, {ctx.opts.seed + 1, 7919, 104_729})
        polish(ctx, anneal(ctx, state, rng))
      end

    Process.delete(@classes)
    output(ctx, state)
  end

  @doc """
  Other dishes for the only meal of `opts.requested`, best first: the best plate
  around each protein and the best serving of each whole dish, chosen so that
  they do not resemble each other. Same shape as `plan/3`, one for each dish.

  Whoever looks for another dish wants one that works: here their favourites come
  first and a combination known as a whole counts twice. The person can ask for
  something, in `opts`:

  * `home: true`: only what is in `stock`, in quantities that are there. What
    the other meals need is not in the way, but a product that no meal in
    `reserved` counts on comes first;
  * `must`: sets of products, a plate has at least one of each;
  * `only`: a function that accepts or refuses a dish, `%{id, parts, hands}`;
  * `at_most`: the largest quantity of some products.

  With `:all` as `count` every dish comes back, the best first, whatever they have
  in common.
  """
  def choices(foods, recipes, opts, count) do
    ctx = prepare(foods, recipes, opts)

    case ctx.free do
      {n} ->
        state = locked(ctx)

        cost = fn meal ->
          case change(ctx, state, [{n, meal}]) do
            nil -> :unavailable
            next -> next.total + promised(ctx.opts, meal) - sure(ctx, meal)
          end
        end

        only = ctx.opts.only || fn _ -> true end

        (best_plates(ctx, n, cost) ++ best_servings(ctx, n, cost))
        |> Enum.reject(fn {cost, _} -> cost == :unavailable end)
        |> Enum.filter(fn {_, meal} -> dish?(meal) and only.(meal) end)
        |> cheapest()
        |> then(
          &if(count == :all,
            do: Enum.map(&1, fn {_, meal} -> meal end),
            else: different(&1, count)
          )
        )
        |> Enum.map(&output(ctx, %{meals: %{n => &1}}))

      _ ->
        []
    end
  end

  # More than any difference between two dishes.
  @first 100.0
  defp sure(ctx, meal) do
    vote = if meal.pieces, do: ctx.votes[meal.dish], else: ctx.opts.recipe_ratings[meal.id]
    if(vote == 5, do: @first, else: 0.0) + if(meal[:classic], do: @classic, else: 0.0)
  end

  # Tofu with yeast is a snack, whatever the numbers say.
  defp dish?(%{pieces: %{"P" => _} = pieces}), do: Enum.any?(~w(V B U), &is_map_key(pieces, &1))
  defp dish?(_), do: true

  # At home, but a meal of the coming days counts on it.
  defp promised(%{home: true} = opts, meal) do
    3.0 *
      Enum.count(meal.parts, fn {id, q} ->
        need = opts.reserved[id] || 0
        need > 0 and (opts.stock[id] || 0) - need < q
      end)
  end

  defp promised(_, _), do: 0.0

  @doc "The cost of a finished plan and its parts, for tests and measurements."
  def explain(foods, recipes, opts) do
    ctx = prepare(foods, recipes, opts)
    state = start(ctx)
    rng = :rand.seed_s(:exsss, {ctx.opts.seed + 1, 7919, 104_729})
    state = polish(ctx, anneal(ctx, state, rng))

    {output(ctx, state),
     Map.take(state, [:total, :fsum, :dsum, :wcost, :score, :adj, :ccost, :scost])}
  end

  @doc false
  # For the tests: the dishes the week should not forget.
  def remembered(foods, recipes, opts),
    do: foods |> prepare(recipes, opts) |> Map.fetch!(:favourites) |> Tuple.to_list()

  # ---------------------------------------------------------------- request

  defp prepare(foods, recipes, opts) do
    opts = Map.merge(@defaults, Map.reject(Map.new(opts), fn {_, v} -> is_nil(v) end))
    opts = %{opts | month: opts.month || Date.utc_today().month}
    all = Map.new(recipes, &{&1["id"], &1})
    info = opts[:food_index] || Bands.index(foods)
    taste = opts.taste || Taste.none()
    table = learn(opts.pairings || Pairings.table(%{}), opts.recipe_ratings, all, info)

    preferred = opts.stores["preferred"] || []

    ctx = %{
      foods: foods,
      info: info,
      opts: opts,
      recipes: all,
      taste: taste,
      table: table,
      rules: @variety |> Map.get(opts.variety, @variety["media"]) |> known_dishes(opts.novelty),
      scale: scale(opts),
      votes: plate_votes(opts.recipe_ratings, all),
      refused_plates: refused_plates(opts.recipe_ratings, all),
      slower: slower_plates(all),
      recent: Map.get(taste, :eaten, []),
      preferred: preferred,
      # The tastes with a context. `rules` above are those of the variety.
      tastes: opts.rules
    }

    requested =
      for {day, slot} = k <- opts.requested || for(d <- 0..6, s <- @slots, do: {d, s}),
          not is_map_key(opts.locks, k),
          opts.closed[k] == nil,
          do: {number(k), day, slot}

    limits = Map.new(requested, fn {n, d, s} -> {n, opts.minutes[{d, s}] || 999} end)
    wanted = limits |> Map.values() |> Enum.uniq()
    main? = Enum.any?(requested, fn {_, _, s} -> s in @main end)
    pieces = if main?, do: pieces(ctx), else: %{}

    recipe_ids =
      for r <- recipes,
          {id, _} <- r["items"],
          is_map_key(foods, id),
          into: MapSet.new(),
          do: id

    nutrients =
      for id <- recipe_ids, into: %{} do
        {id, per_unit(Map.fetch!(foods, id), Map.fetch!(info, id))}
      end

    ctx = Map.put(ctx, :nutrients, nutrients)
    dishes = dishes(ctx, recipes)

    pools = Map.new(wanted, &{&1, pool(pieces, &1)})

    whole =
      for {n, day, slot} <- requested, into: %{} do
        {n, whole(dishes, {day, slot}, limits[n], all, opts)}
      end

    whole_by_id =
      Map.new(whole, fn {n, ds} -> {n, Map.new(Tuple.to_list(ds), &{&1.id, &1})} end)

    by_id =
      for({band, all} <- pieces, band not in ~w(L W S), o <- all, into: %{}, do: {o.id, o})

    # The pieces that go beside another one of their kind: legumes, a second vegetable
    # or condiment.
    sides = Map.new(Enum.flat_map(~w(L W S), &(pieces[&1] || [])), &{&1.id, &1})

    ctx =
      Map.merge(ctx, %{
        limits: limits,
        pools: pools,
        whole: whole,
        whole_by_id: whole_by_id,
        by_id: by_id,
        sides: sides,
        ideas: count_ideas(whole),
        singles: singles(recipes),
        wished: wished(opts.wishes, pieces),
        avoided: avoided(ctx, all)
      })

    # A time that no dish respects leaves the meal open instead of breaking
    # the rule. The screen explains why and offers to change it.
    free =
      for {n, _, slot} <- requested,
          whole[n] != {} or (slot in @main and complete?(pools[limits[n]], opts)),
          do: n

    mirror =
      for {from, to} <- opts.mirror,
          number(from) in free,
          not is_map_key(opts.locks, to),
          into: %{},
          do: {number(from), number(to)}

    followers = Map.new(mirror, fn {_, to} -> {to, true} end)
    free = Enum.reject(free, &is_map_key(followers, &1))
    turns = favourite_products(ctx, free) |> falafel_turn(ctx, free) |> fresh_turns(ctx, free)
    multiple = match?([_, _ | _], free)

    fact_ids =
      recipe_ids
      |> MapSet.union(MapSet.new(Map.keys(by_id)))
      |> MapSet.union(MapSet.new(Map.keys(sides)))

    facts =
      for id <- fact_ids, into: %{} do
        {id, facts(ctx, id, Map.get(turns, id, 0.0), multiple)}
      end

    cover(
      Map.merge(ctx, %{
        facts: facts,
        limited: limited_stock(ctx),
        free: List.to_tuple(free),
        mirror: mirror,
        followers: followers,
        favourites: ctx |> favourites(free) |> List.to_tuple(),
        light: light_favourites(ctx, free),
        quota: quota(ctx, free)
      })
    )
  end

  # The first serving of one favourite can be worth an extra stop
  # (10 to buy, 22 outside the usual shops, 18 for the stop) and the
  # extra cost of a different plate in a larger catalogue.
  # Two more can join it when they fit. Scale down for a partial week and
  # leave individual changes and the list of alternatives alone.
  @product_turns [75.0, 16.0, 16.0]
  defp favourite_products(ctx, free) do
    days = free |> Enum.map(&div(&1, 4)) |> Enum.uniq() |> length()
    ids = for {id, 5} <- ctx.opts.ratings, buyable?(ctx, id), do: id

    if days < 3 or ids == [] do
      %{}
    else
      # A meal already eaten still counts, though it no longer needs shopping.
      served =
        for {_, recipe} <- ctx.opts.locks, {id, _} <- ctx.recipes[recipe]["items"] || [], do: id

      # Start with those absent last week. The seed breaks ties on a redraw.
      (ids -- served)
      |> Enum.sort_by(&{&1 in ctx.opts.familiar, :erlang.phash2({ctx.opts.seed, &1}), &1})
      |> Stream.filter(&candidate?(ctx, free, &1))
      |> Enum.zip(@product_turns)
      |> Map.new(fn {id, weight} -> {id, weight * days / 7} end)
    end
  end

  # For a first serving of falafel, prefer the photographed label over
  # estimates at the same shop. Only at a preferred shop, and leave
  # the rotation alone if a variety is already liked, familiar or in stock.
  defp falafel_turn(turns, ctx, free) do
    mains = Enum.count(free, &(rem(&1, 2) == 1))

    with true <- mains >= 6,
         available = for({_, %{role: :falafel} = o} <- ctx.by_id, do: o),
         false <- Enum.any?(available, &(&1.keep or &1.id in ctx.opts.familiar)),
         [%{id: id}] <- Enum.filter(available, &is_integer(ctx.foods[&1.id]["label_revision"])),
         {:in, shop} <- shop_of(ctx, id),
         true <- shop in (ctx.opts.stores["preferred"] || []),
         nil <- vote(ctx.opts, id),
         true <- candidate?(ctx, free, id) do
      Map.put(turns, id, 12.0 * mains / 14)
    else
      _ -> turns
    end
  end

  # Loose vegetables, potatoes and avocado in season take turns, one of each kind a
  # week. On cost alone the same few that fit everywhere would always win, and an
  # avocado, good for one or two plates, would never be worth its place in the list.
  # The same goes for the vegetables sold ready or frozen: two kinds a week, so that
  # green beans and champignons get their chance beside the usual ones.
  # Who asks for nothing new keeps the foods already known.
  @fresh_turn 12.0
  defp fresh_turns(turns, %{opts: %{novelty: %{level: "none"}}}, _), do: turns

  defp fresh_turns(turns, ctx, free) do
    days = free |> Enum.map(&div(&1, 4)) |> Enum.uniq() |> length()

    if days < 3 do
      turns
    else
      # The seed grows by seven from one week to the next, and by one on a redraw.
      seed = ctx.opts.seed || 0
      turn = Integer.floor_div(seed, 7) + Integer.mod(seed, 7)
      # Nobody cleans vegetables in the minutes of a quick meal.
      calm = Enum.reject(free, &Greens.hurry?(ctx.limits[&1]))
      # Do not let a discretionary purchase displace perishable stock.
      use_home =
        Enum.any?(ctx.opts.stock, fn {id, q} ->
          q > 0 and match?(%{perishable: true}, ctx.info[id])
        end)

      ctx.by_id
      |> Map.keys()
      |> Enum.filter(&fresh_turn?(ctx, &1))
      |> Enum.group_by(&fresh_group(ctx.info[&1].role))
      |> Enum.flat_map(fn
        {:packed, ids} -> packed_turns(ctx, ids, turn, free)
        {:rich, ids} -> [in_turn(ctx, ids, turn, free)]
        {_, ids} -> [in_turn(ctx, ids, turn, calm)]
      end)
      |> Enum.reject(&is_nil/1)
      |> Enum.reduce(turns, fn id, acc ->
        # Avocado and potatoes compete with both a base and a topping.
        weight =
          if not use_home and fresh_group(ctx.info[id].role) == :rich,
            do: 2 * @fresh_turn,
            else: @fresh_turn

        case Enum.find(rest ++ before, &candidate?(ctx, places, &1)) do
          nil ->
            turns

          id ->
            # A less usual base pays a variety penalty. Avocado can only
            # accompany a narrow range of raw sides. Compensate once,
            # only on their seasonal turn.
            reward =
              case ctx.info[id].role do
                :potatoes -> if Plates.usual(ctx.info[id].family) > 0, do: 20.0, else: @fresh_turn
                :avocado -> 16.0
                _ -> @fresh_turn
              end

            Map.put_new(turns, id, reward * days / 7)
        end
      end)
    end
  end

  defp fresh_turn?(ctx, id) do
    food = ctx.foods[id]
    info = ctx.info[id]

    group = fresh_group(info.role)

    group != nil and (group == :packed or Season.loose?(food, info)) and
      Season.in_season?(food, info, ctx.opts.month) and buyable?(ctx, id) and
      vote(ctx.opts, id) in [nil, 3]
  end

  defp fresh_group(role) when role in [:avocado, :potatoes], do: :rich
  defp fresh_group(:fresh_vegetable), do: :cooked
  defp fresh_group(role) when role in [:raw_vegetable, :salad, :vegetable, :carrot], do: :raw

  defp fresh_group(role)
       when role in ~w(ready_vegetable frozen_vegetable frozen_spinach frozen_mushrooms
                       green_beans artichokes)a,
       do: :packed

  defp fresh_group(_), do: nil

  # Only pieces and recipes already admitted for a free meal can take a turn.
  defp candidate?(ctx, free, id) do
    piece = ctx.by_id[id]

    Enum.any?(free, fn n ->
      (piece != nil and rem(n, 2) == 1 and piece.hands <= ctx.limits[n]) or
        Enum.any?(Tuple.to_list(ctx.whole[n]), &is_map_key(ctx.recipes[&1.id]["items"], id))
    end)
  end

  # The dishes voted "Preferito" or "Spesso" that a week should not forget, as
  # the pieces or the recipe that make them. When they are many they take turns:
  # the first is worth a few products more, the others come if they fit.
  @favourites 3
  @worth %{first: 105.0, others: 22.0, often: 9.0}
  defp favourites(ctx, free) do
    main = Enum.filter(free, &(rem(&1, 2) == 1))
    whole = for n <- main, dish <- Tuple.to_list(ctx.whole[n]), into: %{}, do: {dish.id, dish}

    for {id, vote} <- ctx.opts.recipe_ratings,
        vote in [4, 5],
        r = ctx.recipes[id],
        not light?(r) do
      # Ketchup and the like have only their place as a second condiment.
      options = Enum.map(Map.keys(r["items"]), &(ctx.by_id[&1] || ctx.sides[&1]))
      pieces = if Enum.all?(options), do: on_plate(options, ctx.sides)

      found =
        cond do
          dish = whole[id] ->
            %{dish: dish.id, pieces: nil, keys: [dish_id(r)]}

          # With other brands an idea is still one favourite, not two.
          pieces != nil and not Ideas.idea?(r) ->
            %{
              dish: nil,
              pieces: pieces,
              keys: [id, {:exact_plate, Enum.sort(Map.keys(r["items"]))}]
            }

          true ->
            nil
        end

      if found, do: {-vote, :erlang.phash2({ctx.opts.seed, id}), found}
    end
    |> Enum.filter(& &1)
    |> take_turns()
  end

  # The same for the precise breakfasts and snacks, each at its own meal. The key is
  # the one of tally/4.
  defp light_favourites(ctx, free) do
    for index <- [0, 2],
        places = Enum.filter(free, &(rem(&1, 4) == index)),
        found <- take_turns(light_favourites(ctx, places, index)),
        do: found
  end

  defp light_favourites(ctx, places, index) do
    for {id, vote} <- ctx.opts.recipe_ratings,
        vote in [4, 5],
        r = ctx.recipes[id],
        light?(r),
        Enum.any?(places, &is_map_key(ctx.whole_by_id[&1], id)),
        do:
          {-vote, :erlang.phash2({ctx.opts.seed, id}),
           %{dish: id, pieces: nil, keys: [{index, kind_of(r) || id}]}}
  end

  defp take_turns(found) do
    found
    |> Enum.sort()
    |> Enum.uniq_by(fn {_, _, found} -> found.keys end)
    |> Enum.take(@favourites)
    |> Enum.with_index(fn
      {-5, _, found}, 0 -> Map.put(found, :weight, @worth.first)
      {-5, _, found}, _ -> Map.put(found, :weight, @worth.others)
      {_, _, found}, _ -> Map.put(found, :weight, @worth.often)
    end)
  end

  # The pieces of a known dish in their places, each in its usual serving, or nil
  # when two of them want the same place. Of two proteins, the legumes that can
  # be a side take the side's place, and of two condiments the one that finishes.
  defp on_plate(options, sides) do
    beside =
      for band <- ~w(P V T),
          [_, _ | _] = same <- [Enum.filter(options, &(&1.band == band))],
          side = same |> last_first(band) |> Enum.find(&is_map_key(sides, &1.id)),
          into: MapSet.new(),
          do: side.id

    options = Enum.map(options, &if(&1.id in beside, do: sides[&1.id], else: &1))
    pieces = Map.new(options, &{&1.band, {&1, div(tuple_size(&1.sizes), 2)}})
    if map_size(pieces) == length(options), do: pieces
  end

  defp last_first(same, "T"), do: Enum.sort_by(same, &Plates.touch_rank/1, :desc)
  defp last_first(same, _), do: Enum.reverse(same)

  # What a plate is, whatever the finishing touches.
  defp kind(pieces), do: for({band, {o, _}} <- pieces, band not in ~w(T S), do: o.id)

  # Each thing the person said they like, as the kinds of pieces that grant it.
  defp wished(wishes, pieces) do
    for ids <- wishes,
        kinds =
          for(
            {band, key} <- [{"P", :p}, {"L", :l}, {"U", :p}, {"V", :v}, {"W", :v}, {"B", :b}],
            option <- pieces[band] || [],
            option.id in ids,
            uniq: true,
            do: {key, option.family}
          ),
        kinds != [],
        do: kinds
  end

  defp number({day, slot}), do: day * 4 + @index[slot]
  defp unnumber(n), do: {div(n, 4), Enum.at(@slots, rem(n, 4))}

  # Servings follow the energy of the main meals, 1.0 for a 2,100 kcal day.
  defp scale(opts), do: opts.kcal * 1.0 / 2100

  # Energy, protein, carbohydrates, fat, salt, fibre, vegetables and fruit.
  defp per_unit(f, info) do
    greens = if info.band == "V", do: 1.0, else: 0.0

    {n(f["kcal"]), n(f["protein"]), n(f["carbs"]), n(f["fat"]), n(f["salt"]), n(f["fiber"]),
     greens}
  end

  defp n(x) when is_number(x), do: x / 100
  defp n(_), do: 0.0

  @doc """
  The shop where each product would be bought: `{:in, shop}`, `{:out, shop}` when
  it is not one of the preferred ones, nil when it is sold everywhere. The first
  preferred shop wins.
  """
  def shops(foods, stores) do
    preferred = stores["preferred"] || []
    Map.new(foods, fn {id, f} -> {id, shop(f, preferred)} end)
  end

  @doc false
  def shop(f, preferred) do
    store = f["store"]
    also = f["also_at"]

    cond do
      is_nil(store) or store == "Base" or (is_map(also) and is_map_key(also, "Base")) ->
        nil

      preferred == [] ->
        {:in, store}

      true ->
        case find_preferred(preferred, store, also) do
          nil -> {:out, store}
          shop -> {:in, shop}
        end
    end
  end

  defp find_preferred([], _, _), do: nil
  defp find_preferred([shop | _], shop, _), do: shop
  defp find_preferred([shop | _], _, also) when is_map(also) and is_map_key(also, shop), do: shop
  defp find_preferred([_ | rest], store, also), do: find_preferred(rest, store, also)

  defp shop_of(ctx, id) do
    case Map.get(ctx.foods, id) do
      nil -> nil
      f -> shop(f, ctx.preferred)
    end
  end

  # The book of ideas asks for a few of its dishes every week. Who wants none, or few,
  # new dishes is not asked to try them.
  defp known_dishes(rules, %{level: "none"}), do: %{rules | ideas: 0, functions: 0}
  defp known_dishes(rules, %{level: "few"}), do: %{rules | ideas: 1, functions: 1}
  defp known_dishes(rules, _), do: rules

  # A vote on a dish speaks for the pairs inside it.
  defp learn(table, ratings, recipes, info) do
    votes =
      for {id, vote} <- ratings,
          vote in [1, 2, 4, 5],
          items = get_in(recipes, [id, "items"]),
          is_map(items),
          families =
            for({food, _} <- items, i = info[food], i.band in ~w(P V B U), i.family, do: i.family),
          a <- families,
          b <- families,
          a < b,
          do: {{a, b}, (vote - 3) / 2}

    votes
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.reduce(table, fn {pair, values}, acc ->
      Map.update(acc, pair, bonus(values), &(&1 + bonus(values)))
    end)
  end

  defp bonus(values), do: 1.2 * Enum.sum(values) / (length(values) + 1)

  # A plate is recognised by its products, whatever the quantities.
  defp plate_votes(ratings, recipes) do
    for {id, vote} <- ratings,
        items = get_in(recipes, [id, "items"]),
        is_map(items),
        # The vote on an invented breakfast is not one on the same products at dinner.
        not light?(recipes[id]),
        into: %{} do
      {items |> Map.keys() |> Enum.sort(), vote}
    end
  end

  # A refused composed plate stays refused when an optional side or garnish
  # is added. A positive vote on the resulting dish is a more specific choice.
  defp refused_plates(ratings, recipes) do
    for {id, 1} <- ratings,
        %{"template" => "piatto", "items" => items} <- [recipes[id]],
        is_map(items) and map_size(items) > 0,
        do: Map.keys(items)
  end

  defp refused_plate?(_, _, vote) when vote in [4, 5], do: false

  defp refused_plate?(ctx, ids, _),
    do: Enum.any?(ctx.refused_plates, fn refused -> refused -- ids == [] end)

  # The minutes that the person needed beyond those of the recipe, see
  # `Dispensa.Trials.timed/2`, for the plates put together here. An idea or an
  # invented dish with the same products is cooked in another way.
  defp slower_plates(recipes) do
    for {_, %{"template" => "piatto", "stated" => stated, "total" => total} = r} <- recipes,
        into: %{},
        do: {r["items"] |> Map.keys() |> Enum.sort(), total - stated}
  end

  # One dish and not a family of them: invented, saved by the person, a cream or a
  # real recipe.
  # It comes once a week.
  defp single?(recipe),
    do:
      recipe["invented"] == true or is_binary(recipe["saved"]) or Pantry.tied?(recipe) or
        Cookbook.real?(recipe)

  defp main?(recipe), do: Enum.any?(recipe["slots"] || [], &(&1 in @main))
  defp light?(recipe), do: single?(recipe) and not main?(recipe)

  # As tally/4 counts them.
  defp singles(recipes) do
    for r <- recipes,
        single?(r) or String.starts_with?(r["original_id"] || r["id"], "my-"),
        into: %{},
        do: {if(main?(r), do: dish_id(r), else: kind_of(r) || dish_id(r)), true}
  end

  # What two breakfasts have in common: the technique, unless the person saved
  # that very dish. Every cream of one technique is the same cream.
  defp kind_of(recipe) do
    if is_binary(recipe["saved"]) and not Pantry.tied?(recipe),
      do: recipe["original_id"] || recipe["id"],
      else: recipe["template"]
  end

  defp avoided(ctx, recipes) do
    Map.new(ctx.opts.avoid, fn {key, ids} ->
      sets = for id <- ids, items = get_in(recipes, [id, "items"]), do: Enum.sort(Map.keys(items))
      {number(key), %{ids: MapSet.new(ids), sets: MapSet.new(sets)}}
    end)
  end

  # ---------------------------------------------------------------- products

  # Reserve room for different flavours ahead of duplicate packs.
  @per_family %{"P" => 3, "L" => 2, "V" => 3, "W" => 2, "B" => 3, "T" => 2, "S" => 2, "U" => 3}

  defp pieces(ctx) do
    opts = ctx.opts
    {base_foods, base_entries} = base_plates()

    options =
      if ctx.foods === base_foods do
        for {id, places_list} <- base_entries,
            f = Map.fetch!(base_foods, id),
            Map.get(opts.ratings, id) != 1,
            not MapSet.member?(opts.avoid_ids, id),
            available?(ctx, id, f),
            hd(places_list).role not in opts.unusable,
            as <- places_list,
            option = piece(ctx, id, f, as),
            option.sizes != [],
            do: option
      else
        for {id, f} <- ctx.foods,
            i = Map.fetch!(ctx.info, id),
            i.band in ~w(P V B T U),
            i.eligible and Plates.role?(i.role),
            Planner.suggestible_food?(id, f),
            Map.get(opts.ratings, id) != 1,
            not MapSet.member?(opts.avoid_ids, id),
            available?(ctx, id, f),
            i.role not in opts.unusable,
            as <- places(i),
            option = piece(ctx, id, f, as),
            option.sizes != [],
            do: option
      end

    liked = for {ids, vote} <- ctx.votes, vote in [4, 5], id <- ids, into: MapSet.new(), do: id
    asked = for group <- opts.must, o <- asked(options, group), into: liked, do: o.id

    options
    |> tasted(ctx)
    |> Enum.group_by(&{&1.band, &1.family})
    |> Enum.reduce(%{}, fn {{band, _}, options}, acc ->
      ranked = Equivalents.order(options, ctx.foods, opts, :direct)
      distinct = Enum.uniq_by(ranked, & &1.variant)
      # Keep fallbacks when a different portion or macro profile is needed
      # for the plan, or a swap or a dish veto rules out the first pack.
      choices =
        if opts.avoid != %{} or map_size(ctx.votes) > 0 do
          Enum.uniq(distinct ++ ranked)
        else
          Enum.uniq_by(distinct ++ ranked, fn o ->
            f = ctx.foods[o.id]

            {o.variant, o.hands, f["kcal"], f["protein"], f["carbs"], f["fat"], f["salt"],
             f["fiber"]}
          end)
        end

      kept = Enum.take(choices, @per_family[band])
      # A favourite, something at home, asked for or part of a dish the person
      # likes is never hidden by another brand.
      retained =
        Enum.filter(ranked, fn o ->
          o.keep or o.id in asked or
            (o.role == :falafel and is_integer(ctx.foods[o.id]["label_revision"]))
        end)

      # Retain different macro profiles for the optimizer, but when the
      # same variant is available prefer the pack selected above. This also
      # lets a genuine saving offset last week's three-point buying bonus.
      first = MapSet.new(distinct, & &1.id)

      kept =
        Enum.uniq(kept ++ retained)
        |> Enum.map(fn o ->
          # Only retained packs need a nutrient vector for each portion.
          nutrients = per_unit(ctx.foods[o.id], ctx.info[o.id])
          sizes = List.to_tuple(for q <- o.sizes, do: {q, times(nutrients, q)})
          Map.put(%{o | sizes: sizes}, :alternative, o.id not in first)
        end)

      Map.update(acc, band, kept, &(kept ++ &1))
    end)
  end

  # What the person said of a food goes with every piece made of it. The ones that no
  # meal of the week can have leave before the brands are chosen.
  defp tasted(options, %{tastes: []}), do: options

  defp tasted(options, ctx) do
    asked = for {day, slot} = k <- ctx.opts.requested || [], do: {number(k), day, slot}

    for o <- options,
        tastes = Rules.piece(ctx.tastes, Map.fetch!(ctx.foods, o.id), Map.fetch!(ctx.info, o.id)),
        tastes == [] or asked == [] or
          Enum.any?(asked, fn {n, _, slot} -> slot in @main and not Rules.out?(tastes, n) end) do
      if tastes == [], do: o, else: Map.put(o, :tastes, tastes)
    end
  end

  # Nil for a plate that a rule keeps out of this meal.
  defp plate_tastes(%{tastes: []}, _, _, _), do: []

  defp plate_tastes(ctx, n, options, ids) do
    tastes = Rules.plate(ctx.tastes, ids) ++ Enum.flat_map(options, &Map.get(&1, :tastes, []))
    if Rules.out?(tastes, n), do: nil, else: tastes
  end

  defp put_tastes(meal, []), do: meal
  defp put_tastes(meal, tastes), do: Map.put(meal, :tastes, tastes)

  defp base_plates do
    Dispensa.Kitchen.catalog_index({__MODULE__, :base_plates}, fn foods ->
      info = Bands.index(foods)

      for {id, f} <- foods,
          i = Map.fetch!(info, id),
          i.band in ~w(P V B T U),
          i.eligible and Plates.role?(i.role),
          Planner.suggestible_food?(id, f),
          do: {id, places(i)}
    end)
  end

  # Legumes are a protein, and can also be the side of another one.
  defp places(%{band: "P"} = i),
    do: if(Plates.side_role?(i.role), do: [i, Map.put(i, :side, true)], else: [i])

  # A vegetable can also be the second one, in a smaller serving.
  defp places(%{band: "V"} = i),
    do: if(Plates.second_role?(i.role), do: [i, Map.put(i, :second, true)], else: [i])

  # Some condiments can follow another one, a few only do that.
  defp places(%{band: "T"} = i) do
    cond do
      Plates.finish_only?(i.role) -> [Map.put(i, :finish, true)]
      Plates.follower?(i.role) -> [i, Map.put(i, :finish, true)]
      true -> [i]
    end
  end

  defp places(i), do: [i]

  # The best products among those that answer to one request.
  @asked 6
  defp asked(options, group) do
    options
    |> Enum.filter(&(&1.id in group))
    |> Enum.sort_by(& &1.rank)
    |> Enum.take(@asked)
  end

  # A taste told in the consultation counts as "Spesso" until there is a vote.
  defp vote(opts, id), do: opts.ratings[id] || if(id in opts.likes, do: 4)

  defp available?(ctx, id), do: (Map.get(ctx.opts.stock, id) || 0) > 0 or buyable?(ctx, id)

  defp available?(ctx, id, f),
    do: (Map.get(ctx.opts.stock, id) || 0) > 0 or buyable?(ctx, f)

  defp buyable?(ctx, id) when is_binary(id) do
    not ctx.opts.home and
      (not ctx.opts.stores["strict"] or not match?({:out, _}, shop_of(ctx, id)))
  end

  defp buyable?(ctx, f) when is_map(f) do
    not ctx.opts.home and
      (not ctx.opts.stores["strict"] or not match?({:out, _}, shop(f, ctx.preferred)))
  end

  # With strict shops, the only supply of an outside product is the stock
  # left after reserving the meals that stay. A pantry search instead looks
  # at one serving against today's stock, even if another meal needs it.
  defp limited_stock(%{opts: %{home: false, stores: %{"strict" => true}} = opts} = ctx) do
    stock = for {id, q} <- opts.stock, q > 0, not buyable?(ctx, id), into: %{}, do: {id, q}

    balance =
      for {{day, _} = key, recipe} <- opts.locks,
          day >= opts.first_day,
          not consumed?(opts, key),
          items = ctx.recipes[recipe]["items"],
          reduce: Stock.new(stock) do
        acc -> Stock.reserve(acc, items, day, opts)
      end

    balance.left
  end

  defp limited_stock(_), do: %{}

  defp piece(ctx, id, f, i) do
    whole = is_map_key(ctx.opts.use_whole, id)
    stock = Map.get(ctx.opts.stock, id) || 0
    sizes = Plates.sizes(f, i, ctx.scale, whole)
    sizes = if ctx.opts.home, do: Plates.at_home(sizes, f, i, stock, whole), else: sizes
    sizes = Enum.filter(sizes, &within?(ctx, %{id => &1}))
    vote = vote(ctx.opts, id)
    home = stock > 0
    food_shop = shop(f, ctx.preferred)
    priority = {not home, -(vote || 3), match?({:out, _}, food_shop)}
    timing = Plates.timing(f, i)

    %{
      id: id,
      band: place(i),
      role: i.role,
      family: i.family,
      variant: Equivalents.variant(i.role, i.label, f),
      priority: priority,
      minutes: timing.minutes,
      cut: timing.cut,
      effort: timing.effort,
      easy: timing.easy,
      # What counts against the time of the meal.
      hands: Plates.hands([timing]),
      taste: Plates.taste(i.role),
      cuisine: Plates.cuisine(i.role),
      sizes: sizes,
      gluten: f["gluten"] == true,
      keep: home or vote in [4, 5],
      rank:
        {priority, id not in ctx.opts.familiar, Costs.rank(f, ctx.opts), estimated?(f, i),
         :erlang.phash2({ctx.opts.seed, id})}
    }
  end

  defp place(%{side: true}), do: "L"
  defp place(%{second: true}), do: "W"
  defp place(%{finish: true}), do: "S"
  defp place(info), do: info.band

  # A label is better than an average, but what is sold loose has no label.
  defp estimated?(food, info), do: food["estimated"] == true and not Season.loose?(food, info)

  defp pool(pieces, limit) do
    Map.new(~w(P L V W B T S U), fn band ->
      fitting = for o <- pieces[band] || [], o.hands <= limit, do: o
      # Sorted, so that the same request always walks the same path.
      {band, fitting |> Enum.sort_by(& &1.id) |> List.to_tuple()}
    end)
  end

  # With what is at home a protein and pasta are a dinner as well.
  defp complete?(pool, opts) do
    pool["U"] != {} or
      (pool["P"] != {} and (pool["V"] != {} or (opts.home and pool["B"] != {})))
  end

  # ------------------------------------------------------------ whole dishes

  defp dishes(ctx, recipes) do
    opts = ctx.opts
    ratio = if opts.adaptive, do: Portions.ratio(opts.kcal, opts.protein)
    known = Enum.filter(recipes, fn r -> Enum.all?(Map.keys(r["items"]), &ctx.foods[&1]) end)

    for r <- Planner.suggestible_recipes(known, ctx.foods),
        # Lunches and dinners are composed here. Older compositions stay
        # readable in the diary and are not proposed a second time.
        not (r["composed"] == true and Enum.any?(r["slots"], &(&1 in @main))),
        opts.recipe_ratings[r["id"]] != 1,
        ids = Map.keys(r["items"]),
        not (main?(r) and refused_plate?(ctx, ids, opts.recipe_ratings[r["id"]])),
        not Enum.any?(ids, &(opts.ratings[&1] == 1 or &1 in opts.avoid_ids)),
        Enum.all?(ids, &available?(ctx, &1)),
        compatible_dish?(ctx, r, ids),
        servings = servings(ctx, r, ratio),
        servings != [],
        do: %{
          id: r["id"],
          tastes: Map.get(hd(servings), :tastes, []),
          dish: dish_id(r),
          slots: r["slots"],
          savoury: "breakfast" in r["slots"] and savoury?(ctx, r),
          needed: Times.needed(r),
          servings: List.to_tuple(servings)
        }
  end

  # A template can transform a pairing (e.g. hummus whisked into a pasta
  # sauce) or have a different representative from review. Keep these
  # preparations on explicit ingredient searches, and apply the plate's
  # pairing veto when choosing generated main dishes automatically.
  defp compatible_dish?(ctx, %{"id" => "auto-" <> _ = id, "slots" => slots}, ids) do
    ctx.opts.must != [] or not Enum.any?(slots, &(&1 in @main)) or
      not is_nil(pairs(ctx.table, Enum.map(ids, &ctx.info[&1]), ctx.opts.recipe_ratings[id]))
  end

  defp compatible_dish?(_, _, _), do: true

  # A dish of the book is the same one with other brands on the plate.
  defp dish_id(r) do
    if Ideas.idea?(r) or Cookbook.real?(r),
      do: r["template"],
      else: r["original_id"] || r["id"]
  end

  defp servings(ctx, r, ratio) do
    home = if ctx.opts.home, do: ctx.opts.stock

    # A dish in the proportions of its recipe only grows or shrinks as a whole.
    tied = r["proportions"] == true
    proposed = r["proposed"] == true and not tied

    options =
      for items <-
            if(proposed,
              do: Plates.servings(r["items"], ctx.foods, ctx.info, ctx.scale, ctx.opts.use_whole),
              else: Portions.options(r, ctx.foods, ratio, home, ctx.opts.use_whole)
            ),
          items = if(home || proposed || tied, do: items, else: finish_packs(ctx, r, items)),
          home == nil or Planner.stocked?(items, home),
          within?(ctx, items),
          uniq: true,
          do: items

    score = dish_score(ctx, r) + if(out_of_style?(ctx, r), do: 9.0, else: 0.0)
    base = ctx |> shape(Map.to_list(r["items"])) |> marked(ctx, r)

    for items <- options,
        parts = Map.to_list(items),
        sum = sum(ctx, parts),
        r["composed"] != true or MealKind.enough?(hd(r["slots"]), %{kcal: elem(sum, 0)}),
        do:
          Map.merge(base, %{
            id: r["id"],
            dish: dish_id(r),
            kind: kind_of(r),
            parts: parts,
            sum: sum,
            score: score,
            hands: Times.needed(r) || 20,
            pieces: nil,
            whole: true
          })
  end

  # What the wishes of the person need to know of a whole dish.
  defp marked(meal, ctx, r) do
    meal = put_tastes(meal, Rules.matches(ctx.tastes, r, r["items"], ctx.foods))
    sweet = ctx.opts.sweets && Sweets.kind(r, r["items"], ctx.foods)
    if sweet, do: Map.put(meal, :sweet, sweet), else: meal
  end

  # A search about what is left of a pack takes no more than that.
  defp within?(%{opts: %{at_most: most}}, _) when map_size(most) == 0, do: true

  defp within?(ctx, items),
    do: Enum.all?(items, fn {id, q} -> q <= (ctx.opts.at_most[id] || q) end)

  # Most people have a sweet breakfast here. A savoury one, such as scrambled
  # tofu, is proposed often only to those who asked for it.
  @savoury ~w(tofu smoked_tofu herb_tofu ready_tofu tempeh slices hummus legume pulse edamame
              tomato salad leaves savory_spread pesto olives sundried_tomato)a
  defp savoury?(ctx, r) do
    roles = for {id, _} <- r["items"], do: ctx.info[id].role
    # An avocado goes both ways: with a banana on the toast it is a sweet breakfast.
    Enum.any?(roles, &(&1 in @savoury)) or
      (:avocado in roles and not Enum.any?(roles, &(&1 in [:banana, :fruit, :fresh_fruit])))
  end

  defp out_of_style?(ctx, r) do
    r["slots"] == ["breakfast"] and ctx.opts.breakfast == "dolce" and savoury?(ctx, r)
  end

  # Fresh products are used in simple fractions of a pack when the recipe is
  # already close to one: 250 g of a 500 g yogurt instead of 230 g.
  @near [1, 1 / 2, 2 / 3, 1 / 3, 1 / 4, 1 / 5, 1 / 6]
  defp finish_packs(_, %{"pizza" => true}, items), do: items

  defp finish_packs(_, %{"template" => t}, items)
       when t in ~w(colazione-tortino-cacao spuntino-tortino-cacao spuntino-crema-vaniglia spuntino-crema-cacao colazione-porridge-vaniglia frittata-miscela-ceci riso-fagioli-soffritto),
       do: items

  defp finish_packs(ctx, r, items) do
    fixed = r["whole"] || []
    tied = if Pantry.tied?(r), do: List.flatten(r["linked"] || []), else: []

    items =
      for id <- tied, target = simple_part(ctx, fixed, id, items[id]), reduce: items do
        items -> Portions.rescale(r, items, id, target)
      end

    Map.new(items, fn {id, q} ->
      {id, if(id in tied, do: q, else: simple_part(ctx, fixed, id, q) || q)}
    end)
  end

  defp simple_part(ctx, fixed, id, q) do
    i = ctx.info[id]

    with true <- i.perishable and is_number(i.piece) and id not in fixed,
         true <- not is_map_key(ctx.opts.use_whole, id),
         target when is_number(target) <-
           @near |> Enum.map(&(i.piece * &1)) |> Enum.min_by(&abs(&1 - q)),
         true <- abs(target - q) <= 0.2 * q do
      tidy(target)
    else
      _ -> nil
    end
  end

  # Whole grams, rounded down: three thirds never ask for a second pack.
  defp tidy(q) when q >= 20, do: floor(q)
  defp tidy(q), do: Float.floor(q * 1.0, 1)

  # A tested recipe is worth about as much as three pieces that go well
  # together, so the week mixes the two.
  defp dish_score(ctx, r) do
    main = Enum.any?(r["slots"], &(&1 in @main))
    base = if(r["composed"] == true, do: 0.0, else: -1.5) - if(main, do: 4.0, else: 1.0)
    vote = ctx.opts.recipe_ratings[r["id"]]
    learned = if vote, do: 0.0, else: Taste.affinity(ctx.taste, r, ctx.foods)
    gluten = Enum.any?(r["items"], fn {id, _} -> ctx.foods[id]["gluten"] == true end)

    occasional =
      Enum.any?(r["items"], fn {id, _} -> ctx.info[id].role in [:chips, :beverage, :candy] end)

    base + if(occasional, do: 2.5, else: 0.0) - 0.8 * (r["fit"] || 0) + reward(vote) - 2 * learned +
      if(gluten and ctx.opts.gluten, do: 0.9, else: 0.0) +
      min(r["total"] || 20, 60) / 25 - turn(ctx, r, main)
  end

  # The book of ideas would always open at the page with the fewest products.
  # Who changes one meal compares dishes, and has no week to vary.
  defp turn(%{opts: %{requested: [_]}}, _, true), do: 0.0

  defp turn(%{opts: %{novelty: %{level: "none"}}}, _, _), do: 0.0

  defp turn(ctx, r, true),
    do: if(Ideas.idea?(r) and in_turn?(ctx, r), do: @idea / 2, else: 0.0)

  defp turn(ctx, r, _), do: if(in_turn?(ctx, r), do: 3.5, else: 0.0)

  # Without a reason to choose, breakfast would be bread and peanut butter all
  # year long. Every week a third of the techniques goes first.
  defp in_turn?(ctx, r),
    do: :erlang.phash2({ctx.opts.seed, r["template"] || r["id"]}, 3) == 0

  defp reward(5), do: -8.0
  defp reward(4), do: -4.5
  defp reward(3), do: 0.5
  defp reward(2), do: 6.0
  defp reward(_), do: 0.0

  # With a much larger pool of interchangeable packs, avoid spending the entire
  # week in one template. Only reward a second written idea when available.
  defp missing_rotation(rules, available, chosen, part) do
    count = min(rules.ideas, available.book) + min(rules.functions, available.functions)
    @idea * max(min(count, 2) * part - chosen, 0)
  end

  defp count_ideas(whole) do
    for {n, dishes} <- whole,
        rem(n, 2) == 1,
        %{dish: "idea-" <> _ = idea} <- Tuple.to_list(dishes),
        uniq: true do
      idea
    end
    |> Enum.split_with(&Schemes.scheme?/1)
    |> then(fn {functions, book} -> %{functions: length(functions), book: length(book)} end)
  end

  # The families that stand for the dish when comparing it with its neighbours.
  defp shape(ctx, parts) do
    leaders =
      for {id, q} <- parts,
          i = ctx.info[id],
          i.family,
          i.band in ~w(P V B),
          energy = elem(ctx.nutrients[id], 0) * q,
          reduce: %{} do
        acc ->
          Map.update(acc, i.band, {energy, i.family}, &max(&1, {energy, i.family}))
      end

    %{
      p: with({_, f} <- leaders["P"], do: f),
      v: with({_, f} <- leaders["V"], do: f),
      b: with({_, f} <- leaders["B"], do: f)
    }
  end

  # Candidates of one meal: slot, time, dishes to avoid.
  defp whole(dishes, {_, slot} = key, limit, recipes, opts) do
    ids = opts.avoid[key] || []
    # An idea with other brands is not another dish.
    ideas = for id <- ids, r = recipes[id], Ideas.idea?(r), do: r["template"]
    avoid = MapSet.new(ids ++ ideas)

    fitting =
      for d <- dishes,
          slot in d.slots,
          d.id not in avoid and d.dish not in avoid,
          not Rules.out?(d.tastes, number(key)),
          limit == 999 or Planner.fits_total?(d.needed, limit),
          do: d

    # Prefer a fitting savoury breakfast only after time and exclusions.
    fitting =
      if slot == "breakfast" and opts.breakfast == "salata" do
        case Enum.filter(fitting, & &1.savoury) do
          [] -> fitting
          preferred -> preferred
        end
      else
        fitting
      end

    fitting |> Enum.sort_by(& &1.id) |> List.to_tuple()
  end

  # ----------------------------------------------------------------- plates

  @weights %{main: 1.3, touch: 0.8}

  # `pieces` maps a band to `{option, size index}`. Returns nil for a plate
  # nobody would put together.
  defp plate(ctx, n, pieces) do
    list = Map.values(pieces)
    options = Enum.map(list, &elem(&1, 0))
    cuisines = for %{cuisine: c} when not is_nil(c) <- options, uniq: true, do: c

    with true <- (is_map_key(pieces, "P") or is_map_key(pieces, "U")) and length(list) > 1,
         true <- side_fits?(pieces) and second_fits?(ctx, pieces) and finish_fits?(ctx, pieces),
         true <- length(cuisines) < 2,
         true <- Plates.accompaniments_fit?(pieces),
         ids = options |> Enum.map(& &1.id) |> Enum.sort(),
         hands = Plates.hands(options) + Map.get(ctx.slower, ids, 0),
         true <- hands <= ctx.limits[n],
         vote = ctx.votes[ids],
         true <-
           vote != 1 and not refused_plate?(ctx, ids, vote) and not avoided_plate?(ctx, n, ids),
         tastes when is_list(tastes) <- plate_tastes(ctx, n, options, ids),
         pairs when is_number(pairs) <- pairs(ctx.table, options, vote) do
      families = for %{family: f, band: b} <- options, b not in ~w(T S L W), do: f
      all = Enum.map(options, & &1.family)
      classic = Pairings.dish?(all) or Pairings.dish?(families)
      taste = options |> Enum.map(& &1.taste) |> Enum.sum()

      score =
        pairs + if(classic, do: -@classic, else: 0.0) + reward(vote) +
          if(is_map_key(pieces, "T"), do: 1.5, else: 0.0) +
          if(is_map_key(pieces, "S"), do: 1.5, else: 0.0) +
          if(is_map_key(pieces, "L"), do: @side, else: 0.0) +
          case taste do
            0 -> 9.0
            1 -> 4.0
            _ -> 0.0
          end +
          if(is_map_key(pieces, "V") or is_map_key(pieces, "U") or classic, do: 0.0, else: 4.0) +
          if(Enum.count(options, &(&1.effort > 0)) > 2, do: 2.0, else: 0.0) +
          if(ctx.opts.gluten and Enum.any?(options, & &1.gluten), do: 0.9, else: 0.0) +
          if(base = pieces["B"], do: Plates.usual(elem(base, 0).family), else: 0.0) +
          Plates.together(options) / 25

      %{
        id: nil,
        dish: ids,
        kind: kind(pieces),
        parts: for({o, i} <- list, do: {o.id, elem(elem(o.sizes, i), 0)}),
        sum: Enum.reduce(list, @zero, fn {o, i}, acc -> plus(acc, elem(elem(o.sizes, i), 1)) end),
        score: score,
        hands: hands,
        classic: classic,
        pieces: pieces,
        whole: false,
        p: family(pieces["P"]) || family(pieces["U"]),
        l: family(pieces["L"]),
        v: family(pieces["V"]),
        b: family(pieces["B"])
      }
      |> put_tastes(tastes)
    else
      _ -> nil
    end
  end

  # These packs already have a filling and seasoning. Serve them with a
  # vegetable or pulses, never just a spoonful of oil or a pasta sauce.
  @with_side [:sandwich, :steamed_dumplings]
  defp side_fits?(%{"U" => {%{role: role}, _}} = pieces) when role in @with_side do
    not is_map_key(pieces, "L") and not is_map_key(pieces, "T") and
      (not is_map_key(pieces, "P") or
         elem(pieces["P"], 0).role in [:edamame, :legume, :lupini, :pulse, :tofu])
  end

  # The side goes beside a main protein and a vegetable, never instead of them.
  defp side_fits?(%{"L" => {side, _}, "P" => {main, _}, "V" => _} = pieces),
    do: not is_map_key(pieces, "U") and Plates.side_of?(side, main)

  defp side_fits?(%{"L" => _}), do: false
  defp side_fits?(_), do: true

  # Two vegetables only when they are known to go together. The price of one more product
  # on the list decides the rest: it is mostly one that the week already has.
  defp second_fits?(ctx, %{"W" => {second, _}, "V" => {first, _}} = pieces),
    do: not is_map_key(pieces, "U") and Plates.second_of?(second, first, ctx.table)

  defp second_fits?(_, %{"W" => _}), do: false
  defp second_fits?(_, _), do: true

  # A second condiment only after a first one that it goes with.
  defp finish_fits?(ctx, %{"S" => {second, _}, "T" => {first, _}} = pieces),
    do:
      not is_map_key(pieces, "U") and Plates.finish_of?(second, first, ctx.table) and
        Plates.finish_suits?(second, rest_of(pieces), ctx.table)

  defp finish_fits?(_, %{"S" => _}), do: false
  defp finish_fits?(_, _), do: true

  defp rest_of(pieces),
    do: for({band, {o, _}} <- pieces, band not in ~w(T S), do: o.family)

  # The second condiment goes with the first.
  defp without_piece(pieces, "T"), do: Map.drop(pieces, ~w(T S))
  defp without_piece(pieces, band), do: Map.delete(pieces, band)

  defp family(nil), do: nil
  defp family({o, _}), do: o.family

  defp avoided_plate?(ctx, n, ids) do
    case ctx.avoided do
      %{^n => %{sets: sets}} -> MapSet.member?(sets, ids)
      _ -> false
    end
  end

  # A pair at -2 or below is never served, unless the person voted that plate.
  defp pairs(table, options, vote), do: pairs(options, table, vote in [4, 5], 0.0)
  defp pairs([], _, _, total), do: total

  defp pairs([a | rest], table, liked, total) do
    case against(a, rest, table, liked, total) do
      nil -> nil
      total -> pairs(rest, table, liked, total)
    end
  end

  defp against(_, [], _, _, total), do: total

  defp against(a, [b | rest], table, liked, total) do
    af = a.family
    bf = b.family

    score =
      if is_binary(af) and is_binary(bf) do
        Map.get(table, if(af <= bf, do: {af, bf}, else: {bf, af}), 0)
      else
        0
      end

    if score <= -2 and not liked do
      nil
    else
      # A side, like a touch, weighs less than the pieces that make the dish.
      light? = a.band in ~w(T S L W) or b.band in ~w(T S L W)
      weight = if light?, do: @weights.touch, else: @weights.main
      against(a, rest, table, liked, total - weight * score)
    end
  end

  # ------------------------------------------------------------------ state

  defp cover(ctx) do
    opts = ctx.opts
    free = Tuple.to_list(ctx.free)

    # The meals of a day share its energy. A skipped meal leaves its part to
    # the others, one eaten out keeps it.
    shares =
      for day <- 0..6, into: %{} do
        eaten = Enum.reject(@slots, &(opts.closed[{day, &1}] == "skip"))
        total = eaten |> Enum.map(&opts.shares[&1]) |> Enum.sum()
        {day, Map.new(eaten, &{&1, opts.shares[&1] / max(total, 0.01)})}
      end

    target = {opts.kcal * 1.0, opts.protein * 1.0, opts.carbs * 1.0, opts.fat * 1.0}

    days =
      for day <- 0..6, into: %{} do
        factor = opts.day_factor[day] || 1.0
        out = for {{^day, s}, "out"} <- opts.closed, do: shares[day][s] || 0.0

        planned =
          for {s, share} <- shares[day],
              n = number({day, s}),
              n in free or is_map_key(ctx.followers, n) or is_map_key(opts.locks, {day, s}),
              do: share

        covered = Enum.sum(planned)
        {k, p, c, f} = target
        w = covered * factor

        {day,
         %{
           covered: covered + Enum.sum(out),
           target: {k * w, p * w, c * w, f * w},
           salt: (opts.salt || 5.0) * covered,
           fiber: (opts.fiber || 25.0) * covered,
           greens: @greens * covered,
           meals: Map.new(shares[day], fn {s, v} -> {@index[s], v * k * factor} end)
         }}
      end

    # Days already gone are not made up for with the ones to come.
    active = for d <- 0..6, d >= opts.first_day, days[d].covered > 0, do: d

    week =
      Enum.reduce(active, {0.0, 0.0, 0.0, 0.0}, fn d, {k, p, c, f} ->
        {a, b, e, g} = days[d].target
        {k + a, p + b, c + e, f + g}
      end)

    mains = Enum.count(free, &(rem(&1, 2) == 1))

    Map.merge(ctx, %{
      days: days,
      active: Map.new(active, &{&1, true}),
      week: week,
      week_salt: active |> Enum.map(&days[&1].salt) |> Enum.sum(),
      week_weight: 6.0 * tuple_size(ctx.free) / 28,
      mains: mains
    })
  end

  # The week with nothing but the meals that cannot change.
  defp locked(ctx) do
    fixed =
      for {key, id} <- ctx.opts.locks, r = ctx.recipes[id], into: %{} do
        parts = for {food, q} <- r["items"], is_map_key(ctx.foods, food), do: {food, q}
        n = number(key)

        {n,
         ctx
         |> shape(parts)
         |> then(&if(ctx.opts.sweets, do: marked(&1, %{ctx | tastes: []}, r), else: &1))
         |> Map.merge(%{
           id: id,
           dish: dish_id(r),
           kind: kind_of(r),
           parts: parts,
           sum: sum(ctx, parts),
           score: 0.0,
           pieces: nil,
           whole: true,
           locked: true
         })
         |> then(&if(consumed?(ctx.opts, key), do: Map.put(&1, :consumed, true), else: &1))}
      end

    extras = Map.new(0..6, &{&1, extra(ctx.opts.extras[&1])})

    empty = %{
      meals: %{},
      uses: %{},
      kinds: %{},
      fcost: %{},
      fsum: 0.0,
      shops: %{},
      scost: 0.0,
      spend: 0,
      days: extras,
      dcost: Map.new(0..6, &{&1, 0.0}),
      dsum: 0.0,
      week: for({d, _} <- ctx.active, reduce: @zero, do: (acc -> plus(acc, extras[d]))),
      wcost: 0.0,
      score: 0.0,
      adj: 0.0,
      fam: %{p: %{}, l: %{}, v: %{}, b: %{}},
      dishes: %{},
      variety: {0.0, 0, 0, 0, 0},
      wholes: 0,
      ccost: 0.0,
      wanted: @wanted,
      total: 0.0
    }

    change(ctx, empty, Map.to_list(fixed))
  end

  # Whether a meal that stays no longer needs its products. For a dish made of
  # what is at home now, the others can go back to the shopping list.
  defp consumed?(opts, key), do: opts.home or key in opts.consumed_keys

  # A sensible first menu: the best of a few random dishes for each meal.
  defp start(ctx) do
    rng = :rand.seed_s(:exsss, {ctx.opts.seed + 1, 15_485_863, 32_452_843})

    {state, _} =
      ctx.free
      |> Tuple.to_list()
      |> Enum.reduce({locked(ctx), rng}, fn n, {state, rng} ->
        {options, rng} =
          Enum.map_reduce(1..12, rng, fn _, rng -> random_meal(ctx, n, rng) end)

        {best_change(ctx, state, n, options) || state, rng}
      end)

    state
  end

  defp best_change(ctx, state, n, options) do
    # Keep only the best trial state. A tie still favours the first option.
    for meal <- options, meal, next = change(ctx, state, [{n, meal}]), reduce: nil do
      best -> if is_nil(best) or next.total < best.total, do: next, else: best
    end
  end

  # What was eaten outside the menu: a pizza, a beer.
  defp extra(%{kcal: kcal} = e),
    do: {kcal * 1.0, e.protein * 1.0, e.carbs * 1.0, e.fat * 1.0, 0.0, 0.0, 0.0}

  defp extra(_), do: @zero

  defp mirrored(%{mirror: map}, changes) when map_size(map) == 0, do: changes

  # A meal cooked the day before only changes together with that dinner.
  defp mirrored(%{mirror: map, followers: followers}, changes) do
    for {n, meal} <- changes,
        not is_map_key(followers, n) or is_map_key(meal, :locked),
        n <- [n | List.wrap(map[n])],
        do: {n, meal}
  end

  # Replace some meals and update every part of the cost that depends on them.
  defp change(ctx, state, changes) do
    changes = mirrored(ctx, changes)

    if not refused?(ctx, changes) do
      changes = measured(ctx, changes)
      {uses, touched} = move_uses(changes, state.meals, state.uses, %{})
      if covered?(ctx, uses, touched), do: score(ctx, state, changes, uses, touched)
    end
  end

  # A dish can come from another day, or be the second portion of a dinner: the rules
  # hold for the meal where it goes.
  defp refused?(%{tastes: []}, _), do: false

  defp refused?(_, changes) do
    Enum.any?(changes, fn {n, meal} ->
      not is_map_key(meal, :locked) and Rules.out?(Map.get(meal, :tastes, []), n)
    end)
  end

  # Count all new servings together, including tomorrow's portion of a
  # double dinner. Locked meals have already been reserved above.
  defp covered?(%{limited: stock}, _, _) when map_size(stock) == 0, do: true

  defp covered?(ctx, uses, touched) do
    Enum.all?(touched, fn {id, _} ->
      case ctx.limited[id] do
        nil ->
          true

        left ->
          expiry = ctx.opts.expiries[id] || 6

          portions =
            Enum.reject(uses[id], fn {n, _} -> is_map_key(ctx.opts.locks, unnumber(n)) end)

          Enum.all?(portions, fn {n, _} -> div(n, 4) <= expiry end) and
            Stock.quantity(Enum.sum(for {_, q} <- portions, do: q)) <= Stock.quantity(left)
      end
    end)
  end

  defp score(ctx, state, changes, uses, touched) do
    ctx_facts = ctx.facts
    state_uses = state.uses

    {fcost, fsum, shops, spend, kinds} =
      :maps.fold(
        fn id, _, {costs, sum, shops, spend, kinds} ->
          {before, shop, paid} = Map.get(costs, id, {0.0, nil, 0})
          facts = Map.fetch!(ctx_facts, id)
          now_used = Map.fetch!(uses, id)
          {cost, next, price} = now = food_cost(facts, now_used)
          shops = if shop == next, do: shops, else: shops |> count(shop, -1) |> count(next, 1)

          {kinds, twins} =
            case {Map.get(state_uses, id, []), now_used} do
              {[], [_ | _]} -> twins(kinds, facts.family, 1)
              {[_ | _], []} -> twins(kinds, facts.family, -1)
              _ -> {kinds, 0.0}
            end

          {Map.put(costs, id, now), sum - before + cost + twins, shops, spend - paid + price,
           kinds}
        end,
        {state.fcost, state.fsum, state.shops, state.spend, state.kinds},
        touched
      )

    state_meals = state.meals
    meals = Enum.reduce(changes, state_meals, fn {n, meal}, acc -> Map.put(acc, n, meal) end)

    {days, week, score, moved} =
      Enum.reduce(changes, {state.days, state.week, state.score, []}, fn
        {n, meal}, {days, week, score, moved} ->
          day = div(n, 4)
          old = Map.get(state_meals, n)
          diff = if old, do: minus(meal.sum, old.sum), else: meal.sum
          week = if is_map_key(ctx.active, day), do: plus(week, diff), else: week

          before =
            if old,
              do: old.score + recent(ctx, old, n) + pace(ctx, old, n) + taste(ctx, old, n),
              else: 0.0

          {Map.put(days, day, plus(Map.fetch!(days, day), diff)), week,
           score - before + meal.score + recent(ctx, meal, n) + pace(ctx, meal, n) +
             taste(ctx, meal, n), if(day in moved, do: moved, else: [day | moved])}
      end)

    {dcost, dsum} =
      Enum.reduce(moved, {state.dcost, state.dsum}, fn day, {costs, sum} ->
        cost = day_cost(ctx, day, Map.fetch!(days, day), meals)
        {Map.put(costs, day, cost), sum - Map.fetch!(costs, day) + cost}
      end)

    wcost = week_cost(ctx, week)

    # A different serving of the same dish changes nothing below.
    same =
      Enum.all?(changes, fn {n, meal} ->
        case Map.get(state_meals, n) do
          nil -> false
          old -> old.p == meal.p and old.v == meal.v and old.b == meal.b and old.dish == meal.dish
        end
      end)

    {fam, dishes, wholes, variety, wanted, ccost, adj} =
      if same do
        {state.fam, state.dishes, state.wholes, state.variety, state.wanted, state.ccost,
         state.adj}
      else
        {fam, dishes, wholes, variety} =
          Enum.reduce(changes, {state.fam, state.dishes, state.wholes, state.variety}, fn {n,
                                                                                           meal},
                                                                                          acc ->
            acc |> tally(Map.get(state_meals, n), n, -1, ctx) |> tally(meal, n, 1, ctx)
          end)

        wanted = count_wanted(ctx, state.wanted, changes, state_meals)

        {fam, dishes, wholes, variety, wanted,
         counts_cost(ctx, fam, dishes, wholes, variety) + wanted_cost(ctx.quota, wanted),
         state.adj + near(changes, state_meals, meals)}
      end

    scost = shops_cost(ctx, shops, spend)

    %{
      meals: meals,
      uses: uses,
      kinds: kinds,
      fcost: fcost,
      fsum: fsum,
      shops: shops,
      scost: scost,
      spend: spend,
      days: days,
      dcost: dcost,
      dsum: dsum,
      week: week,
      wcost: wcost,
      score: score,
      adj: adj,
      fam: fam,
      dishes: dishes,
      variety: variety,
      wholes: wholes,
      ccost: ccost,
      wanted: wanted,
      total: fsum + scost + dsum + wcost + score + adj + ccost
    }
  end

  # Two brands of hummus, or three breads, make a longer list and not a more
  # varied week.
  defp twins(kinds, nil, _), do: {kinds, 0.0}

  defp twins(kinds, family, by) do
    before = Map.get(kinds, family, 0)
    {Map.put(kinds, family, before + by), 5.0 * (max(before + by - 1, 0) - max(before - 1, 0))}
  end

  defp move_uses([], _, uses, touched), do: {uses, touched}

  defp move_uses([{n, meal} | rest], meals, uses, touched) do
    old = Map.get(meals, n)
    gone = if old == nil or is_map_key(old, :consumed), do: [], else: old.parts
    come = if is_map_key(meal, :consumed), do: [], else: meal.parts

    # Unchanged pieces, the most common case, cost nothing.
    {gone, come} = {gone -- come, come -- gone}

    {uses, touched} =
      Enum.reduce(gone, {uses, touched}, fn {id, _}, {uses, touched} ->
        {Map.put(uses, id, List.keydelete(Map.fetch!(uses, id), n, 0)),
         Map.put(touched, id, true)}
      end)

    {uses, touched} =
      Enum.reduce(come, {uses, touched}, fn {id, q}, {uses, touched} ->
        {Map.put(uses, id, insert(Map.get(uses, id, []), n, q)), Map.put(touched, id, true)}
      end)

    move_uses(rest, meals, uses, touched)
  end

  defp insert([{m, _} = first | rest], n, q) when m < n, do: [first | insert(rest, n, q)]
  defp insert(rest, n, q), do: [{n, q} | rest]

  defp near(changes, before, meals) do
    pairs =
      for {n, _} <- changes,
          rem(n, 2) == 1,
          {first, gap} <- [{n - 4, 4}, {n - 2, 2}, {n, 2}, {n, 4}],
          uniq: true,
          do: {first, gap}

    Enum.reduce(pairs, 0.0, fn {n, gap}, acc ->
      acc - neighbours(Map.get(before, n), Map.get(before, n + gap), n, gap) +
        neighbours(Map.get(meals, n), Map.get(meals, n + gap), n, gap)
    end)
  end

  defp count(map, nil, _), do: map

  defp count(map, key, by) do
    case Map.get(map, key, 0) + by do
      0 -> Map.delete(map, key)
      value -> Map.put(map, key, value)
    end
  end

  defp tally(acc, nil, _, _, _), do: acc

  defp tally({fam, dishes, wholes, variety}, meal, n, by, ctx) when rem(n, 2) == 1 do
    # Sides are counted apart: they are limited, and do not pass for variety.
    fam = %{
      p: count(fam.p, meal.p, by),
      l: count(fam.l, meal[:l], by),
      v: count(fam.v, meal.v, by),
      b: count(fam.b, meal.b, by)
    }

    # A locked meal does not say how many recipes the new ones should be.
    wholes = if meal.whole and not Map.get(meal, :locked, false), do: wholes + by, else: wholes
    dishes = count(dishes, {:main, if(meal.pieces, do: meal.kind, else: meal.dish)}, by)

    dishes =
      if meal.pieces, do: count(dishes, {:main, {:exact_plate, meal.dish}}, by), else: dishes

    {fam, dishes, wholes}
  end

  # Two breads under the same cream are the same breakfast.
  defp tally(acc, meal, n, by, ctx),
    do: tally_dish(ctx, acc, {rem(n, 4), meal.kind || meal.dish}, by)

  # Only the changed dish can affect its repetition penalty. Distinct counts
  # change only when the first serving enters or the last serving leaves.
  defp tally_dish(ctx, {fam, dishes, wholes, stats}, {slot, dish} = key, by) do
    {repeated, breakfasts, snacks, ideas, functions} = stats
    old = Map.get(dishes, key, 0)
    new = old + by
    distinct = if old == 0 or new == 0, do: by, else: 0
    idea = match?("idea-" <> _, dish)
    function = match?("idea-f-" <> _, dish)

    penalty =
      cond do
        idea or is_map_key(ctx.singles, dish) ->
          limit = if slot == :main and ctx.mirror != %{}, do: 2, else: 1
          400.0 * (max(new - limit, 0) - max(old - limit, 0))

        slot == :main ->
          6.0 * (square(max(new - 1, 0)) - square(max(old - 1, 0)))

        true ->
          limit = if ctx.opts.variety == "bassa", do: 6, else: ctx.rules.breakfast
          2.0 * (square(max(new - limit, 0)) - square(max(old - limit, 0)))
      end

    stats =
      {repeated + penalty, breakfasts + if(slot == 0, do: distinct, else: 0),
       snacks + if(slot == 2, do: distinct, else: 0),
       ideas + if(idea and not function, do: distinct, else: 0),
       functions + if(function, do: distinct, else: 0)}

    dishes = if new == 0, do: Map.delete(dishes, key), else: Map.put(dishes, key, new)
    {fam, dishes, wholes, stats}
  end

  # ------------------------------------------------------------------ costs

  # What the cost of a product depends on, read once per request.
  defp facts(ctx, id, turn, multiple) do
    opts = ctx.opts
    i = Map.fetch!(ctx.info, id)
    food = Map.fetch!(ctx.foods, id)
    {how, shop} = shop(food, ctx.preferred) || {:in, nil}
    vote = vote(opts, id)
    home = Map.get(opts.stock, id) || 0
    {keeps, weight} = keeping(i)
    sealed = i.perishable and is_number(i.piece) and i.piece > 0
    pack = food["pack"]

    # The reward is proportional to the fraction used. Finishing a second
    # perishable pack is worth half an avoided purchase. Cap it there so
    # a large stock cannot dominate variety.
    extra =
      if multiple and i.perishable and is_number(pack) and pack > 0 and home > pack,
        do: 5.0 * min(home / pack - 1, 1),
        else: 0.0

    %{
      multiple: multiple,
      family: if(i.role, do: Equivalents.variant(i.role, i.label, food), else: id),
      greens: if(home == 0, do: Greens.kind(ctx.foods[id], i)),
      home: home,
      expiry: opts.expiries[id],
      pack: i.piece,
      retail: if(food["whole_pieces"], do: pack || i.piece, else: i.piece),
      shop: shop,
      # Only consolidate an open plan. A redraw around fixed meals
      # already has to accommodate their shopping list.
      buy:
        if(MapSet.member?(opts.familiar, id), do: 7.0, else: 10.0) +
          if(
            multiple and map_size(opts.locks) == 0 and home == 0 and turn == 0 and
              vote not in [4, 5],
            do: 2.0,
            else: 0.0
          ) +
          if(turn == 0 and match?(%{alternative: true}, ctx.by_id[id]), do: 3.5, else: 0.0) +
          if(how == :out, do: 22.0, else: 0.0) +
          if(estimated?(food, i), do: 1.5, else: 0.0) -
          Dispensa.FoodProfile.bonus(food, i.role) +
          if(Season.in_season?(ctx.foods[id], i, opts.month), do: 0.0, else: 5.0),
      price: opts.prices[id],
      keeps: keeps,
      # Leftovers of a product that keeps, or of a pack that was already open
      # at home, are not charged to this menu.
      weight: if(sealed, do: weight / 100, else: 0.0),
      sealed: sealed,
      # What is at home comes first, more so when it does not keep.
      # Finishing a perishable already at home is worth one avoided purchase.
      reward: if(home > 0, do: 2.0 + if(i.perishable, do: 8.0 + extra, else: 0.0), else: 0.0),
      soon:
        if(is_map_key(opts.use_soon, id), do: -12.0, else: 0.0) -
          if(home > 0, do: urgency(opts.expiries[id], opts), else: 0.0),
      vote: vote,
      # Without a vote, those on the other products of the family count a little.
      leaning: if(vote, do: 0.0, else: Map.get(ctx.taste[:families] || %{}, i.family, 0.0)),
      turn: turn,
      # Times in a week after which anything is dull: the same banana morning
      # and afternoon, or hummus at every meal. Oil and drinks are not noticed.
      dull:
        cond do
          vote == 5 or opts.variety == "bassa" -> 9
          i.role in ~w(oil drink yeast lemon soy_sauce)a -> 14
          i.role in ~w(banana fruit fresh_fruit)a -> ctx.rules.max + 1
          true -> ctx.rules.max + 3
        end,
      # A favourite can return every day, the others leave room for variety.
      most:
        cond do
          i.band not in ~w(P V T) -> nil
          vote == 5 -> 7
          vote == 4 or i.band == "T" -> ctx.rules.max + 2
          true -> ctx.rules.max
        end
    }
  end

  defp urgency(nil, _), do: 0.0
  defp urgency(expiry, opts), do: max(0.0, 6.0 - 1.5 * max(expiry - opts.first_day, 0))

  # The votes on a family count well below a direct one, worth 7 points at the
  # first serving, and only once: they help to choose, not to repeat.
  @leaning 3.0

  # Buying, opening and finishing one product across the week. `uses` are
  # sorted by meal.
  defp food_cost(_, []), do: {0.0, nil, 0}

  defp food_cost(facts, uses) do
    {need, times, mains, last} = used(uses, 0, 0, 0)
    dull = if times > facts.dull, do: 1.5 * square(times - facts.dull), else: 0.0

    home =
      if is_integer(facts.expiry) and facts.expiry < div(last, 4), do: 0, else: facts.home

    buy = need - home

    {bought, shop, price} =
      if buy > 0.01 do
        packs = if facts.retail, do: packs(buy, facts.retail), else: 1
        # A pack opened for one meal is easier to justify if most of it
        # gets used. Don't penalise existing stock or single-meal choices.
        single =
          if facts.multiple and times == 1 and home == 0 and is_number(facts.retail) and
               buy < facts.retail,
             do: 2.0 * (1 - buy / facts.retail),
             else: 0.0

        {facts.buy + 1.4 * packs + single, facts.shop, price(facts, packs, buy)}
      else
        {0.0, nil, 0}
      end

    waste = if facts.sealed, do: spoil(facts, uses, home), else: 0.0
    stock = if home > 0, do: -facts.reward * min(need / home, 1.0), else: 0.0
    often = if facts.most, do: 4.0 * square(max(mains - facts.most, 0)), else: 0.0

    {bought + waste + stock + facts.soon + liking(facts.vote, times) + often + dull - facts.turn -
       @leaning * facts.leaning, shop, price}
  end

  defp used([{n, q}], need, times, mains), do: {need + q, times + 1, mains + rem(n, 2), n}

  defp used([{n, q} | rest], need, times, mains),
    do: used(rest, need + q, times + 1, mains + rem(n, 2))

  defp packs(need, pack) do
    count = need / pack
    whole = trunc(count)
    if count - whole > 0.0005, do: whole + 1, else: max(whole, 1)
  end

  defp price(%{price: nil}, _, _), do: 0

  defp price(facts, packs, buy),
    do: Dispensa.Costs.total(facts.price, packs * (facts.retail || buy)) || 0

  # The first time counts most: who asks for tempeh often expects to see it.
  defp liking(nil, _), do: 0.0
  defp liking(5, times), do: -6.0 - 3.5 * min(times, 7)
  defp liking(4, times), do: -5.0 - 2.0 * min(times, 5)
  defp liking(3, times), do: 2.5 * (times - 1)
  defp liking(2, times), do: 5.0 * times
  defp liking(_, _), do: 0.0

  # Follow the packs day by day: what is left at the end of the week, and an
  # opened pack that waits too long before its next use.
  defp spoil(facts, uses, home) do
    {left, wait} = follow(uses, 0.0, 0, 0.0, facts)
    if home > 0, do: wait, else: wait + facts.weight * left
  end

  defp follow([], left, _, wait, _), do: {left, wait}

  defp follow([{n, q} | rest], open, since, wait, facts) do
    day = div(n, 4)
    wait = if open > 0, do: wait + 3.0 * max(day - since - facts.keeps, 0), else: wait
    left = open - q
    # The last couple of grams stay in the pack.
    crumbs = facts.pack * 0.02

    cond do
      left > crumbs -> follow(rest, left, since, wait, facts)
      left >= -1 -> follow(rest, 0.0, day, wait, facts)
      true -> follow(rest, opened(-left, facts.pack, crumbs), day, wait, facts)
    end
  end

  defp opened(need, pack, crumbs) do
    left = packs(need, pack) * pack - need
    if left > crumbs, do: left, else: 0.0
  end

  # Days an opened pack keeps, and the weight of 100 g left over.
  defp keeping(%{role: :mini_cake}), do: {1, 9.0}
  defp keeping(%{band: "T"}), do: {6, 3.0}

  defp keeping(%{role: role}) when role in ~w(drink choc_drink orange_juice fruit_juice)a,
    do: {5, 1.0}

  defp keeping(%{role: role}) when role in ~w(yogurt coffee_yogurt plant_dessert)a, do: {5, 4.0}
  defp keeping(%{role: role}) when role in ~w(bread sweet_bread wrap flatbread)a, do: {5, 4.0}
  defp keeping(%{role: role}) when role in ~w(tomato carrot potatoes fruit banana)a, do: {7, 1.5}
  defp keeping(_), do: {3, 9.0}

  @salty_day 1.3
  defp day_cost(ctx, day, {k, p, c, f, salt, fiber, greens}, meals) do
    d = Map.fetch!(ctx.days, day)
    {tk, tp, tc, tf} = d.target

    if tk <= 0 do
      0.0
    else
      base = day * 4

      sizes =
        :maps.fold(
          fn slot, target, acc ->
            case Map.get(meals, base + slot) do
              nil -> acc
              %{locked: true} -> acc
              meal -> acc + square((elem(meal.sum, 0) / target - 1) / 0.3)
            end
          end,
          0.0,
          d.meals
        )

      # Salt is a soft limit. A day above the reference is fine, above all for
      # who trains and sweats: only a very salty one costs something here, and
      # the week judges the average.
      salt_margin = if ctx.opts.search, do: @salty_day, else: 1.2
      excess = max(salt - salt_margin * d.salt, 0.0)
      # A single replacement already uses the meal's share of the existing
      # penalty. Increase the weight only when planning whole days, where
      # other meals can compensate without discarding useful pantry options.
      salt_weight = if ctx.opts.search, do: 3.0, else: 8.0
      very_salty = if ctx.opts.search, do: 0.0, else: max(salt - 1.4 * d.salt, 0.0)

      1.5 * square((k - tk) / (tk * 0.055)) + protein(p, tp, 0.06, 0.20) +
        square((c - tc) / max(tc * 0.23, 1)) + square((f - tf) / max(tf * 0.27, 1)) +
        salt_weight * square(excess) + 20.0 * square(very_salty) +
        0.8 * square(max(d.fiber - fiber, 0.0) / 6) +
        square(max(d.greens - greens, 0.0) / 120) + sizes
    end
  end

  defp week_cost(ctx, {k, p, c, f, salt, _, _}) do
    {tk, tp, tc, tf} = ctx.week

    if tk <= 0 do
      0.0
    else
      ctx.week_weight *
        (square((k - tk) / (tk * 0.025)) + protein(p, tp, 0.05, 0.09) +
           square((c - tc) / max(tc * 0.10, 1)) + square((f - tf) / max(tf * 0.10, 1)) +
           4.0 * square(max(salt - ctx.week_salt, 0.0) / max(map_size(ctx.active), 1)))
    end
  end

  # Falling short of the protein target matters more than going over it.
  defp protein(p, target, under, _) when p < target, do: square((p - target) / (target * under))
  defp protein(p, target, _, over), do: square((p - target) / max(target * over, 1))

  # Two main meals close to each other, `n` being the first of the two: lunch
  # and dinner, dinner and the next lunch, the same meal of two days in a row.
  defp neighbours(nil, _, _, _), do: 0.0
  defp neighbours(_, nil, _, _), do: 0.0

  defp neighbours(a, b, n, gap) do
    near =
      cond do
        gap == 4 -> 0.7
        rem(n, 4) == 1 -> 2.0
        true -> 1.0
      end

    near *
      (if(a.p != nil and a.p == b.p, do: 2.5, else: 0.0) +
         if(Map.get(a, :l) != nil and Map.get(a, :l) == Map.get(b, :l), do: 1.0, else: 0.0) +
         if(a.v != nil and a.v == b.v, do: 1.5, else: 0.0) +
         if(a.b != nil and a.b == b.b, do: 1.2, else: 0.0))
  end

  defp counts_cost(ctx, fam, dishes, wholes, {repeated, b_count, s_count, ideas, functions}) do
    # A partial request, such as two meals to change, expects less variety.
    part = min(ctx.mains / 14, 1.0)
    rules = ctx.rules

    # The same breakfast every day is dull: from the fourth time on, a week
    # without variety on purpose excepted, another one is worth a product.
    often = if ctx.opts.variety == "bassa", do: 6, else: rules.breakfast

    once = if ctx.mirror == %{}, do: 1, else: 2

    {repeated, b_count, s_count, {ideas, functions}} =
      :maps.fold(
        fn
          {:main, {:exact_plate, _}}, _, acc ->
            acc

          {slot, dish}, n, {rep, bc, sc, {is, fs}} ->
            idea? = match?("idea-" <> _, dish)
            function? = match?("idea-f-" <> _, dish)
            spare = max(n - if(slot == :main, do: once, else: 1), 0)

            # One precise dish comes once a week, or in one dinner that is also the next
            # lunch, whatever votes and packs left open say.
            again =
              cond do
                is_map_key(ctx.singles, dish) -> 400.0 * spare
                idea? -> 40.0 * spare
                slot == :main -> 6.0 * square(n - 1)
                true -> 2.0 * square(max(n - often, 0))
              end

            # Slots as in number/1.
            {rep + again, bc + one(slot == 0), sc + one(slot == 2),
             {is + one(idea? and not function?), fs + one(function?)}}
        end,
        {0.0, 0, 0, {0, 0}},
        dishes
      )

    missing =
      if ctx.mains >= 6 do
        12.0 * part * Enum.count(ctx.wished, &(not granted?(&1, fam))) +
          6.0 * max(rules.p * part - map_size(fam.p), 0) +
          5.0 * max(rules.v * part - map_size(fam.v), 0) +
          4.0 * max(rules.b * part - map_size(fam.b), 0) +
          12.0 * max(rules.recipes * part - wholes, 0) +
          missing_rotation(rules, ctx.ideas, ideas + functions, part) +
          @idea * max(min(rules.ideas, ctx.ideas.book) * part - ideas, 0) +
          @idea * max(min(rules.functions, ctx.ideas.functions) * part - functions, 0) +
          part * (forgotten(ctx.favourites, dishes) + forgotten_light(ctx.light, dishes)) +
          14.0 * max(rules.breakfast * part - max(b_count, 1), 0) +
          14.0 * max(rules.snack * part - max(s_count, 1), 0)
      else
        0.0
      end

    crowd =
      :maps.fold(fn _, n, acc -> acc + 2.0 * square(max(n - rules.max, 0)) end, 0.0, fam.p) +
        :maps.fold(fn _, n, acc -> acc + 2.0 * square(max(n - rules.max, 0)) end, 0.0, fam.l) +
        :maps.fold(fn _, n, acc -> acc + 2.0 * square(max(n - rules.max, 0)) end, 0.0, fam.v) +
        :maps.fold(
          fn f, n, acc ->
            acc + 2.0 * square(max(n - rules.max - if(f == "pasta", do: 2, else: 1), 0))
          end,
          0.0,
          fam.b
        ) +
        3.0 * max(wholes - 6, 0)

    missing + crowd + repeated
  end

  defp forgotten({}, _), do: 0.0

  defp forgotten(favourites, dishes) do
    for %{keys: keys, weight: weight} <- Tuple.to_list(favourites),
        not Enum.any?(keys, &is_map_key(dishes, {:main, &1})),
        reduce: 0.0,
        do: (sum -> sum + weight)
  end

  defp forgotten_light([], _), do: 0.0

  defp forgotten_light(light, dishes) do
    for %{keys: [key], weight: weight} <- light, not is_map_key(dishes, key), reduce: 0.0 do
      sum -> sum + weight
    end
  end

  defp granted?(kinds, fam),
    do: Enum.any?(kinds, fn {key, family} -> is_map_key(fam[key], family) end)

  defp shops_cost(ctx, shops, spend) do
    over =
      case ctx.opts.remaining do
        cents when is_number(cents) -> max(spend - cents, 0) / 100 * 1.5
        _ -> 0.0
      end

    18.0 * max(map_size(shops) - 1, 0) + over
  end

  # ----------------------------------------------------------------- wishes

  # Enough for the two products a sweet may need, and for a dish that is less
  # convenient; not for a day far from the plan.
  @sweet 50.0
  @packet 22.0
  @novel {13.0, 16.0}

  # The targets of a week, with the meals that stay in the count: also for the only one
  # that is missing. Whoever searches for another dish compares them, and has no quota.
  # It is a cost like the others, so it never leaves a meal empty.
  defp quota(%{opts: %{sweets: nil, novelty: nil}}, _), do: nil
  defp quota(%{opts: %{search: true}}, _), do: nil
  defp quota(_, []), do: nil

  defp quota(ctx, free) do
    Process.delete(@classes)

    snacks =
      Enum.count(free, &(rem(&1, 4) == 2)) +
        Enum.count(ctx.opts.locks, fn {{_, slot}, _} -> slot == "snack" end)

    sweets =
      with %{} = choice <- ctx.opts.sweets do
        {low, high} = Sweets.range(choice)
        # Three days of a week already begun ask for their part.
        part = min(snacks / 7, 1.0)
        {round(low * part), ceil(high * part), choice["made"] == "home"}
      end

    novelty =
      with %{level: level} <- ctx.opts.novelty do
        {_, variants, discoveries} = Novelty.shares(level)

        kept =
          for {key, id} <- ctx.opts.locks, ctx.recipes[id], not consumed?(ctx.opts, key), do: key

        meals = length(free) + length(kept)
        {variants * meals, discoveries * meals}
      end

    %{sweets: sweets, novelty: novelty, familiar_only: match?(%{level: "none"}, ctx.opts.novelty)}
  end

  defp count_wanted(%{quota: nil}, wanted, _, _), do: wanted

  defp count_wanted(ctx, wanted, changes, before) do
    Enum.reduce(changes, wanted, fn {n, meal}, acc ->
      acc |> want(ctx, Map.get(before, n), n, -1) |> want(ctx, meal, n, 1)
    end)
  end

  defp want(acc, _, nil, _, _), do: acc

  defp want({sweet, packet, variants, news}, ctx, meal, n, by) do
    {sweet, packet} =
      case rem(n, 4) == 2 and Map.get(meal, :sweet) do
        :home -> {sweet + by, packet}
        :packet -> {sweet + by, packet + by}
        _ -> {sweet, packet}
      end

    # A second portion is not another dish.
    case not is_map_key(ctx.followers, n) and Map.get(meal, :class) do
      :variant -> {sweet, packet, variants + by, news}
      :discovery -> {sweet, packet, variants, news + by}
      _ -> {sweet, packet, variants, news}
    end
  end

  # How far each dish still to eat is, written on it for as long as it stays in the week.
  defp measured(%{quota: %{novelty: {_, _}}} = ctx, changes) do
    for {n, meal} <- changes do
      if is_map_key(meal, :class) or is_map_key(meal, :consumed),
        do: {n, meal},
        else: {n, Map.put(meal, :class, class(ctx, meal, n))}
    end
  end

  defp measured(_, changes), do: changes

  # The search meets the same dish thousands of times: it is measured once. The
  # answers live with the search, and the next one starts from none.
  defp class(ctx, meal, n) do
    known = Process.get(@classes, %{})
    key = {rem(n, 2), meal.id, meal.dish}

    case known do
      %{^key => class} ->
        class

      _ ->
        class = distance(ctx, meal, n)
        Process.put(@classes, Map.put(known, key, class))
        class
    end
  end

  defp distance(ctx, %{pieces: nil} = meal, n) do
    slot = Enum.at(@slots, rem(n, 4))
    Novelty.class(ctx.opts.novelty, ctx.recipes[meal.id], meal.parts, ctx.foods, slot)
  end

  defp distance(ctx, %{pieces: pieces}, _) do
    word = fn {_, {o, _}} ->
      Habits.word(Map.fetch!(ctx.info, o.id), Map.fetch!(ctx.foods, o.id))
    end

    {lead, others} =
      pieces
      |> Map.drop(["T", "S"])
      |> Enum.sort_by(fn {band, _} -> Map.fetch!(@leading, band) end)
      |> List.pop_at(0)

    form = Habits.form(pieces["U"] && family(pieces["U"]), pieces["B"] && family(pieces["B"]))
    Novelty.class(ctx.opts.novelty.main, form, word.(lead), Enum.map(others, word))
  end

  defp wanted_cost(nil, _), do: 0.0

  defp wanted_cost(quota, {sweet, packet, variants, news}) do
    # An explicit request for no novelty takes precedence over variety and
    # marginal ranking differences, while retaining a viable fallback if the
    # familiar dishes are incompatible with the current pantry or plan.
    {few, many} = if quota.familiar_only, do: {60.0, 80.0}, else: @novel

    sweets =
      case quota.sweets do
        nil ->
          0.0

        {low, high, home?} ->
          @sweet * (max(low - sweet, 0) + max(sweet - high, 0)) +
            if(home?, do: @packet * packet, else: 0.0)
      end

    novelty =
      case quota.novelty do
        nil -> 0.0
        {wanted, new} -> few * abs(variants - wanted) + many * abs(news - new)
      end

    sweets + novelty
  end

  # What the rules of the person add at this meal.
  defp taste(%{tastes: []}, _, _), do: 0.0
  defp taste(_, meal, n), do: Rules.cost(Map.get(meal, :tastes, []), n)

  # A dish logged in the last two weeks can wait a little.
  defp recent(%{recent: []}, _, _), do: 0.0

  defp recent(ctx, meal, n) when rem(n, 2) == 1 do
    if meal.pieces do
      0.0
    else
      Taste.recent(ctx.taste, meal.dish, meal.dish, div(n, 4)) * 2
    end
  end

  defp recent(_, _, _), do: 0.0

  # With little time the vegetables to buy are already prepared, with more time
  # the fresh ones come first. What is at home is welcome in both cases.
  @pace %{hurry: 12.0, calm: 6.0, search_calm: 4.0}
  defp pace(ctx, meal, n) when rem(n, 2) == 1 and is_map_key(ctx.limits, n) do
    calm = if ctx.opts.search, do: @pace.search_calm, else: @pace.calm

    {kind, weight} =
      if Greens.hurry?(Map.fetch!(ctx.limits, n)),
        do: {:fresh, @pace.hurry},
        else: {:prepared, calm}

    facts = ctx.facts
    weight * count_greens(meal.parts, facts, kind, 0)
  end

  defp pace(_, _, _), do: 0.0

  defp count_greens([], _, _, n), do: n

  defp count_greens([{id, _} | rest], facts, kind, n) do
    if Map.fetch!(facts, id).greens == kind,
      do: count_greens(rest, facts, kind, n + 1),
      else: count_greens(rest, facts, kind, n)
  end

  # ----------------------------------------------------------------- search

  @hot 14.0
  @cold 0.35

  defp anneal(ctx, state, rng) do
    size = tuple_size(ctx.free)
    steps = ctx.opts.steps || setting(:steps) || min(1500 + size * 1600, 45_000)
    hot = ctx.opts[:hot] || @hot
    cold = ctx.opts[:cold] || @cold
    ratio = :math.pow(cold / hot, 1 / steps)
    walk(ctx, state, state, rng, hot, ratio, steps)
  end

  # Tests only check the rules: they do not need the best menu.
  defp setting(key), do: Dispensa.RuntimeOptions.get(__MODULE__, key)

  defp walk(_, _, best, _, _, _, 0), do: best

  defp walk(ctx, state, best, rng, heat, ratio, left) do
    {changes, rng} = move(ctx, state, rng)

    if next = changes && change(ctx, state, changes) do
      delta = next.total - state.total
      {luck, rng} = :rand.uniform_s(rng)

      if delta <= 0 or luck < :math.exp(-delta / heat) do
        best = if next.total < best.total, do: next, else: best
        walk(ctx, next, best, rng, heat * ratio, ratio, left - 1)
      else
        walk(ctx, state, best, rng, heat * ratio, ratio, left - 1)
      end
    else
      walk(ctx, state, best, rng, heat * ratio, ratio, left - 1)
    end
  end

  defp move(ctx, state, rng) do
    {n, rng} = pick(ctx.free, rng)
    {roll, rng} = :rand.uniform_s(100, rng)
    main = rem(n, 2) == 1
    meal = state.meals[n]

    cond do
      meal == nil ->
        one(ctx, n, random_meal(ctx, n, rng))

      tuple_size(ctx.free) > 3 and roll <= 8 ->
        trade(ctx, state, n, meal, rng)

      main and roll > 96 and ctx.favourites != {} ->
        one(ctx, n, favourite(ctx, n, rng))

      main and meal.pieces != nil ->
        cond do
          roll <= 18 -> replace_everywhere(ctx, state, n, meal, rng)
          roll <= 62 -> one(ctx, n, new_piece(ctx, state, n, meal, rng))
          roll <= 80 -> one(ctx, n, new_size(ctx, n, meal, rng))
          roll <= 86 -> one(ctx, n, drop_piece(ctx, n, meal, rng))
          roll <= 93 -> one(ctx, n, dish(ctx, n, rng))
          true -> one(ctx, n, random_meal(ctx, n, rng))
        end

      roll <= 40 ->
        one(ctx, n, serving(ctx, n, meal, rng))

      roll <= 65 ->
        one(ctx, n, like_another_day(ctx, state, n, rng))

      true ->
        one(ctx, n, random_meal(ctx, n, rng))
    end
  end

  # One of the dishes the person wants to see again.
  defp favourite(ctx, n, rng) do
    {dish, rng} = pick(ctx.favourites, rng)
    ctx |> favourite_plates(n, dish) |> List.to_tuple() |> pick(rng)
  end

  defp favourite_meals(ctx, n) when rem(n, 2) == 1,
    do: Enum.flat_map(Tuple.to_list(ctx.favourites), &favourite_plates(ctx, n, &1))

  defp favourite_meals(ctx, n), do: Enum.flat_map(ctx.light, &favourite_plates(ctx, n, &1))

  defp favourite_plates(ctx, n, %{pieces: nil, dish: id}) do
    case Map.get(Map.fetch!(ctx.whole_by_id, n), id) do
      nil -> []
      dish -> Tuple.to_list(dish.servings)
    end
  end

  defp favourite_plates(ctx, n, %{pieces: pieces}) do
    # Every piece smaller, usual or larger; the search adjusts them one by one.
    for part <- [0, 1, 2],
        sized = Map.new(pieces, fn {band, {o, _}} -> {band, {o, size(o, part)}} end),
        meal = plate(ctx, n, sized),
        uniq: true,
        do: meal
  end

  defp size(o, part), do: div((tuple_size(o.sizes) - 1) * part, 2)

  defp one(_, _, {nil, rng}), do: {nil, rng}
  defp one(_, n, {meal, rng}), do: {[{n, meal}], rng}

  defp pick({}, rng), do: {nil, rng}

  defp pick(tuple, rng) do
    {i, rng} = :rand.uniform_s(tuple_size(tuple), rng)
    {elem(tuple, i - 1), rng}
  end

  defp random_meal(ctx, n, rng) when rem(n, 2) == 1 do
    {roll, rng} = :rand.uniform_s(100, rng)
    pool = ctx.pools[ctx.limits[n]]

    if (roll <= 25 and ctx.whole[n] != {}) or not complete?(pool, ctx.opts),
      do: dish(ctx, n, rng),
      else: random_plate(ctx, n, pool, rng)
  end

  defp random_meal(ctx, n, rng), do: dish(ctx, n, rng)

  defp random_plate(ctx, n, pool, rng) do
    {roll, rng} = :rand.uniform_s(100, rng)

    bands =
      cond do
        pool["U"] != {} and (roll <= 6 or pool["P"] == {} or pool["V"] == {}) -> ~w(U B T)
        roll <= 25 -> ~w(P V B)
        roll <= 85 -> ~w(P V B T)
        roll <= 92 -> ~w(P V T)
        true -> ~w(P V)
      end

    {bands, rng} =
      if pool["L"] != {} and "P" in bands do
        {roll, rng} = :rand.uniform_s(100, rng)
        {if(roll <= 25, do: bands ++ ["L"], else: bands), rng}
      else
        {bands, rng}
      end

    {bands, rng} =
      if pool["W"] != {} and "V" in bands do
        {roll, rng} = :rand.uniform_s(100, rng)
        {if(roll <= 25, do: bands ++ ["W"], else: bands), rng}
      else
        {bands, rng}
      end

    {bands, rng} =
      if pool["S"] != {} and "T" in bands do
        {roll, rng} = :rand.uniform_s(100, rng)
        {if(roll <= 20, do: bands ++ ["S"], else: bands), rng}
      else
        {bands, rng}
      end

    {pieces, rng} =
      Enum.reduce(bands, {%{}, rng}, fn band, {acc, rng} ->
        case option(pool[band], rng) do
          {nil, rng} -> {acc, rng}
          {piece, rng} -> {Map.put(acc, band, piece), rng}
        end
      end)

    case pieces do
      # The usual soup draw (base and seasoning) cannot produce a cold
      # gazpacho plate. Draw a protein and a compatible base from this pool.
      %{"U" => {%{role: :gazpacho} = soup, _} = main} ->
        pulses = for o <- Tuple.to_list(pool["P"]), Plates.cold_pulse?(o.role), do: o
        breads = for o <- Tuple.to_list(pool["B"]), Plates.base_fits?(soup, o), do: o
        {protein, rng} = option(List.to_tuple(pulses), rng)
        {bread, rng} = option(List.to_tuple(breads), rng)
        dish = %{"U" => main, "P" => protein}
        dish = if bread, do: Map.put(dish, "B", bread), else: dish
        {if(protein, do: plate(ctx, n, dish)), rng}

      %{"U" => {%{role: role}, _} = main} when role in @with_side ->
        {side, rng} = option(pool["V"], rng)
        {if(side, do: plate(ctx, n, %{"U" => main, "V" => side})), rng}

      _ ->
        {plate(ctx, n, pieces), rng}
    end
  end

  defp option(pool, rng) do
    case pick(pool, rng) do
      {nil, rng} ->
        {nil, rng}

      {o, rng} ->
        {i, rng} = :rand.uniform_s(tuple_size(o.sizes), rng)
        {{o, i - 1}, rng}
    end
  end

  defp dish(ctx, n, rng) do
    case pick(ctx.whole[n], rng) do
      {nil, rng} -> {nil, rng}
      {dish, rng} -> pick(dish.servings, rng)
    end
  end

  # Another serving of the same dish.
  defp serving(ctx, n, meal, rng) do
    case Map.get(Map.fetch!(ctx.whole_by_id, n), meal.id) do
      nil -> {nil, rng}
      dish -> pick(dish.servings, rng)
    end
  end

  # The easiest way to a short list: eat again what is already planned.
  defp like_another_day(ctx, state, n, rng) do
    {other, rng} = pick(ctx.free, rng)
    meal = Map.get(state.meals, other)

    cond do
      other == n or meal == nil or rem(other, 4) != rem(n, 4) -> {nil, rng}
      not allowed?(ctx, n, meal) -> {nil, rng}
      true -> {meal, rng}
    end
  end

  defp allowed?(ctx, n, %{pieces: nil} = meal),
    do: is_map_key(Map.fetch!(ctx.whole_by_id, n), meal.id)

  defp allowed?(ctx, n, meal),
    do: meal.hands <= Map.fetch!(ctx.limits, n) and not avoided_plate?(ctx, n, meal.dish)

  # Two meals change place.
  defp trade(ctx, state, n, meal, rng) do
    {m, rng} = pick(ctx.free, rng)
    {trade_changes(ctx, n, meal, m, state.meals[m]), rng}
  end

  defp trade_changes(ctx, n, meal, m, other) do
    if m != n and other != nil and rem(m, 2) == rem(n, 2) and
         (rem(n, 2) == 1 or rem(m, 4) == rem(n, 4)) and
         allowed?(ctx, n, other) and allowed?(ctx, m, meal),
       do: [{n, other}, {m, meal}]
  end

  @optional ~w(V B T)

  # One piece changes. Half of the times it is a product already in the week.
  defp new_piece(ctx, state, n, meal, rng) do
    pool = ctx.pools[ctx.limits[n]]
    lead = if is_map_key(meal.pieces, "U"), do: "U", else: "P"

    bands =
      cond do
        match?({%{role: :gazpacho}, _}, meal.pieces["U"]) -> {"U", "V", "B", "P"}
        lead == "P" and pool["L"] != {} -> {lead, "V", "W", "B", "T", "L"}
        lead == "P" -> {lead, "V", "W", "B", "T"}
        true -> {lead, "V", "B", "T"}
      end

    bands =
      if pool["S"] != {} and is_map_key(meal.pieces, "T"),
        do: Tuple.insert_at(bands, tuple_size(bands), "S"),
        else: bands

    {band, rng} = pick(bands, rng)
    {roll, rng} = :rand.uniform_s(100, rng)

    {piece, rng} =
      if roll <= 55 do
        {m, rng} = pick(ctx.free, rng)

        case state.meals[m] do
          %{pieces: %{^band => {o, i}}} ->
            if o.hands <= ctx.limits[n], do: {{o, i}, rng}, else: {nil, rng}

          _ ->
            option(pool[band], rng)
        end
      else
        option(pool[band], rng)
      end

    if piece == nil or meal.pieces[band] == piece,
      do: {nil, rng},
      else: {plate(ctx, n, Map.put(meal.pieces, band, piece)), rng}
  end

  defp new_size(ctx, n, meal, rng) do
    {band, rng} = pick(List.to_tuple(Map.keys(meal.pieces)), rng)
    {o, i} = meal.pieces[band]
    {j, rng} = :rand.uniform_s(tuple_size(o.sizes), rng)

    if j - 1 == i,
      do: {nil, rng},
      else: {plate(ctx, n, Map.put(meal.pieces, band, {o, j - 1})), rng}
  end

  defp drop_piece(ctx, n, meal, rng) do
    optional = @optional ++ for(band <- ~w(L W S), is_map_key(meal.pieces, band), do: band)
    {band, rng} = pick(List.to_tuple(optional), rng)

    if is_map_key(meal.pieces, band),
      do: {plate(ctx, n, without_piece(meal.pieces, band)), rng},
      else: {nil, rng}
  end

  # Swap a product for another one in all its meals: the only way to take a
  # product off the list when it appears more than once.
  defp replace_everywhere(ctx, state, n, meal, rng) do
    {band, rng} = pick(List.to_tuple(Map.keys(meal.pieces)), rng)
    {old, _} = meal.pieces[band]
    {next, rng} = option(ctx.pools[ctx.limits[n]][band], rng)

    if next == nil or elem(next, 0).id == old.id do
      {nil, rng}
    else
      {o, _} = next

      changes =
        for {m, _} <- state.uses[old.id],
            %{pieces: %{^band => {%{id: id}, i}} = pieces} <- [state.meals[m]],
            id == old.id do
          fits = o.hands <= ctx.limits[m]
          i = min(i, tuple_size(o.sizes) - 1)
          fits && {m, plate(ctx, m, Map.put(pieces, band, {o, i}))}
        end

      if changes == [] or Enum.any?(changes, &(&1 == false or elem(&1, 1) == nil)),
        do: {nil, rng},
        else: {changes, rng}
    end
  end

  # Look systematically for what the random walk left behind: a product that
  # can be taken off the list, one that a better product replaces everywhere,
  # another dish, another serving.
  defp polish(ctx, state) do
    Enum.reduce_while(1..6, state, fn _, state ->
      next =
        state
        |> drop_products(ctx)
        |> better_products(ctx)
        |> better_meals(ctx)
        |> balance_days(ctx)

      if state.total - next.total > 0.05, do: {:cont, next}, else: {:halt, next}
    end)
  end

  # After consolidating packs, try exchanging existing meals across days.
  # No new brand or serving is needed to improve the daily balance.
  defp balance_days(state, %{mirror: mirror}) when map_size(mirror) > 0, do: state

  defp balance_days(state, ctx) do
    free = Tuple.to_list(ctx.free)

    for n <- free, m <- free, div(n, 4) < div(m, 4), reduce: state do
      best ->
        with meal when not is_nil(meal) <- best.meals[n],
             changes when is_list(changes) <- trade_changes(ctx, n, meal, m, best.meals[m]) do
          keep_best(change(ctx, best, changes), best)
        else
          _ -> best
        end
    end
  end

  # The products used least come first: they are the easiest to give up.
  defp drop_products(state, ctx) do
    state.uses
    |> Enum.filter(fn {_, uses} -> uses != [] end)
    |> Enum.sort_by(fn {id, uses} -> {length(uses), id} end)
    |> Enum.reduce(state, fn {id, _}, state ->
      meals = for {n, _} <- state.uses[id], do: n
      free = Enum.all?(meals, &(not is_map_key(state.meals[&1], :locked)))

      next =
        free && meals != [] &&
          Enum.reduce_while(meals, state, fn n, acc ->
            case best_change(ctx, acc, n, without(acc, ctx, n, id)) do
              nil -> {:halt, nil}
              next -> {:cont, next}
            end
          end)

      if next && next.total < state.total - 0.01, do: next, else: state
    end)
  end

  # The same meal without a product: another piece of the same kind among
  # those of the week, no piece at all, or a dish of another day.
  defp without(state, ctx, n, id) do
    meal = state.meals[n]
    limit = ctx.limits[n]

    others =
      for {m, other} <- state.meals,
          m != n,
          rem(m, 2) == rem(n, 2) and (rem(n, 2) == 1 or rem(m, 4) == rem(n, 4)),
          not is_map_key(other, :locked),
          not List.keymember?(other.parts, id, 0),
          allowed?(ctx, n, other),
          uniq: true,
          do: other

    changed =
      with %{pieces: %{} = pieces} <- meal,
           {band, _} <- Enum.find(pieces, fn {_, {o, _}} -> o.id == id end) do
        used =
          for {_, %{pieces: %{^band => {o, _}}}} <- state.meals,
              o.id != id and o.hands <= limit,
              uniq: true,
              do: o

        swapped =
          for o <- used, i <- 0..(tuple_size(o.sizes) - 1) do
            plate(ctx, n, Map.put(pieces, band, {o, i}))
          end

        dropped =
          if band in ["L", "W", "S" | @optional],
            do: [plate(ctx, n, without_piece(pieces, band))],
            else: []

        Enum.reject(swapped ++ dropped, &is_nil/1)
      else
        _ -> []
      end

    changed ++ others
  end

  # Each product against every other of its kind, in all its meals at once.
  defp better_products(state, ctx) do
    state.uses
    |> Enum.filter(fn {_, uses} -> uses != [] end)
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
    |> Enum.reduce(state, fn id, state ->
      places =
        for {n, _} <- state.uses[id],
            %{pieces: %{} = pieces} <- [state.meals[n]],
            {band, {%{id: ^id}, i}} <- pieces,
            do: {n, band, i, pieces}

      # A product that is a side in one meal and the protein of another is left
      # to the other moves.
      mixed? = places |> Enum.uniq_by(&elem(&1, 1)) |> length() > 1

      if places == [] or mixed? or length(places) < length(state.uses[id]) do
        state
      else
        band = places |> hd() |> elem(1)
        limit = places |> Enum.map(fn {n, _, _, _} -> ctx.limits[n] end) |> Enum.min()

        for o <- Tuple.to_list(ctx.pools[limit][band] || {}), o.id != id, reduce: state do
          best ->
            last = tuple_size(o.sizes) - 1

            changes =
              for {n, _, i, pieces} <- places,
                  do: {n, plate(ctx, n, Map.put(pieces, band, {o, min(i, last)}))}

            if Enum.any?(changes, &(elem(&1, 1) == nil)),
              do: best,
              else: keep_best(change(ctx, state, changes), best)
        end
      end
    end)
  end

  defp better_meals(state, ctx) do
    Enum.reduce(Tuple.to_list(ctx.free), state, fn n, state ->
      case state.meals[n] do
        nil ->
          state

        meal ->
          others = variants(ctx, state, n, meal) ++ favourite_meals(ctx, n)

          Enum.reduce(others, state, fn variant, best ->
            keep_best(change(ctx, state, [{n, variant}]), best)
          end)
      end
    end)
  end

  defp keep_best(nil, best), do: best
  defp keep_best(next, best), do: if(next.total < best.total - 0.001, do: next, else: best)

  defp variants(ctx, state, n, %{pieces: nil} = meal) do
    same =
      case Map.get(Map.fetch!(ctx.whole_by_id, n), meal.id) do
        nil -> []
        dish -> Tuple.to_list(dish.servings)
      end

    if rem(n, 2) == 1, do: same, else: same ++ without(state, ctx, n, nil)
  end

  defp variants(ctx, state, n, %{pieces: pieces, kind: kind}) do
    sizes =
      for {band, {o, i}} <- pieces, j <- 0..(tuple_size(o.sizes) - 1), j != i do
        Map.put(pieces, band, {o, j})
      end

    fewer = for band <- ~w(B T L W S), is_map_key(pieces, band), do: without_piece(pieces, band)

    more =
      for band <- ~w(V W B T S L),
          not is_map_key(pieces, band),
          band != "S" or is_map_key(pieces, "T"),
          o <- Tuple.to_list(ctx.pools[ctx.limits[n]][band]),
          do: Map.put(pieces, band, {o, 0})

    # Try a missing favourite or finish a pack that would not cover every
    # meal in better_products/2. For a repeated plate, try other ingredients
    # already on the week's list, without shopping for another variety.
    repeated = state.dishes[{:main, kind}] > 1

    swaps =
      for {id, o} <- ctx.by_id,
          o.hands <= ctx.limits[n],
          base = swap_base(pieces, o),
          amount = swap_amount(ctx, state, o, repeated),
          is_nil(ctx.opts.expiries[id]) or ctx.opts.expiries[id] >= div(n, 4),
          i <- 0..(tuple_size(o.sizes) - 1),
          amount == :any or elem(elem(o.sizes, i), 0) <= amount,
          do: Map.put(base, o.band, {o, i})

    Enum.reject(Enum.map(sizes ++ fewer ++ more ++ swaps, &plate(ctx, n, &1)), &is_nil/1)
  end

  # Try cold soup alongside pulses even without another soup to swap out.
  defp swap_base(%{"P" => {%{role: role}, _}} = pieces, %{role: :gazpacho})
       when not is_map_key(pieces, "U"),
       do: if(Plates.cold_pulse?(role), do: Map.drop(pieces, ~w(T S L)))

  defp swap_base(pieces, %{band: band, id: id}) do
    case pieces[band] do
      {%{id: current}, _} when current != id -> pieces
      _ -> nil
    end
  end

  defp swap_amount(ctx, state, o, repeated) do
    cond do
      ctx.facts[o.id].turn > 0 and state.uses[o.id] in [nil, []] -> :any
      repeated and o.band != "T" and match?([_ | _], state.uses[o.id]) -> :any
      ctx.info[o.id].perishable -> ctx.opts.stock[o.id]
      true -> nil
    end
  end

  # ---------------------------------------------------------- other dishes

  # Around the proteins worth a try, or around what the person asked for.
  defp best_plates(ctx, n, cost) when rem(n, 2) == 1 do
    pool = ctx.pools[ctx.limits[n]]

    must = ctx.opts.must
    starts = if must == [], do: leads(pool, cost, 12), else: starts(ctx, pool, must, cost)

    known =
      for pieces <- known(ctx, pool),
          Enum.all?(must, &there?(pieces, &1)),
          meal = plate(ctx, n, pieces),
          do: {cost.(meal), pieces}

    known = known |> Enum.sort_by(&elem(&1, 0)) |> Enum.take(12) |> Enum.map(&elem(&1, 1))
    Enum.flat_map(Enum.uniq(known ++ starts), &plates_around(ctx, n, pool, cost, &1))
  end

  defp best_plates(_, _, _), do: []

  # The plates the person asked to see often, and the combinations that are known
  # to work, each with the products that suit this week best.
  defp known(ctx, pool) do
    options =
      for {band, all} <- pool, band not in ~w(L W S), o <- Tuple.to_list(all), do: {band, o}

    usual = fn {band, o} -> {band, {o, div(tuple_size(o.sizes), 2)}} end
    by_id = Map.new(options, fn {_, o} -> {o.id, o} end)
    sides = Map.new(Enum.flat_map(~w(L W S), &Tuple.to_list(pool[&1])), &{&1.id, &1})

    by_family =
      options
      |> Enum.sort_by(fn {_, o} -> o.rank end, :desc)
      |> Map.new(fn {_, o} = option -> {o.family, usual.(option)} end)

    liked =
      for {ids, vote} <- ctx.votes,
          vote in [4, 5],
          found = Enum.map(ids, &(by_id[&1] || sides[&1])),
          Enum.all?(found),
          pieces = on_plate(found, sides),
          pieces != nil,
          do: pieces

    classic =
      for families <- Pairings.dishes(),
          found = Enum.map(families, &by_family[&1]),
          Enum.all?(found),
          pieces = Map.new(found),
          map_size(pieces) == length(found),
          do: pieces

    liked ++ classic
  end

  # A dozen kinds of protein, each with the product that suits this week best.
  defp leads(pool, cost, count, filter \\ fn _ -> true end) do
    options =
      for band <- ~w(P U),
          o <- Tuple.to_list(pool[band]),
          filter.({band, o}),
          i <- sizes(o) do
        {q, sum} = elem(o.sizes, i)

        alone = %{
          id: nil,
          dish: [o.id],
          kind: [o.id],
          parts: [{o.id, q}],
          sum: sum,
          score: 0.0
        }

        alone = Map.merge(alone, %{pieces: nil, whole: true, p: o.family, v: nil, b: nil})
        {cost.(alone), o.family, %{band => {o, i}}}
      end

    options
    |> Enum.sort_by(fn {cost, family, _} -> {cost, family} end)
    |> Enum.uniq_by(&elem(&1, 1))
    |> Enum.take(count)
    |> Enum.map(&elem(&1, 2))
  end

  # Every way to put the products asked for on one plate. The most specific
  # request goes first, so that "tofu" is satisfied by the smoked one of
  # "affumicato". Without a protein among them, some are tried.
  @starts 24
  defp starts(ctx, pool, groups, cost) do
    {complete, open} =
      groups
      |> Enum.sort_by(&MapSet.size/1)
      |> Enum.reduce([%{}], fn group, starts ->
        starts |> Enum.flat_map(&place(&1, pool, group)) |> Enum.uniq() |> Enum.take(@starts)
      end)
      |> Enum.split_with(&(is_map_key(&1, "P") or is_map_key(&1, "U")))

    complete ++
      for pieces <- Enum.take(open, 4),
          lead <- leads(pool, cost, 8, &lead_fits?(ctx, pieces, &1)),
          do: Map.merge(lead, pieces)
  end

  defp lead_fits?(ctx, pieces, {band, o}) do
    merged = Map.put(pieces, band, {o, 0})
    options = for {_, {p, _}} <- merged, do: p
    cuisines = for %{cuisine: c} when not is_nil(c) <- options, uniq: true, do: c

    # The first vegetable can still come: `plates_around/5` looks for it.
    second? =
      if is_map_key(merged, "V") or is_map_key(merged, "U"),
        do: second_fits?(ctx, merged),
        else: true

    # The same for the first condiment, and for the food that the second one suits.
    finish? =
      case merged do
        %{"S" => _, "U" => _} -> false
        %{"S" => {second, _}, "T" => {first, _}} -> Plates.finish_of?(second, first, ctx.table)
        _ -> true
      end

    side_fits?(merged) and second? and finish? and length(cuisines) < 2 and
      Plates.accompaniments_fit?(merged) and
      is_number(pairs(ctx.table, options, nil))
  end

  defp there?(pieces, group), do: Enum.any?(pieces, fn {_, {o, _}} -> o.id in group end)

  defp place(pieces, pool, group) do
    if there?(pieces, group) do
      [pieces]
    else
      # Who looks for ketchup finds the dishes written with it, not any plate with a
      # spoonful beside.
      for {band, options} <- pool,
          not is_map_key(pieces, band),
          o <- asked(Tuple.to_list(options), group),
          not Plates.finish_only?(o.role),
          do: Map.put(pieces, band, {o, 0})
    end
  end

  # What it starts with stays and only changes serving. The other pieces are
  # chosen one at a time, twice. Around the best plate come those with another
  # vegetable or another base.
  defp plates_around(ctx, n, pool, cost, pieces) do
    fixed = Map.keys(pieces)
    with_piece = &with_piece(&1, pool, &2, &2 in fixed)

    best = fn pieces, band ->
      pieces |> with_piece.(band) |> ranked(ctx, n, cost) |> List.first({nil, nil, pieces})
    end

    {lead, side} =
      case pieces do
        %{"U" => {%{role: :gazpacho}, _}} -> {"U", ["P" | Enum.filter(fixed, &(&1 == "V"))]}
        %{"U" => {%{role: role}, _}} when role in @with_side -> {"U", ["V", "P"]}
        %{"U" => _} -> {"U", for(band <- ~w(P V), band in fixed, do: band)}
        _ -> {"P", ["V"]}
      end

    bands = side ++ ["B", "T", lead] ++ side ++ ["W", "L", "B", "T", "S"]
    pieces = Enum.reduce(bands, pieces, fn band, pieces -> elem(best.(pieces, band), 2) end)

    several = fn band ->
      pieces
      |> with_piece.(band)
      |> ranked(ctx, n, cost)
      |> Enum.uniq_by(fn {_, _, pieces} -> family(pieces[band]) end)
      |> Enum.take(3)
      |> Enum.map(fn {_, _, pieces} -> pieces[band] end)
    end

    vegetables = if "V" in side, do: several.("V"), else: [nil]

    # The same plate with and without its side, its second vegetable or condiment,
    # are two dishes to choose from.
    with_and_without =
      &if(pieces[&1] && &1 not in fixed, do: [pieces[&1], nil], else: [pieces[&1]])

    for v <- vegetables,
        b <- several.("B"),
        l <- with_and_without.("L"),
        w <- with_and_without.("W"),
        s <- with_and_without.("S") do
      for {band, piece} <- [{"V", v}, {"B", b}, {"L", l}, {"W", w}, {"S", s}], reduce: pieces do
        pieces -> if piece, do: Map.put(pieces, band, piece), else: Map.delete(pieces, band)
      end
      |> then(&if(second_fits?(ctx, &1), do: &1, else: Map.delete(&1, "W")))
      |> then(&if(finish_fits?(ctx, &1), do: &1, else: Map.delete(&1, "S")))
    end
    |> ranked(ctx, n, cost)
    |> Enum.map(fn {cost, meal, _} -> {cost, meal} end)
  end

  # The same pieces with every option of a band, or with every serving of the
  # product that is there.
  defp with_piece(pieces, _, band, true) do
    {o, _} = pieces[band]
    for i <- sizes(o), do: Map.put(pieces, band, {o, i})
  end

  defp with_piece(pieces, pool, band, false) do
    others = for o <- Tuple.to_list(pool[band]), i <- sizes(o), do: Map.put(pieces, band, {o, i})
    [Map.delete(pieces, band) | others]
  end

  defp ranked(options, ctx, n, cost) do
    for(pieces <- options, meal = plate(ctx, n, pieces), do: {cost.(meal), meal, pieces})
    |> Enum.sort_by(fn {cost, meal, _} -> {cost, meal.dish} end)
  end

  defp sizes(o), do: 0..(tuple_size(o.sizes) - 1)

  defp best_servings(ctx, n, cost) do
    for dish <- Tuple.to_list(ctx.whole[n]) do
      dish.servings
      |> Tuple.to_list()
      |> Enum.map(&{cost.(&1), &1})
      |> Enum.min_by(&elem(&1, 0))
    end
  end

  # Every dish there is, once, in its best servings.
  defp cheapest(options),
    do:
      options
      |> Enum.sort_by(fn {cost, meal} -> {cost, meal.dish} end)
      |> Enum.uniq_by(fn {_, meal} -> meal.dish end)

  # Something else for real: after each choice, what resembles it waits.
  defp different(options, count) do
    {chosen, _} =
      Enum.reduce(1..count, {[], options}, fn
        _, {chosen, []} ->
          {chosen, []}

        _, {chosen, left} ->
          {_, meal} =
            best =
            Enum.min_by(left, fn {cost, meal} ->
              {Enum.reduce(chosen, cost, &(&2 + alike(&1, meal))), meal.dish}
            end)

          {[meal | chosen], List.delete(left, best)}
      end)

    Enum.reverse(chosen)
  end

  defp alike(a, b) do
    for {key, weight} <- [p: 14.0, kind: 9.0, v: 10.0, b: 6.0], reduce: 0.0 do
      sum -> if a[key] && a[key] == b[key], do: sum + weight, else: sum
    end
  end

  # ----------------------------------------------------------------- output

  defp output(ctx, state) do
    Enum.reduce(state.meals, %{meals: %{}, recipes: %{}}, fn {n, meal}, acc ->
      key = unnumber(n)

      if meal.pieces do
        recipe =
          meal.parts
          |> Enum.map(fn {id, q} -> {ctx.foods[id], ctx.info[id], q} end)
          |> Plates.recipe()

        %{
          meals: Map.put(acc.meals, key, %{id: recipe["id"], items: Map.new(meal.parts)}),
          recipes: Map.put_new(acc.recipes, recipe["id"], recipe)
        }
      else
        put_in(acc, [:meals, key], %{id: meal.id, items: Map.new(meal.parts)})
      end
    end)
  end

  # ------------------------------------------------------------- arithmetic

  defp sum(ctx, parts) do
    Enum.reduce(parts, @zero, fn {id, q}, acc -> plus(acc, times(ctx.nutrients[id], q)) end)
  end

  defp times({a, b, c, d, e, f, g}, q),
    do: {a * q, b * q, c * q, d * q, e * q, f * q, g * q}

  defp plus({a, b, c, d, e, f, g}, {h, i, j, k, l, m, n}),
    do: {a + h, b + i, c + j, d + k, e + l, f + m, g + n}

  defp minus({a, b, c, d, e, f, g}, {h, i, j, k, l, m, n}),
    do: {a - h, b - i, c - j, d - k, e - l, f - m, g - n}

  defp square(x), do: x * x
end
