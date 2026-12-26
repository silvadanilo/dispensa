defmodule Dispensa.CoverageTest do
  @moduledoc """
  The real recipes, as counts of foods, checked against the pairings and the menus.
  What people often cook has a place in the dishes that the app composes, the menus
  do not put together what nobody cooks together, nor in quantities far from any recipe.

  `scripts/coverage.exs` shows the same comparison in full, over more weeks.
  """
  # The simulation searches as the app does, which changes the settings of `Menu`.
  use ExUnit.Case, async: false
  alias Dispensa.{Bands, Breakfasts, Coverage, Kitchen, Menu, Pairings, Pieces, Planner, Plates}

  # What is known to differ from the recipes and why, until the pairings decide otherwise.
  # A new line needs a reason; a line that no longer happens can be taken away.
  # These reasons hold until the owner of the recipes decides otherwise.
  @known %{
    # Proposed by the menus, hardly ever cooked.
    {:absurd, "ceci", "tofu"} => "due proteine: i ceci accompagnano il tofu a porzione ridotta",
    {:absurd, "lenticchie", "tofu"} => "due proteine: le lenticchie accompagnano il tofu",
    {:absurd, "insalata", "patate"} =>
      "nel libro delle idee è il contorno di cotolette e nuggets",
    {:absurd, "fagioli", "funghi"} => "classico italiano",
    # Common in recipes, no composed plate can hold them.
    {:no_plate, "avocado", "maionese"} => "sono due condimenti cremosi: ne basta uno",
    {:no_plate, "maionese", "salsa di soia"} => "nelle ricette sono gli ingredienti di una salsa",
    {:no_plate, "ragù", "salsa di soia"} => "nelle ricette la salsa di soia dà sapore al ragù",
    {:no_plate, "ketchup", "salsa di soia"} => "nelle ricette sono gli ingredienti di una salsa",
    {:no_plate, "pomodori secchi", "sugo"} =>
      "nelle ricette i pomodori secchi stanno dentro il sugo",
    {:no_plate, "grattugiato vegetale", "sugo"} =>
      "il grattugiato vegetale non è un secondo condimento",
    {:no_plate, "grattugiato vegetale", "lievito"} => "due modi di fare la stessa cosa",
    # Good score, hardly cooked.
    {:favoured, "farina di ceci", "pomodorini"} => "è la farinata con i pomodorini",
    {:favoured, "fagioli", "funghi"} => "classico italiano",
    {:favoured, "fagioli", "spinaci"} => "classico italiano",
    # Low score, cooked.
    {:avoided, "ragù", "salsa di soia"} => "nelle ricette dà sapore al ragù, non lo condisce",
    {:avoided, "maionese", "riso"} => "nelle ricette sono poke e insalate di riso",
    {:avoided, "cereali", "farina di ceci"} => "nelle ricette la farina lega polpette e burger"
  }

  # Proportions far from the recipes that are fine on a plate, by the two foods, or the
  # condiment and "*".
  @odd %{
    {"olive", "pasta"} => "25–40 g di olive sono tante ma si mangiano, e il piatto ha poca pasta",
    {"pasta", "pomodori secchi"} => "20–30 g di pomodori secchi a testa sono la dose di casa",
    # In the recipes a stick of celery flavours the pan. In a menu it is the vegetable.
    {"lenticchie", "sedano"} => "nelle ricette è un gambo per il soffritto, qui è la verdura",
    {"sedano", "straccetti"} => "nelle ricette è un gambo per il soffritto, qui è la verdura"
  }

  # The script shows what is 1.5 times beyond nine recipes in ten. Here only what is
  # twice beyond and happens again stops a release: a dose gone wrong, not one draw.
  @far 2.0
  @again 3

  @what_to_do """
  Se è un abbinamento sbagliato correggi priv/pairings.json; se va bene così aggiungi una
  riga con il motivo in @known. Dettagli: scripts/coverage.exs, docs/MENU.md.
  """

  # Ingredients of a recipe, and what the menu leaves to the person. A kind that is not
  # here and that no dish can use is a gap: give it a place, or say here that it has none.
  # `cook_veg` is what `Dispensa.Vegetables` could not tell: mostly onions, never a
  # plate by themselves, and packs that do not say what state they are in.
  @no_place ~w(cook_veg dip spice soak_soup pizza_base sandwich_slice pastry_dough cornmeal
               crumbs small_pasta risotto cold_oil dry_soup tomato_paste salt cooking_cream
               stock_cube dried_mushrooms pizza_dough starch lasagne konjac melting_slice recipe_only)a

  setup_all do
    foods = Kitchen.catalog("catalog")
    index = Bands.index(foods)

    usable =
      for {id, food} <- foods,
          info = index[id],
          info.eligible,
          Planner.suggestible_food?(id, food),
          do: info

    %{foods: foods, usable: usable, table: Pairings.table(), dishes: simulated(foods)}
  end

  # The same weeks answer for what meets on a plate and for how much of it.
  defp simulated(foods) do
    short = Application.get_env(:dispensa, Menu)
    Application.put_env(:dispensa, Menu, [])
    # Only the pairings of the release: what another test has learned must not count.
    :persistent_term.put(Pairings, %{})

    recipes = Kitchen.catalog("recipes")
    people = [%{}, %{"stores" => ["Lidl"], "only_stores" => true}]

    dishes =
      for(person <- people, monday <- [~D[2027-01-11], ~D[2027-07-12]], seed <- 1..3) do
        {person, monday, seed}
      end
      |> Task.async_stream(
        fn {person, monday, seed} -> Coverage.week(person, seed, monday, foods, recipes) end,
        timeout: :infinity
      )
      |> Enum.flat_map(fn {:ok, dishes} -> dishes end)

    Application.put_env(:dispensa, Menu, short)
    dishes
  end

  test "every kind of food with ten products or more has a place, or a reason", c do
    light = Breakfasts.roles()
    recipes = Dispensa.DynamicRecipes.Preparations.all() |> Enum.flat_map(&Keyword.keys(&1.roles))

    gaps =
      for {role, count} <- Enum.frequencies_by(c.usable, & &1.role),
          count >= 10,
          not Plates.role?(role) and role not in light and role not in recipes and
            role not in @no_place,
          do: {role, count}

    assert gaps == []
  end

  test "a plate can hold the pairs that are common in real recipes", c do
    counts = Coverage.read()
    kinds = Coverage.kinds(c.foods)
    assert length(Coverage.common(counts, kinds)) > 100

    new =
      for {n, a, b, why} <- Coverage.unheld(counts, kinds, c.table),
          not is_map_key(@known, {:no_plate, a, b}),
          do: {a, b, n, why}

    assert new == [], "Coppie comuni nelle ricette che nessun piatto contiene. " <> @what_to_do
  end

  test "the scores do not contradict what people cook", c do
    counts = Coverage.read()

    new =
      for {kind, rows} <- [
            favoured: Coverage.favoured(counts, c.table),
            avoided: Coverage.avoided(counts, c.table)
          ],
          {a, b, expected, observed, score} <- rows,
          not is_map_key(@known, {kind, a, b}),
          do: {kind, a, b, expected: round(expected), observed: observed, score: score}

    assert new == [], "Voti che le ricette smentiscono. " <> @what_to_do
  end

  test "the weeks of the menus join no foods that almost nobody cooks together", c do
    assert length(c.dishes) > 80

    # Only the clear cases stop a release: scripts/coverage.exs lists the doubtful ones too.
    new =
      for row <- Coverage.absurd(c.dishes, Coverage.read(), 10),
          not is_map_key(@known, {:absurd, row.a, row.b}),
          do: {row.a, row.b, Enum.take(Enum.uniq(row.names), 2)}

    assert new == [], "I menù propongono coppie che quasi nessuno cucina. " <> @what_to_do
  end

  test "the weeks of the menus have no quantities far from those of the recipes", c do
    ratios = Coverage.read_ratios()
    assert map_size(ratios) > 50

    new =
      for row <- Coverage.disproportionate(c.dishes, ratios, @far),
          row.times >= @again,
          not is_map_key(@odd, {row.a, row.b}),
          do: {row.a, row.b, row.way, row.times, row.value, row.band, hd(row.names)}

    assert new == [],
           "Dosi che nessuna ricetta usa: correggi le dosi in Plates, o aggiungi una riga " <>
             "con il motivo in @odd. Dettagli: scripts/coverage.exs, docs/MENU.md."
  end

  # The weeks show only what the search kept. A dose gone wrong can also just leave the
  # menus and stay in what is composed with the food at home.
  test "the usual servings of two foods are not far from the recipes", c do
    ratios = Coverage.read_ratios()
    dishes = Coverage.usual_pairs(c.foods, ratios, c.table)
    assert length(dishes) > 40

    new =
      for row <- Coverage.disproportionate(dishes, ratios, @far),
          row.b != "*",
          not is_map_key(@odd, {row.a, row.b}),
          do: {row.a, row.b, row.way, row.value, row.band}

    assert new == [],
           "Due dosi usuali che insieme nessuna ricetta usa: correggile in Plates, o aggiungi " <>
             "una riga con il motivo in @odd. Dettagli: docs/MENU.md. #{inspect(new)}"
  end

  test "a handful of the protein or a plateful of a condiment is found" do
    ratios = %{
      {"pasta", "tofu"} => {20, 0.4, 0.6, 1.0},
      {"olio", "*"} => {20, 0.01, 0.03, 0.08},
      {"carote", "zucchine"} => {20, 0.4, 0.8, 1.5}
    }

    dish = fn grams ->
      bands = %{"pasta" => "B", "tofu" => "P", "olio" => "T"}
      bands = Map.merge(bands, %{"carote" => "V", "zucchine" => "V"})
      %{name: "prova", grams: grams, bands: Map.take(bands, Map.keys(grams))}
    end

    found = fn grams ->
      for r <- Coverage.disproportionate([dish.(grams)], ratios), do: {r.a, r.b, r.way}
    end

    assert found.(%{"pasta" => 100, "tofu" => 10}) == [{"pasta", "tofu", :much}]
    assert found.(%{"olio" => 80, "pasta" => 80}) == [{"olio", "*", :much}]
    # Little pasta, much protein and little oil are choices.
    assert found.(%{"pasta" => 60, "tofu" => 200, "olio" => 1}) == []
    # A small second vegetable is a serving, a pinch of it is not.
    assert found.(%{"carote" => 40, "zucchine" => 300}) == []
    assert found.(%{"carote" => 10, "zucchine" => 300}) == [{"carote", "zucchine", :little}]
  end

  test "the proportions of the recipes, a food named twice counted once" do
    record = fn amounts ->
      %{
        "kind" => "piatto",
        "taste" => "savoury",
        "forms" => ["pasta", "pasta di legumi", "tofu"],
        "amounts" => amounts
      }
    end

    whole = %{"pasta" => 60, "pasta di legumi" => 40, "tofu" => 200}
    records = List.duplicate(record.(whole), 12)
    assert Coverage.ratios(records)[{"pasta", "tofu"}] == {12, 0.5, 0.5, 0.5}
    assert Coverage.ratios(records)[{"tofu", "*"}] == {12, 2.0, 2.0, 2.0}
    assert Coverage.ratios(tl(records)) == %{}
    # Half of the pasta without an amount says nothing of how much pasta there is.
    partly = List.duplicate(record.(Map.delete(whole, "pasta")), 12)
    refute Map.has_key?(Coverage.ratios(partly), {"pasta", "tofu"})
  end

  test "a second vegetable is half a serving, and only one that goes with the first", c do
    kitchen = %{
      body: Dispensa.Kitchens.planned(Kitchen.initial()),
      foods: c.foods,
      minutes: 30,
      month: 7
    }

    items = %{"tofu-affumicato" => 180, "pomodorini" => 200, "riso" => 80}
    assert "W" in Pieces.open_bands(items, c.foods)

    options = Pieces.additions(kitchen, items, "W")
    assert options != []
    first = Bands.info(c.foods["pomodorini"])
    assert Enum.all?(options, &Plates.second_of?(&1.info, first, c.table))

    new = hd(options)
    both = Pieces.add(kitchen, items, new.id)
    alone = Pieces.add(kitchen, Map.delete(items, "pomodorini"), new.id)
    assert both[new.id] < alone[new.id]
    refute "W" in Pieces.open_bands(both, c.foods)

    # It stays the smaller one when it changes, and still goes with the first.
    changed = Pieces.alternatives(kitchen, both, new.id)
    assert Enum.all?(changed, &Plates.second_of?(&1.info, first, c.table))

    pieces = for {id, qty} <- both, do: {c.foods[id], Bands.info(c.foods[id]), qty}
    title = Plates.title(pieces)
    assert title =~ "pomodorini"
    assert title =~ new.info.family
  end

  test "what is left at home is enough for a second vegetable, not for the only one", c do
    # The least broccoli of a second serving is under that of a first one.
    info = Bands.info(c.foods["broccoli"])
    least = fn info -> c.foods["broccoli"] |> Plates.sizes(info, 1.0, false) |> Enum.min() end
    left = least.(Map.put(info, :second, true))
    assert left < least.(info)

    stock = %{"tofu-affumicato" => 180, "carote" => 200, "riso" => 80, "broccoli" => left}
    body = Dispensa.Kitchens.planned(Kitchen.initial()) |> Map.put("stock", stock)
    kitchen = %{body: body, foods: c.foods, minutes: 60, month: 12, home: true}
    ids = fn items, band -> for o <- Pieces.additions(kitchen, items, band), do: o.id end

    plate = Map.take(stock, ["tofu-affumicato", "riso"])
    refute "broccoli" in ids.(plate, "V")
    assert "broccoli" in ids.(Map.put(plate, "carote", 200), "W")
  end

  test "another product in the place of the first vegetable keeps its serving", c do
    kitchen = %{body: Dispensa.Kitchens.planned(Kitchen.initial()), foods: c.foods, month: 7}
    # A hundred grams of lettuce are a plateful, half a pack of tomatoes is not.
    items = %{"tofu-affumicato" => 180, "fr-lattuga" => 100, "pomodorini" => 125, "riso" => 80}

    salads =
      for o <- Pieces.alternatives(kitchen, items, "fr-lattuga"), o.info.role == :salad, do: o.qty

    assert salads != []
    assert Enum.all?(salads, &(&1 >= 75)), inspect(salads)
  end

  test "looking for what is enough only as a second vegetable finds a dish", c do
    left = %{"tofu-affumicato" => 180, "carote" => 200, "riso" => 160, "broccoli" => 100}
    body = Dispensa.Kitchens.planned(Kitchen.initial()) |> Map.put("stock", left)
    today = ~D[2026-12-21]

    offers =
      Dispensa.Offers.find(body, today, "dinner", c.foods, Kitchen.catalog("recipes"), today, %{
        home: true,
        with: ["broccoli"],
        query: ""
      })

    dishes = for list <- [offers.home, offers.longer], o <- list, do: o.meal["items"]
    assert Enum.any?(dishes, &(&1["broccoli"] && &1["carote"])), inspect(dishes)
  end

  test "a plate can have two condiments, and only two that go together", c do
    kitchen = %{body: Dispensa.Kitchens.planned(Kitchen.initial()), foods: c.foods, month: 7}
    soy = of_role(c, :soy_sauce)
    items = %{"tofu-affumicato" => 180, "broccoli" => 200, "riso" => 80, soy => 10}
    first = Bands.info(c.foods[soy])

    assert "S" in Pieces.open_bands(items, c.foods)
    options = Pieces.additions(kitchen, items, "S")
    assert Enum.any?(options, &(&1.info.family == "semi"))
    assert Enum.all?(options, &Plates.finish_of?(&1.info, first, c.table))

    seeds = Enum.find(options, &(&1.info.family == "semi"))
    both = Pieces.add(kitchen, items, seeds.id)
    refute "S" in Pieces.open_bands(both, c.foods)
    assert Pieces.additions(kitchen, both, "S") == []

    # A condiment that changes still goes with the other one.
    for id <- [soy, seeds.id], option <- Pieces.alternatives(kitchen, both, id) do
      other = Bands.info(c.foods[hd([soy, seeds.id] -- [id])])

      assert Plates.finish_of?(option.info, other, c.table) or
               Plates.finish_of?(other, option.info, c.table),
             option.id
    end

    # The second one stays out of the name, both are in the steps.
    recipe = recipe(c, both)
    assert recipe["name"] == recipe(c, items)["name"]
    assert Enum.any?(recipe["steps"], &(&1 =~ "salsa di soia"))
    assert Enum.any?(recipe["steps"], &(&1 =~ "semi"))
  end

  test "ketchup, mustard, capers and vinegar are never the only condiment", c do
    kitchen = %{body: Dispensa.Kitchens.planned(Kitchen.initial()), foods: c.foods, month: 7}
    plate = %{"tofu-affumicato" => 180, "pomodorini" => 200, "patate" => 250}
    only = [:capers, :mustard, :ketchup, :vinegar]

    offered = fn items, band ->
      for o <- Pieces.additions(kitchen, items, band), do: o.info.role
    end

    assert offered.(plate, "T") != []
    refute Enum.any?(offered.(plate, "T"), &(&1 in only))

    mayo = of_role(c, :mayo)
    assert :ketchup in offered.(Map.put(plate, mayo, 15), "S")

    # On friselle nobody wants it.
    friselle = of_role(c, :frisella)
    refute :ketchup in offered.(%{"tofu-affumicato" => 180, friselle => 60, mayo => 15}, "S")

    for o <- Pieces.alternatives(kitchen, Map.put(plate, mayo, 15), mayo),
        do: refute(o.info.role in only)
  end

  test "soy sauce follows only an avocado, in half a dose and only in a bowl", c do
    kitchen = %{body: Dispensa.Kitchens.planned(Kitchen.initial()), foods: c.foods, month: 7}
    soy = of_role(c, :soy_sauce)
    avocado = of_role(c, :avocado)
    bowl = %{"tofu-affumicato" => 180, "fr-cetrioli" => 200, "riso" => 80, avocado => 60}

    assert "S" in Pieces.open_bands(bowl, c.foods)

    offered = fn items ->
      for o <- Pieces.additions(kitchen, items, "S"), o.info.role == :soy_sauce, do: o.id
    end

    assert [sauce | _] = offered.(bowl)
    both = Pieces.add(kitchen, bowl, sauce)
    assert both[sauce] == 5
    assert recipe(c, both)["name"] == recipe(c, bowl)["name"]

    wrap = bowl |> Map.delete("riso") |> Map.put(of_role(c, :wrap), 100)
    assert offered.(wrap) == []

    info = &Bands.info(c.foods[&1])
    assert Plates.finish_of?(info.(soy), info.(avocado), c.table)
    refute Plates.finish_of?(info.(soy), info.(of_role(c, :tahini)), c.table)

    for base <- ~w(pasta piadina pane) do
      refute Plates.finish_suits?(info.(soy), ["tofu", "insalata", base], c.table)
    end
  end

  test "what is at home makes a plate with two compatible condiments", c do
    for {first, second, fits?} <- [{:soy_sauce, :seeds, true}, {:soy_sauce, :ketchup, false}] do
      one = of_role(c, first)
      two = of_role(c, second)

      stock = %{
        "tofu-affumicato" => 180,
        "broccoli" => 200,
        "riso" => 80,
        one => 100,
        two => 100
      }

      body = Dispensa.Kitchens.planned(Kitchen.initial()) |> Map.put("stock", stock)
      today = ~D[2026-12-21]

      offers =
        Dispensa.Offers.find(body, today, "dinner", c.foods, Kitchen.catalog("recipes"), today, %{
          home: true,
          with: [one, two],
          query: ""
        })

      dishes = for list <- [offers.home, offers.longer], o <- list, do: o.meal["items"]
      assert Enum.any?(dishes, &(&1[one] && &1[two])) == fits?, inspect(dishes)
    end
  end

  test "ready polenta is a base, browned in slices", c do
    plate = %{"tofu-affumicato" => 180, "broccoli" => 200}
    stock = Map.put(plate, of_role(c, :grill_polenta), 500)
    body = Dispensa.Kitchens.planned(Kitchen.initial()) |> Map.put("stock", stock)
    kitchen = %{body: body, foods: c.foods, month: 1, home: true}

    assert [polenta] = Pieces.additions(kitchen, plate, "B")

    assert polenta.qty in 120..200
    recipe = recipe(c, Map.put(plate, polenta.id, polenta.qty))
    assert Enum.any?(recipe["steps"], &(&1 =~ "polenta pronta a fette"))
  end

  defp recipe(c, items),
    do: Plates.recipe(for({id, q} <- items, do: {c.foods[id], Bands.info(c.foods[id]), q}))

  # The same product every time, the first of its role.
  defp of_role(c, role) do
    Enum.min(
      for {id, food} <- c.foods,
          info = Bands.info(food),
          info.role == role,
          info.eligible,
          Planner.suggestible_food?(id, food),
          do: id
    )
  end

  test "ordinary bread and plain seeds have a place at breakfast", c do
    role = &Bands.info(c.foods[&1]).role
    plain = Map.reject(c.foods, fn {id, _} -> role.(id) in [:sweet_bread, :rusks] end)

    toasts =
      for {_, %{"template" => "colazione-" <> _} = recipe} <- breakfasts(plain, []),
          {id, _} <- recipe["items"],
          role.(id) == :bread,
          recipe["template"] != "colazione-avocado-toast",
          do: c.foods[id]["name"]

    assert toasts != []
    refute Enum.any?(toasts, &(&1 =~ ~r/oliv|cipoll|pomodor/i))

    seeds = for {id, food} <- c.foods, food["name"] =~ ~r/^semi di (chia|zucca)/iu, do: id
    bowls = for {_, r} <- breakfasts(c.foods, seeds), Enum.any?(seeds, &r["items"][&1]), do: r
    assert bowls != []

    assert Enum.all?(
             bowls,
             &(&1["name"] =~ "semi" or Enum.any?(&1["steps"], fn s -> s =~ "semi" end))
           )
  end

  defp breakfasts(foods, must) do
    Breakfasts.complete(%{}, foods, %{
      must: if(must == [], do: [], else: [MapSet.new(must)]),
      requested: [{0, "breakfast"}],
      stores: %{"preferred" => ["Esselunga"], "strict" => false}
    })
  end
end
