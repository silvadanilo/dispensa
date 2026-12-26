defmodule Dispensa.MenuTest do
  @moduledoc """
  Whole weeks composed with the real catalogue for a made-up person who has
  accepted a plan. One week is shared by the checks that only read it.
  """
  use ExUnit.Case, async: false

  alias Dispensa.{
    Bands,
    Discovery,
    Dishes,
    Extras,
    Kitchen,
    Kitchens,
    Menu,
    Pairings,
    Planner,
    Plates,
    Stores,
    Times
  }

  # A future Monday: every day of the week is still to eat.
  @today ~D[2027-01-11]
  @week "2027-01-11"
  @main ~w(lunch dinner)
  @keys for day <- 0..6, slot <- Kitchen.slots(), do: {day, slot}

  setup_all do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    body = Kitchens.planned(Kitchen.initial(), %{}, @today)

    %{
      foods: foods,
      recipes: recipes,
      body: body,
      week: Kitchen.compose(body, @week, foods, recipes, @today)
    }
  end

  defp compose(c, body), do: Kitchen.compose(body, @week, c.foods, c.recipes, @today)

  # Every dish of the week as `{day, slot, items}`.
  defp dishes(c, body) do
    known = Map.merge(c.recipes, body["recipes"])

    for {day, slot} = k <- @keys,
        meal = Kitchen.meals(body, @week)[Kitchen.key(k)],
        do: {day, slot, Kitchen.items(meal, known)}
  end

  defp products(dishes), do: for({_, _, items} <- dishes, {id, _} <- items, uniq: true, do: id)

  defp per_day(c, dishes) do
    for day <- 0..6 do
      for {^day, _, items} <- dishes, reduce: %{kcal: 0, protein: 0} do
        sum ->
          totals = Planner.totals(c.foods, items)
          %{kcal: sum.kcal + totals.kcal, protein: sum.protein + totals.protein}
      end
    end
  end

  test "a week follows the plan with a short shopping list", c do
    dishes = dishes(c, c.week)
    assert length(dishes) == 28
    goal = c.body["targets"]["kcal"]

    days = per_day(c, dishes)

    for {day, i} <- Enum.with_index(days) do
      wanted = Enum.at(c.body["plan"]["days"], i)
      assert_in_delta day.kcal, wanted, 0.08 * wanted
      # The tests search less than the app does: a single day can lag behind.
      assert day.protein > 0.75 * c.body["targets"]["protein"]
    end

    assert_in_delta Enum.sum(for d <- days, do: d.kcal) / 7, goal, 0.04 * goal
    assert Enum.sum(for d <- days, do: d.protein) / 7 > 0.9 * c.body["targets"]["protein"]
    assert length(products(dishes)) <= 32
  end

  test "every lunch and dinner is a balanced plate, varied through the week", c do
    mains = for {day, slot, items} <- dishes(c, c.week), slot in @main, do: {day, slot, items}

    for {_, _, items} <- mains do
      bands = for {id, _} <- items, do: Bands.info(c.foods[id]).band
      # A soup, a ready dish or a reviewed recipe can hold everything at once.
      assert "P" in bands or "U" in bands or Planner.totals(c.foods, items).protein >= 20
      assert map_size(items) in 1..7
    end

    # With this short search. `MenuSearchTest` asks more to the search of the app.
    assert mains |> Enum.uniq_by(&(elem(&1, 2) |> Map.keys() |> Enum.sort())) |> length() >= 7
  end

  test "pieces that clash never share a plate", c do
    table = Pairings.table(%{})

    for {_, slot, items} <- dishes(c, c.week), slot in @main, not reviewed?(c, items) do
      families = for {id, _} <- items, do: Bands.info(c.foods[id]).family

      for a <- families, b <- families, a && b && a < b do
        assert Pairings.score(table, a, b) > -2, "#{a} con #{b}"
      end
    end
  end

  # A reviewed recipe keeps its foods and can change their quantities.
  defp reviewed?(c, items),
    do: Enum.any?(c.recipes, fn {_, r} -> Map.keys(r["items"]) == Map.keys(items) end)

  test "each meal fits the time the plan gives it", c do
    known = Map.merge(c.recipes, c.week["recipes"])

    for {_, slot} = k <- @keys do
      meal = Kitchen.meals(c.week, @week)[Kitchen.key(k)]
      limit = Times.limit(Kitchen.meal_mode(c.week, @week, k))
      recipe = known[meal["id"]]
      minutes = Times.needed(recipe) || recipe["minutes"]
      assert Planner.fits_total?(minutes, limit), "#{slot}: #{recipe["name"]}, #{minutes} minuti"
    end
  end

  test "the same request always gives the same week, another seed a different one", c do
    assert compose(c, c.body) == c.week
    other = c.week |> Kitchen.restart(@today) |> then(&compose(c, &1))
    refute Kitchen.meals(other, @week) == Kitchen.meals(c.week, @week)
  end

  test "only vegan products of the shared catalogue are proposed", c do
    # A personal food, however good and at home, is never used.
    body =
      c.body
      |> put_in(
        ["foods", "my-1"],
        Kitchens.food("my-1", %{"name" => "Tofu mio", "protein" => 20})
      )
      |> put_in(["stock", "my-1"], 1000)
      |> put_in(["ratings", "my-1"], 5)

    foods = Discovery.for_kitchen(c.foods, body)
    week = Kitchen.compose(body, @week, foods, c.recipes, @today)

    for id <- products(dishes(c, week)) do
      assert Planner.suggestible_food?(id, foods[id])
      refute id == "my-1"
    end
  end

  test "votes, tastes told in the consultation and shops are respected", c do
    [never, also | _] =
      for id <- products(dishes(c, c.week)), Bands.info(c.foods[id]).band == "P", do: id

    body =
      Kitchen.initial()
      |> Kitchens.planned(
        %{
          "avoid" => ["funghi"],
          "favour" => ["tempeh"],
          "stores" => ["Lidl"],
          "only_stores" => true
        },
        @today
      )
      |> put_in(["ratings", never], 1)
      |> put_in(["ratings", also], 1)

    # A short search does not always find room for a taste: one of three weeks does.
    weeks =
      for seed <- 1..3 do
        body = put_in(body, ["weeks", @week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})
        products(dishes(c, compose(c, body)))
      end

    ids = weeks |> Enum.concat() |> Enum.uniq()
    refute never in ids
    refute also in ids
    for id <- ids, do: refute(Stores.outside?(c.foods[id], ["Lidl"]))
    for id <- ids, do: refute(c.foods[id]["name"] =~ ~r/fungh/i)
    assert Enum.any?(ids, &(Bands.info(c.foods[&1]).role == :tempeh))
  end

  test "two favourite products can take turns according to last week's meals", c do
    # Exercise the production search budget. The shortened test search
    # can stop before it resolves the competition between favourite meals.
    settings = Application.fetch_env!(:dispensa, Dispensa.Menu)
    on_exit(fn -> Application.put_env(:dispensa, Dispensa.Menu, settings) end)
    Application.put_env(:dispensa, Dispensa.Menu, [])

    cutlet = "cotolette-vemondo"
    seitan = "off-8012666072514"
    body = put_in(c.body, ["ratings"], %{cutlet => 5, seitan => 5})

    for {last, next} <- [{cutlet, seitan}, {seitan, cutlet}] do
      meal = %{"id" => "previous", "items" => %{last => 100}}
      previous = %{"meals" => %{"0-lunch" => meal}}
      voted = body |> put_in(["weeks", "2027-01-04"], previous) |> empty(1)
      week = compose(c, voted)
      assert next in products(dishes(c, week))
      assert week["weeks"]["2027-01-04"] == previous
      assert compose(c, voted) == week
    end
  end

  test "a product vote cannot override the plan, strict shops or a whole serving", c do
    id = "cotolette-vemondo"
    voted = c.body |> put_in(["ratings", id], 5) |> empty(1)
    strict = put_in(voted, ["stores", "strict"], true)
    avoided = put_in(voted, ["plan", "avoid"], ["glutine"])
    cleared = Kitchen.rating(voted, "ratings", id, 0, c.recipes, @today)
    assert compose(c, cleared) == compose(c, empty(c.body, 1))

    for body <- [strict, put_in(strict, ["stock", id], 50), avoided] do
      refute id in products(dishes(c, compose(c, body)))
    end

    # One cutlet already at home can be served without shopping at Lidl.
    stocked = put_in(strict, ["stock", id], 100)
    week = compose(c, stocked)
    assert for({_, _, items} <- dishes(c, week), q = items[id], do: q) == [100]
    assert week["stock"] == stocked["stock"]
    refute id in products(dishes(c, compose(c, put_in(stocked, ["ratings", id], 1))))
  end

  test "a favourite from an excluded shop can only use the stock left for the week", c do
    id = "cotolette-vemondo"
    greens = "tg-bonduelle-ratatouille"
    foods = Map.take(c.foods, [id, greens])
    dinner = {0, "dinner"}
    lunch = {1, "lunch"}
    later = {2, "lunch"}

    # No other protein can hide a missing portion. One double dinner needs
    # two cutlets, both still good the following day.
    opts = %{
      stores: %{"preferred" => ["Tigros"], "strict" => true},
      ratings: %{id => 5, greens => 5},
      requested: [dinner, lunch, later],
      mirror: %{dinner => lunch},
      stock: %{id => 200},
      month: 1
    }

    assert %{meals: meals} = Menu.plan(foods, [], opts)
    assert map_size(meals) == 2
    assert meals[dinner].items[id] == 100
    assert meals[lunch] == meals[dinner]

    expired = Map.put(opts, :expiries, %{id => 0})
    assert Menu.plan(foods, [], expired).meals == %{}

    saved = %{"id" => "saved", "slots" => [], "items" => %{id => 100}}
    fixed = Map.put(opts, :locks, %{later => "saved"})
    assert Map.keys(Menu.plan(foods, [saved], fixed).meals) == [later]
    eaten = Map.put(fixed, :consumed_keys, [later])
    assert map_size(Menu.plan(foods, [saved], eaten).meals) == 3

    single = %{fixed | requested: [dinner], mirror: %{}}
    assert [%{meals: choice}] = Menu.choices(foods, [saved], single, 1)
    assert choice[dinner].items[id] == 100
    assert Menu.choices(foods, [saved], put_in(single, [:stock, id], 100), 1) == []
  end

  test "a new favourite waits for a redraw and respects saved meals and cooking times", c do
    fast = "cotolette-vemondo"
    slow = "off-8019730014906"
    manual = "off-4056489469087"
    known = Map.merge(c.recipes, c.week["recipes"])

    before =
      c.week
      |> put_in(["weeks", @week, "meals", "0-lunch", "pin"], true)
      |> Kitchen.toggle_done(@week, "0-dinner", known)

    rated =
      Enum.reduce([slow, manual, fast], before, fn id, body ->
        Kitchen.rating(body, "ratings", id, 5, known, @today)
      end)

    assert rated["weeks"] == before["weeks"]

    {:ok, after_vote} = Kitchen.generate(rated, @week, c.foods, known, {:week, "5"}, @today)
    meals = Kitchen.meals(after_vote, @week)
    assert map_size(meals) == 28
    fixed = ~w(0-lunch 0-dinner)
    assert Map.take(meals, fixed) == Map.take(Kitchen.meals(before, @week), fixed)

    fresh = Map.drop(meals, fixed)
    recipes = Map.merge(known, after_vote["recipes"])
    used = Kitchen.sum(fresh, recipes)
    assert Map.fetch!(used, fast) > 0
    refute used[slow]
    refute used[manual]
    for {_, meal} <- fresh, do: assert(Times.needed(recipes[meal["id"]]) <= 5)
  end

  # A dish the person cooks, voted from the page of the recipe.
  defp vote(body, c, items, stars) do
    known = Map.merge(c.recipes, body["recipes"])
    body = body |> empty(1) |> Dishes.put(@today, "dinner", items, c.foods, known, pin: false)
    put_in(body, ["recipe_ratings", Kitchen.meals(body, @week)["0-dinner"]["id"]], stars)
  end

  # How many times the products of a dish are on the same plate, whatever is added.
  defp served(c, body, items) do
    wanted = Map.keys(items)
    Enum.count(dishes(c, body), fn {_, _, plate} -> wanted -- Map.keys(plate) == [] end)
  end

  defp empty(body, seed),
    do: put_in(body, ["weeks", @week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})

  test "a dish voted «Preferito» returns every week, wherever its products are sold", c do
    items = %{"sedanini" => 60, "tofu-affumicato" => 180, "tg-bonduelle-ratatouille" => 375}

    for {stores, seed} <- [{[], 1}, {["Lidl", "Tigros"], 2}, {["Esselunga", "Tigros"], 3}] do
      body = Kitchens.planned(Kitchen.initial(), %{"stores" => stores}, @today)
      voted = body |> vote(c, items, 5) |> empty(seed)
      assert served(c, compose(c, voted), items) in 1..4, inspect(stores)

      # A refused dish never comes back, whatever else is liked.
      refused = body |> vote(c, items, 1) |> empty(seed)
      assert served(c, compose(c, refused), items) == 0
    end
  end

  test "many favourites take turns, week after week", c do
    favourites = [
      %{"tempeh" => 150, "tg-primia-misto-funghi-trifolati" => 190, "patate-pronte" => 125},
      %{"burger-melanzane" => 200, "fagiolini" => 200},
      %{"tempeh" => 150, "beamy-pure-legumi" => 80},
      %{"tg-garden-gourmet-polpette-vegetali-con-verdure" => 200, "fagiolini" => 200},
      %{"sedanini" => 60, "tofu-affumicato" => 180, "tg-bonduelle-ratatouille" => 375}
    ]

    body = Enum.reduce(favourites, c.body, &vote(&2, c, &1, 5))

    seen =
      for seed <- 1..4 do
        week = compose(c, empty(body, seed))
        found = for items <- favourites, served(c, week, items) > 0, do: items
        assert found != []
        # The other meals of the week stay different from each other.
        mains = for {_, slot, items} <- dishes(c, week), slot in @main, do: Map.keys(items)
        assert length(Enum.uniq(mains)) >= 7
        found
      end

    assert seen |> Enum.concat() |> Enum.uniq() |> length() >= 3
  end

  test "a pizza on Wednesday makes the rest of that day lighter", c do
    wednesday = Date.add(@today, 2)
    pizza = %{"name" => "Pizza", "kcal" => 900, "protein" => 30, "carbs" => 120, "fat" => 28}
    body = c.week |> Extras.add(wednesday, [pizza], "dinner") |> Kitchen.restart(@today)
    body = compose(c, body)
    assert Extras.free?(Kitchen.meals(body, @week)["2-dinner"])

    [monday, _, wednesday | _] = per_day(c, dishes(c, body))
    goal = c.body["targets"]["kcal"]
    assert_in_delta wednesday.kcal + 900, goal, 0.12 * goal
    assert_in_delta monday.kcal, goal, 0.1 * goal
  end

  test "other dishes for a meal are real alternatives, within its time and the votes", c do
    ideas = fn body, key ->
      Kitchen.ideas(body, @week, key, c.foods, c.recipes, @today, count: 5)
    end

    now = Kitchen.meals(c.week, @week)["0-lunch"]["id"]
    known = Map.merge(c.recipes, c.week["recipes"])
    # A fixed recipe at its original serving keeps quantities on the recipe.
    items = fn idea -> Kitchen.items(idea.meal, %{idea.recipe["id"] => idea.recipe}) end

    for key <- ~w(0-breakfast 0-lunch 3-snack 2-dinner) do
      found = ideas.(c.week, key)
      names = for idea <- found, do: idea.recipe["name"]
      assert length(found) == 5 and names == Enum.uniq(names)
      refute known[Kitchen.meals(c.week, @week)[key]["id"]]["name"] in names

      for idea <- found do
        assert idea.recipe["total"] <= 60
        assert map_size(items.(idea)) > 0
        assert Enum.all?(Map.keys(items.(idea)), &c.foods[&1])
      end
    end

    lunches = ideas.(c.week, "0-lunch")
    assert Enum.all?(lunches, &(Times.needed(&1.recipe) <= 15 and &1.recipe["id"] != now))

    # Five dishes and at least four different things to build them around.
    leads =
      for idea <- lunches do
        idea
        |> items.()
        |> Enum.map(fn {id, q} -> {Bands.info(c.foods[id]), q} end)
        |> Enum.filter(fn {info, _} -> info.band in ~w(P U) end)
        |> Enum.max_by(&elem(&1, 1), fn -> {%{family: nil}, 0} end)
        |> elem(0)
        |> Map.fetch!(:family)
      end

    assert leads |> Enum.uniq() |> length() >= 4

    # A product voted «Mai» does not come back through this door either.
    [first | _] = lunches
    {never, _} = Enum.max_by(items.(first), &elem(&1, 1))
    voted = put_in(c.week, ["ratings", never], 1)
    refute Enum.any?(ideas.(voted, "0-lunch"), &is_map_key(items.(&1), never))
  end

  test "a lunch can have legumes beside its protein, in the serving of a side", c do
    cutlet = "cotolette-vemondo"
    greens = "tg-bonduelle-ratatouille"
    must = for id <- [cutlet, "edamame", greens], do: MapSet.new([id])
    opts = %{requested: [{0, "lunch"}], must: must, month: 1}

    assert [%{meals: meals, recipes: recipes}] = Dispensa.Menu.choices(c.foods, [], opts, 1)
    items = meals[{0, "lunch"}].items

    assert Enum.all?([cutlet, "edamame", greens], &is_map_key(items, &1))
    assert items["edamame"] <= 140
    assert [%{"name" => name}] = Map.values(recipes)
    assert name =~ "edamame"
  end

  test "a time nobody can respect leaves the meal open instead of breaking the rule", c do
    foods = Map.take(c.foods, ~w(tempeh riso fr-zucchine))
    body = put_in(c.body, ["weekly_modes", "0-dinner"], "5")
    week = Kitchen.compose(body, @week, foods, %{}, @today)
    assert Kitchen.meals(week, @week)["0-dinner"] == nil

    # Each piece alone would fit, not the two to slice together.
    foods = Map.take(c.foods, ~w(tempeh fr-zucchine))
    body = put_in(c.body, ["weekly_modes", "0-dinner"], "15")
    week = Kitchen.compose(body, @week, foods, %{}, @today)
    assert Kitchen.meals(week, @week)["0-dinner"] == nil
    body = put_in(body, ["weekly_modes", "0-dinner"], "30")
    week = Kitchen.compose(body, @week, foods, %{}, @today)
    meal = Kitchen.meals(week, @week)["0-dinner"]
    assert week["recipes"][meal["id"]]["total"] == 20
  end

  test "«cucino doppio» puts the dinner in the next lunch", c do
    body = Kitchens.planned(Kitchen.initial(), %{"double_dinner" => true}, @today)
    meals = Kitchen.meals(compose(c, body), @week)

    for day <- 0..3 do
      dinner = meals["#{day}-dinner"]
      lunch = meals["#{day + 1}-lunch"]
      assert lunch["id"] == dinner["id"]
      assert lunch["ready"] == "#{@week}/#{day}-dinner"
    end
  end

  test "a dry bread is served by its flour and not by the weight of a soft one", c do
    carasau =
      Enum.find(
        Map.values(c.foods),
        &(&1["name"] == "Pane carasau" and Bands.info(&1).role == :flatbread)
      )

    soft = Kitchens.food("x", %{"name" => "Focaccia", "kcal" => 270, "pack" => nil})
    info = %{Bands.info(carasau) | piece: nil}
    assert info.role == :flatbread
    assert Enum.max(Plates.sizes(carasau, info)) < Enum.max(Plates.sizes(soft, info))
  end

  test "every role has a dose that makes sense", c do
    for {id, food} <- c.foods, info = Bands.info(food), Plates.role?(info.role) do
      sizes = Plates.sizes(food, info)
      assert sizes != [], id
      assert Enum.all?(sizes, &(&1 > 0 and &1 <= 700)), id
      assert sizes == Enum.sort(sizes), id
      assert is_integer(Plates.minutes(food, info))
    end
  end
end
