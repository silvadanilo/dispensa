defmodule Dispensa.CookbookTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Cookbook, Discover, Dishes, Invention, Kitchen, Kitchens, Trials}
  alias Dispensa.Cookbook.Shelf

  @today ~D[2026-12-26]
  @place {~D[2026-12-28], "dinner"}
  @chickpeas "off-8001120910035"
  @home %{"pasta" => 500, @chickpeas => 480, "avena" => 500, "soia" => 1000, "banana" => 300}

  setup_all do
    foods = Kitchen.catalog("catalog")
    body = Kitchen.initial() |> Kitchens.planned(%{}, @today) |> Map.put("stock", @home)
    %{foods: foods, body: body}
  end

  defp kitchen(body, foods, more \\ %{}),
    do: Map.merge(%{body: body, foods: foods, recipes: %{}, today: @today}, more)

  defp search(body, foods, group \\ :main, query \\ ""),
    do: body |> Cookbook.kitchen(foods, body["stock"]) |> Cookbook.search(group, query)

  defp ids(rows), do: Enum.map(rows, & &1.recipe.id)

  defp dish!(id, body, foods, place \\ @place, more \\ %{}) do
    {:ok, dish} = Cookbook.dish(Cookbook.get(id), kitchen(body, foods, more), place)
    dish
  end

  # ---------------------------------------------------------------- search

  test "what can be cooked now comes first, then what misses one or two foods", c do
    rows = search(c.body, c.foods)

    # The oil is a staple, and a recipe with something to check comes after.
    assert hd(rows).recipe.id == "pasta-ceci"
    assert hd(rows).missing == []
    assert "olio extravergine di oliva" in hd(rows).have

    missing = Enum.map(rows, &length(&1.missing))
    assert missing == Enum.sort(missing)
    assert Enum.max(missing) == 2

    assert Enum.find(rows, &(&1.recipe.id == "pasta-ceci-carote")).missing == ["carote"]
    assert "couscous-verdure" not in ids(rows)

    # A dinner comes before a side dish that misses as much.
    assert Enum.find_index(ids(rows), &(&1 == "riso-ceci")) <
             Enum.find_index(ids(rows), &(&1 == "carote-forno"))
  end

  test "a search looks at titles and Italian names, and reaches what misses more", c do
    assert "couscous-verdure" in ids(search(c.body, c.foods, :main, "melanzane"))
    assert ids(search(c.body, c.foods, :main, "tofu brocc")) == ["tofu-broccoli"]
    assert ids(search(c.body, c.foods, :main, "RICCO")) == ["couscous-verdure"]
    assert search(c.body, c.foods, :main, "cioccolato") == []
  end

  test "a recipe without a safe link, and a sweet sauce, are left out" do
    assert Cookbook.get("senza-link") == nil
    assert Cookbook.get("salsa") == nil
    assert Enum.all?(Cookbook.all(), &String.starts_with?(&1.url, "https://"))
  end

  test "the foods decide the group, whatever the word «sweet» says" do
    record = %{
      "id" => "x",
      "title" => "Sweet and Sour Tofu",
      "url" => "https://ricette.example/x",
      "site" => "ricette.example",
      "kind" => "dolce",
      "taste" => "sweet",
      "forms" => ["tofu", "ananas", "peperoni", "riso", "olio"]
    }

    assert [%{group: :main}] = Cookbook.build([record])

    cake = %{record | "title" => "Cheesecake", "forms" => ["tofu", "limone", "farina"]}
    assert [%{group: :sweet}] = Cookbook.build([cake])
  end

  test "an alternative and a family with many products are filled by any of them", c do
    [first | _] = rows = search(c.body, c.foods, :breakfast)
    assert first.recipe.id == "porridge" and first.missing == []
    assert Enum.find(rows, &(&1.recipe.id == "overnight")).missing == ["yogurt vegetale bianco"]

    yogurt =
      c.foods |> Shelf.index([{"generico:yogurt vegetale", nil}]) |> Map.values() |> hd() |> hd()

    body = put_in(c.body, ["stock", yogurt], 500)
    overnight = Enum.find(search(body, c.foods, :breakfast), &(&1.recipe.id == "overnight"))
    assert overnight.missing == []
  end

  test "a product voted «Mai» is not at home, and is never chosen", c do
    body = put_in(c.body, ["ratings", @chickpeas], 1)
    assert Enum.find(search(body, c.foods), &(&1.recipe.id == "pasta-ceci")).missing == ["ceci"]

    case Cookbook.dish(Cookbook.get("pasta-ceci"), kitchen(body, c.foods), @place) do
      {:ok, dish} -> refute is_map_key(dish.meal["items"], @chickpeas)
      {:no_doses, dish} -> assert Enum.all?(dish.ingredients, &(&1.food["id"] != @chickpeas))
    end
  end

  test "what the person avoids, and a dish voted «Mai», do not come back", c do
    body = put_in(c.body, ["plan", "avoid"], ["ceci"])
    refute Enum.any?(ids(search(body, c.foods, :main, "ceci")), &(&1 =~ "ceci"))

    dish = dish!("pasta-ceci", c.body, c.foods)

    body =
      Map.merge(c.body, %{
        "recipes" => %{dish.recipe["id"] => dish.recipe},
        "recipe_ratings" => %{dish.recipe["id"] => 1}
      })

    assert "pasta-ceci" not in ids(search(body, c.foods))
  end

  test "only plain products stand for an ingredient", c do
    needs = Cookbook.all() |> Enum.flat_map(& &1.needs) |> Enum.uniq()
    shelf = Shelf.index(c.foods, needs)

    for {{form, _}, ids} <- shelf, id <- ids do
      food = c.foods[id]
      info = Bands.info(food)
      assert info.eligible and Shelf.plain?(food, info)
      assert info.family in Shelf.families(form)
      assert Dispensa.Planner.suggestible_food?(id, food)
    end

    names = for id <- shelf[{"tofu", nil}], do: String.downcase(c.foods[id]["name"])
    refute Enum.any?(names, &(&1 =~ ~r/affumicat|basilico|olive/))
  end

  test "a product that the kitchen changed leaves the ingredient it was for", c do
    needs = [{"ceci", nil}]
    assert @chickpeas in Shelf.index(c.foods, needs)[{"ceci", nil}]
    foods = put_in(c.foods, [@chickpeas, "duplicate_of"], "mio")
    refute @chickpeas in Shelf.index(foods, needs)[{"ceci", nil}]
  end

  test "coconut milk is a food, not the flavour of a cream, and wine stays on the site", c do
    milk = "off-8018699020850"
    shelf = Shelf.index(c.foods, [{"latte di cocco", nil}, {"crema vegetale", nil}])
    assert milk in shelf[{"latte di cocco", nil}]
    assert milk not in shelf[{"crema vegetale", nil}]

    record = %{
      "id" => "x",
      "title" => "Risotto",
      "url" => "https://ricette.example/x",
      "site" => "ricette.example",
      "kind" => "piatto",
      "taste" => "savoury",
      "forms" => ["riso", "funghi", "vino bianco"],
      "more" => 1
    }

    assert [%{forms: ["riso", "funghi"], more: 2}] = Cookbook.build([record])
  end

  # ----------------------------------------------------------------- doses

  test "pasta e ceci: more energy is more pasta, more proteins are more chickpeas", c do
    items = fn goal ->
      dish!("pasta-ceci", c.body, c.foods, @place, %{goal: goal}).meal["items"]
    end

    light = items.(%{kcal: 500, protein: 25})
    usual = items.(%{kcal: 700, protein: 30})
    hungry = items.(%{kcal: 900, protein: 30})
    assert light["pasta"] < hungry["pasta"]

    low = items.(%{kcal: 700, protein: 22})
    high = items.(%{kcal: 700, protein: 40})
    assert low[@chickpeas] < high[@chickpeas]

    for items <- [light, usual, hungry, low, high] do
      assert items["pasta"] in 50..130
      assert items[@chickpeas] in 80..300
      assert items["olio"] in 4..15
    end
  end

  test "the serving keeps to what is at home, and says what has to be bought", c do
    body = put_in(c.body, ["stock"], %{"pasta" => 60, @chickpeas => 480})
    dish = dish!("pasta-ceci-carote", body, c.foods)
    assert dish.meal["items"]["pasta"] <= 60

    missing = for %{missing: true} = i <- dish.ingredients, do: i.name
    assert missing == ["carote"]
  end

  test "a dough, a side dish and biscuits have no doses", c do
    for id <- ~w(pizza-verdure carote-forno biscotti) do
      recipe = Cookbook.get(id)
      place = {elem(@place, 0), hd(recipe.slots)}
      assert {:no_doses, dish} = Cookbook.dish(recipe, kitchen(c.body, c.foods), place)
      assert length(dish.ingredients) == length(recipe.needs)
      assert Enum.all?(dish.ingredients, &is_nil(&1.qty))
    end
  end

  test "a breakfast is a bowl, and its milk follows the oats", c do
    dish = dish!("porridge", c.body, c.foods, {elem(@place, 0), "breakfast"})
    %{"avena" => oats, "soia" => milk, "banana" => banana} = dish.meal["items"]
    assert oats in 30..90 and banana in 50..150
    assert milk >= 2 * oats
    refute is_map_key(dish.recipe, "total")
  end

  # ------------------------------------------------------------------ dish

  test "the dish is an ordinary recipe with its link and no text of the site", c do
    dish = dish!("pasta-ceci-carote", c.body, c.foods)
    recipe = dish.recipe

    assert %{
             "name" => "Pasta, ceci e carote",
             "link" => "https://ricette.example/pasta-ceci-carote",
             "site" => "ricette.example",
             "at_least" => true
           } = recipe

    assert Cookbook.real?(recipe)
    assert Trials.origin(recipe) == :site
    assert Enum.any?(recipe["steps"], &(&1 =~ "altri 2 ingredienti"))
    assert List.last(recipe["steps"]) == "Aglio, cipolla e spezie: come nella ricetta originale."
    assert recipe["id"] == dish!("pasta-ceci-carote", c.body, c.foods).recipe["id"]
    refute recipe["id"] == dish!("pasta-ceci", c.body, c.foods).recipe["id"]
  end

  defp choose(body, foods, dish) do
    weeks = %{Kitchen.week_id(elem(@place, 0)) => %{"meals" => %{}, "modes" => %{}, "seed" => 1}}
    doc = %{version: 1, body: Map.put(body, "weeks", weeks)}
    shown = %{meal: dish.meal, recipe: dish.recipe, version: 1}
    Discover.choose(doc, shown, @place, %{foods: foods, recipes: %{}, today: @today})
  end

  test "in a meal the shopping list has what is missing, and logging uses the stock", c do
    dish = dish!("pasta-ceci-carote", c.body, c.foods)
    {:ok, body} = choose(c.body, c.foods, dish)
    {date, slot} = @place
    assert Kitchens.meal(body, date, slot)["id"] == dish.recipe["id"]

    known = body["recipes"]
    week = Kitchen.week_id(date)
    carrots = Enum.find(dish.ingredients, &(&1.name == "carote")).food["id"]
    rows = Kitchen.basket(body, c.foods, known, @today, 7).rows
    # Nobody counts the oil before cooking, and the list knows that it is not there.
    assert Enum.sort([carrots, "olio"]) == Enum.sort(Enum.map(rows, & &1.id))

    key = Kitchen.key({Date.day_of_week(date) - 1, slot})
    eaten = Kitchen.toggle_done(body, week, key, known)
    assert eaten["stock"]["pasta"] == 500 - dish.meal["items"]["pasta"]
  end

  test "other grams or another product keep the title and the link", c do
    dish = dish!("pasta-ceci", c.body, c.foods)
    {:ok, body} = choose(c.body, c.foods, dish)
    {date, slot} = @place
    known = body["recipes"]

    more = Map.put(dish.meal["items"], "pasta", 95)
    body = Dishes.put(body, date, slot, more, c.foods, known)
    assert Kitchens.meal(body, date, slot)["id"] == dish.recipe["id"]

    other = dish.meal["items"] |> Map.delete("pasta") |> Map.put("riso", 80)
    body = Dishes.put(body, date, slot, other, c.foods, body["recipes"])
    meal = Kitchens.meal(body, date, slot)
    changed = body["recipes"][meal["id"]]
    assert changed["link"] == dish.recipe["link"]
    assert changed["name"] =~ "Pasta e ceci (con "
    assert changed["items"] == other

    # Of the dish nothing is left: it is another one.
    none = %{"ld-tofu-naturale" => 150, "riso" => 80}
    refute Cookbook.change(dish.recipe, none, c.foods)
  end

  test "a menu can propose it only when it is saved or liked", c do
    recipe = dish!("pasta-ceci", c.body, c.foods).recipe
    id = recipe["id"]
    known = Map.put(c.body, "recipes", %{id => recipe})
    assert {recipes, _} = Invention.liked(known)
    refute is_map_key(recipes, id)

    {:ok, saved} = Invention.save_recipe(c.body, recipe, nil, @today)
    voted = Map.put(known, "recipe_ratings", %{id => 4})

    for body <- [saved, voted] do
      {recipes, votes} = Invention.liked(body)
      # Nobody read how long it takes: it does not go where there is a hurry.
      assert %{"proposed" => true, "hands" => 30} = recipes[id]
      assert votes[id] == 4
    end

    assert [%{"link" => "https://" <> _, "at_least" => true}] = Invention.saved_dishes(saved)
  end

  test "the minutes told for a breakfast without a time keep it out of a shorter meal", c do
    place = {~D[2026-12-28], "breakfast"}
    recipe = dish!("porridge", c.body, c.foods, place).recipe
    id = recipe["id"]
    refute recipe["total"]
    assert Cookbook.unhurried(recipe)["hands"] == 10

    meal = %{"id" => id, "items" => recipe["items"]}
    past = "2026-12-21"

    body =
      c.body
      |> Map.put("recipes", %{id => recipe})
      |> Map.put("weeks", %{past => %{"meals" => %{"0-breakfast" => meal}, "modes" => %{}}})
      |> Kitchen.toggle_done(past, "0-breakfast", %{id => recipe})

    answers = %{"time" => "more", "minutes" => 25}
    {:ok, body} = Trials.put(body, ~D[2026-12-21], "breakfast", answers, body["recipes"])

    timed = Trials.timed(body["recipes"], body)[id]
    assert timed["total"] == 25 and Trials.stated(timed) == nil
    assert Cookbook.unhurried(timed)["hands"] == 25
    assert Trials.untimed(timed) == body["recipes"][id]
  end

  # --------------------------------------------------------------- unlocks

  @shops %{"preferred" => ["Esselunga", "Lidl", "Tigros"], "strict" => false}

  defp unlocks(c, stock, more \\ %{}) do
    body = c.body |> Map.put("stores", @shops) |> Map.merge(more)
    Cookbook.unlocks(body, c.foods, stock, @today)
  end

  defp opened(rows), do: Map.new(rows, &{&1.name, Enum.map(&1.recipes, fn r -> r.id end)})

  test "one more food opens the recipes that miss only that one", c do
    rows = unlocks(c, %{"riso" => 500})

    assert opened(rows) == %{
             "ceci" => ["riso-ceci"],
             "funghi" => ["risotto-funghi"],
             "lenticchie" => ["titolo-strano"]
           }

    for row <- rows do
      assert row.count == length(row.recipes)
      assert Dispensa.Stores.outside?(row.food, @shops["preferred"]) == false
    end
  end

  test "what the list buys and what is written in it is at hand", c do
    stock = %{"riso" => 500}
    listed = %{"list" => [%{"food" => @chickpeas, "name" => "Ceci"}]}
    refute Map.has_key?(opened(unlocks(c, stock, listed)), "ceci")
    refute Map.has_key?(opened(unlocks(c, Map.put(stock, @chickpeas, 100_000))), "ceci")
  end

  test "a food nobody sells in the chosen shops is left out, and so are refused recipes", c do
    stock = %{"riso" => 500}
    body = %{"stores" => %{"preferred" => ["Aldi"], "strict" => false}}

    # Loose vegetables are sold everywhere.
    for row <- unlocks(c, stock, body), do: assert(row.food["store"] in ["Base", "Aldi"])

    avoid = %{"plan" => %{"avoid" => ["funghi"]}}
    refute Map.has_key?(opened(unlocks(c, stock, avoid)), "funghi")

    {:ok, tastes} = Dispensa.Rules.add(%{}, %{"about" => "legumi", "feel" => "never"}, @today)
    assert Map.keys(opened(unlocks(c, stock, tastes))) == ["funghi"]

    # A food at home that is refused opens nothing with what is missing.
    [id | _] = Dispensa.Cookbook.Shelf.index(c.foods, [{"tofu", nil}])[{"tofu", nil}]
    tofu = %{id => 500}
    assert "tofu-broccoli" in List.flatten(Map.values(opened(unlocks(c, tofu))))
    {:ok, tastes} = Dispensa.Rules.add(%{}, %{"about" => "tofu", "feel" => "never"}, @today)
    refute "tofu-broccoli" in List.flatten(Map.values(opened(unlocks(c, tofu, tastes))))
  end

  test "recipes with more to check weigh less, and three foods at most", c do
    rows = unlocks(c, %{"pasta" => 500, @chickpeas => 480, "riso" => 500})
    assert length(rows) <= 3
    names = Enum.map(rows, & &1.name)
    assert Enum.find_index(names, &(&1 == "funghi")) < Enum.find_index(names, &(&1 == "carote"))
  end
end
