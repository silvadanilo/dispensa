defmodule Dispensa.CookbookTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Cookbook, Discover, Dishes, Invention, Kitchen, Kitchens, Planner}
  alias Dispensa.{Times, Trials}
  alias Dispensa.Cookbook.Shelf

  @today ~D[2026-12-26]
  @place {~D[2026-12-28], "dinner"}
  @chickpeas "off-8001120910035"
  @home %{"pasta" => 500, @chickpeas => 480, "avena" => 500, "soia" => 1000, "banana" => 300}

  setup_all do
    foods = Kitchen.catalog("catalog")
    body = Kitchen.initial() |> Kitchens.planned(%{}, @today) |> Map.put("stock", @home)
    %{foods: foods, body: body}
  end

  defp kitchen(body, foods, more \\ %{}),
    do: Map.merge(%{body: body, foods: foods, recipes: %{}, today: @today}, more)

  defp search(body, foods, group \\ :main, query \\ ""),
    do: body |> Cookbook.kitchen(foods, body["stock"]) |> Cookbook.search(group, query)

  defp ids(rows), do: Enum.map(rows, & &1.recipe.id)

  defp dish!(id, body, foods, place \\ @place, more \\ %{}) do
    {:ok, dish} = Cookbook.dish(Cookbook.get(id), kitchen(body, foods, more), place)
    dish
  end

  # ---------------------------------------------------------------- search

  test "what can be cooked now comes first, then what misses one or two foods", c do
    rows = search(c.body, c.foods)

    # The oil is a staple, and a recipe with something to check comes after.
    assert hd(rows).recipe.id == "pasta-ceci"
    assert hd(rows).missing == []
    assert "olio extravergine di oliva" in hd(rows).have

    missing = Enum.map(rows, &length(&1.missing))
    assert missing == Enum.sort(missing)
    assert Enum.max(missing) == 2

    assert Enum.find(rows, &(&1.recipe.id == "pasta-ceci-carote")).missing == ["carote"]
    assert "couscous-verdure" not in ids(rows)

    # A dinner comes before a side dish that misses as much.
    assert Enum.find_index(ids(rows), &(&1 == "riso-ceci")) <
             Enum.find_index(ids(rows), &(&1 == "carote-forno"))
  end

  test "a search looks at titles and Italian names, and reaches what misses more", c do
    assert "couscous-verdure" in ids(search(c.body, c.foods, :main, "melanzane"))
    assert ids(search(c.body, c.foods, :main, "tofu brocc")) == ["tofu-broccoli"]
    assert ids(search(c.body, c.foods, :main, "RICCO")) == ["couscous-verdure"]
    assert search(c.body, c.foods, :main, "cioccolato") == []
  end

  test "a recipe without a safe link is left out" do
    assert Cookbook.get("senza-link") == nil
    assert Enum.all?(Cookbook.all(), &String.starts_with?(&1.url, "https://"))
  end

  test "the foods decide the group, whatever the word «sweet» says" do
    record = %{
      "id" => "x",
      "title" => "Sweet and Sour Tofu",
      "url" => "https://ricette.example/x",
      "site" => "ricette.example",
      "kind" => "dolce",
      "taste" => "sweet",
      "forms" => ["tofu", "ananas", "peperoni", "riso", "olio"]
    }

    assert [%{group: :main}] = Cookbook.build([record])

    cake = %{record | "title" => "Cheesecake", "forms" => ["tofu", "limone", "farina"]}
    assert [%{group: :sweet}] = Cookbook.build([cake])
  end

  test "an alternative and a family with many products are filled by any of them", c do
    [first | _] = rows = search(c.body, c.foods, :breakfast)
    assert first.recipe.id == "porridge" and first.missing == []
    assert Enum.find(rows, &(&1.recipe.id == "overnight")).missing == ["yogurt vegetale bianco"]

    yogurt =
      c.foods |> Shelf.index([{"generico:yogurt vegetale", nil}]) |> Map.values() |> hd() |> hd()

    body = put_in(c.body, ["stock", yogurt], 500)
    overnight = Enum.find(search(body, c.foods, :breakfast), &(&1.recipe.id == "overnight"))
    assert overnight.missing == []
  end

  test "a product voted «Mai» is not at home, and is never chosen", c do
    body = put_in(c.body, ["ratings", @chickpeas], 1)
    assert Enum.find(search(body, c.foods), &(&1.recipe.id == "pasta-ceci")).missing == ["ceci"]

    case Cookbook.dish(Cookbook.get("pasta-ceci"), kitchen(body, c.foods), @place) do
      {:ok, dish} -> refute is_map_key(dish.meal["items"], @chickpeas)
      {:no_doses, dish} -> assert Enum.all?(dish.ingredients, &(&1.food["id"] != @chickpeas))
    end
  end

  test "what the person avoids, and a dish voted «Mai», do not come back", c do
    body = put_in(c.body, ["plan", "avoid"], ["ceci"])
    refute Enum.any?(ids(search(body, c.foods, :main, "ceci")), &(&1 =~ "ceci"))

    dish = dish!("pasta-ceci", c.body, c.foods)

    body =
      Map.merge(c.body, %{
        "recipes" => %{dish.recipe["id"] => dish.recipe},
        "recipe_ratings" => %{dish.recipe["id"] => 1}
      })

    assert "pasta-ceci" not in ids(search(body, c.foods))
  end

  test "only plain products stand for an ingredient", c do
    needs = Cookbook.all() |> Enum.flat_map(& &1.needs) |> Enum.uniq()
    shelf = Shelf.index(c.foods, needs)

    for {{form, _}, ids} <- shelf, id <- ids do
      food = c.foods[id]
      info = Bands.info(food)
      assert info.eligible and Shelf.plain?(food, info)
      assert Enum.any?([info.family, Dispensa.Corpus.form(food)], &(&1 in Shelf.families(form)))
      assert Dispensa.Planner.suggestible_food?(id, food)
    end

    names = for id <- shelf[{"tofu", nil}], do: String.downcase(c.foods[id]["name"])
    refute Enum.any?(names, &(&1 =~ ~r/affumicat|basilico|olive/))
  end

  test "what only a recipe uses fills its ingredient and no menu", c do
    needs = [{"panna da montare", nil}, {"alga nori", nil}, {"pasta", "lasagne"}, {"zucca", nil}]
    shelf = Shelf.index(c.foods, needs)

    assert "off-8000005037706" in shelf[{"panna da montare", nil}]
    assert "off-3560071498597" in shelf[{"alga nori", nil}]

    lasagne = Enum.map(shelf[{"pasta", "lasagne"}], &Bands.info(c.foods[&1]).role)
    assert :lasagne in lasagne
    assert Enum.any?(shelf[{"zucca", nil}], &(Bands.info(c.foods[&1]).role == :squash))

    for recipe <- Dispensa.Kitchen.catalog("recipes"), {id, _} <- elem(recipe, 1)["items"] do
      assert Bands.info(c.foods[id]).role != :recipe_only
    end
  end

  test "a product that the kitchen changed leaves the ingredient it was for", c do
    needs = [{"ceci", nil}]
    assert @chickpeas in Shelf.index(c.foods, needs)[{"ceci", nil}]
    foods = put_in(c.foods, [@chickpeas, "duplicate_of"], "mio")
    refute @chickpeas in Shelf.index(foods, needs)[{"ceci", nil}]
  end

  test "coconut milk is a food, not the flavour of a cream, and wine stays on the site", c do
    milk = "off-8018699020850"
    shelf = Shelf.index(c.foods, [{"latte di cocco", nil}, {"crema vegetale", nil}])
    assert milk in shelf[{"latte di cocco", nil}]
    assert milk not in shelf[{"crema vegetale", nil}]

    record = %{
      "id" => "x",
      "title" => "Risotto",
      "url" => "https://ricette.example/x",
      "site" => "ricette.example",
      "kind" => "piatto",
      "taste" => "savoury",
      "forms" => ["riso", "funghi", "vino bianco"],
      "more" => 1
    }

    assert [%{forms: ["riso", "funghi"], more: 2}] = Cookbook.build([record])
  end

  # --------------------------------------------------------------- browse

  defp browse(c, more \\ %{}) do
    opts = %{
      view: :all,
      query: "",
      course: nil,
      italian: false,
      date: @today,
      shown: %{0 => 20, 1 => 20, 2 => 20, 3 => 20, :all => 20}
    }

    c.body
    |> Cookbook.kitchen(c.foods, c.body["stock"])
    |> Cookbook.browse(:main, Map.merge(opts, more))
  end

  defp shown(page), do: for(s <- page.sections, row <- s.rows, do: row.recipe.id)

  test "«Tutte» has every recipe in one list, «casa» only the near ones", c do
    assert [%{key: :all, total: total, rows: rows}] = browse(c).sections
    assert total == Enum.count(Cookbook.all(), &(&1.group == :main))
    assert length(rows) == total
    assert "couscous-verdure" in shown(browse(c))
    assert "salsa" in shown(browse(c))

    near = browse(c, %{view: :home})
    assert Enum.map(near.sections, & &1.key) == [0, 1, 2]
    refute "couscous-verdure" in shown(near)
    refute "salsa" in shown(near)

    assert [%{total: ^total, rows: [_, _]}] = browse(c, %{shown: %{all: 2}}).sections
  end

  test "the order of «Tutte» is Italian first, the same all day and another the next", c do
    order = shown(browse(c))
    assert List.last(order) == "tofu-broccoli"
    assert order == shown(browse(put_in(c.body, ["stock"], %{}) |> then(&%{c | body: &1})))
    days = for n <- 1..5, do: shown(browse(c, %{date: Date.add(@today, n)}))
    assert Enum.any?(days, &(&1 != order))
    assert Enum.all?(days, &(List.last(&1) == "tofu-broccoli"))
  end

  test "courses are counted and filtered, with or without only the Italian ones", c do
    page = browse(c)
    assert page.courses["primo"] >= 4
    assert page.courses["salsa"] == 1
    assert page.italian == length(shown(page)) - 1

    page = browse(c, %{course: "secondo", italian: true})
    assert shown(page) == [] and page.italian == 0
    assert page.courses["primo"] >= 4 and page.courses["secondo"] == nil
    assert shown(browse(c, %{course: "secondo"})) == ["tofu-broccoli"]
    assert shown(browse(c, %{course: "contorno", view: :home})) == ["carote-forno"]
  end

  test "a recipe read in part, and a sauce, are never among the ones to cook", c do
    refute "parziale" in ids(search(c.body, c.foods))
    refute "parziale" in shown(browse(c, %{view: :home}))
    assert "parziale" in shown(browse(c))

    assert "parziale" == c.body |> search(c.foods, :main, "ceci") |> ids() |> List.last()
    last = List.last(browse(c, %{view: :home, query: "ceci"}).sections)
    assert %{key: 3, other: true} = last
    assert List.last(last.rows).recipe.id == "parziale"

    for id <- ~w(parziale salsa) do
      recipe = Cookbook.get(id)
      assert {:no_doses, _} = Cookbook.dish(recipe, kitchen(c.body, c.foods), @place)
    end
  end

  test "without a course in the record, the title and the foods tell it" do
    for {title, kind, forms, course} <- [
          {"Risotto allo zafferano", "piatto", ["funghi"], "primo"},
          {"Lasagne al forno", "piatto", ["sugo"], "primo"},
          {"Cena veloce", "piatto", ["gnocchi", "pomodorini"], "primo"},
          {"Tofu croccante", "piatto", ["tofu", "riso"], "secondo"},
          {"Cena in padella", "piatto", ["lenticchie", "carote"], "secondo"},
          {"Polpette di riso", "piatto", ["riso"], "secondo"},
          {"Verdure al forno", "piatto", ["carote", "patate", "olio"], "contorno"},
          {"Zuppa di pane", "zuppa", ["pane"], "zuppa"},
          {"Vellutata di zucca", "piatto", ["zucca"], "zuppa"},
          {"Insalata di riso", "insalata", ["riso"], "insalata"},
          {"Burger di ceci", "piatto", ["ceci"], "panino"},
          {"La mia piadina", "piatto", ["hummus"], "panino"},
          {"Bruschette al pomodoro", "piatto", ["pane", "pomodorini"], "antipasto"},
          {"Focaccia alle olive", "piatto", ["farina", "olive"], "pane"},
          {"Salsa verde", "salsa", ["olio"], "salsa"},
          {"Curry di ceci", "salsa", ["ceci", "carote", "spinaci"], "secondo"}
        ] do
      record = %{
        "id" => "x",
        "title" => title,
        "url" => "https://ricette.example/x",
        "site" => "ricette.example",
        "kind" => kind,
        "taste" => "savoury",
        "forms" => forms
      }

      assert [%{course: ^course}] = Cookbook.build([record]), title
      assert [%{course: "dolce"}] = Cookbook.build([Map.put(record, "course", "dolce")])
    end
  end

  # -------------------------------------------------------- Italian titles

  defp italian(title, more) do
    record =
      Map.merge(
        %{
          "id" => "x",
          "title" => title,
          "url" => "https://ricette.example/x",
          "site" => "ricette.example",
          "language" => "it",
          "kind" => "piatto",
          "taste" => "savoury",
          "forms" => ["olio"]
        },
        more
      )

    [recipe] = Cookbook.build([record])
    {recipe.group, recipe.course}
  end

  defp expect(group, course, titles, more \\ %{}) do
    for title <- titles, do: assert(italian(title, more) == {group, course}, title)
  end

  test "«dolce» said of an ingredient makes no dish sweet, and a salted dough is savoury" do
    expect(:main, "secondo", ["Torta salata di stagione", "Torta di verdure della nonna"], %{
      "kind" => "dolce",
      "taste" => "sweet",
      "course" => "dolce"
    })

    expect(:main, "antipasto", ["Cornetti salati", "Muffin salati ai semi", "Biscotti salati"])
    expect(:main, "secondo", ["Crostata con peperoni dolci"], %{"forms" => ["peperoni"]})
    expect(:main, "contorno", ["Patate dolci al forno"], %{"forms" => ["patate dolci"]})
    expect(:main, "primo", ["Gnocchi alla paprika dolce"])
    expect(:sweet, "dolce", ["Torta di patate dolci", "Plumcake di carote"])
  end

  test "sweets are sweets whatever the site or the foods say" do
    titles = [
      "Panettone ai canditi",
      "Crema pasticcera leggera",
      "Bomboloni ripieni",
      "Ciambella soffice",
      "Panna cotta alla pesca",
      "Macedonia estiva",
      "Frittelle di Carnevale",
      "Marmellata di fichi",
      "Tortine di mele",
      "Praline croccanti",
      "Pasta frolla leggera",
      "Gelato al pistacchio",
      "French toast dolce",
      "Ravioli dolci al forno",
      "Crema spalmabile al cioccolato"
    ]

    expect(:sweet, "dolce", titles, %{"course" => "primo"})
    expect(:breakfast, "colazione", ["Tortine da colazione", "Porridge alle pere"])
    expect(:sweet, "dolce", ["Delizia di stagione"], %{"taste" => "sweet", "forms" => ["mela"]})

    expect(:main, "insalata", ["Insalata con mele"], %{"forms" => ["mela", "insalata"]})
    expect(:main, "primo", ["Risotto alle fragole"], %{"taste" => "sweet"})
    expect(:main, "salsa", ["Salsa agrodolce di prugne"], %{"taste" => "sweet"})
    expect(:main, "antipasto", ["Panna cotta salata"])
  end

  test "drinks are neither a main dish nor a sweet" do
    expect(:breakfast, "bevanda", [
      "Latte di mandorle fatto in casa",
      "Sciroppo alla menta",
      "Cocktail analcolico",
      "Frappè alla banana",
      "Frullato verde",
      "Bevanda calda allo zenzero"
    ])
  end

  test "pasta of every shape is a first course, whatever goes on top" do
    for shape <- ~w(Tagliolini Linguine Fettuccine Pappardelle Orecchiette Trofie Paccheri
                    Bucatini Lasagne Cannelloni Ravioli Tortelli) ++ ["Mezze maniche"] do
      assert italian("#{shape} con briciole di pane e burger", %{"course" => "panino"}) ==
               {:main, "primo"},
             shape
    end
  end

  test "the first word of a dish in the title counts, not what goes with it" do
    for {title, course} <- [
          {"Ceci con verdure e burro", "secondo"},
          {"Amaranto con ceci e salsa allo yogurt", "secondo"},
          {"Tacos di ceci", "panino"},
          {"Piadina con hummus", "panino"},
          {"Pizzette di broccoli con hummus", "pane"},
          {"Vellutata con crostini di pane", "zuppa"},
          {"Minestra di riso", "zuppa"},
          {"Pesto di basilico", "salsa"},
          {"Hummus di ceci", "salsa"},
          {"Maionese leggera", "salsa"},
          {"Formaggio di anacardi", "salsa"},
          {"Crema di mandorle fatta in casa", "salsa"},
          {"Patè di noci", "salsa"},
          {"Panfocaccia alle olive", "pane"},
          {"Soda bread ai semi", "pane"}
        ] do
      more = %{"forms" => ["ceci", "carote", "spinaci"], "course" => nil}
      assert italian(title, more) == {:main, course}, title
    end

    # A sauce beside the dish is not what the site filed it under.
    expect(:main, "secondo", ["Ceci al forno con salsa verde"], %{
      "kind" => "salsa",
      "course" => "salsa",
      "forms" => ["ceci"]
    })

    expect(:sweet, "dolce", ["Banana bread alle noci"])
    # A food says less than the site.
    expect(:main, "antipasto", ["Polpette di ceci"], %{"course" => "antipasto"})
  end

  # ----------------------------------------------------------------- doses

  test "pasta e ceci: more energy is more pasta, more proteins are more chickpeas", c do
    items = fn goal ->
      dish!("pasta-ceci", c.body, c.foods, @place, %{goal: goal}).meal["items"]
    end

    light = items.(%{kcal: 500, protein: 25})
    usual = items.(%{kcal: 700, protein: 30})
    hungry = items.(%{kcal: 900, protein: 30})
    assert light["pasta"] < hungry["pasta"]

    low = items.(%{kcal: 700, protein: 22})
    high = items.(%{kcal: 700, protein: 40})
    assert low[@chickpeas] < high[@chickpeas]

    for items <- [light, usual, hungry, low, high] do
      assert items["pasta"] in 50..130
      assert items[@chickpeas] in 80..300
      assert items["olio"] in 4..15
    end
  end

  test "the serving keeps to what is at home, and says what has to be bought", c do
    body = put_in(c.body, ["stock"], %{"pasta" => 60, @chickpeas => 480})
    dish = dish!("pasta-ceci-carote", body, c.foods)
    assert dish.meal["items"]["pasta"] <= 60

    missing = for %{missing: true} = i <- dish.ingredients, do: i.name
    assert missing == ["carote"]
  end

  test "a dough, a side dish and biscuits have no doses", c do
    for id <- ~w(pizza-verdure carote-forno biscotti) do
      recipe = Cookbook.get(id)
      place = {elem(@place, 0), hd(recipe.slots)}
      assert {:no_doses, dish} = Cookbook.dish(recipe, kitchen(c.body, c.foods), place)
      assert length(dish.ingredients) == length(recipe.needs)
      assert Enum.all?(dish.ingredients, &is_nil(&1.qty))
    end
  end

  test "a breakfast is a bowl, and its milk follows the oats", c do
    dish = dish!("porridge", c.body, c.foods, {elem(@place, 0), "breakfast"})
    %{"avena" => oats, "soia" => milk, "banana" => banana} = dish.meal["items"]
    assert oats in 30..90 and banana in 50..150
    assert milk >= 2 * oats
    refute is_map_key(dish.recipe, "total")
  end

  # ------------------------------------------------------------------ dish

  test "the dish is an ordinary recipe with its link and no text of the site", c do
    dish = dish!("pasta-ceci-carote", c.body, c.foods)
    recipe = dish.recipe

    assert %{
             "name" => "Pasta, ceci e carote",
             "link" => "https://ricette.example/pasta-ceci-carote",
             "site" => "ricette.example",
             "at_least" => true
           } = recipe

    assert Cookbook.real?(recipe)
    assert Trials.origin(recipe) == :site
    assert Enum.any?(recipe["steps"], &(&1 =~ "altri 2 ingredienti"))
    assert List.last(recipe["steps"]) == "Aglio, cipolla e spezie: come nella ricetta originale."
    assert recipe["id"] == dish!("pasta-ceci-carote", c.body, c.foods).recipe["id"]
    refute recipe["id"] == dish!("pasta-ceci", c.body, c.foods).recipe["id"]
  end

  defp choose(body, foods, dish) do
    weeks = %{Kitchen.week_id(elem(@place, 0)) => %{"meals" => %{}, "modes" => %{}, "seed" => 1}}
    doc = %{version: 1, body: Map.put(body, "weeks", weeks)}
    shown = %{meal: dish.meal, recipe: dish.recipe, version: 1}
    Discover.choose(doc, shown, @place, %{foods: foods, recipes: %{}, today: @today})
  end

  test "in a meal the shopping list has what is missing, and logging uses the stock", c do
    dish = dish!("pasta-ceci-carote", c.body, c.foods)
    {:ok, body} = choose(c.body, c.foods, dish)
    {date, slot} = @place
    assert Kitchens.meal(body, date, slot)["id"] == dish.recipe["id"]

    known = body["recipes"]
    week = Kitchen.week_id(date)
    carrots = Enum.find(dish.ingredients, &(&1.name == "carote")).food["id"]
    rows = Kitchen.basket(body, c.foods, known, @today, 7).rows
    # Nobody counts the oil before cooking, and the list knows that it is not there.
    assert Enum.sort([carrots, "olio"]) == Enum.sort(Enum.map(rows, & &1.id))

    key = Kitchen.key({Date.day_of_week(date) - 1, slot})
    eaten = Kitchen.toggle_done(body, week, key, known)
    assert eaten["stock"]["pasta"] == 500 - dish.meal["items"]["pasta"]
  end

  test "other grams or another product keep the title and the link", c do
    dish = dish!("pasta-ceci", c.body, c.foods)
    {:ok, body} = choose(c.body, c.foods, dish)
    {date, slot} = @place
    known = body["recipes"]

    more = Map.put(dish.meal["items"], "pasta", 95)
    body = Dishes.put(body, date, slot, more, c.foods, known)
    assert Kitchens.meal(body, date, slot)["id"] == dish.recipe["id"]

    other = dish.meal["items"] |> Map.delete("pasta") |> Map.put("riso", 80)
    body = Dishes.put(body, date, slot, other, c.foods, body["recipes"])
    meal = Kitchens.meal(body, date, slot)
    changed = body["recipes"][meal["id"]]
    assert changed["link"] == dish.recipe["link"]
    assert changed["name"] =~ "Pasta e ceci (con "
    assert changed["items"] == other

    # Of the dish nothing is left: it is another one.
    none = %{"ld-tofu-naturale" => 150, "riso" => 80}
    refute Cookbook.change(dish.recipe, none, c.foods)
  end

  test "a menu can propose it only when it is saved or liked", c do
    recipe = dish!("pasta-ceci", c.body, c.foods).recipe
    id = recipe["id"]
    known = Map.put(c.body, "recipes", %{id => recipe})
    assert {recipes, _} = Invention.liked(known)
    refute is_map_key(recipes, id)

    {:ok, saved} = Invention.save_recipe(c.body, recipe, nil, @today)
    voted = Map.put(known, "recipe_ratings", %{id => 4})

    for body <- [saved, voted] do
      {recipes, votes} = Invention.liked(body)
      # Nobody read how long it takes: it does not go where there is a hurry.
      assert %{"proposed" => true, "hands" => 30} = recipes[id]
      assert votes[id] == 4
    end

    assert [%{"link" => "https://" <> _, "at_least" => true}] = Invention.saved_dishes(saved)
  end

  test "the minutes told for a breakfast without a time keep it out of a shorter meal", c do
    place = {~D[2026-12-28], "breakfast"}
    recipe = dish!("porridge", c.body, c.foods, place).recipe
    id = recipe["id"]
    refute recipe["total"]
    assert Cookbook.unhurried(recipe)["hands"] == 10

    meal = %{"id" => id, "items" => recipe["items"]}
    past = "2026-12-21"

    body =
      c.body
      |> Map.put("recipes", %{id => recipe})
      |> Map.put("weeks", %{past => %{"meals" => %{"0-breakfast" => meal}, "modes" => %{}}})
      |> Kitchen.toggle_done(past, "0-breakfast", %{id => recipe})

    answers = %{"time" => "more", "minutes" => 25}
    {:ok, body} = Trials.put(body, ~D[2026-12-21], "breakfast", answers, body["recipes"])

    timed = Trials.timed(body["recipes"], body)[id]
    assert timed["total"] == 25 and Trials.stated(timed) == nil
    assert Cookbook.unhurried(timed)["hands"] == 25
    assert Trials.untimed(timed) == body["recipes"][id]
  end

  # --------------------------------------------------------------- minutes

  test "the minutes of the list are checked, and an older list has none" do
    record = %{"id" => "a", "title" => "Riso e ceci", "url" => "https://ricette.example/a"}

    record =
      Map.merge(record, %{
        "forms" => ["riso", "ceci"],
        "language" => "it",
        "kind" => "piatto",
        "taste" => "savoury"
      })

    minutes = &hd(Cookbook.build([Map.merge(record, &1)])).minutes
    assert minutes.(%{}) == nil
    assert minutes.(%{"minutes" => %{"total" => 25}}) == %{total: 25, active: nil}
    assert minutes.(%{"minutes" => %{"total" => 25, "active" => 40}}).active == nil
    assert minutes.(%{"minutes" => %{"total" => "25"}}) == nil
  end

  test "a meal with a limit has first what fits, then what nobody timed", c do
    stock = %{"pasta" => 500, @chickpeas => 480}
    k = Cookbook.kitchen(c.body, c.foods, stock)
    base = %{view: :home, query: "", course: nil, italian: false, date: @today}
    base = Map.put(base, :shown, %{0 => 20, 1 => 20, 2 => 20, 3 => 20, :all => 20})
    page = &Cookbook.browse(k, :main, Map.merge(base, &1))
    rows = fn page, key -> shown(%{sections: Enum.filter(page.sections, &(&1.key == key))}) end

    timed = page.(%{limit: 15, quick_within: 15})
    two = rows.(timed, 2)
    assert hd(two) == "tofu-broccoli" and List.last(two) == "risotto-funghi"
    assert List.last(rows.(timed, 1)) == "riso-ceci"
    assert timed.quick == 1

    # Without a limit nothing is timed, and nothing is ever hidden.
    plain = page.(%{})
    assert Enum.sort(shown(plain)) == Enum.sort(shown(timed))

    short = page.(%{limit: 15, within: 15, quick_within: 15})
    assert shown(short) == ["tofu-broccoli"]
    assert short.italian == 0 and short.courses == %{"secondo" => 1}
    assert page.(%{italian: true, quick_within: 15}).quick == 0
    assert page.(%{view: :all, within: 45, quick_within: 45}).quick == 2
  end

  test "a dish takes the time of the site, or that of its products when longer", c do
    dish = dish!("riso-ceci", c.body, c.foods)
    assert %{"total" => 40, "minutes" => 40, "site_minutes" => 40} = dish.recipe
    refute Cookbook.at_least?(dish.recipe)
    assert Cookbook.unhurried(dish.recipe) == dish.recipe

    # A dish kept before the list said its time takes it from there.
    old = dish.recipe |> Map.delete("site_minutes") |> Map.put("at_least", true)
    old = Map.merge(old, %{"total" => 25, "minutes" => 25})
    assert %{"total" => 40} = again = Cookbook.unhurried(old)
    refute again["at_least"] || again["hands"]

    # Saved again from a menu, it carried the minutes guessed there.
    assert Cookbook.unhurried(Map.put(old, "hands", 30)) == again

    # Other products keep the time of the site.
    less = Map.delete(dish.meal["items"], "olio")
    assert %{"total" => 40} = Cookbook.change(dish.recipe, less, c.foods)

    breakfast = {elem(@place, 0), "breakfast"}
    assert %{"total" => 480} = dish!("overnight", c.body, c.foods, breakfast).recipe
  end

  test "a saved dish goes only where its time fits, a long wait to no menu", c do
    for {id, limit, fits?} <- [{"riso-ceci", "15", false}, {"riso-ceci", "free", true}] do
      recipe = dish!(id, c.body, c.foods).recipe
      {:ok, body} = Invention.save_recipe(c.body, recipe, nil, @today)
      {recipes, _} = Invention.liked(body)
      r = recipes[recipe["id"]]
      assert Planner.fits_total?(Times.needed(r), Times.limit(limit) || 999) == fits?
      refute Cookbook.ahead?(r)
    end

    assert Cookbook.ahead?(dish!("risotto-funghi", c.body, c.foods).recipe)
  end

  test "a menu takes a saved dish of forty minutes only where they are there", c do
    stock = %{"riso" => 1000, @chickpeas => 1000, "olio" => 500}
    at_home = Map.put(c.body, "stock", stock)
    recipe = dish!("riso-ceci", at_home, c.foods).recipe
    {:ok, body} = Invention.save_recipe(at_home, recipe, nil, @today)
    week = Kitchen.week_id(elem(@place, 0))

    planned = fn body, mode ->
      modes = for d <- 0..6, s <- ~w(lunch dinner), into: %{}, do: {"#{d}-#{s}", mode}
      body = Map.put(body, "weekly_modes", modes)
      {:ok, body} = Kitchen.generate(body, week, c.foods, %{}, :all, @today)
      for {_, m} <- Kitchen.meals(body, week), m["id"] == recipe["id"], do: m
    end

    assert planned.(body, "15") == []
    assert planned.(body, "free") != []

    long = dish!("risotto-funghi", at_home, c.foods).recipe
    {:ok, body} = Invention.save_recipe(at_home, long, nil, @today)
    body = put_in(body, ["recipe_ratings"], %{long["id"] => 5})
    modes = for d <- 0..6, s <- ~w(lunch dinner), into: %{}, do: {"#{d}-#{s}", "free"}
    body = Map.put(body, "weekly_modes", modes)
    {:ok, body} = Kitchen.generate(body, week, c.foods, %{}, :all, @today)
    refute Enum.any?(Kitchen.meals(body, week), fn {_, m} -> m["id"] == long["id"] end)
  end

  # --------------------------------------------------------------- unlocks

  @shops %{"preferred" => ["Esselunga", "Lidl", "Tigros"], "strict" => false}

  defp unlocks(c, stock, more \\ %{}) do
    body = c.body |> Map.put("stores", @shops) |> Map.merge(more)
    Cookbook.unlocks(body, c.foods, stock, @today)
  end

  defp opened(rows), do: Map.new(rows, &{&1.name, Enum.map(&1.recipes, fn r -> r.id end)})

  test "one more food opens the recipes that miss only that one", c do
    rows = unlocks(c, %{"riso" => 500})

    assert opened(rows) == %{
             "ceci" => ["riso-ceci"],
             "funghi" => ["risotto-funghi"],
             "lenticchie" => ["titolo-strano"]
           }

    for row <- rows do
      assert row.count == length(row.recipes)
      assert Dispensa.Stores.outside?(row.food, @shops["preferred"]) == false
    end
  end

  test "what the list buys and what is written in it is at hand", c do
    stock = %{"riso" => 500}
    listed = %{"list" => [%{"food" => @chickpeas, "name" => "Ceci"}]}
    refute Map.has_key?(opened(unlocks(c, stock, listed)), "ceci")
    refute Map.has_key?(opened(unlocks(c, Map.put(stock, @chickpeas, 100_000))), "ceci")
  end

  test "a food nobody sells in the chosen shops is left out, and so are refused recipes", c do
    stock = %{"riso" => 500}
    body = %{"stores" => %{"preferred" => ["Aldi"], "strict" => false}}

    # Loose vegetables are sold everywhere.
    for row <- unlocks(c, stock, body), do: assert(row.food["store"] in ["Base", "Aldi"])

    avoid = %{"plan" => %{"avoid" => ["funghi"]}}
    refute Map.has_key?(opened(unlocks(c, stock, avoid)), "funghi")

    {:ok, tastes} = Dispensa.Rules.add(%{}, %{"about" => "legumi", "feel" => "never"}, @today)
    assert Map.keys(opened(unlocks(c, stock, tastes))) == ["funghi"]

    # A food at home that is refused opens nothing with what is missing.
    [id | _] = Dispensa.Cookbook.Shelf.index(c.foods, [{"tofu", nil}])[{"tofu", nil}]
    tofu = %{id => 500}
    assert "tofu-broccoli" in List.flatten(Map.values(opened(unlocks(c, tofu))))
    {:ok, tastes} = Dispensa.Rules.add(%{}, %{"about" => "tofu", "feel" => "never"}, @today)
    refute "tofu-broccoli" in List.flatten(Map.values(opened(unlocks(c, tofu, tastes))))
  end

  test "recipes with more to check weigh less, and three foods at most", c do
    rows = unlocks(c, %{"pasta" => 500, @chickpeas => 480, "riso" => 500})
    assert length(rows) <= 3
    names = Enum.map(rows, & &1.name)
    assert Enum.find_index(names, &(&1 == "funghi")) < Enum.find_index(names, &(&1 == "carote"))
  end
end
