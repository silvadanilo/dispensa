defmodule Dispensa.Discover do
  @moduledoc """
  Another dish for one meal, chosen by how much the person wants to try:

  * `:safe`: a dish they like, or one made the same way with foods they know;
  * `:new`: one step away, another main food or another way to make it, with
    something familiar left;
  * `:surprise`: at least two steps away.

  The candidates are those of every search (`Dispensa.Kitchen.ideas/7`): recipes,
  ideas, dishes by function, breakfasts, creams, all found here without a model.
  Votes of «Mai», the vegan screen, foods avoided, strict shops and missing tools
  exclude; the intention only orders what is left. `Dispensa.Habits` measures the
  distance from the votes and the diary of this kitchen alone, and every reason
  comes from something that is written there.

  Nothing is saved by a search. `choose/4` checks everything again and writes.
  """
  alias Dispensa.{
    DynamicRecipes,
    Extras,
    Habits,
    Ideas,
    Invention,
    Kitchen,
    Leftovers,
    Offers,
    Planner,
    Rules,
    Times,
    Tools
  }

  @intents [:safe, :new, :surprise]
  @count 12
  # Dishes that fit the time come first, and leave room for some that do not.
  @longer 6

  # How far to go, one step after the other, until there is a dish. Only the last
  # one of `:new` can have nothing familiar.
  @reach %{safe: [:safe, :near], new: [:new, :further, :anywhere], surprise: [:surprise]}

  def intents, do: @intents

  @doc """
  The dishes for an intention: `{:ok, %{dishes: list, history: known?}}`, or
  `{:none, reason}`. `history` is false when no vote and no logged meal says what
  this person likes: the dishes are good ones, and nobody knows their taste.

  Each dish is a map with:

  * `:meal` and `:recipe`, as in `Kitchen.ideas/7`;
  * `:why`, a sentence about facts;
  * `:fits_time?`, `:minutes` on the clock, `:hands`, those of work, and `:rest`, what
    fills the others (`Times.rest/1`);
  * `:unknown_tools`, to ask about before choosing it;
  * `:missing`, the products to buy;
  * `:leftovers` and `:reuse`, from `Dispensa.Leftovers`. With `reuse: false` the
    second is not there, and `reuse/5` looks for it: each dish is a search.

  The reasons are `:past`, `:logged`, `:closed`, `{:tools, ids}`, `:home`, `:shops`, `:time`,
  `:intent` when there are dishes but none like that, and `:other`.

  Options: `:home`, only with what is at home; `:in_time`, nothing longer than the
  meal; `:count`; `:skip`, the ids of the recipes already seen; `:reuse`.
  """
  def find(body, date, slot, foods, recipes, today, intent, options \\ [])
      when intent in @intents do
    catalog = %{foods: foods, recipes: recipes, today: today}
    request = request(body, {date, slot}, catalog, options) |> Map.put(:intent, intent)
    meal = Kitchen.meals(body, request.week)[request.key]
    mode = mode(body, date, slot)

    cond do
      Date.before?(date, today) -> {:none, :past}
      Extras.free?(meal) or (is_map(meal) and meal["done"] == true) -> {:none, :logged}
      Times.closed?(mode) -> {:none, :closed}
      true -> answer(request)
    end
  end

  defp request(body, {date, slot}, catalog, options) do
    Map.merge(catalog, %{
      body: body,
      date: date,
      slot: slot,
      week: Kitchen.week_id(date),
      key: Kitchen.key({Date.day_of_week(date) - 1, slot}),
      limit: Times.limit(mode(body, date, slot)),
      home: options[:home] == true,
      in_time: options[:in_time] == true,
      count: options[:count] || @count,
      skip: options[:skip] || [],
      reuse: options[:reuse] != false
    })
  end

  defp mode(body, date, slot),
    do: Kitchen.meal_mode(body, Kitchen.week_id(date), {Date.day_of_week(date) - 1, slot})

  @doc """
  One dish of another list, `%{meal: _, recipe: _}`, with what `find/8` says of
  its own: time, tools, products to buy, leftovers. `:why` is nil, because nobody
  compared it with the others. `catalog` holds `:foods`, `:recipes` and `:today`.
  """
  def about(body, place, dish, catalog) do
    r = request(body, place, catalog, reuse: false)
    [dish] = complete([dish |> Map.take([:meal, :recipe]) |> describe(r)], r)
    Map.put(dish, :why, nil)
  end

  @doc """
  The meal that can use what a dish of `find/8` leaves open, as `:reuse`, or nil.
  Options: `:home`, as in the search.
  """
  def reuse(body, {date, slot} = place, dish, catalog, options \\ []) do
    dish = Map.put(dish, :items, dish.meal["items"] || dish.recipe["items"])

    body
    |> request(place, catalog, options)
    |> kitchen()
    |> Leftovers.reuse(date, slot, [dish])
    |> Map.get(dish.recipe["id"])
  end

  defp answer(request) do
    {all, ranked, history?} = ranked(request)

    case pick(ranked, request) do
      [] -> {:none, why_none(request, all, ranked)}
      dishes -> {:ok, %{dishes: complete(dishes, request), history: history?}}
    end
  end

  # -------------------------------------------------------------- candidates

  defp ranked(r) do
    habits = Habits.build(r.body, r.recipes, r.foods, r.slot, r.today)
    all = candidates(r)
    size = max(length(all), 1)
    tastes = Rules.active(r.body, r.date)

    # Among equals, the one that suits this week best.
    dishes =
      for {dish, i} <- Enum.with_index(all),
          dish.recipe["id"] not in r.skip,
          dish = describe(dish, r),
          dish.traits.core != nil,
          do: Map.put(dish, :score, taste(dish, tastes, r) - i / size - reluctance(dish, r.body))

    # A meal with few dishes can have none at that distance: then the next ones.
    ranked =
      Enum.find_value(@reach[r.intent], [], fn reach ->
        with [] <- judged(dishes, reach, habits), do: nil
      end)

    {all, ranked, habits.liked != []}
  end

  defp judged(dishes, intent, habits) do
    ranked =
      for dish <- dishes, {score, why} <- List.wrap(judge(intent, dish, habits)) do
        Map.merge(dish, %{score: dish.score + score, why: why})
      end

    ranked
    |> Enum.sort_by(&{not &1.fits_time?, -&1.score, &1.recipe["id"]})
    |> Enum.uniq_by(& &1.recipe["name"])
  end

  defp candidates(r) do
    stock = pantry(r)

    body =
      if r.home and r.body["stores"]["strict"], do: %{r.body | "stock" => stock}, else: r.body

    Kitchen.ideas(body, r.week, r.key, r.foods, r.recipes, r.today,
      count: :all,
      minutes: :any,
      home: r.home,
      ask_tools: true
    )
  end

  defp pantry(r), do: Offers.for_meal(r.body, r.foods, r.recipes, r.date, r.slot, r.today)

  defp describe(%{meal: meal, recipe: recipe} = dish, r) do
    items = meal["items"] || recipe["items"]
    hands = Times.needed(recipe)

    Map.merge(dish, %{
      id: Habits.dish(recipe, recipe["id"]),
      items: items,
      traits: Habits.traits(recipe, items, r.foods, r.slot),
      minutes: recipe["total"],
      hands: hands,
      rest: Times.rest(recipe),
      fits_time?: Planner.fits_total?(hands, r.limit)
    })
  end

  # The points of the menu, in the smaller measure of the distances. What makes the
  # person curious is worth more here than in a menu: this is where to try it.
  defp taste(_, [], _), do: 0

  defp taste(%{recipe: recipe, items: items}, tastes, r) do
    case Rules.verdict(tastes, recipe, items, r.slot, r.foods) do
      {:ok, points, met} ->
        curious? = Enum.any?(met, &(&1["feel"] == "curious"))
        -points / 2 + if(curious? and r.intent != :safe, do: 4, else: 0)

      _ ->
        -100
    end
  end

  # «Solo se serve» is not a refusal, and not something to discover either.
  defp reluctance(%{recipe: recipe, items: items}, body) do
    votes = [Ideas.vote(body, recipe) | for({id, _} <- items, do: body["ratings"][id])]
    if 2 in votes, do: 6, else: 0
  end

  # ---------------------------------------------------------------- distance

  @marks %{creamy: 2, cocoa: 2, coffee: 2, crisp: 1, fruit: 1}

  # Nobody said what they like: a good dish, and only what is true of it.
  defp judge(reach, _, %{liked: []}) when reach in [:near, :further, :anywhere], do: nil

  defp judge(:safe, dish, %{liked: []} = habits),
    do: if(dish.traits.core in habits.menus, do: {1, already(dish)}, else: {0, plain(dish)})

  defp judge(intent, dish, %{liked: []} = habits) do
    unseen = new_foods(dish, habits)
    worked = if length(dish.recipe["steps"] || []) > 3, do: 0.5, else: 0
    wanted = if intent == :surprise, do: 2, else: 1

    if unseen != [],
      do: {min(length(unseen), wanted) + worked, "#{never(unseen)} #{plain(dish)}"}
  end

  defp judge(intent, dish, habits) do
    {near, far} =
      habits.liked
      |> Enum.map(&{gap(dish, &1, habits.seen), &1})
      |> Enum.min_by(fn {gap, liked} ->
        {gap.steps, -shared(gap), -Habits.weight(liked), liked.name}
      end)
      |> then(fn {gap, liked} -> {liked, gap} end)

    unseen = new_foods(dish, habits)
    weigh(intent, dish, near, far, unseen)
  end

  # Another serving can put another food first: the dish is still that one.
  defp gap(dish, liked, seen) do
    mine = if dish.id == liked.dish, do: liked.traits, else: dish.traits
    Habits.compare(mine, liked.traits, seen)
  end

  defp weigh(:safe, dish, near, %{steps: 0} = gap, _) do
    again? = near.dish == dish.id or near.name == dish.recipe["name"]

    {2 * Habits.weight(near) + shared(gap) + if(again?, do: 3, else: 0),
     familiar(dish, near, again?)}
  end

  # The same thing with another fruit beside it is not a discovery.
  defp weigh(:safe, dish, near, %{steps: 1, form: false, core: false} = gap, _),
    do: {shared(gap) - 4, step(dish, near, gap)}

  defp weigh(:new, dish, near, %{steps: 1, form: form, core: core} = gap, unseen)
       when form or core do
    kept? = not core or shared(gap) > 0 or dish.traits.marks == MapSet.new()
    worked = if length(dish.recipe["steps"] || []) > 3, do: 1, else: 0
    news = if dish.traits.core in unseen, do: 3, else: 0

    if kept?,
      do: {shared(gap) + news + worked + Habits.weight(near) / 2, step(dish, near, gap)}
  end

  defp weigh(:surprise, dish, near, %{steps: steps} = gap, unseen) when steps > 1 do
    {2 * min(steps, 3) + min(length(unseen), 2) - shared(gap) / 4, far(dish, near, unseen)}
  end

  defp weigh(:near, dish, near, %{steps: 1} = gap, unseen) do
    if dish.traits.core not in unseen, do: {shared(gap), step(dish, near, gap)}
  end

  defp weigh(:further, dish, near, %{steps: steps} = gap, _)
       when steps in [1, 2] and (gap.form or gap.core) do
    if shared(gap) > 0 or not gap.form or not gap.core,
      do: {shared(gap) - steps, step(dish, near, gap)}
  end

  defp weigh(:anywhere, dish, near, gap, unseen) when gap.form or gap.core,
    do: {shared(gap) - gap.steps, far(dish, near, unseen)}

  defp weigh(_, _, _, _, _), do: nil

  defp shared(gap), do: gap.shared |> Enum.map(&@marks[&1]) |> Enum.sum()

  defp new_foods(%{traits: traits}, habits),
    do: Enum.reject([traits.core | Enum.sort(traits.beside)], &(&1 in habits.seen))

  # ------------------------------------------------------------------- words

  # The names of the foods are of both genders and numbers: no article, adjective
  # or verb has to agree with them. Each sentence says only what was compared.
  @said %{
    creamy: "cremosa",
    cocoa: "al cacao",
    coffee: "al caffè",
    crisp: "croccante",
    fruit: "con frutta"
  }

  defp familiar(_, near, true), do: fact(near, "questo piatto") <> "."

  defp familiar(dish, near, _),
    do: fact(near) <> ": anche qui ritrovi #{dish.traits.core}."

  defp step(dish, near, %{core: true} = gap) do
    marks =
      for {mark, _} <- Enum.sort_by(@marks, &(-elem(&1, 1))), mark in gap.shared, do: @said[mark]

    kept =
      if marks == [],
        do: "si tratta ancora di #{dish.traits.form}",
        else: "anche questa proposta è #{marks |> Enum.take(2) |> Enum.join(" e ")}"

    fact(near) <> ": #{kept}, #{now(dish.traits, near.traits)}."
  end

  defp step(dish, near, %{form: true}),
    do:
      fact(near) <>
        ": anche qui ritrovi #{dish.traits.core}, ma si tratta di #{dish.traits.form}."

  defp step(dish, near, %{beside: [food | _]}),
    do: fact(near) <> ": anche qui ritrovi #{dish.traits.core}, con #{food}."

  defp now(mine, %{core: core, beside: beside}) do
    cond do
      core in mine.beside -> "con #{both([mine.core, core])}"
      mine.bare or mine.core in beside -> "senza #{core}"
      true -> "con #{mine.core} invece di #{core}"
    end
  end

  defp far(dish, _, [_ | _] = unseen), do: "#{never(unseen)} #{plain(dish)}"

  defp far(dish, near, _),
    do: fact(near) <> ": qui si tratta di #{made(dish.traits)}, tutta un’altra cosa."

  defp made(%{form: form, core: core} = traits),
    do: if(traits.bare or form =~ core, do: form, else: "#{form} con #{core}")

  # No verb, which would have to agree with the food.
  defp never(foods),
    do: "Non ancora nei tuoi menù degli ultimi mesi: #{foods |> Enum.take(2) |> both()}."

  defp both([a, "e" <> _ = b]), do: "#{a} ed #{b}"
  defp both(foods), do: Enum.join(foods, " e ")

  defp already(dish), do: "Già nei tuoi menù degli ultimi mesi: #{dish.traits.core}."

  defp fact(liked, name \\ nil)

  defp fact(%{vote: vote} = liked, name) when vote in [4, 5],
    do:
      "Hai votato «#{if vote == 5, do: "Preferito", else: "Spesso"}» #{name || "«#{liked.name}»"}"

  defp fact(%{times: 1} = liked, name), do: "Hai già mangiato #{name || "«#{liked.name}»"}"

  defp fact(%{times: times} = liked, name),
    do: "Hai mangiato #{name || "«#{liked.name}»"} #{times} volte"

  defp plain(%{rest: {:chilling, minutes}, hands: hands}),
    do: "Chiede #{hands} minuti di lavoro e #{minutes} in frigorifero."

  defp plain(%{rest: {:cooking, minutes}, hands: hands}),
    do: "Chiede #{hands} minuti di lavoro e #{minutes} di cottura."

  defp plain(%{minutes: 1}), do: "È pronto in un minuto."
  # How many of them are work, nobody wrote.
  defp plain(%{minutes: minutes}) when is_integer(minutes) and minutes >= 120,
    do: "Pronto in #{div(minutes, 60)} ore#{if rem(minutes, 60) >= 30, do: " e mezza"}."

  defp plain(%{minutes: minutes}) when is_number(minutes), do: "Pronto in #{minutes} minuti."
  defp plain(_), do: "Segui i tempi delle confezioni."

  # ------------------------------------------------------------------ choice

  defp pick(ranked, r) do
    {fit, long} = Enum.split_with(ranked, & &1.fits_time?)
    long = if r.in_time, do: [], else: varied(long, r.count)
    fit = varied(fit, r.count)
    # Short lists should still start with a dish within the time available.
    room = r.count - min(length(long), min(@longer, div(r.count, 2)))
    Enum.take(Enum.take(fit, room) ++ long, r.count)
  end

  # First dishes with no food in common, then those that share one, then other
  # ways to make the same thing. Never the same thing twice.
  defp varied(dishes, count) do
    {apart, rest} =
      Enum.reduce(dishes, {[], []}, fn dish, {apart, rest} ->
        foods = MapSet.put(dish.traits.beside, dish.traits.core)

        if Enum.any?(apart, &shares?(&1, foods)),
          do: {apart, [dish | rest]},
          else: {[dish | apart], rest}
      end)

    ways = [
      &{&1.traits.form, &1.traits.core},
      &{&1.traits.form, &1.traits.core, &1.recipe["template"]},
      &variation/1
    ]

    rest = Enum.reverse(rest)

    Enum.reduce(ways, Enum.reverse(apart), fn way, chosen ->
      taken = MapSet.new(chosen, way)
      chosen ++ (rest |> Enum.uniq_by(way) |> Enum.reject(&(way.(&1) in taken)))
    end)
    |> Enum.take(count)
  end

  # A generated breakfast or snack may have dozens of interchangeable sides.
  # Group these by the same sensory traits used to measure familiarity. A new
  # preparation or flavour still counts. Main courses have no such marks and
  # keep their distinct combinations of vegetables and starches.
  defp variation(%{traits: traits, recipe: recipe}) do
    if recipe["template"] && not Enum.empty?(traits.marks) do
      {traits.form, traits.core, recipe["template"], traits.marks}
    else
      {traits.form, traits.core, traits.beside}
    end
  end

  defp shares?(%{traits: traits}, foods),
    do: traits.core in foods or not MapSet.disjoint?(traits.beside, foods)

  # All that is at home: `pantry/1` can hold one portion of two, without what the
  # other meals reserve, and `Dispensa.Leftovers` counts both by itself.
  defp kitchen(r) do
    stock = Offers.at_home(r.body, r.foods, r.date, r.today)
    mine = [{r.date, r.slot}]

    mine =
      if Kitchen.replaces_lunch?(r.body, r.date, r.slot),
        do: [Kitchen.follower(r.date) | mine],
        else: mine

    r
    |> Map.take([:body, :foods, :recipes, :today, :home])
    |> Map.merge(%{stock: stock, reserved: Kitchen.reserved(r.body, r.recipes, r.today, mine)})
  end

  defp complete(dishes, r) do
    kitchen = kitchen(r)
    stock = r |> pantry() |> Dispensa.Stock.with_staples()

    dishes =
      for dish <- dishes do
        Map.merge(dish, %{
          unknown_tools: Tools.unknown(r.body, dish.recipe),
          missing: Offers.lacking(dish.items, stock),
          leftovers: Leftovers.left(kitchen, r.date, r.slot, dish.items)
        })
      end

    reuse = if r.reuse, do: Leftovers.reuse(kitchen, r.date, r.slot, dishes)

    for dish <- dishes do
      shown = Map.drop(dish, [:id, :items, :traits, :score])
      if reuse, do: Map.put(shown, :reuse, reuse[dish.recipe["id"]]), else: shown
    end
  end

  # ------------------------------------------------------------------- none

  # Take away one limit at a time: the first without which there is a dish is the
  # reason.
  defp why_none(r, all, ranked) do
    cond do
      ranked != [] ->
        :time

      (tools = unlocking(r)) != [] ->
        {:tools, tools}

      r.home and other?(%{r | home: false}) ->
        :home

      r.body["stores"]["strict"] == true and not r.home and
          other?(put_in(r, [:body, "stores", "strict"], false)) ->
        :shops

      all != [] ->
        :intent

      true ->
        :other
    end
  end

  # The absent tools that would open a dish by themselves, or those of the dish
  # that needs the fewest.
  defp unlocking(r) do
    if Enum.any?(Tools.get(r.body), fn {_, has} -> not has end) do
      {_, ranked, _} = ranked(%{r | body: Map.delete(r.body, "tools")})
      dishes = if r.in_time, do: Enum.filter(ranked, & &1.fits_time?), else: ranked

      needs = for dish <- dishes, do: Enum.uniq(Tools.missing(r.body, dish.recipe))
      needs = Enum.reject(needs, &(&1 == []))
      fewest = needs |> Enum.map(&length/1) |> Enum.min(fn -> 0 end)

      if fewest > 1,
        do: Enum.min_by(needs, &length/1),
        else: needs |> Enum.filter(&(length(&1) == 1)) |> List.flatten() |> Enum.uniq()
    else
      []
    end
  end

  defp other?(r), do: r |> ranked() |> elem(1) |> pick(r) != []

  # ------------------------------------------------------------------ choose

  @doc """
  Put a proposal in its meal, exactly as it was shown, or say why it cannot be.
  `doc` is the kitchen of now, `shown` holds the `:version` of the kitchen of the
  search and the `:meal` and `:recipe` of the proposal, from the server and never
  from the browser.

  Returns `{:ok, body}`, to save with `Kitchen.save/2`, which is where two devices
  meet. Otherwise `{:error, reason}`: `:changed` when the kitchen is not the one of
  the search any more, so that the dishes have to be looked for again; `:past`,
  `:logged`, `:closed`; `{:tools, ids}` for a tool that is not there and `{:ask, ids}` for
  one to confirm first; `:gone`, `:never`, `:refused` `:shopping` and
  `{:taste, rule}` as in `Invention.obstacle/2`.

  Options: `:home`, as in the search; `:after_dinner`, for a snack.
  """
  def choose(
        doc,
        shown,
        {date, slot},
        %{foods: foods, recipes: recipes, today: today},
        options \\ []
      ) do
    %{meal: meal, recipe: recipe} = shown
    body = doc.body
    week = Kitchen.week_id(date)
    k = {Date.day_of_week(date) - 1, slot}
    now = Kitchen.meals(body, week)[Kitchen.key(k)]
    items = meal["items"] || recipe["items"]
    stock = Offers.for_meal(body, foods, recipes, date, slot, today)

    kitchen = %{
      body: body,
      foods: foods,
      stock: Dispensa.Stock.with_staples(stock),
      home: options[:home] == true,
      date: date,
      slot: slot
    }

    dish =
      %{"id" => recipe["id"], "items" => items}
      |> Map.merge(Map.take(recipe, ~w(steps template original_id tools)))

    cond do
      shown.version != doc.version or is_nil(body["weeks"][week]) ->
        {:error, :changed}

      Date.before?(date, today) ->
        {:error, :past}

      Extras.free?(now) or (is_map(now) and now["done"] == true) ->
        {:error, :logged}

      Times.closed?(Kitchen.meal_mode(body, week, k)) ->
        {:error, :closed}

      (reason = Invention.obstacle(dish, kitchen)) != nil ->
        {:error, reason}

      Ideas.refused?(body, recipe) ->
        {:error, :never}

      (tools = Tools.missing(body, recipe)) != [] ->
        {:error, {:tools, tools}}

      (tools = Tools.to_confirm(body, recipe)) != [] ->
        {:error, {:ask, tools}}

      true ->
        {:ok, write(body, date, slot, meal, recipe, recipes, options)}
    end
  end

  defp write(body, date, slot, meal, recipe, recipes, options) do
    meal = Map.put(meal, "pin", true)

    meal =
      if slot == "snack" and options[:after_dinner] == true,
        do: Map.put(meal, "after_dinner", true),
        else: meal

    body
    |> DynamicRecipes.remember(recipe)
    |> Kitchen.put_meal(date, slot, meal, Map.put(recipes, recipe["id"], recipe))
    |> Kitchen.prune_dynamic_recipes()
  end
end
