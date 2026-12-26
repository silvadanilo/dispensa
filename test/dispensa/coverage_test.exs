defmodule Dispensa.CoverageTest do
  @moduledoc """
  What people often cook has a place in the dishes that the app composes.

  `scripts/coverage.exs` shows the gaps that are left, with the reasons.
  """
  use ExUnit.Case, async: true
  alias Dispensa.{Bands, Breakfasts, Kitchen, Pairings, Pieces, Planner, Plates}

  # Ingredients of a recipe, and what the menu leaves to the person. A kind that is not
  # here and that no dish can use is a gap: give it a place, or say here that it has none.
  # `cook_veg` is what `Dispensa.Vegetables` could not tell: mostly onions, never a
  # plate by themselves, and packs that do not say what state they are in.
  @no_place ~w(cook_veg dip spice soak_soup pizza_base sandwich_slice pastry_dough cornmeal
               crumbs small_pasta risotto cold_oil dry_soup tomato_paste salt cooking_cream
               stock_cube dried_mushrooms pizza_dough starch lasagne konjac melting_slice)a

  setup_all do
    foods = Kitchen.catalog("catalog")
    index = Bands.index(foods)

    usable =
      for {id, food} <- foods,
          info = index[id],
          info.eligible,
          Planner.suggestible_food?(id, food),
          do: info

    %{foods: foods, usable: usable, table: Pairings.table()}
  end

  test "every kind of food with ten products or more has a place, or a reason", c do
    light = Breakfasts.roles()

    gaps =
      for {role, count} <- Enum.frequencies_by(c.usable, & &1.role),
          count >= 10,
          not Plates.role?(role) and role not in light and role not in @no_place,
          do: {role, count}

    assert gaps == []
  end

  test "a plate can hold the pairs that are common in real recipes", c do
    kinds = Enum.group_by(c.usable, & &1.family)

    pairs =
      for line <- File.stream!("test/fixtures/common_pairs.txt"),
          do: line |> String.trim() |> String.split(" + ")

    assert length(pairs) > 100

    missing =
      for [a, b] <- pairs,
          held =
            for(x <- kinds[a] || [], y <- kinds[b] || [], do: Plates.together?(x, y, c.table)),
          true not in held,
          do: {a, b}

    assert missing == []
  end

  test "a second vegetable is half a serving, and only one that goes with the first", c do
    kitchen = %{
      body: Dispensa.Kitchens.planned(Kitchen.initial()),
      foods: c.foods,
      minutes: 30,
      month: 7
    }

    items = %{"tofu-affumicato" => 180, "pomodorini" => 200, "riso" => 80}
    assert "W" in Pieces.open_bands(items, c.foods)

    options = Pieces.additions(kitchen, items, "W")
    assert options != []
    first = Bands.info(c.foods["pomodorini"])
    assert Enum.all?(options, &Plates.second_of?(&1.info, first, c.table))

    new = hd(options)
    both = Pieces.add(kitchen, items, new.id)
    alone = Pieces.add(kitchen, Map.delete(items, "pomodorini"), new.id)
    assert both[new.id] < alone[new.id]
    refute "W" in Pieces.open_bands(both, c.foods)

    # It stays the smaller one when it changes, and still goes with the first.
    changed = Pieces.alternatives(kitchen, both, new.id)
    assert Enum.all?(changed, &Plates.second_of?(&1.info, first, c.table))

    pieces = for {id, qty} <- both, do: {c.foods[id], Bands.info(c.foods[id]), qty}
    title = Plates.title(pieces)
    assert title =~ "pomodorini"
    assert title =~ new.info.family
  end

  test "what is left at home is enough for a second vegetable, not for the only one", c do
    # The least broccoli of a second serving is under that of a first one.
    info = Bands.info(c.foods["broccoli"])
    least = fn info -> c.foods["broccoli"] |> Plates.sizes(info, 1.0, false) |> Enum.min() end
    left = least.(Map.put(info, :second, true))
    assert left < least.(info)

    stock = %{"tofu-affumicato" => 180, "carote" => 200, "riso" => 80, "broccoli" => left}
    body = Dispensa.Kitchens.planned(Kitchen.initial()) |> Map.put("stock", stock)
    kitchen = %{body: body, foods: c.foods, minutes: 60, month: 12, home: true}
    ids = fn items, band -> for o <- Pieces.additions(kitchen, items, band), do: o.id end

    plate = Map.take(stock, ["tofu-affumicato", "riso"])
    refute "broccoli" in ids.(plate, "V")
    assert "broccoli" in ids.(Map.put(plate, "carote", 200), "W")
  end

  test "another product in the place of the first vegetable keeps its serving", c do
    kitchen = %{body: Dispensa.Kitchens.planned(Kitchen.initial()), foods: c.foods, month: 7}
    # A hundred grams of lettuce are a plateful, half a pack of tomatoes is not.
    items = %{"tofu-affumicato" => 180, "fr-lattuga" => 100, "pomodorini" => 125, "riso" => 80}

    salads =
      for o <- Pieces.alternatives(kitchen, items, "fr-lattuga"), o.info.role == :salad, do: o.qty

    assert salads != []
    assert Enum.all?(salads, &(&1 >= 75)), inspect(salads)
  end

  test "looking for what is enough only as a second vegetable finds a dish", c do
    left = %{"tofu-affumicato" => 180, "carote" => 200, "riso" => 160, "broccoli" => 100}
    body = Dispensa.Kitchens.planned(Kitchen.initial()) |> Map.put("stock", left)
    today = ~D[2026-12-21]

    offers =
      Dispensa.Offers.find(body, today, "dinner", c.foods, Kitchen.catalog("recipes"), today, %{
        home: true,
        with: ["broccoli"],
        query: ""
      })

    dishes = for list <- [offers.home, offers.longer], o <- list, do: o.meal["items"]
    assert Enum.any?(dishes, &(&1["broccoli"] && &1["carote"])), inspect(dishes)
  end

  test "a plate can have two condiments, and only two that go together", c do
    kitchen = %{body: Dispensa.Kitchens.planned(Kitchen.initial()), foods: c.foods, month: 7}
    soy = of_role(c, :soy_sauce)
    items = %{"tofu-affumicato" => 180, "broccoli" => 200, "riso" => 80, soy => 10}
    first = Bands.info(c.foods[soy])

    assert "S" in Pieces.open_bands(items, c.foods)
    options = Pieces.additions(kitchen, items, "S")
    assert Enum.any?(options, &(&1.info.family == "semi"))
    assert Enum.all?(options, &Plates.finish_of?(&1.info, first, c.table))

    seeds = Enum.find(options, &(&1.info.family == "semi"))
    both = Pieces.add(kitchen, items, seeds.id)
    refute "S" in Pieces.open_bands(both, c.foods)
    assert Pieces.additions(kitchen, both, "S") == []

    # A condiment that changes still goes with the other one.
    for id <- [soy, seeds.id], option <- Pieces.alternatives(kitchen, both, id) do
      other = Bands.info(c.foods[hd([soy, seeds.id] -- [id])])

      assert Plates.finish_of?(option.info, other, c.table) or
               Plates.finish_of?(other, option.info, c.table),
             option.id
    end

    # The second one stays out of the name, both are in the steps.
    recipe = recipe(c, both)
    assert recipe["name"] == recipe(c, items)["name"]
    assert Enum.any?(recipe["steps"], &(&1 =~ "salsa di soia"))
    assert Enum.any?(recipe["steps"], &(&1 =~ "semi"))
  end

  test "ketchup, mustard, capers and vinegar are never the only condiment", c do
    kitchen = %{body: Dispensa.Kitchens.planned(Kitchen.initial()), foods: c.foods, month: 7}
    plate = %{"tofu-affumicato" => 180, "pomodorini" => 200, "patate" => 250}
    only = [:capers, :mustard, :ketchup, :vinegar]

    offered = fn items, band ->
      for o <- Pieces.additions(kitchen, items, band), do: o.info.role
    end

    assert offered.(plate, "T") != []
    refute Enum.any?(offered.(plate, "T"), &(&1 in only))

    mayo = of_role(c, :mayo)
    assert :ketchup in offered.(Map.put(plate, mayo, 15), "S")

    # On friselle nobody wants it.
    friselle = of_role(c, :frisella)
    refute :ketchup in offered.(%{"tofu-affumicato" => 180, friselle => 60, mayo => 15}, "S")

    for o <- Pieces.alternatives(kitchen, Map.put(plate, mayo, 15), mayo),
        do: refute(o.info.role in only)
  end

  test "what is at home makes a plate with two compatible condiments", c do
    for {first, second, fits?} <- [{:soy_sauce, :seeds, true}, {:soy_sauce, :ketchup, false}] do
      one = of_role(c, first)
      two = of_role(c, second)

      stock = %{
        "tofu-affumicato" => 180,
        "broccoli" => 200,
        "riso" => 80,
        one => 100,
        two => 100
      }

      body = Dispensa.Kitchens.planned(Kitchen.initial()) |> Map.put("stock", stock)
      today = ~D[2026-12-21]

      offers =
        Dispensa.Offers.find(body, today, "dinner", c.foods, Kitchen.catalog("recipes"), today, %{
          home: true,
          with: [one, two],
          query: ""
        })

      dishes = for list <- [offers.home, offers.longer], o <- list, do: o.meal["items"]
      assert Enum.any?(dishes, &(&1[one] && &1[two])) == fits?, inspect(dishes)
    end
  end

  test "ready polenta is a base, browned in slices", c do
    plate = %{"tofu-affumicato" => 180, "broccoli" => 200}
    stock = Map.put(plate, of_role(c, :grill_polenta), 500)
    body = Dispensa.Kitchens.planned(Kitchen.initial()) |> Map.put("stock", stock)
    kitchen = %{body: body, foods: c.foods, month: 1, home: true}

    assert [polenta] = Pieces.additions(kitchen, plate, "B")

    assert polenta.qty in 120..200
    recipe = recipe(c, Map.put(plate, polenta.id, polenta.qty))
    assert Enum.any?(recipe["steps"], &(&1 =~ "polenta pronta a fette"))
  end

  defp recipe(c, items),
    do: Plates.recipe(for({id, q} <- items, do: {c.foods[id], Bands.info(c.foods[id]), q}))

  # The same product every time, the first of its role.
  defp of_role(c, role) do
    Enum.min(
      for {id, food} <- c.foods,
          info = Bands.info(food),
          info.role == role,
          info.eligible,
          Planner.suggestible_food?(id, food),
          do: id
    )
  end

  test "ordinary bread and plain seeds have a place at breakfast", c do
    role = &Bands.info(c.foods[&1]).role
    plain = Map.reject(c.foods, fn {id, _} -> role.(id) in [:sweet_bread, :rusks] end)

    toasts =
      for {_, %{"template" => "colazione-" <> _} = recipe} <- breakfasts(plain, []),
          {id, _} <- recipe["items"],
          role.(id) == :bread,
          recipe["template"] != "colazione-avocado-toast",
          do: c.foods[id]["name"]

    assert toasts != []
    refute Enum.any?(toasts, &(&1 =~ ~r/oliv|cipoll|pomodor/i))

    seeds = for {id, food} <- c.foods, food["name"] =~ ~r/^semi di (chia|zucca)/iu, do: id
    bowls = for {_, r} <- breakfasts(c.foods, seeds), Enum.any?(seeds, &r["items"][&1]), do: r
    assert bowls != []

    assert Enum.all?(
             bowls,
             &(&1["name"] =~ "semi" or Enum.any?(&1["steps"], fn s -> s =~ "semi" end))
           )
  end

  defp breakfasts(foods, must) do
    Breakfasts.complete(%{}, foods, %{
      must: if(must == [], do: [], else: [MapSet.new(must)]),
      requested: [{0, "breakfast"}],
      stores: %{"preferred" => ["Esselunga"], "strict" => false}
    })
  end
end
