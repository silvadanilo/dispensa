defmodule Dispensa.KitchenScheduleTest do
  use ExUnit.Case, async: true
  alias Dispensa.Kitchen

  @week "2026-12-21"
  @holiday "2026-12-28"
  @next "2027-01-04"
  @friday {4, "lunch"}
  @today ~D[2026-12-23]
  @foods %{
    "beans" => %{
      "name" => "Beans",
      "store" => "Shop",
      "kcal" => 200,
      "protein" => 12,
      "carbs" => 30,
      "fat" => 4
    }
  }
  @recipes (for mode <- ~w(instant cook), into: %{} do
              {mode,
               %{
                 "id" => mode,
                 "mode" => mode,
                 "slots" => ~w(lunch dinner),
                 "items" => %{"beans" => 200}
               }}
            end)
  @meal %{"id" => "cook", "items" => %{"beans" => 120}}
  @base %{"modes" => %{}, "meals" => %{"4-lunch" => @meal, "4-dinner" => @meal}, "seed" => 7}

  defp kitchen(weeks) do
    Kitchen.initial()
    |> put_in(["targets", "mode"], "express")
    |> put_in(["stock", "beans"], 130)
    |> Map.put("weeks", Map.new(weeks, &{&1, @base}))
  end

  defp schedule(body, weekly, exceptions) do
    Kitchen.schedule(body, @holiday, @foods, @recipes, weekly, exceptions, @today)
  end

  test "a routine and matching exception persist independently in one kitchen" do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Dispensa.Repo)
    doc = Kitchen.load({:user, 1})
    times = %{@friday => "instant"}
    assert {:ok, body} = schedule(doc.body, times, times)
    assert {:ok, _} = Kitchen.save(doc, body)

    saved = Kitchen.load({:user, 1}).body
    assert Kitchen.weekly_modes(saved)[@friday] == "instant"
    assert Kitchen.exceptions(saved, @holiday) == times
    assert {:ok, edited} = schedule(saved, %{@friday => "cook"}, %{})
    assert Kitchen.meal_mode(edited, @holiday, @friday) == "instant"
    assert Kitchen.meal_mode(edited, @next, @friday) == "cook"

    other = Kitchen.load({:user, 2}).body
    assert Kitchen.weekly_modes(other)[@friday] == "any"
    assert Kitchen.exceptions(other, @holiday) == %{}
  end

  test "a Friday holiday affects only its own lunch across planned and unopened weeks" do
    body = kitchen([@week, @holiday, @next])
    assert {:ok, next} = schedule(body, %{@friday => "instant"}, %{@friday => "cook"})
    assert Kitchen.weekly_modes(next)[@friday] == "instant"
    assert Kitchen.weekly_modes(next)[{4, "dinner"}] == "express"
    assert Kitchen.weekly_modes(body)[@friday] == "express"
    assert next["stock"] == body["stock"]
    assert Kitchen.exceptions(next, @holiday) == %{@friday => "cook"}
    assert {:ok, generated} = Kitchen.generate(next, "2027-01-11", @foods, @recipes)

    for week <- [@week, @next, "2027-01-11"] do
      assert Kitchen.meals(generated, week)["4-lunch"]["id"] == "instant"
      assert Kitchen.exceptions(generated, week) == %{}
    end

    for week <- [@week, @holiday, @next] do
      assert Kitchen.meals(next, week)["4-dinner"] == @meal
      assert map_size(Kitchen.meals(next, week)) == 2
    end

    assert {:ok, regenerated} = Kitchen.generate(next, @holiday, @foods, @recipes)
    assert Kitchen.meals(regenerated, @holiday)["4-lunch"]["id"] == "cook"
    assert Kitchen.weekly_modes(regenerated) == Kitchen.weekly_modes(next)
  end

  test "legacy and explicit exceptions survive template changes until individually cleared" do
    body = put_in(kitchen([@holiday]), ["weeks", @holiday, "modes", "4-lunch"], "cook")
    assert {:ok, same} = schedule(body, %{@friday => "cook"}, %{})
    assert {:ok, changed} = schedule(same, %{@friday => "instant"}, %{})
    assert changed["weeks"] == body["weeks"]
    assert Kitchen.meal_mode(changed, @holiday, @friday) == "cook"

    # Even when clearing causes no visible change, future edits must propagate.
    assert {:ok, inherited} = schedule(same, %{}, %{@friday => "inherit"})
    assert Kitchen.exceptions(inherited, @holiday) == %{}
    assert inherited["weeks"][@holiday]["seed"] == 7
    assert {:ok, updated} = schedule(inherited, %{@friday => "instant"}, %{})
    assert Kitchen.meals(updated, @holiday)["4-lunch"]["id"] == "instant"
    assert {:ok, reset} = schedule(updated, %{@friday => "inherit"}, %{})
    assert Kitchen.meal_mode(reset, @holiday, @friday) == "express"
  end

  test "an override can mask an unavailable routine and clearing it must not drop a dish" do
    body = kitchen([@week, @next])
    recipes = Map.take(@recipes, ["cook"])
    weekly = %{@friday => "instant"}
    exception = %{@friday => "cook"}

    assert {:error, {:unavailable, @next, @friday}} =
             Kitchen.schedule(body, @week, @foods, recipes, weekly, exception, @today)

    assert {:ok, next} =
             Kitchen.schedule(
               kitchen([@holiday]),
               @holiday,
               @foods,
               recipes,
               weekly,
               exception,
               @today
             )

    assert {:error, {:unavailable, @holiday, @friday}} =
             Kitchen.schedule(
               next,
               @holiday,
               @foods,
               recipes,
               %{},
               %{@friday => "inherit"},
               @today
             )
  end

  test "previous dates and frozen meals stay intact while later dates inherit" do
    past = "2026-12-14"

    body =
      kitchen([past, @week, @holiday, @next])
      |> put_in(["weeks", @week, "meals", "0-lunch"], @meal)
      |> put_in(["weeks", @week, "meals", "2-lunch"], @meal)
      |> put_in(["weeks", @holiday, "meals", "4-lunch", "pin"], true)
      |> put_in(
        ["weeks", @holiday, "meals", "4-dinner"],
        Map.merge(@meal, %{"done" => true, "used" => %{"beans" => 50}})
      )

    changes = %{
      {0, "lunch"} => "instant",
      {2, "lunch"} => "instant",
      @friday => "instant",
      {4, "dinner"} => "instant"
    }

    assert {:ok, next} = schedule(body, changes, %{@friday => "cook", {4, "dinner"} => "cook"})
    assert next["weeks"][past] == body["weeks"][past]
    assert Kitchen.meals(next, @week)["0-lunch"] == @meal
    assert Kitchen.meals(next, @week)["2-lunch"]["id"] == "instant"

    assert Map.take(Kitchen.meals(next, @holiday), ["4-lunch", "4-dinner"]) ==
             Kitchen.meals(body, @holiday)

    assert Kitchen.exceptions(next, @holiday) == %{}
    assert Kitchen.meals(next, @next)["4-dinner"]["id"] == "instant"
    assert next["stock"] == body["stock"]

    assert {:ok, retro} =
             Kitchen.schedule(next, past, @foods, @recipes, %{}, %{@friday => "cook"}, @today)

    assert Kitchen.exceptions(retro, past) == %{@friday => "cook"}
    assert Map.delete(retro["weeks"], past) == Map.delete(next["weeks"], past)
  end

  test "normal swaps, day and week selections do not freeze an inherited time" do
    body = kitchen([@week])

    assert {:ok, swap} =
             Kitchen.generate(body, @week, @foods, @recipes, {:swap, @friday, "express", false})

    assert Kitchen.exceptions(swap, @week) == %{}

    assert {:ok, day} =
             Kitchen.generate(swap, @week, @foods, @recipes, {:days, %{4 => "express"}})

    assert Kitchen.exceptions(day, @week) == %{}
    assert {:ok, week} = Kitchen.generate(day, @week, @foods, @recipes, {:week, "express"})
    assert Kitchen.exceptions(week, @week) == %{}
    assert {:ok, changed} = schedule(week, %{@friday => "cook"}, %{})
    assert Kitchen.meals(changed, @week)["4-lunch"]["id"] == "cook"
  end
end
