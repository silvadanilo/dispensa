defmodule Dispensa.KitchenTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Kitchen, Repo}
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
    "items" => %{"beans" => 200, "rice" => 110}
  }
  @recipes %{"bowl" => @bowl}
  @meal %{"id" => "bowl"}

  defp with_meals(meals) do
    put_in(Kitchen.initial(), ["weeks", @week], %{"meals" => meals, "seed" => 1, "modes" => %{}})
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
             Kitchen.generate(next, @week, @foods, @recipes, {:swap, {2, "lunch"}, "any", false})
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
end
