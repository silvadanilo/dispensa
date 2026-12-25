defmodule Dispensa.PortionsTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Intake, Kitchen, Planner, Portions, Times}

  @week "2026-12-14"
  @label %{"store" => "Base", "kcal" => 240, "protein" => 13, "fat" => 8, "carbs" => 29}

  test "partial totals distinguish reported zeros and absent data for each nutrient" do
    foods = %{
      "a" => %{"salt" => 0, "fiber" => 4, "calcium" => 130},
      "b" => %{"fiber" => 2, "calcium" => nil}
    }

    n = Intake.totals(foods, %{"a" => 200, "b" => 25})
    assert n["salt"] == %{known: 1, total: 2, value: 0.0}
    assert n["fiber"] == %{known: 2, total: 2, value: 8.5}
    assert n["calcium"] == %{known: 1, total: 2, value: 260.0}
    assert n["b12"] == %{known: 0, total: 2, value: nil}
    assert Intake.totals(foods, %{"a" => 0})["salt"] == %{known: 0, total: 0, value: nil}
  end

  test "new kitchens start without the owner's food or time preferences" do
    base = Kitchen.initial({:user, 123})
    refute base["targets"]["pizza"]
    refute base["targets"]["gluten"]
    assert base["stores"]["preferred"] == []
    assert base["recipes"] == %{}
    assert Kitchen.initial()["targets"]["pizza"]
    assert Kitchen.initial()["targets"]["gluten"]
  end

  test "confirmed targets adapt the week's actual ingredients and respect the time available" do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")

    for {energy, protein, fat, mode} <- [{1600, 88, 48, "5"}, {3500, 180, 100, "free"}] do
      body = profile(energy, protein, fat, mode)
      assert {:ok, next} = Kitchen.generate(body, @week, foods, recipes)
      assert {:ok, ^next} = Kitchen.generate(body, @week, foods, recipes)
      recipes = Map.merge(recipes, next["recipes"])
      plan = Kitchen.meals(next, @week)
      assert map_size(plan) == 28
      limit = Times.limit(mode) || 999
      assert Enum.all?(plan, fn {_, m} -> Times.needed(recipes[m["id"]]) <= limit end)
      assert Enum.any?(plan, fn {_, m} -> m["items"] != nil end)
      total = Planner.totals(foods, Kitchen.sum(plan, recipes))
      assert_in_delta total.kcal / 7, energy, energy * 0.04
      assert_in_delta total.protein / 7, protein, protein * 0.1
    end
  end

  test "regenerating with changed targets preserves all locked portions and stock deductions" do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    initial = profile(1600, 88, 48, "free")
    {:ok, first} = Kitchen.generate(initial, @week, foods, recipes)
    [eaten, pinned | _] = for {k, m} <- Kitchen.meals(first, @week), m["items"], do: k
    items = Kitchen.meals(first, @week)[eaten]["items"]

    locked =
      first
      |> put_in(["weeks", @week, "meals", pinned, "pin"], true)
      |> Map.put("stock", items)
      |> Kitchen.toggle_done(@week, eaten, recipes)
      |> Map.put("targets", profile(3000, 165, 90, "free")["targets"])

    assert Enum.all?(locked["stock"], fn {_, q} -> q == 0 end)
    assert {:ok, revised} = Kitchen.generate(locked, @week, foods, recipes)

    for k <- [pinned, eaten] do
      assert Kitchen.meals(revised, @week)[k] == Kitchen.meals(locked, @week)[k]
    end

    assert Kitchen.toggle_done(revised, @week, eaten, recipes)["stock"] == items
  end

  test "stock-only uses the rounded portion and a one-star veto rejects all its sizes" do
    foods = %{"rice" => @label}
    recipes = [recipe("rice")]

    opts = %{
      kcal: 1600,
      protein: 88,
      carbs: 204,
      fat: 48,
      adaptive: true,
      stock_only: true,
      stock: %{"rice" => 175}
    }

    plan = Planner.portion_plan(foods, recipes, opts)
    assert map_size(plan) == 7
    assert Enum.all?(plan, fn {_, meal} -> meal.items["rice"] in 1..175 end)
    assert Planner.portion_plan(foods, recipes, Map.put(opts, :ratings, %{"rice" => 1})) == %{}
  end

  test "known salt excess and known fiber progress distinguish comparable meals" do
    foods = %{
      "heavy" => Map.merge(@label, %{"salt" => 3, "fiber" => 10}),
      "light" => Map.merge(@label, %{"salt" => 0, "fiber" => 0})
    }

    recipes = Enum.map(Map.keys(foods), &recipe/1)
    locks = Map.new(1..6, &{{&1, "breakfast"}, "locked"})
    assert Planner.generate(foods, recipes, locks: locks, salt: 5)[{0, "breakfast"}] == "light"
    assert Planner.generate(foods, recipes, locks: locks, fiber: 25)[{0, "breakfast"}] == "heavy"
  end

  test "unit foods stay whole and fixed pizza recipes are not rescaled" do
    r = %{"items" => %{"barretta" => 55, "banana" => 120}}
    options = Portions.options(r, %{"barretta" => @label, "banana" => @label}, {0.7, 0.04})
    assert Enum.all?(options, &(&1["barretta"] == 55))
    assert Portions.options(Map.put(r, "pizza", true), %{}, {1.4, 0.05}) == [r["items"]]
  end

  test "servings can vary protein without varying energy or removing ingredients" do
    r = %{"items" => %{"a" => 100, "b" => 100}}

    foods = %{
      "a" => %{"kcal" => 100, "protein" => 10},
      "b" => %{"kcal" => 100, "protein" => 0}
    }

    assert %{"a" => 150, "b" => 50} in Portions.options(r, foods, {1, 0.075})
    assert %{"a" => 50, "b" => 150} in Portions.options(r, foods, {1, 0.025})
  end

  defp profile(energy, protein, fat, mode) do
    targets = %{
      "kcal" => energy,
      "protein" => protein,
      "fat" => fat,
      "carbs" => (energy - 4 * protein - 9 * fat) / 4,
      "set" => true,
      "gluten" => false,
      "pizza" => false,
      "mode" => mode,
      "salt" => 5,
      "fiber" => 25
    }

    Map.put(Kitchen.initial({:user, 123}), "targets", targets)
  end

  defp recipe(id), do: %{"id" => id, "items" => %{id => 250}, "slots" => ["breakfast"]}
end
