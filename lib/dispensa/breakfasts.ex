defmodule Dispensa.Breakfasts do
  @moduledoc """
  Breakfasts and snacks made of pieces, like lunches and dinners are in
  `Dispensa.Plates`: yogurt, cereals and fruit; bread, a cream and a jam; a
  fruit and a handful of nuts.

  A few products for each piece are enough for a week. They are chosen from
  what is at home, voted and in season, then rotated with the seed, and every
  pattern draws from the same few: the pear of the morning bowl is also the
  pear of the afternoon. `Dispensa.Menu` decides which dish goes on which day.

  Flavours that nobody mixes, such as cocoa and kiwi, are never combined;
  classic pairs, such as pears and walnuts, are proposed first.
  """
  alias Dispensa.{Bands, Costs, Equivalents, Menu, Planner, Season, Stock}
  alias Dispensa.DynamicRecipes.PantryInstructions

  # A piece: the roles that can fill it and how many products share a week.
  @pieces %{
    baking_flour: {[:flour], 2},
    erythritol: {[:erythritol], 1},
    sugar: {[:sugar], 1},
    sweetener_blend: {[:sweetener_blend], 1},
    baking_yeast: {[:baking_yeast], 1},
    baking_starter: {[:baking_starter], 1},
    cinnamon: {[:cinnamon], 1},
    vanilla: {[:vanilla], 1},
    corn_starch: {[:starch], 1},
    banana_pulp: {[:banana, :fruit], 1},
    bake: {[:bake_sweet], 1},
    granules: {[:coconut], 1},
    hot: {[:hot_cocoa], 1},
    popping: {[:popping], 1},
    oil: {[:oil], 1},
    stewed: {[:stew_fruit], 1},
    coffee: {[:coffee], 1},
    infusion: {[:infusion], 1},
    water: {[:water], 1},
    beverage: {[:beverage], 1},
    soluble: {[:soluble], 1},
    soluble_tea: {[:soluble], 1},
    sweet_cocoa: {[:soluble], 1},
    drink_concentrate: {[:soluble], 1},
    flakes: {[:flakes, :porridge_mix], 2},
    bran: {[:bran], 1},
    topping: {[:crunchy_fruit, :fruit_powder], 1},
    trail: {[:trail_mix], 1},
    choc_cakes: {[:choc_cakes], 1},
    syrup: {[:syrup], 1},
    meal: {[:meal], 1},
    batter: {[:batter], 1},
    yogurt: {~w(yogurt coffee_yogurt)a, 2},
    cereal: {~w(cereal puffed)a, 2},
    crispies: {~w(crispies)a, 1},
    oats: {~w(oats)a, 1},
    drink: {~w(drink choc_drink)a, 2},
    juice: {~w(fruit_juice orange_juice)a, 1},
    chestnuts: {~w(chestnuts)a, 1},
    raw_chestnuts: {[:raw_chestnuts], 1},
    cocoa: {~w(cocoa)a, 1},
    fruit: {~w(fruit fresh_fruit)a, 4},
    puree: {[:puree], 1},
    nuts: {~w(nuts cashews pistachios)a, 2},
    crunch: {~w(nuts cashews pistachios seeds)a, 3},
    salted: {[:savory_nuts], 1},
    frisella: {[:frisella], 1},
    cream: {~w(peanut nut_spread)a, 2},
    fruit_cream: {~w(peanut nut_spread sweet_spread)a, 2},
    jam: {~w(jam compote)a, 1},
    toast: {~w(sweet_bread rusks bread)a, 3},
    bread: {~w(bread)a, 1},
    avocado: {[:avocado], 1},
    mini_cake: {[:mini_cake], 1},
    cakes: {~w(cakes)a, 1},
    crackers: {~w(crackers cakes chips)a, 2},
    hummus: {~w(hummus)a, 1},
    spread: {~w(hummus savory_spread)a, 2},
    tomato: {~w(tomato)a, 1},
    crudites: {~w(carrot tomato)a, 2},
    beans: {~w(edamame lupini)a, 2},
    crunchy: {~w(roasted_chickpeas roasted_broad_beans roasted_soy roasted_pulses)a, 2},
    dried: {~w(dates dried_fruit)a, 2},
    chocolate: {~w(chocolate)a, 1},
    powder: {~w(protein_powder)a, 1},
    bar: {~w(bar)a, 2},
    cookies: {~w(cookies biscuit)a, 1},
    dessert: {~w(plant_dessert)a, 2},
    ice_cream: {~w(ice_cream)a, 2},
    pastry: {~w(pastry)a, 2},
    candy: {~w(candy)a, 1},
    polyol_candy: {[:candy], 1},
    shake: {~w(shake)a, 1}
  }

  # Grams or millilitres for an adult who eats about 2,400 kcal a day.
  @patterns [
    {"breakfast", "porridge-zucchero", 10, oats: 45, drink: 220, fruit: 100, sugar: 5, nuts: 12},
    {"breakfast", "porridge-dolcificante", 10,
     oats: 45, drink: 220, fruit: 100, sweetener_blend: 3, nuts: 12},
    {"breakfast", "pane-lievitato", 110,
     baking_flour: 75, baking_yeast: 1, sugar: 2, oil: 5, hummus: 50, tomato: 100},
    {"breakfast", "pane-pasta-madre", 140,
     baking_flour: 75, baking_starter: 4, sugar: 2, oil: 5, hummus: 50, tomato: 100},
    {"breakfast", "tortino-cacao", 35,
     baking_flour: 55, banana_pulp: 110, cocoa: 8, erythritol: 5, drink: 70},
    {"snack", "tortino-cacao", 30,
     baking_flour: 35, banana_pulp: 75, cocoa: 5, erythritol: 4, drink: 45},
    {"snack", "crema-vaniglia", 15, drink: 180, corn_starch: 12, vanilla: 1, sugar: 8},
    {"snack", "crema-cacao", 15, drink: 180, corn_starch: 10, cocoa: 6, sugar: 10},
    {"breakfast", "porridge-vaniglia", 12, oats: 50, drink: 210, vanilla: 1, banana_pulp: 100},
    {"breakfast", "porridge-cannella", 10, oats: 50, banana_pulp: 100, cinnamon: 1, drink: 200},
    {"snack", "dolce-cotto", 60, bake: 75, drink: 150},
    {"snack", "mais-scoppiato", 10, popping: 25, oil: 4},
    {"breakfast", "dolce-tostato", 8, pastry: 65, yogurt: 155, stewed: 90},
    {"breakfast", "dolce-latte", 4, pastry: 70, drink: 200, fruit: 100},
    {"breakfast", "dolce-yogurt", 3, pastry: 55, yogurt: 170, fruit: 110},
    {"breakfast", "crema-cereali", 3, dessert: 125, cereal: 40, fruit: 100},
    {"snack", "dolce-yogurt", 2, pastry: 45, yogurt: 125, fruit: 65},
    {"breakfast", "tazza-calda", 10, hot: 20, drink: 200, cookies: 30},
    {"breakfast", "granella", 3, granules: 10, yogurt: 180, cereal: 40},
    {"breakfast", "frutta-cotta", 20, stewed: 100, oats: 45, drink: 200},
    {"breakfast", "tazzina", 5, coffee: 40, toast: 65, jam: 25, nuts: 20},
    {"breakfast", "infuso", 8, infusion: 220, cookies: 45, nuts: 20},
    {"breakfast", "solubile", 4, soluble: 4, drink: 200, cookies: 45},
    {"breakfast", "cacao-solubile", 5, sweet_cocoa: 12, drink: 200, cookies: 45},
    {"breakfast", "fiocchi", 15, flakes: 50, drink: 220, crunch: 15},
    {"breakfast", "crusca", 12, bran: 12, oats: 40, drink: 220, fruit: 100},
    {"breakfast", "sciroppo", 10, syrup: 8, oats: 45, drink: 220, crunch: 15},
    {"breakfast", "scaglie", 5, chocolate: 12, yogurt: 180, cereal: 45},
    {"breakfast", "spremuta", 4, juice: 150, toast: 70, cream: 22},
    {"breakfast", "farina-dolce", 15, meal: 12, oats: 45, drink: 230, fruit: 100},
    {"breakfast", "farina-dolce", 15, meal: 12, flakes: 45, drink: 230, fruit: 100},
    {"breakfast", "pancake", 15, batter: 70, drink: 110, jam: 25},
    {"snack", "yogurt-mix", 2, trail: 22, yogurt: 150},
    {"snack", "acqua", 2, water: 250, trail: 30},
    {"snack", "bibita", 2, beverage: 150, crackers: 25},
    {"snack", "infuso-solubile", 4, soluble_tea: 5, cookies: 30, nuts: 15},
    {"snack", "bibita-diluita", 2, drink_concentrate: 15, crackers: 25, nuts: 15},
    {"snack", "frutta-croccante", 2, topping: 8, yogurt: 170, cereal: 20},
    {"snack", "gallette-fondenti", 1, choc_cakes: 25, drink: 150},
    {"breakfast", "ciotola", 3, yogurt: 200, cereal: 45, fruit: 130},
    {"breakfast", "ciotola-semi", 3, yogurt: 200, cereal: 30, fruit: 120, crunch: 15},
    {"breakfast", "ciotola-proteica", 3, yogurt: 200, crispies: 25, cereal: 30, fruit: 120},
    {"breakfast", "ciotola-avena", 6, yogurt: 200, oats: 45, fruit: 120, crunch: 12},
    {"breakfast", "porridge", 10, oats: 50, drink: 230, fruit: 120, crunch: 12},
    {"breakfast", "porridge-cacao", 10, oats: 50, drink: 230, fruit: 120, cocoa: 5},
    {"breakfast", "porridge-crema", 10, oats: 50, drink: 230, fruit: 110, cream: 15},
    {"breakfast", "porridge-proteico", 10, oats: 45, drink: 250, powder: 20, fruit: 120},
    {"breakfast", "tazza", 2, drink: 230, cereal: 60, fruit: 130},
    {"breakfast", "pane-confettura", 4, toast: 75, cream: 20, jam: 25, drink: 200},
    {"breakfast", "pane-frutta", 5, toast: 80, fruit_cream: 22, fruit: 120},
    {"breakfast", "avena-banana", 4, banana_pulp: 110, drink: 200, oats: 45},
    {"breakfast", "pane-croccante", 4, bread: 80, spread: 60, crunch: 15},
    {"breakfast", "frullato", 10, drink: 250, oats: 40, fruit: 130, cream: 15},
    {"breakfast", "frullato-proteico", 10, drink: 280, oats: 35, fruit: 130, powder: 25},
    {"breakfast", "gallette", 4, cakes: 30, cream: 20, jam: 20, yogurt: 125},
    {"breakfast", "pane-salato", 5, bread: 80, hummus: 60, tomato: 120},
    {"breakfast", "pane-avocado", 5, bread: 80, avocado: 65, tomato: 100},
    {"breakfast", "avocado-toast", 5, bread: 80, avocado: 65, banana_pulp: 100, drink: 200},
    {"breakfast", "mini-cake", 12, mini_cake: 75, drink: 200},
    {"snack", "frutta-secca", 1, fruit: 150, nuts: 20},
    {"snack", "purea", 1, puree: 100, nuts: 20},
    {"snack", "friselle", 5, frisella: 40, tomato: 100, hummus: 30},
    {"snack", "verdure-frutta-secca", 3, crudites: 120, salted: 20},
    {"snack", "yogurt-frutta", 3, yogurt: 150, fruit: 130},
    {"snack", "yogurt-croccante", 2, yogurt: 170, cereal: 25},
    {"snack", "intinto", 4, crackers: 25, spread: 55, crudites: 90},
    {"snack", "gallette-frutta", 4, cakes: 20, fruit_cream: 18, fruit: 110},
    {"snack", "legumi-cracker", 3, beans: 110, crackers: 20},
    {"snack", "fondente-frutta", 2, chocolate: 15, fruit: 140},
    {"snack", "banana-bicchiere", 2, banana_pulp: 110, drink: 180},
    {"snack", "frullato", 10, drink: 220, fruit: 120, powder: 25},
    {"snack", "barretta-frutta", 1, bar: 50, fruit: 130},
    {"snack", "tostati-frutta", 1, crunchy: 30, fruit: 130},
    {"snack", "energia", 1, nuts: 18, dried: 25},
    {"snack", "castagne", 2, chestnuts: 60, nuts: 12},
    {"snack", "castagne-da-cuocere", 45, raw_chestnuts: 80, nuts: 12},
    {"snack", "succo", 2, juice: 150, nuts: 18},
    {"snack", "pane-salato", 4, bread: 45, spread: 30, tomato: 80},
    {"snack", "biscotti", 1, cookies: 25, drink: 200},
    {"snack", "dessert", 1, dessert: 125, fruit: 110},
    {"snack", "gelato", 2, ice_cream: 90, fruit: 110},
    {"snack", "dolce-forno", 1, pastry: 50, fruit: 130},
    {"snack", "caramelle", 1, fruit: 150, candy: 10},
    {"snack", "caramelle-senza-zucchero", 1, fruit: 150, polyol_candy: 4},
    {"snack", "shake", 2, drink: 250, shake: 30}
  ]
  @per_pattern 10
  # The sweet of the day can wait: it counts the same after dinner.
  @after_dinner "Va bene anche come dolce dopo cena."
  @savoury_bread ~r/oliv|pomodor|cipoll|aglio|rosmarin|pizza|focacc|grattugiat|carasau|patate/iu
  @proteins ~w(yogurt drink cereal toast bread dessert bar)a

  @doc "Roles that can be a piece of a breakfast or a snack."
  def roles, do: for({_, {roles, _}} <- @pieces, role <- roles, uniq: true, do: role)

  def uses(role, food \\ nil) do
    for {slot, id, _, parts} <- @patterns,
        {key, amount} <- parts,
        role in elem(Map.fetch!(@pieces, key), 0),
        key != :corn_starch or is_nil(food) or corn_starch?(food),
        do: {"#{if slot == "snack", do: "spuntino", else: "colazione"}-#{id}", amount}
  end

  defp corn_starch?(food) do
    food["name"] =~ ~r/\bamido di mais\b/iu or
      (food["ingredients"] || "") =~ ~r/^amido di mais\b/iu
  end

  @most (for {_, _, _, parts} <- @patterns, {piece, grams} <- parts, reduce: %{} do
           acc ->
             {roles, _} = @pieces[piece]
             Enum.reduce(roles, acc, &Map.update(&2, &1, grams, fn g -> max(g, grams) end))
         end)

  @doc "The largest serving of a role in these dishes, nil when it is in none."
  def most(role), do: @most[role]

  @doc "Techniques of the older generator with the same products as these."
  def replaces, do: ~w(yogurt porridge pane-frutta tartine gallette crema-legumi frutta-crema)

  @defaults %{
    ratings: %{},
    stock: %{},
    likes: MapSet.new(),
    avoid_ids: MapSet.new(),
    familiar: MapSet.new(),
    stores: %{},
    use_soon: %{},
    expiries: %{},
    first_day: 0,
    prices: %{},
    remaining: nil,
    month: nil,
    seed: 0,
    must: []
  }

  @doc """
  The dishes to choose from for the request of `Dispensa.Menu.plan/3`, by ID. The
  products of `opts.must` come before any other.
  """
  def candidates(foods, opts), do: complete(%{}, foods, opts)

  # Reuse the same ranked pools once for all four occasions.
  def complete(mains, foods, opts) do
    opts = Map.merge(@defaults, Map.reject(Map.new(opts), fn {_, v} -> is_nil(v) end))
    requested = opts[:requested] || [{0, "breakfast"}, {0, "snack"}]
    slots = for {_, slot} <- requested, slot in ~w(breakfast snack), uniq: true, do: slot

    finish =
      map_size(mains) > 0 and Enum.any?(requested, fn {_, slot} -> slot in ~w(lunch dinner) end) and
        (opts.must == [] or Dispensa.Desserts.requested?(foods, opts.must))

    if slots == [] and not finish do
      mains
    else
      for_slots(slots, foods, requested, opts, mains, finish)
    end
  end

  defp for_slots(slots, foods, requested, opts, mains, finish) do
    first = requested |> Enum.map(&elem(&1, 0)) |> Enum.min(fn -> 0 end) |> max(opts.first_day)

    # What will have expired by then is not at home any more.
    opts = %{
      opts
      | month: opts.month || Date.utc_today().month,
        first_day: first,
        stock: Stock.on_day(opts.stock, first, opts)
    }

    patterns = Enum.filter(@patterns, &(elem(&1, 0) in slots))
    sweets = if finish, do: Dispensa.Desserts.pieces(), else: []
    needed = for {_, _, _, parts} <- patterns, {piece, _} <- parts, do: piece
    pools = pools(foods, opts, Map.take(@pieces, sweets ++ needed))
    mains = if finish, do: Dispensa.Desserts.expand(mains, pools, opts), else: mains

    for {slot, id, total, parts} <- patterns,
        id != "pane-croccante" or opts[:breakfast] != "dolce",
        recipe <- dishes(slot, id, total, parts, pools, opts.seed),
        into: mains,
        do: {recipe["id"], recipe}
  end

  @role_set MapSet.new(for {_, {roles, _}} <- @pieces, role <- roles, do: role)

  # --------------------------------------------------------------- products

  defp pools(foods, opts, pieces) do
    wanted = for {_, {roles, _}} <- pieces, role <- roles, into: MapSet.new(), do: role
    preferred = opts.stores["preferred"] || []
    strict = opts.stores["strict"] == true
    {base_foods, {base_entries, base_by_id}} = base_pool()

    by_role =
      if foods === base_foods do
        Enum.reduce(base_entries, %{}, fn {id, info, role, word, tags}, acc ->
          food = Map.fetch!(foods, id)

          if role in wanted and allowed?(id, food, preferred, strict, opts) do
            shop = Menu.shop(food, preferred)
            put_option(acc, role, id, food, info, word, tags, shop, opts)
          else
            acc
          end
        end)
      else
        Enum.reduce(foods, %{}, fn {id, food}, acc ->
          entries =
            if Dispensa.Catalog.same_label?(food, base_foods[id]),
              do: Map.get(base_by_id, id, []),
              else: entries(id, food, Bands.info(food))

          if entries != [] and allowed?(id, food, preferred, strict, opts) do
            shop = Menu.shop(food, preferred)

            for {info, role, word, tags} <- entries, role in wanted, reduce: acc do
              acc -> put_option(acc, role, id, food, info, word, tags, shop, opts)
            end
          else
            acc
          end
        end)
      end

    Map.new(pieces, fn {piece, {roles, count}} ->
      options =
        roles |> Enum.flat_map(&(by_role[&1] || [])) |> Equivalents.order(foods, opts, :direct)

      choices =
        case piece do
          :corn_starch ->
            Enum.filter(options, &corn_starch?(&1.food))

          :banana_pulp ->
            Enum.filter(options, &(&1.word == "banana"))

          :soluble_tea ->
            Enum.filter(options, &(&1.word == "infuso solubile"))

          :drink_concentrate ->
            Enum.filter(options, &(&1.word == "concentrato per bibita"))

          :candy ->
            Enum.reject(options, &(&1.word == "caramelle senza zucchero"))

          :polyol_candy ->
            Enum.filter(options, &(&1.word == "caramelle senza zucchero"))

          :sweet_cocoa ->
            Enum.filter(options, &(&1.word in ["cacao solubile", "orzo solubile al cacao"]))

          :soluble ->
            Enum.reject(
              options,
              &(&1.word in [
                  "infuso solubile",
                  "concentrato per bibita",
                  "cacao solubile",
                  "orzo solubile al cacao"
                ])
            )

          :baking_flour ->
            Enum.filter(options, fn o ->
              name = String.downcase(o.food["name"])

              name =~ ~r/farina/ and name =~ ~r/grano tenero|frumento|tipo .?0|farina 0/ and
                not (name =~ ~r/preparat|pizza|mix|lievit|semol|pane/) and
                (o.food["ingredients"] || "") =~ ~r/frumento|grano tenero/iu
            end)

          # Sold among the seeds there are also crackers and snacks with some of them.
          :crunch ->
            Enum.filter(
              options,
              &(&1.role != :seeds or &1.word =~ ~r/^semi (?:di (?!sesamo)|misti)/u)
            )

          # Bread with jam or fruit is the plain one.
          :toast ->
            Enum.reject(options, &(&1.role == :bread and &1.food["name"] =~ @savoury_bread))

          _ ->
            options
        end

      {piece, few(choices, piece, count)}
    end)
  end

  defp put_option(acc, role, id, food, info, word, tags, shop, opts) do
    rank = rank(id, food, info, shop, opts)
    variant = Equivalents.variant(role, word, food)

    option = %{
      id: id,
      priority: Tuple.to_list(rank) |> Enum.take(6),
      variant: {variant, tags},
      food: food,
      role: role,
      word: Equivalents.hummus_label(variant, word),
      tags: tags,
      asked: Enum.any?(opts.must, &(id in &1)),
      rank: rank
    }

    Map.update(acc, role, [option], &[option | &1])
  end

  defp allowed?(id, food, preferred, strict, opts) do
    opts.ratings[id] != 1 and id not in opts.avoid_ids and
      (not strict or (opts.stock[id] || 0) > 0 or
         not match?({:out, _}, Menu.shop(food, preferred)))
  end

  defp base_pool do
    Dispensa.Kitchen.catalog_index({__MODULE__, :base_pool}, fn foods ->
      index = Bands.index(foods)

      Enum.reduce(foods, {[], %{}}, fn {id, food}, {entries, by_id} ->
        case entries(id, food, Map.fetch!(index, id)) do
          [] ->
            {entries, by_id}

          role_entries ->
            flat = Enum.map(role_entries, fn {i, r, w, t} -> {id, i, r, w, t} end) ++ entries
            {flat, Map.put(by_id, id, role_entries)}
        end
      end)
    end)
  end

  defp entries(id, food, info) do
    if info.eligible and Planner.suggestible_food?(id, food) do
      for {role, label} <- info.roles, role in @role_set do
        {info, role, word(role, label), tags(role, "#{label} #{food["name"]}")}
      end
    else
      []
    end
  end

  # At home first, above all what will not wait. Then votes, shops, season, fresh
  # fruit before the one in a tin, and what is known to cost less, when there is a budget. The rest in turns.
  defp rank(id, food, info, shop, opts) do
    vote = opts.ratings[id] || if(id in opts.likes, do: 4, else: 3)
    home = (opts.stock[id] || 0) > 0
    day = opts.expiries[id]
    soon = is_map_key(opts.use_soon, id) or (is_integer(day) and (day - opts.first_day) in 0..6)

    {not home, not (home and soon), -vote, match?({:out, _}, shop), tier(food, info, opts.month),
     Costs.rank(food, opts), id not in opts.familiar, :erlang.phash2({opts.seed, id})}
  end

  defp tier(food, info, month) do
    cond do
      not Season.in_season?(food, info, month) -> 2
      info.role in [:fruit, :fresh_fruit] and Season.preserved?(food) -> 1
      true -> 0
    end
  end

  # One product for each word: two brands of oat flakes are the same breakfast.
  # A cocoa muesli and a plain one are not: only the second goes with a mango.
  defp few(options, piece, count) do
    # Equivalents.order already sorted by rank. Preserve that order in both groups.
    {asked, other} = Enum.split_with(options, & &1.asked)

    distinct =
      (asked ++ other)
      |> Enum.uniq_by(fn
        %{role: :hummus} = o -> o.variant
        o -> {kind(piece, o.word), o.tags}
      end)

    kept = Enum.take(distinct, count)

    also =
      cond do
        # Bananas go with almost everything and are always in season.
        piece == :fruit -> Enum.filter(distinct, &(&1.word == "banana"))
        # The plain one goes with any flavour.
        true -> List.wrap(Enum.find(distinct, &(&1.tags == [])))
      end

    # Some plans ask for a lot of protein: one of the choices always helps.
    strong = if piece in @proteins, do: List.wrap(Enum.min_by(options, &protein/1, fn -> nil end))
    Enum.uniq(kept ++ also ++ (strong || []))
  end

  defp kind(:nuts, word), do: word |> String.split() |> hd()
  defp kind(_, word), do: word

  defp protein(%{food: f, rank: rank}) do
    {elem(rank, 3), -(f["protein"] || 0) / max(f["kcal"] || 1, 1), rank}
  end

  # ----------------------------------------------------------------- dishes

  defp dishes(slot, id, total, parts, pools, seed) do
    parts
    |> Enum.reduce([[]], fn {piece, grams}, combos ->
      for chosen <- combos,
          option <- pools[piece],
          Enum.all?(chosen, fn {_, other, _} ->
            other.food["id"] != option.food["id"] and match(other, option) > -2
          end),
          do: chosen ++ [{piece, option, grams}]
    end)
    |> Enum.map(fn chosen -> {fit(chosen), chosen} end)
    |> Enum.sort_by(fn {fit, chosen} ->
      ids = for {_, o, _} <- chosen, do: o.food["id"]
      home = Enum.count(chosen, fn {_, o, _} -> not elem(o.rank, 0) end)
      asked = Enum.count(chosen, fn {_, o, _} -> o.asked end)
      {-fit - home - 20 * asked, order(seed, ids)}
    end)
    |> Enum.take(@per_pattern)
    |> Enum.map(fn {fit, chosen} -> recipe(slot, id, total, chosen, fit) end)
  end

  defp order(seed, ids), do: :erlang.phash2({seed, ids})

  defp recipe(slot, pattern, total, chosen, fit) do
    p = Map.new(chosen, fn {piece, option, _} -> {piece, option.word} end)
    ids = for {_, o, _} <- chosen, do: o.food["id"]
    digest = :crypto.hash(:sha256, Enum.join([slot, pattern | Enum.sort(ids)], "|"))
    {name, steps} = write(pattern, p)

    %{
      "id" => "pezzi-" <> (digest |> binary_part(0, 12) |> Base.url_encode64(padding: false)),
      "template" => "#{if slot == "snack", do: "spuntino", else: "colazione"}-#{pattern}",
      "name" => capitalize(name),
      "slots" => [slot],
      "mode" =>
        if(
          pattern in [
            "crema-vaniglia",
            "crema-cacao",
            "tortino-cacao",
            "pane-lievitato",
            "pane-pasta-madre",
            "castagne-da-cuocere"
          ] or String.starts_with?(pattern, "frullato"),
          do: "cook",
          else: if(total > 5, do: "express", else: "instant")
        ),
      "minutes" =>
        case pattern do
          pattern when pattern in ["crema-vaniglia", "crema-cacao"] -> 9
          "tortino-cacao" -> 8
          "castagne-da-cuocere" -> 12
          pattern when pattern in ["pane-lievitato", "pane-pasta-madre"] -> 18
          "frullato" <> _ -> total
          _ -> min(total, 5)
        end,
      "total" => total,
      "items" => Map.new(chosen, &serving/1),
      "steps" =>
        Dispensa.Packs.preparation_steps(
          Enum.reject(steps, &is_nil/1),
          Enum.map(chosen, fn {_, o, _} -> o.food end)
        ),
      "fit" => fit
    }
    |> whole(chosen)
  end

  # Bars are eaten as they are sold.
  defp serving({:bread, %{food: %{"id" => "off-80417927"}}, grams}),
    do: {"off-80417927", if(grams > 50, do: 66, else: 33)}

  defp serving({piece, %{food: %{"whole_pieces" => true} = f}, grams})
       when piece in [:bar, :pastry, :candy, :ice_cream] do
    size = Dispensa.Packs.piece(f)
    {f["id"], round(max(1, round(grams / size)) * size)}
  end

  defp serving({:bar, %{food: %{"pack" => pack} = food}, _}) when is_number(pack) and pack <= 80,
    do: {food["id"], trunc(pack)}

  defp serving({_, %{food: food}, grams}), do: {food["id"], grams}

  defp whole(recipe, chosen) do
    case for {piece, o, _} <- chosen,
             piece in [:bar, :mini_cake] or o.food["whole_pieces"] == true or
               o.food["id"] == "off-80417927",
             do: o.food["id"] do
      [] -> recipe
      ids -> Map.put(recipe, "whole", ids)
    end
  end

  # ----------------------------------------------------------------- flavour

  @flavours [
    cacao: ~r/cacao|cioccolat|fondente|brownie/iu,
    caffe: ~r/caff[eè]/iu,
    limone: ~r/limone/iu,
    agrumi: ~r/aranc|mandarin|clementin|pompelm/iu,
    bosco: ~r/mirtill|lampon|fragol|\bmor[ae]\b|bosco|ribes|ciliegi|frutti rossi/iu,
    banana: ~r/banana/iu,
    mela: ~r/\bmel[ae]\b/iu,
    pera: ~r/\bper[ae]\b/iu,
    uva: ~r/\buva\b|uvetta/iu,
    pesca: ~r/\bpesc[ah]|albicocc/iu,
    prugna: ~r/prugn/iu,
    kiwi: ~r/kiwi/iu,
    ananas: ~r/ananas/iu,
    mango: ~r/mango/iu,
    melagrana: ~r/melagran/iu,
    fichi: ~r/\bfic(?:o|hi)\b/iu,
    anguria: ~r/anguria/iu,
    melone: ~r/melone/iu,
    cachi: ~r/\b(cachi|kaki)\b/iu,
    datteri: ~r/datter/iu,
    cocco: ~r/cocco/iu,
    vaniglia: ~r/vaniglia/iu,
    caramello: ~r/caramello/iu,
    arachidi: ~r/arachid/iu,
    noci: ~r/\bnoci\b/iu,
    mandorle: ~r/mandorl/iu,
    nocciole: ~r/nocciol/iu,
    pistacchi: ~r/pistacch/iu
  ]

  @together %{
    {:arachidi, :banana} => 3,
    {:arachidi, :bosco} => 2,
    {:arachidi, :mela} => 2,
    {:arachidi, :uva} => 1,
    {:arachidi, :cacao} => 2,
    {:banana, :cacao} => 2,
    {:bosco, :cacao} => 2,
    {:cacao, :pera} => 3,
    {:cacao, :nocciole} => 3,
    {:agrumi, :cacao} => 2,
    {:cacao, :mandorle} => 1,
    {:cacao, :cocco} => 2,
    {:cacao, :caffe} => 2,
    {:caffe, :nocciole} => 2,
    {:banana, :caffe} => 1,
    {:mela, :noci} => 3,
    {:noci, :pera} => 3,
    {:fichi, :noci} => 3,
    {:fichi, :mandorle} => 2,
    {:cacao, :melagrana} => 1,
    {:melagrana, :pistacchi} => 2,
    {:noci, :uva} => 2,
    {:banana, :noci} => 1,
    {:cachi, :noci} => 2,
    {:datteri, :noci} => 3,
    {:datteri, :mandorle} => 2,
    {:noci, :prugna} => 2,
    {:bosco, :mandorle} => 2,
    {:mandorle, :mela} => 2,
    {:mandorle, :pera} => 1,
    {:mandorle, :pesca} => 3,
    {:agrumi, :mandorle} => 2,
    {:nocciole, :pera} => 3,
    {:mela, :nocciole} => 1,
    {:banana, :nocciole} => 2,
    {:bosco, :pistacchi} => 2,
    {:agrumi, :pistacchi} => 1,
    {:ananas, :cocco} => 3,
    {:cocco, :mango} => 3,
    {:banana, :cocco} => 2,
    {:bosco, :vaniglia} => 2,
    {:pesca, :vaniglia} => 2,
    {:mela, :vaniglia} => 1,
    {:bosco, :limone} => 3,
    {:limone, :mela} => 1,
    {:banana, :bosco} => 1,
    {:banana, :mango} => 1,
    {:banana, :kiwi} => 1,
    {:cachi, :vaniglia} => 1
  }

  # Never in the same dish.
  @apart %{
    cacao: ~w(limone uva kiwi ananas mango pesca melone cachi)a,
    caffe: ~w(limone agrumi bosco mela uva pesca kiwi ananas mango melone cachi prugna)a,
    arachidi: ~w(limone agrumi pesca kiwi ananas mango melone cachi prugna)a,
    nocciole: ~w(limone kiwi ananas mango melone cachi)a,
    noci: ~w(limone kiwi ananas mango melone)a,
    limone: ~w(cachi caramello cocco banana)a,
    anguria:
      ~w(cacao caffe arachidi nocciole noci mandorle limone caramello vaniglia pistacchi datteri)a,
    melagrana: ~w(caffe arachidi caramello)a,
    fichi: ~w(limone agrumi)a,
    melone: ~w(cocco caramello vaniglia pistacchi)a,
    caramello: ~w(agrumi kiwi ananas uva)a,
    pesca: ~w(bosco agrumi kiwi)a
  }

  # Oat and soy drinks have no flavour of their own; a cocoa one does.
  defp tags(role, _)
       when role in [:coffee, :infusion, :water, :beverage, :fruit_juice, :chips],
       do: []

  defp tags(:drink, text), do: if(text =~ ~r/cocco/iu, do: [:cocco], else: [])
  defp tags(role, _) when role in ~w(oats bread cakes crackers hummus)a, do: []
  defp tags(_, text), do: for({tag, words} <- @flavours, Regex.match?(words, text), do: tag)

  defp match(a, b) do
    pairs = for x <- a.tags, y <- b.tags, x != y, do: if(x < y, do: {x, y}, else: {y, x})

    if Enum.any?(pairs, fn {x, y} -> y in (@apart[x] || []) or x in (@apart[y] || []) end),
      do: -3,
      else: pairs |> Enum.map(&Map.get(@together, &1, 0)) |> Enum.max(fn -> 0 end)
  end

  defp fit(chosen) do
    options = for {_, o, _} <- chosen, do: o

    sum =
      for {a, i} <- Enum.with_index(options), b <- Enum.drop(options, i + 1), reduce: 0 do
        sum -> sum + match(a, b)
      end

    # Two flavours make a dish, three or four make a confusion.
    min(sum, 4) - max(Enum.count(options, &(&1.tags != [])) - 2, 0)
  end

  # ------------------------------------------------------------------- words

  # The label of a product as a person would say it.
  defp word(role, label) when role in ~w(yogurt coffee_yogurt)a do
    label
    |> String.replace("soia fermentata bianca", "yogurt bianco")
    |> String.replace(~r/^(soia fermentata|yogurt di soia)/u, "yogurt")
  end

  defp word(:drink, label), do: "bevanda di #{label}"
  defp word(:cereal, "corn flakes"), do: "corn flakes"
  defp word(:cereal, "fiocchi " <> _ = label), do: label

  defp word(:cereal, label) do
    kind = label |> String.split() |> hd()
    if label =~ ~r/cacao|cioccolat/iu, do: "#{kind} al cacao", else: kind
  end

  defp word(:cakes, label), do: label |> String.split() |> Enum.take(3) |> Enum.join(" ")
  defp word(:hummus, "hummus piccante"), do: "hummus piccante"

  defp word(:hummus, label),
    do: if(label =~ "barbabietola", do: "hummus di barbabietola", else: "hummus")

  defp word(:nut_spread, "crema di mandorle e mango"), do: "crema di mandorle al mango"
  defp word(:nut_spread, label), do: String.replace(label, ~r/ (bianca|scura|salata)$/u, "")

  defp word(role, label) when role in ~w(roasted_broad_beans roasted_soy)a,
    do: label |> String.split(~r/ (al|e) /u) |> hd()

  defp word(role, label) when role in ~w(jam compote)a,
    do: String.replace(label, ~r/ (extra|spalmabile)\b/u, "")

  defp word(:bread, "focaccelle"), do: "focaccelle"

  defp word(role, label) when role in ~w(bread sweet_bread)a do
    cond do
      label =~ "ai semi" or label =~ "di semi" -> "pane ai semi"
      label =~ "integrale" -> "pane integrale"
      label =~ "proteico" -> "pane proteico"
      true -> "pane"
    end
  end

  defp word(:fruit, label), do: String.replace_suffix(label, " freschi", "")
  defp word(_, label), do: label

  defp write("porridge-dolcificante", p) do
    {"Porridge alla frutta con #{p.sweetener_blend}",
     [
       "Cuoci i fiocchi di avena nella #{p.drink} a fuoco dolce, mescolando.",
       "Sciogli la dose del dolcificante, seguendo la proporzione indicata sulla confezione. Prepara la frutta, uniscila al porridge e completa con la frutta a guscio."
     ]}
  end

  defp write("porridge-zucchero", p) do
    {"Porridge alla frutta con #{p.sugar}",
     [
       "Cuoci i fiocchi di avena nella #{p.drink} a fuoco dolce, mescolando.",
       "Sciogli la dose di #{p.sugar} nella crema calda. Prepara la frutta, uniscila al porridge e completa con la frutta a guscio."
     ]}
  end

  defp write(pattern, p) when pattern in ["pane-lievitato", "pane-pasta-madre"] do
    leavening =
      if pattern == "pane-lievitato",
        do:
          "Sciogli il lievito secco attivo e lo zucchero in poca acqua tiepida. Unisci la farina.",
        else:
          "Mescola la pasta madre con lievito secco e la farina, poi aggiungi lo zucchero e l’acqua tiepida."

    {"Focaccina lievitata con #{p.hummus} e pomodoro",
     [
       leavening <>
         " Usa complessivamente circa 45 ml d’acqua per 75 g di farina. Impasta con metà dell’olio fino a ottenere una pasta liscia.",
       "Copri e lascia lievitare al tiepido fino al raddoppio. Stendi una focaccina sottile, spennellala con il resto dell’olio e cuocila su entrambi i lati in una padella calda fino a completa cottura.",
       "Lava e affetta il pomodoro. Apri la focaccina, spalma l’hummus e completa con il pomodoro."
     ]}
  end

  defp write("tortino-cacao", p) do
    {"Tortino morbido alla banana e cacao con eritritolo",
     [
       "Preriscalda il forno a 180 °C. Sbuccia una banana matura, pesa la polpa e schiacciala con una forchetta.",
       "Stempera l’eritritolo nella #{p.drink}. Mescola con la banana, la farina e il cacao setacciati fino a ottenere una pastella densa.",
       "Versa in uno stampino basso di silicone. Cuoci per circa 20 minuti, finché il centro è cotto e lo stecchino esce senza impasto crudo. Lascia intiepidire."
     ]}
  end

  defp write(pattern, p) when pattern in ["crema-vaniglia", "crema-cacao"] do
    {flavour, extra} =
      if pattern == "crema-cacao",
        do: {"al cacao", "il cacao setacciato"},
        else: {"alla vaniglia", p.vanilla}

    {"Crema tiepida #{flavour}",
     [
       "Mescola in un pentolino l’amido di mais, lo zucchero e #{extra}. Stempera con poca #{p.drink} fredda e incorpora il resto a filo, mescolando con una frusta.",
       "Scalda a fuoco dolce continuando a mescolare. Dal primo bollore cuoci ancora un minuto, finché la crema si addensa. Versala in una coppetta e lasciala intiepidire."
     ]}
  end

  defp write("porridge-vaniglia", p) do
    {"Porridge alla vaniglia e banana",
     [
       "Mescola i fiocchi di avena con la #{p.drink} e la dose di #{p.vanilla}. Porta a leggero bollore e cuoci mescolando finché i fiocchi sono morbidi.",
       "Sbuccia la banana e pesa la polpa. Schiacciane metà nel porridge e servi con il resto a rondelle."
     ]}
  end

  defp write("porridge-cannella", p) do
    {"Porridge alla banana e cannella",
     [
       "Scalda i fiocchi di avena nella #{p.drink} mescolando fino a cottura.",
       "Pesa la banana sbucciata, tagliala a rondelle e aggiungila con la cannella."
     ]}
  end

  defp write("dolce-cotto", p),
    do:
      {"Dolce di mele al forno con #{p.drink}",
       [
         "Calcola la porzione prima della cottura. Preriscalda il forno e cuoci completamente il dolce secondo la confezione.",
         "Lascialo intiepidire e servi la tua porzione con la bevanda."
       ]}

  defp write("mais-scoppiato", _),
    do:
      {"Popcorn in pentola",
       [
         "Pesa il mais in chicchi. Scalda l’olio in pentola, distribuisci i chicchi in uno strato e copri per la cottura.",
         "Scuoti a tratti a fuoco medio e spegni quando gli scoppi si diradano. Scarta i chicchi rimasti interi."
       ]}

  defp write("tazza-calda", p),
    do:
      {"Cioccolata calda con #{p.cookies}",
       [
         "Stempera il preparato in #{p.drink} e cuoci mescolando come da confezione. Accompagna con i biscotti."
       ]}

  defp write("granella", p),
    do:
      {"#{p.yogurt} con cereali e granella",
       [
         "Versa lo yogurt in una ciotola, aggiungi i cereali e cospargi con la granella. Sminuzzala prima se è in pezzi grandi."
       ]}

  defp write("frutta-cotta", %{stewed: fruit} = p)
       when fruit in ["mango", "ciliegie", "mirtilli"],
       do:
         {"Porridge con #{fruit}",
          [
            "Cuoci la frutta in un pentolino con poca acqua. Porta a pieno bollore per almeno due minuti o più a lungo se indicato sulla confezione.",
            "Fai sobbollire l’avena in #{p.drink} fino a ottenere una crema. Aggiungi la frutta cotta."
          ]}

  defp write("frutta-cotta", p),
    do:
      {"Porridge con frutti di bosco cotti",
       [
         "Cuoci i frutti di bosco in un pentolino con poca acqua. Porta a pieno bollore per almeno due minuti o più a lungo se indicato sulla confezione.",
         "Fai sobbollire l’avena in #{p.drink} fino a ottenere una crema. Aggiungi la frutta cotta."
       ]}

  defp write("tazzina", %{coffee: coffee} = p) when coffee in ["orzo", "cicoria"],
    do:
      {"#{String.capitalize(coffee)} e #{p.toast} con #{p.jam}",
       [
         "Prepara la bevanda di #{coffee} filtrata con la moka o la tecnica indicata sulla confezione e misura la bevanda pronta. Spalma la confettura sul pane e servi con #{p.nuts}."
       ]}

  defp write("tazzina", p),
    do:
      {"Caffè e #{p.toast} con #{p.jam}",
       [
         "Prepara il caffè come da confezione e misura la bevanda pronta. Spalma la confettura sul pane e servi con #{p.nuts}."
       ]}

  defp write("infuso", p),
    do:
      {"Infuso e #{p.cookies}",
       [
         "Lascia in infusione in acqua calda per il tempo indicato. Misura la bevanda filtrata e servi con #{p.cookies} e #{p.nuts}."
       ]}

  defp write("infuso-solubile", p),
    do:
      {"Infuso solubile e #{p.cookies}",
       [
         "Sciogli la dose di preparato in acqua secondo la diluizione indicata sulla confezione. Servi la bevanda con #{p.cookies} e #{p.nuts}."
       ]}

  defp write("bibita-diluita", p),
    do:
      {"Bibita da diluire e #{p.crackers}",
       [
         "Misura la dose del concentrato e aggiungi acqua fresca, naturale o gassata secondo l’etichetta, rispettando la diluizione indicata. Servi con #{p.crackers} e #{p.nuts}."
       ]}

  defp write("cacao-solubile", p),
    do:
      {"Tazza di #{p.sweet_cocoa} con #{p.cookies}",
       [
         "Sciogli il preparato al cacao nella #{p.drink} calda secondo la confezione. Accompagna con i biscotti."
       ]}

  defp write("solubile", p),
    do:
      {"Tazza calda con #{p.cookies}",
       ["Sciogli la polvere in #{p.drink} calda secondo etichetta e accompagna con i biscotti."]}

  defp write("fiocchi", p),
    do:
      {"Porridge ai cereali con #{p.crunch}",
       [
         "Fai sobbollire i fiocchi in #{p.drink}, mescolando fino a completa cottura come da confezione. Guarnisci con #{p.crunch}."
       ]}

  defp write("crusca", p),
    do:
      {"Avena e crusca con #{p.fruit}",
       [
         "Cuoci fiocchi e crusca in #{p.drink} fino a ottenere una crema.",
         PantryInstructions.fruit(p.fruit),
         "Aggiungi la frutta alla crema."
       ]}

  defp write("sciroppo", p),
    do:
      {"Porridge dolce con #{p.crunch}",
       [
         "Cuoci i fiocchi in #{p.drink}, mescolando fino ad addensare. Dolcifica con #{p.syrup} e aggiungi #{p.crunch}."
       ]}

  defp write("scaglie", p),
    do:
      {"#{p.yogurt} con #{p.cereal} e cioccolato",
       ["Riunisci yogurt e cereali nella ciotola, poi aggiungi il cioccolato in scaglie."]}

  defp write("spremuta", p),
    do:
      {"#{p.toast} con #{p.cream} e succo",
       ["Spalma la crema su #{p.toast}. Versa #{p.juice} in un bicchiere a parte."]}

  defp write("farina-dolce", p),
    do:
      {"Porridge cremoso con #{p.fruit}",
       [
         "Stempera la farina in #{p.drink}, aggiungi i fiocchi di cereali e cuoci mescolando per il tempo previsto sulla confezione, finché si addensa.",
         PantryInstructions.fruit(p.fruit),
         "Completa con la frutta."
       ]}

  defp write("pancake", p),
    do:
      {"Pancake con #{p.jam}",
       [
         "Mescola il preparato con #{p.drink}, correggendo con acqua se necessario. Cuoci piccole porzioni su entrambi i lati in una padella antiaderente fino a cottura completa. Spalma la confettura."
       ]}

  defp write("yogurt-mix", p),
    do:
      {"#{p.yogurt} con #{p.trail}",
       ["Versa lo yogurt in una ciotola, spezzetta il mix e aggiungilo solo prima di servire."]}

  defp write("acqua", p),
    do:
      {"#{p.trail} e acqua",
       ["Servi #{p.trail} con un bicchiere d’acqua. Pesa solo la parte edibile."]}

  defp write("bibita", p),
    do:
      {"#{p.crackers} e bibita",
       ["Disponi #{p.crackers} su un piattino e versa la bibita in un bicchiere piccolo."]}

  defp write("frutta-croccante", p),
    do:
      {"#{p.yogurt} con #{p.topping}",
       ["Versa lo yogurt, unisci #{p.cereal} e completa con la frutta liofilizzata."]}

  defp write("gallette-fondenti", p),
    do:
      {"Gallette al cioccolato con #{p.drink}",
       ["Servi le gallette con la bevanda in un bicchiere."]}

  defp write("ciotola", p) do
    {"#{p.yogurt} con #{p.cereal} e #{p.fruit}",
     [
       PantryInstructions.fruit(p.fruit),
       "Versa lo yogurt in una ciotola e unisci la frutta.",
       "Aggiungi i cereali all’ultimo momento, così restano croccanti."
     ]}
  end

  defp write("ciotola-proteica", p) do
    {"#{p.yogurt} con #{p.cereal}, soia croccante e #{p.fruit}",
     [
       PantryInstructions.fruit(p.fruit),
       "Versa lo yogurt in una ciotola e unisci la frutta.",
       "Aggiungi i cereali e i crispies di soia all’ultimo momento, così restano croccanti."
     ]}
  end

  defp write("ciotola-semi", p) do
    {"#{p.yogurt} con #{p.cereal}, #{p.fruit} e #{p.crunch}",
     [
       "Versa lo yogurt in una ciotola e aggiungi #{p.cereal}.",
       PantryInstructions.fruit(p.fruit),
       "Completa con la frutta e con #{p.crunch}."
     ]}
  end

  defp write("ciotola-avena", p) do
    {"#{p.yogurt} con avena, #{p.fruit} e #{p.crunch}",
     [
       "Mescola lo yogurt con i fiocchi di avena e lascia riposare 5 minuti: si ammorbidiscono da soli.",
       PantryInstructions.fruit(p.fruit),
       "Completa con la frutta e con #{p.crunch}."
     ]}
  end

  defp write("porridge-cacao", p) do
    {"porridge al cacao con #{p.fruit}",
     [
       "Sciogli il cacao nella #{p.drink} e aggiungi i fiocchi di avena.",
       "Cuoci a fuoco basso per circa 5 minuti, mescolando finché il porridge si addensa.",
       PantryInstructions.fruit(p.fruit),
       "Versa in una ciotola e aggiungi la frutta."
     ]}
  end

  defp write("porridge-proteico", p) do
    {"porridge proteico con #{p.fruit}",
     [
       "Scalda i fiocchi con la #{p.drink} in un pentolino, mescolando, per circa 5 minuti finché la crema si addensa.",
       "Togli dal fuoco, aspetta un minuto e incorpora le #{p.powder} poco alla volta.",
       PantryInstructions.fruit(p.fruit),
       "Versa nella ciotola e completa con la frutta."
     ]}
  end

  defp write("porridge" <> _, p) do
    touch = p[:crunch] || p[:cream]

    {"porridge con #{p.fruit} e #{touch}",
     [
       "Scalda i fiocchi con la #{p.drink} in un pentolino, mescolando, per circa 5 minuti finché la crema si addensa.",
       PantryInstructions.fruit(p.fruit),
       if(p[:crunch],
         do: "Versa nella ciotola e completa con la frutta e con #{touch}.",
         else: "Versa nella ciotola e completa con la frutta e un cucchiaio di #{touch}."
       )
     ]}
  end

  defp write("tazza", p) do
    {"#{p.cereal} con #{p.drink} e #{p.fruit}",
     [
       PantryInstructions.fruit(p.fruit),
       "Versa la #{p.drink} in una tazza, fredda o tiepida.",
       "Unisci i cereali e la frutta e mangia subito, prima che si ammorbidiscano."
     ]}
  end

  defp write("pane-confettura", p) do
    {"#{p.toast} con #{p.cream} e #{p.jam}",
     [
       toast(p.toast),
       "Spalma la #{p.cream} e completa con la #{p.jam}.",
       "Accompagna con un bicchiere di #{p.drink}."
     ]}
  end

  defp write("pane-frutta", p) do
    {"#{p.toast} con #{p.fruit_cream} e #{p.fruit}",
     [
       toast(p.toast),
       PantryInstructions.fruit(p.fruit),
       "Spalma la #{p.fruit_cream} e disponi sopra la frutta."
     ]}
  end

  defp write("avena-banana", p) do
    {"fiocchi di avena con banana e #{p.drink}",
     [
       "Usa fiocchi di avena adatti al consumo senza cottura. Versali in una ciotola con la #{p.drink}.",
       "Sbuccia la banana, tagliala a rondelle e aggiungila alla ciotola."
     ]}
  end

  defp write("banana-bicchiere", p) do
    {"banana e #{p.drink}",
     ["Versa la #{p.drink} nel bicchiere e accompagna con la banana sbucciata."]}
  end

  defp write("pane-croccante", p) do
    {"#{p.bread} con #{p.spread} e #{p.crunch}",
     ["Spalma #{the(p.spread)} sul pane.", "Completa con #{p.crunch} per una nota croccante."]}
  end

  defp write("frullato" <> _, p) do
    rest = [p[:oats] && "avena", p[:cream], p[:powder]] |> Enum.reject(&is_nil/1)

    {"frullato di #{p.fruit} con #{Enum.join(rest, " e ")}",
     [
       PantryInstructions.fruit(p.fruit),
       "Metti nel frullatore la #{p.drink} fredda, la frutta e il resto (#{Enum.join(rest, ", ")}).",
       "Frulla per un minuto fino a ottenere una crema liscia. Aggiungi un po’ d’acqua se è troppo densa."
     ]}
  end

  defp write("gallette", p) do
    {"#{p.cakes} con #{p.cream} e #{p.jam}",
     [
       "Spalma la #{p.cream} sulle gallette e completa con la #{p.jam}.",
       "Servi con lo #{p.yogurt} accanto."
     ]}
  end

  defp write("pane-avocado", p) do
    {"#{p.bread} con avocado e #{p.tomato}",
     [
       "Tosta il pane. Lava l’avocado e i pomodori.",
       "Apri l’avocado, togli il nocciolo e pesa la polpa. Schiacciala con una forchetta.",
       "Spalma la polpa sul pane e aggiungi i pomodori a fettine."
     ]}
  end

  defp write("avocado-toast", p) do
    {"avocado toast con banana",
     [
       "Tosta il pane.",
       "Apri l’avocado, togli il nocciolo e pesa la polpa. Schiacciala con una forchetta e qualche goccia di limone.",
       "Spalma la polpa sul pane e copri con la banana a fettine. Se ti piace, aggiungi un pizzico di cannella.",
       "Accompagna con un bicchiere di #{p.drink}."
     ]}
  end

  defp write("mini-cake", p),
    do:
      {"Mini cake con #{p.drink}",
       [
         "Togli i mini cake dalla confezione. Cuocili in padella a fuoco lento per 10 minuti, girandoli spesso come indicato sulla confezione.",
         "Servili con la #{p.drink}."
       ]}

  defp write("pane-salato", p) do
    {"#{p.bread} con #{p[:hummus] || p.spread} e #{p.tomato}",
     [
       "Tosta il pane, se vuoi.",
       "Lava e taglia i pomodori.",
       "Spalma #{the(p[:hummus] || p.spread)} e disponi sopra i pomodori."
     ]}
  end

  defp write("friselle", p) do
    {"friselle con #{p.hummus} e #{p.tomato}",
     [
       "Bagna brevemente le friselle e lasciale ammorbidire.",
       "Lava i pomodori e tagliali a dadini.",
       "Distribuisci #{the(p.hummus)} sulle friselle e completa con i pomodori."
     ]}
  end

  defp write("verdure-frutta-secca", p),
    do:
      {"#{p.crudites} e #{p.salted}", [prepare_raw(p.crudites), "Servi con #{p.salted} a parte."]}

  defp write("castagne-da-cuocere", p),
    do:
      {"Castagne lessate e #{p.nuts}",
       [
         "Elimina il guscio e pesa le castagne crude al netto della buccia e della pellicina. Lessa la polpa in acqua per 25–35 minuti, finché ben tenera.",
         "Scola le castagne e lasciale intiepidire. Servi con #{p.nuts}."
       ]}

  defp write("castagne", p),
    do: {"#{p.chestnuts} e #{p.nuts}", ["Servi le castagne già cotte con #{p.nuts}."]}

  defp write("succo", p),
    do:
      {"#{p.juice} e #{p.nuts}",
       ["Versa la bevanda (#{p.juice}) in un bicchiere e accompagna con #{p.nuts}."]}

  defp write("frutta-secca", p),
    do: {"#{p.fruit} e #{p.nuts}", [PantryInstructions.fruit(p.fruit), "Servi con #{p.nuts}."]}

  defp write("yogurt-frutta", p) do
    {"#{p.yogurt} con #{p.fruit}",
     [PantryInstructions.fruit(p.fruit), "Versa lo yogurt in una coppetta e unisci la frutta."]}
  end

  defp write("yogurt-croccante", p) do
    {"#{p.yogurt} con #{p.cereal}",
     ["Versa lo yogurt in una coppetta e aggiungi i cereali all’ultimo momento."]}
  end

  defp write("intinto", p) do
    {"#{p.crackers} con #{p.spread} e #{p.crudites}",
     [
       prepare_raw(p.crudites),
       "Servi #{the(p.spread)} in una ciotolina, da prendere con #{p.crackers} e #{p.crudites}."
     ]}
  end

  defp write("gallette-frutta", p) do
    {"#{p.cakes} con #{p.fruit_cream} e #{p.fruit}",
     [
       PantryInstructions.fruit(p.fruit),
       "Spalma la #{p.fruit_cream} sulle gallette e disponi sopra la frutta."
     ]}
  end

  defp write("legumi-cracker", p) do
    {"#{p.beans} e #{p.crackers}",
     ["Sgocciola #{the(p.beans)} e sciacquali.", "Servili con #{p.crackers}."]}
  end

  defp write("fondente-frutta", p) do
    {"#{p.fruit} e #{p.chocolate}",
     [PantryInstructions.fruit(p.fruit), "Servi con il #{p.chocolate} a pezzetti."]}
  end

  defp write("barretta-frutta", p),
    do: {"#{p.bar} e #{p.fruit}", [PantryInstructions.fruit(p.fruit), "Servi con la barretta."]}

  defp write("tostati-frutta", p),
    do:
      {"#{p.crunchy} e #{p.fruit}",
       [PantryInstructions.fruit(p.fruit), "Servi con #{p.crunchy}."]}

  defp write("energia", %{dried: "datteri"} = p),
    do:
      {"#{p.nuts} e datteri",
       ["Apri i datteri, elimina gli eventuali noccioli e pesa la polpa. Servi con #{p.nuts}."]}

  defp write("energia", %{dried: "prugne secche"} = p),
    do:
      {"#{p.nuts} e #{p.dried}",
       ["Elimina eventuali noccioli e pesa la polpa delle prugne. Servi con #{p.nuts}."]}

  defp write("energia", p),
    do: {"#{p.nuts} e #{p.dried}", ["Mescola #{p.nuts} e #{p.dried} in una ciotolina."]}

  defp write("purea", p),
    do: {"#{p.puree} con #{p.nuts}", ["Servi la purea di frutta con #{p.nuts} a parte."]}

  defp write("biscotti", p),
    do: {"#{p.cookies} e #{p.drink}", ["Servi i biscotti con un bicchiere di #{p.drink}."]}

  defp write("dessert", p) do
    {"#{p.dessert} con #{p.fruit}",
     [PantryInstructions.fruit(p.fruit), "Servi il dessert con la frutta.", @after_dinner]}
  end

  defp write("gelato", p) do
    {"#{p.ice_cream} con #{p.fruit}",
     [PantryInstructions.fruit(p.fruit), "Servi il #{p.ice_cream} con la frutta.", @after_dinner]}
  end

  defp write("dolce-tostato", %{stewed: fruit} = p)
       when fruit in ["mango", "ciliegie", "mirtilli"] do
    {"#{p.pastry} con crema di yogurt e #{fruit}",
     [
       "Porta la frutta a pieno bollore con poca acqua per almeno due minuti o più a lungo se richiesto in etichetta.",
       "Scalda il dolce da forno a pezzetti in una padella asciutta a fuoco basso. Lavora lo yogurt a crema e servi con il dolce e la frutta cotta."
     ]}
  end

  defp write("dolce-tostato", p) do
    {"#{p.pastry} con crema di yogurt e frutti di bosco",
     [
       "Porta i frutti di bosco a pieno bollore con poca acqua per almeno due minuti o più a lungo se richiesto in etichetta.",
       "Scalda il dolce da forno a pezzetti in una padella asciutta a fuoco basso. Lavora lo yogurt a crema e servi con il dolce e i frutti cotti."
     ]}
  end

  defp write("dolce-latte", p) do
    {"#{p.pastry} con #{p.drink} e #{p.fruit}",
     [
       PantryInstructions.fruit(p.fruit),
       "Versa la #{p.drink} in tazza. Servi il dolce con la frutta."
     ]}
  end

  defp write("dolce-yogurt", p) do
    {"#{p.pastry} con yogurt e #{p.fruit}",
     [
       PantryInstructions.fruit(p.fruit),
       "Versa lo yogurt in una ciotola, aggiungi la frutta e accompagna con il dolce."
     ]}
  end

  defp write("crema-cereali", p) do
    {"#{p.dessert} con #{p.cereal} e #{p.fruit}",
     [
       PantryInstructions.fruit(p.fruit),
       "Distribuisci la frutta e i cereali sul dessert vegetale al momento di servirlo."
     ]}
  end

  defp write("dolce-forno", p) do
    {"#{p.pastry} e #{p.fruit}",
     [PantryInstructions.fruit(p.fruit), "Servi con una porzione di #{p.pastry}.", @after_dinner]}
  end

  defp write("caramelle-senza-zucchero", p) do
    {"#{p.fruit} e caramelle senza zucchero",
     [
       PantryInstructions.fruit(p.fruit),
       "Servi una piccola porzione di caramelle senza zucchero. Rispetta le avvertenze in etichetta sui polioli.",
       @after_dinner
     ]}
  end

  defp write("caramelle", p) do
    {"#{p.fruit} e #{p.candy}",
     [
       PantryInstructions.fruit(p.fruit),
       "Servi la porzione indicata di #{p.candy}.",
       @after_dinner
     ]}
  end

  defp write("shake", p) do
    {"#{p.shake} con #{p.drink}",
     ["Versa la #{p.drink} fredda in uno shaker, unisci la polvere e agita bene."]}
  end

  defp prepare_raw("carote"), do: "Lava e spunta le carote, poi tagliale a bastoncini."
  defp prepare_raw(_), do: "Lava i pomodori e tagliali a metà."

  defp toast("fette biscottate"), do: nil
  defp toast(_), do: "Tosta il pane, se vuoi."

  defp the("hummus" <> _ = word), do: "l’" <> word
  defp the("edamame"), do: "gli edamame"
  defp the("lupini"), do: "i lupini"
  defp the("crema" <> _ = word), do: "la " <> word
  defp the("guacamole"), do: "il guacamole"
  defp the(word), do: word

  defp capitalize(<<first::utf8, rest::binary>>), do: String.upcase(<<first::utf8>>) <> rest
end
