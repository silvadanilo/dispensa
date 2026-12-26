defmodule Dispensa.Alternatives do
  @moduledoc """
  «Da provare»: once a week, one product that is better than one this kitchen
  eats by habit, or nothing at all.

  A `:better` product can take the place of the usual one: same kind of food,
  frozen only if the usual one is, prepared and seasoned to the same degree, and
  not less inviting. A `:change` is only offered now and then, beside a ready cooked
  vegetable, legume or sauce: another food that goes on the same part of the
  plate, never said to be a replacement. It is looked for only when nothing is
  better.

  The score starts from the weights of `Discovery.Ranking`. When the two labels
  have about the same energy it compares the grams per 100 g, else the grams per
  kcal. The share of vegetables declared in the ingredients adds up to six
  points, additives and a long list of ingredients up to three. A product needs
  the margin of «Lo compro?» and at least one gain that can be said in words.

  An answered product is not offered again for half a year: `body["alternatives"]`.
  """
  alias Dispensa.{Bands, Equivalents, Finder, Functions, Kitchen, Plan, Planner}
  alias Dispensa.{Rules, Shelf, Storage, Stores, Swaps}
  alias Dispensa.Discovery.{Ranking, Screen}

  @window 42
  @often 2
  # The margin of `Shelf`: below it two labels are practically the same.
  @margin 8
  # Energy this close and the label is compared gram by gram.
  @close 0.25
  @forget 26 * 7
  # A light soup is not changed for one that is a whole meal.
  @heavier 2.5
  # Dry staples and nuts: the same food under another brand: the labels differ, the food does not.
  @raw ~w(nuts savory_nuts cashews pistachios seeds dry_beans dry_lentils split_lentils dry_split_pulses
          dry_grain slow_grain rice flour chickpea_flour cornmeal dates dried_fruit
          crunchy_fruit puffed oil cold_oil spice salt textured_protein)a
  # Nobody eats these for their values.
  @treats ~w(chocolate chips candy cookies cakes choc_cakes pastry ice_cream)a
  # On the plate they are not a vegetable.
  @starchy ~r/\bpisell|\bmais\b/
  # From this much salt per 100 g, a product is only better with less of it.
  @salty 1.5
  # A protein food that loses more than this share of it is not better.
  @keep 0.75

  @soups ~w(ready_soup soup dry_soup soak_soup soup_mix gazpacho)a
  # Dressed, cooked or made of many foods by what they are.
  @seasoned @soups ++
              ~w(ready_meal sandwich steamed_dumplings stewed_legume curry vegetable_stew
                 ready_sauce rich_sauce pesto patty)a
  @frozen_raw ~w(frozen_vegetable frozen_spinach frozen_mushrooms)a
  @cooked ~r/al vapore|grigliat|griglia|\bcott|contorno/
  @loose ~w(fresh_vegetable raw_vegetable salad leaves tomato carrot banana fruit fresh_fruit)a
  @changeable ~w(cooked pulse sauce)
  # Nothing but another sauce of its kind does its work.
  @tomato ~w(ready_sauce sauce rich_sauce pesto)a

  @dressed ~r/pomodor|\bsugo\b|trifolat|rosmarin|\bcurry\b|condit|marinat|alle erbe|aromatich|arrost|grigliat|griglia|fritt|piccant|speziat|\bspezie\b|\bpesto\b|\baglio\b|\bolio\b|\bpepe\b|basilico|affumicat|teriyaki|\bsalsa\b|zenzero|peperoncino|\bbasil\b|curcuma|paprika|salvia|origano|\btimo\b|prezzemolo|soffritt|gratinat|caramell|agrodolce|\baceto\b|senape/
  @plain ~r/al naturale|al vapore|lessat/
  # What a name says of the flavour or of the use: both say it, or neither.
  @named [
    ~r/basil/,
    ~r/carciof/,
    ~r/barbabiet/,
    ~r/pomodor|arrabbiat/,
    ~r/peperon/,
    ~r/piccant|peperoncino/,
    ~r/funghi|porcin/,
    ~r/\bzucca\b/,
    ~r/spinac/,
    ~r/\bcurry\b/,
    ~r/\boliv[ae]\b/,
    ~r/affumicat|smoked/,
    ~r/\bceci\b/,
    ~r/lenticch/,
    ~r/fagiol|frijol|borlott|cannellin/,
    ~r/messican|mexican/,
    ~r/barista/,
    ~r/hamburger|hot ?dog/,
    ~r/ciocc|choc|cacao/,
    ~r/cannell|cinnamon|churro/,
    ~r/fragol|mirtill|lampon|frutti (rossi|di bosco)/,
    ~r/vanigl|vanill/
  ]
  @creamy ~r/vellutat|passato|\bcrema\b/

  @greens ~r/zucca|zucchin|carot|cipoll|pomodor|peperon[ei]|melanzan|spinac|broccol|cavol|verza|sedano|porr[oi]|finocch|funghi|carciof|asparag|fagiolin|bietol|bieta|radicch|insalata|lattuga|rucola|cetriol|barbabietol|rapa|cicoria|\bortaggi\b|\bverdur/
  # A flavour or a flour of a vegetable is not the vegetable.
  @not_green ~r/aroma|olio|amido|farina|fibra|estratto/
  @additive ~r/\be ?\d{3}[a-z]?\b|conservant|colorant|edulcorant|arom[ai]\b|antiossidant|addensant|emulsionant|stabilizzant|correttor/

  # -------------------------------------------------------------- habits

  @doc """
  The products eaten by habit, most eaten first, as `%{id, days, vote}`: eaten on
  at least two days of the last six weeks, or voted «Spesso» or «Preferito» and
  eaten once or at home. A product voted 1 or 2 is never a habit.
  """
  def habits(body, foods, recipes, today) do
    days = eaten(body, recipes, today)
    voted = for {id, v} <- body["ratings"] || %{}, v in [4, 5], into: %{}, do: {id, v}

    Enum.uniq(Map.keys(days) ++ Map.keys(voted))
    |> Enum.filter(&is_map_key(foods, &1))
    |> Enum.map(fn id ->
      count = days |> Map.get(id, MapSet.new()) |> MapSet.size()
      %{id: id, days: count, vote: (body["ratings"] || %{})[id]}
    end)
    |> Enum.filter(&habit?(&1, body))
    |> Enum.sort_by(&{-&1.days, -(&1.vote || 3), &1.id})
  end

  defp habit?(%{vote: vote}, _) when vote in [1, 2], do: false
  defp habit?(%{days: days}, _) when days >= @often, do: true

  defp habit?(%{id: id, days: days, vote: vote}, body),
    do: vote in [4, 5] and (days > 0 or (body["stock"][id] || 0) > 0)

  # The days each product was eaten, in the menu or beside it.
  defp eaten(body, recipes, today) do
    first = Date.add(today, 1 - @window)
    known = Map.merge(recipes, body["recipes"] || %{})

    menu =
      for {date, meal} <- logged(body),
          Date.compare(date, first) != :lt and Date.compare(date, today) != :gt,
          id <- meal_products(meal, known),
          do: {id, date}

    extras =
      for {day, entries} <- body["extras"] || %{},
          {:ok, date} <- [Date.from_iso8601(day)],
          Date.compare(date, first) != :lt and Date.compare(date, today) != :gt,
          %{"food" => id} <- entries,
          is_binary(id),
          do: {id, date}

    Enum.reduce(menu ++ extras, %{}, fn {id, date}, acc ->
      Map.update(acc, id, MapSet.new([date]), &MapSet.put(&1, date))
    end)
  end

  # The meals marked as eaten, with their date.
  defp logged(body) do
    for {week, %{"meals" => meals}} <- body["weeks"] || %{},
        {:ok, monday} <- [Date.from_iso8601(week)],
        {key, %{"done" => true} = meal} <- meals do
      {Date.add(monday, key |> String.split("-") |> hd() |> String.to_integer()), meal}
    end
  end

  defp meal_products(meal, known) do
    Enum.uniq(Map.keys(Kitchen.items(meal, known)) ++ Map.keys(meal["used"] || %{}))
  end

  # -------------------------------------------------------------- memory

  @doc "Keep the answer to an offered product, and forget those of half a year ago."
  def remember(body, new, answer, today) do
    kept =
      for {id, seen} <- body["alternatives"] || %{}, recent?(seen, today), into: %{} do
        {id, seen}
      end

    seen = %{"week" => Kitchen.week_id(today), "answer" => answer}
    Map.put(body, "alternatives", Map.put(kept, new, seen))
  end

  @doc "Whether a product was answered in the last 26 weeks."
  def offered?(body, id, today), do: recent?((body["alternatives"] || %{})[id], today)

  defp recent?(%{"week" => week}, today) do
    monday = Date.beginning_of_week(today)
    Date.diff(monday, Date.from_iso8601!(week)) < @forget
  end

  defp recent?(_, _), do: false

  # -------------------------------------------------------------- weekly

  @doc """
  The one offer of the week, or nil:
  `%{kind: :better | :change, old, new, gains, losses, dish, swap}`. `gains` and
  `losses` are `{key, before, after}` per 100 g or ml. `rows` is the shopping
  list: what is bought anyway is not offered. With `swap` the new product can
  take the place of the old one in every coming dish.
  """
  def weekly(%{body: body, foods: foods} = kitchen, recipes, today, days, rows) do
    case habits(body, foods, recipes, today) do
      [] ->
        nil

      habits ->
        context = context(kitchen, habits, today, rows)

        if found = best(habits, context, :better) || best(habits, context, :change) do
          describe(found, kitchen, recipes, today, days)
        end
    end
  end

  defp context(%{body: body, foods: foods}, habits, today, rows) do
    index = Bands.index(foods)

    %{
      body: body,
      foods: foods,
      index: index,
      today: today,
      skip:
        MapSet.new(
          Enum.map(habits, & &1.id) ++
            Enum.map(rows, & &1.id) ++
            for(%{"food" => id} <- body["list"] || [], do: id)
        ),
      avoided:
        MapSet.union(
          MapSet.new(Plan.containing(foods, body["plan"]["avoid"])),
          Rules.barred(body, foods, {today, nil})
        ),
      by_role: Enum.group_by(index, fn {_, info} -> role(info) end, &elem(&1, 0))
    }
  end

  defp role(%{role: role}) when role in [:ready_soup, :soup], do: :soup
  defp role(%{role: role}), do: role

  # The pair with the best score, weighed by how often the old product is eaten.
  defp best(habits, context, kind) do
    pairs =
      for %{id: old, days: days} <- habits,
          x = card(context, old),
          x.info.role != nil and x.info.role not in @raw and x.info.role not in @treats,
          kind == :better or changeable?(x),
          new <- candidates(x, context, kind),
          y = card(context, new),
          offerable?(y, context),
          fits?(kind, x, y),
          believable?(y.food),
          not saltier?(x.food, y.food),
          score = score(x, y, context.body),
          score >= @margin,
          gains = gains(x, y),
          worth_saying?(x, gains),
          keeps_protein?(x, y),
          keeps_fiber?(x.food, y.food),
          not heavier?(x, y) do
        %{
          kind: kind,
          old: old,
          new: new,
          gains: gains,
          losses: losses(x, y),
          rank: -score * max(days, 1)
        }
      end

    Enum.min_by(pairs, &{&1.rank, &1.new, &1.old}, fn -> nil end)
  end

  defp card(context, id),
    do: %{id: id, food: context.foods[id], info: context.index[id]}

  defp candidates(x, context, :better), do: context.by_role[role(x.info)] || []

  defp candidates(x, context, :change) do
    wanted = functions(x.info)

    for {_, ids} <- context.by_role,
        sample = context.index[hd(ids)],
        Enum.any?(functions(sample), &(&1 in wanted)),
        id <- ids,
        do: id
  end

  # A stew of vegetables is also a warm vegetable.
  defp functions(%{role: nil}), do: []
  defp functions(%{role: :vegetable_stew}), do: ["cooked", "sauce"]
  defp functions(info), do: Enum.filter(Functions.of(info), &(&1 in @changeable))

  defp changeable?(x),
    do: functions(x.info) != [] and x.info.role not in @tomato and not fresh?(x)

  # Sold loose, raw or still to cook from scratch.
  defp fresh?(%{food: food, info: info}) do
    info.role in @loose or food["store"] == "Base" or food["brand"] in [nil, "", "Generico"] or
      Screen.requires_cooking?(food)
  end

  defp offerable?(y, context) do
    %{id: id, food: food} = y
    vote = (context.body["ratings"] || %{})[id]

    id not in context.skip and is_nil(food["duplicate_of"]) and food["estimated"] != true and
      (is_nil(vote) or vote >= 3) and id not in context.avoided and
      sold?(food, context.body["stores"]["preferred"] || []) and
      not offered?(context.body, id, context.today) and
      Planner.suggestible_food?(id, food)
  end

  defp sold?(food, []), do: food["store"] not in [nil, "Altro"]
  defp sold?(food, preferred), do: Stores.preferred?(food, preferred)

  defp fits?(:better, x, y) do
    x.id != y.id and x.food["unit"] == y.food["unit"] and x.info.family == y.info.family and
      kept_alike?(x, y) and fresh?(x) == fresh?(y) and
      Screen.requires_cooking?(x.food) == Screen.requires_cooking?(y.food) and
      same_seasoning?(x, y) and same_flavour?(x, y) and not less_inviting?(x, y) and
      not Shelf.twin?(x.food, y.food)
  end

  # Another food, so that nothing is said to be replaced. What was eaten dressed
  # is not changed for something still to dress.
  defp fits?(:change, x, y) do
    x.info.family != y.info.family and x.info.band == y.info.band and not fresh?(y) and ready?(y) and
      (x.info.band != "V" or not Regex.match?(@starchy, Finder.plain(y.food["name"]))) and
      (seasoned?(x) != true or seasoned?(y) == true) and not Shelf.twin?(x.food, y.food)
  end

  # Plain frozen vegetables are still to cook: warming them is not enough.
  defp ready?(%{info: %{role: role}, food: food} = y) when role in @frozen_raw,
    do: seasoned?(y) == true or Regex.match?(@cooked, Finder.plain(food["name"]))

  defp ready?(_), do: true

  # A label with salt among the ingredients and none in the values is wrong.
  defp believable?(%{"salt" => salt, "ingredients" => listed})
       when is_number(salt) and salt < 0.05 and is_binary(listed),
       do: not Regex.match?(~r/(?<!senza )\bsale\b/, Finder.plain(listed))

  defp believable?(_), do: true

  defp saltier?(x, %{"salt" => salt}) when is_number(salt) and salt > @salty,
    do: not (is_number(x["salt"]) and salt < x["salt"])

  defp saltier?(_, _), do: false

  # Known for both. A frozen product does not replace a ready one, while a carton
  # of soup and a fresh one are opened and warmed in the same way.
  defp kept_alike?(x, y) do
    a = Storage.of(x.food, x.info.role)
    b = Storage.of(y.food, y.info.role)
    a != nil and b != nil and a == :frozen == (b == :frozen)
  end

  defp same_seasoning?(x, y) do
    a = seasoned?(x)
    a != nil and a == seasoned?(y)
  end

  # True, false, or nil when neither the name nor the ingredients say it. Oil in
  # the ingredients dresses a vegetable or a legume, not a bread or a drink.
  defp seasoned?(%{info: %{role: role}}) when role in @seasoned, do: true

  defp seasoned?(%{food: food, info: info}) do
    name = Finder.plain(food["name"])
    listed = Finder.plain(food["ingredients"])
    savoury = info.band in ~w(P V U) or info.role in ~w(potatoes warm_potatoes oven_potatoes)a

    cond do
      Regex.match?(@dressed, if(savoury, do: name <> " " <> listed, else: name)) -> true
      not savoury or listed != "" or Regex.match?(@plain, name) -> false
      true -> nil
    end
  end

  # Soups and ready meals are a change of flavour anyway, but a cream takes
  # the place of a cream only.
  defp same_flavour?(%{info: %{role: role}} = x, y) when role in @soups or role == :ready_meal,
    do: creamy?(x.food) == creamy?(y.food)

  defp same_flavour?(x, y), do: flavour(x) == flavour(y) and named(x.food) == named(y.food)

  defp creamy?(food), do: Regex.match?(@creamy, Finder.plain(food["name"]))

  defp named(food) do
    name = Finder.plain(food["name"])
    for {words, i} <- Enum.with_index(@named), Regex.match?(words, name), do: i
  end

  defp flavour(%{food: food, info: info}),
    do: info.role |> Equivalents.variant(info.label, food) |> elem(3)

  defp less_inviting?(x, y) do
    a = Equivalents.appeal(x.food)
    b = Equivalents.appeal(y.food)
    is_number(a) and is_number(b) and b < a
  end

  # -------------------------------------------------------------- score

  defp score(x, y, body) do
    targets = body["targets"]
    goal = body["profile"]["goal"]
    # A vegetable is not chosen for its protein.
    scale = if x.info.band == "V", do: %{protein: 0.3}, else: %{}

    lead =
      if close?(x.food["kcal"], y.food["kcal"]),
        do: Ranking.label_lead(y.food, x.food, targets, goal, scale),
        else: Ranking.lead(y.food, x.food, targets, goal, scale)

    if lead, do: lead + greens_bonus(x, y) + label_bonus(x.food, y.food), else: 0
  end

  defp close?(a, b) when is_number(a) and is_number(b),
    do: abs(a - b) <= @close * max(a, b)

  defp close?(_, _), do: false

  defp greens_bonus(%{info: %{band: band}} = x, y) when band in ~w(V U) do
    with a when is_number(a) <- greens(x.food),
         b when is_number(b) <- greens(y.food) do
      ((b - a) * 0.12) |> max(-6) |> min(6)
    else
      _ -> 0
    end
  end

  defp greens_bonus(_, _), do: 0

  @doc "The percentage of vegetables that the ingredients declare, or nil."
  def greens(food) do
    shares =
      for part <- parts(food["ingredients"]),
          Regex.match?(@greens, part) and not Regex.match?(@not_green, part),
          [_, share] <- [Regex.run(~r/(\d+(?:[.,]\d+)?)\s*%/, part)],
          do: share |> String.replace(",", ".") |> Float.parse() |> elem(0)

    if shares != [], do: min(Enum.sum(shares), 100.0)
  end

  # «26,6%» is one number and not two ingredients.
  defp parts(text), do: text |> Finder.plain() |> String.split(~r/[;(]|,(?!\d)/, trim: true)

  defp label_bonus(a, b) do
    if a["ingredients"] not in [nil, ""] and b["ingredients"] not in [nil, ""] do
      additives = additives(a) - additives(b)
      longer = length(parts(a["ingredients"])) - length(parts(b["ingredients"]))
      (additives + longer * 0.2) |> max(-3) |> min(3)
    else
      0
    end
  end

  defp additives(food),
    do: @additive |> Regex.scan(Finder.plain(food["ingredients"])) |> length()

  # -------------------------------------------------------------- gains

  # What the second product has better than the first, with both values.
  defp gains(x, y),
    do: for({key, _} <- Shelf.gains(y.food, x.food), do: {key, x.food[key], y.food[key]})

  # What it has worse, the usual value first too.
  defp losses(x, y), do: for({key, new, old} <- gains(y, x), do: {key, old, new})

  # Protein alone says nothing of a vegetable.
  defp worth_saying?(%{info: %{band: "V"}}, gains),
    do: Enum.any?(gains, &(elem(&1, 0) in ~w(fiber salt)))

  # Fewer calories alone may only be more water in the tin.
  defp worth_saying?(_, gains), do: Enum.any?(gains, &(elem(&1, 0) != "kcal"))

  # Legumes, tofu and burgers, and the soups that carry a meal.
  defp keeps_protein?(%{info: %{band: band}, food: a}, %{food: b}) do
    protein? = band == "P" or (band == "U" and (a["protein"] || 0) >= 4)

    not protein? or not is_number(a["protein"]) or
      (is_number(b["protein"]) and b["protein"] >= a["protein"] * @keep)
  end

  defp keeps_fiber?(%{"fiber" => a}, y) when is_number(a) and a >= 3,
    do: is_number(y["fiber"]) and y["fiber"] >= a * @keep

  defp keeps_fiber?(_, _), do: true

  defp heavier?(%{info: %{band: "U"}, food: %{"kcal" => a}}, %{food: %{"kcal" => b}})
       when is_number(a) and is_number(b),
       do: b > a * @heavier

  defp heavier?(_, _), do: false

  # -------------------------------------------------------------- the card

  defp describe(found, kitchen, recipes, today, days) do
    %{old: old, new: new, kind: kind} = found
    known = Map.merge(recipes, kitchen.body["recipes"] || %{})

    found
    |> Map.delete(:rank)
    |> Map.merge(%{
      dish: dish(kitchen.body, known, today, days, old),
      swap: kind == :better and Swaps.allowed?(kitchen, known, today, days, old, new)
    })
  end

  # The next dish that uses the product, else the last one eaten with it.
  defp dish(body, recipes, today, days, id) do
    coming = for {_, _, meal} <- Swaps.uses(body, recipes, today, days, id), do: meal

    past =
      for {date, meal} <- logged(body), is_map_key(Kitchen.items(meal, recipes), id) do
        {date, meal}
      end

    past = past |> Enum.sort_by(&elem(&1, 0), {:desc, Date}) |> Enum.map(&elem(&1, 1))

    Enum.find_value(coming ++ past, fn meal ->
      case Kitchen.recipe(meal, recipes) do
        %{"name" => name} -> name
        _ -> nil
      end
    end)
  end
end
