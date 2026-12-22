defmodule Dispensa.RemaindersTest do
  use ExUnit.Case, async: true
  alias Dispensa.{DynamicRecipes, Kitchen, Planner, Portions}

  @week "2026-12-21"
  @today ~D[2026-12-22]
  @lunch {{1, "lunch"}, "cook", []}
  @beans %{"pasta" => 90, "ceci" => 43, "ceci-primia" => 55}

  setup_all do
    %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
  end

  defp kitchen(stock), do: Map.put(Kitchen.initial(), "stock", stock)

  defp propose(body, c, change \\ @lunch),
    do: Kitchen.stock_meal(body, @week, c.foods, c.recipes, change, @today)

  test "two partly used foods cover the combined minimum with real quantities and separate debits",
       c do
    b = kitchen(@beans)
    assert {:ok, offer, draft} = propose(b, c)
    assert {:ok, ^offer, ^draft} = propose(b, c)
    assert offer.recipe["template"] == "pasta-legumi"
    assert hd(offer.recipe["steps"]) =~ "peso sgocciolato"
    assert offer.items == @beans
    assert draft["stock"] == @beans
    assert Planner.totals(offer.products, offer.items) == Planner.totals(c.foods, @beans)
    meals = Kitchen.meals(draft, @week)
    assert Kitchen.items(meals["1-lunch"], draft["recipes"]) == @beans
    assert Kitchen.shopping(meals, draft["recipes"], c.foods, b["stock"]) == []
    logged = Kitchen.toggle_done(draft, @week, "1-lunch", draft["recipes"])
    assert Enum.all?(logged["stock"], fn {_, qty} -> qty == 0 end)
    assert Kitchen.toggle_done(logged, @week, "1-lunch", draft["recipes"]) == draft
    refute Map.has_key?(DynamicRecipes.candidates(c.foods, b), offer.recipe["id"])
    assert {:error, :unavailable} = propose(put_in(b, ["stock", "ceci"], 42.999), c)

    assert {:error, :unavailable} =
             propose(put_in(draft, ["recipe_ratings", offer.recipe["id"]], 1), c)
  end

  test "expiry, dietary rules, personal products and votes apply to both sides", c do
    b = kitchen(@beans)

    for {id, qty} <- Map.delete(@beans, "pasta") do
      change = %{"after" => qty, "unit" => "g", "expiry" => "2026-12-22"}
      dated = Map.put(b, "imports", %{"sample" => %{"changes" => %{id => change}}})
      assert {:ok, offer, _} = propose(dated, c)
      assert offer.expires == %{id => 1}
      assert {:error, :unavailable} = propose(dated, c, {{2, "lunch"}, "cook", []})
      assert {:error, :unavailable} = propose(put_in(b, ["ratings", id], 1), c)
      assert {:error, :unavailable} = propose(put_in(b, ["foods", id], c.foods[id]), c)

      for patch <- [
            %{"unit" => "ml"},
            %{"vegan" => false},
            %{"manual_only" => true},
            %{"nutrition_checked" => false},
            %{"duplicate_of" => "other"},
            %{"source" => nil}
          ] do
        updated = Map.update!(c.foods, id, &Map.merge(&1, patch))
        assert {:error, :unavailable} = propose(b, %{c | foods: updated}), inspect({id, patch})
      end
    end

    same = Enum.reduce(~w(ceci ceci-primia), c.foods, &put_in(&2, [&1, "barcode"], "sample"))
    assert {:error, :unavailable} = propose(b, %{c | foods: same})

    for other <- ~w(ceci-pronti lenticchie edamame soia) do
      stock = @beans |> Map.delete("ceci") |> Map.put(other, 50)
      assert {:error, :unavailable} = propose(kitchen(stock), c)
    end
  end

  test "joining two packages is optional only when the chosen remainder needs a partner", c do
    stock = Map.put(@beans, "ceci-primia", 165)
    b = kitchen(stock)
    assert {:ok, single, _} = propose(b, c)
    refute single.items["ceci"]
    refute single.recipe["pairs"]
    request = {{1, "lunch"}, "cook", [], "ceci"}
    assert {:ok, paired, _} = propose(b, c, request)
    assert paired.items["ceci"] == 43
    assert paired.items["ceci-primia"] == 97
    assert {:error, :unavailable} = propose(put_in(b, ["stock", "ceci"], 9), c, request)

    # A two-star large package does not hide a feasible, better-liked pair.
    extra = put_in(b, ["stock", "es-412044"], 60)
    preferred = put_in(extra, ["ratings", "ceci-primia"], 2)
    assert {:ok, selected, _} = propose(preferred, c)
    assert selected.items["ceci"] == 43
    assert selected.items["es-412044"] == 60
    refute selected.items["ceci-primia"]
  end

  test "one recipe id survives changed amounts, even with multiple pairs and linked liquids", c do
    breakfast = {{1, "breakfast"}, "cook", []}
    first = %{"avena" => 65, "soia" => 90, "ld-soia" => 95}
    assert {:ok, porridge, draft} = propose(kitchen(first), c, breakfast)
    assert porridge.items == Map.put(first, "avena", 50)
    second = %{"avena" => 65, "soia" => 130, "ld-soia" => 88}
    assert {:ok, more, _} = propose(Map.put(draft, "stock", second), c, breakfast)
    assert more.recipe["id"] == porridge.recipe["id"]
    assert more.items == Map.put(second, "avena", 59)

    for ratio <- [nil, {0.6, 0.02}, {1.6, 0.05}] do
      servings = Portions.options(porridge.recipe, c.foods, ratio, second)
      assert servings != []

      for serving <- servings do
        assert Planner.stocked?(serving, second)
        assert serving["soia"] >= 10 and serving["ld-soia"] >= 10
        assert_in_delta (serving["soia"] + serving["ld-soia"]) / 240, serving["avena"] / 65, 0.011
      end
    end

    different = first |> Map.delete("ld-soia") |> Map.put("latte-avena", 95)
    assert {:error, :unavailable} = propose(kitchen(different), c, breakfast)
    stock = Map.merge(@beans, %{"passata" => 70, "es-411201" => 80})
    assert {:ok, meal, _} = propose(kitchen(stock), c)
    assert meal.items == stock
    assert length(meal.recipe["pairs"]) == 2
  end
end
