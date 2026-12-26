defmodule Dispensa.InventionCatalogueTest do
  use ExUnit.Case, async: true
  import Dispensa.InventionFixtures, only: [meal: 0, meal: 1]
  alias Dispensa.{Invention, Kitchen, Kitchens}

  @today ~D[2026-12-23]

  test "only what the person can eat and buy is offered" do
    mine = fn id, changes -> Kitchens.food(id, Map.merge(%{"brand" => "Mia"}, changes)) end

    foods = %{
      "my-buono" => mine.("my-buono", %{}),
      "my-latte" => mine.("my-latte", %{"ingredients" => "Latte, sale"}),
      "my-ignoto" => mine.("my-ignoto", %{"ingredients" => ""}),
      "my-lontano" => mine.("my-lontano", %{})
    }

    stock = %{
      "tofu-affumicato" => 360,
      "tempeh" => 150,
      "funghi" => 150,
      "my-buono" => 250,
      "my-latte" => 250,
      "my-ignoto" => 250
    }

    changes = %{"foods" => foods, "stock" => stock, "ratings" => %{"tempeh" => 1}}
    meal = meal(changes)
    meal = put_in(meal.body["plan"]["avoid"], ["funghi"])
    shops = %{"preferred" => ["Lidl", "Tigros"], "strict" => false}
    meal = put_in(meal.body["stores"], shops)
    offered = Invention.offered(meal)

    for id <- ~w(tofu-affumicato my-buono olio), do: assert(is_map_key(offered, id), id)

    for id <- ~w(tempeh funghi my-latte my-ignoto my-lontano),
        do: refute(is_map_key(offered, id), id)

    assert map_size(offered) in 60..240
    vemondo = for {_, f} <- offered, String.downcase("#{f["brand"]}") =~ "vemondo", do: f
    assert length(vemondo) > 10

    assert Map.keys(Invention.offered(%{meal | home: true})) |> Enum.sort() ==
             ~w(my-buono olio tofu-affumicato)

    # Who buys only in some shops gets nothing from the others.
    strict = put_in(meal.body["stores"], %{"preferred" => ["Tigros"], "strict" => true})

    for {id, food} <- Invention.offered(strict), not is_map_key(stock, id), id != "olio" do
      refute Dispensa.Stores.outside?(food, ["Tigros"]), id
    end
  end

  test "the goal is what is left of the day, shared with the meals to come" do
    meal = meal()
    assert %{kcal: 620, protein: 37} = Invention.goal(meal)

    eaten = fn slots ->
      for s <- Kitchen.slots(), do: %{slot: s, state: if(s in slots, do: :done, else: :empty)}
    end

    # A rich breakfast is made up for by every other meal, not by this one alone.
    after_breakfast = %{meal | meals: eaten.(["breakfast"]), eaten: %{kcal: 900, protein: 20}}
    assert Invention.goal(after_breakfast).kcal == round(1100 * 31 / 76)
    # And never down to nothing.
    too_much = %{after_breakfast | eaten: %{kcal: 2500, protein: 20}}
    assert Invention.goal(too_much).kcal == 310
  end

  test "what stays open is told: one can of two, one cutlet of a tray" do
    foods = %{
      "cans" => Map.merge(Kitchen.catalog("catalog")["edamame"], %{"id" => "cans"}),
      "tray" =>
        Kitchens.food("tray", %{
          "name" => "Cotolette impanate vegetali (2 × 100 g)",
          "pack" => 200,
          "kcal" => 273,
          "protein" => 10,
          "carbs" => 25,
          "fat" => 14,
          "ingredients" => "Pangrattato, proteine di pisello, sale"
        }),
      "pasta" => Kitchen.catalog("catalog")["sedanini"]
    }

    assert Dispensa.Bands.info(foods["tray"]).role == :patty
    left = &Invention.leftovers(&1, foods, &2)
    assert left.(%{"cans" => 130, "pasta" => 60}, %{}) == []
    assert left.(%{"cans" => 200}, %{"cans" => 260}) == [{"cans", 60}]
    assert left.(%{"tray" => 100}, %{}) == [{"tray", 100}]
    assert left.(%{"tray" => 100}, %{"tray" => 100}) == []

    monday = Kitchen.week_id(@today)
    done = %{"id" => "x", "done" => true, "used" => %{"tray" => 100}}

    body = fn stock ->
      %{"stock" => stock, "weeks" => %{monday => %{"meals" => %{"1-dinner" => done}}}}
    end

    assert Invention.opened(body.(%{"tray" => 100}), foods, @today) == ["tray"]
    assert Invention.opened(body.(%{"tray" => 200}), foods, @today) == []
    assert Invention.opened(body.(%{"tray" => 100}), foods, Date.add(@today, 3)) == []

    cake = "off-4335619023314"

    opened =
      body.(%{cake => 75})
      |> put_in(["weeks", monday, "meals", "1-dinner", "used"], %{cake => 75})

    assert Invention.opened(opened, Kitchen.catalog("catalog"), @today) == [cake]
    assert Invention.opened(opened, Kitchen.catalog("catalog"), Date.add(@today, 1)) == []
  end

  test "every kind of food in the shops has a place, and brands take turns" do
    shops = ~w(Esselunga KoRo Lidl Tigros)
    meal = put_in(meal(%{"stock" => %{}}).body["stores"], %{"preferred" => shops})
    offered = fn day -> Invention.offered(%{meal | minutes: 30, date: Date.add(@today, day)}) end
    first = offered.(0)
    families = for {_, food} <- first, uniq: true, do: Dispensa.Bands.info(food).family

    for family <-
          ~w(ceci fagioli lenticchie edamame lupini tofu tempeh pane) ++
            ["pasta di legumi", "cous cous", "tahina", "semi"],
        do: assert(family in families, family)

    # No band takes the places of the others.
    bands = Enum.frequencies_by(first, fn {_, food} -> Dispensa.Bands.info(food).band end)
    for band <- ~w(P V B T U), do: assert(bands[band] in 20..110, band)

    # The same meal keeps its list, while other days bring other products.
    assert offered.(0) == first
    week = for day <- 0..6, id <- Map.keys(offered.(day)), uniq: true, do: id
    assert length(week) > map_size(first) * 1.4
  end

  test "raw food, waits that can be skipped and half an hour are not a reason to drop a dish" do
    foods = Kitchen.catalog("catalog")

    flour =
      Enum.find_value(foods, fn {id, food} ->
        if Dispensa.Bands.info(food).role == :pan_bread, do: id
      end)

    problem = fn items, step, minutes ->
      dish = %{
        "name" => "Prova",
        "style" => "goloso",
        "items" => Map.new(items, &{&1, 20}),
        "seasoning" => [],
        "steps" => [step],
        "minutes" => minutes
      }

      Dispensa.Invention.Checks.problem(dish, foods, nil)
    end

    for {items, step, minutes} <- [
          {[flour], "Addensa la salsa con la farina.", 10},
          {["fr-peperoni"], "Taglia i peperoni a bastoncini.", 5},
          {["fr-peperoni"], "Salta i peperoni in padella 5 minuti.", 7},
          {["banana"], "Puoi anche prepararla la sera prima.", 5},
          {["banana"], "Se hai tempo, lascia in frigo 1 ora.", 5},
          {["banana"], "Lascia in frigo 1 ora, se vuoi.", 5},
          {["banana"], "Lascia in frigo 1/2 ora.", 30},
          {["banana"], "Cuoci in forno 20 minuti oppure in padella 10 minuti.", 15},
          {["banana"], "Cuoci 10/12 minuti.", 10}
        ],
        do: assert(problem.(items, step, minutes) == nil, step)

    for {items, step, minutes} <- [
          {["patate"], "Taglia le patate.", 10},
          {["fr-peperoni"], "Cuoci i peperoni in forno.", 5},
          {["banana"], "Lascia in frigo 1/2 ora.", 20},
          {["banana"], "Lascia in frigo la sera prima.", 30},
          {["banana"], "Cuoci 40 minuti, se vuoi gira a metà.", 20},
          {["banana"], "Lascia riposare 1,5 ore.", 60}
        ],
        do: assert(problem.(items, step, minutes) == :time, step)
  end

  test "the servings of a cutlet are whole pieces" do
    foods = Kitchen.catalog("catalog")
    items = %{"cotolette-vemondo" => 100, "sedanini" => 60, "olio" => 5}
    infos = Map.new(items, fn {id, _} -> {id, Dispensa.Bands.info(foods[id])} end)
    servings = Dispensa.Plates.servings(items, foods, infos, 1.2, %{})
    assert items in servings
    assert length(servings) > 2

    for s <- servings do
      assert s["cotolette-vemondo"] in [100, 200]
      assert s["olio"] == 5
    end
  end
end
