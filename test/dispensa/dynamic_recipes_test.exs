defmodule Dispensa.DynamicRecipesTest do
  use ExUnit.Case, async: true
  alias Dispensa.{DynamicRecipes, Kitchen, Planner, Portions, Stores}
  @week "2026-12-21"

  defp food(id, name, ingredients, macros) do
    [kcal, protein, carbs, fat] = macros

    %{
      "id" => id,
      "name" => name,
      "ingredients" => ingredients,
      "store" => "Lidl",
      "unit" => "g",
      "source" => "https://example.org/#{id}",
      "kcal" => kcal,
      "protein" => protein,
      "carbs" => carbs,
      "fat" => fat,
      "pack" => 400,
      "discovered" => true,
      "evidence" => "ingredients"
    }
  end

  setup do
    foods = [
      food("new", "Yogurt di soia ai mirtilli", "Soia, acqua e mirtilli", [60, 4, 5, 2.5]),
      food("oats", "Granola bio", "Avena, mandorle", [450, 10, 60, 19]),
      food("fresh", "Mela", "Mela", [52, 0.3, 12, 0.2])
    ]

    %{foods: Map.new(foods, &{&1["id"], &1}), b: Kitchen.initial()}
  end

  test "a new verified product unlocks a breakfast with actual macros and stable identity", %{
    b: b,
    foods: foods
  } do
    assert DynamicRecipes.candidates(Map.delete(foods, "new"), b) == %{}
    [dish] = Map.values(DynamicRecipes.candidates(foods, b))
    assert dish["items"] == %{"new" => 200, "oats" => 65, "fresh" => 100}
    assert dish["slots"] == ["breakfast"]
    assert dish["minutes"] == 3 and dish["total"] == 3
    assert hd(dish["steps"]) =~ "mela"
    totals = Planner.totals(foods, dish["items"])
    assert_in_delta totals.kcal, 464.5, 0.001
    assert_in_delta totals.protein, 14.8, 0.001

    {:ok, planned} = Kitchen.generate(b, @week, foods, %{})
    assert Kitchen.meals(planned, @week)["0-breakfast"]["id"] == dish["id"]
    assert planned["recipes"] == %{dish["id"] => dish}
    assert DynamicRecipes.candidates(foods, planned) == planned["recipes"]
    assert Kitchen.fill_missing(planned, @week, foods, %{}, ~D[2026-12-21]) == planned
    assert {:ok, ^planned} = Kitchen.generate(b, @week, foods, %{})
  end

  test "ambiguous, personal, unverified and incompatible products stay out", %{foods: foods, b: b} do
    for patch <- [
          %{"manual_only" => true},
          %{"vegan" => false},
          %{"requires_cooking" => true},
          %{"duplicate_of" => "other"},
          %{"unit" => "ml"},
          %{"ingredients" => "Soia e latte vaccino"},
          %{"verdict" => "review"},
          %{"verdict" => "blocked"},
          %{"source" => nil},
          %{"ingredients" => ""},
          %{"ingredients" => "Acqua"},
          %{"ingredients" => "Soia da cuocere"},
          %{"protein" => nil},
          %{"kcal" => 800},
          %{"name" => "Bevanda di soia"},
          %{"name" => "Yogurt di soia da bere"}
        ] do
      revised = Map.update!(foods, "new", &Map.merge(&1, patch))
      assert DynamicRecipes.candidates(revised, b) == %{}
    end

    assert DynamicRecipes.candidates(foods, put_in(b, ["foods", "new"], foods["new"])) == %{}
    assert DynamicRecipes.candidates(put_in(foods, ["oats", "name"], "Granola salata"), b) == %{}
    mango = put_in(foods, ["new", "name"], "Soia fermentata al mango")

    assert DynamicRecipes.candidates(put_in(mango, ["oats", "name"], "Granola al cacao"), b) ==
             %{}
  end

  test "store, time and vote exclusions explain gaps without bypassing them", %{
    foods: foods,
    b: b
  } do
    [id] = Map.keys(DynamicRecipes.candidates(foods, b))

    for {body, mode, reason} <- [
          {put_in(b, ["stores"], %{"strict" => true, "preferred" => ["Tigros"]}), "any", :stores},
          {put_in(b, ["ratings", "fresh"], 1), "instant", :ratings},
          {put_in(b, ["recipe_ratings", id], 1), "express", :ratings},
          {b, "cook", :time}
        ] do
      {:ok, planned} = Kitchen.generate(body, @week, foods, %{}, {:week, mode})
      assert Kitchen.meals(planned, @week) == %{}
      assert planned["recipes"] == %{}

      opts = %{
        stores: body["stores"],
        ratings: body["ratings"],
        recipe_ratings: body["recipe_ratings"]
      }

      assert Planner.missing_reason(
               foods,
               Map.values(DynamicRecipes.candidates(foods, body)),
               "breakfast",
               mode,
               opts
             ) == reason
    end
  end

  test "stock-only swaps check every amount and never debit until logged", %{foods: foods, b: b} do
    b = put_in(b, ["stores"], %{"strict" => true, "preferred" => ["Tigros"]})
    stock = %{"new" => 200, "oats" => 65, "fresh" => 100}
    b = Map.put(b, "stock", stock)
    swap = {:swap, {0, "breakfast"}, "instant", true}

    assert {:error, _} =
             Kitchen.generate(put_in(b, ["stock", "oats"], 64), @week, foods, %{}, swap)

    {:ok, next} = Kitchen.generate(b, @week, foods, %{}, swap)
    assert next["stock"] == stock
    logged = Kitchen.toggle_done(next, @week, "0-breakfast", next["recipes"])
    assert logged["stock"] == Map.new(stock, fn {id, _} -> {id, 0} end)
    assert Kitchen.toggle_done(logged, @week, "0-breakfast", logged["recipes"]) == next
  end

  test "locked dishes retain their instructions, portions and history when eligibility changes",
       %{foods: foods, b: b} do
    b = put_in(b, ["targets", "set"], true)
    {:ok, planned} = Kitchen.generate(b, @week, foods, %{})

    locked =
      planned
      |> put_in(["weeks", @week, "meals", "0-breakfast", "pin"], true)
      |> Kitchen.toggle_done(@week, "1-breakfast", planned["recipes"])
      |> put_in(["weekly_modes"], %{"2-breakfast" => "instant"})
      |> put_in(["weeks", @week, "modes", "2-breakfast"], "cook")

    revised = put_in(foods, ["new", "requires_cooking"], true)
    {:ok, next} = Kitchen.generate(locked, @week, revised, locked["recipes"])

    assert Kitchen.meals(next, @week) ==
             Map.take(Kitchen.meals(locked, @week), ~w(0-breakfast 1-breakfast))

    assert next["recipes"] == locked["recipes"]
    assert next["stock"] == locked["stock"]
    filled = Kitchen.fill_missing(next, @week, foods, %{}, ~D[2026-12-21])
    refute Kitchen.meals(filled, @week)["2-breakfast"]
    assert Kitchen.meals(filled, @week)["3-breakfast"]
    assert Kitchen.exceptions(filled, @week) == %{{2, "breakfast"} => "cook"}
  end

  test "the installed catalogue produces diverse bounded variants, including bowls of cooked ingredients",
       %{b: b} do
    foods = Kitchen.catalog("catalog")
    recipes = DynamicRecipes.candidates(foods, b)
    assert recipes == DynamicRecipes.candidates(foods |> Enum.reverse() |> Map.new(), b)

    for family <- ["yogurt", "bowl"] do
      dishes = Enum.filter(Map.values(recipes), &(&1["template"] == family))
      assert length(dishes) in 2..12
      assert length(Enum.uniq_by(dishes, & &1["name"])) == length(dishes)

      for r <- dishes do
        assert Planner.suggestible?(r, foods)
        assert r["mode"] == "instant"
        assert r["minutes"] in 1..5 and r["total"] >= r["minutes"]

        if family == "bowl" do
          assert r["slots"] == ["lunch", "dinner"]
          assert r["items"]["pomodorini"] == 100
          refute r["items"]["riso"]
          refute r["items"]["kr-hummus-in-polvere-bio"]
        end

        for ratio <- [0.5, 2.0],
            items <- Portions.options(r, foods, {ratio, 0.06}),
            {id, qty} <- items do
          assert qty >= 0.7 * r["items"][id] and qty <= 1.3 * r["items"][id]
        end
      end
    end

    {:ok, planned} = Kitchen.generate(b, @week, foods, %{})
    assert map_size(planned["recipes"]) < map_size(recipes)

    for {k, m} <- Kitchen.meals(planned, @week) do
      [_, slot] = String.split(k, "-", parts: 2)
      assert slot in planned["recipes"][m["id"]]["slots"]
    end

    for slot <- ~w(breakfast lunch dinner) do
      ids = for i <- 0..6, do: Kitchen.meals(planned, @week)["#{i}-#{slot}"]["id"]
      assert length(Enum.uniq(ids)) >= 3
    end
  end

  test "a stocked bowl can omit the topping, and a mixed week can select both families", %{b: b} do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    b = put_in(b, ["stores"], %{"strict" => true, "preferred" => ~w(Lidl Tigros Esselunga)})
    {:ok, planned} = Kitchen.generate(b, @week, foods, recipes, {:week, "instant"})
    assert map_size(Kitchen.meals(planned, @week)) == 28

    assert MapSet.new(Map.values(planned["recipes"]), & &1["template"]) ==
             MapSet.new(~w(yogurt bowl))

    assert Enum.any?(Kitchen.meals(planned, @week), fn {_, m} ->
             Map.has_key?(recipes, m["id"])
           end)

    stock = %{"quinoa" => 160, "ceci" => 140, "pomodorini" => 100, "hummus" => 50}
    swap = {:swap, {0, "lunch"}, "instant", true}
    {:ok, swapped} = Kitchen.generate(Map.put(b, "stock", stock), @week, foods, recipes, swap)
    assert Kitchen.sum(Kitchen.meals(swapped, @week), swapped["recipes"]) == stock
    assert swapped["stock"] == stock

    edamame = "tg-valfrutta-edamame-al-vapore"
    stocked = put_in(b, ["stock"], Map.put(stock, edamame, 100))
    dishes = DynamicRecipes.candidates(foods, stocked, true)
    assert Enum.any?(dishes, fn {_, r} -> r["items"] == stocked["stock"] end)
    vetoed = put_in(stocked, ["ratings", edamame], 1)

    refute Enum.any?(DynamicRecipes.candidates(foods, vetoed, true), fn {_, r} ->
             r["items"][edamame]
           end)
  end

  test "a new stocked, preferred cereal remains reachable in a large catalogue", %{
    foods: foods,
    b: b
  } do
    many =
      for i <- 1..100, into: foods do
        id = "oats-#{i}"
        {id, Map.merge(foods["oats"], %{"id" => id, "name" => "Granola #{i}", "added_at" => i})}
      end

    b = put_in(b, ["stock"], %{"new" => 200, "oats-90" => 65, "fresh" => 100})

    {:ok, next} =
      Kitchen.generate(b, @week, many, %{}, {:swap, {0, "breakfast"}, "instant", true})

    selected = Kitchen.sum(Kitchen.meals(next, @week), next["recipes"])
    assert selected == b["stock"]
    assert Stores.outside_items(selected, many, ["Lidl"]) == []
  end
end
