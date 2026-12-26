defmodule Dispensa.Habits do
  @moduledoc """
  What this kitchen eats, told by facts: the votes, the logged meals and the
  dishes of its weeks. `Dispensa.Discover` measures from here how far a dish is.

  A dish is reduced to what a person would tell of it: its form (a cup, a
  porridge, a plate of pasta), the food that makes it and the ones beside it, and
  some marks, such as creamy or cocoa. Foods are kinds and not products, so that
  another brand, or a few grams more, is still the same dish. Dressings, nuts and
  drinks do not make another dish either.

  Breakfasts and snacks are compared with each other, lunches with dinners.
  Nothing is stored, and nothing leaves the kitchen it is read from.
  """
  alias Dispensa.{Bands, Extras, Ideas, Kitchen, Plates}

  @main ~w(lunch dinner)
  @weeks 12

  # What makes a breakfast or a snack, in this order.
  @places [
    cream: ~w(yogurt coffee_yogurt silken plant_dessert ice_cream)a,
    bread:
      ~w(bread sweet_bread rusks frisella wrap flatbread cakes choc_cakes crackers mini_cake pastry)a,
    grain: ~w(oats flakes porridge_mix cereal puffed buckwheat)a,
    pulse: ~w(tofu smoked_tofu herb_tofu ready_tofu tempeh legume pulse edamame lupini)a,
    fruit: ~w(banana fruit fresh_fruit puree)a,
    other: ~w(bar cookies biscuit chestnuts chips dates dried_fruit roasted_chickpeas
              roasted_broad_beans roasted_soy crunchy_fruit)a
  ]
  @place for {place, roles} <- @places, role <- roles, into: %{}, do: {role, place}
  @order @places |> Keyword.keys() |> Enum.with_index() |> Map.new()

  @words %{
    yogurt: "yogurt di soia",
    coffee_yogurt: "yogurt di soia",
    silken: "tofu vellutato",
    plant_dessert: "dessert vegetale",
    ice_cream: "gelato",
    bread: "pane",
    sweet_bread: "pane",
    rusks: "fette biscottate",
    frisella: "friselle",
    wrap: "piadina",
    cakes: "gallette",
    choc_cakes: "gallette",
    crackers: "cracker",
    mini_cake: "mini cake",
    batter: "pancake",
    pastry: "dolce da forno",
    oats: "avena",
    flakes: "avena",
    porridge_mix: "avena",
    cereal: "cereali",
    puffed: "cereali",
    buckwheat: "grano saraceno",
    bar: "barretta",
    cookies: "biscotti",
    biscuit: "biscotti",
    chestnuts: "castagne",
    dates: "datteri",
    dried_fruit: "frutta essiccata",
    crunchy_fruit: "frutta essiccata"
  }

  @cocoa ~r/\b(cacao|cioccolat\w*|fondente)\b/iu
  @coffee ~r/\bcaff[eè]\b/iu

  @doc """
  The habits behind a meal of this slot: `:liked`, the dishes voted «Spesso» or
  «Preferito» or logged and not voted down, each with `:name`, `:vote`, `:times`
  and `:traits`; `:seen`, every food of the weeks, of the votes, of the liked dishes
  and of the pantry; `:menus`, only those of the menus up to today.
  """
  def build(body, recipes, foods, slot, today) do
    known = Map.merge(recipes, body["recipes"] || %{})
    meals = meals(body, today)
    slots = if slot in @main, do: @main, else: ~w(breakfast snack)

    logged =
      for {date, s, %{"done" => true} = meal} <- meals,
          s in slots and not Date.after?(date, today),
          recipe = Kitchen.recipe(meal, known),
          do: {dish(recipe, meal["id"]), recipe, Kitchen.items(meal, known)}

    voted =
      for {id, vote} <- body["recipe_ratings"] || %{},
          recipe = known[id],
          Enum.any?(recipe["slots"] || [], &(&1 in slots)),
          do: {dish(recipe, id), recipe, vote}

    votes = Map.new(voted, fn {dish, _, vote} -> {dish, vote} end)
    times = Enum.frequencies_by(logged, &elem(&1, 0))

    liked =
      for {dish, recipe, items} <-
            logged ++ for({dish, r, vote} <- voted, vote >= 4, do: {dish, r, r["items"]}),
          votes[dish] in [nil, 3, 4, 5],
          traits = traits(recipe, items, foods, slot),
          traits.core != nil do
        %{
          dish: dish,
          name: recipe["name"],
          vote: votes[dish],
          times: times[dish] || 0,
          traits: traits
        }
      end

    planned =
      for {date, _, meal} <- meals, {id, _} <- Kitchen.items(meal, known), do: {date, id}

    past = for {date, id} <- planned, not Date.after?(date, today), do: id
    voted_dishes = for {_, r, vote} <- voted, vote >= 4, {id, _} <- r["items"], do: id
    voted_foods = for {id, vote} <- body["ratings"] || %{}, vote >= 3, do: id
    home = for {id, qty} <- body["stock"] || %{}, qty > 0, do: id

    all = Enum.map(planned, &elem(&1, 1)) ++ voted_dishes ++ voted_foods ++ home

    %{
      liked: Enum.uniq_by(liked, &{&1.dish, &1.traits}),
      seen: words(all, foods),
      menus: words(past, foods)
    }
  end

  defp words(ids, foods) do
    for id <- Enum.uniq(ids), food = foods[id], into: MapSet.new() do
      word(Bands.info(food), food)
    end
  end

  @doc "What two servings of a dish have in common: an idea is the same one with any brand."
  def dish(recipe, id), do: if(Ideas.idea?(recipe), do: recipe["template"], else: id)

  defp meals(body, today) do
    oldest = Kitchen.week_id(Date.add(today, -7 * @weeks))

    for {week, %{"meals" => meals}} <- body["weeks"] || %{},
        week >= oldest,
        {key, meal} <- meals,
        not Extras.free?(meal),
        [day, slot] = String.split(key, "-", parts: 2),
        do: {Date.add(Date.from_iso8601!(week), String.to_integer(day)), slot, meal}
  end

  @doc "How much a liked dish says about its person: the vote, then how many times it was eaten."
  def weight(%{vote: vote, times: times}),
    do: Enum.at([0, 0, 0, 0, 3, 4], vote || 0) + min(times, 3) / 2

  @doc """
  A dish as `%{form, core, beside, marks, bare}`. `core` is nil when nothing in it says
  what it is, and `bare` tells a plate with nothing but its cereal.
  """
  def traits(recipe, items, foods, slot) do
    rows = for {id, qty} <- items, food = foods[id], do: {Bands.info(food), food, qty}
    if slot in @main, do: main(rows), else: sweet(recipe, rows)
  end

  defp main(rows) do
    by = Enum.group_by(rows, fn {info, _, _} -> info.band end)

    leads =
      Enum.sort_by(by["P"] || [], fn {info, food, qty} ->
        {Plates.side_role?(info.role), -(food["protein"] || 0) * qty}
      end)

    base = List.first(by["B"] || [])
    ready = List.first(by["U"] || [])
    lead = ready || List.first(leads)

    others =
      List.delete(leads, lead) ++ (by["V"] || []) ++ if(base, do: [base], else: [])

    lead = lead || List.first(others)

    %{
      form: form(ready && family(ready), base && family(base)),
      core: lead && said(lead),
      bare: lead != nil and lead == base,
      beside: MapSet.new(List.delete(others, lead), &said/1),
      marks: MapSet.new()
    }
  end

  @forms %{
    "pasta" => "una pasta",
    "pasta di legumi" => "una pasta",
    "pasta ripiena" => "una pasta",
    "gnocchi" => "un piatto di gnocchi",
    "riso" => "un piatto di riso",
    "riso al curry" => "un piatto di riso",
    "cereali" => "un piatto di cereali",
    "cous cous" => "un piatto di cereali",
    "polenta" => "un piatto con polenta",
    "patate" => "un piatto con patate",
    "purè" => "un piatto con patate"
  }
  @doc "What a lunch is called, from the family of its ready dish and the one of its base."
  def form("zuppa", _), do: "una zuppa"
  def form(ready, _) when is_binary(ready), do: "un piatto pronto"
  def form(_, nil), do: "un secondo"
  def form(_, base), do: Map.get(@forms, base, "un piatto con pane")

  defp family({info, _, _}), do: info.family || ""

  defp sweet(recipe, rows) do
    placed =
      for {info, _, qty} = row <- rows, place = @place[info.role] do
        {@order[place], -qty, said(row)}
      end
      |> Enum.sort()
      |> Enum.map(&elem(&1, 2))
      |> Enum.uniq()

    roles = MapSet.new(rows, fn {info, _, _} -> info.role end)
    # Nuts with chocolate, or a drink alone: the first of them stands for the snack.
    core = List.first(placed) || with([row | _] <- rows, do: said(row), else: (_ -> nil))

    %{
      form: sweet_form("#{recipe["template"] || recipe["id"]} #{recipe["name"]}", roles),
      core: core,
      bare: false,
      beside: MapSet.new(Enum.drop(placed, 1)),
      marks: marks(rows, roles)
    }
  end

  @bread @places[:bread] -- ~w(mini_cake pastry)a
  # The name comes after the technique: «Pane dorato con mele e yogurt» is no cup.
  @on_bread ~r/^\S* (?:pane|panino|fette|gallette|friselle|cracker|toast)\b/iu
  defp sweet_form(name, roles) do
    cond do
      name =~ ~r/frullat|frapp|shake/iu -> "un frullato"
      name =~ ~r/budino/iu -> "un budino"
      name =~ ~r/pancake/iu -> "un pancake"
      name =~ ~r/porridge/iu -> "un porridge"
      name =~ ~r/strapazzat/iu -> "un piatto di tofu strapazzato"
      any?(roles, @places[:cream]) and not (name =~ @on_bread) -> "una coppa"
      any?(roles, @bread) -> "qualcosa da spalmare"
      any?(roles, ~w(mini_cake pastry)a) or name =~ ~r/biscotti morbidi/iu -> "un dolce da forno"
      any?(roles, @places[:grain]) -> "una tazza di cereali"
      true -> "qualcosa da mangiare così"
    end
  end

  @smooth ~w(yogurt coffee_yogurt silken plant_dessert ice_cream puree)a
  @crisp ~w(cereal puffed crispies trail_mix cakes choc_cakes crackers biscuit cookies)a
  @fruit ~w(banana fruit fresh_fruit puree)a

  defp marks(rows, roles) do
    text = Enum.map_join(rows, " ", fn {info, food, _} -> "#{info.label} #{food["name"]}" end)

    for {mark, true} <- [
          creamy: any?(roles, @smooth),
          cocoa: text =~ @cocoa,
          coffee: text =~ @coffee,
          crisp: any?(roles, @crisp),
          fruit: any?(roles, @fruit)
        ],
        into: MapSet.new(),
        do: mark
  end

  defp any?(roles, wanted), do: Enum.any?(wanted, &(&1 in roles))
  defp said({info, food, _}), do: word(info, food)

  @doc "The kind of a food, in the words of `traits/4`: tofu vellutato, zucchine, pane."
  def word(%{role: role} = info, food) do
    @words[role] ||
      cond do
        role in @fruit -> info.label |> String.replace_suffix(" freschi", "") |> plural()
        info.family -> info.family
        true -> String.downcase(Bands.short(food))
      end
  end

  defp plural("pere"), do: "pera"
  defp plural(word), do: word

  @doc "All the foods of a dish: two servings of the same ones can put another one first."
  def foods(%{core: core, beside: beside}), do: MapSet.put(beside, core)

  @doc """
  How a dish differs from a liked one: `:form` and `:core` when they change,
  `:beside`, the foods beside it that this kitchen never had, and `:steps`, how many
  of these there are. `:shared` are the marks in common.
  """
  def compare(traits, liked, seen) do
    beside = Enum.reject(traits.beside, &(&1 in seen or &1 in liked.beside or &1 == liked.core))
    form = traits.form != liked.form
    core = traits.core != liked.core and foods(traits) != foods(liked)

    %{
      form: form,
      core: core,
      beside: beside,
      steps: Enum.count([form, core], & &1) + length(beside),
      shared: MapSet.intersection(traits.marks, liked.marks)
    }
  end
end
