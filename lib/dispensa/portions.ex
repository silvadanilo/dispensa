defmodule Dispensa.Portions do
  @moduledoc """
  Candidate servings of a recipe, not substitutions. Each candidate
  keeps its ingredients. Portions are evaluated after rounding against
  the label, pantry and preferences. The base serving remains available.
  """
  alias Dispensa.Stock
  alias Dispensa.DynamicRecipes.Remainders

  # Opened packs that spoil within days, with the largest amount one person
  # can reasonably eat at once. Dry, frozen and jarred foods keep, so they
  # are never here. Bigger packs are simply split over several meals.
  @finish %{
    vegetable_stew: 400,
    ready_vegetable: 400,
    vegetable: 300,
    green_beans: 300,
    seasoned_vegetable: 200,
    artichokes: 200,
    ready_soup: 500,
    soup: 500,
    legume: 250,
    edamame: 200,
    stewed_legume: 250,
    tofu: 200,
    smoked_tofu: 200,
    herb_tofu: 200,
    ready_tofu: 200,
    tempeh: 200,
    strips: 200,
    falafel: 200,
    patty: 200,
    grain: 250,
    farro: 250,
    warm_rice: 250,
    warm_grain: 250,
    curry_rice: 250,
    quinoa_mix: 250,
    warm_potatoes: 250
  }
  @frozen ~r/\b(surgelat|congelat)/iu
  # Vegetables add little energy, so they can be finished on their own.
  @light 100

  # Units used in the original recipes (one wrap, one bar, one burger).
  @unit %{
    "barretta" => 55,
    "piadina" => 100,
    "ld-piadina" => 120,
    "pizza-marinara" => 375,
    "burger" => 110,
    "burger-melanzane" => 100,
    "es-720154" => 50,
    "kr-gallette-di-riso-integrale-al-cioccolato-fondente-90-g" => 18
  }

  @links %{
    "legumi-sugo" => [[:legume, :ready_sauce, :sauce]],
    "insalata-pesto" => [[:legume, :pesto, :savory_spread]],
    "crema-cacao" => [[:silken, :cocoa, :maple]],
    "gnocchi" => [[:gnocchi, :sauce, :ready_sauce, :tomato, :pesto]],
    "fiocchi-freddi" => [[:oats, :drink, :yogurt, :choc_drink]],
    "crema-fondente" => [[:silken, :chocolate]],
    "pasta-ragu-secco" => [[:dry_ragu, :sauce]],
    "porridge" => [[:oats, :drink]],
    "biscotti" => [[:oats, :banana]],
    "french-toast" => [[:sweet_bread, :banana, :drink]],
    "pasta-pesto" => [[:pasta, :pesto]],
    "pasta-hummus" => [[:pasta, :hummus]],
    "pasta-tofu" => [[:pasta, :tofu, :silken, :herb_tofu, :smoked_tofu]],
    "pasta-limone" => [[:pasta, :lemon, :oil, :tahini]],
    "riso-tofu" => [[:rice, :tofu, :tempeh], [:peanut, :tahini, :soy_sauce, :lemon]]
  }
  @proportional Map.keys(@links)

  # Store the products that must scale together. A smaller garnish
  # should not shrink the entire plate, e.g. tomatoes on pesto pasta.
  @whole [:marinara, :soy_burger, :wrap, :patty, :bar]

  # Three wraps to the 360 g pack. The weight is specific to this
  # barcode. Other wraps cannot inherit it from the pack size alone.
  def base(:wrap, %{"barcode" => "4056489043034", "pack" => 360}, _), do: 120

  # A ready grain can use a single pouch instead of opening a second
  # for the last few grams. Do not apply this to dry weights or batters.
  def base(:grain, %{"pack" => size}, amount)
      when is_number(size) and size < amount and size * 10 >= amount * 9 and size == trunc(size),
      do: trunc(size)

  # Patties are sold in even packs: half a pack is one serving of whole
  # pieces. Bars and single-serving meals are eaten as they are sold.
  def base(:patty, %{"pack" => size}, _) when is_number(size), do: ceil(size / 2)
  def base(:bar, %{"pack" => size}, _) when is_number(size), do: trunc(size)

  def base(:ready_meal, %{"pack" => size}, _) when is_number(size) and size <= 260,
    do: trunc(size)

  def base(_, _, amount), do: amount

  # For the two verified microwave packs, keep whole pieces where the
  # piece size is known. A new ID can only use the full 200 g portion.
  defp whole?(:microwave_burger, id), do: not Map.has_key?(@unit, id)
  defp whole?(role, _), do: role in @whole

  def link_products(recipe, parts) do
    r = link_ratios(recipe, parts)

    case for(part <- parts, whole?(part.role, part.id), do: part.id) do
      [] -> r
      ids -> Map.put(r, "whole", ids)
    end
  end

  @doc """
  Mark the products of a dynamic recipe worth finishing once opened. Not
  those tied to others by a ratio, nor servings split between two packs.
  """
  def mark_finish(recipe, parts) do
    tied = List.flatten((recipe["linked"] || []) ++ (recipe["pairs"] || []))

    limits =
      for part <- parts, limit = @finish[part.role], part.id not in tied, into: %{} do
        {part.id, limit}
      end

    if limits == %{}, do: recipe, else: Map.put(recipe, "finish", limits)
  end

  @doc """
  For each product to finish, the amount that empties the pack in use. It is
  left out when the pack is unknown, frozen or too much for one serving. A
  last spoonful goes together with the next pack.
  """
  def finish_amounts(%{"finish" => limits} = r, foods, stock) when is_map(stock) do
    whole = r["whole"] || []

    for {id, limit} <- limits,
        base = r["items"][id],
        minimum = if(id in whole, do: base, else: minimum(id, base)),
        amount = finish_amount(foods[id], stock[id], minimum, limit),
        into: %{},
        do: {id, amount}
  end

  def finish_amounts(_, _, _), do: %{}

  defp finish_amount(%{"pack" => pack, "name" => name}, available, minimum, limit)
       when is_number(pack) and pack >= 1 do
    pack = trunc(pack)
    available = floor(Stock.quantity(available || 0))
    opened = if rem(available, pack) == 0, do: pack, else: rem(available, pack)
    amount = if opened < minimum, do: opened + pack, else: opened

    if amount in minimum..limit//1 and amount <= available and not (name =~ @frozen),
      do: amount
  end

  defp finish_amount(_, _, _, _), do: nil

  # Keep the ordinary servings too: the planner weighs the leftover against
  # the nutritional targets of the day.
  defp with_finished(servings, r, foods, stock) do
    amounts = finish_amounts(r, foods, stock)
    light = Map.filter(amounts, fn {id, _} -> foods[id]["kcal"] <= @light end)

    Enum.uniq(
      servings ++
        for(extra <- [amounts, light], items <- servings, do: Map.merge(items, extra))
    )
  end

  defp link_ratios(%{"template" => family} = recipe, parts) when family in @proportional do
    links =
      for roles <- @links[family],
          ids = for(part <- parts, part.role in roles, do: part.id),
          length(ids) > 1,
          do: ids

    Map.put(recipe, "linked", links)
  end

  defp link_ratios(recipe, _), do: recipe

  def minimum(q), do: ceil(q * 0.7)
  def minimum(role, id, q), do: if(whole?(role, id), do: q, else: minimum(id, q))

  def minimum(id, q) do
    case @unit[id] do
      nil -> minimum(q)
      size -> ceil(minimum(q) / size) * size
    end
  end

  # In a pantry request even an unconfigured profile can use a partly
  # opened pack. Never change a recipe's identity or shrink a fixed unit.
  def options(%{"pairs" => pairs} = r, foods, ratio, stock) when is_map(stock) do
    {recipe, available} = Remainders.combined(r, stock, pairs)

    recipe
    |> options(foods, ratio, available)
    |> Enum.map(&Remainders.split(&1, stock, pairs))
    |> Enum.filter(fn items ->
      Enum.all?(items, fn {id, q} -> q > 0 and q <= (stock[id] || 0) end)
    end)
  end

  def options(%{"template" => family} = r, foods, ratio, stock)
      when is_binary(family) and is_map(stock) do
    # Saved variants predating role links used one common scale.
    coupled = r["linked"] || if(family in @proportional, do: [Map.keys(r["items"])], else: [])

    r
    |> fit(foods, ratio, stock, coupled)
    |> with_finished(r, foods, stock)
  end

  def options(%{"pizza" => true} = r, foods, ratio, _), do: options(r, foods, ratio)

  def options(%{"pantry" => pantry} = r, foods, ratio, stock)
      when is_map(pantry) and is_map(stock) do
    # Keep the whole reviewed recipe in proportion. Its directions can
    # depend on the ratio between any two ingredients.
    fit(r, foods, ratio, stock, [Map.keys(r["items"])])
  end

  def options(r, foods, ratio, _), do: options(r, foods, ratio)

  defp fit(%{"items" => base} = r, foods, ratio, stock, linked) do
    available =
      Map.new(base, fn {id, _} -> {id, floor(Stock.quantity(Map.get(stock, id, 0)))} end)

    whole = Map.take(base, r["whole"] || [])

    if Enum.all?(base, fn {id, q} -> available[id] >= (whole[id] || minimum(id, q)) end) do
      options(r, foods, ratio)
      |> Enum.map(fn items ->
        clipped =
          Map.new(items, fn {id, q} -> {id, in_range(id, min(q, available[id]), base[id])} end)

        for ids <- linked, Enum.any?(ids, &(items[&1] > available[&1])), reduce: clipped do
          fitted ->
            limit = Enum.min(for id <- ids, do: available[id] / base[id])
            Map.merge(fitted, proportional(Map.take(base, ids), limit))
        end
      end)
      |> Enum.map(&Map.merge(&1, whole))
      |> Enum.uniq()
    else
      []
    end
  end

  defp in_range(id, q, base) do
    bounded = min(max(q, minimum(id, base)), floor(base * 1.3))

    case @unit[id] do
      nil -> bounded
      size -> floor(bounded / size) * size
    end
  end

  # Pack rounding a liquid independently can change the consistency of
  # a batter or sauce. Use the same scale and round to whole g/ml once.
  defp proportional(base, scale) do
    Map.new(base, fn {id, q} ->
      {id, in_range(id, round(q * scale), q)}
    end)
  end

  def ratio(%{"set" => true, "kcal" => kcal, "protein" => protein}), do: ratio(kcal, protein)
  def ratio(_), do: nil
  def ratio(kcal, protein), do: {kcal / 2400, protein / kcal}

  def options(%{"pizza" => true} = r, _, _), do: [r["items"]]
  def options(r, _, nil), do: [r["items"]]

  def options(r, foods, {ratio, protein_per_kcal}) do
    # Stay close to a useful serving, including for very high or low
    # manual targets. Don't scale an earlier day's scaled quantities.
    centre = min(max(ratio, 0.6), 1.85)

    adjusted =
      if r["template"] in @proportional do
        for offset <- [-0.15, 0.0, 0.15], do: proportional(r["items"], centre + offset)
      else
        adjustments = [%{}, balance(r["items"], foods, protein_per_kcal)]

        for offset <- [-0.15, 0.0, 0.15], weights <- adjustments do
          scale = min(max(centre + offset, 0.55), 1.9)

          Map.new(r["items"], fn {id, q} ->
            factor = scale * Map.get(weights, id, 1)
            grams = amount(id, q * min(max(factor, 0.4), 2), foods[id]["pack"])
            # Keep the new assembly recipes close to their culinary proportions.
            if r["template"] do
              {id, in_range(id, grams, q)}
            else
              {id, grams}
            end
          end)
        end
      end

    adjusted =
      case r["whole"] do
        nil ->
          adjusted

        ids ->
          whole = Map.take(r["items"], ids)
          Enum.map(adjusted, &Map.merge(&1, whole))
      end

    Enum.uniq([r["items"] | adjusted])
  end

  # A single scale cannot change the protein/energy ratio. Offer a second
  # mix by transferring energy between ingredients in proportion to how
  # different their protein densities are from the whole dish. The weighted
  # deviations sum to zero. Clamp before rounding to keep the recipe viable.
  defp balance(items, foods, target) do
    parts =
      for {id, q} <- items,
          food = foods[id],
          energy = food["kcal"],
          energy > 0,
          do: {id, energy * q, food["protein"] / energy}

    total = Enum.sum(for {_, energy, _} <- parts, do: energy)
    mean = Enum.sum(for {_, energy, density} <- parts, do: energy * density) / max(total, 1)
    variance = Enum.sum(for {_, energy, density} <- parts, do: energy * (density - mean) ** 2)

    if variance > 0.000001 do
      slope = (target - mean) * total / variance

      for {id, _, density} <- parts, into: %{} do
        {id, min(max(1 + slope * (density - mean), 0.5), 1.5)}
      end
    else
      %{}
    end
  end

  defp amount(id, raw, pack) do
    unit = @unit[id]

    cond do
      unit ->
        max(1, round(raw / unit)) * unit

      # A half or whole pack may be more convenient than a few grams off.
      is_number(pack) and pack > 0 and abs(raw - pack) <= 0.06 * pack ->
        pack

      is_number(pack) and pack > 0 and abs(raw - pack / 2) <= 0.03 * pack ->
        pack / 2

      raw >= 100 ->
        round(raw / 10) * 10

      raw >= 20 ->
        round(raw / 5) * 5

      true ->
        max(1, round(raw))
    end
  end
end
