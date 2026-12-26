defmodule Dispensa.InventionSavedRecipeTest do
  use ExUnit.Case, async: true
  import Dispensa.InventionFixtures, only: [meal: 0, meal: 2, curated_meal: 2]
  alias Dispensa.{Invention, Kitchen, Tools}

  @today ~D[2026-12-23]

  defp composed(meal) do
    slot = meal.slot
    week = Kitchen.week_id(@today)
    key = Kitchen.key({Date.day_of_week(@today) - 1, slot})
    recipes = Kitchen.catalog("recipes")
    found = Kitchen.ideas(meal.body, week, key, meal.foods, recipes, @today, count: 60)
    {meal, for(%{recipe: r} <- found, is_binary(r["template"]), do: r)}
  end

  test "a dish saved before the other meals existed stays at lunch and dinner" do
    dish = %{
      "id" => "my-vecchio",
      "name" => "Vecchio",
      "style" => "goloso",
      "items" => %{"sedanini" => 60, "tofu-affumicato" => 180},
      "seasoning" => [],
      "steps" => ["Cuoci."],
      "minutes" => 12
    }

    # The conversations of before have no meal in their dishes.
    assert Invention.recipe(dish)["slots"] == ~w(lunch dinner)
    {:ok, body} = Invention.save(meal().body, dish, @today)
    # The oldest recipes have no mark either.
    old = update_in(body, ["recipes", "my-vecchio"], &Map.delete(&1, "invented"))

    for body <- [body, old] do
      assert [%{"slots" => ~w(lunch dinner)}] = Invention.saved_dishes(body, "dinner")
      assert Invention.saved_dishes(body, "breakfast") == []
      assert Invention.saved_dishes(body, "snack") == []
      {recipes, votes} = Invention.liked(body)
      assert recipes["my-vecchio"]["slots"] == ~w(lunch dinner)
      assert votes == %{"my-vecchio" => 4}
    end
  end

  test "a dish composed by the app is saved for later without a request" do
    ask = %{home: false, with: [], query: ""}

    for slot <- ~w(breakfast lunch snack dinner) do
      {meal, recipes} = composed(curated_meal(%{}, slot))
      [recipe | _] = recipes
      id = recipe["id"]
      serving = Map.new(recipe["items"], fn {food, qty} -> {food, qty + 1} end)
      shown = Map.put(recipe, "serving", serving)
      assert {:ok, body} = Invention.save_recipe(meal.body, shown, "Perché è cremoso.", @today)

      # The menu does not change, and saving again does not either.
      assert Map.delete(body, "recipes") == Map.delete(meal.body, "recipes")
      assert Invention.save_recipe(body, shown, "Altro.", Date.add(@today, 1)) == {:ok, body}
      assert Kitchen.prune_dynamic_recipes(body) == body

      assert [%{"id" => ^id, "why" => "Perché è cremoso.", "items" => ^serving}] =
               Invention.saved_dishes(body, slot)

      # It counts as «Spesso», once, and is served only at its meals.
      {liked, votes} = Invention.liked(body)
      assert votes == %{id => 4}
      if recipe["template"] == "piatto", do: assert(liked == %{}), else: assert(liked[id])
      for {_, r} <- liked, do: assert(r["slots"] == recipe["slots"])

      found = Dispensa.Offers.find(body, @today, slot, meal.foods, %{}, @today, ask)
      assert [%{meal: %{"id" => ^id, "items" => ^serving}}] = found.saved
      same = Enum.sort(Map.keys(recipe["items"]))

      for {list, offers} <- found, list != :saved, %{recipe: r} <- offers do
        refute r["id"] == id
        refute Enum.sort(Map.keys(r["items"])) == same
      end

      gone = Invention.unsave(body, id)
      refute is_map_key(gone["recipes"], id)
      # A meal that has it keeps the recipe, without the mark.
      dish = %{"id" => id, "items" => serving}
      week = %{"meals" => %{}, "modes" => %{}, "seed" => 1}
      eaten = put_in(body, ["weeks", Kitchen.week_id(@today)], week)
      eaten = Kitchen.put_meal(eaten, @today, slot, dish, body["recipes"])
      kept = eaten |> Invention.unsave(id) |> Kitchen.prune_dynamic_recipes()
      assert is_map_key(kept["recipes"], id)
      assert Invention.saved(kept) == %{}
    end

    refute_received {:request, _, _, _, _}
  end

  test "saving a composed dish has the limits of the others" do
    {meal, [recipe | _]} = composed(curated_meal(%{}, "snack"))
    many = Map.new(1..60, &{"r#{&1}", %{"saved" => "2026-12-01"}})
    full = %{meal.body | "recipes" => many}
    assert {:error, message} = Invention.save_recipe(full, recipe, nil, @today)
    assert message =~ "60 piatti"
    # One that is already there is not a new one.
    there = put_in(full, ["recipes", recipe["id"]], Map.put(recipe, "saved", "2026-12-01"))
    assert Invention.save_recipe(there, recipe, nil, @today) == {:ok, there}

    for broken <- [
          %{},
          Map.delete(recipe, "id"),
          %{recipe | "slots" => []},
          %{recipe | "slots" => ["midnight"]},
          %{recipe | "items" => %{}},
          %{recipe | "items" => %{"banana" => -1}},
          Map.put(recipe, "serving", %{"banana" => 1, "x" => 2})
        ],
        do: assert({:error, _} = Invention.save_recipe(meal.body, broken, nil, @today))
  end

  test "a saved dish of the generator is never twice in a week of menus" do
    Dispensa.TestOptions.put(Dispensa.Menu, steps: 15_000)
    week = "2027-01-11"

    for slot <- ~w(dinner snack) do
      {meal, [recipe | _]} = composed(meal(%{}, slot))
      {:ok, body} = Invention.save_recipe(meal.body, recipe, nil, @today)
      body = put_in(body, ["weeks", week], %{"meals" => %{}, "modes" => %{}, "seed" => 1})
      recipes = Kitchen.catalog("recipes")
      body = Kitchen.fill_missing(body, week, meal.foods, recipes, ~D[2027-01-11])
      same = Enum.sort(Map.keys(recipe["items"]))

      ids =
        for {key, m} <- Kitchen.meals(body, week),
            items = Kitchen.items(m, Map.merge(recipes, body["recipes"])),
            Enum.sort(Map.keys(items)) == same do
          refute slot == "snack" and not String.ends_with?(key, "snack")
          m["id"]
        end

      # The same dish has one name in the calendar, however often it comes.
      assert length(Enum.uniq(ids)) <= 1
      assert is_binary(body["recipes"][recipe["id"]]["saved"])
    end
  end

  test "a cream comes back in the week with a blender and enough time, once" do
    Dispensa.TestOptions.put(Dispensa.Menu, steps: 15_000)
    week = "2027-01-11"
    monday = ~D[2027-01-11]
    recipes = Kitchen.catalog("recipes")
    meal = curated_meal(%{"stock" => %{}}, "snack")
    has = &Tools.put(&1, "frullatore", true)
    empty = %{"meals" => %{}, "modes" => %{}, "seed" => 1}
    body = put_in(meal.body, ["weeks", week], empty)
    options = [count: :all, minutes: :any]
    found = Kitchen.ideas(has.(body), week, "3-snack", meal.foods, recipes, monday, options)
    %{recipe: cream} = Enum.find(found, &(&1.recipe["template"] == "crema-cacao"))
    id = cream["id"]
    {:ok, saved} = Invention.save_recipe(body, cream, nil, @today)

    voted = body |> put_in(["recipes", id], cream) |> put_in(["recipe_ratings", id], 5)

    creams = fn body, minutes, seed ->
      times = Map.new(0..6, &{"#{&1}-snack", minutes})

      body =
        body
        |> Map.update("weekly_modes", times, &Map.merge(&1, times))
        |> put_in(["weeks", week, "seed"], seed)
        |> Kitchen.fill_missing(week, meal.foods, recipes, monday)

      meals = Kitchen.meals(body, week)
      assert map_size(meals) == 28

      for {_, m} <- meals, Kitchen.recipe(m, body["recipes"])["template"] == "crema-cacao", do: m
    end

    # Nobody said that the blender is there, and nobody is asked by a menu.
    loved = put_in(saved, ["recipe_ratings", id], 5)
    for body <- [saved, loved, voted], do: assert(creams.(body, "15", 1) == [])

    for seed <- 1..2, body <- [voted, loved], do: assert([_] = creams.(has.(body), "15", seed))

    # Ten minutes of work do not fit a snack of five.
    assert creams.(has.(voted), "5", 1) == []
  end

  test "a saved idea is not three dinners of a week" do
    Dispensa.TestOptions.put(Dispensa.Menu, steps: 15_000)
    {week, monday} = {"2027-01-11", ~D[2027-01-11]}
    recipes = Kitchen.catalog("recipes")
    meal = meal(%{"stock" => %{}}, "dinner")
    body = put_in(meal.body, ["weeks", week], %{"meals" => %{}, "modes" => %{}, "seed" => 2})
    found = Kitchen.ideas(body, week, "3-dinner", meal.foods, recipes, monday, count: :all)
    idea = "idea-cotolette-lenticchie-pomodoro"
    %{recipe: recipe} = Enum.find(found, &(&1.recipe["template"] == idea))
    {:ok, body} = Invention.save_recipe(body, recipe, nil, @today)
    body = Kitchen.fill_missing(body, week, meal.foods, recipes, monday)

    served =
      for {key, m} <- Kitchen.meals(body, week),
          Kitchen.recipe(m, body["recipes"])["template"] == idea,
          do: key

    assert length(served) <= 1
  end
end
