defmodule Dispensa.WeeklyDishesTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Kitchen, WeeklyDishes}

  @today ~D[2026-12-23]
  @this "2026-12-21"
  @next "2026-12-28"
  @place {3, "lunch"}
  @key "3-lunch"
  @foods %{
    "beans" => %{
      "name" => "Ceci",
      "store" => "Shop",
      "kcal" => 200,
      "protein" => 12,
      "carbs" => 30,
      "fat" => 4
    }
  }
  @recipes (for {id, time} <- [{"ceci", 15}, {"veloce", 5}], into: %{} do
              {id,
               %{
                 "id" => id,
                 "name" => id,
                 "slots" => ~w(lunch dinner),
                 "mode" => "cook",
                 "total" => time,
                 "items" => %{"beans" => 200}
               }}
            end)
  @meal %{"id" => "ceci", "items" => %{"beans" => 167}}
  @other %{"id" => "veloce"}
  defp kitchen do
    week = %{
      "meals" => %{@key => @other, "3-dinner" => @other, "0-lunch" => @other},
      "seed" => 1,
      "modes" => %{}
    }

    Kitchen.initial()
    |> Map.put("weeks", %{@this => week, @next => week})
    |> put_in(["stock", "beans"], 700)
  end

  defp repeat(body, place \\ @place, meal \\ @meal) do
    WeeklyDishes.put(body, place, meal, @foods, @recipes, @today)
  end

  test "repeats one serving across the year boundary and in a newly composed week" do
    initial = kitchen()
    assert {:ok, body} = repeat(initial)
    assert {:ok, ^body} = repeat(body)

    for week <- [@this, @next] do
      assert Kitchen.meals(body, week)[@key] == @meal
      assert Kitchen.meals(body, week)["3-dinner"] == @other
    end

    assert body["stock"] == initial["stock"]
    assert body["extras"] == nil
    fresh = Kitchen.compose(body, "2027-01-04", @foods, @recipes, @today)
    assert Kitchen.meals(fresh, "2027-01-04")[@key] == @meal
    reset = Kitchen.restart(fresh, @today) |> Kitchen.compose(@this, @foods, @recipes, @today)
    assert Kitchen.meals(reset, @this)[@key] == @meal
    removed = WeeklyDishes.remove(reset, @key)
    assert WeeklyDishes.all(removed) == %{}
    assert Kitchen.meals(removed, @this)[@key] == @meal
  end

  test "past meals, logged meals, one-off pins and ready portions win" do
    assert {:ok, body} = repeat(kitchen(), {0, "lunch"})
    assert Kitchen.meals(body, @this)["0-lunch"] == @other
    assert Kitchen.meals(body, @next)["0-lunch"] == @meal

    for flag <- [%{"done" => true}, %{"pin" => true}, %{"ready" => "2026-12-21/2-dinner"}] do
      saved = Map.merge(@other, flag)
      assert {:ok, next} = kitchen() |> put_in(["weeks", @next, "meals", @key], saved) |> repeat()
      assert Kitchen.meals(next, @this)[@key] == @meal
      assert Kitchen.meals(next, @next)[@key] == saved
    end
  end

  test "a single outing suspends the rule and reopening restores it" do
    {:ok, body} = repeat(kitchen())

    for value <- ~w(out skip 5) do
      assert {:ok, next} =
               Kitchen.schedule(body, @this, @foods, @recipes, %{}, %{@place => value}, @today)

      refute Kitchen.meals(next, @this)[@key] == @meal
      assert Kitchen.meals(next, @next)[@key] == @meal

      assert {:ok, reopened} =
               Kitchen.schedule(
                 next,
                 @this,
                 @foods,
                 @recipes,
                 %{},
                 %{@place => "inherit"},
                 @today
               )

      assert Kitchen.meals(reopened, @this)[@key] == @meal
    end
  end

  test "eligibility is checked again on generation and the rule cannot bypass a veto" do
    assert {:error, _} = repeat(kitchen(), {3, "snack"})
    assert {:error, _} = repeat(kitchen(), @place, %{"id" => "missing"})
    assert {:error, _} = kitchen() |> put_in(["ratings", "beans"], 1) |> repeat()
    personal = put_in(@foods, ["beans", "manual_only"], true)
    assert {:error, _} = WeeklyDishes.put(kitchen(), @place, @meal, personal, @recipes, @today)

    {:ok, body} = repeat(kitchen())
    blocked = put_in(body, ["recipe_ratings", "ceci"], 1)
    future = Kitchen.compose(blocked, "2027-01-04", @foods, @recipes, @today)
    refute Kitchen.meals(future, "2027-01-04")[@key]["id"] == "ceci"
  end

  test "legacy preference becomes a removable recipe exactly once" do
    body = kitchen() |> put_in(["targets", "set"], true) |> put_in(["targets", "pizza"], true)
    migrated = WeeklyDishes.migrate(body)
    assert migrated["weekly_dishes"]["2-dinner"]["id"] == "pizza-rossa"
    assert migrated["weeks"] == body["weeks"]
    saved = put_in(body, ["weeks", @next, "meals", "2-dinner"], %{"id" => "pizza-orto"})
    assert WeeklyDishes.migrate(saved)["weekly_dishes"]["2-dinner"]["id"] == "pizza-orto"
    refute WeeklyDishes.migrate(put_in(body, ["targets", "set"], false))["weekly_dishes"]

    assert WeeklyDishes.all(migrated |> WeeklyDishes.remove("2-dinner") |> WeeklyDishes.migrate()) ==
             %{}

    assert WeeklyDishes.all(WeeklyDishes.migrate(put_in(body, ["targets", "pizza"], false))) ==
             %{}
  end
end
