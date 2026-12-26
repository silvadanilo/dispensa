defmodule Dispensa.Cookbook.Doses do
  @moduledoc """
  How much of each product goes in one serving of a real recipe.

  The sites write amounts for four people or for a tray, and nobody kept them. The
  app decides: every product has a few servings that make sense, those of
  `Dispensa.Plates` for a plate and those of a breakfast for a bowl, and the
  combination closest to the goal of the meal wins. Proteins and bases move the
  most. Vegetables share the plate, seasonings stay small, the milk of a porridge
  follows its oats.

  A product without a serving, such as flour, says that this is a dough or a tray:
  then there are no doses at all.
  """
  alias Dispensa.{Bands, Plates, Portions}

  # What a plate holds besides the pieces of `Dispensa.Plates`.
  @beside %{
    silken: [80, 115, 150],
    small_pasta: [40, 50, 60, 70],
    cashews: [20, 30],
    nuts: [15, 20, 25],
    crumbs: [10, 15],
    margarine: [5, 10],
    maple: [5, 10],
    cooking_cream: [50, 80],
    peanut: [15, 25],
    nut_spread: [15, 25],
    dates: [15],
    dried_fruit: [10, 15],
    cocoa: [3],
    yogurt: [50, 80],
    drink: [50, 100],
    orange_juice: [30],
    fruit_juice: [30],
    jam: [10],
    oats: [20, 30],
    puree: [40]
  }

  # Bowls, glasses and creams, for an adult who eats about 2,400 kcal a day.
  @light %{
    oats: {35, 65},
    cereal: {30, 60},
    puffed: {15, 35},
    dry_grain: {35, 60},
    slow_grain: {35, 60},
    rice: {35, 60},
    yogurt: {125, 220},
    silken: {120, 220},
    drink: {150, 280},
    orange_juice: {100, 200},
    fruit_juice: {100, 200},
    fruit: {80, 150},
    fresh_fruit: {80, 150},
    banana: {80, 130},
    stew_fruit: {60, 120},
    puree: {60, 100},
    bread: {50, 90},
    nuts: {10, 25},
    cashews: {15, 30},
    peanut: {10, 25},
    nut_spread: {10, 25},
    tahini: {8, 15},
    seeds: {5, 15},
    dates: {15, 30},
    dried_fruit: {10, 25},
    cocoa: {5, 10},
    chocolate: {10, 20},
    maple: {5, 15},
    jam: {15, 25},
    compote: {15, 25},
    cooking_cream: {50, 80},
    avocado: {50, 80},
    lemon: {5, 10},
    oil: {4, 5},
    fresh_vegetable: {40, 80},
    frozen_vegetable: {40, 80},
    raw_vegetable: {40, 80},
    vegetable: {40, 80},
    frozen_spinach: {30, 50},
    ready_vegetable: {40, 80},
    salad: {30, 50},
    leaves: {30, 50}
  }
  @fruits ~w(fruit fresh_fruit banana stew_fruit)a
  @drinks ~w(drink)a
  # Without one of these there is no bowl, only what goes on top of it.
  @bowl ~w(oats cereal puffed dry_grain slow_grain rice yogurt silken drink orange_juice fruit_juice
           fruit fresh_fruit banana stew_fruit bread avocado)a

  # Leaves and corn weigh less than the vegetable they stand for.
  @lighter %{salad: 0.4, leaves: 0.4, corn: 0.6, artichokes: 0.8, tomato: 0.9}
  @fraction [{1, 1}, {3, 4}, {2, 3}, {1, 2}, {1, 3}, {1, 4}]
  @units ~w(wrap soy_burger marinara sandwich steamed_dumplings)a

  @doc """
  The least that is worth taking from the kitchen: less than this and the product has
  to be bought. `style` is `:plate` or `:bowl`.
  """
  def least(food, info, style) do
    cond do
      style == :bowl and is_map_key(@light, info.role) -> elem(@light[info.role], 0) * 0.7
      info.role == :drink -> 50
      info.band == "V" -> if(info.role in [:salad, :leaves], do: 30, else: 50)
      info.role in @units -> Enum.min(Plates.sizes(food, info))
      Plates.role?(info.role) -> Enum.min(Plates.sizes(food, info)) * 0.8
      sizes = @beside[info.role] -> hd(sizes)
      true -> 1
    end
  end

  @doc """
  The grams of each product, `{:ok, %{id => grams}}`, or `:none` when the products do not
  make a serving. `pieces` are `%{food, info, have, open}`, with what is at home or 0. `goal`
  holds `:kcal` and `:protein` of the meal. Options: `:style`, `:scale`, the energy of the
  day over the one the servings are written for, `:chia` when the seeds thicken the dish.
  """
  def choose(pieces, goal, opts) do
    style = opts[:style] || :plate
    pieces = Enum.map(pieces, &Map.put(&1, :sizes, sizes(&1, pieces, style, opts)))

    if complete?(pieces, style) do
      items = pieces |> settle(goal, opts) |> grams(opts)
      if enough?(items, pieces, style), do: {:ok, items}, else: :none
    else
      :none
    end
  end

  defp complete?(pieces, style) do
    main? = fn %{info: info} ->
      if style == :bowl, do: info.role in @bowl, else: info.band in ["P", "B"]
    end

    pieces != [] and Enum.all?(pieces, &(&1.sizes != [])) and Enum.any?(pieces, main?)
  end

  # A few leaves with oil are a side dish, whatever the title says.
  defp enough?(items, pieces, style) do
    {kcal, _} = totals(items, Map.new(pieces, &{&1.food["id"], &1.food}))
    kcal >= if(style == :bowl, do: 90, else: 250)
  end

  # ---------------------------------------------------------------- sizes

  defp sizes(piece, pieces, style, opts) do
    found =
      if style == :bowl,
        do: bowl(piece, pieces, opts),
        else: plate(piece, pieces, opts[:scale] || 1.0, opts)

    at_hand(found, piece)
  end

  # What is there comes first: the serving grows only when it is bought anyway.
  defp at_hand([], _), do: []

  defp at_hand(sizes, %{have: have, food: food, info: info}) do
    if have > 0 do
      case Enum.filter(sizes, &(&1 <= have)) do
        [] -> if(info.role in @units, do: sizes, else: [max(floor(have), 1)])
        fitting -> finishing(fitting, sizes, floor(have), food, info)
      end
    else
      sizes
    end
  end

  # The rest of an open pack is a serving too, when it is near the usual ones.
  defp finishing(fitting, sizes, rest, food, info) do
    if info.perishable and info.role not in @units and not Portions.fixed_serving?(food) and
         is_nil(Plates.fixed_size(food, info.role)) and rest in Enum.min(sizes)..Enum.max(sizes),
       do: Enum.uniq(fitting ++ [rest]),
       else: fitting
  end

  defp bowl(%{info: %{role: role}} = piece, pieces, opts) do
    case @light[role] do
      _ when role == :seeds and is_map_key(opts, :chia) ->
        [20, 25, 30]

      nil ->
        []

      {low, high} ->
        scale = (opts[:scale] || 1.0) |> max(0.8) |> min(1.4)
        same = count(pieces, &(&1.info.role in alike(role)))
        # Three fruits share the place of one and a half.
        share = if same > 1, do: 1.4 / same, else: 1.0
        unit = if high <= 30, do: 1, else: 5
        low = max(low * share, unit)
        steps(low, max(high * share * grows(piece, scale), low), 4, unit)
    end
  end

  defp alike(role) when role in @fruits, do: @fruits
  defp alike(role) when role in [:drink, :orange_juice, :fruit_juice], do: [:drink]
  defp alike(role), do: [role]

  defp grows(%{info: %{band: band}}, scale) when band in ["B", "C", "V", "P"], do: scale
  defp grows(_, _), do: 1.0

  defp plate(%{food: food, info: info} = piece, pieces, scale, opts) do
    whole = food["id"] in (opts[:whole] || [])
    others = count(pieces, &(&1.info.band == info.band))

    cond do
      # A burger holds a spoon of it, a frittata is made of it.
      info.role == :chickpea_flour and others > 1 -> [20, 30]
      info.band == "V" -> vegetable(piece, others)
      not Plates.role?(info.role) -> @beside[info.role] || []
      info.band == "P" and others > 1 -> beside(food, info, pieces, scale)
      info.band == "B" and others > 1 -> food |> Plates.sizes(info, scale) |> shared(info, others)
      true -> Plates.sizes(food, info, scale, whole)
    end
  end

  # Legumes beside a tofu take the serving of a side. Two foods that would each
  # lead a dish share its place.
  defp beside(food, info, pieces, scale) do
    leads? = &(&1.info.band == "P" and not Plates.side_role?(&1.info.role))
    leaders = count(pieces, leads?)

    cond do
      Plates.side_role?(info.role) -> Plates.sizes(food, Map.put(info, :side, true), scale)
      leaders > 1 -> food |> Plates.sizes(info, scale) |> shared(info, leaders)
      true -> Plates.sizes(food, info, scale)
    end
  end

  defp shared(sizes, %{role: role}, _) when role in @units, do: sizes

  defp shared(sizes, _, count),
    do: sizes |> Enum.map(&max(tidy(&1 / min(count, 3), 5), 15)) |> Enum.uniq()

  # The vegetables of a plate share about 300 grams: one alone does not reach
  # them, five of them are not five platefuls.
  @all_greens %{1 => 200, 2 => 260, 3 => 300, 4 => 320}
  defp vegetable(%{food: food, info: info}, count) do
    usual = @all_greens[count] || 340
    usual = usual / count * (@lighter[info.role] || 1.0)

    usual =
      if info.role in @fruits or info.role == :puree, do: min(usual, 80), else: max(usual, 25)

    packs =
      for {a, b} <- @fraction,
          info.perishable and is_number(info.piece),
          q = floor(info.piece * a / b),
          q >= usual * 0.75 and q <= usual * 1.35,
          is_nil(Plates.fixed_size(food, info.role)),
          do: q

    Enum.uniq([tidy(usual, 10) | packs])
  end

  defp steps(low, high, count, unit) do
    for i <- 0..(count - 1), uniq: true do
      max(tidy(low + (high - low) * i / (count - 1), unit), unit)
    end
  end

  defp tidy(q, unit), do: round(q / unit) * unit
  defp count(pieces, test), do: Enum.count(pieces, test)

  # --------------------------------------------------------------- choice

  # Two products at a time, until nothing gets better: a little more pasta often
  # asks for fewer chickpeas. The work grows with the pairs and not with all the
  # combinations.
  @rounds 4
  defp settle(pieces, goal, opts) do
    start = Map.new(pieces, &{&1.food["id"], middle(&1.sizes)})
    foods = Map.new(pieces, &{&1.food["id"], &1.food})
    cost = &cost(&1, pieces, foods, goal, opts)

    moving = Enum.filter(pieces, &match?([_, _ | _], &1.sizes))
    pairs = pairs(moving)

    {chosen, _} =
      Enum.reduce_while(1..@rounds, {start, cost.(start)}, fn _, {before, _} = best ->
        {now, _} = found = Enum.reduce(pairs, best, &better(&1, &2, cost))
        if now == before, do: {:halt, found}, else: {:cont, found}
      end)

    Enum.map(pieces, &{&1, chosen[&1.food["id"]]})
  end

  defp pairs([one]), do: [{one, one}]

  defp pairs(moving) do
    indexed = Enum.with_index(moving)
    for {a, i} <- indexed, {b, j} <- indexed, i < j, do: {a, b}
  end

  defp better({a, b}, best, cost) do
    {now, _} = best

    for x <- a.sizes, y <- if(a == b, do: [nil], else: b.sizes), reduce: best do
      {_, least} = best ->
        try = Map.put(now, a.food["id"], x)
        try = if y, do: Map.put(try, b.food["id"], y), else: try
        value = cost.(try)
        if value < least - 1.0e-9, do: {try, value}, else: best
    end
  end

  defp cost(items, pieces, foods, goal, opts) do
    {kcal, protein} = items |> with_milk(pieces, opts) |> totals(foods)
    energy = kcal / max(goal.kcal, 1) - 1
    short = protein / max(goal.protein, 1) - 1
    tolerance = if short < 0, do: 0.15, else: 0.35

    square(energy / 0.1) + square(short / tolerance) +
      Enum.sum(for p <- pieces, do: habit(p, items[p.food["id"]]))
  end

  # The usual serving wins among equals, and so does the end of an open pack.
  defp habit(%{sizes: sizes} = piece, q) do
    {low, high} = Enum.min_max(sizes)
    far = if high > low, do: abs(q - (low + high) / 2) / (high - low), else: 0
    0.4 * square(far) - if(ends?(piece, q), do: 0.6, else: 0)
  end

  defp ends?(%{info: %{perishable: true}, have: have}, q) when have > 0,
    do: q <= have and have - q < 0.08 * have

  defp ends?(_, _), do: false

  defp grams(settled, opts) do
    settled
    |> Map.new(fn {piece, q} -> {piece.food["id"], q} end)
    |> with_milk(Enum.map(settled, &elem(&1, 0)), opts)
  end

  # Oats and chia drink what is poured on them.
  defp with_milk(items, pieces, opts) do
    if opts[:style] == :bowl and Enum.any?(pieces, &(&1.info.role in @drinks)) do
      of = fn role ->
        Enum.sum(for p <- pieces, p.info.role == role, do: items[p.food["id"]] || 0)
      end

      cold? = of.(:yogurt) > 0 or opts[:cold] == true
      dry = of.(:oats) * if(cold?, do: 2.2, else: 3.8)
      dry = dry + if(is_map_key(opts, :chia), do: of.(:seeds) * 6, else: 0)
      drinks = for p <- pieces, p.info.role in @drinks, do: p

      if dry > 0,
        do:
          Enum.reduce(drinks, items, fn p, items ->
            each = tidy(min(max(dry, 80), 320) / length(drinks), 10)
            have = if p.have > 0, do: floor(p.have), else: each
            Map.put(items, p.food["id"], min(each, have))
          end),
        else: items
    else
      items
    end
  end

  defp totals(items, foods) do
    Enum.reduce(items, {0, 0}, fn {id, q}, {kcal, protein} ->
      food = foods[id]
      {kcal + food["kcal"] * q / 100, protein + food["protein"] * q / 100}
    end)
  end

  defp middle(sizes), do: Enum.at(sizes, div(length(sizes), 2))
  defp square(x), do: x * x

  @doc "What a product counts for among the pieces, as `choose/3` reads it."
  def piece(food, have),
    do: %{food: food, info: Bands.info(food), have: have}
end
