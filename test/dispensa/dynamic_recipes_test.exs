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
          %{"ingredients" => "Soia, acqua e ..."},
          %{"ingredients" => "Soia, elenco incompleto"},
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

    hidden = put_in(mango, ["oats", "ingredients"], "Avena, gocce di cioccolato fondente")
    assert DynamicRecipes.candidates(hidden, b) == %{}
    hidden = put_in(foods, ["new", "ingredients"], "Soia, mango, mirtilli")

    assert DynamicRecipes.candidates(put_in(hidden, ["oats", "ingredients"], "Avena, caffè"), b) ==
             %{}
  end

  test "a confirmed target can favour a better protein match within a label, while respecting votes",
       %{foods: foods, b: b} do
    richer = food("other", "Granola bio", "Avena, soia", [450, 24, 45, 19])
    foods = Map.put(foods, "other", richer)

    preferred = fn body ->
      [dish] = Map.values(DynamicRecipes.candidates(foods, body))
      dish["items"]
    end

    assert preferred.(b)["oats"]
    target = put_in(b, ["targets", "set"], true)
    assert preferred.(target)["other"]
    assert preferred.(put_in(target, ["ratings", "other"], 1))["oats"]
    assert preferred.(put_in(target, ["stock", "oats"], 65))["oats"]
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

    assert {:ok, adjusted} =
             Kitchen.generate(put_in(b, ["stock", "oats"], 64), @week, foods, %{}, swap)

    assert Kitchen.meals(adjusted, @week)["0-breakfast"]["items"]["oats"] == 64

    # 45 g cannot cover the 65 g cereal base, but can top a fruit cup.
    assert {:ok, bowl} =
             Kitchen.generate(put_in(b, ["stock", "oats"], 45), @week, foods, %{}, swap)

    meal = Kitchen.meals(bowl, @week)["0-breakfast"]
    assert bowl["recipes"][meal["id"]]["template"] == "coppa-frutta"
    assert meal["items"] == %{"new" => 200, "fresh" => 100, "oats" => 42}
    assert bowl["stock"]["oats"] == 45
    assert Kitchen.toggle_done(bowl, @week, "0-breakfast", bowl["recipes"])["stock"]["oats"] == 3

    assert {:error, _} =
             Kitchen.generate(put_in(b, ["stock", "oats"], 29), @week, foods, %{}, swap)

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

  test "the two original v1 families keep their pre-extension recipe IDs and saved votes", %{b: b} do
    foods = Kitchen.catalog("catalog")

    originals = [
      {"auto-yogurt-v1-5tuRT8BA3SzQQBJ_koSKUNZmKziCvkAOQl3gSAgNIc0",
       ~w(kr-granola-d-avena-crunchy-bio-1-kg lamponi tg-alpro-soia-fermentata-al-mango)},
      {"auto-bowl-v1-3X4-xWJhZXNdSNUV9fJBCQeQoDYPrBCp51e9BxH7WhY",
       ~w(es-412795 kr-hummus-di-ceci-bio-380-g pomodorini tg-valfrutta-quinoa-bianca-e-rossa-al-vapore)}
    ]

    for {id, ids} <- originals do
      available = Map.take(foods, ids)
      assert [^id] = Map.keys(DynamicRecipes.candidates(available, b))
      rejected = put_in(b, ["recipe_ratings", id], 1)
      {:ok, planned} = Kitchen.generate(rejected, @week, available, %{})
      assert Kitchen.meals(planned, @week) == %{}
    end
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

  test "a stocked bowl can omit the topping, and an instant week combines curated and new dishes",
       %{b: b} do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    b = put_in(b, ["stores"], %{"strict" => true, "preferred" => ~w(Lidl Tigros Esselunga)})
    {:ok, planned} = Kitchen.generate(b, @week, foods, recipes, {:week, "instant"})
    assert map_size(Kitchen.meals(planned, @week)) == 28

    families = MapSet.new(Map.values(planned["recipes"]), & &1["template"])
    assert Enum.any?(~w(yogurt pane-frutta), &MapSet.member?(families, &1))
    assert Enum.any?(~w(bowl insalata-farro panino-edamame), &MapSet.member?(families, &1))

    assert MapSet.subset?(
             families,
             MapSet.new(
               ~w(yogurt bowl pane-frutta tartine insalata-farro insalata-cereali panino-edamame crema-legumi gallette riso-mais)
             )
           )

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

  test "popular but incompatible cereals cannot hide the only breakfast when filling a gap",
       %{foods: foods, b: b} do
    mango = put_in(foods, ["new", "name"], "Soia fermentata al mango")

    catalogue =
      for i <- 1..8, into: mango do
        id = "cocoa-#{i}"

        {id,
         Map.merge(foods["oats"], %{
           "id" => id,
           "name" => "Granola al cacao #{i}",
           "added_at" => i
         })}
      end

    b = put_in(b, ["weeks", @week], %{"seed" => 1, "meals" => %{}, "modes" => %{}})
    today = ~D[2026-12-27]
    next = Kitchen.fill_missing(b, @week, catalogue, %{}, today)
    assert %{"6-breakfast" => meal} = Kitchen.meals(next, @week)
    assert Kitchen.items(meal, next["recipes"]) == %{"new" => 200, "oats" => 65, "fresh" => 100}
    assert Kitchen.fill_missing(next, @week, catalogue, %{}, today) == next
  end

  test "stock-only checks a confirmed expiry against the selected day and the current date",
       %{foods: foods, b: b} do
    change = %{"after" => 200, "unit" => "g", "expiry" => @week}

    b =
      b
      |> Map.put("stock", %{"new" => 200, "oats" => 65, "fresh" => 100})
      |> Map.put("imports", %{"test" => %{"changes" => %{"new" => change}}})

    monday = {:swap, {0, "breakfast"}, "instant", true}
    tuesday = {:swap, {1, "breakfast"}, "instant", true}
    assert {:ok, first} = Kitchen.generate(b, @week, foods, %{}, monday, ~D[2026-12-21])
    assert Kitchen.sum(Kitchen.meals(first, @week), first["recipes"])["new"] == 200

    # After expiry the apple and granola still work together. Neither
    # choosing the yogurt explicitly nor removing the apple can use it.
    assert {:ok, later} = Kitchen.generate(b, @week, foods, %{}, tuesday, ~D[2026-12-21])

    assert Kitchen.sum(Kitchen.meals(later, @week), later["recipes"]) == %{
             "fresh" => 100,
             "oats" => 55
           }

    assert later["stock"] == b["stock"]
    forced = {{1, "breakfast"}, "instant", [], "new"}

    assert {:error, :unavailable} =
             Kitchen.stock_meal(b, @week, foods, %{}, forced, ~D[2026-12-21])

    without_apple = update_in(b, ["stock"], &Map.delete(&1, "fresh"))

    assert {:error, _} =
             Kitchen.generate(without_apple, @week, foods, %{}, tuesday, ~D[2026-12-21])

    assert {:error, _} = Kitchen.generate(b, @week, foods, %{}, monday, ~D[2026-12-22])
    # A fresh purchase remains possible in a normal swap.
    assert {:ok, _} =
             Kitchen.generate(b, @week, foods, %{}, put_elem(tuesday, 3, false), ~D[2026-12-21])
  end

  test "same-name products compete on confirmed whole-pack cost, then stock and expiry before truncation",
       %{foods: foods, b: b} do
    alternatives =
      for i <- 1..8, into: foods do
        id = "alternate-#{i}"
        {id, Map.merge(foods["oats"], %{"id" => id, "pack" => 1000, "added_at" => i})}
      end

    # The larger box is cheaper per gram but more costly at checkout.
    receipt = %{
      "currency" => "EUR",
      "date" => @week,
      "total_cents" => 600,
      "lines" => [
        %{"key" => "a", "paid_cents" => 200, "packages" => 1},
        %{"key" => "b", "paid_cents" => 400, "packages" => 1}
      ]
    }

    entry = %{
      "receipt" => receipt,
      "links" => %{"a" => "oats", "b" => "alternate-8"},
      "price_basis" => %{
        "a" => %{"pack" => 400, "unit" => "g"},
        "b" => %{"pack" => 1000, "unit" => "g"}
      }
    }

    b = Map.put(b, "imports", %{"sample" => entry})
    {:ok, budget} = Dispensa.Costs.set_budget(b, "8")

    pick = fn body ->
      {:ok, next} =
        Kitchen.generate(
          body,
          @week,
          alternatives,
          %{},
          {:swap, {1, "breakfast"}, "instant", false},
          ~D[2026-12-21]
        )

      assert body["stock"] == next["stock"]
      Kitchen.meals(next, @week)["1-breakfast"]["items"]
    end

    assert pick.(b)["alternate-8"]
    assert pick.(budget)["oats"]
    assert pick.(put_in(budget, ["ratings", "oats"], 1))["alternate-8"]
    assert pick.(put_in(budget, ["stock", "alternate-3"], 65))["alternate-3"]
    stock = Map.new(alternatives, fn {id, _} -> {id, 1000} end)
    stocked = Map.put(b, "stock", stock)
    change = %{"after" => 1000, "unit" => "g", "expiry" => "2026-12-22"}
    urgent = put_in(stocked, ["imports", "sample", "changes"], %{"alternate-1" => change})
    assert pick.(urgent)["alternate-1"]
    assert pick.(put_in(urgent, ["stock", "alternate-1"], 999))["alternate-8"]

    assert pick.(put_in(urgent, ["imports", "sample", "changes", "alternate-1", "expiry"], @week))[
             "alternate-8"
           ]
  end

  test "a second pack with the same label is kept for swaps and variant votes", %{
    foods: foods,
    b: b
  } do
    foods = Map.put(foods, "other", Map.put(foods["oats"], "id", "other"))
    [original] = Map.values(DynamicRecipes.candidates(foods, b))
    assert original["items"]["oats"]
    rejected = put_in(b, ["recipe_ratings", original["id"]], 1)
    [alternate] = Map.values(DynamicRecipes.candidates(foods, rejected))
    assert alternate["items"]["other"]
    assert alternate["name"] == original["name"]
    refute alternate["id"] == original["id"]
    {:ok, planned} = Kitchen.generate(b, @week, foods, %{})
    assert Kitchen.meals(planned, @week)["0-breakfast"]["id"] == original["id"]
    swap = {:swap, {0, "breakfast"}, "instant", false}
    {:ok, next} = Kitchen.generate(planned, @week, foods, %{}, swap)
    assert Kitchen.meals(next, @week)["0-breakfast"]["id"] == alternate["id"]
  end

  test "excluded flavours cannot crowd an eligible second pack out of a breakfast", %{
    foods: foods,
    b: b
  } do
    available = Map.put(foods, "other", Map.put(foods["oats"], "id", "other"))
    [original] = Map.keys(DynamicRecipes.candidates(available, b))
    b = put_in(b, ["recipe_ratings", original], 1)

    {catalog, b} =
      Enum.reduce(1..5, {available, b}, fn i, {catalog, b} ->
        id = "unwanted-#{i}"
        f = Map.merge(foods["oats"], %{"id" => id, "name" => "Granola ai semi #{i}"})
        {Map.put(catalog, id, f), put_in(b, ["ratings", id], 1)}
      end)

    {:ok, planned} = Kitchen.generate(b, @week, catalog, %{})
    assert map_size(Kitchen.meals(planned, @week)) == 7
    assert Kitchen.sum(Kitchen.meals(planned, @week), %{})["other"] == 7 * 65
  end

  test "a rounded-down portion can use a smaller stock even if identical packs are outside the shortlist",
       %{foods: foods, b: b} do
    b =
      b
      |> put_in(["targets", "set"], true)
      |> put_in(["targets", "kcal"], 1500)
      |> Map.put("stock", %{"oats" => 46, "new" => 140, "fresh" => 70})

    foods =
      for i <- 1..10, into: foods do
        id = "other-#{i}"
        {id, Map.merge(foods["oats"], %{"id" => id, "added_at" => i})}
      end

    {:ok, next} =
      Kitchen.generate(b, @week, foods, %{}, {:swap, {0, "breakfast"}, "instant", true})

    assert Kitchen.meals(next, @week)["0-breakfast"]["items"] == b["stock"]
  end
end
