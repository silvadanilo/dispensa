defmodule Dispensa.PreparationsTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Kitchen, Planner, Preparations}

  @foods %{
    "a" => %{
      "name" => "Piselli",
      "unit" => "g",
      "kcal" => 80,
      "protein" => 7,
      "carbs" => 12,
      "fat" => 0.5,
      "salt" => 0.2,
      "fiber" => 4
    },
    "b" => %{
      "name" => "Brodo",
      "unit" => "ml",
      "kcal" => 10,
      "protein" => 0,
      "carbs" => 2,
      "fat" => 0,
      "salt" => 0.5
    }
  }
  @params %{
    "name" => "Crema di piselli",
    "yield" => "480",
    "qty" => %{"a" => "400", "b" => "200"}
  }

  setup do
    body = Map.put(Kitchen.initial(), "stock", %{"a" => 500, "b" => 50})
    {:ok, food} = Preparations.preview(body, @foods, @params)
    {:ok, saved} = Preparations.confirm(body, food)
    %{body: body, food: food, saved: saved, id: food["id"]}
  end

  test "measured yield, full ingredient nutrition, actual debits and no double confirmation", a do
    assert a.food["batch"]["used"] == %{"a" => 400, "b" => 50}
    assert a.saved["stock"] == %{"a" => 100, "b" => 0, a.id => 480}
    assert a.food["manual_only"] and a.food["estimated"]
    assert a.saved["weeks"] == a.body["weeks"]
    refute a.food["fiber"]
    assert_in_delta a.food["salt"], 1.8 * 100 / 480, 1.0e-8
    refute Planner.suggestible?(%{"items" => %{a.id => 120}}, a.saved["foods"])
    assert {:error, _} = Preparations.confirm(a.saved, a.food)

    assert {:ok, %{qty: 120, left: 360, totals: totals}} =
             Preparations.portion(a.saved, a.id, "120")

    assert_in_delta totals.kcal, 85, 1.0e-8
    assert_in_delta totals.protein, 7, 1.0e-8
  end

  test "marking a diary portion uses only prepared stock, then restores it", a do
    recipes = %{"meal" => %{"items" => %{a.id => 120}}}
    week = %{"meals" => %{"0-lunch" => %{"id" => "meal", "pin" => true}}}
    body = put_in(a.saved, ["weeks", "week"], week) |> Map.put("recipes", recipes)
    done = Kitchen.toggle_done(body, "week", "0-lunch", recipes)
    assert done["stock"] == %{"a" => 100, "b" => 0, a.id => 360}
    assert Kitchen.toggle_done(done, "week", "0-lunch", recipes) == body
    assert {:error, _} = Preparations.undo(body, a.id)
  end

  test "undo guest portions and preparation without losing subsequent purchases", a do
    assert {:error, _} = Preparations.withdraw(a.saved, a.id, "481")
    assert {:ok, given} = Preparations.withdraw(a.saved, a.id, "160")
    assert given["stock"][a.id] == 320
    assert {:error, _} = Preparations.undo(given, a.id)
    purchased = put_in(given, ["stock", "a"], 131)
    assert {:ok, restored} = Preparations.restore(purchased, a.id)
    assert {:error, _} = Preparations.restore(restored, a.id)
    assert {:ok, before} = Preparations.undo(restored, a.id)
    assert before == put_in(a.body, ["stock", "a"], 531)
    assert {:error, _} = Preparations.undo(before, a.id)
  end

  test "unknown or implausible inputs cannot produce stock", a do
    for changes <- [
          %{"name" => []},
          %{"yield" => "0"},
          %{"yield" => "1"},
          %{"qty" => %{}},
          %{"qty" => %{"a" => "-1"}},
          %{"qty" => %{"a" => "3", "other" => "12"}}
        ] do
      assert {:error, _} = Preparations.preview(a.body, @foods, Map.merge(@params, changes))
    end

    for value <- [nil, "0", "-3", "501", "NaN"] do
      assert {:error, _} = Preparations.withdraw(a.saved, a.id, value)
    end

    assert {:error, _} = Preparations.withdraw(a.saved, "a", "15")
  end

  test "fractional withdrawals and restores do not suffer float drift that blocks undo" do
    body = Map.put(Kitchen.initial(), "stock", %{"a" => 100.3, "b" => 0.0})
    params = %{"name" => "Test fraz", "yield" => "100.3", "qty" => %{"a" => "0.1"}}
    {:ok, food} = Preparations.preview(body, @foods, params)
    {:ok, saved} = Preparations.confirm(body, food)
    assert saved["stock"]["a"] == 100.2
    assert {:ok, w1} = Preparations.withdraw(saved, food["id"], "33.1")
    assert w1["stock"][food["id"]] == 67.2
    assert {:ok, r1} = Preparations.restore(w1, food["id"])
    assert r1["stock"][food["id"]] == 100.3
    assert {:ok, undone} = Preparations.undo(r1, food["id"])
    assert undone["stock"]["a"] == 100.3
  end
end
