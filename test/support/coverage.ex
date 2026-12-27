defmodule Dispensa.Coverage do
  @moduledoc """
  The real recipes as a check of the automatic menus.

  The list of recipes is private. What enters the repository are counts: how many
  recipes hold a food, and how many hold two foods together. No title, site or link.
  `scripts/coverage.exs` and `coverage_test.exs` compare them with the scores of the
  pairings and with the dishes that simulated weeks propose.

  Recipes with amounts also say how much: how many grams of a food go with one gram
  of another, and of everything else in the dish. Grams are those of the recipes:
  dry pasta, rice and grains, cooked legumes.
  """
  alias Dispensa.{Bands, Kitchen, Kitchens, Pairings, Planner, Plates}
  alias Dispensa.Cookbook.Doses

  @fixture "test/fixtures/food_pairs.tsv"

  # Recipes do not tell these apart from the plainer food.
  @same %{"pasta di legumi" => "pasta", "riso al curry" => "riso", "tofu alle erbe" => "tofu"}
  # Almost everything takes them: they say nothing about the rest of a dish.
  @dressing ~w(olio limone semi)
  @ratios "test/fixtures/food_ratios.tsv"
  # Fewer recipes than these say nothing about a proportion.
  @measured 12
  # The other side of a share: all that is on the plate beside the food.
  @rest "*"
  # A plate is odd this far beyond nine recipes in ten.
  @margin 1.5
  # Under these grams a vegetable beside another one is a pinch, not a serving.
  @serving 40

  # A food that few recipes name, such as a plant burger, proves nothing by its absence.
  @known_food 10

  def fixture, do: @fixture
  def ratios_fixture, do: @ratios
  def food(name), do: Map.get(@same, name, name)

  @doc "Counts of the savoury plates and salads of the list, records marked partial aside."
  def count(records) do
    dishes =
      for r <- savoury(records),
          do: r["forms"] |> Enum.map(&food/1) |> Enum.uniq() |> Enum.sort()

    %{
      recipes: length(dishes),
      foods: dishes |> List.flatten() |> Enum.frequencies(),
      pairs: Enum.frequencies(for d <- dishes, a <- d, b <- d, a < b, do: {a, b})
    }
  end

  defp savoury(records) do
    for %{"kind" => kind, "taste" => "savoury"} = r <- records,
        kind in ~w(piatto insalata),
        r["partial"] != true,
        do: r
  end

  @doc """
  For every two foods in enough recipes with amounts, `{a, b} => {n, p10, median, p90}`
  of the grams of `a` for one of `b`, with `a` before `b`. `{a, "*"}` is the same for
  the grams of `a` against all the others together.
  """
  def ratios(records) do
    values =
      for r <- savoury(records), grams = weighed(r), {a, g} <- grams, reduce: %{} do
        acc ->
          rest = Enum.sum(Map.values(grams)) - g
          acc = if rest > 0, do: seen(acc, {a, @rest}, g / rest), else: acc

          Enum.reduce(grams, acc, fn {b, h}, acc ->
            if a < b, do: seen(acc, {a, b}, g / h), else: acc
          end)
      end

    for {key, list} <- values, (n = length(list)) >= @measured, into: %{} do
      sorted = list |> Enum.sort() |> List.to_tuple()
      at = fn q -> elem(sorted, round(q * (n - 1))) end
      {key, {n, at.(0.1), at.(0.5), at.(0.9)}}
    end
  end

  defp seen(acc, key, value), do: Map.update(acc, key, [value], &[value | &1])

  # A food named by two forms counts once, and only when both have an amount.
  defp weighed(%{"amounts" => %{} = amounts, "forms" => forms}) do
    for {food, forms} <- Enum.group_by(Enum.uniq(forms), &food/1),
        Enum.all?(forms, &is_number(amounts[&1])),
        into: %{},
        do: {food, Enum.sum(Enum.map(forms, &amounts[&1]))}
  end

  defp weighed(_), do: %{}

  def write_ratios(ratios, path \\ @ratios) do
    rows =
      for {{a, b}, {n, low, middle, high}} <- Enum.sort(ratios),
          do: Enum.join([a, b, n | Enum.map([low, middle, high], &digits/1)], "\t") <> "\n"

    File.write!(path, [
      "# Proporzioni in grammi nelle ricette salate: a, b, ricette, a/b al 10%, mediana, 90%.\n",
      "# Con * al posto di b: a sul resto del piatto. Pasta e cereali secchi, legumi cotti.\n",
      "# Si rigenera con: scripts/coverage.exs ricette.json --update\n",
      rows
    ])
  end

  defp digits(x), do: :erlang.float_to_binary(x * 1.0, [:short])

  def read_ratios(path \\ @ratios) do
    for line <- File.stream!(path), not String.starts_with?(line, "#"), into: %{} do
      [a, b, n, low, middle, high] = line |> String.trim_trailing("\n") |> String.split("\t")
      [low, middle, high] = Enum.map([low, middle, high], &(&1 |> Float.parse() |> elem(0)))
      {{a, b}, {String.to_integer(n), low, middle, high}}
    end
  end

  @doc """
  The proportions of the proposed dishes that are far from those of the recipes: two
  foods against each other, and a condiment against the rest of the plate. One row for
  each food, or two, and direction, with the plate in the middle of those found.

  What the owner of the recipes chooses is not looked for: less pasta and rice than
  the sites with more vegetables and protein, and as little condiment as one likes.
  Two vegetables share a plate as a serving and a half, each with its own dose.
  """
  def disproportionate(dishes, ratios, margin \\ @margin) do
    found =
      for d <- dishes,
          {key, value} <- proportions(d),
          {_, low, _, high} <- [ratios[key]],
          way = way(value, low / margin, high * margin),
          not chosen?(d, key, way),
          do: {{key, way}, value, d}

    rows =
      for {{{a, b}, way} = key, cases} <-
            Enum.group_by(found, &elem(&1, 0)) do
        sorted = Enum.sort_by(cases, &elem(&1, 1))
        {_, value, dish} = Enum.at(sorted, div(length(sorted), 2))
        {n, low, middle, high} = ratios[{a, b}]

        %{
          key: key,
          a: a,
          b: b,
          way: way,
          times: length(cases),
          value: value,
          band: {low, middle, high},
          recipes: n,
          grams: dish.grams,
          names: Enum.map(cases, fn {_, _, d} -> d.name end)
        }
      end

    Enum.sort_by(rows, &{-&1.times, &1.key})
  end

  defp way(value, low, _) when value < low, do: :little
  defp way(value, _, high) when value > high, do: :much
  defp way(_, _, _), do: nil

  # A condiment has no share of its own to be too small. Against another food only
  # too much of it counts, and two condiments are judged each by its share.
  defp chosen?(%{bands: bands}, {a, @rest}, way), do: way == :little or bands[a] != "T"

  defp chosen?(%{bands: bands, grams: grams}, {a, b}, way) do
    {less, more} = if way == :little, do: {a, b}, else: {b, a}

    cond do
      bands[less] == "T" -> true
      # Little pasta beside plenty of the rest.
      bands[less] == "B" -> bands[more] in ["V", "P"]
      bands[a] == "V" and bands[b] == "V" -> grams[less] >= @serving
      true -> false
    end
  end

  defp proportions(%{grams: grams}) do
    pairs = for {a, g} <- grams, {b, h} <- grams, a < b, do: {{a, b}, g / h}
    total = Enum.sum(Map.values(grams))
    shares = for {a, g} <- grams, total > g, do: {{a, @rest}, g / (total - g)}
    pairs ++ shares
  end

  @doc "One line each, sorted, so that a new list of recipes gives a readable diff."
  def write(counts, path \\ @fixture) do
    names = counts.foods |> Map.keys() |> Enum.sort()

    pairs =
      for a <- names,
          b <- names,
          a < b,
          observed(counts, a, b) >= 1 or expected(counts, a, b) >= 4,
          do: "#{a}\t#{b}\t#{observed(counts, a, b)}\n"

    File.write!(path, [
      "# Ricette salate (piatti e insalate): totale, per alimento, per coppia di alimenti.\n",
      "# Si rigenera con: scripts/coverage.exs ricette.json --update\n",
      "#{counts.recipes}\n",
      for(a <- names, do: "#{a}\t#{counts.foods[a]}\n"),
      pairs
    ])
  end

  def read(path \\ @fixture) do
    path
    |> File.stream!()
    |> Enum.reject(&String.starts_with?(&1, "#"))
    |> Enum.reduce(%{recipes: 0, foods: %{}, pairs: %{}}, fn line, counts ->
      case line |> String.trim_trailing("\n") |> String.split("\t") do
        [n] -> %{counts | recipes: String.to_integer(n)}
        [a, n] -> put_in(counts.foods[a], String.to_integer(n))
        [a, b, n] -> put_in(counts.pairs[{a, b}], String.to_integer(n))
      end
    end)
  end

  def observed(counts, a, b), do: Map.get(counts.pairs, Pairings.key(a, b), 0)

  @doc "How many recipes would hold both foods by chance alone."
  def expected(counts, a, b),
    do: Map.get(counts.foods, a, 0) * Map.get(counts.foods, b, 0) / max(counts.recipes, 1)

  @doc "The products a composed plate can use, by food."
  def kinds(foods) do
    for {id, info} <- Bands.index(foods),
        info.eligible,
        info.band in ~w(P V B T U),
        Plates.role?(info.role),
        Planner.suggestible_food?(id, foods[id]),
        reduce: %{} do
      acc -> Map.update(acc, food(info.family), [info], &[info | &1])
    end
  end

  def holds?(kinds, a, b, table),
    do: Enum.any?(for x <- kinds[a] || [], y <- kinds[b] || [], do: Plates.together?(x, y, table))

  @doc "Pairs that recipes hold often, as `{times, a, b}`."
  def common(counts, kinds) do
    rows =
      for {{a, b}, n} <- counts.pairs,
          n >= 10,
          n >= 1.3 * expected(counts, a, b),
          is_map_key(kinds, a) and is_map_key(kinds, b),
          do: {n, a, b}

    Enum.sort(rows, :desc)
  end

  @doc "Common pairs that no composed plate can hold, with the reason."
  def unheld(counts, kinds, table) do
    for {n, a, b} <- common(counts, kinds), not holds?(kinds, a, b, table) do
      why = if Pairings.score(table, a, b) <= -2, do: :clash, else: :no_plate
      {n, a, b, why}
    end
  end

  @doc "Pairs that the scores favour and hardly anybody cooks, as `{a, b, expected, observed, score}`."
  def favoured(counts, table),
    do: judged(counts, table, fn e, o, score -> score >= 1 and e >= 6 and o <= 0.3 * e end)

  @doc "Pairs that the scores avoid and people cook."
  def avoided(counts, table),
    do: judged(counts, table, fn e, o, score -> score <= -1 and o >= 8 and o >= e end)

  defp judged(counts, table, odd?) do
    rows =
      for {{a, b}, score} <- table,
          a2 = food(a),
          b2 = food(b),
          # A food counted under another name is judged once, by that name.
          a == a2 and b == b2,
          e = expected(counts, a, b),
          o = observed(counts, a, b),
          odd?.(e, o, score),
          do: {a, b, e, o, score}

    Enum.sort_by(rows, fn {a, b, e, _, _} -> {-e, a, b} end)
  end

  @doc """
  The lunches and dinners of one composed week for a made-up person with nothing at
  home. `change` is the answers of the consultation that differ from the usual ones.
  """
  def week(change, seed, %Date{} = monday, foods, recipes) do
    week = Date.to_iso8601(monday)
    {minutes, change} = Map.pop(change, "minutes")

    modes =
      for day <- 0..6, slot <- ~w(lunch dinner), minutes != nil, into: %{} do
        {Kitchen.key({day, slot}), minutes}
      end

    body =
      Kitchen.initial()
      |> Kitchens.planned(change, monday, Kitchens.fields())
      |> put_in(["weeks", week], %{"meals" => %{}, "modes" => modes, "seed" => seed})
      |> Kitchen.fill_missing(week, foods, recipes, monday)

    known = Map.merge(recipes, body["recipes"])

    dishes =
      for {key, meal} <- Enum.sort(Kitchen.meals(body, week)),
          String.ends_with?(key, ["lunch", "dinner"]) do
        pieces =
          for {id, qty} <- Kitchen.items(meal, known) do
            info = Bands.info(foods[id])
            # As a recipe would weigh it.
            {food(info.family), info, qty / Doses.told(1.0, foods[id], info)}
          end

        grams =
          Enum.reduce(pieces, %{}, fn {food, _, g}, acc -> Map.update(acc, food, g, &(&1 + g)) end)

        %{
          id: meal["id"],
          name: known[meal["id"]]["name"],
          foods: grams |> Map.keys() |> Enum.sort(),
          grams: grams,
          bands: Map.new(pieces, fn {food, info, _} -> {food, info.band} end)
        }
      end

    # A dinner cooked twice is one proposal.
    Enum.uniq_by(dishes, & &1.id)
  end

  @doc """
  Pairs proposed again and again that recipes, having both foods often, hardly join.
  `least` is how many recipes chance alone would give: with few, one more or less is luck.
  """
  def absurd(dishes, counts, least \\ 5) do
    proposed =
      for d <- dishes, a <- d.foods, b <- d.foods, a < b, reduce: %{} do
        acc -> Map.update(acc, {a, b}, [d.name], &[d.name | &1])
      end

    rows =
      for {{a, b}, names} <- proposed,
          length(names) >= 2,
          e = expected(counts, a, b),
          e >= least,
          o = observed(counts, a, b),
          o <= 0.2 * e,
          do: %{a: a, b: b, times: length(names), expected: e, observed: o, names: names}

    Enum.sort_by(rows, &{-&1.times, &1.a, &1.b})
  end

  @doc """
  A dish for every two foods with a proportion that a plate can hold, each in the middle
  of its usual servings. The weeks show only the doses that the search kept: these show
  every dose, also in the plates made with what is at home.
  """
  def usual_pairs(foods, ratios, table) do
    servings =
      for {id, info} <- Bands.index(foods),
          info.eligible,
          Plates.role?(info.role),
          Planner.suggestible_food?(id, foods[id]) do
        sizes = Plates.sizes(foods[id], info)
        grams = Enum.sum(sizes) / length(sizes) / Doses.told(1.0, foods[id], info)
        {food(info.family), grams, info}
      end

    # The product in the middle speaks for its food.
    usual =
      for {food, list} <- Enum.group_by(servings, &elem(&1, 0)), into: %{} do
        {food, list |> Enum.sort_by(&elem(&1, 1)) |> Enum.at(div(length(list), 2))}
      end

    kinds = kinds(foods)

    for {a, b} <- Map.keys(ratios), b != @rest, holds?(kinds, a, b, table) do
      {_, g, x} = usual[a]
      {_, h, y} = usual[b]

      %{
        name: "#{a} e #{b}",
        grams: %{a => g, b => h},
        bands: %{a => x.band, b => y.band}
      }
    end
  end

  @doc "Common pairs that a plate can hold and that no proposed dish has."
  def missing(dishes, counts, kinds, table) do
    seen = MapSet.new(for d <- dishes, a <- d.foods, b <- d.foods, a < b, do: {a, b})

    for {n, a, b} <- common(counts, kinds),
        not MapSet.member?(seen, {a, b}),
        holds?(kinds, a, b, table),
        do: {n, a, b}
  end

  @doc "Dishes in which no two foods, dressings aside, are ever in the same recipe."
  def unseen(dishes, counts) do
    rows =
      for d <- dishes,
          main =
            Enum.filter(d.foods -- @dressing, &(Map.get(counts.foods, &1, 0) >= @known_food)),
          length(main) >= 2,
          Enum.all?(for(a <- main, b <- main, a < b, do: observed(counts, a, b)), &(&1 == 0)),
          do: {main, d.name}

    rows
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.sort_by(fn {main, names} -> {-length(names), main} end)
  end
end
