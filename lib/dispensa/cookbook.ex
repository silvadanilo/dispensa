defmodule Dispensa.Cookbook do
  @moduledoc """
  The real recipes of the authorised sites, kept by `Dispensa.Cookbook.Store`: a title, a link and
  the foods that were recognised, never a text, a photo or an amount of the source.

  `search/3` starts from what is at home and says which recipes can be cooked now
  and which miss one or two foods. `dish/3` turns one of them into a dish of this
  kitchen: it picks a product for each food, first the ones at home, and
  `Dispensa.Cookbook.Doses` decides the grams from the goal of the meal. The dish is an
  ordinary recipe that keeps the title and the link: the method stays on the site.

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
  alias Dispensa.Cookbook.{Doses, Shelf, Store}

  @stored {__MODULE__, :stored}
  @prefix "ricetta-"
  @groups [:main, :breakfast, :sweet]
  @main ~w(lunch dinner)
  # More foods to buy than this and a recipe comes only for who looks for it.
  @missing 2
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
  `:group`, `:forms`, `:needs`, `:more`, `:slots`, `:text` to search in and `:meal`, false for
  a side dish.
  """
  def all, do: stored().recipes

  @doc "A recipe by its id, or nil."
  def get(id), do: stored().by_id[id]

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
      by_id: Map.new(recipes, &{&1.id, &1}),
      needs: recipes |> Enum.flat_map(& &1.needs) |> Enum.uniq()
    }
  end

  @doc "The records of the file as recipes. One without a safe link is left out, and so are sauces."
  def build(records) do
    for %{"id" => id, "title" => title, "url" => "https://" <> _ = url, "forms" => forms} = r <-
          records,
        {aside, forms} = Enum.split_with(forms, &(&1 in @aside)),
        forms != [],
        group = group(r) do
      needs = forms |> Enum.map(&Shelf.need(&1, title)) |> Enum.uniq()
      savoury = group == :main or (group == :breakfast and savoury?(forms))

      %{
        id: id,
        title: title,
        url: url,
        site: r["site"],
        language: r["language"],
        group: group,
        savoury: savoury,
        slots: slots(group, savoury),
        forms: forms,
        needs: needs,
        more: (r["more"] || 0) + length(aside),
        meal: not savoury or Enum.any?(forms, &filling?/1),
        text: Finder.plain(Enum.join([title | Enum.map(needs, &Shelf.name/1)], " "))
      }
    end
  end

  defp slots(:main, _), do: @main
  defp slots(:breakfast, true), do: ["breakfast" | @main]
  defp slots(:breakfast, false), do: ~w(breakfast snack)
  defp slots(:sweet, _), do: ~w(snack)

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

  defp filling?(form), do: form in @proteins or form in @bases
  defp vegetable?(form), do: form in @vegetables

  defp savoury?(forms) do
    told = (@proteins ++ @vegetables ++ @savoury ++ ~w(pasta piadina gnocchi)) -- @either
    sweet? = Enum.any?(forms, &(&1 in ["cacao amaro", "cioccolato fondente" | @fruits]))

    Enum.any?(forms, &(&1 in told)) or
      (not sweet? and Enum.any?(forms, &(&1 in @either)) and "olio" in forms)
  end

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
      else: for(r <- all(), Plan.mentions?([r.text], avoid), into: never, do: r.id)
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
  too.
  """
  def search(kitchen, group, query \\ "") when group in @groups do
    words = Offers.words(query || "")

    for recipe <- all(),
        recipe.group == group,
        recipe.id not in kitchen.out,
        not Enum.any?(recipe.needs, &(&1 in kitchen.refused)),
        home = kitchen.home[style(recipe)],
        count = Enum.count(recipe.needs, &(&1 not in home)),
        count <= @missing or words != [],
        Enum.all?(words, &Finder.has?(recipe.text, &1)) do
      {{count, recipe.more, not recipe.meal, recipe.language != "it", :erlang.phash2(recipe.id)},
       recipe, home}
    end
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map(fn {_, recipe, home} ->
      {have, missing} = Enum.split_with(recipe.needs, &(&1 in home))
      %{recipe: recipe, have: names(have), missing: names(missing)}
    end)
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
  defp one_short(%{group: :main, meal: true} = recipe, kitchen) do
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

  `{:ok, dish}` has `:recipe` and `:meal`, as in `Dispensa.Discover`, with `:totals`, `:goal` and
  `:ingredients`. `{:no_doses, dish}` has only the ingredients: the recipe is a dough, a
  side dish, or holds something that the app does not know how to weigh. An
  ingredient is `%{name, food, qty, missing}`, without a food when no product is known.
  """
  def dish(recipe, %{body: body, foods: foods} = kitchen, {date, slot} = place) do
    stock = Offers.for_meal(body, foods, kitchen.recipes, date, slot, kitchen.today)
    choices = choices(body, foods, stock, Rules.barred(body, foods, place))
    picked = pick(recipe, selection(choices, body, kitchen.today), date)
    goal = kitchen[:goal] || goal(body, place)

    pieces =
      for {_, %{} = food} <- picked, do: Doses.piece(food, usable(choices, food["id"], recipe))

    with true <- weighable?(recipe, picked),
         {:ok, items} <- Doses.choose(pieces, goal, options(recipe, body)) do
      composed = compose(recipe, items, foods)

      {:ok,
       %{
         recipe: composed,
         meal: %{"id" => composed["id"], "items" => items},
         totals: Planner.totals(foods, items),
         goal: goal,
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
    Enum.all?(picked, &elem(&1, 1)) and recipe.meal and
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

  defp compose(recipe, items, foods) do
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
    |> served(items, foods)
  end

  defp served(recipe, items, foods) do
    recipe
    |> Map.merge(%{"id" => id(recipe["template"], items), "items" => items})
    |> Map.merge(time(items, foods, recipe["slots"]))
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

  # The products need at least this long. What else the recipe asks for, such as an
  # oven, is written on the site: `at_least` tells the pages to say so.
  defp time(items, foods, slots) do
    timing =
      for {id, _} <- items,
          food = foods[id],
          info = Bands.info(food),
          Plates.role?(info.role),
          do: Plates.timing(food, info)

    if hd(slots) in @main and timing != [] do
      minutes = Plates.together(timing)
      %{"minutes" => minutes, "total" => minutes, "at_least" => true}
    else
      %{}
    end
  end

  @doc "Whether a recipe of a kitchen comes from here."
  def real?(%{"template" => @prefix <> _, "link" => "https://" <> _}), do: true
  def real?(_), do: false

  @doc "Whether the minutes of a recipe are only the least it can take."
  def at_least?(recipe), do: recipe["at_least"] == true and is_nil(recipe["stated"])

  @doc """
  The recipe for a menu, which puts a dish where there is time for it. Nobody read how
  long this one takes, so it does not go to the hurried meals by itself.
  """
  def unhurried(recipe) do
    if real?(recipe) and not is_map_key(recipe, "hands"),
      do: Map.put(recipe, "hands", max(recipe["total"] || 0, unhurried_minutes(recipe))),
      else: recipe
  end

  defp unhurried_minutes(%{"at_least" => true}), do: 30
  defp unhurried_minutes(_), do: 10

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
