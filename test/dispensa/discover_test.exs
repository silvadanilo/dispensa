defmodule Dispensa.DiscoverTest do
  @moduledoc "Made-up kitchens and the real catalogue."
  use ExUnit.Case, async: true

  alias Dispensa.{Discover, Habits, Kitchen, Kitchens, Leftovers, Planner, Tools}

  # A Wednesday. The snack has five minutes, so a cream is always longer.
  @today ~D[2027-01-13]
  @week "2027-01-11"
  @friday ~D[2027-01-15]

  setup_all do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    empty = Kitchens.planned(Kitchen.initial(), %{}, @today)
    planned = Kitchen.compose(empty, @week, foods, recipes, @today)
    %{foods: foods, recipes: recipes, empty: empty, body: planned, liked: eats(planned)}
  end

  # Somebody who eats yogurt with cocoa.
  defp eats(body, id \\ "yogurt-cacao") do
    for day <- 0..1, reduce: put_in(body, ["recipe_ratings", id], 5) do
      body ->
        put_in(body, ["weeks", @week, "meals", "#{day}-snack"], %{"id" => id, "done" => true})
    end
  end

  defp find(c, body, intent, options \\ []) do
    {slot, options} = Keyword.pop(options, :slot, "snack")
    {date, options} = Keyword.pop(options, :date, @friday)
    Discover.find(body, date, slot, c.foods, c.recipes, @today, intent, options)
  end

  defp dishes(c, body, intent, options \\ []) do
    assert {:ok, %{dishes: dishes}} = find(c, body, intent, options)
    dishes
  end

  defp items(%{meal: meal, recipe: recipe}), do: meal["items"] || recipe["items"]
  defp cream(dishes), do: Enum.find(dishes, &(&1.recipe["template"] == "crema-cacao"))

  defp choose(c, body, dish, options \\ [], doc \\ %{}) do
    doc = Map.merge(%{version: 7, body: body}, doc)
    shown = Map.put(dish, :version, 7)
    c = Map.put(c, :today, @today)
    Discover.choose(doc, shown, {options[:date] || @friday, "snack"}, c, options)
  end

  describe "find/8" do
    test "from yogurt with cocoa to the cream of silken tofu, never bought", c do
      dishes = dishes(c, c.liked, :new)
      cream = cream(dishes)
      assert Enum.find_index(dishes, &(&1 == cream)) < 6
      assert "silken" in cream.missing
      assert c.foods["silken"]["store"] == "Esselunga"
      assert {cream.hands, cream.fits_time?} == {10, false}
      assert {:chilling, _} = cream.rest
      assert cream.unknown_tools == ["frullatore"]
      assert cream.why =~ "Hai votato «Preferito»"
      assert cream.why =~ "tofu vellutato invece di yogurt di soia"
      # The dishes that fit come first.
      assert Enum.sort_by(dishes, &(not &1.fits_time?)) == dishes
    end

    test "logged and never voted is enough, and is said as it is", c do
      {_, body} = pop_in(c.liked, ["recipe_ratings", "yogurt-cacao"])
      assert cream(dishes(c, body, :new)).why =~ "2 volte"
    end

    test "the three intentions go further and further", c do
      # The favourite can be in the menu of that day, and is no news there.
      {_, body} = pop_in(c.liked, ["weeks", @week, "meals", "4-snack"])
      kitchen = fn intent -> dishes(c, body, intent) end
      habits = Habits.build(c.liked, c.recipes, c.foods, "snack", @today)

      steps = fn dish ->
        traits = Habits.traits(dish.recipe, items(dish), c.foods, "snack")

        habits.liked
        |> Enum.map(&Habits.compare(traits, &1.traits, habits.seen).steps)
        |> Enum.min()
      end

      assert [%{recipe: %{"id" => "yogurt-cacao"}} | _] = safe = kitchen.(:safe)
      assert Enum.all?(safe, &(steps.(&1) <= 1))
      assert Enum.all?(kitchen.(:new), &(steps.(&1) == 1))
      assert Enum.all?(kitchen.(:surprise), &(steps.(&1) >= 2))
    end

    test "the other meals too, varied, within every rule, and all of them can be chosen", c do
      for {slot, intent} <- [{"breakfast", :new}, {"lunch", :surprise}, {"dinner", :safe}] do
        dishes = dishes(c, c.liked, intent, slot: slot)
        assert length(dishes) in 1..12
        assert dishes == Enum.uniq_by(dishes, & &1.recipe["name"])

        for dish <- dishes do
          assert dish.why =~ ~r/\.$/
          assert slot in dish.recipe["slots"] or slot in ~w(lunch dinner)

          for {id, _} <- items(dish), do: assert(Planner.suggestible_food?(id, c.foods[id]), id)

          result =
            Discover.choose(
              %{version: 7, body: c.liked},
              Map.put(dish, :version, 7),
              {@friday, slot},
              Map.put(c, :today, @today)
            )

          assert match?({:ok, _}, result) or match?({:error, {:ask, _}}, result), inspect(result)
        end
      end
    end

    test "without history nobody claims to know a taste", c do
      for intent <- Discover.intents() do
        assert {:ok, %{history: false, dishes: [_ | _] = dishes}} = find(c, c.empty, intent)
        for dish <- dishes, do: refute(dish.why =~ ~r/Hai (votato|mangiato|già)/)
      end

      assert {:ok, %{history: true}} = find(c, c.liked, :new)
    end

    test "another brand and another dose are the same dish", c do
      traits = &Habits.traits(%{"template" => "x"}, &1, c.foods, "snack")
      a = traits.(%{"tg-valsoia-yosoi-bianco-cremoso" => 125, "banana" => 80})
      b = traits.(%{"sojasun" => 150, "off-2440410002283" => 120})
      gap = Habits.compare(a, b, MapSet.new(["banana"]))
      assert gap.steps == 0
    end

    test "votes, avoided foods, shops and tools exclude", c do
      silken? = fn body -> Enum.any?(dishes(c, body, :new), &is_map_key(items(&1), "silken")) end
      assert silken?.(c.liked)
      refute silken?.(put_in(c.liked, ["ratings", "silken"], 1))
      refute silken?.(put_in(c.liked, ["plan", "avoid"], ["tofu vellutato"]))
      refute silken?.(Tools.put(c.liked, "frullatore", false))
      lidl = %{c.liked | "stores" => %{"preferred" => ["Lidl"], "strict" => true}}

      case find(c, lidl, :new) do
        {:ok, %{dishes: dishes}} -> refute Enum.any?(dishes, &is_map_key(items(&1), "silken"))
        {:none, reason} -> assert reason in [:shops, :intent]
      end
    end

    test "only with what is at home", c do
      assert find(c, c.liked, :new, home: true) == {:none, :home}
      stock = %{"silken" => 400, "cacao" => 100, "sciroppo" => 250}
      body = c.liked |> Map.put("stock", stock) |> Tools.put("frullatore", true)
      dishes = dishes(c, body, :new, home: true)
      assert cream(dishes)
      for dish <- dishes, do: assert(dish.missing == [])
    end

    test "a meal that is not open, and a time too short", c do
      assert find(c, c.liked, :new, date: ~D[2027-01-12]) == {:none, :past}
      done = put_in(c.liked, ["weeks", @week, "meals", "4-snack", "done"], true)
      assert find(c, done, :new) == {:none, :logged}
      out = put_in(c.liked, ["weeks", @week, "modes", "4-snack"], "out")
      assert find(c, out, :new) == {:none, :closed}

      stock = %{"silken" => 400, "cacao" => 100, "sciroppo" => 250}
      body = c.liked |> Map.put("stock", stock) |> Tools.put("frullatore", true)
      assert find(c, body, :new, home: true, in_time: true) == {:none, :time}
      no = Tools.put(body, "frullatore", false)
      assert find(c, no, :new, home: true) == {:none, {:tools, ["frullatore"]}}
    end

    test "the reuse can wait for the dish that is shown", c do
      body = Tools.put(c.liked, "frullatore", true)
      catalog = c |> Map.take([:foods, :recipes]) |> Map.put(:today, @today)
      later = cream(dishes(c, body, :new, reuse: false))
      refute is_map_key(later, :reuse)
      now = cream(dishes(c, body, :new))
      assert Map.delete(now, :reuse) == later
      use = Discover.reuse(body, {@friday, "snack"}, later, catalog)
      assert use.qty <= hd(later.leftovers).free

      # A dish of another list says the same of itself, without a reason.
      about = Discover.about(body, {@friday, "snack"}, later, catalog)
      assert about == %{later | why: nil}
    end

    test "what was seen can be skipped, and a search writes nothing", c do
      [first | _] = dishes(c, c.liked, :new)
      again = dishes(c, c.liked, :new, skip: [first.recipe["id"]])
      refute first.recipe["id"] in Enum.map(again, & &1.recipe["id"])
    end

    test "two kitchens do not see each other", c do
      other = eats(c.body, "banana-arachidi")
      why = for dish <- dishes(c, other, :new), do: dish.why
      refute Enum.any?(why, &(&1 =~ "Yogurt al limone"))
    end
  end

  describe "what a person already likes" do
    defp votes(c, id, vote), do: put_in(c.empty, ["recipe_ratings", id], vote)
    defp ids(dishes), do: for(d <- dishes, do: d.recipe["id"])

    test "a voted dish never served is itself, and not a variant or a surprise", c do
      # Its foods are in no menu and not at home.
      for {id, slot} <- [{"mousse", "snack"}, {"budino-chia", "breakfast"}, {"piadina", "lunch"}],
          recipe = c.recipes[id],
          vote <- [4, 5] do
        body = c |> votes(id, vote) |> Tools.put("frullatore", true)
        slot = if slot in recipe["slots"], do: slot, else: hd(recipe["slots"])
        habits = Habits.build(body, c.recipes, c.foods, slot, @today)
        [liked] = habits.liked
        traits = Habits.traits(recipe, recipe["items"], c.foods, slot)
        assert Habits.compare(traits, liked.traits, habits.seen).steps == 0

        for intent <- [:new, :surprise],
            {:ok, %{dishes: dishes}} <- [find(c, body, intent, slot: slot, home: false)],
            do: refute(id in ids(dishes))

        # Its foods are known, and still in no menu.
        assert habits.menus == MapSet.new()
        refute Enum.empty?(habits.seen)
      end
    end

    test "one breakfast is enough to discover another", c do
      for id <- ["off", "porridge-pera", "mini-cake"], recipe = c.recipes[id] do
        assert dishes(c, votes(c, recipe["id"], 5), :new, slot: "breakfast") != []
      end

      for {id, %{"slots" => ["breakfast"]}} <- Enum.take(Enum.sort(c.recipes), 12) do
        assert [_ | _] = dishes(c, votes(c, id, 5), :new, slot: "breakfast"), id
      end
    end

    test "what is only at home or voted was not in a menu", c do
      body = %{c.empty | "stock" => %{"tg-alpro-soia-fermentata-bianca" => 500}}
      for dish <- dishes(c, body, :safe), do: refute(dish.why =~ "Già nei tuoi menù")
    end

    # Many searches, on a machine that runs other tests too.
    @tag timeout: 180_000
    test "every reason is a fact, in words that agree with any food", c do
      # Keep the whole catalogue for one history. The other scenarios test
      # the wording, with reviewed staples and the products in their recipes.
      known = Map.merge(c.recipes, c.liked["recipes"])
      used = for {_, recipe} <- known, {id, _} <- recipe["items"], into: MapSet.new(), do: id

      foods =
        Map.reject(c.foods, fn {id, food} ->
          food["archive"] == true and food["discovered"] == true and id not in used
        end)

      kitchens = [
        {c.empty, %{c | foods: foods}},
        {c.liked, c},
        {votes(c, "mousse", 4), %{c | foods: foods}}
      ]

      for {body, c} <- kitchens, slot <- Kitchen.slots() do
        habits = Habits.build(body, c.recipes, c.foods, slot, @today)

        dishes =
          for intent <- Discover.intents(),
              {:ok, %{dishes: dishes}} <- [find(c, body, intent, slot: slot, reuse: false)],
              dish <- dishes,
              do: dish

        assert dishes != [], slot

        for %{why: why} = dish <- dishes do
          refute why =~ ~r/c’è|preparat|questo è|la base è| in un[ao]? (?!minuto)|  /, why
          assert why =~ ~r/\A\p{Lu}.*\.\z/u, why
          traits = Habits.traits(dish.recipe, items(dish), c.foods, slot)
          mine = MapSet.put(traits.beside, traits.core)

          for [_, food] <- Regex.scan(~r/(?:invece di|, senza) ([^.]+)\./u, why),
              do: refute(food in mine, "#{dish.recipe["name"]}: #{why}")

          for [_, food] <- Regex.scan(~r/anche qui ritrovi ([^.,]+)[.,]/u, why),
              do: assert(food in mine, "#{dish.recipe["name"]}: #{why}")

          for [_, food] <- Regex.scan(~r/Già nei tuoi menù degli ultimi mesi: ([^.]+)\./u, why),
              do: assert(food in habits.menus, why)
        end
      end
    end

    test "a pancake is not a porridge, and scrambled tofu is nothing to spread", c do
      form = &Habits.traits(%{"id" => "x", "name" => &1}, &2, c.foods, "breakfast").form
      oats = %{"avena" => 50, "banana" => 100}
      assert form.("Pancake di avena", oats) != form.("Porridge con banana", oats)
      bread = %{"pane" => 80, "tofu" => 100}
      assert form.("Tofu strapazzato con pane", bread) != form.("Pane con hummus", bread)
    end
  end

  describe "the tools that are missing" do
    test "only those that open a dish are the reason", c do
      stock = %{"silken" => 400, "cacao" => 100, "sciroppo" => 250}
      body = Map.put(c.liked, "stock", stock)

      none =
        Enum.reduce(~w(frullatore forno friggitrice microonde), body, &Tools.put(&2, &1, false))

      assert find(c, none, :new, home: true) == {:none, {:tools, ["frullatore"]}}
      # An oven would not help who has nothing to bake.
      other = c.liked |> Tools.put("forno", false)
      assert find(c, other, :new, home: true) == {:none, :home}
    end
  end

  describe "the rest of the pack" do
    defp kitchen(c, body, stock \\ %{}),
      do: %{body: body, foods: c.foods, recipes: c.recipes, today: @today, stock: stock}

    defp books(body, key, qty) do
      put_in(body, ["weeks", @week, "meals", key], %{"id" => "p", "items" => %{"silken" => qty}})
    end

    test "what other meals count on is not free", c do
      # The pack holds 400 grams.
      left = &Leftovers.left(kitchen(c, &1), @friday, "snack", %{"silken" => 170, "cacao" => 8})
      assert [%{id: "silken", left: 230, free: 230, storage: :unknown}] = left.(c.body)
      assert [%{left: 230, free: 50}] = left.(books(c.body, "5-lunch", 180))
      assert [%{free: 0}] = left.(books(c.body, "5-lunch", 230))
    end

    test "a pack of 300 with 170 and 50 taken has nothing for a dish of 130", c do
      foods = put_in(c.foods, ["silken", "pack"], 300)

      foods =
        if c.foods["silken"]["piece"], do: put_in(foods, ["silken", "piece"], 300), else: foods

      kitchen = %{kitchen(c, books(c.body, "5-lunch", 50)) | foods: foods}
      left = Leftovers.left(kitchen, @friday, "snack", %{"silken" => 170})
      assert [%{free: 80}] = left

      dish = %{
        recipe: %{"id" => "x", "name" => "x"},
        items: %{"silken" => 170},
        leftovers: left,
        unknown_tools: []
      }

      reuse = Leftovers.reuse(Map.put(kitchen, :home, false), @friday, "snack", [dish])
      if use = reuse["x"], do: assert(use.qty <= 80)
    end

    test "a doubled dinner is counted twice and only once", c do
      {:ok, twice} = Kitchen.double(c.body, @friday, "dinner", c.recipes, true)
      items = %{"silken" => 130}
      assert [%{left: 270}] = Leftovers.left(kitchen(c, c.body), @friday, "dinner", items)

      assert [%{left: 140, free: 140}] =
               Leftovers.left(kitchen(c, twice), @friday, "dinner", items)
    end

    test "a doubled dinner with a food of a shop left out opens the only pack there is", c do
      {:ok, twice} = Kitchen.double(c.body, @friday, "dinner", c.recipes, true)
      stores = %{"preferred" => ["Lidl"], "strict" => true}
      body = Map.merge(twice, %{"stores" => stores, "stock" => %{"silken" => 400}})
      items = %{"silken" => 170}
      dish = %{meal: %{"items" => items}, recipe: %{"id" => "x", "name" => "x", "items" => items}}
      catalog = Map.put(Map.take(c, [:foods, :recipes]), :today, @today)

      assert %{missing: [], leftovers: [%{left: 60, free: 60}]} =
               Discover.about(body, {@friday, "dinner"}, dish, catalog)
    end

    # The dish that leaves the tofu, with what else it takes.
    defp first(kitchen, slot, items) do
      %{
        recipe: %{"id" => "x", "name" => "x"},
        items: items,
        leftovers: Leftovers.left(kitchen, @friday, slot, items),
        unknown_tools: []
      }
    end

    defp reuse(kitchen, slot, items) do
      kitchen = Map.put(kitchen, :home, false)
      Leftovers.reuse(kitchen, @friday, slot, [first(kitchen, slot, items)])["x"]
    end

    test "what the first dish takes is missing for the second", c do
      body = Tools.put(c.liked, "frullatore", true)
      items = %{"silken" => 170, "cacao" => 8}
      # A food that opens no other pack: the second dish stays the same.
      lasting = fn use ->
        Enum.find(items(use), fn {id, _} ->
          id != "olio" and not Dispensa.Bands.info(c.foods[id]).perishable
        end)
      end

      use = reuse(kitchen(c, body), "snack", items)
      {food, qty} = lasting.(use)
      # Bought for the first dish, that food is still to buy for the second.
      both = reuse(kitchen(c, body), "snack", Map.put(items, food, qty))
      assert both.recipe["id"] == use.recipe["id"]
      assert food in both.missing

      # Both portions of a doubled dinner are gone.
      {:ok, twice} = Kitchen.double(body, @friday, "dinner", c.recipes, true)
      {food, qty} = lasting.(reuse(kitchen(c, twice), "dinner", %{"silken" => 130}))
      stock = %{food => 2.5 * qty}
      items = %{"silken" => 130, food => qty}
      once = reuse(kitchen(c, Map.put(body, "stock", stock), stock), "dinner", items)
      twice = reuse(kitchen(c, Map.put(twice, "stock", stock), stock), "dinner", items)
      if once && is_map_key(items(once), food), do: refute(food in once.missing)
      assert is_map_key(items(twice), food)
      assert food in twice.missing
    end

    test "a food of a shop left out must be enough for both dishes", c do
      body = Tools.put(c.liked, "frullatore", true)
      items = %{"silken" => 170, "cacao" => 8}
      use = reuse(kitchen(c, body), "snack", items)

      {food, qty} =
        Enum.find(items(use), fn {id, _} ->
          id != "olio" and not Dispensa.Bands.info(c.foods[id]).perishable
        end)

      # Keep the existing plan, both dishes and the base staples. The other
      # products cannot be bought or used from stock in this scenario.
      known = Map.merge(c.recipes, body["recipes"])

      planned =
        for {_, meal} <- Kitchen.meals(body, @week), {id, _} <- Kitchen.items(meal, known), do: id

      ids = MapSet.new(planned ++ Map.keys(items) ++ Map.keys(items(use)))

      foods =
        c.foods
        |> Map.filter(fn {id, food} ->
          (food["store"] == "Base" and food["archive"] != true) or id in ids
        end)
        |> Map.new(fn
          {id, %{"store" => "Base"} = food} -> {id, food}
          {id, food} -> {id, Map.merge(food, %{"store" => "Lidl", "also_at" => %{}})}
        end)

      stores = %{"preferred" => ["Coop"], "strict" => true}
      first = Map.put(items, food, qty)
      plenty = first |> Map.merge(items(use), fn _, a, b -> a + b end) |> Map.new(&double/1)
      # One pack of tofu, as before.
      plenty = Map.put(plenty, "silken", 400)

      again = fn stock ->
        body = Map.merge(body, %{"stock" => stock, "stores" => stores})
        reuse(kitchen(%{c | foods: foods}, body, stock), "snack", first)
      end

      both = again.(plenty)
      assert is_map_key(items(both), food)
      assert both.missing == []
      # Enough for one dish only: the second cannot count on it.
      alone = again.(Map.put(plenty, food, qty))
      refute alone && is_map_key(items(alone), food)
    end

    defp double({id, qty}), do: {id, 2 * qty}

    test "the dinner of the day is over for a snack after dinner", c do
      body = Tools.put(c.liked, "frullatore", true)
      items = %{"silken" => 170, "cacao" => 8}

      kept =
        for key <- ~w(5-lunch 5-dinner 6-lunch 6-dinner), reduce: body do
          body -> put_in(body, ["weeks", @week, "meals", key, "pin"], true)
        end

      assert %{date: @friday, slot: "dinner"} = reuse(kitchen(c, kept), "snack", items)
      {:ok, late} = Kitchen.after_dinner(kept, @week, "4-snack", true, @today)
      assert reuse(kitchen(c, late), "snack", items) == nil
      # Also while there is no dish there.
      {gone, late} = pop_in(late, ["weeks", @week, "meals", "4-snack"])
      assert gone["after_dinner"]
      late = put_in(late, ["weeks", @week, "late"], ["4-snack"])
      assert reuse(kitchen(c, late), "snack", items) == nil
    end

    test "the second dish is a real one of the next two days, and nothing is written", c do
      body = Tools.put(c.liked, "frullatore", true)
      %{reuse: use, leftovers: [%{free: free}]} = cream(dishes(c, body, :new))
      assert use.id == "silken"
      assert use.qty <= free
      assert use.slot in ~w(lunch dinner)
      assert Date.diff(use.date, @friday) in 0..2
      assert use.storage == :unknown
      assert items(use)["silken"] == use.qty
      assert Kitchen.available?(body, use.recipe, c.foods)

      # The meals that are kept or logged are not touched.
      kept =
        for key <- ~w(4-dinner 5-lunch 5-dinner 6-lunch 6-dinner), reduce: body do
          body -> put_in(body, ["weeks", @week, "meals", key, "pin"], true)
        end

      assert %{reuse: nil, leftovers: [%{id: "silken"}]} = cream(dishes(c, kept, :new))
    end
  end

  describe "choose/5" do
    setup c do
      %{cream: cream(dishes(c, c.liked, :new)), ready: Tools.put(c.liked, "frullatore", true)}
    end

    test "writes the portion that was shown", c do
      assert {:ok, body} = choose(c, c.ready, c.cream, after_dinner: true)
      meal = Kitchen.meals(body, @week)["4-snack"]
      assert meal["pin"] and Kitchen.after_dinner?(meal)
      assert Kitchen.items(meal, body["recipes"]) == items(c.cream)
      assert body["recipes"][c.cream.recipe["id"]]["chill"]
      assert {:ok, _} = Kitchen.after_dinner(body, @week, "4-snack", false, @today)
    end

    test "checks everything again", c do
      assert choose(c, c.ready, c.cream, [], %{version: 8}) == {:error, :changed}
      assert choose(c, c.liked, c.cream) == {:error, {:ask, ["frullatore"]}}
      no = Tools.put(c.liked, "frullatore", false)
      assert choose(c, no, c.cream) == {:error, {:tools, ["frullatore"]}}
      assert choose(c, c.ready, c.cream, home: true) == {:error, :shopping}
      assert choose(c, put_in(c.ready, ["ratings", "silken"], 1), c.cream) == {:error, :refused}
      never = put_in(c.ready, ["recipe_ratings", c.cream.recipe["id"]], 1)
      assert choose(c, never, c.cream) == {:error, :never}
      lidl = %{c.ready | "stores" => %{"preferred" => ["Lidl"], "strict" => true}}
      assert {:error, reason} = choose(c, lidl, c.cream)
      assert reason in [:refused, :shopping]
      done = put_in(c.ready, ["weeks", @week, "meals", "4-snack", "done"], true)
      assert choose(c, done, c.cream) == {:error, :logged}
      assert choose(c, c.ready, c.cream, date: ~D[2027-01-12]) == {:error, :past}
    end
  end
end
