defmodule Dispensa.DynamicRecipes do
  @moduledoc """
  Compose a bounded set of dishes from the shared catalogue. The kitchen
  archives only selected variants. Retired variants remain readable for
  history and ratings but never re-enter the planner through the archive.
  """
  alias Dispensa.{Planner, Stores}
  alias Dispensa.Discovery.Screen

  @per_role 4
  @per_family 12
  @templates [
    {"yogurt", [yogurt: 200, cereal: 65, fruit: 100]},
    {"bowl", [grain: 160, pulse: 140, tomato: 100, hummus: 50]}
  ]

  def expand(recipes, foods, body, stock_only \\ false) do
    archived =
      Map.new(body["recipes"], fn
        {id, %{"template" => _} = r} -> {id, %{r | "slots" => []}}
        pair -> pair
      end)

    recipes
    |> Map.reject(fn {_, r} -> r["template"] != nil end)
    |> Map.merge(archived)
    |> Map.merge(candidates(foods, body, stock_only))
  end

  def remember(body, recipe) do
    if recipe["template"] do
      update_in(body["recipes"], &Map.put_new(&1, recipe["id"], recipe))
    else
      body
    end
  end

  def candidates(foods, body, stock_only \\ false) do
    groups =
      for {id, %{"id" => id, "unit" => "g", "name" => name} = f} <- foods,
          is_binary(name),
          not Map.has_key?(body["foods"], id),
          !f["duplicate_of"],
          {role, label} <- classify(String.downcase(name)),
          eligible?(role, f),
          reduce: %{} do
        acc -> Map.update(acc, role, [{f, label}], &[{f, label} | &1])
      end

    for {template, roles} <- @templates,
        {id, parts} <- variants(template, roles, groups, body, stock_only),
        into: %{} do
      dish =
        body["recipes"][id] ||
          build(template, id, Enum.map(parts, & &1.label), Map.new(parts, &{&1.id, &1.grams}))

      {id, dish}
    end
  end

  defp variants(template, roles, groups, body, stock_only) do
    choices =
      for {role, grams} <- roles do
        Map.get(groups, role, [])
        |> Enum.map(fn {food, label} -> option(food, label, grams, body, stock_only) end)
        |> Enum.sort_by(& &1.rank)
        |> Enum.take(@per_role)
        |> Enum.with_index(&Map.put(&1, :index, &2))
      end

    combinations(choices)
    |> with_topping(template, groups, body, stock_only)
    |> Enum.filter(fn parts -> compatible?(template, Enum.map(parts, & &1.label)) end)
    |> Enum.map(fn parts -> {variant_id(template, parts), parts} end)
    |> Enum.sort_by(fn {id, parts} ->
      vote = body["recipe_ratings"][id]
      votes = [vote | Enum.map(parts, & &1.vote)]

      {Enum.any?(parts, & &1.unavailable), 1 in votes, 2 in votes, -(vote || 0),
       Enum.sum(Enum.map(parts, & &1.index)), id}
    end)
    |> Enum.uniq_by(fn {_, parts} -> Enum.map(parts, & &1.label) end)
    |> Enum.take(@per_family)
  end

  # Only the highest-ranked ready topping may double a bowl candidate.
  # Keep the plain variant even when the topping is in stock.
  defp with_topping(combinations, "bowl", groups, body, stock_only) do
    topping =
      Map.get(groups, :edamame, [])
      |> Enum.map(fn {food, label} -> option(food, label, 100, body, stock_only) end)
      |> Enum.min_by(& &1.rank, fn -> nil end)

    if topping && !topping.unavailable && topping.vote != 1 do
      extra = Map.put(topping, :index, 0)
      Enum.flat_map(combinations, fn parts -> [parts, parts ++ [extra]] end)
    else
      combinations
    end
  end

  defp with_topping(combinations, _, _, _, _), do: combinations

  # Version the preparation and base amounts, independent of seed, votes and targets.
  defp variant_id(template, parts) do
    items = Enum.map(parts, &[&1.id, &1.grams])
    digest = :crypto.hash(:sha256, Jason.encode!(items))
    "auto-#{template}-v1-" <> Base.url_encode64(digest, padding: false)
  end

  defp combinations([]), do: [[]]

  defp combinations([choices | rest]) do
    tails = combinations(rest)
    for choice <- choices, tail <- tails, do: [choice | tail]
  end

  # Rank rather than discard blocked choices here so the UI can explain a
  # gap. Planner checks eligibility again on the final rounded quantities.
  defp option(f, label, grams, body, stock_only) do
    id = f["id"]
    prefs = body["stores"]
    outside = Stores.outside?(f, prefs["preferred"])
    stock = Map.get(body["stock"], id, 0)
    vote = body["ratings"][id]
    unavailable = if stock_only, do: stock < grams, else: prefs["strict"] and outside

    rank =
      {unavailable, vote == 1, vote == 2, stock < grams, stock == 0, outside, -(vote || 0),
       -(f["added_at"] || 0), id}

    %{id: id, label: label, grams: grams, vote: vote, unavailable: unavailable, rank: rank}
  end

  # Match the role against the ingredient list too. A flavour or a marketing
  # name is insufficient, even when the underlying product is plant-based.
  @evidence %{
    yogurt: ~r/\bsoia\b/iu,
    cereal: ~r/\b(avena|frumento|orzo|segale|farro|riso|mais)\b/iu,
    fruit: ~r/\b(banana|mela|lamponi)\b/iu,
    grain: ~r/\b(quinoa|basmati|riso)\b/iu,
    pulse: ~r/\b(ceci|lenticchie)\b/iu,
    tomato: ~r/\bpomodor(i|ini)\b/iu,
    edamame: ~r/\b(soia|edamame)\b/iu,
    hummus: ~r/\bceci\b/iu
  }

  defp eligible?(role, f) do
    is_binary(f["source"]) and f["source"] != "" and
      is_binary(f["ingredients"]) and Regex.match?(@evidence[role], f["ingredients"]) and
      not Regex.match?(
        ~r/\b(da cuocere|consumare previa cottura|non consumare crud\w*)\b/iu,
        f["ingredients"]
      ) and
      Screen.valid_macros?(f) and Planner.suggestible_food?(f["id"], f)
  end

  defp compatible?("yogurt", [base, cereal, _]) do
    not (String.contains?(base, ["mango", "frutti di bosco"]) and
           String.contains?(cereal, ["cacao", "cioccolato", "caffè"]))
  end

  defp compatible?("bowl", _), do: true

  # Narrow, ready-to-eat forms only. A mention in the ingredient list
  # alone says nothing about preparation, texture or flavour.
  defp classify(name) do
    cond do
      name =~
          ~r/\b(secc\w*|disidratat\w*|polvere|crud\w*|surgelat\w*|salat\w*|da cuocere|da bere|preparato)\b/u ->
        []

      name =~
          ~r/^(soia fermentata|yogurt (?:di |alla )?soia)(?: (?:bianc[oa]|naturale|al naturale|alla vaniglia|al mango|ai mirtilli|ai frutti di bosco|senza zuccheri))?$/u ->
        [{:yogurt, name}]

      name =~ ~r/^(granola|cruesli|muesli)\b/u ->
        [{:cereal, name}]

      name in ["banana", "banana senza buccia"] ->
        [{:fruit, "banana"}]

      name in ["mela", "lamponi freschi"] ->
        [{:fruit, name}]

      name in ["pomodorini", "pomodorini freschi"] ->
        [{:tomato, "pomodorini"}]

      name =~ ~r/^(quinoa|basmati|riso basmati)\b.*\b(pront[oa]|al vapore|cott[oa])\b/u ->
        [{:grain, if(String.starts_with?(name, "quinoa"), do: "quinoa", else: "basmati")}]

      name =~
          ~r/^(i pronti, )?(ceci|lenticchie)\b.*\b(al vapore|in lattina|in scatola|lessat[ie]|cott[ie])\b/u ->
        [{:pulse, if(String.contains?(name, "lenticchie"), do: "lenticchie", else: "ceci")}]

      name in ["edamame al vapore", "edamame in lattina, sgocciolati"] ->
        [{:edamame, "edamame"}]

      name =~ ~r/^hummus(?: cremoso)? (?:classico|di ceci|con barbabietola|piccante)\b/u ->
        [{:hummus, name}]

      true ->
        []
    end
  end

  defp build(template, id, labels, items) do
    {name, slots, minutes, steps} = instructions(template, labels)

    %{
      "id" => id,
      "template" => template,
      "name" => name,
      "slots" => slots,
      "items" => items,
      "mode" => "instant",
      "minutes" => minutes,
      "total" => minutes,
      "steps" => steps,
      "pizza" => false
    }
  end

  defp instructions("yogurt", [base, cereal, fruit]) do
    prep =
      case fruit do
        "banana" -> "Sbuccia la banana e tagliala a rondelle."
        "mela" -> "Lava la mela, elimina il torsolo e tagliala a dadini."
        _ -> "Sciacqua delicatamente i lamponi e asciugali."
      end

    {"#{String.capitalize(base)}, #{cereal} e #{fruit}", ["breakfast"], 3,
     [
       prep,
       "Versa la base di soia in una ciotola, distribuisci la frutta e aggiungi i cereali solo al momento di servire."
     ]}
  end

  defp instructions("bowl", [grain, pulse, _, hummus | extra]) do
    legumes = if extra == [], do: pulse, else: "#{pulse}, edamame"

    {"Bowl di #{grain}, #{legumes} e #{hummus}", ["lunch", "dinner"], 5,
     [
       "Usa #{grain} e legumi già cotti. Sgocciola i legumi e sgrana il cereale con una forchetta.",
       "Lava e taglia i pomodorini. Ammorbidisci l’hummus con poca acqua e mescolalo ai legumi. Servi sul cereale con i pomodorini."
     ]}
  end
end
