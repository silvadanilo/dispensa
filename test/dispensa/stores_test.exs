defmodule Dispensa.StoresTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Kitchen, Planner, Repo, Stores}
  alias Ecto.Adapters.SQL.Sandbox

  test "legacy household keeps its state, new scopes share no preferences or stock" do
    :ok = Sandbox.checkout(Repo)
    legacy = Kitchen.initial() |> Map.delete("stores") |> Map.put("stock", %{"ceci" => 125})
    Repo.insert!(%Kitchen{key: "home", body: legacy})
    doc = Kitchen.load(:home)
    assert Map.delete(doc.body, "stores") == legacy
    assert doc.body["stores"]["preferred"] == ~w(Esselunga KoRo Lidl Tigros)
    assert {:ok, _} = Kitchen.save(doc, put_in(doc.body, ["stores", "preferred"], []))
    assert Kitchen.load(:home).body["stores"]["preferred"] == []
    a = Kitchen.load({:user, 1})
    assert a.body["stock"] == %{}
    assert {:ok, _} = Kitchen.save(a, put_in(a.body, ["stores", "preferred"], ["KoRo"]))
    assert Kitchen.load({:user, 2}).body["stores"]["preferred"] == []
    assert Kitchen.load({:user, 1}).body["stores"]["preferred"] == ["KoRo"]
    assert Kitchen.load(:home).body["stock"] == %{"ceci" => 125}
  end

  test "only known stores can be saved, including shops that have no products yet" do
    assert {:ok, %{"preferred" => ["Coop", "KoRo"]}} =
             Stores.parse(%{"stores" => ["Coop", "KoRo", "Coop"]})

    for invalid <- [
          %{"stores" => ["Base"]},
          %{"stores" => ["Altro"]},
          %{"stores" => "Lidl"},
          %{"stores" => ["No"]},
          %{"strict" => "yes"}
        ] do
      assert {:error, _} = Stores.parse(invalid)
    end

    assert {:ok, %{"preferred" => [], "strict" => false}} = Stores.parse(%{})
  end

  test "the priority affects equivalent meals, strict mode allows only selected and base foods" do
    food = %{"kcal" => 240, "protein" => 13, "carbs" => 29, "fat" => 8}
    foods = Map.new(~w(KoRo Lidl Base), fn s -> {s, Map.put(food, "store", s)} end)

    recipe = fn s ->
      %{"id" => s, "items" => %{s => 250}, "mode" => "instant", "slots" => ["breakfast"]}
    end

    options = Enum.map(~w(KoRo Lidl), recipe)
    locks = Map.new(1..6, &{{&1, "breakfast"}, "fixed"})

    plan = fn meals, shops, strict, stock ->
      Planner.generate(foods, meals, %{
        locks: locks,
        stores: %{"preferred" => shops, "strict" => strict},
        stock_only: stock != %{},
        stock: stock
      })[{0, "breakfast"}]
    end

    assert plan.(options, ["Lidl"], false, %{}) == "Lidl"
    assert plan.(options, ["KoRo"], false, %{}) == "KoRo"
    assert plan.(options, ["Coop"], true, %{}) == nil
    assert plan.([recipe.("Base") | options], ["Coop"], true, %{}) == "Base"
    assert plan.(options, ["Coop"], true, %{"KoRo" => 250}) == "KoRo"
    refute plan.(options, ["Coop"], true, %{"KoRo" => 249})
  end

  test "strict Lidl, Esselunga and Tigros fill all 28 meals in every cooking mode without KoRo" do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    shops = ~w(Lidl Esselunga Tigros)
    body = Map.put(Kitchen.initial(), "stores", %{"preferred" => shops, "strict" => true})
    week = "2026-12-14"

    for mode <- ~w(any instant express cook) do
      {:ok, planned} = Kitchen.generate(body, week, foods, recipes, {:week, mode})
      recipes = Map.merge(recipes, planned["recipes"])
      meals = Kitchen.meals(planned, week)
      assert map_size(meals) == 28

      for day <- 0..6 do
        breakfast = Map.fetch!(meals, Kitchen.key({day, "breakfast"}))
        recipe = Map.fetch!(recipes, breakfast["id"])
        assert "breakfast" in recipe["slots"]

        assert mode in ["any", recipe["mode"]] or
                 (mode == "express" and recipe["mode"] == "instant")
      end

      assert Stores.outside_items(Kitchen.sum(meals, recipes), foods, shops) == []
    end
  end

  test "Bennet uses the shared packs and calculates purchases from drained weights" do
    foods = Kitchen.catalog("catalog")
    edamame = "tg-bonduelle-il-tuo-tocco-edamame-al-naturale"

    for id <- ~w(ceci soia burger es-109188 tg-bonduelle-lenticchie-in-lattina
          tg-mezete-hummus-classico-gourmet tg-sacla-hummus-di-ceci-senza-glutine
          tg-alpro-soia-fermentata-alla-vaniglia tg-alpro-soia-fermentata-al-mango) ++ [edamame] do
      food = Map.fetch!(foods, id)
      assert URI.parse(food["also_at"]["Bennet"]).host == "www.bennet.com"
      assert Stores.shop(food, ["Bennet"]) == "Bennet"
      assert Stores.shop(food, []) == food["store"]
    end

    for {id, grams} <- [{"ceci", 265}, {edamame, 130}] do
      food = foods[id]
      assert food["pack"] == grams and grams == food["drained_g"]
      assert food["net_g"] > grams
      assert Enum.count(foods, fn {_, f} -> f["barcode"] == food["barcode"] end) == 1
      meals = %{"1-lunch" => %{"items" => %{id => grams + 1}}}
      assert [%{shop: "Bennet", packs: 2}] = Kitchen.shopping(meals, %{}, foods, %{}, ["Bennet"])

      assert [%{id: ^id, need: ^grams, shop: "Bennet", packs: 1}] =
               Kitchen.shopping(meals, %{}, foods, %{id => 1}, ["Bennet"])
    end
  end

  test "one product has a single shopping line even if more than one shop stocks it" do
    foods = %{
      "soia" => %{
        "store" => "Tigros",
        "also_at" => %{"KoRo" => "https://example.test/soy"},
        "pack" => 1000,
        "name" => "Soia"
      }
    }

    assert Enum.sort(Stores.outlets(foods["soia"])) == ~w(KoRo Tigros)

    meals = %{
      "0-snack" => %{"items" => %{"soia" => 800}},
      "1-snack" => %{"items" => %{"soia" => 500}}
    }

    assert [%{id: "soia", shop: "KoRo", packs: 1, need: 900}] =
             Kitchen.shopping(meals, %{}, foods, %{"soia" => 400}, ["KoRo"])

    assert [%{shop: "Tigros", packs: 2}] =
             Kitchen.shopping(meals, %{}, foods, %{}, ["Tigros", "KoRo"])
  end

  test "all store links and quantities resolve, with no dangling food or recipe id" do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    assert Stores.counts(foods)["KoRo"] >= 11

    for {_id, f} <- foods do
      assert Enum.all?(Stores.outlets(f), &(&1 in Stores.labels()))

      assert Enum.all?(f["also_at"] || %{}, fn {store, url} ->
               store != f["store"] and String.starts_with?(url, "https://")
             end)
    end

    for {_, r} <- recipes, {id, q} <- r["items"] do
      assert q > 0 and is_map(foods[id])
    end

    {:ok, prefs} = Stores.parse(%{"stores" => ["KoRo"], "strict" => "yes"})

    {:ok, body} =
      Kitchen.generate(Map.put(Kitchen.initial(), "stores", prefs), "2026-12-14", foods, recipes)

    meals = Kitchen.meals(body, "2026-12-14")
    assert map_size(meals) == 28

    assert Enum.all?(
             Kitchen.shopping(meals, recipes, foods, %{}, ["KoRo"]),
             &(&1.shop in ["KoRo", "Base"])
           )
  end
end
