defmodule Dispensa.RulesMenuTest do
  use ExUnit.Case, async: true
  import Dispensa.RulesFixtures

  alias Dispensa.{Kitchen, Kitchens, Rules, Trials}

  @today ~D[2027-01-11]
  @week "2027-01-11"

  setup_all do: menu_context()
  setup do: Ecto.Adapters.SQL.Sandbox.checkout(Dispensa.Repo)

  describe "the menus" do
    test "are the same without rules, and with rules that have no effect", ctx do
      %{curated: foods, recipes: recipes} = ctx
      base = composed(kitchen(), foods, recipes)["weeks"]
      guess = %{"id" => "g1", "about" => "tofu", "feel" => "less", "from" => "guess"}
      ended = rule(kitchen(), "tofu", "never")["rules"] |> Enum.map(&%{&1 | "on" => false})

      over = [
        %{
          "id" => "p",
          "about" => "tofu",
          "feel" => "pause",
          "until" => "2027-01-10",
          "from" => "you",
          "on" => true
        }
      ]

      for rules <- [[], ended, over, Rules.refuse(kitchen(), guess, @today)["rules"]] do
        body = Map.put(kitchen(), "rules", rules)
        assert composed(body, foods, recipes)["weeks"] == base
      end

      # A question nobody answered is written nowhere.
      assert Rules.guesses(kitchen(), recipes, foods, @today) == []
    end

    test "never serve what is excluded, in any meal", %{foods: foods, recipes: recipes} do
      body =
        kitchen()
        |> rule("tofu", "never", %{"form" => "cubetti"})
        |> rule("pasta", "never", %{"slot" => "dinner"})

      rules = Rules.active(body, @today)

      for seed <- 1..3, body = composed(body, foods, recipes, seed) do
        assert map_size(Kitchen.meals(body, @week)) == 28

        for {key, recipe, items} <- dishes(body, recipes) do
          slot = key |> String.split("-") |> List.last()
          assert {:ok, _, _} = Rules.verdict(rules, recipe, items, slot, foods), recipe["name"]
        end
      end
    end

    test "a second portion respects the lunch it becomes", %{foods: foods, recipes: recipes} do
      body =
        Kitchen.initial()
        |> Kitchens.planned(%{"double_dinner" => true}, @today)
        |> rule("tofu", "never", %{"slot" => "lunch"})
        |> composed(foods, recipes)

      rules = Rules.active(body, @today)

      for {key, recipe, items} <- dishes(body, recipes),
          String.ends_with?(key, "lunch"),
          do: assert({:ok, _, _} = Rules.verdict(rules, recipe, items, "lunch", foods))
    end

    test "a pause ends inside the week", %{foods: foods, recipes: recipes} do
      body = kitchen() |> rule("verdura", "pause", %{"until" => "2027-01-13"})
      body = composed(body, foods, recipes)

      for {key, recipe, items} <- dishes(body, recipes) do
        day = Date.add(@today, String.to_integer(String.first(key)))
        slot = key |> String.split("-") |> List.last()
        refute Rules.refuses?(body, recipe, items, {day, slot}, foods)
      end

      # Check the same vegetable through the meal search on both sides
      # of the expiry date, regardless of which meals won the weekly ranking.
      requested = [with: [MapSet.new(["pomodorini"])], count: 1, same: true]

      assert Kitchen.ideas(body, @week, "0-lunch", foods, recipes, @today, requested) == []
      assert [idea] = Kitchen.ideas(body, @week, "6-lunch", foods, recipes, @today, requested)
      assert Kitchen.items(idea.meal, %{idea.recipe["id"] => idea.recipe})["pomodorini"] > 0
    end
  end

  describe "the meals already there" do
    test "a refusal takes away only what is still to eat", %{
      foods: foods,
      recipes: recipes,
      menu: menu
    } do
      today = ~D[2027-01-13]
      known = &Map.merge(recipes, &1["recipes"])
      body = menu
      body = Kitchen.toggle_done(body, @week, "2-lunch", known.(body))
      body = Kitchen.pin(body, @week, "3-lunch", true)
      body = rule(body, "tofu", "never")
      next = Kitchen.drop_refused(body, recipes, foods, today)

      meals = Kitchen.meals(next, @week)
      for key <- ~w(0-lunch 1-lunch 2-lunch 3-lunch 4-dinner 4-snack), do: assert(meals[key])
      for key <- ~w(4-lunch 5-lunch 6-lunch), do: refute(meals[key])

      # And it is composed again, without that food.
      again = Kitchen.fill_missing(next, @week, foods, recipes, today)

      refute Rules.refuses?(
               body,
               %{},
               Kitchen.meals(again, @week)["5-lunch"]["items"],
               {today, "lunch"},
               foods
             )
    end

    test "a pause leaves the meals after it, a taste that only weighs leaves all", ctx do
      %{foods: foods, recipes: recipes} = ctx
      paused = rule(ctx.menu, "tofu", "pause", %{"until" => "2027-01-14"})
      meals = paused |> Kitchen.drop_refused(recipes, foods, @today) |> Kitchen.meals(@week)
      refute meals["3-lunch"]
      assert meals["4-lunch"]

      soft = rule(ctx.menu, "tofu", "less")
      assert Kitchen.drop_refused(soft, recipes, foods, @today) == soft
    end

    test "a second portion already cooked stays, one to cook goes with its dinner", ctx do
      %{foods: foods, recipes: recipes} = ctx
      known = Map.merge(recipes, ctx.menu["recipes"])
      {:ok, body} = Kitchen.double(ctx.menu, @today, "dinner", known, true)
      body = put_in(body, ["weeks", @week, "meals", "1-lunch", "pin"], false)
      body = rule(body, "tempeh", "never", %{"slot" => "lunch"})

      meals = body |> Kitchen.drop_refused(recipes, foods, @today) |> Kitchen.meals(@week)
      refute meals["0-dinner"]
      refute meals["1-lunch"]
      assert meals["1-dinner"]

      eaten = Kitchen.toggle_done(body, @week, "0-dinner", known)

      assert (eaten
              |> Kitchen.drop_refused(recipes, foods, @today)
              |> Kitchen.meals(@week))["1-lunch"]
    end
  end

  test "the minutes a plate really took keep it out of a shorter meal", ctx do
    %{foods: foods, recipes: recipes} = ctx
    past = "2026-12-28"

    lunches = fn body, seed ->
      for {key, _, items} <- body |> composed(foods, recipes, seed) |> dishes(recipes),
          key =~ "lunch",
          do: items |> Map.keys() |> Enum.sort()
    end

    # A dish voted 5 does not come back in every draw: take the first where it does.
    {seed, ids, recipe, loved} =
      Enum.find_value(1..8, fn seed ->
        body = composed(kitchen(), foods, recipes, seed)

        # A plate put together by the search, for a lunch with little time.
        {_, recipe, items} =
          Enum.find(dishes(body, recipes), fn {key, r, _} ->
            key =~ "lunch" and r["template"] == "piatto"
          end)

        ids = items |> Map.keys() |> Enum.sort()
        meal = %{"id" => recipe["id"], "items" => items}

        loved =
          body
          |> put_in(["weeks"], %{past => %{"meals" => %{"0-lunch" => meal}, "modes" => %{}}})
          |> put_in(["recipe_ratings", recipe["id"]], 5)
          |> Kitchen.toggle_done(past, "0-lunch", Map.merge(recipes, body["recipes"]))

        if ids in lunches.(loved, seed), do: {seed, ids, recipe, loved}
      end)

    known = Map.merge(recipes, loved["recipes"])

    {:ok, slow} =
      Trials.put(
        loved,
        ~D[2026-12-28],
        "lunch",
        %{"time" => "more", "minutes" => recipe["total"] + 200},
        known
      )

    assert Dispensa.Times.limit(Kitchen.meal_mode(loved, @week, {0, "lunch"}))

    refute ids in lunches.(slow, seed)
  end

  test "a kitchen knows nothing of another one", %{curated: foods, recipes: recipes, menu: menu} do
    mine = menu |> rule("tofu", "never")
    {:ok, a} = Dispensa.Repo.insert(%Kitchen{key: "user:9101", body: mine})
    {:ok, b} = Dispensa.Repo.insert(%Kitchen{key: "user:9102", body: menu})

    assert Rules.active(Dispensa.Repo.reload(a).body, @today) != []
    other = Dispensa.Repo.reload(b).body
    assert Rules.active(other, @today) == []
    assert composed(other, foods, recipes)["weeks"] == composed(menu, foods, recipes)["weeks"]
  end
end
