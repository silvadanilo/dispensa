defmodule Dispensa.EverydayMealsTest do
  @moduledoc """
  Simple meals people actually cook, each from exactly these supplies.
  """
  use ExUnit.Case, async: true

  alias Dispensa.{Kitchen, MealKind, Planner}

  @week "2026-12-21"
  @today ~D[2026-12-22]

  setup_all do
    %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
  end

  defp propose(c, stock, food \\ nil) do
    kitchen = Map.put(Kitchen.initial(), "stock", stock)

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
        {"vegetable balls and green beans",
         %{"tg-garden-gourmet-polpette-vegetali-con-verdure" => 200, "fagiolini" => 200}},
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
    items = propose(c, %{"tg-valfrutta-zuppa-ceci" => 500, "lievito" => 10})
    assert Map.keys(items) == ["lievito", "tg-valfrutta-zuppa-ceci"]
    assert MealKind.of("lunch", Planner.totals(c.foods, items)) == :complete
  end

  @stew "tg-bonduelle-ratatouille"
  @dinner %{"pasta" => 500, "tofu-affumicato" => 180, @stew => 375}

  test "a pack that spoils once opened is finished, dry pasta is not", c do
    items = propose(c, %{"pasta" => 60, "tofu-affumicato" => 180, @stew => 375})
    assert items == %{"pasta" => 60, "tofu-affumicato" => 180, @stew => 375}

    # With other dishes possible, ask for the one using the stew.
    assert %{@stew => 375, "pasta" => pasta} = propose(c, @dinner, @stew)
    assert pasta < 150
  end

  test "an opened pack is finished before the next one", c do
    assert %{@stew => 200} = propose(c, %{@dinner | @stew => 575}, @stew)
    assert %{@stew => 395} = propose(c, %{@dinner | @stew => 395}, @stew)
    assert %{@stew => 375} = propose(c, %{@dinner | @stew => 750}, @stew)
  end

  test "frozen, unknown and family packs keep the ordinary serving", c do
    for patch <- [
          %{"name" => "Ratatouille surgelata"},
          %{"pack" => nil},
          %{"pack" => 900}
        ] do
      food = Map.merge(c.foods[@stew], patch)
      recipe = %{"items" => %{@stew => 180}, "finish" => %{@stew => 400}}
      foods = Map.put(c.foods, @stew, food)
      assert Dispensa.Portions.finish_amounts(recipe, foods, %{@stew => 900}) == %{}
    end
  end

  test "mandatory cooking blocks a product unless its reviewed role cooks it", c do
    puree = c.foods["beamy-pure-legumi"]
    assert Planner.suggestible_food?(puree["id"], puree)
    refute Planner.suggestible_food?(puree["id"], Map.delete(puree, "cooked_in_recipe"))
  end
end
