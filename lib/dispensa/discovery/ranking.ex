defmodule Dispensa.Discovery.Ranking do
  @moduledoc """
  Order untried products by how well they fit one kitchen's targets and votes.
  Pure and deterministic, with no network or model calls. The caller decides
  which products are eligible (vegan, shop, stock). This module only ranks.

  Each part is worth 0 to 1, multiplied by its weight:

  * protein (45) and fibre (20): grams per 100 kcal. Full marks at 15 g of
    protein or 3 g of fibre.
  * salt (15): full marks up to 0.3 g per 100 g, none from 1.5 g.
  * energy (10): only with a "lose" or "gain" goal in the profile.
  * taste (10): votes on products with a similar name. No votes is neutral.
  * ease (10): a no-cook dish earns all of it, a quick one half.

  Personal targets change the first three weights. Someone who needs twice the
  protein per kcal gives protein more weight, within the limits in `need/2`.

  A missing fibre or salt value earns nothing and its weight still counts, so
  an unknown can never beat a declared value. Estimated labels earn 80% of
  their nutritional points.

  References for the thresholds:
  * EU nutrition claims (Regulation 1924/2006),
    https://food.ec.europa.eu/food-safety/labelling-and-nutrition/nutrition-and-health-claims/nutrition-claims_en
  * NHS, low and high salt per 100 g,
    https://www.nhs.uk/live-well/eat-well/food-guidelines-and-food-labels/how-to-read-food-labels/

  The weights, the 80% factor and the energy range are Dispensa's own choices.
  """
  alias Dispensa.Nutrients

  def margin, do: 8

  @weights %{protein: 45, fiber: 20, salt: 15, energy: 10, taste: 10, ease: 10}
  @nutritional ~w(protein fiber salt energy)a
  @estimate_factor 0.8
  @full_density %{"protein" => 15, "fiber" => 3}
  # Fibre and salt match the references in Wellness for kitchens without a profile.
  @defaults %{"kcal" => 2400, "protein" => 130, "fiber" => 25, "salt" => 5}
  # Below this amount per 100 g a high density means little (broth, vinegar).
  # Halved for drinks, whose usual portion is about twice as large.
  @solid %{"protein" => 8, "fiber" => 3}
  @low_salt 0.3
  @high_salt 1.5
  @per_kind 2
  @generic ~w(bio biologico biologica biologici biologiche vegetale vegetali vegan vegano
    vegana vegani vegane naturale naturali gusto senza alla allo alle agli dalla della
    dello delle degli con base prodotto italiano italiana italiani italiane)

  @doc """
  Rank `{food, recipe_or_nil}` pairs. `ratings` maps product ids to votes and
  `foods` resolves the names of voted products. Returns maps with `:food`,
  `:recipe`, `:score` (0 to 100), `:reasons` and `:cautions`.
  """
  def rank(pairs, targets, goal, ratings, foods) do
    voted =
      for {id, vote} <- ratings, is_integer(vote), name = foods[id]["name"] do
        {name, MapSet.new(words(name)), (vote - 3) / 2}
      end

    # A non-zero similarity requires a common word. Keep the original
    # position to count each vote once, in exactly the same summation order.
    by_word =
      for {item, i} <- Enum.with_index(voted), word <- elem(item, 1), reduce: %{} do
        acc -> Map.update(acc, word, [{i, item}], &[{i, item} | &1])
      end

    weights = weights(targets)

    pairs
    |> Enum.filter(fn {f, _} -> useful?(f) end)
    |> Enum.map(fn {food, recipe} -> evaluate(food, recipe, weights, goal, by_word) end)
    |> Enum.sort_by(
      &{-&1.score, -Dispensa.FoodProfile.bonus(&1.food, nil), String.downcase(&1.food["name"]),
       &1.food["id"]}
    )
    |> vary()
  end

  @doc """
  How many points out of 100 `other` is ahead of `food`, on nutrition alone and
  with the same weights. Only the values both labels declare count, so a missing
  one never makes a product look better or worse. Nil without protein or energy.
  """
  def lead(other, food, targets, goal, scale \\ %{}) do
    parts =
      for {key, value} <- [
            protein: &density(&1, "protein"),
            fiber: &density(&1, "fiber"),
            salt: &salt/1,
            energy: &energy(&1, goal)
          ],
          a = value.(other),
          b = value.(food),
          a != :none,
          do: {key, a - b}

    weighted(parts, targets, scale)
  end

  @doc """
  Like `lead/5`, but with the grams written per 100 g or ml instead of per kcal,
  and without stopping at full marks: a whole full mark of difference counts once,
  up to one and a half. For two products with about the same energy, where the
  label is what a person compares.
  """
  def label_lead(other, food, targets, goal, scale \\ %{}) do
    parts =
      for {key, full} <- [
            protein: @full_density["protein"],
            fiber: @full_density["fiber"],
            salt: -(@high_salt - @low_salt)
          ],
          a = amount(other, Atom.to_string(key)),
          b = amount(food, Atom.to_string(key)),
          do: {key, ((a - b) / full) |> max(-1.5) |> min(1.5)}

    energy =
      case {energy(other, goal), energy(food, goal)} do
        {a, b} when is_number(a) and is_number(b) -> [energy: a - b]
        _ -> []
      end

    weighted(parts ++ energy, targets, scale)
  end

  defp weighted(parts, targets, scale) do
    weights = Map.merge(weights(targets), scale, fn _, weight, factor -> weight * factor end)

    if List.keymember?(parts, :protein, 0) do
      total = Enum.sum(for {key, _} <- parts, do: weights[key])
      Enum.sum(for {key, gap} <- parts, do: gap * weights[key]) / total * 100
    end
  end

  defp evaluate(food, recipe, weights, goal, voted) do
    {taste, liked} = taste(food, voted)

    parts = %{
      protein: density(food, "protein"),
      fiber: density(food, "fiber"),
      salt: salt(food),
      energy: energy(food, goal),
      taste: taste,
      ease: ease(recipe)
    }

    %{
      food: food,
      recipe: recipe,
      score: score(parts, weights, food["estimated"] == true),
      reasons: reasons(food, goal, liked),
      cautions: cautions(food)
    }
  end

  # An energy part of :none does not apply to this kitchen, so its weight is
  # left out. A nil part is an unknown value and keeps its weight.
  defp score(parts, weights, estimated) do
    {points, total} =
      Enum.reduce(parts, {0, 0}, fn
        {_, :none}, acc ->
          acc

        {key, value}, {points, total} ->
          factor = if estimated and key in @nutritional, do: @estimate_factor, else: 1
          {points + weights[key] * (value || 0) * factor, total + weights[key]}
      end)

    points / total * 100
  end

  defp weights(targets) do
    Enum.reduce([protein: "protein", fiber: "fiber", salt: "salt"], @weights, fn {part, key},
                                                                                 acc ->
      Map.update!(acc, part, &(&1 * need(targets, key)))
    end)
  end

  # Salt is a ceiling, so a lower target makes it matter more.
  defp need(targets, "salt"), do: bounded(@defaults["salt"] / target(targets, "salt"))

  defp need(targets, key) do
    usual = @defaults[key] / @defaults["kcal"]
    bounded(target(targets, key) / target(targets, "kcal") / usual)
  end

  defp bounded(ratio), do: ratio |> max(0.5) |> min(1.5)

  defp density(food, key) do
    amount = amount(food, key)
    kcal = amount(food, "kcal")

    if amount && kcal do
      min(amount / max(kcal, 1) * 100 / @full_density[key], 1) *
        min(amount / solid(food, key), 1)
    end
  end

  defp salt(food) do
    if amount = amount(food, "salt"),
      do: clamp((@high_salt - amount) / (@high_salt - @low_salt))
  end

  defp energy(food, goal) when goal in ~w(lose gain) do
    if kcal = amount(food, "kcal") do
      light = clamp((400 - kcal * portion(food)) / 300)
      if goal == "lose", do: light, else: 1 - light
    end
  end

  defp energy(_, _), do: :none

  defp ease(%{"mode" => "instant"}), do: 1
  defp ease(%{"mode" => "express"}), do: 0.5
  defp ease(_), do: 0

  # Only close names count, e.g. "Tofu" and "Tofu affumicato". A brand says
  # little about taste, because one shop brand covers unrelated products.
  defp taste(_, idx) when map_size(idx) == 0, do: {0.5, nil}

  defp taste(food, idx) do
    own = MapSet.new(words(food["name"]))

    voted =
      own
      |> Enum.flat_map(&Map.get(idx, &1, []))
      |> Enum.uniq_by(&elem(&1, 0))
      |> Enum.sort_by(&elem(&1, 0))

    similar =
      for {_, {name, words, value}} <- voted,
          s = similarity(own, words),
          s >= 0.5,
          do: {s, value, name}

    sum = Enum.sum(for {s, value, _} <- similar, do: s * value)
    total = Enum.sum(for {s, _, _} <- similar, do: s)
    mean = sum / max(total, 1)

    liked =
      if mean > 0 do
        {_, _, name} = Enum.max_by(similar, fn {s, value, name} -> {s * value, name} end)
        name
      end

    {(mean + 1) / 2, liked}
  end

  defp similarity(a, b) do
    all = MapSet.size(MapSet.union(a, b))
    if all == 0, do: 0, else: MapSet.size(MapSet.intersection(a, b)) / all
  end

  # Drop the last vowel so singular and plural forms match.
  defp words(name) do
    name
    |> String.downcase()
    |> String.split(~r/[^\p{L}]+/u, trim: true)
    |> Enum.reject(&(String.length(&1) < 4 or &1 in @generic))
    |> Enum.map(&String.replace(&1, ~r/[aeiou]$/u, ""))
  end

  # A suggestion needs a nutritional reason, not just little salt or few kcal.
  defp useful?(food), do: high_protein?(food) or source_of_fiber?(food)

  # "High protein" is 20% of energy from protein, at 4 kcal per gram.
  defp high_protein?(food) do
    protein = amount(food, "protein") || 0
    kcal = amount(food, "kcal")
    kcal != nil and protein * 4 >= kcal * 0.2 and protein >= solid(food, "protein") / 2
  end

  defp source_of_fiber?(food), do: (amount(food, "fiber") || 0) >= 3

  defp reasons(food, goal, liked) do
    kcal = amount(food, "kcal")
    salt = amount(food, "salt")

    [
      high_protein?(food) &&
        "#{number(food["protein"] / max(kcal, 1) * 100)} g di proteine ogni 100 kcal",
      source_of_fiber?(food) && "#{number(food["fiber"])} g di fibre per 100 #{food["unit"]}",
      salt && salt <= @low_salt && "poco sale",
      goal == "lose" && kcal && kcal * portion(food) <= 150 && "poche calorie",
      liked && "simile a #{liked}, che ti piace"
    ]
    |> Enum.filter(& &1)
  end

  defp cautions(food) do
    missing =
      for {key, label} <- [{"fiber", "fibre"}, {"salt", "sale"}],
          is_nil(amount(food, key)),
          do: label

    salt = amount(food, "salt")

    [
      missing != [] && "Dato mancante: #{Enum.join(missing, " e ")}",
      salt && salt > @high_salt &&
        "Molto sale: #{number(salt)} g per 100 #{food["unit"]}",
      food["estimated"] == true && "Valori stimati"
    ]
    |> Enum.filter(& &1)
  end

  # Avoid a list of ten tofu blocks or the same product in several cuts.
  defp vary(ranked) do
    {kept, _, _} =
      Enum.reduce(ranked, {[], MapSet.new(), %{}}, fn item, {kept, labels, kinds} ->
        food = item.food
        label = {food["brand"], Enum.map(~w(unit kcal protein carbs fat), &food[&1])}
        kind = List.first(words(food["name"])) || food["id"]

        if label in labels or Map.get(kinds, kind, 0) >= @per_kind do
          {kept, labels, kinds}
        else
          {[item | kept], MapSet.put(labels, label), Map.update(kinds, kind, 1, &(&1 + 1))}
        end
      end)

    Enum.reverse(kept)
  end

  defp amount(food, key) do
    value = food[key]
    if is_number(value) and value >= 0, do: value
  end

  defp target(targets, key) do
    value = targets[key]
    if is_number(value) and value > 0, do: value, else: @defaults[key]
  end

  defp solid(food, key), do: @solid[key] / portion(food)
  defp portion(%{"unit" => "ml"}), do: 2
  defp portion(_), do: 1
  defp clamp(value), do: value |> max(0) |> min(1)
  defp number(value), do: Nutrients.format(Float.round(value * 1.0, 1))
end
