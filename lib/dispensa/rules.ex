defmodule Dispensa.Rules do
  @moduledoc """
  Tastes with a context: tofu yes, but not in cubes; soup, but not for lunch;
  this dish, not for two weeks. They are kept in `body["rules"]` as maps:

  * `"about"`: a kind of food ("tofu", "zucchine", "verdura") or `"dish:"` and the
    id of a dish, with its `"name"` and its `"foods"`;
  * `"form"`, optional: how that food comes, see `forms/1`;
  * `"slot"`, optional: only at that meal;
  * `"feel"`: "never" and "pause" exclude; "less", "more" and "curious" only weigh;
  * `"from"`: "you" or "guess", with the facts of a guess in `"because"`;
  * `"until"`: the last day of a pause; `"since"`; `"on"`, false for a guess that
    was refused, so that it is not asked again.

  Only the person excludes. A guess is a question, computed by `guesses/4` from
  votes, logged dishes and how they came out, and stored nowhere: it has no effect before a yes, and
  then it is a soft taste. Nothing here repeats what is said elsewhere: votes of
  products and dishes, and the foods to avoid of the plan, stay where they are.

  A kitchen without rules pays nothing and gets the menus it always had.
  """
  alias Dispensa.{Bands, Extras, Habits, Kitchen, Plan, Plates, Trials}
  alias Dispensa.DynamicRecipes.Components

  @slots ~w(breakfast lunch snack dinner)
  @feels ~w(never less more curious pause)
  @hard ~w(never pause)
  @most 60

  # The points of `Dispensa.Menu`: one more product to buy is worth ten. A liking
  # never outweighs a longer list by itself, a dislike nearly does.
  @points %{"less" => 9.0, "more" => -5.0, "curious" => -4.0}
  @floor -8.0
  @ceiling 14.0

  @tofu ~w(tofu smoked_tofu herb_tofu ready_tofu silken)a
  @raw ~w(salad leaves tomato raw_vegetable)a
  @cooked ~w(vegetable fresh_vegetable frozen_vegetable breaded_vegetable frozen_spinach frozen_mushrooms
             ready_vegetable seasoned_mushrooms seasoned_vegetable green_beans artichokes)a
  @drawers ~w(verdura legumi frutta yogurt)

  @cuts [
    {"cubetti", ~r/cubett|dadin|dadol|pezzett/iu},
    {"sbriciolato", ~r/sbriciol|strapazz/iu},
    {"fette", ~r/\bfett[ae]\b|affett/iu},
    {"crema", ~r/\bfrull|crema di tofu/iu}
  ]
  # An order and not a participle: the chickpeas beside can be «già cotti».
  @cook ~r/\b(?:ri)?(?:cuoci|(?:salta|rosola|scalda|lessa|sbollenta|stufa|griglia|dora|brasa)(?!t))/iu
  @warm ~r/\b(?:in|nella) (?:una )?padella|\b(?:in|nel) forno|\bmicroonde|a fuoco/iu
  # The same food again: «tagliale e saltale», «falli appassire in padella».
  @again ~r/\b(?:(?:ri)?(?:cuoci|salta|rosola|scalda|lessa|sbollenta|stufa|griglia|dora|brasa)|fal)l[aeio]\b|a fuoco/iu
  # Where another order begins inside a sentence.
  @orders ~r/,\s+(?:e |poi )*|\s(?:e|poi)\s+(?=(?:ri)?(?:cuoci|salta|rosola|scalda|lessa|sbollenta|stufa|griglia|dora|brasa|tosta|fa(?:i|ll[aeio])\b|taglia|servi|unisci|aggiungi|mescola|farcisci|condisci|completa|disponi|distribuisci|metti|passa|versa))/iu
  @uncooked ~r/\bcrud[aeio]\b|grattugi|julienne/iu

  @forms ~w(cubetti fette sbriciolato crema vellutato affumicato erbe crudo cotto)

  def feels, do: @feels

  # ------------------------------------------------------------------ state

  @doc "The rules that this kitchen can see and change, the last first. A pause that is over is gone."
  def list(body, today) do
    for r <- stored(body), r["on"] == true, not over?(r, today), do: r
  end

  @doc "The guesses the person said no to."
  def refused(body), do: for(r <- stored(body), r["on"] != true, do: r)

  @doc "The rules in force on a day."
  def active(body, %Date{} = date), do: list(body, date)

  defp stored(body), do: for(r <- List.wrap(body["rules"]), known?(r), do: r)

  # What another version wrote and this one does not read has no effect.
  defp known?(%{"id" => id, "about" => about, "feel" => feel} = r),
    do:
      is_binary(id) and is_binary(about) and feel in @feels and r["slot"] in [nil | @slots] and
        r["form"] in [nil | @forms] and (feel != "pause" or match?({:ok, _}, until(r))) and
        Enum.all?(~w(name because), &(is_nil(r[&1]) or is_binary(r[&1]))) and
        (not String.starts_with?(about, "dish:") or subject?(r))

  defp known?(_), do: false

  defp until(%{"until" => date}) when is_binary(date), do: Date.from_iso8601(date)
  defp until(_), do: :error

  defp over?(%{"feel" => "pause"} = r, today) do
    {:ok, last} = until(r)
    Date.after?(today, last)
  end

  defp over?(_, _), do: false

  @doc """
  Write a rule of the person: `"about"` and `"feel"`, with `"form"`, `"slot"` and,
  for a pause, `"until"` or a number of `"days"`. A rule about the same thing is
  replaced; a pause stays beside it, and leaves it there when it ends.
  """
  def add(body, attrs, today) do
    rule =
      attrs
      |> Map.take(~w(about form slot feel until name foods because))
      |> Map.reject(fn {_, value} -> value in [nil, "", []] end)
      |> plain()
      |> ending(attrs["days"], today)
      |> Map.merge(%{
        "from" => if(attrs["from"] == "guess", do: "guess", else: "you"),
        "since" => Date.to_iso8601(today),
        "on" => true
      })

    rule = Map.put(rule, "id", id(rule))
    others = for r <- stored(body), r["id"] != rule["id"], not over?(r, today), do: r

    cond do
      not valid?(rule, today) ->
        {:error, "Non ho capito questo gusto. Riprova."}

      Enum.count(others, &(&1["on"] == true)) >= @most ->
        {:error, "Hai già molti gusti salvati: togline uno."}

      true ->
        {:ok, Map.put(body, "rules", [rule | others])}
    end
  end

  defp plain(%{"about" => about, "form" => form} = rule) when is_binary(about),
    do: if(named?(about, form), do: Map.delete(rule, "form"), else: rule)

  defp plain(rule), do: rule

  defp ending(%{"feel" => "pause"} = rule, days, today) when is_integer(days) and days > 0,
    do: Map.put(rule, "until", today |> Date.add(days) |> Date.to_iso8601())

  defp ending(%{"feel" => "pause"} = rule, _, _), do: rule
  defp ending(rule, _, _), do: Map.delete(rule, "until")

  defp valid?(rule, today) do
    known?(rule) and not over?(rule, today) and subject?(rule) and
      (rule["form"] == nil or rule["form"] in forms(rule["about"])) and
      not (rule["from"] == "guess" and rule["feel"] in @hard)
  end

  defp subject?(%{"about" => "dish:" <> id, "name" => name, "foods" => [_ | _] = foods}),
    do: id != "" and is_binary(name) and Enum.all?(foods, &is_binary/1)

  defp subject?(%{"about" => "dish:" <> _}), do: false
  defp subject?(%{"about" => about}), do: is_map_key(catalogue(), about)

  # The same thing has the same id, on every device and for every guess.
  defp id(rule) do
    pause = if rule["feel"] == "pause", do: "pause"
    parts = [rule["about"], rule["form"], rule["slot"], pause]
    "g" <> Integer.to_string(:erlang.phash2(parts, 4_294_967_296), 36)
  end

  @doc "Say yes to a guess of `guesses/4`: from now on it weighs."
  def confirm(body, guess, today), do: add(body, Map.put(guess, "from", "guess"), today)

  @doc "Say no to a guess: it is not asked again. Beyond a number of them the oldest is forgotten."
  def refuse(body, guess, today) do
    others = for r <- stored(body), r["id"] != guess["id"], do: r
    no = Map.merge(guess, %{"on" => false, "since" => Date.to_iso8601(today)})
    {active, refused} = Enum.split_with([no | others], &(&1["on"] == true))
    Map.put(body, "rules", Enum.take(refused, @most) ++ active)
  end

  @doc "Take a rule away, at once. A guess that was accepted counts as refused."
  def revoke(body, id) do
    rules =
      Enum.flat_map(stored(body), fn
        %{"id" => ^id, "from" => "guess", "on" => true} = r -> [%{r | "on" => false}]
        %{"id" => ^id} -> []
        r -> [r]
      end)

    if rules == [], do: Map.delete(body, "rules"), else: Map.put(body, "rules", rules)
  end

  # --------------------------------------------------------------- subjects

  @doc "Every kind a rule can be about, with the forms that dishes can tell apart."
  def catalogue do
    key = {__MODULE__, :catalogue}

    case :persistent_term.get(key, nil) do
      nil ->
        kinds = read_catalogue()
        :persistent_term.put(key, kinds)
        kinds

      kinds ->
        kinds
    end
  end

  @touches ~w(hummus tahini olives avocado sundried_tomato pesto mayo nuts pistachios
              chocolate cocoa seeds)a

  defp read_catalogue do
    foods = Kitchen.catalog("catalog")

    found =
      for {_, food} <- foods,
          info = Bands.info(food),
          info.eligible,
          kind <- subjects(info, food),
          reduce: %{} do
        acc -> Map.update(acc, kind, MapSet.new(shapes(info)), &into(&1, shapes(info)))
      end

    Map.new(found, fn {kind, forms} ->
      forms = for f <- @forms, f in forms, not named?(kind, f), do: f
      {kind, if(length(forms) > 1, do: forms, else: [])}
    end)
  end

  # «Tofu affumicato» says its form already.
  defp named?(kind, form), do: is_binary(form) and form in String.split(kind)

  defp into(set, list), do: Enum.into(list, set)

  # The dressings and the drinks are on every plate: nobody has a rule for oil.
  defp subjects(info, food) do
    if info.role in @touches or
         (info.band != "T" and info.role not in [nil, :drink, :choc_drink]),
       do: kinds(info, food),
       else: []
  end

  defp shapes(%{role: :silken}), do: ["vellutato"]
  defp shapes(%{role: :smoked_tofu}), do: ["affumicato" | shapes(%{role: :tofu})]

  defp shapes(%{role: role}) when role in ~w(herb_tofu ready_tofu)a,
    do: ~w(erbe fette sbriciolato)

  defp shapes(%{role: :tofu}), do: ~w(cubetti fette sbriciolato crema)
  defp shapes(%{role: :vegetable, family: "carote"}), do: ~w(crudo cotto)
  defp shapes(%{role: role}) when role in @raw, do: ["crudo"]
  defp shapes(%{role: role}) when role in @cooked, do: ["cotto"]
  defp shapes(_), do: []

  @doc "The forms of a kind that a dish can tell apart."
  def forms(about), do: Map.get(catalogue(), about, [])

  @doc "The words for a food, the most precise first: tofu affumicato, tofu."
  def kinds(info, food) do
    drawers = for word <- @drawers, info.role in Plan.group(word), do: word
    tofu = if info.role in @tofu, do: ["tofu"], else: []
    precise = if Plates.role?(info.role), do: info.family, else: Habits.word(info, food)
    Enum.uniq(Enum.reject([precise], &is_nil/1) ++ tofu ++ drawers)
  end

  # How a food comes in a dish, from its role and from what the steps do to it.
  defp shape(%{role: :silken}, _), do: ["vellutato"]

  defp shape(%{role: role} = info, steps) when role in @tofu do
    said = for s <- steps, s =~ ~r/tofu/iu, do: s
    cuts = for {cut, words} <- @cuts, Enum.any?(said, &(&1 =~ words)), do: cut

    kind =
      cond do
        role == :smoked_tofu or info.family == "tofu affumicato" -> ["affumicato"]
        role in ~w(herb_tofu ready_tofu)a -> ["erbe"]
        true -> []
      end

    kind ++ cuts
  end

  defp shape(%{role: role} = info, steps) when role in @raw or role in @cooked do
    stem = info.family |> to_string() |> String.replace("cavolo cap", "cap") |> String.slice(0, 5)
    said = if stem == "", do: [], else: about(steps, stem)
    # The whole carrots are sold raw, and a step that cooks them says so.
    raw? = role in @raw or (role == :vegetable and info.family == "carote" and said != [])

    cond do
      Enum.any?(said, &cooked?(&1, stem, role)) -> ["cotto"]
      raw? or Enum.any?(said, &(&1 =~ @uncooked)) -> ["crudo"]
      true -> ["cotto"]
    end
  end

  defp shape(_, _), do: []

  # The sentences that name a food, each with the next when it goes on about it:
  # «Lava le carote. Saltale in padella.»
  defp about(steps, stem) do
    for {s, next} <- Enum.zip(steps, Enum.drop(steps, 1) ++ [""]),
        String.contains?(String.downcase(s), stem),
        do: if(next =~ ~r/^\s*\w+l[aeio]\b/iu, do: "#{s}, #{next}", else: s)
  end

  # The order that names the food, or one after it that takes it up again: in «Scalda la
  # piadina e farcisci con l’insalata» nobody cooks the salad. Leaves are cooked by an
  # order only, because they are often laid beside what comes out of the pan.
  defp cooked?(sentence, stem, role) do
    [named | later] =
      sentence
      |> String.downcase()
      |> String.split(@orders)
      |> Enum.drop_while(&(not String.contains?(&1, stem)))
      |> case do
        [] -> [""]
        parts -> parts
      end

    named =~ @cook or (role not in ~w(salad leaves)a and named =~ @warm) or
      Enum.any?(later, &(&1 =~ @again))
  end

  defp sentences(steps) when is_list(steps),
    do: Enum.flat_map(steps, &String.split(&1, ~r/[.;:]\s/))

  defp sentences(_), do: []

  @doc "What the pieces of a plate do to a product: the sentence of its card."
  def plate_steps(%{role: role, family: family}) do
    if role && Plates.role?(role),
      do: [Components.prep(Plates.component(role), family || "")],
      else: []
  end

  # --------------------------------------------------------------- verdicts

  @doc """
  What some rules say of a dish: `{:out, rule}` when one excludes it, or
  `{:ok, points, rules}`, where the points are a cost, below zero for what is
  liked. `slot` may be nil: then a rule for one meal says nothing. Whether a pause
  is over is for the caller, who takes the rules from `active/2`.
  """
  def verdict([], _, _, _, _), do: {:ok, 0.0, []}

  def verdict(rules, recipe, items, slot, foods) do
    matched =
      for {_, rule} = m <- matches(rules, recipe, items, foods),
          rule["slot"] in [nil, slot],
          do: m

    case Enum.find(matched, fn {_, r} -> r["feel"] in @hard end) do
      {_, rule} -> {:out, rule}
      nil -> {:ok, points(matched), matched |> Enum.map(&elem(&1, 1)) |> Enum.uniq()}
    end
  end

  @doc "Whether an active rule excludes a dish from a meal, on its day."
  def refuses?(body, recipe, items, {%Date{} = date, slot}, foods),
    do: match?({:out, _}, verdict(active(body, date), recipe, items, slot, foods))

  @doc "The rules that a dish meets, whatever the meal, as `{food id or :dish, rule}`."
  def matches([], _, _, _), do: []

  def matches(rules, recipe, items, foods) do
    steps = sentences(recipe["steps"])
    {dishes, kinds} = Enum.split_with(rules, &match?("dish:" <> _, &1["about"]))
    same = for r <- dishes, dish?(r, recipe, items), do: {:dish, r}

    same ++
      for {id, _} <- items,
          kinds != [],
          food = foods[id],
          m <- piece(kinds, food, Bands.info(food), steps),
          do: m
  end

  # With another brand on the plate it is still the dish that was refused.
  defp dish?(%{"about" => "dish:" <> id} = rule, recipe, items) do
    template = recipe["original_id"] || recipe["id"]

    (is_binary(rule["name"]) and rule["name"] == recipe["name"]) or
      (is_binary(template) and Habits.dish(recipe, template) == id) or
      foods?(rule, Map.keys(items))
  end

  # A composed plate has the same products in any quantity, and no other name.
  defp foods?(rule, ids), do: Enum.sort(ids) == Enum.sort(rule["foods"] || [])

  @doc "The rules that a product meets as a piece of a composed plate."
  def piece([], _, _), do: []
  def piece(rules, food, info), do: piece(rules, food, info, plate_steps(info))

  defp piece(rules, food, info, steps) do
    kinds = kinds(info, food)

    for %{"about" => about} = r <- rules,
        about in kinds,
        r["form"] == nil or r["form"] in shape(info, steps),
        do: {food["id"], r}
  end

  @doc "The rules about a whole plate made of these products."
  def plate([], _), do: []

  def plate(rules, ids),
    do: for(%{"about" => "dish:" <> _} = r <- rules, foods?(r, ids), do: {:dish, r})

  @doc "The points of some matches. For one food the most precise taste counts."
  def points([]), do: 0.0

  def points(matched) do
    matched
    |> Enum.filter(fn {_, r} -> is_map_key(@points, r["feel"]) end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.map(fn {_, rules} -> @points[Enum.max_by(rules, &precision/1)["feel"]] end)
    |> Enum.sum()
    |> max(@floor)
    |> min(@ceiling)
  end

  defp precision(r) do
    drawer? = r["about"] in ["tofu" | @drawers]

    Enum.count([r["form"], r["slot"]], & &1) * 2 + if(drawer?, do: 0, else: 1)
  end

  # ------------------------------------------------------------------- week

  @doc """
  The rules of a week as `Dispensa.Menu` reads them: each with `:last`, the last
  day it holds, from 0, and `:at`, the number of its meal in a day, or nil. Empty when
  there is nothing to respect.
  """
  def week(body, week) do
    monday = Date.from_iso8601!(week)

    for r <- stored(body), r["on"] == true, last = last(r, monday), last >= 0 do
      r
      |> Map.put(:last, last)
      |> Map.put(:at, Enum.find_index(@slots, &(&1 == r["slot"])))
    end
  end

  defp last(%{"feel" => "pause"} = r, monday), do: r |> until() |> elem(1) |> Date.diff(monday)
  defp last(_, _), do: 6

  @doc "Whether the matches of a dish keep it out of a meal, given its number in the week."
  def out?([], _), do: false

  def out?(matched, n) do
    Enum.any?(matched, fn {_, r} ->
      r["feel"] in @hard and r.at in [nil, rem(n, 4)] and div(n, 4) <= r.last
    end)
  end

  @doc "The points of a dish at a meal of the week."
  def cost([], _), do: 0.0
  def cost(matched, n), do: points(for {_, r} = m <- matched, r.at in [nil, rem(n, 4)], do: m)

  @doc """
  The recipes without those a rule keeps out of this meal: they lose their slots, as
  with `Dispensa.Tools.usable/3`. For the search in the pantry, which weighs nothing.
  """
  def usable(recipes, body, {_, slot} = place, foods) do
    case active(body, elem(place, 0)) do
      [] ->
        recipes

      rules ->
        Map.new(recipes, fn {id, r} ->
          out? = match?({:out, _}, verdict(rules, r, r["items"] || %{}, slot, foods))
          {id, if(out?, do: Map.put(r, "slots", []), else: r)}
        end)
    end
  end

  @doc "The products that a rule excludes in any form, for the lists where products are chosen."
  def barred(body, foods, {%Date{} = date, slot}) do
    rules =
      for r <- active(body, date),
          r["feel"] in @hard and r["form"] == nil and r["slot"] in [nil, slot],
          not String.starts_with?(r["about"], "dish:"),
          do: r["about"]

    if rules == [] do
      MapSet.new()
    else
      for {id, food} <- foods,
          Enum.any?(kinds(Bands.info(food), food), &(&1 in rules)),
          into: MapSet.new(),
          do: id
    end
  end

  @doc """
  The rules about foods that hold at a meal, `{date, slot}`, for the products that take the
  place of another one. Without a place there is none.
  """
  def at(_, nil), do: []

  def at(body, {%Date{} = date, slot}) do
    for r <- active(body, date),
        r["slot"] in [nil, slot] and not String.starts_with?(r["about"], "dish:"),
        do: r
  end

  @doc "The rules that exclude a whole dish from a meal, for the changes that could make it again."
  def refused_plates(_, nil), do: []

  def refused_plates(body, {%Date{} = date, slot}) do
    for %{"about" => "dish:" <> _} = r <- active(body, date),
        r["feel"] in @hard and r["slot"] in [nil, slot],
        do: r
  end

  @doc "Whether one of these rules is about a product, in any form."
  def about?(rules, food, info) do
    kinds = kinds(info, food)
    Enum.any?(rules, &(&1["about"] in kinds))
  end

  @doc "Whether one of these rules keeps a product out of its place on the plate."
  def keeps_out?([], _, _), do: false

  def keeps_out?(rules, food, info),
    do: Enum.any?(piece(rules, food, info), fn {_, r} -> r["feel"] in @hard end)

  @doc "The points of a product in its place, as in `points/1`."
  def weight([], _, _), do: 0.0
  def weight(rules, food, info), do: rules |> piece(food, info) |> points()

  @doc """
  The tastes in a few words for `Dispensa.Invention`, only those that hold at this meal.
  Nothing says when or why: `%{mai: [...], meno: [...], volentieri: [...]}`.
  """
  def told(body, {%Date{} = date, slot}) do
    for r <- Enum.take(Enum.filter(active(body, date), &(&1["slot"] in [nil, slot])), 20),
        reduce: %{} do
      acc ->
        key = %{"never" => :mai, "pause" => :mai, "less" => :meno}[r["feel"]] || :volentieri
        Map.update(acc, key, [name(r)], &(&1 ++ [name(r)]))
    end
  end

  # ---------------------------------------------------------------- guesses

  @shown 2

  @doc """
  What the votes, the diary and the answers about cooking suggest, as rules to
  confirm. The votes need at least three different dishes that agree and none that says
  the opposite. When two foods explain the same dishes nobody can tell which one it
  is, and nothing is asked. What `Dispensa.Trials.suggestions/2` finds about a food of
  the votes joins that question instead of making another one.
  """
  def guesses(body, recipes, foods, today) do
    facts = facts(body, recipes, foods, today)
    voted = voted(body, facts)

    body
    |> cooked(facts, foods)
    |> Enum.reduce(voted, &join/2)
    |> Enum.reject(&needless?(&1, list(body, today)))
    |> Enum.sort_by(&(&1["feel"] != "less"))
    |> Enum.take(@shown)
  end

  defp voted(body, facts) do
    said = for r <- stored(body), do: {r["about"], r["form"]}
    # Who answered about smoked tofu is not asked about tofu, from the same dishes.
    known? = fn {about, form} ->
      Enum.any?(said, fn {other, f} -> f == form and same_food?(about, other) end)
    end

    traits =
      for fact <- facts, {_, _} = trait <- fact.traits, reduce: %{} do
        acc -> Map.update(acc, trait, [fact], &[fact | &1])
      end

    found =
      for {{about, form} = trait, all} <- traits,
          not known?.(trait),
          guess = guess(about, form, Enum.split_with(all, & &1.low), facts),
          do: guess

    found
    |> Enum.reject(fn g -> Enum.any?(found, &rival?(&1, g)) end)
    |> Enum.sort_by(&{-length(&1.dishes), &1["about"], &1["form"]})
    |> Enum.map(&Map.drop(&1, [:dishes, :contrast]))
  end

  # A dish can come out badly for many reasons: a food that somebody votes high, or an
  # answer already given about it, is enough not to ask.
  defp cooked(body, facts, foods) do
    said = stored(body)

    for %{"about" => about} = guess <- Trials.suggestions(body, foods),
        is_map_key(catalogue(), about),
        not Enum.any?(said, &overlap?(&1, guess)),
        not Enum.any?(facts, &(&1.vote in [4, 5] and {about, guess["form"]} in &1.traits)),
        do: Map.put(guess, "id", id(guess))
  end

  # One question for one food.
  defp join(guess, asked) do
    case Enum.find_index(asked, &same_food?(&1["about"], guess["about"])) do
      nil -> asked ++ [guess]
      i -> List.update_at(asked, i, &both(&1, guess))
    end
  end

  defp both(%{"feel" => "less"} = voted, guess) do
    if overlap?(voted, guess),
      do: Map.update!(voted, "because", &"#{&1} #{guess["because"]}"),
      else: voted
  end

  defp both(voted, _), do: voted

  # The same food in the same form, or in any.
  defp overlap?(a, b) do
    same_food?(a["about"], b["about"]) and
      (a["form"] == b["form"] or nil in [a["form"], b["form"]])
  end

  # Who does not want a food at all is not asked about one of its forms.
  defp needless?(%{"feel" => "less"} = guess, rules) do
    Enum.any?(rules, fn r ->
      r["feel"] in ~w(never pause less) and r["form"] == nil and r["slot"] == nil and
        same_food?(r["about"], guess["about"])
    end)
  end

  defp needless?(_, _), do: false

  defp facts(body, recipes, foods, today) do
    known = Map.merge(recipes, body["recipes"] || %{})

    voted =
      for {id, vote} <- body["recipe_ratings"] || %{}, r = known[id], into: %{} do
        {Habits.dish(r, id), {vote, r, r["items"] || %{}}}
      end

    logged =
      for {week, plan} <- body["weeks"] || %{},
          {key, %{"done" => true} = meal} <- plan["meals"] || %{},
          not Extras.free?(meal),
          day = Date.add(Date.from_iso8601!(week), String.to_integer(String.first(key))),
          not Date.after?(day, today),
          r = Kitchen.recipe(meal, known),
          do: {Habits.dish(r, meal["id"]), r, Kitchen.items(meal, known)}

    eaten =
      for {dish, [_, _ | _] = times} <- Enum.group_by(logged, &elem(&1, 0)),
          {_, r, items} = hd(times),
          into: %{},
          do: {dish, {:eaten, r, items}}

    for {dish, {vote, r, items}} <- Map.merge(eaten, voted), vote != 3 do
      %{
        dish: dish,
        name: r["name"],
        vote: vote,
        low: vote in [1, 2],
        traits: traits(r, items, foods)
      }
    end
  end

  defp traits(recipe, items, foods) do
    steps = sentences(recipe["steps"])

    for {id, _} <- items,
        food = foods[id],
        info = Bands.info(food),
        subjects(info, food) != [],
        about <- subjects(info, food),
        form <- [nil | Enum.filter(shape(info, steps), &(&1 in forms(about)))],
        form != nil or about not in @drawers,
        uniq: true,
        do: {about, form}
  end

  # Three dishes voted low, and the same food liked in another form: the form is
  # what they do not like. Without that contrast, the food itself.
  defp guess(about, form, {[_, _, _ | _] = low, []}, facts) do
    contrast = if form, do: contrast(facts, about, form)

    if form == nil or contrast,
      do:
        question(about, form, "less", low, contrast, "voto basso a #{names(low)}#{but(contrast)}")
  end

  defp guess(about, form, {[], liked}, facts) do
    case for(%{vote: vote} = fact <- liked, vote in [4, 5], do: fact) do
      [_, _, _ | _] = voted ->
        other? = form != nil and Enum.any?(facts, &(&1.low and {about, nil} in &1.traits))

        if form == nil or other?,
          do: question(about, form, "more", voted, nil, "voto alto a #{names(voted)}")

      _ ->
        nil
    end
  end

  defp guess(_, _, _, _), do: nil

  defp question(about, form, feel, dishes, contrast, because) do
    rule = %{
      "about" => about,
      "feel" => feel,
      "from" => "guess",
      "because" => "Hai dato #{because}."
    }

    rule = if form, do: Map.put(rule, "form", form), else: rule

    Map.merge(rule, %{
      "id" => id(rule),
      :dishes => dishes |> Enum.map(& &1.dish) |> Enum.sort(),
      :contrast => contrast != nil
    })
  end

  defp contrast(facts, about, form) do
    Enum.find(Enum.sort_by(facts, & &1.name), fn fact ->
      not fact.low and {about, form} not in fact.traits and
        Enum.any?(fact.traits, &match?({^about, _}, &1))
    end)
  end

  defp but(nil), do: ""
  defp but(%{vote: :eaten, name: name}), do: ", mentre hai mangiato più volte «#{name}»"
  defp but(%{name: name}), do: ", mentre ti piace «#{name}»"

  defp names(dishes) do
    [last | first] = for d <- Enum.take(dishes, 3), do: "«#{d.name}»"
    if first == [], do: last, else: "#{Enum.join(Enum.reverse(first), ", ")} e #{last}"
  end

  # Two guesses from the same dishes: the one with a contrast wins, then the more
  # precise word for the same food. Two different foods cancel each other.
  defp rival?(a, b) do
    cond do
      a["id"] == b["id"] or a["feel"] != b["feel"] ->
        false

      a.dishes == b.dishes ->
        case {a.contrast, b.contrast} do
          {true, false} -> true
          {false, true} -> false
          _ -> not same_food?(a["about"], b["about"]) or wins?(a, b)
        end

      # The same thing said of fewer dishes adds nothing.
      true ->
        a["form"] == b["form"] and same_food?(a["about"], b["about"]) and
          b.dishes -- a.dishes == []
    end
  end

  # "tofu" and "tofu affumicato", not "mela" and "melanzane".
  defp same_food?(a, b),
    do: a == b or String.starts_with?(a, b <> " ") or String.starts_with?(b, a <> " ")

  defp wins?(a, b),
    do: {String.length(a["about"]), a["form"]} > {String.length(b["about"]), b["form"]}

  # ------------------------------------------------------------------ words

  @times %{
    "breakfast" => "a colazione",
    "lunch" => "a pranzo",
    "snack" => "a merenda",
    "dinner" => "a cena"
  }

  @doc "What a rule is about, in words: «Tofu a cubetti a merenda»."
  def subject(rule),
    do: Enum.join([capital(name(rule)) | List.wrap(@times[rule["slot"]])], " ")

  @doc "The food in its form, without the meal: «tofu a cubetti»."
  def name(%{"about" => "dish:" <> _, "name" => name}), do: "«#{name}»"
  def name(%{"about" => about} = rule), do: said(about, rule["form"])

  defp said(about, form), do: if(named?(about, form), do: about, else: shaped(about, form))

  defp shaped(about, nil), do: about
  defp shaped(about, "cubetti"), do: "#{about} a cubetti"
  defp shaped(about, "fette"), do: "#{about} a fette"
  defp shaped(about, "crema"), do: "#{about} in crema"
  defp shaped(about, "erbe"), do: "#{about} alle erbe"
  defp shaped(about, form) when form in ~w(crudo cotto), do: "#{about} #{agree(about, form)}"
  defp shaped(about, form), do: "#{about} #{form}"

  # The word agrees with the food, never with the person.
  defp agree(about, form) do
    stem = String.slice(form, 0..-2//1)

    cond do
      about in ["cavolfiore", "sedano rapa"] -> form
      about == "patate dolci" -> stem <> "e"
      about == "piselli e carote" -> stem <> "i"
      String.ends_with?(about, ~w(a e i)) -> stem <> String.last(about)
      true -> form
    end
  end

  @doc "The name of a form alone, for a choice: A cubetti, Vellutato, Cotta."
  def form_name(about, form),
    do: about |> said(form) |> String.replace_prefix("#{about} ", "") |> capital()

  @doc "What the person feels, in words."
  def feeling(%{"feel" => "never"}), do: "Mai"
  def feeling(%{"feel" => "less"}), do: "Meno spesso"
  def feeling(%{"feel" => "more"}), do: "Più spesso"
  def feeling(%{"feel" => "curious"}), do: "Mi incuriosisce"

  def feeling(%{"feel" => "pause"} = r) do
    {:ok, date} = until(r)
    "In pausa fino #{to(date.day)} #{month(date)}"
  end

  defp to(day) when day in [8, 11], do: "all’#{day}"
  defp to(day), do: "al #{day}"

  @months ~w(gennaio febbraio marzo aprile maggio giugno luglio agosto settembre ottobre
             novembre dicembre)
  defp month(date), do: Enum.at(@months, date.month - 1)

  @doc "The question of a guess."
  def ask(%{"feel" => "less"} = r), do: "#{subject(r)}: ti piace meno?"
  def ask(r), do: "#{subject(r)}: ne vuoi più spesso?"

  @doc """
  What a dish lets the person refuse, for «Non mi va così»: each food that says what
  the dish is, in its form when there is one.
  """
  def topics(recipe, items, foods) do
    steps = sentences(recipe["steps"])

    for {id, qty} <- items,
        food = foods[id],
        info = Bands.info(food),
        info.band in ~w(P U V B C) or info.role in [:hummus, :pesto],
        [about | _] = all <- [subjects(info, food)] do
      about = if "tofu" in all, do: "tofu", else: about
      form = Enum.find(shape(info, steps), &(&1 in forms(about)))

      form =
        if form in ~w(affumicato erbe), do: cut(shape(info, steps), about) || form, else: form

      {Bands.order(info.band), -qty, Map.reject(%{"about" => about, "form" => form}, &blank?/1)}
    end
    |> Enum.sort()
    |> Enum.map(&elem(&1, 2))
    |> Enum.uniq()
    |> Enum.take(4)
  end

  defp blank?({_, value}), do: is_nil(value)

  defp cut(shapes, about),
    do: Enum.find(shapes, &(&1 in ~w(cubetti fette sbriciolato crema) and &1 in forms(about)))

  @doc "The rule about a dish itself, to complete with a feeling."
  def dish(recipe, items) do
    id = recipe["original_id"] || recipe["id"]

    %{
      "about" => "dish:" <> Habits.dish(recipe, id),
      "name" => recipe["name"],
      "foods" => items |> Map.keys() |> Enum.sort()
    }
  end

  defp capital(<<first::utf8, rest::binary>>), do: String.upcase(<<first::utf8>>) <> rest
end
