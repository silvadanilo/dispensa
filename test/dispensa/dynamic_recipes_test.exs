defmodule Dispensa.DynamicRecipesTest do
  use ExUnit.Case, async: true
  alias Dispensa.{DynamicRecipes, Kitchen, Planner, Portions, Stores}
  @week "2026-12-21"

  test "store annotations preserve roles and use the updated card" do
    alias Dispensa.DynamicRecipes.Ingredients

    [{role, [{food, label} | _]} | _] =
      Ingredients.group(Kitchen.catalog("catalog"), %{}) |> Map.to_list()

    id = food["id"]
    updated = Map.put(food, "store", "Nuovo negozio")
    assert Dispensa.Catalog.same_label?(updated, food)
    assert Ingredients.group(%{id => updated}, %{})[role] == [{updated, label}]
    assert Ingredients.group(%{id => updated}, %{id => updated}) == %{}
    changed = Map.put(updated, "ingredients", nil)
    refute Dispensa.Catalog.same_label?(changed, food)
    assert Ingredients.group(%{id => changed}, %{}) == %{}
  end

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

  test "compact groups restore cards in order and exclude personal overrides in both modes" do
    alias Dispensa.DynamicRecipes.Ingredients
    foods = Kitchen.catalog("catalog")

    for pantry <- [false, true] do
      groups = Ingredients.group(foods, %{}, pantry)
      {_, [{food, _} | _]} = Enum.at(groups, 0)
      id = food["id"]

      expected =
        for {role, list} <- groups,
            rest = Enum.reject(list, fn {f, _} -> f["id"] == id end),
            rest != [],
            into: %{},
            do: {role, rest}

      assert Ingredients.group(foods, %{id => food}, pantry) === expected
      assert Ingredients.group(Map.put(foods, id, %{}), %{id => food}, pantry) === expected
      for {_, entries} <- groups, {f, _} <- entries, do: assert(foods[f["id"]] === f)
    end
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

    # In the weekly menu the same three products make a breakfast by pieces.
    {:ok, planned} = Kitchen.generate(b, @week, foods, %{})
    meal = Kitchen.meals(planned, @week)["0-breakfast"]
    assert Enum.sort(Map.keys(meal["items"])) == ~w(fresh new oats)
    recipe = planned["recipes"][meal["id"]]
    assert recipe["slots"] == ["breakfast"] and recipe["total"] <= 5
    served = for {_, m} <- Kitchen.meals(planned, @week), uniq: true, do: m["id"]
    assert Enum.sort(Map.keys(planned["recipes"])) == Enum.sort(served)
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

  test "the selected snack brand supplies its own whole serving", %{foods: foods} do
    a = food("a", "Barretta al cacao", "Avena, mandorle, cacao", [400, 20, 62, 8])
    b = %{a | "id" => "b", "carbs" => 42, "fat" => 17}
    a = Map.merge(a, %{"brand" => "Marca A", "pack" => 45})
    b = Map.merge(b, %{"brand" => "Marca B", "pack" => 60})
    foods = %{"a" => a, "b" => b, "fresh" => foods["fresh"]}

    bars = fn carbs, fat ->
      opts = %{
        requested: [{0, "snack"}],
        targets: %{
          "set" => true,
          "kcal" => 2000,
          "protein" => 100,
          "carbs" => carbs,
          "fat" => fat
        }
      }

      for {_, %{"template" => "spuntino-barretta-frutta", "items" => items}} <-
            Dispensa.Breakfasts.candidates(foods, opts),
          do: Map.take(items, ["a", "b"])
    end

    assert bars.(310, 40) == [%{"a" => 45}]
    assert bars.(210, 85) == [%{"b" => 60}]
  end

  test "among equivalent brands keep the usual pack unless a real saving, vote or stock wins",
       %{foods: foods, b: b} do
    large = %{foods["oats"] | "id" => "large", "pack" => 800}
    foods = Map.put(foods, "large", large)

    choose = fn body, paid, familiar, seed ->
      prices = %{"oats" => %{paid: 200, quantity: 400}, "large" => %{paid: paid, quantity: 800}}
      opts = %{seed: seed, unit_prices: prices, familiar: MapSet.new(familiar)}
      [recipe] = Map.values(DynamicRecipes.candidates(foods, body, false, opts))
      recipe["items"]
    end

    for seed <- 1..5 do
      assert choose.(b, 390, [], seed)["large"]
      assert choose.(b, 390, ["oats"], seed)["oats"]
      assert choose.(b, 340, ["oats"], seed)["large"]
      assert choose.(put_in(b, ["ratings", "oats"], 5), 300, [], seed)["oats"]
      assert choose.(put_in(b, ["ratings", "large"], 1), 300, [], seed)["oats"]
      assert choose.(put_in(b, ["stock", "oats"], 65), 300, [], seed)["oats"]
    end
  end

  test "a personal hummus wins among classics, leaving another flavour to choose", %{b: b} do
    foods = Map.take(Kitchen.catalog("catalog"), ~w(pane pomodorini))

    products =
      for {id, name} <- [
            {"a", "Hummus di ceci"},
            {"b", "Hummus classico"},
            {"c", "Hummus con barbabietola"}
          ],
          into: foods do
        {id, food(id, name, "Ceci, sesamo, acqua, sale", [220, 8, 11, 16])}
      end

    for seed <- 1..3 do
      votes = put_in(b, ["ratings", "b"], 5)

      selected =
        for {_, %{"template" => "tartine", "items" => items}} <-
              DynamicRecipes.candidates(products, votes, false, %{seed: seed}),
            id <- Map.keys(items),
            id in ~w(a b c),
            do: id

      assert Enum.sort(selected) == ["b", "c"]
    end
  end

  test "shops and votes are never bypassed to fill a meal", %{foods: foods, b: b} do
    {:ok, planned} = Kitchen.generate(b, @week, foods, %{})
    %{"id" => id} = Kitchen.meals(planned, @week)["0-breakfast"]

    elsewhere = put_in(b, ["stores"], %{"strict" => true, "preferred" => ["Tigros"]})
    {:ok, empty} = Kitchen.generate(elsewhere, @week, foods, %{})
    assert Kitchen.meals(empty, @week) == %{}
    assert empty["recipes"] == %{}

    {:ok, without} = Kitchen.generate(put_in(b, ["ratings", "fresh"], 1), @week, foods, %{})
    assert Kitchen.meals(without, @week) != %{}
    refute Kitchen.sum(Kitchen.meals(without, @week), without["recipes"])["fresh"]

    vetoed = put_in(planned, ["recipe_ratings", id], 1)
    {:ok, other} = Kitchen.generate(vetoed, @week, foods, %{})
    refute Enum.any?(Kitchen.meals(other, @week), fn {_, m} -> m["id"] == id end)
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
      |> put_in(["weekly_modes"], %{"2-breakfast" => "5"})
      |> put_in(["weeks", @week, "modes", "2-breakfast"], "skip")

    kept = Map.take(Kitchen.meals(locked, @week), ~w(0-breakfast 1-breakfast))
    revised = put_in(foods, ["new", "requires_cooking"], true)
    {:ok, next} = Kitchen.generate(locked, @week, revised, locked["recipes"])
    assert Kitchen.meals(next, @week) == kept

    for {_, %{"id" => id}} <- kept do
      assert next["recipes"][id] == locked["recipes"][id]
    end

    assert next["stock"] == locked["stock"]
    filled = Kitchen.fill_missing(next, @week, foods, %{}, ~D[2026-12-21])
    refute Kitchen.meals(filled, @week)["2-breakfast"]
    assert Kitchen.meals(filled, @week)["3-breakfast"]
    assert Kitchen.exceptions(filled, @week) == %{{2, "breakfast"} => "skip"}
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
      refute Enum.any?(Kitchen.meals(planned, @week), fn {_, m} -> m["id"] == id end)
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

          assert Enum.any?(r["items"], fn {id, q} ->
                   q == 100 and Dispensa.Bands.info(foods[id]).role == :tomato
                 end)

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
  end

  test "a stocked bowl can omit the topping", %{b: b} do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    b = put_in(b, ["stores"], %{"strict" => true, "preferred" => ~w(Lidl Tigros Esselunga)})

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
    assert Enum.sort(Map.keys(Kitchen.items(meal, next["recipes"]))) == ~w(fresh new oats)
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

  test "between products of the same kind the one at home, expiring or known to cost less comes first",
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

    # One of ten equal boxes: every week another one, never two.
    assert Enum.count(pick.(b), fn {id, _} -> id not in ~w(new fresh) end) == 1
    assert pick.(budget)["oats"]
    assert pick.(put_in(budget, ["ratings", "oats"], 1))["alternate-8"]
    assert pick.(put_in(budget, ["stock", "alternate-3"], 65))["alternate-3"]
    stock = Map.new(alternatives, fn {id, _} -> {id, 1000} end)
    stocked = Map.put(b, "stock", stock)
    change = %{"after" => 1000, "unit" => "g", "expiry" => "2026-12-22"}
    urgent = put_in(stocked, ["imports", "sample", "changes"], %{"alternate-1" => change})
    assert pick.(urgent)["alternate-1"]

    # Once expired it is no longer counted at home.
    past = put_in(urgent, ["imports", "sample", "changes", "alternate-1", "expiry"], @week)
    refute pick.(past)["alternate-1"]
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
    # With both packs at home, a swap offers the one not on the plate.
    b = Map.put(b, "stock", Map.new(foods, fn {id, _} -> {id, 500} end))
    swap = {:swap, {0, "breakfast"}, "5", true}
    monday = ~D[2026-12-21]
    {:ok, first} = Kitchen.generate(b, @week, foods, %{}, swap, monday)
    {:ok, next} = Kitchen.generate(first, @week, foods, %{}, swap, monday)
    shown = &Kitchen.meals(&1, @week)["0-breakfast"]["id"]

    assert Enum.sort([shown.(first), shown.(next)]) ==
             Enum.sort([original["id"], alternate["id"]])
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

    assert Enum.any?(DynamicRecipes.candidates(catalog, b), fn {_, r} -> r["items"]["other"] end)
    {:ok, planned} = Kitchen.generate(b, @week, catalog, %{})
    used = Kitchen.sum(Kitchen.meals(planned, @week), planned["recipes"])
    assert used["other"] || used["oats"]
    refute Enum.any?(used, fn {id, _} -> String.starts_with?(id, "unwanted") end)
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
