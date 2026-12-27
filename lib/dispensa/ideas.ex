defmodule Dispensa.Ideas do
  @moduledoc """
  The book of ideas: lunches and dinners written as a cook would, in
  `priv/ideas.json`, and filled with the products this person can find.

  `Dispensa.Menu` composes plates from pairs that go well together. An idea is a
  whole dish, with its own name, steps and seasoning. Each ingredient names one
  product, which comes first when it is in the shops of the person. When it is
  not, another product of the same kind takes its place:

  * the same family and the same role, or one of `roles`;
  * with `like`, a name that contains one of those words. A cream of olives is
    not replaced by a cream of artichokes, though the family is the same.

  A vegetable can have others in its place, in `or`. Each one brings its words for
  the name and the steps: `called`, `the` and `do`, written there as `{called}`,
  `{the}` and `{do}`. Who does not eat fennel finds the same dish with broccoli.

  Besides the book there are the dishes written by function, see
  `Dispensa.Schemes`: hundreds of combinations, of which a menu sees a few at a
  time. They follow the same rules, take their words from the products on the
  plate, and their time from what each product needs.

  An ingredient without a known shop is not enough: when nothing else fits and it
  is not at home, the idea stays out. The rules of every proposal hold: vegan
  screen, votes of "Mai", foods avoided in the plan, strict shops, season.
  """
  alias Dispensa.{Bands, Equivalents, Finder, Kitchen, Pairings, Plan, Planner, Plates}
  alias Dispensa.{Schemes, Season, Stock, Stores}

  @prefix "idea-"
  @unknown "Altro"

  @doc "The ideas as they are written."
  def all do
    key = {__MODULE__, :all}

    case :persistent_term.get(key, nil) do
      nil ->
        ideas =
          :dispensa
          |> Application.app_dir("priv/ideas.json")
          |> File.read!()
          |> Jason.decode!()

        :persistent_term.put(key, ideas)
        ideas

      ideas ->
        ideas
    end
  end

  @doc "Whether a recipe comes from this book."
  def idea?(%{"template" => @prefix <> _}), do: true
  def idea?(_), do: false

  @doc """
  The ideas this kitchen can cook, by recipe ID, and the votes to weigh them. A
  vote belongs to the idea, whatever the brands on the plate were that day.
  `foods` are the products to choose from, `opts` those of `Dispensa.Menu`.

  With strict shops, what is left at home of a product from elsewhere cannot be
  bought again, and other meals may need it. The idea then comes a second time
  with products to buy in its place, and the menu takes the one it can serve.
  """
  def candidates(body, foods, opts) do
    kitchen = kitchen(body, foods, opts)
    votes = votes(body)

    ideas = Enum.filter(all(), &allowed?(&1, votes, body))
    schemes = for {_, idea} <- Schemes.all(), allowed?(idea, votes, body), do: idea

    # Matching products depend on the model, roles and name filter. Portions
    # and turns belong to the individual ingredient, even for the same model.
    models =
      for idea <- ideas ++ schemes,
          item <- idea["items"],
          c <- choices(item),
          uniq: true,
          do: model(c)

    kitchen = Map.put(kitchen, :shelf, Map.new(models, &{&1, offered(&1, kitchen)}))
    book = for idea <- ideas, do: {idea, fillings(idea["items"], kitchen)}

    recipes =
      for {idea, fillings} <- book ++ by_function(votes, schemes, kitchen),
          items <- fillings,
          do: {idea |> recipe(items, foods) |> at_home(kitchen), votes[idea["id"]]}

    {Map.new(recipes, fn {r, _} -> {r["id"], r} end),
     for({r, vote} <- recipes, vote, into: %{}, do: {r["id"], vote})}
  end

  defp allowed?(idea, votes, body), do: votes[idea["id"]] != 1 and not avoided?(idea, body)

  # The dishes written by function are too many for one menu. Each scheme gives
  # a few, about different foods, among those that these shops can fill: which
  # ones changes with the menu. The dishes the person likes always come.
  @per_scheme 2
  defp by_function(votes, usable, kitchen) do
    {liked, others} = Enum.split_with(usable, &(votes[&1["id"]] in [4, 5]))

    kitchen = Map.put(kitchen, :table, Pairings.table())

    turns =
      others
      |> Enum.group_by(& &1["scheme"])
      |> Enum.flat_map(fn {_, ideas} ->
        ideas
        |> Enum.group_by(& &1["about"])
        |> Enum.sort_by(&:erlang.phash2({kitchen.seed, elem(&1, 0)}))
        |> Stream.flat_map(fn {_, ideas} -> first_filled(ideas, kitchen) end)
        |> Enum.take(@per_scheme)
      end)

    for(idea <- liked, do: {idea, fill_scheme(idea, kitchen)}) ++ turns
  end

  defp first_filled(ideas, kitchen) do
    ideas
    |> Enum.sort_by(&:erlang.phash2({kitchen.seed, &1["id"]}))
    |> Enum.find_value([], fn idea ->
      case fill_scheme(idea, kitchen) do
        [] -> nil
        found -> [{idea, found}]
      end
    end)
  end

  # The open places of two dishes do not turn together.
  defp fill_scheme(idea, kitchen) do
    kitchen = %{kitchen | seed: {kitchen.seed, idea["id"]}}

    brief =
      if without = idea["brief"]["without"],
        do: idea["items"] |> Enum.reject(&(&1["slot"] == without)) |> fillings(kitchen),
        else: []

    fillings(idea["items"], kitchen) ++ brief
  end

  @doc """
  Whether the person refused the idea of this recipe, with any brands, or avoids
  something in its directions.
  """
  def refused?(body, recipe) do
    idea?(recipe) and (votes(body)[recipe["template"]] == 1 or avoided?(recipe, body))
  end

  # Garlic and spices are in the directions, not among the products.
  defp avoided?(idea, body) do
    Plan.mentions?(
      [idea["name"] | (idea["seasoning"] || []) ++ idea["steps"]],
      body["plan"]["avoid"]
    )
  end

  @doc """
  The same idea with one product in the place of another of the same kind, or nil
  when the dish is not an idea any more: something was added, or taken away, or
  replaced by a different food.
  """
  def change(recipe, before, items, foods) do
    with true <- idea?(recipe),
         %{} = idea <- find(recipe),
         [old] <- Map.keys(before) -- Map.keys(items),
         [new] <- Map.keys(items) -- Map.keys(before),
         %{} = wanted <- wanted(idea, foods, foods[old]),
         true <- is_map(foods[new]) and choice(wanted, foods[new]) != nil do
      recipe(idea, items, foods)
    else
      _ -> nil
    end
  end

  @doc "Alternative brands for a meal, sharing the same kitchen family index."
  def alternative_lists(recipe, items, ids, body, foods, opts) do
    if ids != [] and idea?(recipe) do
      opts = Map.put(opts, :families, families(foods))

      for id <- ids,
          choices = alternatives(recipe, items, id, body, foods, opts),
          choices != [],
          into: %{},
          do: {id, [id | choices]}
    else
      %{}
    end
  end

  @doc """
  The other products that keep the idea when they take the place of `id`: first
  one of each vegetable that can stand there, then the other brands. One with a
  known shop comes before one without. `opts.minutes` is the time of the meal.
  """
  def alternatives(recipe, items, id, body, foods, opts, count \\ 6) do
    with true <- idea?(recipe),
         %{} = idea <- find(recipe),
         %{} = wanted <- wanted(idea, foods, foods[id]) do
      kitchen = kitchen(body, foods, opts)

      kitchen =
        if Schemes.scheme?(idea["id"]),
          do: Map.put(kitchen, :table, Pairings.table()),
          else: kitchen

      rest = Map.delete(items, id)

      wanted
      |> options(kitchen)
      |> Enum.reject(&is_map_key(items, &1.id))
      |> Enum.filter(&suits?(&1, rest, kitchen))
      |> Enum.filter(&in_time?(idea, items, id, &1.id, foods, opts[:minutes]))
      |> Enum.sort_by(&{not &1.found, rank(&1)})
      |> others_first(choice(wanted, foods[id]))
      |> Enum.take(count)
      |> Enum.map(& &1.id)
    else
      _ -> []
    end
  end

  # A dish already longer than the meal must not get any longer.
  defp in_time?(_, _, _, _, _, nil), do: true

  defp in_time?(idea, items, old, new, foods, limit) do
    {_, now} = time(idea, items, foods)
    {_, then} = time(idea, items |> Map.delete(old) |> Map.put(new, items[old]), foods)
    then <= max(limit, now)
  end

  defp others_first(options, now) do
    first =
      options
      |> Enum.reject(&(&1.choice["id"] == now["id"] or not &1.found))
      |> Enum.uniq_by(& &1.choice["id"])

    first ++ (options -- first)
  end

  defp find(%{"template" => id}) do
    if Schemes.scheme?(id), do: Schemes.all()[id], else: Enum.find(all(), &(&1["id"] == id))
  end

  @doc "The vote on a dish. The one on an idea is the same with any brand."
  def vote(body, recipe) do
    if idea?(recipe),
      do: votes(body)[recipe["template"]],
      else: body["recipe_ratings"][recipe["id"]]
  end

  @doc "The other recipes of the same idea, among those of the kitchen."
  def siblings(body, recipe) do
    for {id, r} <- body["recipes"] || %{},
        idea?(recipe) and id != recipe["id"] and r["template"] == recipe["template"],
        do: id
  end

  # A new vote takes the place of the one on another brand: see `Kitchen.rating/6`.
  defp votes(body) do
    ratings = body["recipe_ratings"] || %{}

    for {id, recipe} <- body["recipes"] || %{},
        idea?(recipe),
        vote = ratings[id],
        reduce: %{} do
      votes -> Map.update(votes, recipe["template"], vote, &strongest(&1, vote))
    end
  end

  # A refusal wins over any other vote, then the highest one.
  defp strongest(a, b), do: if(1 in [a, b], do: 1, else: max(a, b))

  # -------------------------------------------------------------- products

  defp kitchen(body, foods, opts) do
    home = opts[:home] == true
    stock = if home, do: opts.stock, else: Stock.with_staples(opts[:stock] || body["stock"])

    %{
      foods: foods,
      selection: Map.put_new(opts, :targets, body["targets"]),
      ratings: body["ratings"] || %{},
      avoid: opts[:avoid_ids] || Plan.excluded(foods, body["plan"]),
      stores: body["stores"],
      stock: stock,
      home: home,
      month: opts[:month],
      seed: opts[:seed],
      families: opts[:families] || families(foods, opts[:food_index])
    }
  end

  # The bundled catalogue is read once. A kitchen adds few products to it.
  defp families(foods, index \\ nil) do
    {base, table} = Kitchen.catalog_index({__MODULE__, :families}, &group/1)

    # In a pantry `foods` is a small part of the catalogue, or a changed one.
    if foods === base, do: table, else: group(foods, index)
  end

  defp group(foods, index \\ nil) do
    index = index || Bands.index(foods)
    ideas = all() ++ Map.values(Schemes.all())
    ids = for idea <- ideas, i <- idea["items"], c <- choices(i), uniq: true, do: c["id"]
    kinds = MapSet.new(ids, &kind/1)

    for {id, food} <- foods,
        info = index[id],
        info.eligible and info.family in kinds,
        is_nil(food["duplicate_of"]),
        Planner.suggestible_food?(id, food) do
      {id, info}
    end
    |> Enum.group_by(fn {_, info} -> info.family end)
  end

  # The ways to fill an ingredient: itself, and what can stand in its place.
  defp choices(ingredient), do: [Map.delete(ingredient, "or") | ingredient["or"] || []]

  # The one that a product is, the product named in the book before its kind.
  defp choice(ingredient, food) do
    all = choices(ingredient)

    Enum.find(all, &(&1["id"] == food["id"])) ||
      Enum.find(all, &fits?(&1, food, Bands.info(food)))
  end

  # What an ingredient is, by the product that stands for it in the book.
  defp kind(id), do: Bands.info(Kitchen.catalog("catalog")[id]).family

  defp fillings(ingredients, kitchen) do
    items = fill(ingredients, kitchen)
    left = for {id, _} <- items || %{}, leftover?(id, kitchen), do: id

    buying =
      if left != [], do: fill(ingredients, %{kitchen | stock: Map.drop(kitchen.stock, left)})

    Enum.filter([items, buying], & &1)
  end

  # At home, from a shop where this person does not go.
  defp leftover?(id, kitchen),
    do: not kitchen.home and Stores.stock_only?(kitchen.foods[id], kitchen.stores)

  defp fill(ingredients, kitchen) do
    Enum.reduce_while(ingredients, %{}, fn wanted, items ->
      wanted
      |> options(kitchen)
      |> Enum.filter(&(&1.found and not is_map_key(items, &1.id) and suits?(&1, items, kitchen)))
      |> Enum.map(fn o ->
        priority = {short?(o, kitchen), not o.home, o.outside, not o.season, -o.vote, o.turn}
        tie = {o.id != o.choice["id"], o.food["estimated"] == true, o.id}
        variant = Equivalents.recipe_variant(o.info, o.food)
        Map.merge(o, %{priority: priority, rank: {priority, tie}, variant: variant, tie: tie})
      end)
      |> Equivalents.best(kitchen.foods, kitchen.selection)
      |> case do
        nil -> {:halt, nil}
        o -> {:cont, Map.put(items, o.id, serving(o.choice, o))}
      end
    end)
  end

  # The open places of a dish written by function are filled one after the other:
  # each food has to go with those already there. The book was written by hand.
  defp suits?(o, items, %{table: table} = kitchen) do
    Enum.all?(items, fn {id, _} ->
      Schemes.suits?(o.info, Bands.info(kitchen.foods[id]), table)
    end)
  end

  defp suits?(_, _, _), do: true

  # Too little for a serving, and no way to buy more.
  defp short?(o, kitchen) do
    (kitchen.home or leftover?(o.id, kitchen)) and
      (kitchen.stock[o.id] || 0) < serving(o.choice, o)
  end

  defp options(ingredient, kitchen) do
    several = is_list(ingredient["or"])

    for choice <- choices(ingredient),
        turn = if(several, do: :erlang.phash2({kitchen.seed, choice["id"]}), else: 0),
        o <- on_shelf(choice, kitchen),
        (kitchen.stock[o.id] || 0) > 0 or
          (not kitchen.home and not Stores.stock_only?(o.food, kitchen.stores)) do
      home = (kitchen.stock[o.id] || 0) > 0
      %{o | choice: choice, turn: turn, home: home, found: home or o.food["store"] != @unknown}
    end
  end

  defp model(choice), do: Map.take(choice, ~w(id roles like))

  defp on_shelf(choice, %{shelf: shelf}), do: Map.fetch!(shelf, model(choice))
  defp on_shelf(choice, kitchen), do: offered(choice, kitchen)

  defp offered(choice, kitchen) do
    model = Bands.info(Kitchen.catalog("catalog")[choice["id"]])
    roles = choice["roles"] || [to_string(model.role)]
    like = if choice["like"], do: Regex.compile!(choice["like"])

    for {id, info} <- kitchen.families[model.family] || [],
        food = Map.fetch!(kitchen.foods, id),
        fits?(choice, food, info, model, roles, like),
        kitchen.ratings[id] != 1,
        id not in kitchen.avoid do
      %{
        id: id,
        choice: choice,
        turn: 0,
        food: food,
        info: info,
        home: false,
        vote: kitchen.ratings[id] || if(id in (kitchen.selection[:likes] || []), do: 4, else: 3),
        found: false,
        outside: Stores.outside?(food, kitchen.stores["preferred"]),
        season: Season.in_season?(food, info, kitchen.month)
      }
    end
  end

  defp fits?(wanted, food, info) do
    book = Kitchen.catalog("catalog")[wanted["id"]]
    model = Bands.info(book)

    roles = wanted["roles"] || [to_string(model.role)]
    like = if wanted["like"], do: Regex.compile!(wanted["like"])
    fits?(wanted, food, info, model, roles, like)
  end

  defp fits?(wanted, food, info, model, roles, like) do
    food["id"] == wanted["id"] or
      (info.family == model.family and to_string(info.role) in roles and
         (is_nil(like) or Regex.match?(like, Finder.plain(food["name"]))))
  end

  # What is at home, then the shops, the votes, the product of the book.
  defp rank(o) do
    {not o.home, o.outside, not o.season, -o.vote, o.turn, o.id != o.choice["id"],
     o.food["estimated"] == true, o.id}
  end

  # The ingredient of the book that a product on the plate stands for.
  defp wanted(_, _, nil), do: nil

  defp wanted(idea, _, food),
    do: Enum.find(idea["items"], &(choice(&1, food) != nil))

  # Another brand comes in another pack: the nearest serving that makes sense.
  defp serving(%{"id" => id, "g" => grams}, %{id: id}), do: grams

  defp serving(%{"g" => grams} = choice, %{food: food, info: info}) do
    # Dry rice and rice to warm up have their own grams.
    grams = get_in(choice, ["doses", to_string(info.role)]) || grams

    if Plates.role?(info.role),
      do: food |> Plates.sizes(info) |> Enum.min_by(&abs(&1 - grams), fn -> grams end),
      else: grams
  end

  # ---------------------------------------------------------------- recipe

  @doc """
  Directions for a meal made with what is at home alone. Nobody counts pepper and
  vinegar in a pantry: they are not taken for granted.
  """
  def pantry(%{"steps" => ["Ti servono anche: " <> seasoning | steps]}),
    do: %{"steps" => ["Se li hai, usa anche: #{seasoning} Altrimenti saltali." | steps]}

  defp at_home(recipe, %{home: true}), do: Map.put(recipe, "pantry", pantry(recipe))
  defp at_home(recipe, _), do: recipe

  # The words of the products on the plate, for the name and the steps.
  defp say(%{"scheme" => _} = idea, items, foods) do
    words =
      for wanted <- idea["items"],
          word =
            Enum.find_value(items, fn {id, _} ->
              food = foods[id]
              if choice(wanted, food), do: Plates.word(food, Bands.info(food))
            end),
          do: {wanted["slot"], word}

    fn text ->
      text = Enum.reduce(words, text, fn {slot, w}, t -> String.replace(t, "{#{slot}}", w) end)
      String.upcase(String.first(text)) <> String.slice(text, 1..-1//1)
    end
  end

  defp say(idea, items, foods) do
    several = Enum.find(idea["items"], &is_list(&1["or"]))

    words =
      if several, do: Enum.find_value(items, fn {id, _} -> choice(several, foods[id]) end)

    fn text ->
      Enum.reduce(~w(called the do), text, fn key, text ->
        String.replace(text, "{#{key}}", (words || %{})[key] || "")
      end)
    end
  end

  # The brief version costs as much as a product to buy: it is for the meals
  # without the time for the other one.
  @brief -12.5
  defp recipe(%{"brief" => %{"without" => slot} = brief} = idea, items, foods) do
    left = Enum.find(idea["items"], &(&1["slot"] == slot))
    idea = Map.delete(idea, "brief")

    if Enum.any?(items, fn {id, _} -> choice(left, foods[id]) end) do
      recipe(idea, items, foods)
    else
      idea
      |> Map.merge(%{"name" => brief["name"], "steps" => [brief["serve"]]})
      |> recipe(items, foods)
      |> Map.put("fit", @brief)
    end
  end

  defp recipe(idea, items, foods) do
    say = say(idea, items, foods)
    digest = :crypto.hash(:sha256, items |> Map.keys() |> Enum.sort() |> Enum.join("|"))
    {minutes, hands} = time(idea, items, foods)

    %{
      "id" => "#{idea["id"]}-" <> Base.url_encode64(binary_part(digest, 0, 6), padding: false),
      "template" => idea["id"],
      "name" => say.(idea["name"]),
      "why" => idea["why"],
      "items" => items,
      "slots" => ~w(lunch dinner),
      "mode" => if(minutes > 10, do: "cook", else: "express"),
      "minutes" => minutes,
      "total" => minutes,
      "pizza" => false,
      # The products keep the servings of the book, as in an invented dish.
      "proposed" => true,
      "steps" => [
        "Ti servono anche: #{Enum.join(idea["seasoning"], ", ")}."
        | preparations(idea, items, foods) ++ Enum.map(idea["steps"], say)
      ]
    }
    # What almost cooks itself, see Components.hands/1.
    |> Map.merge(if hands < minutes, do: %{"hands" => hands}, else: %{})
  end

  defp preparations(%{"scheme" => _}, items, foods),
    do: Plates.preparations(for {id, _} <- items, do: {foods[id], Bands.info(foods[id])})

  defp preparations(_, _, _), do: []

  # A dish written by function takes the time of its products.
  defp time(%{"scheme" => _}, items, foods) do
    timing = for {id, _} <- items, t = timing(foods[id]), do: t
    {Plates.together(timing), Plates.hands(timing)}
  end

  # The minutes of the book are for its products. Traditional polenta in the
  # place of the instant one makes the dish longer.
  defp time(idea, items, foods) do
    book = Kitchen.catalog("catalog")

    for {id, _} <- items,
        food = foods[id],
        choice = Enum.find_value(idea["items"], &choice(&1, food)),
        slower = to_slice(food) || slower(food, book[choice["id"]]),
        reduce: {idea["minutes"], idea["hands"] || idea["minutes"]} do
      {minutes, hands} -> {max(minutes, slower.minutes), max(hands, Plates.hands([slower]))}
    end
  end

  # A raw vegetable to wash and slice takes its time in any dish.
  defp to_slice(food) do
    if Bands.info(food).role == :raw_vegetable, do: timing(food)
  end

  defp slower(food, reference) do
    [now, before] = for f <- [food, reference], do: timing(f)
    if now && before && now.minutes > before.minutes, do: now
  end

  defp timing(food) do
    info = Bands.info(food)
    if Plates.role?(info.role), do: Plates.timing(food, info)
  end
end
