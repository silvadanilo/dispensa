defmodule Dispensa.Cookbook do
  @moduledoc """
  The real recipes of the authorised sites, kept by `Dispensa.Cookbook.Store`: a title, a link and
  the foods that were recognised, never a text or a photo of the source. A record may hold the
  `amounts` of the whole recipe in grams, of use only for their proportions and never shown,
  and the `minutes` that the site says, of preparation and from the start to the table.

  `search/3` starts from what is at home and says which recipes can be cooked now
  and which miss one or two foods. `dish/3` turns one of them into a dish of this
  kitchen: it picks a product for each food, first the ones at home, and
  `Dispensa.Cookbook.Doses` decides the grams from the goal of the meal. The dish is an
  ordinary recipe that keeps the title and the link: the method stays on the site.

  `browse/3` is the page: what can be cooked, or all the recipes, by kind of dish. A
  recipe read only in part (`"partial"`) and a sauce or spread that is not a meal are
  for browsing and searching: they are never offered to cook now, nor get doses.

  A dish takes the minutes of the site, or those of its products when they are more.
  Without them only the least is known, and the menus keep it away from hurried meals.

  Garlic, onion, spices, vinegar and the like were left aside when reading, and `more`
  counts the ingredients that nobody recognised: neither is ever said to be at home.

  The list may be missing: then there are no recipes, and nothing else changes.
  """
  alias Dispensa.{
    Bands,
    Costs,
    Equivalents,
    Finder,
    Invention,
    Kitchen,
    Offers,
    Plan,
    Planner,
    Plates
  }

  alias Dispensa.{Rules, Season, Stock, Stores}
  alias Dispensa.Cookbook.{Doses, Shelf, Store, Title}

  @stored {__MODULE__, :stored}
  @prefix "ricetta-"
  @groups [:main, :breakfast, :sweet]
  @main ~w(lunch dinner)
  # The kinds of dish, in the order of the page.
  @courses ~w(primo secondo zuppa insalata contorno panino antipasto salsa pane colazione dolce
              bevanda)
  # More foods to buy than this and a recipe comes only for who looks for it.
  @missing 2
  # Longer than this is a wait that has to be known the day before.
  @longest 180
  # More than the pantry can hold: what the list buys is enough for any dish.
  @plenty 100_000
  # Seasonings come after a real food that unlocks about as much.
  @condiments [
                "aceto",
                "aceto balsamico",
                "senape",
                "maionese",
                "salsa di soia",
                "tahina",
                "lievito",
                "limone",
                "concentrato di pomodoro",
                "olive",
                "capperi",
                "pomodori secchi"
              ] ++
                ["miso", "sciroppo d'acero", "sciroppo d’acero", "zucchero", "brodo"]

  @fruits ~w(ananas arancia banana fichi fragole kiwi mango mela melagrana mirtilli pera pesca uva) ++
            ["frutti di bosco", "lamponi freschi", "purea di mela"]

  # A glass of wine in the pan is no reason to give up the doses: the site says it.
  @aside ["vino bianco"]

  # Doughs, trays and jars: a serving for one says nothing of how to make them.
  @batch ~r/\b(muffins?|cakes?|cupcakes?|cookies?|biscott\w*|brownies?|blondies?|bread|breads|buns?|rolls?|scones?|bagels?|donuts?|doughnuts?|pie|pies|tarts?|crostat\w*|tort[ae]|tortin\w*|ciambell\w*|plumcake|brioche|cornett\w*|croissants?|galettes?|cobbler|crumble|strudel|quiche|frollin\w*|cheesecakes?|tiramisu|panettone|pandoro|colomba|muffin\w*|pancakes?|waffles?|crepes?|crespelle|focacci\w*|pizz\w*|pinsa|grissini|crackers?|taralli|bars?|barrett\w*|balls?|bites?|truffles?|tartufini|palline|cioccolatin\w*|fudge|bark|cups|granola|gelat\w*|ice cream|popsicles?|ghiacciol\w*|sorbett\w*|milk recipe|(?:oat|almond|hemp|soy|cashew|rice|coconut|nut) milk|latte di \w+|cream cheese(?!.*(?:pasta|alfredo))|formaggio spalmabile|homemade (?:peanut|almond|nut) butter|homemade vegan peanut butter|burro di \w+|nut spread|jam|marmellat\w*|confettur\w*|frosting|glassa|caramel sauce|bevande|fatt[oaei] in casa|homemade|substitut\w*|salsicc\w*|sausages?)\b/

  # -------------------------------------------------------------- recipes

  @doc """
  The recipes, read once. Each is a map with `:id`, `:title`, `:url`, `:site`, `:language`,
  `:group`, `:course`, `:forms`, `:needs`, `:amounts`, `:minutes` (`%{active, total}` or nil),
  `:more`, `:slots`, `:text` to search in
  and `:meal`, false for a side dish. `:partial` and `:extra`, a sauce or spread, are only for browsing.
  """
  def all, do: stored().recipes

  @doc "A recipe by its id, or nil."
  def get(id), do: stored().by_id[id]

  @doc "Whether the list says how long any of its recipes takes."
  def timed?, do: stored().timed

  @doc "The groups of the page: `:main`, `:breakfast` and `:sweet`."
  def groups, do: @groups

  @doc "Replace the list with the text of a file: `{:ok, count}` or `{:error, message}`."
  def replace(text) do
    with {:ok, count} <- Store.replace(text) do
      :persistent_term.erase(@stored)
      {:ok, count}
    end
  end

  # A database that does not answer is asked again: only what was read is kept.
  defp stored do
    case :persistent_term.get(@stored, nil) do
      nil ->
        case records() do
          {:ok, records} -> records |> shaped() |> tap(&:persistent_term.put(@stored, &1))
          :error -> shaped([])
        end

      stored ->
        stored
    end
  end

  # The tests bring a file of synthetic recipes.
  defp records do
    case Application.get_env(:dispensa, :cookbook) do
      nil -> {:ok, Store.records()}
      file -> {:ok, file |> File.read!() |> Jason.decode!()}
    end
  rescue
    _ in [DBConnection.ConnectionError, Postgrex.Error] -> :error
  end

  defp shaped(records) do
    recipes = build(records)

    %{
      recipes: recipes,
      timed: Enum.any?(recipes, & &1.minutes),
      by_id: Map.new(recipes, &{&1.id, &1}),
      needs: recipes |> Enum.flat_map(& &1.needs) |> Enum.uniq()
    }
  end

  @doc "The records of the file as recipes. One without a safe link is left out."
  def build(records) do
    for %{"id" => id, "title" => title, "url" => "https://" <> _ = url, "forms" => forms} = r <-
          records,
        {aside, forms} = Enum.split_with(forms, &(&1 in @aside)),
        forms != [] or r["partial"] == true do
      partial = r["partial"] == true
      {group, extra, course} = placed(r, forms)
      needs = forms |> Enum.map(&Shelf.need(&1, title)) |> Enum.uniq()
      savoury = group == :main or (group == :breakfast and savoury?(forms))
      text = Finder.plain(Enum.join([title | Enum.map(needs, &Shelf.name/1)], " "))

      %{
        id: id,
        title: title,
        url: url,
        site: r["site"],
        language: r["language"],
        group: group,
        course: course,
        partial: partial,
        extra: extra,
        savoury: savoury,
        slots: slots(group, savoury),
        forms: forms,
        needs: needs,
        amounts: amounts(r, title),
        minutes: minutes(r),
        more: (r["more"] || 0) + length(aside),
        meal: not savoury or Enum.any?(forms, &filling?/1),
        text: text,
        roots: Finder.roots(text)
      }
    end
  end

  # The grams of each need. A form without an amount, such as «q.b.», is left out.
  defp amounts(%{"amounts" => %{} = amounts, "forms" => forms}, title) do
    for form <- forms, grams = amounts[form], is_number(grams), grams > 0, reduce: %{} do
      told -> Map.update(told, Shelf.need(form, title), grams, &(&1 + grams))
    end
  end

  defp amounts(_, _), do: %{}

  defp minutes(%{"minutes" => %{"total" => total} = minutes})
       when is_integer(total) and total > 0 do
    active = minutes["active"]
    %{total: total, active: if(is_integer(active) and active in 1..total, do: active)}
  end

  defp minutes(_), do: nil

  @doc "The kinds of dish that a recipe can be, in the order of the page."
  def courses, do: @courses

  defp slots(:main, _), do: @main
  defp slots(:breakfast, true), do: ["breakfast" | @main]
  defp slots(:breakfast, false), do: ~w(breakfast snack)
  defp slots(:sweet, _), do: ~w(snack)

  # `{group, only for browsing, course}`. An Italian title says the course first.
  defp placed(%{"language" => "it"} = record, forms) do
    course = italian(record, forms)

    group =
      case course do
        "dolce" -> :sweet
        course when course in ~w(colazione bevanda) -> :breakfast
        _ -> :main
      end

    extra =
      case course do
        "salsa" -> not plate?(forms)
        "bevanda" -> not (Title.plain(record["title"]) =~ ~r/frapp|frullat|smoothie|shake/)
        _ -> false
      end

    {group, extra, course}
  end

  defp placed(record, forms) do
    {group, extra} = if group = group(record), do: {group, false}, else: {:main, true}
    {group, extra, course(record, group, extra, forms)}
  end

  defp italian(%{"title" => title} = record, forms) do
    site = if record["course"] in @courses, do: record["course"]
    # The site files «ceci con salsa» with the sauces.
    site = if site == "salsa" and Title.sauce_beside?(title), do: nil, else: site

    site = if site == "colazione" and savoury?(forms), do: nil, else: site

    course =
      case Title.course(title, forms) do
        {:sure, course} -> course
        {:hint, course} -> site || course
        nil -> site || untitled(record, forms)
      end

    # A sweet for breakfast is a breakfast.
    if course == "dolce" and Title.plain(title) =~ ~r/colazione/, do: "colazione", else: course
  end

  # A title that names no dish: what was read of the page, then the foods.
  defp untitled(%{"kind" => kind, "taste" => taste, "title" => title}, forms) do
    cond do
      kind in ~w(zuppa insalata) -> kind
      kind == "colazione" and not savoury?(forms) -> kind
      kind == "frullato" -> "bevanda"
      kind in ["crema dolce", "dolce"] and sweetable?(forms) -> "dolce"
      taste == "sweet" and sweetable?(forms) -> "dolce"
      kind == "salsa" and not Title.sauce_beside?(title) -> "salsa"
      true -> food_course(forms)
    end
  end

  # Chocolate says a sweet, whatever else is in it.
  defp sweetable?(forms),
    do: not savoury?(forms) or Enum.any?(forms, &(&1 in ["cacao amaro", "cioccolato fondente"]))

  # The site calls sweet a tofu with maple syrup: the foods decide.
  defp group(%{"kind" => kind, "taste" => taste, "forms" => forms} = record) do
    cond do
      kind in ~w(insalata zuppa) -> :main
      kind in ~w(colazione frullato) -> :breakfast
      kind == "crema dolce" -> :sweet
      kind == "salsa" -> if(taste != "sweet" and plate?(forms), do: :main)
      kind == "dolce" and taste == "sweet" -> if(only_named?(record), do: :main, else: :sweet)
      savoury?(forms) -> :main
      taste == "sweet" -> :sweet
      true -> :main
    end
  end

  # «Sweet & spicy tofu» is dinner, a cheesecake with tofu is not.
  @dinner ~w(tempeh peperoni pomodorini funghi mais fagioli) ++ ["salsa di soia", "fagioli neri"]
  defp only_named?(%{"title" => title, "forms" => forms}) do
    title = Finder.plain(title)
    any? = fn list -> Enum.any?(forms, &(&1 in list)) end

    not any?.(["cacao amaro", "cioccolato fondente"]) and
      (any?.(@dinner) or
         (savoury?(forms) and not Regex.match?(@batch, title) and
            (title =~ ~r/\bsweet\b/ or not any?.(@fruits))))
  end

  # A curry is a sauce for its site. A cream of chickpeas to spread is not a meal.
  defp plate?(forms) do
    "tofu" in forms or "tempeh" in forms or "pasta" in forms or "riso" in forms or
      (Enum.any?(forms, &filling?/1) and Enum.count(forms, &vegetable?/1) > 1)
  end

  @proteins ~w(tofu tempeh ceci fagioli lenticchie piselli edamame) ++
              ["tofu affumicato", "tofu alle erbe", "fagioli neri", "generico:legumi"] ++
              ["generico:fagioli", "farina di ceci"]
  @bases ~w(pasta riso cereali patate pane piadina gnocchi) ++ ["cous cous"]
  @vegetables ~w(asparagi barbabietole bieta broccoli carciofi carote cavolfiore cavolini cetrioli
                 fagiolini finocchi funghi insalata mais melanzane peperoni pomodorini porri spinaci
                 zucca zucchine sugo) ++
                ["cavolo nero", "cavolo cappuccio", "generico:verdura a foglia"]
  @savoury ["salsa di soia", "maionese", "pomodori secchi", "olive", "hummus"]
  # A sweet can hold these, and cocoa says that it is one.
  @either ~w(carote zucca spinaci zucchine pane riso cereali patate barbabietole cetrioli)

  @grains ["pasta", "pasta di legumi", "pasta ripiena", "riso", "gnocchi", "cereali"] ++
            ["cous cous", "polenta"]
  @seconds @proteins ++ ["seitan", "proteine vegetali", "falafel", "bocconcini"]
  @sides @vegetables ++
           ["patate", "patate dolci", "cavolini", "verza", "cime di rapa", "friarielli"]

  defp food_course(forms) do
    any? = fn list -> Enum.any?(forms, &(&1 in list)) end

    cond do
      any?.(["piadina"]) -> "panino"
      any?.(@grains) -> "primo"
      any?.(@seconds) -> "secondo"
      any?.(@sides) -> "contorno"
      true -> nil
    end
  end

  defp filling?(form), do: form in @proteins or form in @bases
  defp vegetable?(form), do: form in @vegetables

  defp savoury?(forms) do
    told = (@proteins ++ @vegetables ++ @savoury ++ ~w(pasta piadina gnocchi)) -- @either
    sweet? = Enum.any?(forms, &(&1 in ["cacao amaro", "cioccolato fondente" | @fruits]))

    Enum.any?(forms, &(&1 in told)) or
      (not sweet? and Enum.any?(forms, &(&1 in @either)) and "olio" in forms)
  end

  # -------------------------------------------------------------- course

  # Older records do not say their course: the title, then the foods, tell it.
  defp course(%{"course" => course}, _, _, _) when course in @courses, do: course
  defp course(_, _, true, _), do: "salsa"
  defp course(_, :sweet, _, _), do: "dolce"
  defp course(%{"kind" => "frullato"}, _, _, _), do: "bevanda"
  defp course(%{"kind" => "crema dolce"}, _, _, _), do: "dolce"
  defp course(%{"kind" => "colazione"}, _, _, _), do: "colazione"
  defp course(_, :breakfast, _, _), do: "colazione"
  defp course(%{"kind" => kind}, _, _, _) when kind in ~w(zuppa insalata), do: kind

  defp course(%{"title" => title}, _, _, forms),
    do: titled_course(Finder.plain(title)) || food_course(forms)

  # The first that matches wins: «burger di lenticchie» is a panino, not a secondo.
  @titles [
    {"panino",
     ~r/\b(piadin[ae]|burgers?|panin[oi]|wraps?|toasts?|sandwich(es)?|tramezzin[oi]|tacos?)\b/},
    {"antipasto", ~r/\b(antipast\w*|bruschett\w*|crostin[oi])\b/},
    {"zuppa", ~r/\b(zupp[ae]|minestr\w*|vellutat[ae]|soup|chowder)\b/},
    {"insalata", ~r/\b(insalat[ae]|salad)\b/},
    {"primo",
     ~r/\b(risott\w*|lasagn\w*|pasta|spaghett\w*|gnocch\w*|tagliatelle|penne|fusilli|noodles?|ramen|cannelloni|ravioli|tortellini|carbonara|polenta|cous ?cous|tagliolini|mezze maniche|linguine|fettuccine|pappardelle|orecchiette|trofie|paccheri|bucatini|tortell[io])\b/},
    {"secondo",
     ~r/\b(polpett\w*|cotolett\w*|spezzatino|arrosto|scaloppin\w*|seitan|tofu|tempeh|falafel|frittata|farinata)\b/},
    {"pane", ~r/\b(pane|bread|focacc\w*|grissini|crackers?|taralli|pizz(a|e|etta|ette)|pinsa)\b/}
  ]

  defp titled_course(title),
    do: Enum.find_value(@titles, fn {course, words} -> Regex.match?(words, title) && course end)

  # -------------------------------------------------------------- kitchen

  @doc """
  What a search needs to know of a kitchen, computed once for all its groups and
  words: `stock` is what is at home, without what expired. The staples of
  `Dispensa.Stock` are taken for granted, and nothing else. The `barred` products
  are as good as avoided, at home too.
  """
  def kitchen(body, foods, stock, barred \\ MapSet.new()) do
    shelf = Shelf.index(foods, stored().needs)
    choices = choices(body, foods, stock, barred)
    needs = stored().needs
    at_hand = for {id, _} <- choices.stock, home?(choices, id), into: MapSet.new(), do: id

    home = %{
      plate: at_home(needs, shelf, at_hand, choices, :plate),
      bowl: at_home(needs, shelf, at_hand, choices, :bowl)
    }

    # Nothing of the kind is left after the choices of the person.
    refused =
      for need <- needs,
          ids = shelf[need] || [],
          ids != [] and not Enum.any?(ids, &allowed?(choices, &1)),
          into: MapSet.new(),
          do: need

    %{home: home, refused: refused, out: out(body)}
  end

  defp at_home(needs, shelf, at_hand, choices, style) do
    fit = for id <- at_hand, enough?(choices, id, style), into: MapSet.new(), do: id
    known = for {need, ids} <- shelf, Enum.any?(ids, &(&1 in fit)), into: MapSet.new(), do: need
    for need <- needs, need in known, into: MapSet.new(), do: need
  end

  # Dishes voted «Mai», and those that name something the person avoids.
  defp out(body) do
    avoid = body["plan"]["avoid"] || []

    never =
      for {id, 1} <- body["recipe_ratings"] || %{},
          %{"template" => @prefix <> recipe} <- [body["recipes"][id]],
          into: MapSet.new(),
          do: recipe

    if avoid == [],
      do: never,
      else: MapSet.union(never, Plan.mentioning(Enum.map(all(), &{&1.id, &1.text}), avoid))
  end

  defp choices(body, foods, stock, barred) do
    %{
      foods: foods,
      stock: Stock.with_staples(stock),
      ratings: body["ratings"] || %{},
      stores: body["stores"],
      avoid: MapSet.union(barred, MapSet.new(Plan.excluded(foods, body["plan"])))
    }
  end

  defp selection(choices, body, today) do
    Map.merge(choices, %{
      targets: body["targets"],
      unit_prices: Costs.unit_prices(body, choices.foods, today)
    })
  end

  defp allowed?(choices, id) do
    is_map_key(choices.foods, id) and choices.ratings[id] != 1 and id not in choices.avoid and
      (home?(choices, id) or not Stores.stock_only?(choices.foods[id], choices.stores))
  end

  defp home?(choices, id),
    do: (choices.stock[id] || 0) > 0 and is_map_key(choices.foods, id)

  defp enough?(choices, id, style) do
    food = choices.foods[id]

    home?(choices, id) and choices.ratings[id] != 1 and id not in choices.avoid and
      choices.stock[id] >= Doses.least(food, Bands.info(food), style)
  end

  # --------------------------------------------------------------- search

  @doc """
  The recipes of a group for a kitchen from `kitchen/3`, the ones to cook now first.
  Each is `%{recipe, have, missing}`, with the names of the foods. With words, the title
  or a food has to hold each of them, and recipes that miss more than two foods come
  too, with the partial ones and the sauces last.
  """
  def search(kitchen, group, query \\ "") when group in @groups do
    kitchen
    |> found(group, :home, Offers.words(query || ""))
    |> Enum.sort_by(&near(&1))
    |> Enum.map(&row/1)
  end

  @doc """
  One page of a group. `opts` has the `:view`, `:home` for what can be cooked and `:all`
  for every recipe, the `:query`, the `:course` and `:italian` filters, the `:date`
  that orders `:all`, and in `:shown` how many rows each section has. With `:limit`, the
  minutes of the meal, each section of `:home` has first what fits, then what nobody
  timed, then what takes longer. With `:within`, only the recipes known to take no more
  than those minutes stay, and `:quick` counts those of `:quick_within`.

  `:sections` are `%{key, total, other, rows}`, with `key` 0 to 3 by the foods missing,
  or `:all`; `other` says that some rows are there whatever they miss. Only the rows
  shown are built. `:courses` counts the recipes of each course, `:italian` the Italian
  ones and `:quick` the short ones, each under the other filters.
  """
  def browse(kitchen, group, opts) when group in @groups do
    %{view: view, course: course, italian: italian} = opts
    found = found(kitchen, group, view, Offers.words(opts.query))
    quick = &within?(&1, opts[:quick_within])
    timely = if opts[:within], do: Enum.filter(found, &within?(&1, opts.within)), else: found
    spoken = if italian, do: Enum.filter(timely, &italian?/1), else: timely
    kind = Enum.filter(timely, &of_course?(&1, course))
    short = Enum.filter(found, &(of_course?(&1, course) and (not italian or italian?(&1))))

    %{
      sections: sections(view, Enum.filter(spoken, &of_course?(&1, course)), opts),
      courses: Enum.frequencies_by(spoken, &elem(&1, 0).course),
      italian: Enum.count(kind, &italian?/1),
      quick: Enum.count(short, quick)
    }
  end

  defp of_course?(_, nil), do: true
  defp of_course?({recipe, _, _}, course), do: recipe.course == course

  defp within?({%{minutes: %{total: total}}, _, _}, most) when is_integer(most),
    do: total <= most

  defp within?(_, _), do: false

  # What a kitchen lets be seen: `{recipe, missing, at_home}`.
  defp found(kitchen, group, view, words) do
    stemmed = Enum.map(words, &{&1, Finder.stem(&1)})

    for recipe <- all(),
        recipe.group == group,
        recipe.id not in kitchen.out,
        not Enum.any?(recipe.needs, &(&1 in kitchen.refused)),
        home = kitchen.home[style(recipe)],
        count = Enum.count(recipe.needs, &(&1 not in home)),
        view == :all or words != [] or (count <= @missing and not restricted?(recipe)),
        Enum.all?(stemmed, &Finder.has?(recipe.text, recipe.roots, &1)) do
      {recipe, count, home}
    end
  end

  defp restricted?(recipe), do: recipe.partial or recipe.extra
  defp italian?({recipe, _, _}), do: recipe.language == "it"

  defp bucket({recipe, count, _}), do: if(restricted?(recipe), do: 3, else: min(count, 3))

  defp near({recipe, count, _} = found, limit \\ nil) do
    {bucket(found), restricted?(recipe), count, pace(found, limit), recipe.more, not recipe.meal,
     recipe.language != "it", :erlang.phash2(recipe.id)}
  end

  # What fits the meal, what nobody timed, what takes longer.
  defp pace(_, nil), do: 0
  defp pace({%{minutes: nil}, _, _}, _), do: 1
  defp pace(found, limit), do: if(within?(found, limit), do: 0, else: 2)

  # Italian first, then other recipes every day, whatever is at home.
  defp daily({recipe, _, _}, date),
    do: {recipe.language != "it", :erlang.phash2({date, recipe.id})}

  defp sections(_, [], _), do: []

  defp sections(:all, found, opts),
    do: [section(:all, found, &daily(&1, opts.date), opts)]

  defp sections(:home, found, opts) do
    by = Enum.group_by(found, &bucket/1)
    for n <- 0..3, rows = by[n], do: section(n, rows, &near(&1, opts[:limit]), opts)
  end

  defp section(key, found, order, opts) do
    rows = found |> Enum.sort_by(order) |> Enum.take(opts.shown[key])

    %{
      key: key,
      total: length(found),
      other: Enum.any?(found, &restricted?(elem(&1, 0))),
      rows: Enum.map(rows, &row/1)
    }
  end

  defp row({recipe, _, home}) do
    {have, missing} = Enum.split_with(recipe.needs, &(&1 in home))
    %{recipe: recipe, have: names(have), missing: names(missing)}
  end

  defp names(needs), do: Enum.map(needs, &Shelf.name/1)
  defp style(recipe), do: if(recipe.savoury, do: :plate, else: :bowl)

  # -------------------------------------------------------------- unlocks

  @doc """
  The foods that, bought alone, open the most real recipes: main meals that miss
  exactly that one. `stock` is what is at home plus what the list is buying, and
  the products of `body["list"]` count too. Each row is
  `%{need, name, food, count, recipes}`, the best first, with a product sold in a
  preferred shop. A food with no such product is left out.
  """
  def unlocks(body, foods, stock, today, limit \\ 3) do
    listed = for %{"food" => id} <- body["list"] || [], into: %{}, do: {id, @plenty}
    stock = Map.merge(stock, listed)
    # What a taste rules out at every meal is not worth buying, nor cooking.
    barred = Rules.barred(body, foods, {today, nil})
    kitchen = kitchen(body, foods, stock, barred)
    # A shopping suggestion has no serving or meal target yet.
    choices =
      choices(body, foods, stock, barred)
      |> Map.put(:unit_prices, Costs.unit_prices(body, foods, today))

    shelf = Shelf.index(foods, stored().needs)

    all()
    |> Enum.flat_map(&one_short(&1, kitchen))
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.sort_by(fn {need, recipes} -> worth(need, recipes) end)
    |> Stream.map(&unlock(&1, shelf, choices, today))
    |> Stream.reject(&is_nil/1)
    |> Enum.reduce_while([], &varied(&1, &2, limit))
    |> Enum.reverse()
  end

  # The recipe with its only missing food, or nothing.
  defp one_short(%{group: :main, meal: true, partial: false, extra: false} = recipe, kitchen) do
    home = kitchen.home[style(recipe)]

    with false <- recipe.id in kitchen.out,
         false <- Enum.any?(recipe.needs, &(&1 in kitchen.refused)),
         [need] <- Enum.reject(recipe.needs, &(&1 in home)) do
      [{need, recipe}]
    else
      _ -> []
    end
  end

  defp one_short(_, _), do: []

  # Recipes with nothing else to check weigh the most, the others a quarter.
  defp worth({form, _} = need, recipes) do
    clean = Enum.count(recipes, &(&1.more == 0))
    weight = if form in @condiments, do: 0.6, else: 1
    {-weight * (clean + 0.25 * (length(recipes) - clean)), Shelf.name(need)}
  end

  defp unlock({need, recipes}, shelf, choices, today) do
    preferred = choices.stores["preferred"] || []

    ids =
      for id <- shelf[need] || [],
          allowed?(choices, id),
          not home?(choices, id),
          not Stores.outside?(choices.foods[id], preferred),
          do: id

    if id = best(ids, choices, %{savoury: true}, "", today) do
      recipes = Enum.sort_by(recipes, &{&1.more, &1.language != "it", :erlang.phash2(&1.id)})

      %{
        need: need,
        name: Shelf.name(need),
        food: choices.foods[id],
        count: length(recipes),
        recipes: recipes
      }
    end
  end

  # Two rows that stand for the same kind of food say the same thing.
  defp varied(row, picked, limit) do
    families = row.need |> elem(0) |> Shelf.families()

    same? =
      Enum.any?(picked, fn other ->
        other.food["id"] == row.food["id"] or
          Enum.any?(Shelf.families(elem(other.need, 0)), &(&1 in families))
      end)

    picked = if same?, do: picked, else: [row | picked]
    if length(picked) < limit, do: {:cont, picked}, else: {:halt, picked}
  end

  # ----------------------------------------------------------------- dish

  @doc """
  A recipe as a dish for one meal. `kitchen` holds `:body`, `:foods`, `:recipes`, `:today`
  and, when the page knows what was already eaten, the `:goal` of the meal with its `:kcal`
  and `:protein`.

  `{:ok, dish}` has `:recipe` and `:meal`, as in `Dispensa.Discover`, with `:totals`, `:goal`,
  `:ingredients` and `:followed`, true when the grams keep the proportions of the recipe. `{:no_doses, dish}` has only the ingredients: the recipe is a dough, a
  side dish, a sauce, read only in part, or holds something that the app does not know how to
  weigh. An
  ingredient is `%{name, food, qty, missing}`, without a food when no product is known.
  """
  def dish(recipe, %{body: body, foods: foods} = kitchen, {date, slot} = place) do
    stock = Offers.for_meal(body, foods, kitchen.recipes, date, slot, kitchen.today)
    choices = choices(body, foods, stock, Rules.barred(body, foods, place))
    picked = pick(recipe, selection(choices, body, kitchen.today), date)
    goal = kitchen[:goal] || goal(body, place)

    told = told(recipe, picked)

    pieces =
      for {_, %{} = food} <- picked do
        Doses.piece(food, usable(choices, food["id"], recipe), told[food["id"]])
      end

    options = options(recipe, body)

    with true <- weighable?(recipe, picked),
         {:ok, items} <- Doses.choose(pieces, goal, options) do
      followed = Doses.follows?(pieces, options)
      composed = compose(recipe, items, foods, followed)

      {:ok,
       %{
         recipe: composed,
         meal: %{"id" => composed["id"], "items" => items},
         totals: Planner.totals(foods, items),
         goal: goal,
         followed: followed,
         ingredients: listed(picked, items, choices)
       }}
    else
      _ -> {:no_doses, %{goal: goal, ingredients: listed(picked, %{}, choices)}}
    end
  end

  @doc "The energy and the proteins that the plan gives to a meal."
  def goal(body, {date, slot}) do
    targets = body["targets"]
    kcal = Enum.at(body["plan"]["days"] || [], Date.day_of_week(date) - 1) || targets["kcal"]

    Invention.goal(%{
      body: body,
      slot: slot,
      meals: for(s <- Kitchen.slots(), do: %{slot: s, state: :empty}),
      eaten: %{kcal: 0, protein: 0},
      target: %{kcal: kcal, protein: targets["protein"]}
    })
  end

  defp weighable?(recipe, picked) do
    Enum.all?(picked, &elem(&1, 1)) and recipe.meal and not restricted?(recipe) and
      not Regex.match?(@batch, Finder.plain(recipe.title))
  end

  defp options(recipe, body) do
    title = Finder.plain(recipe.title)
    base = if recipe.savoury, do: 2100, else: 2400

    %{
      style: style(recipe),
      scale: (body["targets"]["kcal"] || base) / base,
      cold: title =~ ~r/overnight|notte|fredd|frigo/,
      whole: Map.keys(body["use_whole"] || %{})
    }
    |> Map.merge(if thick?(recipe, title), do: %{chia: true}, else: %{})
  end

  # Chia seeds are the pudding, not something on top of it.
  defp thick?(recipe, title),
    do:
      title =~ ~r/chia/ and title =~ ~r/budin|pudding|crema|parfait/ and
        "avena" not in recipe.forms

  defp usable(choices, id, recipe),
    do: if(enough?(choices, id, style(recipe)), do: choices.stock[id], else: 0)

  # The grams of the recipe for each product. One carton that stands for two
  # drinks holds both amounts.
  defp told(recipe, picked) do
    by_need = Map.new(picked, fn {need, food} -> {need, food && food["id"]} end)

    Enum.reduce(recipe.amounts, %{}, fn {need, grams}, told ->
      id = by_need[need] || stand_in(need, picked)
      if id, do: Map.update(told, id, grams, &(&1 + grams)), else: told
    end)
  end

  defp stand_in(need, picked) do
    families = Shelf.families(elem(need, 0))

    Enum.find_value(picked, fn {_, food} ->
      food && Bands.info(food).family in families && food["id"]
    end)
  end

  # A product for each food, never the same one twice: two drinks in a recipe can
  # both be the one carton that is there, and then it is one ingredient.
  defp pick(recipe, choices, date) do
    shelf = Shelf.index(choices.foods, stored().needs)
    title = Finder.plain(recipe.title)
    needs = Enum.sort_by(recipe.needs, fn {form, _} -> length(Shelf.families(form)) end)

    {picked, _} =
      Enum.reduce(needs, {[], []}, fn need, {picked, taken} ->
        options = for id <- shelf[need] || [], allowed?(choices, id), do: id
        free = options -- taken
        best = best(free, choices, recipe, title, date)
        again? = options != free and (is_nil(best) or usable(choices, best, recipe) == 0)

        if again?,
          do: {picked, taken},
          else: {[{need, best && choices.foods[best]} | picked], [best | taken]}
      end)

    order = Map.new(Enum.with_index(recipe.needs))
    Enum.sort_by(picked, fn {need, _} -> order[need] end)
  end

  defp best([], _, _, _, _), do: nil

  defp best(ids, choices, recipe, title, date) do
    preferred = choices.stores["preferred"] || []

    options =
      for id <- ids do
        food = choices.foods[id]
        info = Bands.info(food)
        name = Finder.plain(food["name"])

        priority =
          {usable(choices, id, recipe) == 0, Shelf.rather(title, food), Shelf.order(info),
           Stores.outside?(food, preferred), food["store"] == "Altro",
           not Season.in_season?(food, info, date.month), -(choices.ratings[id] || 3),
           info.role == :drink and not (name =~ ~r/senza zuccher/)}

        tie =
          {food["archive"] == true, food["estimated"] == true, food["store"] != "Base",
           String.length(name), id}

        %{
          id: id,
          priority: priority,
          rank: {priority, tie},
          tie: tie,
          variant: Equivalents.recipe_variant(info, food)
        }
      end

    Equivalents.best(options, choices.foods, choices).id
  end

  defp listed(picked, items, choices) do
    for {need, food} <- picked do
      id = food && food["id"]
      qty = items[id]
      have = (id && choices.stock[id]) || 0

      %{
        name: Shelf.name(need),
        food: food,
        qty: qty,
        missing: have <= 0 or (qty != nil and Stock.quantity(have) < Stock.quantity(qty))
      }
    end
  end

  # -------------------------------------------------------------- the dish

  defp compose(recipe, items, foods, followed) do
    %{
      "template" => @prefix <> recipe.id,
      "title" => recipe.title,
      "name" => recipe.title,
      "link" => recipe.url,
      "site" => recipe.site,
      "forms" => recipe.forms,
      "slots" => recipe.slots,
      "mode" => "cook",
      "pizza" => false,
      "steps" => steps(recipe.site, recipe.more)
    }
    |> Map.merge(if followed, do: %{"proportions" => true}, else: %{})
    |> Map.merge(if recipe.minutes, do: %{"site_minutes" => recipe.minutes.total}, else: %{})
    |> served(items, foods)
  end

  defp served(recipe, items, foods) do
    # The menus may make it bigger or smaller, all of it at once.
    recipe =
      if recipe["proportions"],
        do: Map.put(recipe, "linked", [items |> Map.keys() |> Enum.sort()]),
        else: recipe

    recipe
    |> Map.merge(%{"id" => id(recipe["template"], items), "items" => items})
    |> Map.merge(time(items, foods, recipe["slots"], recipe["site_minutes"]))
  end

  defp id(template, items) do
    ids = items |> Map.keys() |> Enum.sort()
    digest = :crypto.hash(:sha256, Enum.join([template | ids], "|"))
    @prefix <> (digest |> binary_part(0, 12) |> Base.url_encode64(padding: false))
  end

  defp steps(site, more) do
    ["Segui la ricetta originale su #{site}, con queste dosi per una porzione."] ++
      more(more) ++ ["Aglio, cipolla e spezie: come nella ricetta originale."]
  end

  defp more(0), do: []
  defp more(1), do: ["Sul sito c’è un altro ingrediente da controllare."]
  defp more(n), do: ["Sul sito ci sono altri #{n} ingredienti da controllare."]

  # The site says the whole time, oven and waits included, and the products can ask
  # for more. Without it they only say the least, as `at_least` tells the pages.
  defp time(items, foods, slots, site) do
    timing =
      for {id, _} <- items,
          food = foods[id],
          info = Bands.info(food),
          Plates.role?(info.role),
          do: Plates.timing(food, info)

    least = if timing != [], do: Plates.together(timing)

    cond do
      site -> clock(max(site, least || 0))
      hd(slots) in @main and least -> Map.put(clock(least), "at_least", true)
      true -> %{}
    end
  end

  defp clock(minutes), do: %{"minutes" => minutes, "total" => minutes}

  @doc "Whether a recipe of a kitchen comes from here."
  def real?(%{"template" => @prefix <> _, "link" => "https://" <> _}), do: true
  def real?(_), do: false

  @doc "Whether the minutes of a recipe are only the least it can take."
  def at_least?(recipe), do: recipe["at_least"] == true and is_nil(recipe["stated"])

  @doc """
  The recipe for a menu, which puts a dish where there is time for it. When nobody
  read how long it takes, it does not go to the hurried meals by itself.
  """
  def unhurried(recipe) do
    recipe = by_site(recipe)

    if real?(recipe) and not is_map_key(recipe, "hands") and
         not is_map_key(recipe, "site_minutes"),
       do: Map.put(recipe, "hands", max(recipe["total"] || 0, unhurried_minutes(recipe))),
       else: recipe
  end

  defp unhurried_minutes(%{"at_least" => true}), do: 30
  defp unhurried_minutes(_), do: 10

  # A dish kept before the list had its time takes it from there, in the place of the
  # guess of `unhurried/1` that it may have been saved with. The minutes that the
  # person told stay.
  defp by_site(%{"template" => @prefix <> id, "link" => "https://" <> _} = recipe)
       when not is_map_key(recipe, "site_minutes") and not is_map_key(recipe, "stated") and
              not is_map_key(recipe, "told") do
    case get(id) do
      %{minutes: %{total: site}} ->
        recipe
        |> Map.drop(["at_least", "hands"])
        |> Map.put("site_minutes", site)
        |> Map.merge(clock(max(site, recipe["total"] || 0)))

      _ ->
        recipe
    end
  end

  defp by_site(recipe), do: recipe

  @doc """
  Whether a dish has to be started long before its meal. No menu knows how to do that,
  so none takes it by itself: it is for whoever chooses it.
  """
  def ahead?(recipe), do: real?(recipe) and (recipe["total"] || 0) > @longest

  @doc """
  The same real recipe with other products, or nil when too little of it is left and
  it is another dish. A food that the recipe does not have is said beside its title.
  """
  def change(recipe, items, foods) do
    if real?(recipe) and map_size(items) > 0 and
         Enum.all?(items, fn {id, _} -> is_map_key(foods, id) end) do
      infos = for {id, _} <- items, do: {foods[id], Bands.info(foods[id])}
      families = Enum.map(recipe["forms"], &Shelf.families/1)

      kept =
        Enum.count(families, fn names -> Enum.any?(infos, &(elem(&1, 1).family in names)) end)

      known = List.flatten(families)

      if 2 * kept >= length(families) do
        added =
          for {food, info} <- infos,
              info.family not in known,
              uniq: true,
              do: Plates.word(food, info)

        recipe
        |> Map.drop(
          ~w(saved serving minutes total hands at_least stated told why fit proposed proof)
        )
        |> Map.put("name", titled(recipe["title"], added))
        |> served(items, foods)
      end
    end
  end

  defp titled(title, []), do: title
  defp titled(title, added), do: "#{title} (con #{Enum.join(added, ", ")})"
end
