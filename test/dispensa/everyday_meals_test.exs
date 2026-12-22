defmodule Dispensa.EverydayMealsTest do
  @moduledoc """
  Simple meals people actually cook, each from exactly these supplies.
  Products missing from the catalogue are stood in for by synthetic ones.
  """
  use ExUnit.Case, async: true

  alias Dispensa.{Kitchen, MealKind, Planner}

  @week "2026-12-21"
  @today ~D[2026-12-22]
  @mixed %{
    "id" => "mixed",
    "brand" => "Prova",
    "store" => "Base",
    "unit" => "g",
    "pack" => 375,
    "name" => "Misto ortaggi al vapore",
    "ingredients" => "Carote, zucchine, fagiolini, acqua, sale",
    "kcal" => 40,
    "protein" => 2,
    "carbs" => 6,
    "fat" => 0.3,
    "source" => "https://example.org/mixed"
  }
  @soup Map.merge(@mixed, %{
          "id" => "soup",
          "pack" => 500,
          "name" => "Zuppa di ceci",
          "ingredients" => "Acqua, ceci, carote, olio extravergine di oliva, sale",
          "kcal" => 75,
          "protein" => 3.5,
          "carbs" => 9,
          "fat" => 2
        })

  setup_all do
    foods = Map.merge(Kitchen.catalog("catalog"), %{"mixed" => @mixed, "soup" => @soup})
    %{foods: foods, recipes: Kitchen.catalog("recipes")}
  end

  defp propose(c, stock) do
    kitchen = Map.put(Kitchen.initial(), "stock", stock)

    request = %{key: {1, "lunch"}, mode: "any", skip: [], food: nil, max_total: nil}

    with {:ok, _, next} <-
           Kitchen.stock_meal(kitchen, @week, c.foods, c.recipes, request, @today),
         do: Kitchen.meals(next, @week)["1-lunch"]["items"]
  end

  for {name, stock} <- [
        {"pasta, smoked tofu and vegetables",
         %{"pasta" => 60, "tofu-affumicato" => 180, "mixed" => 375}},
        {"tempeh, seasoned mushrooms and potatoes",
         %{"tempeh" => 150, "tg-primia-misto-funghi-trifolati" => 190, "patate-pronte" => 125}},
        {"pea pasta, smoked tofu and ratatouille",
         %{
           "ld-fusilli-piselli" => 60,
           "tofu-affumicato" => 180,
           "tg-bonduelle-ratatouille" => 375
         }},
        {"burger and green beans", %{"burger-melanzane" => 200, "fagiolini" => 200}},
        {"lentil pasta, smoked tofu, vegetables and yeast",
         %{"sedanini" => 60, "tofu-affumicato" => 180, "mixed" => 375, "lievito" => 10}},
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

  test "a bowl of soup with yeast is proposed and declared light", c do
    items = propose(c, %{"soup" => 500, "lievito" => 10})
    assert Map.keys(items) == ["lievito", "soup"]
    assert MealKind.of("lunch", Planner.totals(c.foods, items)) == :light
  end

  test "mandatory cooking blocks a product unless its reviewed role cooks it", c do
    puree = c.foods["beamy-pure-legumi"]
    assert Planner.suggestible_food?(puree["id"], puree)
    refute Planner.suggestible_food?(puree["id"], Map.delete(puree, "cooked_in_recipe"))
  end
end
