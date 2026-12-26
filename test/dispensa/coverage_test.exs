defmodule Dispensa.CoverageTest do
  @moduledoc """
  What people often cook has a place in the dishes that the app composes.

  `scripts/coverage.exs` shows the gaps that are left, with the reasons.
  """
  use ExUnit.Case, async: true
  alias Dispensa.{Bands, Breakfasts, Kitchen, Pairings, Pieces, Planner, Plates}

  # Ingredients of a recipe, and what the menu leaves to the person. A kind that is not
  # here and that no dish can use is a gap: give it a place, or say here that it has none.
  @no_place ~w(cook_veg dip spice soak_soup vinegar ketchup pizza_base sandwich_slice
               pastry_dough cornmeal crumbs small_pasta risotto mustard cold_oil capers dry_soup
               tomato_paste salt cooking_cream stock_cube grill_polenta dried_mushrooms
               pizza_dough starch lasagne konjac melting_slice)a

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
