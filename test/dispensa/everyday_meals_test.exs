defmodule Dispensa.EverydayMealsTest do
  @moduledoc """
  Simple meals people actually cook, each from exactly these supplies.
  """
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Kitchen, MealKind, Planner, Plates, Portions}

  @week "2026-12-21"
  @today ~D[2026-12-22]

  setup_all do
    %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
  end

  @balls "tg-garden-gourmet-polpette-vegetali-con-verdure"
  @stew "tg-bonduelle-ratatouille"
  @soup "tg-valfrutta-zuppa-ceci"
  @dinner %{"pasta" => 500, "tofu-affumicato" => 180, @stew => 375}

  # `whole` lists the products marked "usa per intero".
  defp propose(c, stock, whole \\ [], food \\ nil) do
    kitchen = Map.put(Kitchen.initial(), "stock", stock)
    kitchen = Enum.reduce(whole, kitchen, &Kitchen.use_whole(&2, &1, true))
    request = %{key: {1, "lunch"}, mode: "any", skip: [], food: food, max_total: nil}

    with {:ok, _, next} <-
           Kitchen.stock_meal(kitchen, @week, c.foods, c.recipes, request, @today),
         do: Kitchen.meals(next, @week)["1-lunch"]["items"]
  end

  for {name, stock} <- [
        {"pasta, smoked tofu and ratatouille",
         %{"pasta" => 60, "tofu-affumicato" => 180, "tg-bonduelle-ratatouille" => 375}},
        {"tempeh, seasoned mushrooms and potatoes",
         %{"tempeh" => 150, "tg-primia-misto-funghi-trifolati" => 190, "patate-pronte" => 125}},
        {"pea pasta, smoked tofu and ratatouille",
         %{
           "ld-fusilli-piselli" => 60,
           "tofu-affumicato" => 180,
           "tg-bonduelle-ratatouille" => 375
         }},
        {"burger and green beans", %{"burger-melanzane" => 200, "fagiolini" => 200}},
        {"lentil pasta, smoked tofu, ratatouille and yeast",
         %{
           "sedanini" => 60,
           "tofu-affumicato" => 180,
           "tg-bonduelle-ratatouille" => 375,
           "lievito" => 10
         }},
        {"lentil pasta with pulse ragù",
         %{"sedanini" => 60, "beamy" => 30, "passata" => 300, "lievito" => 10}},
        {"lentil pasta with pulse ragù and mushrooms",
         %{
           "sedanini" => 71,
           "beamy" => 30,
           "passata" => 300,
           "funghi" => 150,
           "lievito" => 10
         }},
        {"tempeh and purée", %{"tempeh" => 150, "beamy-pure-legumi" => 80}}
      ] do
    @stock stock
    test "#{name} is a complete meal using every product", c do
      items = propose(c, @stock)
      assert Enum.sort(Map.keys(items)) == Enum.sort(Map.keys(@stock))
      assert Planner.stocked?(items, @stock)
      assert MealKind.of("lunch", Planner.totals(c.foods, items)) == :complete
    end
  end

  test "a bowl of chickpea soup with yeast is a complete meal", c do
    items = propose(c, %{@soup => 500, "lievito" => 10})
    assert Enum.sort(Map.keys(items)) == Enum.sort(["lievito", @soup])
    assert MealKind.of("lunch", Planner.totals(c.foods, items)) == :complete
    assert %{@soup => 500} = propose(c, %{@soup => 500, "lievito" => 10}, [@soup])
  end

  test "vegetable balls and green beans are a meal when used whole", c do
    stock = %{@balls => 200, "fagiolini" => 200}
    assert propose(c, stock, [@balls, "fagiolini"]) == stock
  end

  test "only the marked products are used whole", c do
    stock = %{"pasta" => 60, "tofu-affumicato" => 180, @stew => 375}
    assert %{@stew => usual} = propose(c, stock)
    assert usual < 375
    assert %{@stew => 375, "tofu-affumicato" => tofu} = propose(c, stock, [@stew])
    assert tofu < 180
    assert propose(c, stock, [@stew, "tofu-affumicato"]) == stock
  end

  test "the opened pack is finished before the next one", c do
    for {stock, used} <- [{575, 200}, {395, 395}, {750, 375}] do
      assert %{@stew => ^used} = propose(c, %{@dinner | @stew => stock}, [@stew], @stew)
    end
  end

  test "whole packs reach the weekly menu and never change saved meals", c do
    before = Kitchen.initial()
    {:ok, saved} = Kitchen.generate(before, @week, c.foods, c.recipes, :all)
    known = Map.merge(c.recipes, saved["recipes"])
    used = for {_, m} <- Kitchen.meals(saved, @week), {id, _} <- Kitchen.items(m, known), do: id
    ids = for id <- Enum.uniq(used), Portions.whole_pack(c.foods[id]), do: id
    assert ids != []
    marked = Enum.reduce(ids, before, &Kitchen.use_whole(&2, &1, true))
    assert Kitchen.use_whole(saved, hd(ids), true)["weeks"] == saved["weeks"]

    {:ok, next} = Kitchen.generate(marked, @week, c.foods, c.recipes, :all)
    recipes = Map.merge(c.recipes, next["recipes"])
    meals = Kitchen.meals(next, @week)
    assert map_size(meals) == 28

    for {_, meal} <- meals, {id, q} <- Kitchen.items(meal, recipes), id in ids do
      assert q == Portions.whole_pack(c.foods[id])
    end
  end

  test "linked ingredients follow, or the dish is left out", c do
    recipe = fn tofu ->
      %{
        "template" => "pasta-tofu",
        "items" => %{"pasta" => 95, "tofu-affumicato" => tofu},
        "linked" => [["pasta", "tofu-affumicato"]]
      }
    end

    whole = %{"tofu-affumicato" => true}

    assert [%{"tofu-affumicato" => 180, "pasta" => 114}] =
             Portions.options(recipe.(150), c.foods, nil, nil, whole)

    assert Portions.options(recipe.(120), c.foods, nil, nil, whole) == []

    assert Portions.options(
             recipe.(150),
             c.foods,
             nil,
             %{"pasta" => 100, "tofu-affumicato" => 180},
             whole
           ) == []
  end

  test "a marked remainder joined with another pack only has to run out", c do
    # 90 g of pasta with two partly used packs of chickpeas, 43 and 55 g.
    stock = %{"pasta" => 90, "ceci" => 43, "ceci-primia" => 55}
    assert propose(c, stock) == stock
    assert propose(c, stock, ["ceci"]) == stock
    assert propose(c, stock, ["ceci", "ceci-primia"]) == stock
    # Marked, but the serving would leave part of it.
    assert %{"ceci" => 43} = propose(c, %{stock | "ceci-primia" => 200}, ["ceci"], "ceci")
  end

  test "the option is offered only for what one person can finish", c do
    assert Portions.whole_pack(c.foods[@stew]) == 375
    assert Portions.whole_pack(c.foods["tofu-affumicato"]) == 180
    refute Portions.whole_pack(c.foods["pasta"])
    refute Portions.whole_pack(c.foods["olio"])
    refute Portions.whole_pack(%{c.foods[@stew] | "pack" => nil})
    can = %{"kcal" => 100, "pack" => 420, "name" => "Ceci al vapore, tre lattine"}
    assert Portions.whole_pack(can) == 140
    assert Portions.whole_pack(%{can | "pack" => 480, "name" => "Ceci, 2 × 240 g"}) == 240
    assert Portions.whole_pack(%{can | "pack" => 180, "name" => "Tofu, 2 × 90 g"}) == 180
  end

  test "a whole pack must be a possible serving for the plate", c do
    for {id, food} <- c.foods,
        info = Bands.info(food),
        Plates.role?(info.role),
        amount = Portions.whole_pack(food) do
      assert Plates.sizes(food, info, 1.0, true) == [amount], id
    end
  end

  test "a previous whole-bottle preference cannot turn a seasoning into a main", c do
    id = "es-405002"
    sauce = c.foods[id]
    assert sauce["pack"] == 150
    refute Portions.whole_pack(sauce)
    info = Bands.info(sauce)
    assert Plates.sizes(sauce, info, 1.0, true) == [10]
    assert Plates.at_home([10], sauce, info, 150, true) == [10]
    recipe = %{"items" => %{id => 10}}
    assert Portions.options(recipe, c.foods, nil, nil, %{id => true}) == [%{id => 10}]
  end

  test "mandatory cooking blocks a product unless its reviewed role cooks it", c do
    puree = c.foods["beamy-pure-legumi"]
    assert Planner.suggestible_food?(puree["id"], puree)
    refute Planner.suggestible_food?(puree["id"], Map.delete(puree, "cooked_in_recipe"))
  end
end
