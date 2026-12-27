defmodule Dispensa.Coverage do
  @moduledoc """
  The real recipes as a check of the automatic menus.

  The list of recipes is private. What enters the repository are counts: how many
  recipes hold a food, and how many hold two foods together. No title, site or link.
  `scripts/coverage.exs` and `coverage_test.exs` compare them with the scores of the
  pairings and with the dishes that simulated weeks propose.
  """
  alias Dispensa.{Bands, Kitchen, Kitchens, Pairings, Planner, Plates}

  @fixture "test/fixtures/food_pairs.tsv"

  # Recipes do not tell these apart from the plainer food.
  @same %{"pasta di legumi" => "pasta", "riso al curry" => "riso", "tofu alle erbe" => "tofu"}
  # Almost everything takes them: they say nothing about the rest of a dish.
  @dressing ~w(olio limone semi)
  # A food that few recipes name, such as a plant burger, proves nothing by its absence.
  @known_food 10

  def fixture, do: @fixture
  def food(name), do: Map.get(@same, name, name)

  @doc "Counts of the savoury plates and salads of the list, records marked partial aside."
  def count(records) do
    dishes =
      for %{"kind" => kind, "taste" => "savoury"} = r <- records,
          kind in ~w(piatto insalata),
          r["partial"] != true,
          do: r["forms"] |> Enum.map(&food/1) |> Enum.uniq() |> Enum.sort()

    %{
      recipes: length(dishes),
      foods: dishes |> List.flatten() |> Enum.frequencies(),
      pairs: Enum.frequencies(for d <- dishes, a <- d, b <- d, a < b, do: {a, b})
    }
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
        families =
          for {id, _} <- Kitchen.items(meal, known),
              family = Bands.info(foods[id]).family,
              uniq: true,
              do: food(family)

        %{
          id: meal["id"],
          name: known[meal["id"]]["name"],
          foods: families |> Enum.uniq() |> Enum.sort()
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
