defmodule Dispensa.Culinary.Neighbors do
  @moduledoc """
  Suggest comparable shared catalogue products for offline culinary review.
  Scores express similarity and have no authority over menu eligibility.
  """
  alias Dispensa.{Bands, Finder, Planner}
  alias Dispensa.Discovery.Screen

  @common ~w(a al alla alle allo con da dal dei del della delle di e ed gli i il in la le lo o per un una bio biologico biologica prodotto ingredients ingredienti traces contiene contain g kg ml cl)
  @macro_fields ~w(kcal protein carbs fat)
  @posting_limit 500

  @doc "Build a searchable index of products with an existing eligible role."
  def build(foods) do
    bands = Bands.index(foods)

    entries =
      for {id, food} <- foods,
          not String.starts_with?(id, "my-"),
          %{eligible: true, role: role} <- [bands[id]],
          is_atom(role) and not is_nil(role),
          Planner.suggestible_food?(id, food),
          into: %{} do
        {id, Map.put(features(food), :role, role)}
      end

    postings =
      Enum.reduce(entries, %{}, fn {id, entry}, acc ->
        Enum.reduce(keys(entry), acc, fn key, buckets ->
          Map.update(buckets, key, [id], &[id | &1])
        end)
      end)

    %{entries: entries, postings: postings}
  end

  @doc "Return up to three similar products, with supporting evidence and conflicts."
  def suggest(index, food) do
    query = features(food)

    if String.starts_with?(food["id"] || "", "my-") do
      []
    else
      query
      |> keys()
      |> Enum.flat_map(fn key ->
        ids = Map.get(index.postings, key, [])
        if length(ids) <= @posting_limit, do: ids, else: []
      end)
      |> Enum.uniq()
      |> Enum.reject(&(&1 == food["id"]))
      |> Enum.flat_map(fn id -> compare(query, index.entries[id], id) end)
      |> Enum.sort_by(&{-&1.score, &1.id})
      |> Enum.take(3)
    end
  end

  @doc "Mask a deterministic sample by barcode, then measure agreement with the catalog roles."
  def benchmark(foods) do
    {held, reference} =
      Enum.split_with(foods, fn {id, f} ->
        :erlang.phash2(f["barcode"] || id, 50) == 0
      end)

    index = build(Map.new(reference))

    results =
      for {id, f} <- held,
          not String.starts_with?(id, "my-"),
          info = Bands.info(f),
          info.eligible,
          Planner.suggestible_food?(id, f) do
        # Retrieval never sees the expected assignment. Remove the whole
        # held-out barcode group from the index, including any aliases.
        hits = suggest(index, Map.drop(f, ~w(roles band menu_form)))
        roles = Keyword.keys(info.roles)
        safe = Enum.filter(hits, &(&1.conflicts == []))

        %{
          id: id,
          roles: roles,
          candidates: Enum.map(hits, & &1.role),
          top: match?([_ | _], safe) and hd(safe).role in roles,
          any: Enum.any?(safe, &(&1.role in roles)),
          suggested: safe != []
        }
      end

    %{
      sample: length(results),
      suggested: Enum.count(results, & &1.suggested),
      first: Enum.count(results, & &1.top),
      top_three: Enum.count(results, & &1.any)
    }
  end

  defp features(food) do
    name = food["name"] || ""
    ingredients = food["ingredients"] || ""

    categories =
      (food["off_categories"] || []) ++
        String.split(food["retail_category"] || "", ~r/\s*\|\s*/, trim: true)

    %{
      name: tokens(name),
      ingredients: tokens(ingredients),
      # Keep numbers and their order for this stronger comparison. Missing lists
      # must never count as an exact match.
      formula: Finder.words(ingredients) |> Enum.join(" "),
      categories: MapSet.new(categories, &Finder.plain/1),
      category_words: tokens(Enum.join(categories, " ")),
      macros: Map.take(food, @macro_fields),
      unit: food["unit"],
      basis: food["weight_basis"],
      cooking: Screen.requires_cooking?(food),
      state: state(name, categories),
      alcohol: alcohol(name, categories)
    }
  end

  defp tokens(text) do
    text
    |> Finder.words()
    |> Enum.reject(&(&1 in @common or not String.match?(&1, ~r/^\p{L}{3,}$/u)))
    |> MapSet.new(&(Finder.stem(&1) || &1))
  end

  defp keys(entry) do
    fields = [:name, :ingredients, :categories, :category_words]
    words = for field <- fields, value <- Map.fetch!(entry, field), do: {field, value}
    if entry.formula == "", do: words, else: [{:formula, entry.formula} | words]
  end

  defp compare(query, other, id) do
    names = similarity(query.name, other.name)
    ingredients = similarity(query.ingredients, other.ingredients)

    categories =
      max(
        similarity(query.categories, other.categories),
        similarity(query.category_words, other.category_words)
      )

    exact = query.formula != "" and query.formula == other.formula
    macros = nutrition_similarity(query, other)
    conflicts = conflicts(query, other)

    evidence =
      for {supported, label} <- [
            {exact, "ingredienti identici"},
            {ingredients >= 0.4 and not exact, "ingredienti simili"},
            {names >= 0.35, "denominazione simile"},
            {categories >= 0.4, "categorie simili"},
            {not is_nil(macros) and macros >= 0.75, "valori nutrizionali simili"}
          ],
          supported,
          do: label

    # A numerical resemblance alone cannot name the culinary form. Conflicts
    # remain visible even for identical ingredient lists (e.g. beer and 0.0%).
    score = 0.40 * ingredients + 0.30 * names + 0.19 * categories + 0.11 * (macros || 0)
    score = score + if(exact, do: 0.12, else: 0)

    if score >= 0.27 and (exact or ingredients >= 0.4 or names >= 0.35 or categories >= 0.4) do
      [
        %{
          id: id,
          role: other.role,
          score: Float.round(max(0.0, min(1.0, score) - 0.12 * length(conflicts)), 4),
          evidence: evidence,
          conflicts: conflicts
        }
      ]
    else
      []
    end
  end

  defp similarity(a, b) do
    union = MapSet.size(MapSet.union(a, b))
    if union == 0, do: 0.0, else: MapSet.size(MapSet.intersection(a, b)) / union
  end

  defp nutrition_similarity(a, b) do
    if a.unit == b.unit and a.unit in ["g", "ml"] and
         Enum.all?(@macro_fields, &(is_number(a.macros[&1]) and is_number(b.macros[&1]))) do
      distances =
        for field <- @macro_fields do
          x = a.macros[field]
          y = b.macros[field]
          abs(x - y) / max(max(x, y), if(field == "kcal", do: 20, else: 2))
        end

      1.0 - Enum.sum(distances) / length(distances)
    end
  end

  defp conflicts(a, b) do
    for {left, right, label} <- [
          {a.unit, b.unit, "unità diversa"},
          {a.basis, b.basis, "base di peso diversa o da verificare"},
          {a.cooking, b.cooking, "cottura obbligatoria diversa"},
          {a.state, b.state, "stato del prodotto diverso o da verificare"},
          {a.alcohol, b.alcohol, "presenza di alcol diversa o da verificare"}
        ],
        left != right,
        do: label
  end

  defp state(name, categories) do
    text = Finder.plain(Enum.join([name | categories], " "))

    cond do
      text =~ ~r/\b(surgelat\w*|congelat\w*|frozen)\b/u -> :frozen
      text =~ ~r/\b(essiccat\w*|disidratat\w*|secc[hoaie]+|dried|dehydrated|dry)\b/u -> :dry
      text =~ ~r/\b(precott\w*|cotte?|cotti|cooked|pront\w*|ready.to.eat)\b/u -> :ready
      text =~ ~r/\b(crud\w*|raw|fresc\w*|fresh)\b/u -> :raw_or_fresh
      true -> nil
    end
  end

  defp alcohol(name, categories) do
    text = Finder.plain(Enum.join([name | categories], " "))

    cond do
      text =~ ~r/\b(analcolic\w*|dealcohol\w*|alcohol.free|non.alcoholic|0[,.]0\s*%?)\b/u ->
        :alcohol_free

      text =~
          ~r/\b(birra|birre|beer|beers|lager|vino|wine|wines|whisky|vodka|spirits|alcoholic.beverages)\b/u ->
        :possible_alcohol

      true ->
        nil
    end
  end
end
