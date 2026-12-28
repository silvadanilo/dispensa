defmodule Dispensa.PlannerTest do
  use ExUnit.Case, async: true
  alias Dispensa.Planner

  @food %{"kcal" => 240, "protein" => 13, "carbs" => 29, "fat" => 8, "pack" => 250}
  @foods %{"beans" => @food, "peas" => @food, "lentils" => @food}
  @shares [{"breakfast", 250}, {"lunch", 310}, {"snack", 140}, {"dinner", 300}]

  defp meal(id, food, slot, quantity, mode \\ "express") do
    %{"id" => id, "items" => %{food => quantity}, "slots" => [slot], "mode" => mode}
  end

  defp menu do
    for {slot, quantity} <- @shares, food <- Map.keys(@foods) do
      meal(slot <> food, food, slot, quantity)
    end
  end

  test "the shipped recipes fill each week near the starting targets" do
    foods = Dispensa.Kitchen.catalog("catalog")
    recipes = read_json("recipes")
    by_id = Map.new(recipes, &{&1["id"], &1})

    for mode <- ~w(any express instant cook) do
      modes = for day <- 0..6, {slot, _} <- @shares, into: %{}, do: {{day, slot}, mode}
      plan = Planner.generate(foods, recipes, modes: modes)
      assert map_size(plan) == 28

      quantities =
        Enum.reduce(plan, %{}, fn {_, id}, sum ->
          Map.merge(sum, by_id[id]["items"], fn _, x, y -> x + y end)
        end)

      total = Planner.totals(foods, quantities)
      assert_in_delta total.kcal / 7, 2400, 120
      assert_in_delta total.protein / 7, 130, 10
    end
  end

  defp read_json(name) do
    Path.expand("../../priv/#{name}.json", __DIR__) |> File.read!() |> Jason.decode!()
  end

  test "batch checks match individual checks with no shared verdict between kitchens" do
    recipes =
      menu() ++
        [
          meal("blocked", "milk", "snack", 120),
          meal("hidden", "peas", "lunch", 120, "manual"),
          meal("my-bowl", "peas", "lunch", 120),
          meal("personal", "my-beans", "snack", 120),
          meal("missing", "unknown", "lunch", 120),
          Map.put(meal("archived", "beans", "lunch", 120), "slots", []),
          Map.put(meal("non-vegan", "beans", "lunch", 120), "vegan", false)
        ]

    base = Map.merge(@foods, %{"my-beans" => @food, "milk" => Map.put(@food, "name", "Latte")})

    for foods <- [
          base,
          put_in(base, ["peas", "manual_only"], true),
          Map.delete(base, "beans"),
          base
        ] do
      expected = Enum.filter(recipes, &Planner.suggestible?(&1, foods))
      assert Planner.suggestible_recipes(recipes, foods) == expected
      assert Enum.all?(expected, &(&1 in menu()))
    end
  end

  test "totals applies the label per 100 units without rounding individual items" do
    assert Planner.totals(@foods, %{}) == %{kcal: 0.0, protein: 0.0, carbs: 0.0, fat: 0.0}
    totals = Planner.totals(@foods, %{"beans" => 23, "peas" => 28})
    assert_in_delta totals.kcal, 122.4, 0.0001
    assert_in_delta totals.protein, 6.63, 0.0001
    assert_in_delta totals.carbs, 14.79, 0.0001
    assert_in_delta totals.fat, 4.08, 0.0001
  end

  test "stock only checks every ingredient for one portion, never rewriting locks" do
    available = meal("ready", "peas", "lunch", 310)
    mixed = Map.put(available, "id", "mixed") |> Map.put("items", %{"beans" => 300, "peas" => 10})

    opts = %{
      stock: %{"peas" => 310, "beans" => 299},
      stock_only: true,
      locks: %{{1, "lunch"} => "mixed"}
    }

    plan = Planner.generate(@foods, [available, mixed], opts)
    assert plan[{1, "lunch"}] == "mixed"
    assert Enum.count(plan, fn {_, id} -> id == "ready" end) == 6
    assert Planner.generate(@foods, [available], stock_only: true) == %{}
  end

  test "consumed meals contribute nutrients without deducting stock a second time" do
    logged = meal("custom", "beans", "breakfast", 250) |> Map.delete("slots")
    alternatives = [meal("a", "peas", "breakfast", 250), meal("b", "beans", "breakfast", 250)]
    locks = Map.new(1..6, &{{&1, "breakfast"}, "custom"})
    opts = %{stock: %{"beans" => 250}, locks: locks, consumed_keys: Map.keys(locks)}
    plan = Planner.generate(@foods, [logged | alternatives], opts)
    assert plan[{0, "breakfast"}] == "b"
    assert Map.delete(plan, {0, "breakfast"}) == locks
  end

  test "deterministic full week with variety, preserving an explicit Wednesday dinner" do
    pizza = Map.put(meal("pizza", "beans", "dinner", 300), "pizza", true)
    choices = [pizza | menu()]
    opts = %{seed: 417, locks: %{{2, "dinner"} => "pizza"}}
    plan = Planner.generate(@foods, choices, opts)
    assert map_size(plan) == 28
    assert plan == Planner.generate(@foods, Enum.reverse(choices), opts)
    assert plan[{2, "dinner"}] == "pizza"

    assert Planner.generate(@foods, choices, seed: 417) ==
             Planner.generate(@foods, [Map.delete(pizza, "pizza") | menu()], seed: 417)

    breakfasts = for {{_, "breakfast"}, id} <- plan, do: id
    assert length(Enum.uniq(breakfasts)) == 3
  end

  test "no pizza rule can override a veto, a lock or time constraints" do
    key = {2, "dinner"}
    pizza = Map.put(meal("pizza", "beans", "dinner", 300, "cook"), "pizza", true)
    quick = meal("soup", "peas", "dinner", 300, "instant")
    recipes = [pizza, quick]

    for opts <- [
          %{modes: %{key => "express"}},
          %{ratings: %{"beans" => 1}},
          %{locks: %{key => "soup"}},
          %{recipe_ratings: %{"pizza" => 2}}
        ] do
      assert Planner.generate(@foods, recipes, opts)[key] == "soup"
    end
  end

  test "one star excludes a single ingredient in a recipe, two stars only for necessity" do
    mixed =
      Map.put(meal("mixed", "beans", "lunch", 310), "items", %{"beans" => 300, "peas" => 10})

    backup = meal("fallback", "lentils", "lunch", 310)
    opts = %{ratings: %{"peas" => 1, "lentils" => 2}, recipe_ratings: %{"mixed" => 5}}
    assert Planner.generate(@foods, [mixed], opts) == %{}
    assert Planner.generate(@foods, [mixed, backup], opts)[{1, "lunch"}] == "fallback"

    assert Planner.generate(@foods, [mixed, backup], ratings: %{"lentils" => 2})
           |> Map.values()
           |> Enum.uniq() == ["mixed"]
  end

  test "a missing or excluded recipe is not used as a fallback" do
    choices = [meal("broken", "missing", "dinner", 300), meal("never", "peas", "dinner", 300)]
    assert Planner.generate(@foods, choices, recipe_ratings: %{"never" => 1}) == %{}
  end

  test "a swap does not disturb locked meals, even if they are no longer eligible" do
    plan = Planner.generate(@foods, menu())
    key = {3, "breakfast"}
    locks = Map.delete(plan, key)

    swapped =
      Planner.generate(@foods, menu(),
        locks: locks,
        avoid: %{key => [plan[key]]},
        modes: %{{0, "lunch"} => "instant"}
      )

    assert Map.delete(swapped, key) == locks
    assert Map.has_key?(swapped, key)
    refute swapped[key] == plan[key]
  end

  test "instant, express and cooking modes are independently selectable per meal" do
    modes = %{{1, "lunch"} => "instant", {2, "lunch"} => "cook", {3, "lunch"} => "express"}

    choices = [
      meal("quick", "beans", "lunch", 310, "instant"),
      meal("cook", "peas", "lunch", 310, "cook")
    ]

    plan = Planner.generate(@foods, choices, modes: modes)
    assert plan[{1, "lunch"}] == "quick"
    assert plan[{2, "lunch"}] == "cook"
    assert plan[{3, "lunch"}] == "quick"
    assert Planner.generate(@foods, menu(), modes: modes)[{1, "lunch"}] == nil
  end

  test "equivalent options respect taste, gluten preference, stock and pack sizes" do
    alternatives = [meal("a", "beans", "breakfast", 250), meal("b", "peas", "breakfast", 250)]
    # Only one breakfast is free. The others use only lentils and have no effect on this choice.
    locked = meal("custom", "lentils", "breakfast", 250)
    locks = Map.new(1..6, &{{&1, "breakfast"}, "custom"})

    pick = fn foods, params ->
      Planner.generate(
        foods,
        [Map.put(locked, "slots", []) | alternatives],
        Map.put(params, :locks, locks)
      )[{0, "breakfast"}]
    end

    assert pick.(@foods, %{ratings: %{"beans" => 5}}) == "a"
    assert pick.(@foods, %{recipe_ratings: %{"b" => 5}}) == "b"
    assert pick.(@foods, %{stock: %{"peas" => 250}}) == "b"
    assert pick.(put_in(@foods, ["beans", "gluten"], true), %{}) == "b"
    assert pick.(put_in(@foods, ["peas", "pack"], 1000), %{}) == "a"
  end

  test "adjusting daily targets changes portions, independently of preference" do
    big = meal("big", "beans", "breakfast", 250)
    small = meal("small", "beans", "breakfast", 150)
    choices = [small, big]
    high = Planner.generate(@foods, choices)
    low = Planner.generate(@foods, choices, kcal: 1440, protein: 78, carbs: 174, fat: 48)
    count_big = fn plan -> Enum.count(plan, fn {_, id} -> id == "big" end) end
    assert count_big.(high) >= 6
    assert count_big.(low) <= 1
  end

  test "personal foods and animal ingredients never enter new suggestions, including pantry swaps" do
    for {id, food} <- [
          {"my-legacy", @food},
          {"private", Map.put(@food, "manual_only", true)},
          {"conflict", Map.put(@food, "vegan", false)},
          {"dessert", Map.put(@food, "ingredients", "Soia, miele")},
          {"cheese", Map.put(@food, "name", "Formaggio di capra")}
        ] do
      recipe = meal("five-stars", id, "dinner", 100) |> Map.put("pizza", true)
      foods = Map.put(@foods, id, food)

      opts = %{
        stock: %{id => 900},
        stock_only: true,
        ratings: %{id => 5},
        recipe_ratings: %{"five-stars" => 5},
        vegan: false,
        locks: %{{0, "dinner"} => "five-stars"}
      }

      assert Planner.generate(foods, [recipe], opts) == opts.locks
    end

    refute Planner.suggestible?(meal("custom", "beans", "lunch", 100, "manual"), @foods)
    refute Planner.suggestible?(meal("my-legacy", "beans", "lunch", 100), @foods)
  end

  test "all bundled recipes pass the automatic proposal filter" do
    foods = Dispensa.Kitchen.catalog("catalog")

    for recipe <- read_json("recipes") do
      assert Planner.suggestible?(recipe, foods), recipe["name"]
    end
  end

  test "different main dishes prefer different leading ingredients when the rest is equal" do
    lunch = meal("fixed", "beans", "lunch", 310)
    same = meal("a", "beans", "dinner", 300)
    other = meal("b", "peas", "dinner", 300)
    opts = %{locks: %{{0, "lunch"} => "fixed"}, requested: [{0, "dinner"}]}
    assert Planner.generate(@foods, [lunch, same, other], opts)[{0, "dinner"}] == "b"
    assert Planner.generate(@foods, [lunch, same], opts)[{0, "dinner"}] == "a"
  end
end
