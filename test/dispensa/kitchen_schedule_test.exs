defmodule Dispensa.KitchenScheduleTest do
  use ExUnit.Case, async: true, group: :owner_ai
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
  # Each dish is named after the time it needs.
  @recipes (for {time, total} <- [{"5", 5}, {"free", 45}], into: %{} do
              {time,
               %{
                 "id" => time,
                 "mode" => "cook",
                 "total" => total,
                 "slots" => ~w(lunch dinner),
                 "items" => %{"beans" => 200}
               }}
            end)
  @meal %{"id" => "free", "items" => %{"beans" => 120}}
  @base %{"modes" => %{}, "meals" => %{"4-lunch" => @meal, "4-dinner" => @meal}, "seed" => 7}

  defp kitchen(weeks) do
    Kitchen.initial()
    |> put_in(["targets", "mode"], "15")
    # The slow dish is the favourite: it is served whenever there is time.
    |> put_in(["recipe_ratings", "free"], 5)
    |> put_in(["stock", "beans"], 130)
    |> Map.put("weeks", Map.new(weeks, &{&1, @base}))
  end

  defp schedule(body, weekly, exceptions) do
    Kitchen.schedule(body, @holiday, @foods, @recipes, weekly, exceptions, @today)
  end

  test "a routine and matching exception persist independently in one kitchen" do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Dispensa.Repo)
    doc = Kitchen.load({:user, 1})
    times = %{@friday => "5"}
    assert {:ok, body} = schedule(doc.body, times, times)
    assert {:ok, _} = Kitchen.save(doc, body)

    saved = Kitchen.load({:user, 1}).body
    assert Kitchen.weekly_modes(saved)[@friday] == "5"
    assert Kitchen.exceptions(saved, @holiday) == times
    assert {:ok, edited} = schedule(saved, %{@friday => "free"}, %{})
    assert Kitchen.meal_mode(edited, @holiday, @friday) == "5"
    assert Kitchen.meal_mode(edited, @next, @friday) == "free"

    other = Kitchen.load({:user, 2}).body
    assert Kitchen.weekly_modes(other)[@friday] == "free"
    assert Kitchen.exceptions(other, @holiday) == %{}
  end

  test "a Friday holiday affects only its own lunch across planned and unopened weeks" do
    body = kitchen([@week, @holiday, @next])
    assert {:ok, next} = schedule(body, %{@friday => "5"}, %{@friday => "free"})
    assert Kitchen.weekly_modes(next)[@friday] == "5"
    assert Kitchen.weekly_modes(next)[{4, "dinner"}] == "15"
    assert Kitchen.weekly_modes(body)[@friday] == "15"
    assert next["stock"] == body["stock"]
    assert Kitchen.exceptions(next, @holiday) == %{@friday => "free"}
    assert {:ok, generated} = Kitchen.generate(next, "2027-01-11", @foods, @recipes)

    for week <- [@week, @next, "2027-01-11"] do
      assert Kitchen.meals(generated, week)["4-lunch"]["id"] == "5"
      assert Kitchen.exceptions(generated, week) == %{}
    end

    for week <- [@week, @holiday, @next] do
      assert Kitchen.meals(next, week)["4-dinner"] == @meal
      assert map_size(Kitchen.meals(next, week)) == 2
    end

    assert {:ok, regenerated} = Kitchen.generate(next, @holiday, @foods, @recipes)
    assert Kitchen.meals(regenerated, @holiday)["4-lunch"]["id"] == "free"
    assert Kitchen.weekly_modes(regenerated) == Kitchen.weekly_modes(next)
  end

  test "legacy and explicit exceptions survive template changes until individually cleared" do
    body = put_in(kitchen([@holiday]), ["weeks", @holiday, "modes", "4-lunch"], "free")
    assert {:ok, same} = schedule(body, %{@friday => "free"}, %{})
    assert {:ok, changed} = schedule(same, %{@friday => "5"}, %{})
    assert changed["weeks"] == body["weeks"]
    assert Kitchen.meal_mode(changed, @holiday, @friday) == "free"

    # Even when clearing causes no visible change, future edits must propagate.
    assert {:ok, inherited} = schedule(same, %{}, %{@friday => "inherit"})
    assert Kitchen.exceptions(inherited, @holiday) == %{}
    assert inherited["weeks"][@holiday]["seed"] == 7
    assert {:ok, updated} = schedule(inherited, %{@friday => "5"}, %{})
    assert Kitchen.meals(updated, @holiday)["4-lunch"]["id"] == "5"
    assert {:ok, reset} = schedule(updated, %{@friday => "inherit"}, %{})
    assert Kitchen.meal_mode(reset, @holiday, @friday) == "15"
  end

  test "an override can mask an unavailable routine and clearing it must not drop a dish" do
    body = kitchen([@week, @next])
    recipes = Map.take(@recipes, ["free"])
    weekly = %{@friday => "5"}
    exception = %{@friday => "free"}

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
      {0, "lunch"} => "5",
      {2, "lunch"} => "5",
      @friday => "5",
      {4, "dinner"} => "5"
    }

    assert {:ok, next} = schedule(body, changes, %{@friday => "cook", {4, "dinner"} => "free"})
    assert next["weeks"][past] == body["weeks"][past]
    assert Kitchen.meals(next, @week)["0-lunch"] == @meal
    assert Kitchen.meals(next, @week)["2-lunch"]["id"] == "5"

    assert Map.take(Kitchen.meals(next, @holiday), ["4-lunch", "4-dinner"]) ==
             Kitchen.meals(body, @holiday)

    assert Kitchen.exceptions(next, @holiday) == %{}
    assert Kitchen.meals(next, @next)["4-dinner"]["id"] == "5"
    assert next["stock"] == body["stock"]

    assert {:ok, retro} =
             Kitchen.schedule(next, past, @foods, @recipes, %{}, %{@friday => "free"}, @today)

    assert Kitchen.exceptions(retro, past) == %{@friday => "free"}
    assert Map.delete(retro["weeks"], past) == Map.delete(next["weeks"], past)
  end

  test "normal swaps, day and week selections do not freeze an inherited time" do
    body = kitchen([@week])

    assert {:ok, swap} =
             Kitchen.generate(body, @week, @foods, @recipes, {:swap, @friday, "15", false})

    assert Kitchen.exceptions(swap, @week) == %{}

    assert {:ok, day} =
             Kitchen.generate(swap, @week, @foods, @recipes, {:days, %{4 => "15"}})

    assert Kitchen.exceptions(day, @week) == %{}
    assert {:ok, week} = Kitchen.generate(day, @week, @foods, @recipes, {:week, "15"})
    assert Kitchen.exceptions(week, @week) == %{}
    assert {:ok, changed} = schedule(week, %{@friday => "free"}, %{})
    assert Kitchen.meal_mode(changed, @week, @friday) == "free"
    # More time does not throw away a dish that is already chosen.
    assert Kitchen.meals(changed, @week) == Kitchen.meals(week, @week)
  end

  test "a new habit does not rewrite the days already gone" do
    body = kitchen(["2026-12-14", @week, @holiday])
    monday = {0, "lunch"}

    assert {:ok, next} = schedule(body, %{monday => "skip", @friday => "skip"}, %{})
    # Wednesday is today: Monday is gone, Friday is still to come.
    assert Kitchen.meal_mode(next, "2026-12-14", monday) == "15"
    assert Kitchen.meal_mode(next, "2026-12-14", @friday) == "15"
    assert Kitchen.meal_mode(next, @week, monday) == "15"
    assert Kitchen.meal_mode(next, @week, @friday) == "skip"
    assert Kitchen.meal_mode(next, @holiday, monday) == "skip"

    # Going back changes the days to come alone.
    assert {:ok, back} = schedule(next, %{monday => "15", @friday => "15"}, %{})
    assert Kitchen.exceptions(back, @holiday) == %{}
    assert Kitchen.meal_mode(back, "2026-12-14", monday) == "15"

    # «Ogni giorno» written from a day of this week, with a Monday out.
    out = put_in(body, ["weeks", @week, "modes"], %{"0-lunch" => "out", "4-lunch" => "out"})
    every = fn value -> Map.new(0..6, &{{&1, "lunch"}, value}) end

    assert {:ok, next} =
             Kitchen.schedule(
               out,
               @week,
               @foods,
               @recipes,
               every.("skip"),
               every.("inherit"),
               @today
             )

    assert for(day <- 0..6, do: Kitchen.meal_mode(next, @week, {day, "lunch"})) ==
             ~w(out 15 skip skip skip skip skip)
  end
end
