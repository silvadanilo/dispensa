defmodule Dispensa.OffersTest do
  @moduledoc """
  The dishes a person can choose for one meal, first of all with nothing but what
  is at home. Made-up kitchens and the real catalogue.
  """
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Dishes, Ideas, Invention, Kitchen, Kitchens, Offers}
  alias Dispensa.{Planner, Rules, Stock, Times}

  # A Tuesday: half an hour for dinner, a quarter of an hour for lunch.
  @today ~D[2026-12-22]
  @stew "tg-bonduelle-ratatouille"
  @soup "tg-valfrutta-zuppa-ceci"
  @balls "tg-garden-gourmet-polpette-vegetali-con-verdure"
  @lentils %{"sedanini" => 250, "tofu-affumicato" => 360, @stew => 375, "lievito" => 100}

  @pantry %{
    "tofu-affumicato" => 360,
    "tempeh" => 150,
    "ceci" => 240,
    @stew => 375,
    "funghi" => 400,
    "carote" => 500,
    "sedanini" => 250,
    "riso" => 500,
    "pane" => 200,
    "tahina" => 100,
    "lievito" => 100
  }

  setup_all do
    c = %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
    kitchen = body(@pantry)

    Map.merge(c, %{
      pantry_dinner: find(c, kitchen),
      pantry_lunch: find(c, kitchen, %{slot: "lunch"})
    })
  end

  defp body(stock, change \\ & &1) do
    Kitchen.initial()
    |> Kitchens.planned(%{"stores" => []}, @today)
    |> Map.put("stock", stock)
    |> change.()
  end

  defp find(c, body, ask \\ %{}) do
    {slot, ask} = Map.pop(ask, :slot, "dinner")
    {date, ask} = Map.pop(ask, :date, @today)
    ask = Map.merge(%{home: true, with: [], query: ""}, ask)
    Offers.find(body, date, slot, c.foods, c.recipes, @today, ask)
  end

  defp items(%{meal: meal, recipe: recipe}), do: meal["items"] || recipe["items"]
  defp ids(offer), do: offer |> items() |> Map.keys() |> Enum.sort()
  # A spoon of oil can finish any of them.
  defp main(offer), do: ids(offer) -- ["olio"]
  defp names(offers), do: for(o <- offers, do: o.recipe["name"])
  defp uses?(offer, id), do: is_map_key(items(offer), id)

  # What a person really cooks, each time from exactly these supplies.
  for {name, stock} <- [
        {"pasta, smoked tofu and ratatouille",
         %{"pasta" => 60, "tofu-affumicato" => 180, @stew => 375}},
        {"tempeh, seasoned mushrooms and potatoes",
         %{"tempeh" => 150, "tg-primia-misto-funghi-trifolati" => 190, "patate-pronte" => 125}},
        {"pea pasta, smoked tofu and ratatouille",
         %{"ld-fusilli-piselli" => 60, "tofu-affumicato" => 180, @stew => 375}},
        {"burger and green beans", %{"burger-melanzane" => 200, "fagiolini" => 200}},
        {"lentil pasta, smoked tofu, ratatouille and yeast",
         %{"sedanini" => 60, "tofu-affumicato" => 180, @stew => 375, "lievito" => 10}},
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
        {"tempeh and purée", %{"tempeh" => 150, "beamy-pure-legumi" => 80}},
        {"chickpea soup with yeast", %{@soup => 500, "lievito" => 10}},
        {"vegetable balls and green beans", %{@balls => 200, "fagiolini" => 200}}
      ] do
    @stock stock
    test "#{name} comes first when it is what there is at home", c do
      assert %{home: [first | _]} = find(c, body(@stock))
      assert main(first) == Enum.sort(Map.keys(@stock))
      assert Planner.stocked?(items(first), Stock.with_staples(@stock))
    end
  end

  test "a double dinner reserves two outside portions, even across weeks", c do
    id = "cotolette-vemondo"
    date = Date.end_of_week(@today)
    tomorrow = Date.add(date, 1)
    dinner = %{"id" => "original", "items" => Kitchens.plate("dinner")}

    weeks = %{
      Kitchen.week_id(date) => %{"meals" => %{"6-dinner" => dinner}, "seed" => 1},
      Kitchen.week_id(tomorrow) => %{"meals" => %{}, "seed" => 1}
    }

    body =
      body(%{id => 100, "riso" => 150, "funghi" => 300})
      |> Map.put("weeks", weeks)
      |> Map.put("stores", %{"strict" => true, "preferred" => ["Esselunga", "Tigros"]})

    dish = %{
      "id" => "saved-cutlet",
      "name" => "Cotoletta con riso",
      "items" => %{id => 100, "riso" => 70},
      "seasoning" => [],
      "minutes" => 15,
      "steps" => ["Cuoci la cotoletta e il riso."]
    }

    {:ok, body} = Invention.save(body, dish, @today)
    {:ok, double} = Kitchen.double(body, date, "dinner", c.recipes, true)
    ask = %{date: date, home: false, with: [id]}
    empty = %{home: [], longer: [], saved: [], shop: [], book: []}
    assert find(c, double, ask) == empty

    enough = put_in(double, ["stock", id], 200)
    assert %{home: [_ | _], saved: [_]} = offers = find(c, enough, ask)
    for offer <- offers.home ++ offers.shop ++ offers.saved, do: assert(items(offer)[id] == 100)

    change = %{"after" => 200, "unit" => "g", "expiry" => Date.to_iso8601(date)}
    expires = Map.put(enough, "imports", %{"sample" => %{"changes" => %{id => change}}})
    assert find(c, expires, ask) == empty

    other = %{"id" => "other", "items" => %{id => 100}, "pin" => true}
    reserved = Kitchen.put_meal(enough, tomorrow, "dinner", other, c.recipes)
    assert find(c, reserved, ask) == empty

    logged =
      Kitchen.put_meal(reserved, tomorrow, "dinner", Map.put(other, "done", true), c.recipes)

    assert Offers.for_meal(logged, c.foods, c.recipes, date, "dinner", @today)[id] == 100
  end

  test "every dish is made with what is at home, in the quantity that is there", c do
    body = body(@pantry)

    later = find(c, body, %{slot: "lunch", date: Date.add(@today, 4)})

    for offers <- [c.pantry_dinner, c.pantry_lunch, later] do
      assert length(offers.home) >= 8
      assert offers.shop == [] and offers.book == []

      for offer <- offers.home ++ offers.longer do
        assert Planner.stocked?(items(offer), Stock.with_staples(@pantry)),
               "#{offer.recipe["name"]}: #{inspect(items(offer))}"
      end

      all = names(offers.home) ++ names(offers.longer)
      assert all == Enum.uniq(all)
    end
  end

  test "the list follows what is bought, eaten and finished", c do
    tofu = "tofu-affumicato"
    offers = fn stock -> find(c, body(stock)).home end
    before = offers.(@pantry)
    assert Enum.any?(before, &uses?(&1, tofu))

    finished = offers.(%{@pantry | tofu => 0})
    assert finished != []
    refute Enum.any?(finished, &uses?(&1, tofu))
    assert length(finished) < length(before)

    # What is left of the pack is a smaller serving, not a dish to give up.
    left = offers.(%{@pantry | tofu => 110})
    assert Enum.any?(left, &uses?(&1, tofu))
    for offer <- left, uses?(offer, tofu), do: assert(items(offer)[tofu] <= 110)

    # A handful of rice is not a serving for anyone.
    refute Enum.any?(offers.(%{@pantry | "riso" => 15}), &uses?(&1, "riso"))
  end

  test "food that expires before the meal is not at home for it", c do
    change = %{"after" => 150, "unit" => "g", "expiry" => "2026-12-23"}
    dated = &Map.put(&1, "imports", %{"sample" => %{"changes" => %{"tempeh" => change}}})
    body = body(@pantry, dated)
    assert Enum.any?(find(c, body).home, &uses?(&1, "tempeh"))
    later = find(c, body, %{date: Date.add(@today, 2)})
    assert later.home != []
    refute Enum.any?(later.home ++ later.longer, &uses?(&1, "tempeh"))
  end

  test "a dish is offered once, as it can be made now when that is possible", c do
    # Enough for a serving, a bit less than the one with something to buy.
    stock = %{"ld-farina-ceci" => 84, "fr-cime-di-rapa" => 165, "patate" => 260}
    ask = %{home: false, with: ["ld-farina-ceci", "fr-cime-di-rapa"]}
    offers = find(c, body(stock), ask)
    name = "Frittata di ceci con cime di rapa e patate"
    assert [made] = for(o <- offers.home, o.recipe["name"] == name, do: o)
    for {id, qty} <- items(made), id != "olio", do: assert(qty <= stock[id])

    assert offers.shop != []

    # Only a quicker version, with another product, can stand beside it.
    ready = Map.new(offers.home, &{&1.recipe["name"], &1.recipe["total"]})
    for %{recipe: r} <- offers.shop, now = ready[r["name"]], do: assert(r["total"] < now)
    ids = for {_, list} <- offers, o <- list, do: o.recipe["id"]
    assert ids == Enum.uniq(ids)
  end

  test "what takes longer than the meal allows is apart, and says so", c do
    offers = c.pantry_lunch
    assert Times.limit("15") == 15
    assert offers.longer != []
    for o <- offers.home, do: assert(Times.needed(o.recipe) <= 15)
    for o <- offers.longer, do: assert(Times.needed(o.recipe) > 15)

    # Who asks for something in particular sees all of it together.
    asked = find(c, body(@pantry), %{slot: "lunch", with: ["funghi"]})
    assert asked.longer == []
    assert Enum.any?(asked.home, &(Times.needed(&1.recipe) > 15))
    for o <- asked.home, do: assert(uses?(o, "funghi"))
  end

  test "legume pasta with smoked tofu and ratatouille is made in a quarter of an hour", c do
    offers = find(c, body(@lentils), %{slot: "lunch"})
    name = "Sedanini di lenticchie rosse con tofu affumicato e ratatouille"

    assert [%{recipe: %{"total" => 15}} | _] =
             for(o <- offers.home, o.recipe["name"] == name, do: o)

    # Durum wheat pasta boils longer: a quarter of an hour is enough, five
    # minutes are not.
    wheat = @lentils |> Map.delete("sedanini") |> Map.put("pasta", 500)
    offers = find(c, body(wheat), %{slot: "lunch"})
    assert Enum.any?(offers.home, &uses?(&1, "pasta"))

    hurry = &Map.put(&1, "weekly_modes", Map.new(0..6, fn day -> {"#{day}-lunch", "5"} end))
    offers = find(c, body(wheat, hurry), %{slot: "lunch"})
    refute Enum.any?(offers.home, &uses?(&1, "pasta"))
    assert [_ | _] = longer = Enum.filter(offers.longer, &uses?(&1, "pasta"))
    assert Enum.all?(longer, &(&1.recipe["total"] >= 20))
  end

  test "votes and foods to avoid hold here too, and a favourite comes first", c do
    name = "Sedanini di lenticchie rosse con tofu affumicato e funghi"
    dish = Enum.find(c.pantry_dinner.home, &(&1.recipe["name"] == name)).recipe
    remember = &Dispensa.DynamicRecipes.remember(&1, dish)
    vote = fn n -> &put_in(remember.(&1), [Access.key("recipe_ratings", %{}), dish["id"]], n) end

    assert hd(find(c, body(@pantry, vote.(5))).home).recipe["name"] == dish["name"]
    refute dish["name"] in names(find(c, body(@pantry, vote.(1))).home)

    refused = &put_in(&1, [Access.key("ratings", %{}), "tempeh"], 1)
    offers = find(c, body(@pantry, refused))
    refute Enum.any?(offers.home ++ offers.longer, &uses?(&1, "tempeh"))
  end

  test "a vegan mark without ingredients cannot override a plan exclusion in any list", c do
    tofu = "off-17752275"
    kitchen = body(%{tofu => 300, "riso" => 150, "carote" => 250})
    assert tofu in Offers.starters(kitchen, c.foods, "dinner")
    assert [offer | _] = find(c, kitchen, %{with: [tofu]}).home
    assert uses?(offer, tofu)

    saved = Map.put(offer.recipe, "name", "Cena speciale")
    c = %{c | recipes: Map.put(c.recipes, saved["id"], saved)}

    # The book lookup concerns this saved recipe and the products it uses.
    ids = Map.keys(Stock.with_staples(kitchen["stock"])) ++ Map.keys(saved["items"])
    book = %{c | foods: Map.take(c.foods, ids)}
    assert [_] = find(book, kitchen, %{query: "cena speciale"}).book

    excluded = put_in(kitchen, ["plan", "avoid"], ["sesamo"])
    refute tofu in Offers.starters(excluded, c.foods, "dinner")
    assert find(book, excluded, %{query: "cena speciale", home: false}).book == []

    assert find(c, excluded, %{with: [tofu], home: false}) == %{
             saved: [],
             home: [],
             longer: [],
             shop: [],
             book: []
           }
  end

  test "a dish is found by its name or by its products, however they are written", c do
    kitchen = body(@pantry)
    wanted = Enum.sort(["sedanini", "tofu-affumicato", @stew])

    for query <- [
          "sedanini di lenticchie con tofu affumicato e la ratatouille",
          "SEDANINI ratatouille tofu",
          "Sedanini, tofu affumicato, ratatouille"
        ] do
      assert [first | _] = find(c, kitchen, %{query: query}).home
      assert wanted -- ids(first) == []
    end

    for o <- find(c, kitchen, %{query: "tèmpeh"}).home, do: assert(uses?(o, "tempeh"))
    # One carrot, one mushroom.
    for {query, id} <- [{"carota", "carote"}, {"fungo", "funghi"}] do
      assert [_ | _] = home = find(c, kitchen, %{query: query}).home
      assert Enum.any?(home, &uses?(&1, id))
    end

    assert find(c, kitchen, %{query: "pizza"}) == %{
             saved: [],
             home: [],
             longer: [],
             shop: [],
             book: []
           }

    assert Offers.words("Pasta con le Zucchine e il tofu") == ~w(pasta zucchine tofu)
    assert Offers.words(" a e il ") == []
  end

  test "the dish of now is found when it is looked for, and not proposed as another", c do
    items = Map.take(@pantry, ["tempeh", "funghi"]) |> Map.put("riso", 80)

    kitchen =
      body(@pantry, fn body ->
        body =
          put_in(body, ["weeks", "2026-12-21"], %{"meals" => %{}, "modes" => %{}, "seed" => 1})

        Dishes.put(body, @today, "dinner", items, c.foods, c.recipes)
      end)

    now = kitchen["recipes"][Kitchens.meal(kitchen, @today, "dinner")["id"]]["name"]
    assert now =~ "empeh"
    refute now in names(find(c, kitchen).home)
    assert now in names(find(c, kitchen, %{query: now}).home)
  end

  test "with some shopping the dish says what is missing, never alone", c do
    kitchen = body(Map.drop(@lentils, [@stew]))
    stock = Offers.at_home(kitchen, c.foods, @today, @today)
    offers = find(c, kitchen, %{home: false, query: "sedanini tofu affumicato ratatouille"})
    assert [first | _] = offers.shop
    assert Enum.any?(Offers.lacking(items(first), stock), &(&1 =~ "ratatouille"))

    all = find(c, kitchen, %{home: false})
    assert all.home != [] and all.shop != []
    for o <- all.shop, do: assert(Offers.lacking(items(o), stock) != [])
    for o <- all.home ++ all.longer, do: assert(Offers.stocked?(items(o), stock))

    # Twice as much as there is: nothing at home is enough for it.
    assert Offers.lacking(%{"sedanini" => 251, "lievito" => 100}, stock) == ["sedanini"]
  end

  test "the dishes of the person are found with their words", c do
    mine = %{
      "id" => "mia-1",
      "name" => "Insalatona della nonna",
      "mode" => "manual",
      "slots" => ["dinner"],
      "items" => %{"carote" => 200, "pane" => 60}
    }

    recipes = Map.put(c.recipes, "mia-1", mine)
    foods = Map.take(c.foods, Map.keys(Stock.with_staples(@pantry)))
    book = %{c | recipes: recipes, foods: foods}
    query = %{query: "insalatona nonna"}

    assert ["Insalatona della nonna"] = names(find(book, body(@pantry), query).book)

    short = body(%{@pantry | "carote" => 50})
    assert find(book, short, query).book == []
    assert [_] = find(book, short, Map.put(query, :home, false)).book
  end

  test "oil is in every kitchen until the person counts it", c do
    assert Offers.stocked?(%{"olio" => 10}, Offers.at_home(body(%{}), c.foods, @today, @today))
    counted = Offers.at_home(body(%{"olio" => 0}), c.foods, @today, @today)
    assert Offers.lacking(%{"olio" => 10}, counted) == ["olio"]
    assert find(c, body(%{})) == %{saved: [], home: [], longer: [], shop: [], book: []}
  end

  test "breakfast and snack have their own dishes from the pantry", c do
    stock = %{"avena" => 500, "latte-avena" => 1000, "banana" => 360, "arachidi" => 300}

    for slot <- ~w(breakfast snack) do
      offers = find(c, body(stock), %{slot: slot})
      assert offers.home != []

      for o <- offers.home ++ offers.longer do
        assert slot in o.recipe["slots"]
        assert Planner.stocked?(items(o), Stock.with_staples(stock))
      end
    end
  end

  test "what starts a dish: first the things to finish, never what is refused", c do
    kitchen = body(@pantry)
    starters = Offers.starters(kitchen, c.foods, "dinner")
    assert Enum.sort(starters) == Enum.sort(Map.keys(@pantry) -- ["tahina", "lievito"])
    bands = Enum.map(starters, &Bands.order(Bands.info(c.foods[&1]).band))
    assert bands == Enum.sort(bands)
    assert ["funghi" | _] = Offers.starters(kitchen, c.foods, "dinner", %{"funghi" => "domani"})
    refused = put_in(kitchen, [Access.key("ratings", %{}), "tempeh"], 1)
    refute "tempeh" in Offers.starters(refused, c.foods, "dinner")
    finished = put_in(kitchen, ["stock", "tempeh"], 0)
    refute "tempeh" in Offers.starters(finished, c.foods, "dinner")
  end

  test "an empty list has a reason", c do
    why = fn stock -> Offers.why_none(body(stock), c.foods, "dinner") end
    assert why.(%{}) == :empty
    assert why.(%{"riso" => 0}) == :empty
    assert why.(%{"riso" => 500, "carote" => 500}) == :protein
    assert why.(%{"tofu-affumicato" => 180}) == :side
    assert why.(%{"tofu-affumicato" => 180, "riso" => 500}) == :other
    assert why.(%{@soup => 500}) == :other
  end

  test "a search that finds nothing remembers what the person refused", c do
    why = fn change, query -> Offers.barred(body(%{}, change), c.foods, query) end
    assert why.(& &1, "sedanini con tofu") == nil
    assert why.(& &1, "inesistente") == nil

    strict = &Map.put(&1, "stores", %{"preferred" => ["Aldi"], "strict" => true})
    assert {:shops, shops} = why.(strict, "sedanini di lenticchie")
    assert "Lidl" in shops and "Aldi" not in shops

    assert {:shops, shops} = why.(strict, "seitan")
    assert shops == Enum.sort(Enum.uniq(shops))
    assert "Aldi" not in shops
    assert ~w(Carrefour Conad Coop Esselunga Eurospin Lidl Pam) -- shops == []

    assert why.(strict, "seitan inesistente") == nil
    # What is at home can be cooked, wherever it was bought.
    assert why.(&put_in(strict.(&1), ["stock", "sedanini"], 250), "sedanini") == nil

    tempeh = for {id, food} <- c.foods, Bands.info(food).family == "tempeh", do: id
    never = &Map.put(&1, "ratings", Map.new(tempeh, fn id -> {id, 1} end))
    offers = find(c, body(%{}, never), %{home: false, query: "tempeh"})
    assert offers.shop == [] and offers.home == []
    assert why.(never, "tempeh e riso") == :never
    assert why.(&put_in(&1, ["plan", "avoid"], ["tempeh"]), "tempeh") == :never
  end

  test "a pause on an idea holds for a saved one with other brands", c do
    {ideas, _} = Ideas.candidates(body(%{}), c.foods, %{month: 1})
    template = "idea-polenta-lenticchie-funghi-trifolati"
    {_, idea} = Enum.find(ideas, fn {_, r} -> r["template"] == template end)
    old = Enum.find(Map.keys(idea["items"]), &(Bands.info(c.foods[&1]).family == "polenta"))
    [new | _] = Ideas.alternatives(idea, idea["items"], old, body(%{}), c.foods, %{month: 1})
    items = idea["items"] |> Map.delete(old) |> Map.put(new, idea["items"][old])
    other = Ideas.change(idea, idea["items"], items, c.foods)

    {:ok, body} = Invention.save_recipe(body(items), other, nil, @today)
    saved = fn body -> for(o <- find(c, body, %{}).saved, do: o.recipe["id"]) end
    assert saved.(body) == [other["id"]]

    topic = %{
      "about" => "dish:" <> template,
      "name" => idea["name"],
      "foods" => Map.keys(idea["items"]),
      "feel" => "pause",
      "days" => 14
    }

    {:ok, paused} = Rules.add(body, topic, @today)
    assert saved.(paused) == []
  end

  test "a saved dish says the minutes it took here", c do
    dish = %{
      "id" => "saved-tempeh",
      "name" => "Tempeh con riso",
      "items" => %{"tempeh" => 150, "riso" => 70},
      "seasoning" => [],
      "minutes" => 15,
      "steps" => ["Cuoci il tempeh e il riso."]
    }

    {:ok, body} = Invention.save(body(%{"tempeh" => 150, "riso" => 150}), dish, @today)

    trial =
      dish
      |> Map.take(~w(name items steps))
      |> Map.merge(%{"dish" => dish["id"], "date" => "2020-01-06", "slot" => "lunch"})
      |> Map.merge(%{"time" => "more", "minutes" => 45})

    slow = Map.put(body, "trials", [trial])
    total = fn body -> for(o <- find(c, body, %{}).saved, do: o.recipe["total"]) end
    assert total.(body) == [15]
    assert total.(slow) == [45]
    assert [%{"minutes" => 45}] = Invention.saved_dishes(slow)
    assert slow["recipes"][dish["id"]]["total"] == 15
  end

  test "a saved dish hides itself, and not what can be made now", c do
    stock = %{"banana" => 100, "arachidi" => 15, "tg-alpro-soia-fermentata-bianca" => 140}
    ask = %{slot: "snack", home: false}
    [%{recipe: recipe} = shown | _] = found = find(c, body(stock), ask).home
    now = items(shown)

    saved = fn recipe, items ->
      {:ok, body} =
        Dispensa.Invention.save_recipe(
          body(stock),
          Map.put(recipe, "serving", items),
          nil,
          @today
        )

      body
    end

    # The same serving is only in its own list.
    offers = find(c, saved.(recipe, now), ask)
    assert [%{recipe: %{"id" => id}}] = offers.saved
    refute id in Enum.map(offers.home, & &1.recipe["id"])

    # One that needs more than there is does not take away the smaller one.
    more = Map.new(now, fn {food, qty} -> {food, 3 * qty} end)
    offers = find(c, saved.(recipe, more), ask)
    assert [%{recipe: %{"id" => ^id}}] = offers.saved
    assert id in Enum.map(offers.home, & &1.recipe["id"])

    # Another dish with the same foods stays, whatever the saved one needs.
    other = %{recipe | "id" => "auto-altro", "name" => "Un altro piatto"}
    offers = find(c, saved.(other, now), ask)
    assert Enum.map(found, & &1.recipe["id"]) -- Enum.map(offers.home, & &1.recipe["id"]) == []
  end
end
