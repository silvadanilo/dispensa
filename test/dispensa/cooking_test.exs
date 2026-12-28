defmodule Dispensa.CookingTest do
  use ExUnit.Case, async: true

  alias Dispensa.{DynamicRecipes, Kitchen, Planner, Portions, Stores, Times}
  alias Dispensa.DynamicRecipes.Ingredients

  @week "2026-12-21"
  @monday ~D[2026-12-21]
  @cook ~w(biscotti french-toast mele-calde pasta-legumi pasta-ragu pasta-ragu-secco patate-legumi porridge riso-legumi riso-tofu tofu-strapazzato)
  @instant ~w(bowl crema-legumi frutta-crema gallette insalata-cereali insalata-farro insalata-patate pane-frutta panino-edamame panino-hummus riso-mais tartine yogurt)
  @families @cook ++
              @instant ++
              ~w(pasta-pesto pasta-hummus panino-burger pasta-pomodoro zuppa pastina-legumi pasta-cremosa)

  setup_all do
    %{foods: Kitchen.catalog("catalog")}
  end

  test "every technique produces several distinct dishes with usable instructions and portions",
       %{foods: foods} do
    body = Kitchen.initial()
    candidates = DynamicRecipes.candidates(foods, body)
    groups = Enum.group_by(Map.values(candidates), & &1["template"])
    roles = Ingredients.group(foods, %{}, true)
    formulas = DynamicRecipes.Preparations.all()
    new = Enum.map(formulas, & &1.id)
    assert Enum.sort(Map.keys(groups)) == Enum.sort(@families ++ new)

    for {family, recipes} <- groups do
      # A complete formula can have a single filling. Its title stays
      # the same when different packages fill exactly the same roles.
      if family in new do
        assert length(recipes) in 1..12
        assert length(Enum.uniq_by(recipes, & &1["items"])) == length(recipes)
      else
        assert length(recipes) in 2..12
        assert length(Enum.uniq_by(recipes, & &1["name"])) == length(recipes)
      end

      for r <- recipes do
        assert Planner.suggestible?(r, foods)
        assert r["minutes"] > 0 and r["total"] >= r["minutes"]
        assert length(r["steps"]) >= 2

        cond do
          family == "legumi-agrumi" ->
            assert r["mode"] == "express"
            assert r["total"] == r["minutes"]

          family in @cook or (family in new and r["minutes"] > 5) ->
            assert r["mode"] == "cook"
            assert r["minutes"] > 5
            assert r["total"] > r["minutes"]

          true ->
            assert r["minutes"] <= 5
        end

        for ratio <- [{0.6, 0.03}, {1.0, 0.06}, {1.65, 0.08}],
            items <- Portions.options(r, foods, ratio) do
          assert Map.keys(items) == Map.keys(r["items"])

          for {id, quantity} <- items do
            if r["items"][id] < 1 do
              assert id in r["whole"]
              assert quantity == r["items"][id]
              assert quantity == 0.1
            else
              assert quantity >= ceil(0.7 * r["items"][id])
              assert quantity <= floor(1.3 * r["items"][id])
            end
          end

          case family do
            "biscotti" ->
              assert_in_delta by_role(items, roles, :banana) / by_role(items, roles, :oats),
                              2,
                              0.25

            "french-toast" ->
              assert_in_delta by_role(items, roles, :banana) /
                                by_role(items, roles, :sweet_bread),
                              0.92,
                              0.12

            "porridge" ->
              liquid = by_role(items, roles, :drink)

              assert_in_delta liquid / by_role(items, roles, :oats), 3.7, 0.4

            _ ->
              :ok
          end
        end
      end
    end
  end

  defp by_role(items, roles, role) do
    Enum.find_value(roles[role], fn {food, _} -> items[food["id"]] end)
  end

  test "a slightly smaller ready cereal pack supplies one salad without a second purchase",
       %{foods: foods} do
    for id <-
          ~w(quinoa tg-riso-gallo-orzo-pronto-da-gustare tg-riso-gallo-avena-pronta-da-gustare) do
      pantry = Map.take(foods, [id | ~w(ceci pomodorini limone olio)])
      [meal] = Map.values(DynamicRecipes.candidates(pantry, Kitchen.initial()))
      assert meal["template"] == "insalata-cereali"
      assert meal["items"][id] == 220
      other = Map.delete(meal["items"], id)
      meals = %{"0-lunch" => %{"id" => meal["id"], "items" => meal["items"]}}
      recipes = %{meal["id"] => meal}
      assert [%{id: ^id, need: 220, packs: 1}] = Kitchen.shopping(meals, recipes, pantry, other)
      assert Kitchen.shopping(meals, recipes, pantry, Map.put(other, id, 220)) == []
    end

    assert Portions.base(:grain, %{"pack" => 140}, 240) == 240
    assert Portions.base(:grain, %{"pack" => 250}, 240) == 240
    assert Portions.base(:grain, %{"pack" => 220}, 160) == 160
    assert Portions.base(:pasta, %{"pack" => 95}, 100) == 100
  end

  test "the bundled products cover every slot at every pace even without static recipes", %{
    foods: foods
  } do
    shops = ~w(Esselunga Lidl Tigros)
    b = put_in(Kitchen.initial(), ["stores"], %{"strict" => true, "preferred" => shops})

    for mode <- ~w(5 15 30 free) do
      {:ok, planned} = Kitchen.generate(b, @week, foods, %{}, {:week, mode}, @monday)
      meals = Kitchen.meals(planned, @week)
      assert map_size(meals) == 28

      for {key, m} <- meals do
        [_, slot] = String.split(key, "-", parts: 2)
        r = planned["recipes"][m["id"]]
        assert slot in r["slots"]
        assert Times.needed(r) <= (Times.limit(mode) || 999)
        assert Planner.suggestible?(r, foods)
        assert Enum.sort(Map.keys(m["items"])) == Enum.sort(Map.keys(r["items"]))
        assert Stores.outside_items(m["items"], foods, shops) == []
      end
    end
  end

  # Genera 20 settimane intere: sui runner di CI supera i 60 secondi di default.
  @tag timeout: 180_000
  test "a single well-stocked retailer covers every time setting with varied mains", %{
    foods: foods
  } do
    recipes = Kitchen.catalog("recipes")

    for retailer <- ~w(Bennet Esselunga KoRo Lidl Tigros), mode <- ~w(5 15 30 free) do
      prefs = %{"strict" => true, "preferred" => [retailer]}
      b = Map.put(Kitchen.initial(), "stores", prefs)
      {:ok, planned} = Kitchen.generate(b, @week, foods, recipes, {:week, mode}, @monday)
      meals = Kitchen.meals(planned, @week)
      all = Map.merge(recipes, planned["recipes"])
      assert map_size(meals) == 28, "#{retailer} #{mode} covered #{map_size(meals)} meals"
      assert Stores.outside_items(Kitchen.sum(meals, all), foods, [retailer]) == []

      for {key, m} <- meals do
        [_, slot] = String.split(key, "-", parts: 2)
        r = all[m["id"]]
        assert slot in r["slots"]
        assert Times.needed(r) <= (Times.limit(mode) || 999)
        assert Planner.suggestible?(r, foods)
      end

      # Reuse the same week for the narrow-shop variety check.
      if retailer == "Bennet" and mode == "free" do
        for day <- 0..6 do
          [lunch, dinner] =
            for slot <- ~w(lunch dinner), do: meals[Kitchen.key({day, slot})]["id"]

          assert lunch != dinner
        end

        assert Stores.outside_items(Kitchen.sum(meals, planned["recipes"]), foods, ["Bennet"]) ==
                 []
      end
    end
  end

  test "a verified burger remains whole even if the product ID changes", %{foods: foods} do
    renamed = Map.put(foods["burger"], "id", "sample-burger")
    catalog = foods |> Map.delete("burger") |> Map.put("sample-burger", renamed)

    variants =
      for {_, r} <- DynamicRecipes.candidates(catalog, Kitchen.initial()),
          r["template"] == "panino-burger",
          do: r

    assert variants != []

    for r <- variants,
        ratio <- [{0.6, 0.03}, {1.65, 0.08}],
        items <- Portions.options(r, catalog, ratio) do
      assert items["sample-burger"] == 110
    end
  end

  test "ready edamame and washed leaves can fill a cold sandwich without cooking", %{foods: foods} do
    pantry = Map.take(foods, ~w(pane edamame insalata pomodorini limone olio))
    b = Kitchen.initial()
    [r] = Map.values(DynamicRecipes.candidates(pantry, b))
    assert r["template"] == "panino-edamame"
    assert r["items"]["edamame"] == 130
    assert r["mode"] == "instant"

    for {id, patch} <- [
          {"edamame", %{"name" => "Edamame surgelati"}},
          {"edamame", %{"ingredients" => "Edamame da cuocere"}},
          {"edamame", %{"ingredients" => "Soia edamame surgelata"}},
          {"edamame", %{"ingredients" => "Soia, consumare solo dopo la cottura"}},
          {"edamame", %{"requires_cooking" => true}},
          {"insalata", %{"ingredients" => "Insalata da lavare"}},
          {"insalata", %{"name" => "Insalata condita con pollo"}}
        ] do
      revised = Map.update!(pantry, id, &Map.merge(&1, patch))
      assert DynamicRecipes.candidates(revised, b) == %{}, inspect(patch)
    end

    # Tomatoes canned in their juice are a sauce, never a fresh salad ingredient.
    canned = Map.put(foods["pomodorini"], "name", "Pomodorini bio con il loro succo")
    assert Map.keys(Ingredients.group(%{"pomodorini" => canned}, %{})) == [:sauce]
  end

  test "an aromatic loaf stays available for savoury dishes only", %{foods: foods} do
    pantry =
      foods
      |> Map.take(~w(pane hummus pomodorini burro banana soia mandorle olio))
      |> put_in(["pane", "ingredients"], "Farina di frumento, pomodori secchi, rosmarino")

    savoury = Map.values(DynamicRecipes.candidates(pantry, Kitchen.initial()))
    assert [r] = Enum.filter(savoury, &Map.has_key?(&1["items"], "pane"))
    assert r["template"] == "tartine"

    plain = Map.put(pantry, "pane", foods["pane"])

    families =
      MapSet.new(
        Map.values(DynamicRecipes.candidates(plain, Kitchen.initial())),
        & &1["template"]
      )

    assert families == MapSet.new(~w(tartine french-toast pane-frutta frutta-crema))
  end

  test "a new oat drink in ml unlocks cooked breakfasts with no new recipe file", %{foods: foods} do
    base = Map.take(foods, ~w(avena banana burro mela))
    b = put_in(Kitchen.initial(), ["stores"], %{"strict" => true, "preferred" => ["KoRo"]})
    assert DynamicRecipes.candidates(base, b) == %{}
    # Synthetic arrival uses a known label with a different identifier and retailer.
    drink =
      Map.merge(foods["latte-avena"], %{
        "id" => "sample-drink",
        "store" => "KoRo",
        "source" => "https://example.org/oat",
        "name" => "Bevanda vegetale di avena",
        "discovered" => true
      })

    menu = Map.put(base, drink["id"], drink)
    {:ok, planned} = Kitchen.generate(b, @week, menu, %{}, {:week, "free"}, @monday)
    meals = Kitchen.meals(planned, @week)
    breakfasts = Map.filter(meals, fn {key, _} -> String.ends_with?(key, "-breakfast") end)
    assert map_size(breakfasts) == 7
    # Without a plan nobody chose a savoury lunch out of oats and bananas.
    refute Enum.any?(meals, fn {key, _} -> key =~ ~r/lunch|dinner/ end)

    for {_, m} <- breakfasts do
      assert m["items"]["sample-drink"] in 150..320
      assert planned["recipes"][m["id"]]["template"] =~ "colazione-"
      assert Stores.outside_items(m["items"], menu, ["KoRo"]) == []
    end

    assert planned["stock"] == %{}
    assert {:ok, ^planned} = Kitchen.generate(b, @week, menu, %{}, {:week, "free"}, @monday)

    for patch <- [
          %{"store" => "Lidl"},
          %{"unit" => "g"},
          %{"ingredients" => "Soia"},
          %{"manual_only" => true},
          %{"nutrition_checked" => false},
          %{"source" => "  "},
          %{"verdict" => "review"},
          %{"duplicate_of" => "other"},
          %{"ingredients" => "Avena, latte vaccino"},
          %{"ingredients" => "Avena, seitan"},
          %{"pack" => 0},
          %{"protein" => nil}
        ] do
      revised = Map.put(base, drink["id"], Map.merge(drink, patch))
      {:ok, without} = Kitchen.generate(b, @week, revised, %{}, {:week, "free"})
      used = Kitchen.sum(Kitchen.meals(without, @week), without["recipes"])
      refute used["sample-drink"], inspect(patch)
    end

    # Only the cold bowl fits. Both porridge and smoothies take longer.
    assert {:ok, quick} = Kitchen.generate(b, @week, menu, %{}, {:week, "5"})
    assert map_size(quick["recipes"]) > 0
    refute Enum.any?(quick["recipes"], fn {_, r} -> r["template"] =~ "frullato" end)
    assert Enum.all?(quick["recipes"], fn {_, r} -> r["total"] <= 5 end)
  end

  test "cooked rice, dry rice and other ambiguous forms never exchange roles", %{foods: foods} do
    roles = Ingredients.group(foods, %{})
    assert Enum.any?(roles.grain, fn {f, _} -> f["id"] == "riso-pronto" end)
    assert Enum.any?(roles.rice, fn {f, _} -> f["id"] == "riso" end)
    refute Enum.any?(roles.grain, fn {f, _} -> f["id"] == "riso" end)
    refute Enum.any?(roles.rice, fn {f, _} -> f["id"] == "riso-pronto" end)

    for {id, patch} <- [
          {"riso", %{"name" => "Basmati pronto"}},
          {"riso-pronto", %{"name" => "Basmati secco"}},
          {"riso", %{"name" => "Farro pronto", "ingredients" => "Farro"}},
          {"es-109190", %{"name" => "Farro perlato precotto secco"}},
          {"es-417929", %{"name" => "Olive verdi con nocciolo"}},
          {"fagiolini", %{"name" => "Fagiolini surgelati"}},
          {"ceci", %{"name" => "Ceci secchi"}},
          {"ceci", %{"name" => "Ceci secchi in lattina"}},
          {"ceci", %{"name" => "Ceci al vapore al cioccolato"}},
          {"hummus", %{"name" => "Hummus di ceci al cacao"}},
          {"hummus", %{"ingredients" => "Ceci, cioccolato fondente"}},
          {"ceci", %{"name" => "Lenticchie in lattina"}},
          {"ceci", %{"name" => "Ceci cotti da consumare previa cottura"}},
          {"avena", %{"name" => "Avena in chicchi"}},
          {"avena", %{"ingredients" => "Avena, cipolla, rosmarino"}},
          {"avena", %{"name" => "Fiocchi di avena", "requires_cooking" => true}},
          {"tofu-affumicato", %{"name" => "Tofu vellutato"}},
          {"tofu-affumicato", %{"ingredients" => "Soia, vaniglia e cacao"}},
          {"pasta", %{"name" => "Fusilli pronti con verdure"}},
          {"pasta", %{"name" => "Penne al cacao", "ingredients" => "Semola e cacao"}},
          {"pasta", %{"ingredients" => "Semola di grano duro, cioccolato fondente"}},
          {"pasta", %{"name" => "Pasta e fagioli pronta"}},
          {"olio", %{"unit" => "ml"}},
          {"burro", %{"name" => "Crema di arachidi salate"}},
          {"burro", %{"ingredients" => "Arachidi, cacao e zucchero"}},
          {"banana", %{"name" => "Banana essiccata"}},
          {"banana", %{"ingredients" => "Banana disidratata"}},
          {"mandorle", %{"ingredients" => "Mandorle e peperoncino"}},
          {"lamponi", %{"name" => "Lamponi surgelati"}}
        ] do
      assert Ingredients.group(%{id => Map.merge(foods[id], patch)}, %{}) == %{}, inspect(patch)
    end
  end

  test "pasta made from the same pulse as the sauce leaves room for a different base",
       %{foods: foods} do
    base = Map.take(foods, ~w(pasta ceci passata soffritto olio))

    catalog =
      for i <- 1..6, into: base do
        id = "sample-pasta-#{i}"

        f =
          Map.merge(foods["pasta"], %{
            "id" => id,
            "name" => "Fusilli bio #{i}",
            "ingredients" => "Farina di ceci",
            "added_at" => i
          })

        {id, f}
      end

    b = Kitchen.initial()

    with_pulses = fn foods ->
      for {_, r} <- DynamicRecipes.candidates(foods, b), r["template"] == "pasta-legumi", do: r
    end

    assert with_pulses.(Map.delete(catalog, "pasta")) == []
    [r] = with_pulses.(catalog)
    assert r["items"]["pasta"] == 90
  end

  test "pesto needs a verified product, dry pasta and express time, with exact stock on a swap",
       %{foods: foods} do
    stock = %{"sedanini" => 100, "ld-pesto-basilico" => 40, "pomodorini" => 125}
    b = Map.put(Kitchen.initial(), "stock", stock)
    # The sauce takes five minutes, the pasta needs its boiling water. A quarter
    # of an hour is enough for lentils, not for durum wheat.
    swap = {:swap, {1, "lunch"}, "15", true}
    wheat = Map.put(b, "stock", stock |> Map.delete("sedanini") |> Map.put("pasta", 100))
    assert {:error, _} = Kitchen.generate(wheat, @week, foods, %{}, swap, @monday)

    {:ok, wheat} =
      Kitchen.generate(wheat, @week, foods, %{}, put_elem(swap, 2, "30"), @monday)

    dish = wheat["recipes"][Kitchen.meals(wheat, @week)["1-lunch"]["id"]]
    assert dish["template"] == "pasta-pesto" and dish["total"] == 20

    assert {:ok, adjusted} =
             Kitchen.generate(
               put_in(b, ["stock", "sedanini"], 99),
               @week,
               foods,
               %{},
               swap,
               @monday
             )

    assert Kitchen.meals(adjusted, @week)["1-lunch"]["items"]["sedanini"] == 99

    assert {:error, _} =
             Kitchen.generate(
               put_in(b, ["stock", "sedanini"], 69),
               @week,
               foods,
               %{},
               swap,
               @monday
             )

    {:ok, next} = Kitchen.generate(b, @week, foods, %{}, swap, @monday)
    meal = Kitchen.meals(next, @week)["1-lunch"]
    assert meal["items"] == stock
    assert meal["id"] == Kitchen.meals(adjusted, @week)["1-lunch"]["id"]
    dish = next["recipes"][meal["id"]]
    assert dish["template"] == "pasta-pesto"
    assert dish["minutes"] == 5 and dish["total"] == 15
    assert hd(dish["steps"]) =~ "a secco"
    assert next["stock"] == stock
    assert Kitchen.shopping(%{"1-lunch" => meal}, %{}, foods, stock) == []
    logged = Kitchen.toggle_done(next, @week, "1-lunch", %{})
    assert Enum.all?(logged["stock"], fn {_, q} -> q == 0 end)
    assert Kitchen.toggle_done(logged, @week, "1-lunch", %{}) == next

    for {field, id} <- [{"ratings", "sedanini"}, {"recipe_ratings", meal["id"]}] do
      assert {:error, _} =
               Kitchen.generate(put_in(b, [field, id], 1), @week, foods, %{}, swap, @monday)
    end

    # A sole stocked dish cannot be returned as its own replacement.
    assert {:error, _} = Kitchen.generate(next, @week, foods, %{}, swap, @monday)
  end
end
