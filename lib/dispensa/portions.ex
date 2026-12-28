defmodule Dispensa.Portions do
  @moduledoc """
  Candidate servings of a recipe, not substitutions. Each candidate
  keeps its ingredients. Portions are evaluated after rounding against
  the label, pantry and preferences. The base serving remains available.
  """
  alias Dispensa.{Bands, Packs, Plates, Stock}
  alias Dispensa.DynamicRecipes.Remainders

  # These servings stay whole even for an open pack in the pantry.
  @fixed %{
    "cotolette-vemondo" => 100,
    "off-4335619145306" => 80,
    "off-4335619023314" => 75,
    "off-20968588" => 150,
    "off-8053369401720" => 150
  }
  # Units used in the original recipes (one wrap, one bar, one burger).
  @unit Map.merge(@fixed, %{
          "off-80417927" => 33,
          "barretta" => 55,
          "piadina" => 100,
          "ld-piadina" => 120,
          "pizza-marinara" => 375,
          "burger" => 110,
          "burger-melanzane" => 100,
          "es-720154" => 50,
          "kr-gallette-di-riso-integrale-al-cioccolato-fondente-90-g" => 18
        })

  @links %{
    "frittata-miscela-ceci" => [[:frittata_mix, :oil]],
    "riso-fagioli-soffritto" => [[:rice, :broth]],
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
  @proportional Map.keys(@links) ++
                  ~w(spuntino-crema-vaniglia spuntino-crema-cacao colazione-porridge-vaniglia colazione-tortino-cacao spuntino-tortino-cacao colazione-porridge-cannella colazione-pane-lievitato colazione-pane-pasta-madre)

  # Store the products that must scale together. A smaller garnish
  # should not shrink the entire plate, e.g. tomatoes on pesto pasta.
  @whole [
    :saffron,
    :rice_paper,
    :taco_shell,
    :bun,
    :marinara,
    :soy_burger,
    :wrap,
    :patty,
    :bar,
    :sandwich,
    :steamed_dumplings
  ]

  # Three wraps to the 360 g pack. The weight is specific to this
  # barcode. Other wraps cannot inherit it from the pack size alone.
  def base(:wrap, %{"barcode" => "4056489043034", "pack" => 360}, _), do: 120

  def base(:patty, %{"id" => id}, _) when is_map_key(@fixed, id), do: @fixed[id]
  def base(role, food, amount) when role in [:patty, :soy_burger], do: by_piece(food, amount)

  # Use one sachet of dry noodles and its seasoning for a single bowl.
  def base(:noodle_soup, %{"pack" => pack}, _) when is_number(pack) and pack >= 45 and pack <= 85,
    do: round(pack)

  def base(:flatbread, %{"piece_count" => count} = food, amount)
      when is_integer(count) and count > 1,
      do: by_piece(food, amount)

  def base(role, %{"menu_form" => true} = food, amount)
      when role in [:udon, :rice_paper, :taco_shell, :bun, :wrap, :bar],
      do: by_piece(food, amount)

  def base(:soffritto, %{"roles" => [["soffritto", "pasta aromatica"]]}, amount),
    do: min(amount, 10)

  def base(:lupini, %{"salt" => salt}, amount) when is_number(salt) and salt >= 4,
    do: min(amount, 30)

  # Use a small garnish for salt-preserved tomatoes. Count the declared salt
  # even when the cook rinses the tomatoes before serving.
  def base(:sundried_tomato, %{"salt" => salt}, amount) when is_number(salt) and salt >= 10,
    do: min(amount, 8)

  # Rich salads in an emulsion are a smaller accompaniment than dressed leaves.
  def base(:dressed_salad, %{"fat" => fat}, _) when is_number(fat) and fat >= 20, do: 75

  # A ready grain can use a single pouch instead of opening a second
  # for the last few grams. Do not apply this to dry weights or batters.
  def base(:grain, %{"pack" => size}, amount)
      when is_number(size) and size < amount and size * 10 >= amount * 9 and size == trunc(size),
      do: trunc(size)

  # Bars and single-serving meals are eaten as they are sold.
  def base(:bar, %{"pack" => size}, _) when is_number(size), do: trunc(size)

  def base(:ready_meal, %{"piece_count" => count, "pack" => size}, _)
      when is_integer(count) and count > 1 and is_number(size),
      do: round(size / count)

  def base(:ready_meal, %{"pack" => size}, _) when is_number(size) and size <= 260,
    do: trunc(size)

  def base(_, _, amount), do: amount

  defp by_piece(food, amount) do
    piece = Packs.piece(food)

    cond do
      is_number(piece) ->
        round(piece * max(1, round(amount / piece)))

      is_number(food["pack"]) and food["pack"] >= amount * 0.6 and food["pack"] < amount ->
        round(food["pack"])

      true ->
        amount
    end
  end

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

  defp link_ratios(%{"template" => family} = recipe, parts) when family in @proportional do
    links =
      for roles <- @links[family],
          ids = for(part <- parts, part.role in roles, do: part.id),
          length(ids) > 1,
          do: ids

    Map.put(recipe, "linked", links)
  end

  defp link_ratios(recipe, _), do: recipe

  def minimum(q) when q > 0 and q < 1, do: q
  def minimum(q), do: ceil(q * 0.7)
  def minimum(role, id, q), do: if(whole?(role, id), do: q, else: minimum(id, q))

  def minimum(id, q) do
    case @unit[id] do
      nil -> minimum(q)
      size -> ceil(minimum(q) / size) * size
    end
  end

  @doc """
  The amount used up when a product is marked "usa per intero", or nil when
  one person cannot reasonably eat it at once, as with 500 g of pasta. In a
  multipack of cans or blocks it is one of them, since the others stay sealed.
  Smaller pieces, such as two 90 g slices of tofu, count as a single pack.
  """
  def whole_pack(%{"roles" => [["soffritto", "pasta aromatica"]]}), do: nil

  def whole_pack(%{"roles" => [["lupini", _]], "salt" => salt})
      when is_number(salt) and salt >= 4,
      do: nil

  def whole_pack(%{"menu_form" => true, "roles" => [[role, _]]})
      when role in ~w(sugar sweetener_blend crispy_onion baking_yeast baking_starter erythritol cinnamon vanilla glaze chips ketchup mustard salt saffron oil_preserve drained_preserve hot_relish spice jam capers coffee soluble dip soy_sauce stock_cube oil syrup vinegar cold_oil olives sundried_tomato seeds nuts savory_nuts candy chocolate),
      do: nil

  def whole_pack(%{"manual_only" => true, "archive" => true}), do: nil
  def whole_pack(%{"id" => "off-80417927"}), do: nil

  def whole_pack(%{"roles" => [[role, _]]}) when role in ["grated", "gazpacho", "mini_cake"],
    do: nil

  def whole_pack(%{"pack" => pack, "kcal" => kcal} = food)
      when is_number(pack) and pack >= 1 and is_number(kcal) do
    piece = Packs.piece(food)
    amount = trunc(if piece && piece >= 100, do: piece, else: pack)

    if amount <= 600 and amount * kcal / 100 <= 1000 do
      # Use inferred roles too. Without one, there is no evidence that a
      # bottle of liquid seasoning is a single serving.
      case {Bands.info(food), food["unit"]} do
        {%{role: role}, _} when role in [:oil, :spice, :syrup, :lemon] ->
          nil

        {%{band: "T", role: nil}, "ml"} ->
          nil

        {%{role: role}, _} ->
          fixed = Plates.fixed_size(food, role)
          if is_nil(fixed) or fixed == amount, do: amount
      end
    end
  end

  def whole_pack(_), do: nil

  def fixed_serving?(food),
    do: food["whole_pieces"] == true or is_map_key(@fixed, food["id"])

  @doc """
  Servings that always use up the products the user marked, `use_whole`.
  The other ingredients keep their usual range, so the planner can still
  balance the meal. A dish that would lose its proportions is left out.
  """
  def options(recipe, foods, ratio, stock, use_whole) do
    split = List.flatten(recipe["pairs"] || [])

    # Two partly used packs share one serving: each only has to run out.
    marked =
      for {id, base} <- recipe["items"],
          base = if(id in split, do: 1, else: base),
          is_map_key(use_whole, id),
          pack = whole_pack(foods[id]),
          into: %{} do
        available = stock && Stock.quantity(stock[id] || 0)
        amount = if fixed_serving?(foods[id]), do: pack, else: whole_amount(pack, base, available)
        {id, amount}
      end

    servings = options(recipe, foods, ratio, stock)

    cond do
      marked == %{} -> servings
      Enum.any?(marked, fn {_, amount} -> is_nil(amount) end) -> []
      true -> servings |> Enum.flat_map(&use_up(&1, recipe, marked, stock)) |> Enum.uniq()
    end
  end

  @doc """
  From the pantry finish the pack in use before opening the next one. A
  remainder too small for a serving goes together with the next pack.
  """
  def whole_amount(pack, _, nil), do: pack

  def whole_amount(pack, base, available) do
    available = floor(available)
    opened = if rem(available, pack) == 0, do: pack, else: rem(available, pack)
    amount = if opened < minimum(base), do: opened + pack, else: opened
    if amount <= available, do: amount
  end

  defp use_up(items, recipe, marked, stock) do
    {shared, marked} = Map.split(marked, List.flatten(recipe["pairs"] || []))

    tied =
      cond do
        recipe["template"] in @proportional and is_nil(recipe["linked"]) -> [Map.keys(items)]
        recipe["template"] -> recipe["linked"] || []
        recipe["pizza"] == true or stock -> [Map.keys(items)]
        true -> []
      end

    next =
      Enum.reduce_while(tied, Map.merge(items, marked), fn ids, next ->
        case for({id, amount} <- marked, id in ids, do: amount / recipe["items"][id]) do
          [] ->
            {:cont, next}

          scales ->
            {low, high} = Enum.min_max(scales)
            limits = if recipe["pizza"] == true, do: {1, 1}, else: {0.7, 1.3}

            if low >= elem(limits, 0) and high <= elem(limits, 1) and high - low <= 0.1 do
              rest = Map.take(recipe["items"], ids -- Map.keys(marked))
              {:cont, Map.merge(next, proportional(rest, (low + high) / 2))}
            else
              {:halt, nil}
            end
        end
      end)

    cond do
      is_nil(next) -> []
      Enum.any?(shared, fn {id, amount} -> next[id] != amount end) -> []
      stock && Enum.any?(next, fn {id, q} -> q > Stock.quantity(stock[id] || 0) end) -> []
      true -> [next]
    end
  end

  # A dish in the proportions of a real recipe was already sized for a meal: it
  # only grows or shrinks a little, all of it at once, but for pieces and more oil.
  def options(%{"proportions" => true, "items" => base}, foods, _, stock) do
    for scale <- [1.0, 0.8, 1.25],
        items = proportional(base, scale),
        items = Map.new(items, fn {id, q} -> {id, kept(foods[id], q, base[id])} end),
        is_nil(stock) or
          Enum.all?(items, fn {id, q} -> q <= Stock.quantity(stock[id] || 0) end),
        uniq: true,
        do: items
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
    fit(r, foods, ratio, stock, coupled)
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
      Map.new(base, fn {id, q} ->
        available = Stock.quantity(Map.get(stock, id, 0))
        {id, if(q < 1, do: available, else: floor(available))}
      end)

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

  defp in_range(_, _, base) when base > 0 and base < 1, do: base

  defp in_range(id, q, base) do
    bounded = min(max(q, minimum(id, base)), floor(base * 1.3))

    case @unit[id] do
      nil -> bounded
      size -> floor(bounded / size) * size
    end
  end

  @doc """
  A serving with `id` brought to `amount`, together with what is linked to it. It
  stays as it is when that would take the dish out of its proportions.
  """
  def rescale(%{"items" => base} = recipe, items, id, amount) do
    ids = Enum.find(recipe["linked"] || [], [id], &(id in &1))
    scale = amount / base[id]
    scaled = proportional(Map.take(base, ids), scale)

    if scale >= 0.7 and scale <= 1.3 and scaled[id] == amount,
      do: Map.merge(items, scaled),
      else: items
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

  # What is eaten by the piece stays whole, whatever its rest does.
  defp kept(food, q, base) do
    role = Bands.info(food).role

    cond do
      role == :oil -> min(q, base)
      role in @whole or is_map_key(@unit, food["id"]) or fixed_serving?(food) -> base
      true -> q
    end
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
