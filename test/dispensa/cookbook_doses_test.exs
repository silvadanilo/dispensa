defmodule Dispensa.CookbookDosesTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Cookbook, Kitchen, Kitchens, Portions}
  alias Dispensa.Cookbook.Doses

  @today ~D[2026-12-26]
  @place {~D[2026-12-28], "dinner"}
  @chickpeas "off-8001120910035"
  @tofu "ld-tofu-naturale"
  @lentils "off-3560070829637"
  @home %{"pasta" => 5000, @chickpeas => 4800, "olio" => 500, "carote" => 3000}
  # Two of them never change their ratio more than this.
  @furthest 1.6

  setup_all do
    foods = Kitchen.catalog("catalog")
    body = Kitchen.initial() |> Kitchens.planned(%{}, @today) |> Map.put("stock", @home)
    %{foods: foods, body: body}
  end

  # Invented amounts, for four or for one: only the proportions count.
  defp recipe(amounts, more \\ %{}) do
    record =
      Map.merge(
        %{
          "id" => "prova",
          "title" => "Pasta di prova",
          "url" => "https://ricette.example/prova",
          "site" => "ricette.example",
          "language" => "it",
          "kind" => "piatto",
          "taste" => "savoury",
          "forms" => ["pasta", "ceci", "olio"],
          "amounts" => amounts
        },
        more
      )

    [recipe] = Cookbook.build([record])
    recipe
  end

  defp dish(recipe, c, goal, stock \\ @home) do
    kitchen = %{
      body: Map.put(c.body, "stock", stock),
      foods: c.foods,
      recipes: %{},
      today: @today,
      goal: goal
    }

    {:ok, dish} = Cookbook.dish(recipe, kitchen, @place)
    dish
  end

  defp off(items, a, b, told_a, told_b), do: items[a] / items[b] / (told_a / told_b)

  defp kept?(ratio), do: ratio <= @furthest and ratio >= 1 / @furthest

  @goals [
    %{kcal: 350, protein: 15},
    %{kcal: 700, protein: 30},
    %{kcal: 1100, protein: 30},
    %{kcal: 700, protein: 70}
  ]

  test "very different goals scale the recipe and keep its proportions", c do
    recipe = recipe(%{"pasta" => 320, "ceci" => 240, "olio" => 30})

    dishes =
      for goal <- @goals do
        dish = dish(recipe, c, goal)
        items = dish.meal["items"]
        assert dish.followed
        assert kept?(off(items, "pasta", @chickpeas, 320, 240)), inspect(items)
        assert items["olio"] <= 10
        items
      end

    [light, usual, hungry, strong] = dishes
    assert light["pasta"] < usual["pasta"] and usual["pasta"] <= hungry["pasta"]
    # The biggest plate of pasta of the menus, also for who is very hungry.
    assert hungry["pasta"] <= 120
    # Missing proteins move the chickpeas a little.
    assert usual[@chickpeas] / usual["pasta"] > 240 / 320
    # Out of reach, they still move only a little.
    moved = strong[@chickpeas] / strong["pasta"] / (240 / 320)
    assert moved > 1 and moved < 1.35
  end

  test "a lot of one food and a little of another are never swapped", c do
    for {pasta, ceci} <- [{250, 10}, {10, 250}], goal <- @goals do
      items = dish(recipe(%{"pasta" => pasta, "ceci" => ceci}), c, goal).meal["items"]
      assert kept?(off(items, "pasta", @chickpeas, pasta, ceci)), inspect(items)
    end
  end

  test "a little less at home makes a smaller dish, much less is to buy", c do
    recipe = recipe(%{"pasta" => 320, "ceci" => 320})
    goal = %{kcal: 700, protein: 30}
    full = dish(recipe, c, goal).meal["items"]

    stock = %{@home | "pasta" => round(full["pasta"] * 0.85)}
    dish = dish(recipe, c, goal, stock)
    assert dish.meal["items"]["pasta"] <= stock["pasta"]
    assert dish.meal["items"][@chickpeas] < full[@chickpeas]
    assert kept?(off(dish.meal["items"], "pasta", @chickpeas, 320, 320))
    refute Enum.any?(dish.ingredients, &(&1.name == "pasta" and &1.missing))

    dish = dish(recipe, c, goal, %{@home | "pasta" => 40})
    assert dish.meal["items"]["pasta"] > 40
    assert kept?(off(dish.meal["items"], "pasta", @chickpeas, 320, 320))
    assert Enum.find(dish.ingredients, &(&1.name == "pasta")).missing
  end

  test "a food without an amount takes its usual serving", c do
    recipe =
      recipe(%{"pasta" => 320, "ceci" => 240}, %{"forms" => ["pasta", "ceci", "carote", "olio"]})

    dish = dish(recipe, c, %{kcal: 700, protein: 30})
    items = dish.meal["items"]
    assert dish.followed
    assert items["olio"] in 5..10
    assert items["carote"] in 50..300
    assert kept?(off(items, "pasta", @chickpeas, 320, 240))
  end

  test "a plate that stays small is not bent out of the recipe", c do
    recipe = recipe(%{"carote" => 400, "pasta" => 80}, %{"forms" => ["carote", "pasta"]})
    dish = dish(recipe, c, %{kcal: 900, protein: 60})
    assert kept?(off(dish.meal["items"], "pasta", "carote", 80, 400))
    assert dish.totals.protein < 45
  end

  test "amounts are of dry grains and drained legumes", c do
    told = fn id -> Doses.piece(c.foods[id], 0, 230).told end
    assert told.(@chickpeas) == 230
    assert_in_delta told.(@lentils), 100, 0.1
    assert told.("quinoa") == 575.0
  end

  test "a list without amounts is as before", c do
    record = recipe(%{})
    assert record.amounts == %{}
    goal = %{kcal: 700, protein: 30}
    refute dish(record, c, goal).followed
    # One amount alone says nothing of the proportions.
    one = dish(recipe(%{"pasta" => 320}), c, goal)
    refute one.followed
    assert one.meal["items"] == dish(record, c, goal).meal["items"]
  end

  test "the menus only make the whole dish a little bigger or smaller", c do
    recipe = recipe(%{"pasta" => 320, "ceci" => 240, "olio" => 30})
    composed = dish(recipe, c, %{kcal: 700, protein: 30}).recipe
    base = composed["items"]
    assert composed["proportions"]

    servings = Portions.options(composed, c.foods, {1.8, 0.07}, nil, %{})
    assert length(servings) == 3

    for items <- servings do
      assert_in_delta off(items, "pasta", @chickpeas, base["pasta"], base[@chickpeas]), 1, 0.1
      assert items["olio"] <= base["olio"]
    end

    changed = Cookbook.change(composed, Map.put(base, "pasta", base["pasta"] + 20), c.foods)
    assert changed["linked"] == [Enum.sort(Map.keys(base))]
  end

  test "the menus never cut a wrap or a burger", c do
    foods = for {_, f} <- c.foods, Bands.info(f).role in [:wrap, :soy_burger], do: f
    assert length(foods) > 5

    for food <- foods do
      dish = %{"proportions" => true, "items" => %{food["id"] => 80, @chickpeas => 150}}
      servings = Portions.options(dish, c.foods, {1.8, 0.07}, nil, %{})
      assert length(servings) == 3
      assert Enum.all?(servings, &(&1[food["id"]] == 80)), food["id"]
    end
  end

  test "whatever the recipe says, two main foods never drift too far", c do
    :rand.seed(:exsss, {4, 8, 15})
    ids = ["pasta", "riso", @chickpeas, @tofu, "carote", "banana", @lentils]

    for _ <- 1..300 do
      pieces =
        for id <- Enum.take_random(ids, Enum.random(2..4)) do
          have = Enum.random([0, 0, 60, 200, 2000])
          Doses.piece(c.foods[id], have, Enum.random(5..600))
        end

      goal = %{kcal: Enum.random(300..1200), protein: Enum.random(10..80)}

      with {:ok, items} <- Doses.choose(pieces, goal, style: :plate, scale: 1.0) do
        moves = for p <- pieces, do: items[p.food["id"]] / p.told
        {low, high} = Enum.min_max(moves)
        # Grams are whole.
        assert high / low <= @furthest * 1.05, inspect({items, goal})
      end
    end
  end
end
