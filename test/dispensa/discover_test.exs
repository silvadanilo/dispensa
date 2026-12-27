defmodule Dispensa.DiscoverTest do
  @moduledoc "Made-up kitchens and the real catalogue."
  use ExUnit.Case, async: true

  import Dispensa.DiscoverFixtures
  alias Dispensa.{Discover, Habits, Kitchen, Leftovers, Planner, Tools}

  # A Wednesday. The snack has five minutes, so a cream is always longer.
  @today ~D[2027-01-13]
  @week "2027-01-11"
  @friday ~D[2027-01-15]

  setup_all do
    c = context()
    {:ok, %{dishes: new_dishes} = new_result} = find(c, c.liked, :new)
    ready = Tools.put(c.liked, "frullatore", true)

    # Keep one real search with the default eager reuse, as well as the lazy path.
    {:ok, %{dishes: ready_dishes}} =
      Discover.find(ready, @friday, "snack", c.foods, c.recipes, @today, :new)

    first_reuse = reuse(kitchen(c, ready), "snack", %{"silken" => 170, "cacao" => 8})

    Map.merge(c, %{
      new_result: new_result,
      new_dishes: new_dishes,
      cream: cream(new_dishes),
      ready: ready,
      ready_dishes: ready_dishes,
      first_reuse: first_reuse
    })
  end

  defp cream(dishes), do: Enum.find(dishes, &(&1.recipe["template"] == "crema-cacao"))

  defp choose(c, body, dish, options \\ [], doc \\ %{}) do
    doc = Map.merge(%{version: 7, body: body}, doc)
    shown = Map.put(dish, :version, 7)
    c = Map.put(c, :today, @today)
    Discover.choose(doc, shown, {options[:date] || @friday, "snack"}, c, options)
  end

  describe "find/8" do
    test "from yogurt with cocoa to the cream of silken tofu, never bought", c do
      dishes = c.new_dishes
      cream = c.cream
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

    test "swapping the fruit does not fill the list with the same snack", c do
      variations =
        for d <- c.new_dishes,
            template = d.recipe["template"],
            traits = Habits.traits(d.recipe, items(d), c.foods, "snack"),
            :fruit in traits.marks,
            do: {template, traits.core, traits.form, traits.marks}

      assert variations != []
      assert variations == Enum.uniq(variations)
      assert [first] = dishes(c, c.liked, :new, count: 1)
      assert first.fits_time?
      assert first == hd(c.new_dishes)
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

      assert c.new_result.history == true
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
      assert Enum.any?(c.new_dishes, &is_map_key(items(&1), "silken"))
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
      now = cream(c.ready_dishes)
      assert Map.delete(now, :reuse) == later
      use = Discover.reuse(body, {@friday, "snack"}, later, catalog)
      assert use.qty <= hd(later.leftovers).free

      # A dish of another list says the same of itself, without a reason.
      about = Discover.about(body, {@friday, "snack"}, later, catalog)
      assert about == %{later | why: nil}
    end

    test "what was seen can be skipped, and a search writes nothing", c do
      [first | _] = c.new_dishes
      again = dishes(c, c.liked, :new, skip: [first.recipe["id"]])
      refute first.recipe["id"] in Enum.map(again, & &1.recipe["id"])
    end

    test "two kitchens do not see each other", c do
      other = eats(c.body, "banana-arachidi")
      why = for dish <- dishes(c, other, :new), do: dish.why
      refute Enum.any?(why, &(&1 =~ "Yogurt al limone"))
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

      use = c.first_reuse
      {food, qty} = lasting.(use)
      # Bought for the first dish, that food is still to buy for the second.
      both = reuse(kitchen(c, body), "snack", Map.put(items, food, qty))
      assert both.recipe["id"] == use.recipe["id"]
      assert food in both.missing

      # Both portions of a doubled dinner are gone.
      {:ok, twice} = Kitchen.double(body, @friday, "dinner", c.recipes, true)
      preview = reuse(kitchen(c, twice), "dinner", %{"silken" => 130})
      {food, qty} = lasting.(preview)

      # Isolate the ingredients of the chosen recipe so an equally valid
      # alternative product cannot hide the shortage being tested.
      allowed = Map.keys(items(preview))

      foods =
        Map.new(c.foods, fn {id, card} ->
          {id, if(id in allowed, do: card, else: Map.put(card, "manual_only", true))}
        end)

      c = %{c | foods: foods}
      stock = %{food => 2.5 * qty}
      items = %{"silken" => 130, food => qty}
      once = reuse(kitchen(c, Map.put(body, "stock", stock), stock), "dinner", items)
      twice = reuse(kitchen(c, Map.put(twice, "stock", stock), stock), "dinner", items)
      assert is_map_key(items(once), food)
      refute food in once.missing
      assert is_map_key(items(twice), food)
      assert food in twice.missing
    end

    test "a food of a shop left out must be enough for both dishes", c do
      body = Tools.put(c.liked, "frullatore", true)
      items = %{"silken" => 170, "cacao" => 8}
      use = c.first_reuse

      {food, qty} =
        Enum.find(items(use), fn {id, _} ->
          id != "olio" and not Dispensa.Bands.info(c.foods[id]).perishable
        end)

      # Compare the same replacement twice. Another slot could free a
      # different quantity of the selected food from the existing menu.
      target = Kitchen.key({Date.day_of_week(use.date) - 1, use.slot})

      body =
        for key <- ~w(4-dinner 5-lunch 5-dinner 6-lunch 6-dinner), key != target, reduce: body do
          body -> put_in(body, ["weeks", @week, "meals", key, "pin"], true)
        end

      # Past meals no longer reserve stock. Counting them here could fund
      # both dishes even in the one-serving scenario below.
      planned = Kitchen.reserved(body, c.recipes, @today, [])

      ids = MapSet.new(Map.keys(planned) ++ Map.keys(items) ++ Map.keys(items(use)))
      role = Dispensa.Bands.info(c.foods[food]).role

      foods =
        c.foods
        |> Map.filter(fn {id, food} ->
          # No staple of the same kind can take the place of that food.
          (food["store"] == "Base" and food["archive"] != true and
             Dispensa.Bands.info(food).role != role) or id in ids
        end)
        |> Map.new(fn
          # The selected ingredient must be stock-only even if it was a staple.
          {id, %{"store" => "Base"} = card} when id != food -> {id, card}
          {id, card} -> {id, Map.merge(card, %{"store" => "Lidl", "also_at" => %{}})}
        end)

      stores = %{"preferred" => ["Coop"], "strict" => true}
      assert Dispensa.Stores.stock_only?(foods[food], stores)
      first = Map.put(items, food, qty)
      plenty = first |> Map.merge(items(use), fn _, a, b -> a + b end) |> Map.new(&double/1)
      # What the other meals of the week already count on stays theirs.
      plenty = Map.new(plenty, fn {id, q} -> {id, q + Map.get(planned, id, 0)} end)
      # One pack of tofu, as before.
      plenty = Map.put(plenty, "silken", 400)
      reserved = Kitchen.reserved(body, c.recipes, @today, [{@friday, "snack"}])
      plenty = Map.merge(plenty, Map.take(reserved, Map.keys(plenty)), fn _, a, b -> a + b end)

      again = fn stock ->
        body = Map.merge(body, %{"stock" => stock, "stores" => stores})
        reuse(kitchen(%{c | foods: foods}, body, stock), "snack", first)
      end

      both = again.(plenty)
      assert {both.date, both.slot} == {use.date, use.slot}
      assert is_map_key(items(both), food)
      assert both.missing == []
      # Enough for one dish only: the second cannot count on it.
      # Replacing a meal also frees its ingredients. Give the first dish
      # exactly its dose plus what the other upcoming meals still reserve.
      reserved =
        Kitchen.reserved(body, c.recipes, @today, [{@friday, "snack"}, {both.date, both.slot}])

      alone = again.(Map.put(plenty, food, Map.get(reserved, food, 0) + qty))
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
      %{reuse: use, leftovers: [%{free: free}]} = cream(c.ready_dishes)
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

      assert %{reuse: nil, leftovers: [%{id: "silken"}]} =
               cream(dishes(c, kept, :new, reuse: true))
    end
  end

  describe "choose/5" do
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
