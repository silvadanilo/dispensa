defmodule Dispensa.NoveltySearchTest do
  @moduledoc "How much of a week is new, exercising the complete catalogue."
  use ExUnit.Case, async: true
  import Dispensa.SweetsFixtures
  alias Dispensa.{Kitchen, Novelty, Planner}

  @today ~D[2027-01-11]
  @week "2027-01-11"
  @next "2027-01-18"

  setup_all do: catalog() |> with_week()
  setup do: Ecto.Adapters.SQL.Sandbox.checkout(Dispensa.Repo)

  describe "novelty" do
    defp logged(c) do
      body = c.usual_week

      Enum.reduce(Map.keys(Kitchen.meals(body, @week)), body, fn key, body ->
        Kitchen.toggle_done(body, @week, key, Map.merge(c.recipes, body["recipes"]))
      end)
    end

    defp shares(body, c) do
      meter =
        Novelty.prepare(Map.put(body, "novelty", "usual"), c.recipes, c.foods, ~D[2027-01-18])

      known = Map.merge(c.recipes, body["recipes"])

      for {key, meal} <- Kitchen.meals(body, @next) do
        slot = key |> String.split("-") |> List.last()
        items = Kitchen.items(meal, known)
        Novelty.class(meter, Kitchen.recipe(meal, known), items, c.foods, slot)
      end
      |> Enum.frequencies()
    end

    test "without a choice, or without a history, nothing changes", c do
      assert Novelty.prepare(kitchen(), c.recipes, c.foods, @today) == nil
      new = kitchen(%{"novelty" => "usual"})
      assert Novelty.prepare(new, c.recipes, c.foods, @today) == nil
      assert composed(new, c)["weeks"] == c.usual_week["weeks"]
      assert Novelty.get(%{"novelty" => "tanto"}) == nil
      assert Novelty.put(%{"novelty" => "few"}, "") == %{}
    end

    test "a single meal to fill respects «Nessuna»", c do
      body = c |> logged() |> Novelty.put("none") |> composed(c, 5, @next)
      meter = Novelty.prepare(body, c.recipes, c.foods, ~D[2027-01-18])

      keys = ~w(0-breakfast 2-dinner 3-snack 5-lunch)

      classes =
        for {key, next} <- again(body, c, @next, keys, [1, 2]) do
          known = Map.merge(c.recipes, next["recipes"])
          meal = Kitchen.meals(next, @next)[key]
          slot = String.slice(key, 2..-1//1)
          items = Kitchen.items(meal, known)
          recipe = Kitchen.recipe(meal, known)
          Novelty.class(meter, recipe, items, c.foods, slot)
        end

      # It weighs the choice and is not a ban: over 72 draws a main meal in four is
      # not a known dish.
      assert Enum.count(classes, &(&1 == :familiar)) > length(classes) / 2
    end

    test "a diary begun this week is known from the next meal on", c do
      # The search of the app: the short one of the tests depends on chance.
      Dispensa.TestOptions.put(Dispensa.Menu, steps: 15_000)
      thursday = ~D[2027-01-14]
      known = &Map.merge(c.recipes, &1["recipes"])

      shops = %{"stores" => %{"preferred" => ["Lidl", "Esselunga"], "strict" => true}}

      begun = fn seed ->
        for day <- 0..2, slot <- Kitchen.slots(), reduce: composed(kitchen(shops), c, seed) do
          body -> Kitchen.toggle_done(body, @week, "#{day}-#{slot}", known.(body))
        end
      end

      refill = fn body ->
        body
        |> Kitchen.restart(thursday)
        |> Kitchen.fill_missing(@week, c.foods, c.recipes, thursday)
      end

      far = fn body ->
        meter = Novelty.prepare(Map.put(body, "novelty", "none"), c.recipes, c.foods, thursday)

        for {<<day, "-", slot::binary>>, meal} <- Kitchen.meals(body, @week), day >= ?3 do
          items = Kitchen.items(meal, known.(body))
          Novelty.class(meter, Kitchen.recipe(meal, known.(body)), items, c.foods, slot)
        end
        |> Enum.count(&(&1 != :familiar))
      end

      # One week alone says little: the count moves with every food added.
      {none, any} =
        for seed <- 1..3, body = begun.(seed), reduce: {0, 0} do
          {none, any} ->
            {none + far.(refill.(Map.put(body, "novelty", "none"))), any + far.(refill.(body))}
        end

      # Over twelve draws it is less than 0.2 of the count without a choice.
      assert none < any * 0.4
    end

    test "the levels change how far the week goes, and not what it is worth", c do
      body = logged(c)
      week = fn level -> body |> Novelty.put(level) |> composed(c, 5, @next) end

      energy = fn body ->
        known = Map.merge(c.recipes, body["recipes"])

        for {_, meal} <- Kitchen.meals(body, @next), reduce: 0 do
          sum -> sum + Planner.totals(c.foods, Kitchen.items(meal, known)).kcal
        end
      end

      none = week.("none")
      usual = week.("usual")
      assert shares(none, c)[:familiar] > shares(usual, c)[:familiar]
      assert Map.get(shares(usual, c), :variant, 0) >= 3
      assert_in_delta energy.(none), energy.(usual), 0.08 * energy.(usual)
    end
  end
end
