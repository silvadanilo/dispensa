defmodule Dispensa.KitchenTest do
  use ExUnit.Case, async: true, group: :owner_ai

  alias Dispensa.{Dishes, Extras, Kitchen, Repo}
  alias Ecto.Adapters.SQL.Sandbox

  @week "2026-12-14"
  @label %{"kcal" => 240, "protein" => 13, "carbs" => 29, "fat" => 8, "store" => "Shop"}
  @foods %{
    "beans" => Map.merge(@label, %{"name" => "Beans", "pack" => 200}),
    "rice" => Map.put(@label, "name", "Rice")
  }
  @bowl %{
    "id" => "bowl",
    "slots" => ["lunch"],
    "mode" => "express",
    "total" => 15,
    "items" => %{"beans" => 200, "rice" => 110}
  }
  @recipes %{"bowl" => @bowl}
  @meal %{"id" => "bowl"}

  @tag :tmp_dir
  test "the release reads the same cards including the menu forms", %{tmp_dir: dir} do
    foods = Kitchen.catalog("catalog")
    assert :ok = Dispensa.Catalog.write!(dir, foods)
    assert Dispensa.Catalog.load(dir) === foods
  end

  test "catalogue indexes persist only the derived data and reuse it across lookups" do
    key = {__MODULE__, make_ref()}
    on_exit(fn -> :persistent_term.erase(key) end)
    foods = Kitchen.catalog("catalog")
    count = map_size(foods)

    assert {^foods, ^count} = Kitchen.catalog_index(key, &map_size/1)
    assert :persistent_term.get(key) == count
    assert {^foods, ^count} = Kitchen.catalog_index(key, fn _ -> flunk("rebuilt index") end)
  end

  defp with_meals(meals) do
    put_in(Kitchen.initial(), ["weeks", @week], %{"meals" => meals, "seed" => 1, "modes" => %{}})
  end

  test "filling a saved week restores only missing meals from today, using the routine and exceptions" do
    quick = %{@bowl | "id" => "quick", "slots" => ["breakfast"], "total" => 5}
    slow = %{@bowl | "id" => "slow", "slots" => ["breakfast"], "total" => 45}
    recipes = Map.merge(@recipes, %{"quick" => quick, "slow" => slow})

    saved = %{
      "4-lunch" => Map.merge(@meal, %{"done" => true, "used" => %{"rice" => 50}}),
      "5-lunch" => Map.put(@meal, "items", %{"beans" => 170, "rice" => 100}),
      "6-lunch" => Map.put(@meal, "pin", true)
    }

    body =
      with_meals(saved)
      |> Map.put("weekly_modes", %{"5-breakfast" => "5", "6-breakfast" => "5"})
      |> put_in(["weeks", @week, "modes", "6-breakfast"], "free")
      |> put_in(["recipe_ratings", "slow"], 5)
      |> put_in(["stock", "rice"], 100)

    next = Kitchen.fill_missing(body, @week, @foods, recipes, ~D[2026-12-19])

    assert Kitchen.meals(next, @week) ==
             Map.merge(saved, %{
               "5-breakfast" => %{"id" => "quick"},
               "6-breakfast" => %{"id" => "slow"}
             })

    assert next["stock"] == body["stock"]
    assert Kitchen.meal_modes(next, @week) == Kitchen.meal_modes(body, @week)
    assert Kitchen.fill_missing(next, @week, @foods, recipes, ~D[2026-12-19]) == next
  end

  test "filling a week respects one-star exclusions and recovers after the vote is removed" do
    for {field, id} <- [{"ratings", "beans"}, {"recipe_ratings", "bowl"}] do
      excluded = Kitchen.rating(with_meals(%{"0-lunch" => @meal}), field, id, 1, @recipes)
      assert Kitchen.meals(excluded, @week) == %{}
      assert Kitchen.fill_missing(excluded, @week, @foods, @recipes, ~D[2026-12-14]) == excluded

      allowed = Kitchen.rating(excluded, field, id, 0, @recipes)
      next = Kitchen.fill_missing(allowed, @week, @foods, @recipes, ~D[2026-12-13])
      assert Kitchen.meals(next, @week) == Map.new(0..6, &{"#{&1}-lunch", @meal})
    end
  end

  test "a past or complete week is left untouched, including its seed" do
    past = with_meals(%{})
    assert Kitchen.fill_missing(past, @week, @foods, @recipes, ~D[2026-12-21]) == past

    meals =
      for day <- 0..6, slot <- Kitchen.slots(), into: %{}, do: {Kitchen.key({day, slot}), @meal}

    full = with_meals(meals)
    assert Kitchen.fill_missing(full, @week, @foods, @recipes, ~D[2026-12-14]) == full
  end

  test "meal times expand all seven days from the profile and include previous overrides" do
    body = put_in(Kitchen.initial(), ["targets", "mode"], "15")
    defaults = Kitchen.meal_modes(body, @week)
    assert map_size(defaults) == 28
    assert Enum.all?(defaults, fn {_, mode} -> mode == "15" end)

    body = put_in(body, ["weeks", @week], %{"modes" => %{"5-dinner" => "free"}})
    assert Kitchen.meal_modes(body, @week) == Map.put(defaults, {5, "dinner"}, "free")
  end

  test "a batch of meal times changes only affected dishes, including different times on one day" do
    portion = Map.put(@meal, "items", %{"beans" => 180, "rice" => 90})

    old = %{
      "0-lunch" => @meal,
      "0-dinner" => @meal,
      "1-lunch" => portion,
      "2-lunch" => Map.put(portion, "pin", true),
      "3-dinner" => Map.merge(@meal, %{"done" => true, "used" => %{"rice" => 50}})
    }

    body = with_meals(old) |> put_in(["targets", "mode"], "15")
    body = put_in(body, ["weeks", @week, "modes", "1-snack"], "free")
    body = put_in(body, ["stock", "rice"], 100)
    quick = %{@bowl | "id" => "quick", "total" => 5}
    slow = %{@bowl | "id" => "slow", "total" => 45, "slots" => ["dinner"]}
    recipes = Map.merge(@recipes, %{"quick" => quick, "slow" => slow})

    changes = %{
      {0, "lunch"} => "5",
      {0, "dinner"} => "free",
      {1, "lunch"} => "15",
      {2, "lunch"} => "5",
      {3, "dinner"} => "free",
      {5, "lunch"} => "5"
    }

    assert {:ok, next} =
             Kitchen.generate(body, @week, @foods, recipes, {:meals, changes}, ~D[2026-12-14])

    assert Kitchen.meals(next, @week) ==
             Map.merge(old, %{
               "0-lunch" => %{"id" => "quick"},
               # With more time the dish already chosen is still good.
               "0-dinner" => @meal,
               "5-lunch" => %{"id" => "quick"}
             })

    assert next["weeks"][@week]["modes"] == %{
             "0-lunch" => "5",
             "0-dinner" => "free",
             "1-snack" => "free",
             "5-lunch" => "5"
           }

    assert next["stock"] == body["stock"]
    assert next["targets"] == body["targets"]
    assert {:ok, ^next} = Kitchen.generate(next, @week, @foods, recipes, {:meals, changes})
    assert {:ok, regenerated} = Kitchen.generate(next, @week, @foods, recipes)
    assert Kitchen.meal_modes(regenerated, @week) == Kitchen.meal_modes(next, @week)
    assert Kitchen.meals(regenerated, @week)["0-lunch"] == %{"id" => "quick"}
    assert Kitchen.meals(regenerated, @week)["0-dinner"]["id"] in ~w(bowl slow)
  end

  test "a single unavailable replacement prevents a partial batch of time changes" do
    body = with_meals(%{"0-lunch" => @meal, "6-lunch" => @meal})
    changes = %{{0, "lunch"} => "15", {6, "lunch"} => "5"}

    assert {:error, {:unavailable, {6, "lunch"}}} =
             Kitchen.generate(body, @week, @foods, @recipes, {:meals, changes})
  end

  test "an unrelated edit preserves a historic portion even if the food left the catalog" do
    archived = %{"id" => "former", "items" => %{"former-food" => 100}, "done" => true}
    body = with_meals(%{"0-breakfast" => archived})
    changes = %{{0, "lunch"} => "15"}

    assert {:ok, next} = Kitchen.generate(body, @week, @foods, @recipes, {:meals, changes})
    assert Kitchen.meals(next, @week) == %{"0-breakfast" => archived, "0-lunch" => @meal}
  end

  test "changing a day preserves other portions, empty slots, locks and the profile default" do
    portion = Map.put(@meal, "items", %{"beans" => 180, "rice" => 90})
    pinned = Map.put(portion, "pin", true)
    logged = Map.merge(portion, %{"done" => true, "used" => %{"rice" => 90}})
    previous = %{"0-lunch" => portion, "3-lunch" => pinned, "3-dinner" => logged}
    body = with_meals(previous) |> put_in(["targets", "mode"], "free")
    body = put_in(body, ["weeks", @week, "modes", "1-snack"], "5")

    assert {:ok, next} =
             Kitchen.generate(
               body,
               @week,
               @foods,
               @recipes,
               {:days, %{2 => "15", 3 => "5"}}
             )

    assert Kitchen.meals(next, @week) == Map.put(previous, "2-lunch", @meal)

    for {day, time} <- %{0 => "free", 2 => "15", 3 => "5", 4 => "free"},
        slot <- Kitchen.slots() do
      assert Kitchen.meal_mode(next, @week, {day, slot}) == time
    end

    assert Kitchen.meal_mode(next, @week, {1, "snack"}) == "5"
    assert next["targets"] == body["targets"]
    assert next["stock"] == body["stock"]
  end

  test "a day without a suitable alternative cannot silently lose an existing meal" do
    body = with_meals(%{"5-lunch" => @meal})

    assert {:error, {:unavailable, {5, "lunch"}}} =
             Kitchen.generate(
               body,
               @week,
               @foods,
               @recipes,
               {:days, %{0 => "15", 5 => "5"}}
             )
  end

  test "a second tab cannot overwrite a committed diary and stock change" do
    :ok = Sandbox.checkout(Repo)
    initial = with_meals(%{"0-lunch" => @meal}) |> Map.put("stock", %{"beans" => 250})
    {:ok, first} = Kitchen.save(Kitchen.load(:home), initial)
    second = Kitchen.load(:home)

    logged = Kitchen.toggle_done(first.body, @week, "0-lunch", @recipes)
    assert {:ok, saved} = Kitchen.save(first, logged)
    assert saved.version == first.version + 1
    assert :stale = Kitchen.save(second, put_in(second.body, ["stock", "beans"], 800))
    assert Kitchen.load(:home).body == logged
  end

  test "regeneration preserves distinct portions without offering snapshots as recipes" do
    pinned = Map.merge(@meal, %{"pin" => true, "items" => %{"beans" => 180, "rice" => 130}})

    eaten =
      Map.merge(@meal, %{
        "done" => true,
        "items" => %{"beans" => 220, "rice" => 90},
        "used" => %{}
      })

    body = with_meals(%{"0-lunch" => pinned, "1-lunch" => eaten})

    assert {:ok, next} = Kitchen.generate(body, @week, @foods, @recipes)
    meals = Kitchen.meals(next, @week)
    assert meals["0-lunch"] == pinned
    assert meals["1-lunch"] == eaten
    assert map_size(meals) == 7
    assert Enum.all?(meals, fn {_, meal} -> meal["id"] == "bowl" end)
    assert Kitchen.sum(meals, @recipes) == %{"beans" => 1400, "rice" => 770}

    assert {:error, _} =
             Kitchen.generate(next, @week, @foods, @recipes, {:swap, {2, "lunch"}, "free", false})
  end

  test "a logged meal and a second portion already eaten are never rewritten" do
    monday = ~D[2026-12-14]
    wednesday = Date.add(monday, 2)
    other = Map.put(@meal, "items", %{"beans" => 90, "rice" => 200})
    eaten = Map.merge(@meal, %{"done" => true, "used" => %{"beans" => 100}})
    body = with_meals(%{"0-dinner" => @meal, "1-lunch" => @meal, "2-lunch" => eaten})

    assert Kitchen.put_meal(body, wednesday, "lunch", other, @recipes) == body

    for items <- [other["items"], %{"rice" => 100}],
        do: assert(Dishes.put(body, wednesday, "lunch", items, @foods, @recipes) == body)

    {:ok, doubled} = Kitchen.double(body, monday, "dinner", @recipes, true)
    both = Kitchen.put_meal(doubled, monday, "dinner", other, @recipes)
    assert Kitchen.meals(both, @week)["1-lunch"]["items"] == other["items"]

    logged = Kitchen.toggle_done(doubled, @week, "1-lunch", @recipes)
    changed = Kitchen.put_meal(logged, monday, "dinner", other, @recipes)
    assert Kitchen.meals(changed, @week)["0-dinner"] == other
    assert Kitchen.meals(changed, @week)["1-lunch"] == Kitchen.meals(logged, @week)["1-lunch"]
  end

  test "a second portion follows its dinner, and goes when nobody cooks it" do
    monday = ~D[2026-12-14]
    lunch = Map.put(@meal, "items", %{"beans" => 50})
    body = with_meals(%{"0-dinner" => @meal, "1-lunch" => lunch})
    {:ok, doubled} = Kitchen.double(body, monday, "dinner", @recipes, true)
    follow = &Kitchen.follow_doubles(&1, @recipes, monday)
    meals = &Kitchen.meals(&1, @week)
    assert follow.(doubled) == doubled

    # Out for dinner, or a pizza in its place: the lunch gets its dish back.
    out = update_in(doubled, ["weeks", @week, "meals"], &Map.delete(&1, "0-dinner"))
    pizza = Extras.add(doubled, monday, [%{"name" => "Pizza", "kcal" => 900}], "dinner")
    for body <- [out, pizza], do: assert(meals.(follow.(body))["1-lunch"] == lunch)

    # Another dish for dinner is another dish for lunch.
    other = %{"id" => "stew", "items" => %{"rice" => 90}}
    changed = put_in(doubled, ["weeks", @week, "meals", "0-dinner"], other)
    assert %{"id" => "stew", "ready" => _} = second = meals.(follow.(changed))["1-lunch"]
    assert second["items"] == other["items"]

    # A plan that cooks twice leaves nothing behind: the lunch is composed again.
    planned = put_in(out, ["weeks", @week, "meals", "1-lunch"], Map.delete(second, "was"))
    refute is_map_key(meals.(follow.(planned)), "1-lunch")

    # What was eaten, or belongs to a day gone by, stays as it was.
    eaten = put_in(out, ["weeks", @week, "meals", "1-lunch", "done"], true)
    assert follow.(eaten) == eaten
    assert Kitchen.follow_doubles(out, @recipes, Date.add(monday, 2)) == out
  end

  test "a week done again keeps a second portion only with the meal it is cooked with" do
    monday = ~D[2026-12-14]
    body = with_meals(%{"0-dinner" => @meal, "1-lunch" => @meal})
    {:ok, doubled} = Kitchen.double(body, monday, "dinner", @recipes, true)
    keys = &(&1 |> Kitchen.meals(@week) |> Map.keys())

    assert keys.(Kitchen.restart(doubled, monday)) == []
    assert keys.(Kitchen.restart(doubled, monday, "2026-12-21")) == ["0-dinner", "1-lunch"]

    for change <- [%{"pin" => true}, %{"done" => true}] do
      path = ["weeks", @week, "meals", "0-dinner"]
      kept = update_in(doubled, path, &Map.merge(&1, change))
      assert keys.(Kitchen.restart(kept, monday)) == ["0-dinner", "1-lunch"]
    end
  end

  test "undo restores only the amounts deducted, retaining later purchases" do
    meal = Map.put(@meal, "items", %{"beans" => 250, "rice" => 80})
    body = with_meals(%{"2-lunch" => meal}) |> Map.put("stock", %{"beans" => 20, "rice" => 90})
    logged = Kitchen.toggle_done(body, @week, "2-lunch", @recipes)
    assert logged["stock"] == %{"beans" => 0, "rice" => 10}
    assert Kitchen.meals(logged, @week)["2-lunch"]["used"] == %{"beans" => 20, "rice" => 80}

    after_shop = put_in(logged, ["stock", "beans"], 200)
    undone = Kitchen.toggle_done(after_shop, @week, "2-lunch", @recipes)
    assert undone["stock"] == %{"beans" => 220, "rice" => 90}
    assert Kitchen.meals(undone, @week)["2-lunch"] == meal
  end

  test "shopping rounds once after subtracting pantry stock and skipping logged meals" do
    meals = %{
      "0-lunch" => Map.put(@meal, "done", true),
      "1-lunch" => @meal,
      "2-lunch" => Map.put(@meal, "items", %{"beans" => 150, "rice" => 70})
    }

    assert [
             %{id: "beans", need: 201, packs: 2, buy: 400},
             %{id: "rice", need: 80, packs: nil, buy: 80}
           ] = Kitchen.shopping(meals, @recipes, @foods, %{"beans" => 149, "rice" => 100})

    assert [] == Kitchen.shopping(meals, @recipes, @foods, %{"beans" => 350, "rice" => 200})
  end

  test "fractional servings do not trigger a phantom purchase at zero or at a pack boundary" do
    servings = [
      {"0-lunch", %{"items" => %{"beans" => 100.2}}},
      {"1-lunch", %{"items" => %{"beans" => 1.1}}}
    ]

    for order <- [servings, Enum.reverse(servings)] do
      assert Kitchen.shopping(order, %{}, @foods, %{"beans" => 101.3}) == []
      extra = {"3-dinner", %{"items" => %{"beans" => 200}}}

      assert [%{need: need, packs: 1}] =
               Kitchen.shopping([extra | order], %{}, @foods, %{"beans" => 101.3})

      assert need == 200
    end
  end

  test "a vote from midweek keeps older days even when the dish is no longer wanted" do
    meals = Map.new(0..6, &{"#{&1}-lunch", @meal})
    saved = with_meals(meals)
    weeks = Map.new(~w(2026-12-07 2026-12-14 2026-12-21), &{&1, saved["weeks"][@week]})

    for {field, id} <- [{"ratings", "beans"}, {"recipe_ratings", "bowl"}] do
      b = Kitchen.rating(Map.put(saved, "weeks", weeks), field, id, 1, @recipes, ~D[2026-12-16])
      assert Kitchen.meals(b, "2026-12-07") == meals
      assert Kitchen.meals(b, @week) == Map.take(meals, ~w(0-lunch 1-lunch))
      assert Kitchen.meals(b, "2026-12-21") == %{}
    end
  end

  test "one star removes only affected pending meals across weeks, respecting overrides" do
    pinned = Map.put(@meal, "pin", true)
    eaten = Map.put(@meal, "done", true)
    rice_only = Map.put(@meal, "items", %{"rice" => 180})
    meals = %{"0-lunch" => pinned, "1-lunch" => eaten, "2-lunch" => rice_only, "3-lunch" => @meal}
    body = with_meals(meals)
    body = put_in(body, ["weeks", "2026-12-21"], body["weeks"][@week])

    veto = Kitchen.rating(body, "ratings", "beans", 1, @recipes)

    for week <- Map.keys(body["weeks"]) do
      assert Kitchen.meals(veto, week) == Map.delete(meals, "3-lunch")
    end

    cleared = Kitchen.rating(veto, "ratings", "beans", 0, @recipes)
    assert cleared["ratings"] == %{}
    rejected = Kitchen.rating(cleared, "recipe_ratings", "bowl", 1, @recipes)
    assert rejected["recipe_ratings"] == %{"bowl" => 1}
    assert Kitchen.meals(rejected, @week) == %{"0-lunch" => pinned, "1-lunch" => eaten}
  end

  test "regeneration leaves past gaps alone, including in an empty saved week" do
    for past <- [%{}, %{"0-lunch" => @meal}], change <- [:all, {:week, "15"}] do
      body = with_meals(past)
      assert {:ok, next} = Kitchen.generate(body, @week, @foods, @recipes, change, ~D[2026-12-17])
      meals = Kitchen.meals(next, @week)
      assert Map.take(meals, ~w(0-lunch 1-lunch 2-lunch)) == past
      assert meals["3-lunch"]
      assert Map.take(next["weeks"][@week]["modes"], ~w(0-lunch 1-lunch 2-lunch)) == %{}
    end
  end

  test "one star keeps the dish on days before today" do
    body = with_meals(Map.new(~w(0-lunch 3-lunch 4-lunch), &{&1, @meal}))
    body = put_in(body, ["weeks", "2026-12-07"], body["weeks"][@week])
    today = ~D[2026-12-17]

    for {field, id} <- [{"ratings", "beans"}, {"recipe_ratings", "bowl"}] do
      next = Kitchen.rating(body, field, id, 1, @recipes, today)
      assert next["weeks"]["2026-12-07"] == body["weeks"]["2026-12-07"]
      assert Kitchen.meals(next, @week) == %{"0-lunch" => @meal}
    end
  end

  test "regenerating never fills, drops or changes meals before today" do
    unavailable = %{"id" => "bowl", "items" => %{"discontinued" => 100}}
    body = with_meals(%{"0-lunch" => unavailable, "1-lunch" => @meal, "4-lunch" => @meal})

    for change <- [:all, {:week, "15"}] do
      assert {:ok, next} =
               Kitchen.generate(body, @week, @foods, @recipes, change, ~D[2026-12-17])

      meals = Kitchen.meals(next, @week)

      assert Map.take(meals, ~w(0-lunch 1-lunch 2-lunch)) ==
               %{"0-lunch" => unavailable, "1-lunch" => @meal}

      assert Map.has_key?(meals, "3-lunch")
    end
  end

  test "regenerating an existing week preserves unlogged past days and avoids float drift on toggle_done" do
    alt = %{@bowl | "id" => "alt", "items" => %{"beans" => 100, "rice" => 100}}
    recipes = Map.put(@recipes, "alt", alt)
    past_meal = %{"id" => "alt"}
    body = with_meals(%{"0-lunch" => past_meal, "4-lunch" => past_meal})

    assert {:ok, next} =
             Kitchen.generate(body, @week, @foods, recipes, :all, ~D[2026-12-17])

    # Monday (day 0) is before Thursday (2026-12-17) and must stay untouched.
    assert Kitchen.meals(next, @week)["0-lunch"] == past_meal

    float_meal = %{"id" => "bowl", "items" => %{"beans" => 0.1}}
    stocked = with_meals(%{"2-lunch" => float_meal}) |> Map.put("stock", %{"beans" => 0.3})
    logged = Kitchen.toggle_done(stocked, @week, "2-lunch", @recipes)
    assert logged["stock"]["beans"] == 0.2
    undone = Kitchen.toggle_done(logged, @week, "2-lunch", @recipes)
    assert undone["stock"]["beans"] == 0.3
  end

  test "past unrecorded meals neither need shopping nor reserve stock" do
    foods = %{"x" => %{"id" => "x", "name" => "X", "store" => "Base", "unit" => "g"}}
    meal = %{"id" => "m", "items" => %{"x" => 100}}
    meals = %{"0-lunch" => meal, "2-lunch" => meal, "6-dinner" => meal}
    shop = &Kitchen.shopping(&1, %{}, foods, %{"x" => 100}, [], %{first_day: 2})

    assert [%{need: 200}] = shop.(meals)
    upcoming = Kitchen.upcoming(meals, %{first_day: 2})
    assert Map.keys(upcoming) == ["2-lunch", "6-dinner"]
    assert [%{need: 100}] = shop.(upcoming)
    assert Kitchen.upcoming(meals, %{}) == meals
  end
end
