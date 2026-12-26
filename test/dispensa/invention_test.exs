defmodule Dispensa.InventionTest do
  use ExUnit.Case, async: false
  import Dispensa.FakeAi

  alias Dispensa.{
    AiAccess,
    Consultation,
    Invention,
    Kitchen,
    Kitchens,
    Planner,
    Repo,
    Stock,
    Talk,
    Tools
  }

  alias Ecto.Adapters.SQL.Sandbox

  @today ~D[2026-12-23]
  @url "https://api.openai.com/v1/responses"

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    :ok
  end

  defp meal(changes \\ %{}, slot \\ "lunch") do
    body =
      Kitchen.initial()
      |> Kitchens.planned(%{}, @today)
      |> Map.put("stock", %{"tofu-affumicato" => 360, "sedanini" => 500})
      |> Map.merge(changes)

    %{
      body: body,
      foods: Map.merge(Kitchen.catalog("catalog"), body["foods"]),
      recipes: %{},
      today: @today,
      date: @today,
      slot: slot,
      meals: for(s <- Kitchen.slots(), do: %{slot: s, state: :empty, name: nil}),
      eaten: %{kcal: 0, protein: 0},
      target: %{kcal: 2000, protein: 120},
      stock: Stock.with_staples(body["stock"]),
      home: false,
      minutes: 15,
      soon: []
    }
  end

  defp asked(text \\ "Proponimi tre piatti", slot \\ "lunch") do
    {:ok, body} =
      Invention.load(:home).body |> Invention.about(@today, slot) |> Talk.add_user(text)

    body
  end

  defp last(body), do: List.last(body["messages"])

  defp request do
    assert_receive {:request, @url, _, _, raw}
    Jason.decode!(raw)
  end

  test "the first answer is three dishes, with the figures of the labels" do
    simulate(invents())
    meal = meal()
    assert {:ok, body} = Invention.reply(:home, asked(), meal)

    assert %{"role" => "assistant", "dishes" => [first, _, _], "chips" => ["Più veloce"]} =
             last(body)

    assert %{"items" => %{"tofu-affumicato" => 180, "sedanini" => 60}, "minutes" => 12} = first
    assert Planner.totals(meal.foods, first["items"]).kcal > 300

    sent = request()
    assert sent["model"] == "gpt-6.2-sol"
    assert sent["store"] == false
    dishes = sent["text"]["format"]["schema"]["properties"]["piatti"]
    assert dishes["minItems"] == 3
    codes = dishes["items"]["properties"]["ingredienti"]["items"]["properties"]["codice"]["enum"]
    assert "tofu-affumicato" in codes

    # 1500 tokens in and 100 out, at the rates of the model.
    assert AiAccess.remaining(:home) == 10_000_000_000 - (1500 * 2000 + 100 * 10_000)

    # A correction can be one dish, or only words.
    {:ok, body} = Talk.add_user(body, "Il primo senza pasta")
    simulate(invents([invented(%{"nome" => "Tofu croccante"})]))
    assert {:ok, body} = Invention.reply(:home, body, meal)
    assert [%{"name" => "Tofu croccante"}] = last(body)["dishes"]
    sent = request()
    assert sent["text"]["format"]["schema"]["properties"]["piatti"]["minItems"] == 0
    assert Enum.at(sent["input"], 2)["content"] =~ "tofu-affumicato"

    {:ok, body} = Talk.add_user(body, "È buono freddo?")
    simulate(invents([]))
    assert {:ok, body} = Invention.reply(:home, body, meal)
    refute is_map_key(last(body), "dishes")
    assert Invention.dish(body, first["id"]) == first
    refute Invention.dish(body, "altro")
  end

  test "a dish with something wrong is dropped, and none at all is an error" do
    wrong = [
      %{"ingredienti" => [%{"codice" => "inventato", "quantita" => 100}]},
      %{"ingredienti" => [%{"codice" => "sedanini", "quantita" => -5}]},
      %{"ingredienti" => []},
      %{"aromi" => ["miele"]},
      %{"passi" => ["Aggiungi il parmigiano."]},
      %{"nome" => "Pasta al tonno"},
      %{"passi" => []},
      %{"minuti" => 0},
      %{"stile" => "altro"}
    ]

    for change <- wrong do
      simulate(invents([invented(change), invented(), invented()]))
      assert {:ok, body} = Invention.reply(:home, asked(), meal())
      assert length(last(body)["dishes"]) == 2, inspect(change)
    end

    simulate(invents([invented(%{"aromi" => ["miele"]})]))
    assert {:error, message} = Invention.reply(:home, asked(), meal())
    assert message =~ "piatti adatti"

    # The words around the dishes follow the same rule.
    simulate(invents([invented(%{"perche" => "Sembra pollo"})], "Con il pollo è buono."))
    assert {:ok, body} = Invention.reply(:home, asked(), meal())
    refute Jason.encode!(last(body)) =~ "pollo"
  end

  test "the portions sent to the cook also apply to the sum of repeated ingredients" do
    gazpacho = "off-8055118488006"
    grated = "off-4335619280786"
    falafel = "off-4056289451893"
    cake = "off-4335619023314"
    cutlets = "cotolette-vemondo"
    stock = Map.new([gazpacho, grated, falafel, cake, cutlets], &{&1, 300})
    meal = meal(%{"stock" => stock})

    dish = fn id, doses, minutes ->
      ingredients = for q <- doses, do: %{"codice" => id, "quantita" => q}
      steps = ["Prepara tutto e servi."]
      invented(%{"ingredienti" => ingredients, "minuti" => minutes, "passi" => steps})
    end

    for {id, good, bad} <- [
          {gazpacho, 150, [150, 150]},
          {grated, 5, [20]},
          {falafel, 100, [100, 60]},
          {cutlets, 100, [125]},
          {cake, 75, [150]}
        ] do
      simulate(invents([dish.(id, bad, 15), dish.(id, [good], 15)]))
      assert {:ok, body} = Invention.reply(:home, asked(), meal)
      assert [%{"items" => %{^id => ^good}}] = last(body)["dishes"]
    end

    facts = Jason.decode!(hd(request()["input"])["content"])
    assert facts["porzioni_in_grammi"][gazpacho] == %{"dosi" => [100, 150]}
    assert facts["porzioni_in_grammi"][falafel] == %{"massimo" => 150}
    assert facts["porzioni_in_grammi"][cutlets] == %{"dosi" => [100, 200]}

    simulate(invents([dish.(falafel, [100], 5), dish.(cake, [75], 5)]))
    assert {:error, _} = Invention.reply(:home, asked(), meal)
    simulate(invents([dish.(falafel, [100], 15)]))
    assert {:error, _} = Invention.reply(:home, asked(), %{meal | minutes: 5})
  end

  test "a little stock from an excluded shop does not cover a whole cutlet" do
    id = "cotolette-vemondo"
    stores = %{"preferred" => ["Tigros"], "strict" => true}
    meal = meal(%{"stock" => %{id => 100}, "stores" => stores})

    dish = fn qty ->
      ingredients = [%{"codice" => id, "quantita" => qty}]
      invented(%{"ingredienti" => ingredients, "passi" => ["Dora le cotolette."]})
    end

    simulate(invents([dish.(100), dish.(200)]))
    assert {:ok, body} = Invention.reply(:home, asked(), meal)
    assert [%{"items" => %{^id => 100}} = offered] = last(body)["dishes"]
    short = put_in(meal.stock[id], 50)
    assert Invention.obstacle(offered, short) == :shopping
    assert {:error, _} = Invention.reply(:home, asked(), short)
    assert is_nil(Invention.obstacle(offered, put_in(short.body["stores"]["strict"], false)))
  end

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

  test "an empty pantry is told before spending anything" do
    simulate(invents())
    meal = %{meal(%{"stock" => %{}}) | home: true}
    assert {:error, message} = Invention.reply(:home, asked(), meal)
    assert message =~ "In casa"
    refute_received {:request, _, _, _, _}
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

  test "it is saved apart from the consultation, and another meal starts again" do
    simulate(invents())
    body = Map.put(asked(), "consent_on", "2026-12-23")
    {:ok, doc} = Talk.save(Invention.load(:home), body)
    Invention.subscribe(:home)
    assert {:ok, saved} = Invention.answer(:home, doc, meal())
    version = saved.version
    assert_receive {:invention, ^version}
    assert Consultation.load(:home).body == Consultation.empty()
    assert Invention.load({:user, 7}).body["messages"] == []

    assert Invention.about(saved.body, @today, "lunch") == saved.body
    other = Invention.about(saved.body, @today, "dinner")
    assert %{"messages" => [], "consent_on" => "2026-12-23"} = other
    assert Invention.delete(:home) == :ok
    assert Invention.load(:home).body["consent_on"] == nil
  end

  test "little time brings prepared vegetables, more time fresh ones first" do
    role = fn {_, food} -> Dispensa.Bands.info(food).role end
    greens = fn {_, food} -> Dispensa.Greens.kind(food, Dispensa.Bands.info(food)) end
    bagged? = &(greens.(&1) == :prepared)
    fresh = ~w(fr-cavolo-nero fr-broccoli fr-radicchio fr-lattuga patate)
    # Any brand will do: they take turns.
    prepared? = fn list, roles -> Enum.any?(list, &(role.(&1) in roles and bagged?.(&1))) end
    offered = fn minutes, changes -> Invention.offered(%{meal(changes) | minutes: minutes}) end

    for minutes <- [5, 15] do
      list = offered.(minutes, %{})
      for id <- fresh, do: refute(is_map_key(list, id), id)
      for roles <- [~w(salad leaves)a, [:vegetable_stew]], do: assert(prepared?.(list, roles))
      assert Enum.any?(list, &(role.(&1) == :frozen_vegetable))
      # What is already at home stays: the person may ask for it.
      assert is_map_key(offered.(minutes, %{"stock" => %{"fr-broccoli" => 300}}), "fr-broccoli")
    end

    for minutes <- [30, nil] do
      list = offered.(minutes, %{})
      for id <- fresh, do: assert(is_map_key(list, id), id)
      for roles <- [~w(salad leaves)a, [:vegetable_stew]], do: assert(prepared?.(list, roles))
      # In December there are no fresh courgettes.
      refute is_map_key(list, "fr-zucchine")
    end

    # A vote does not make a cauliflower faster, a dish to correct keeps it.
    loved = %{"ratings" => %{"fr-broccoli" => 5}}
    refute is_map_key(offered.(15, loved), "fr-broccoli")
    assert is_map_key(offered.(30, loved), "fr-broccoli")
    named = meal() |> Map.put(:named, ["fr-broccoli"]) |> Invention.offered()
    assert is_map_key(named, "fr-broccoli")

    simulate(invents())
    stock = %{"tofu-affumicato" => 360, "sedanini" => 500, "insalata" => 100}
    calm = %{meal(%{"stock" => stock}) | minutes: 30}
    {:ok, _} = Invention.reply(:home, asked(), calm)
    facts = Jason.decode!(hd(request()["input"])["content"])
    assert facts["tempo"] == "con calma"
    line = &Enum.find(facts["prodotti"], fn line -> String.starts_with?(line, &1 <> " |") end)
    assert line.("fr-broccoli") =~ "| fresca |"
    assert line.("insalata") =~ "| pronta |"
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
    for band <- ~w(P V B T U), do: assert(bands[band] in 20..100, band)

    # The same meal keeps its list, while other days bring other products.
    assert offered.(0) == first
    week = for day <- 0..6, id <- Map.keys(offered.(day)), uniq: true, do: id
    assert length(week) > map_size(first) * 1.4
  end

  test "a product written by the person is looked for in the whole catalogue" do
    meal = put_in(meal().body["stores"], %{"preferred" => ["Lidl"], "strict" => false})
    seitan? = fn {_, food} -> food["name"] =~ ~r/seitan/i end
    outside? = fn {_, food} -> Dispensa.Stores.outside?(food, ["Lidl"]) end
    refute meal |> Invention.offered() |> Enum.any?(&(seitan?.(&1) and outside?.(&1)))

    said = Map.put(meal, :said, ["Vorrei qualcosa di veloce con il seitan"])
    found = Enum.filter(Invention.offered(said), &(seitan?.(&1) and outside?.(&1)))
    assert length(found) in 1..8

    # Not against the shops, the votes or the pantry they asked to respect.
    strict = put_in(said.body["stores"]["strict"], true)
    refute strict |> Invention.offered() |> Enum.any?(&(seitan?.(&1) and outside?.(&1)))
    refute %{said | home: true} |> Invention.offered() |> Enum.any?(seitan?)
    [{id, _} | _] = found
    refute is_map_key(Invention.offered(put_in(said.body["ratings"], %{id => 1})), id)

    # It works from the first message of the conversation.
    simulate(invents())
    {:ok, _} = Invention.reply(:home, asked("Parti dal seitan"), meal)
    facts = Jason.decode!(hd(request()["input"])["content"])
    assert Enum.any?(facts["prodotti"], &(&1 =~ ~r/seitan/i))
  end

  test "an invented dish that the person likes comes back in the menus" do
    simulate(invents())
    meal = meal()
    {:ok, chat} = Invention.reply(:home, asked(), meal)
    # Exercise the production search budget. The shortened test search
    # can stop before it resolves the competition between favourite meals.
    settings = Application.fetch_env!(:dispensa, Dispensa.Menu)
    on_exit(fn -> Application.put_env(:dispensa, Dispensa.Menu, settings) end)
    Application.put_env(:dispensa, Dispensa.Menu, [])

    dish = Map.put(hd(last(chat)["dishes"]), "id", "my-golosa")
    chosen = Invention.remember(meal.body, dish)
    vote = fn body, value -> put_in(body["recipe_ratings"], %{dish["id"] => value}) end
    week = "2027-01-11"
    recipes = Kitchen.catalog("recipes")

    draw = fn body, seed ->
      body = put_in(body, ["weeks", week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})
      body = Kitchen.fill_missing(body, week, meal.foods, recipes, ~D[2027-01-11])
      for {key, %{"id" => id} = m} <- Kitchen.meals(body, week), id == dish["id"], do: {key, m}
    end

    served = &draw.(&1, 1)

    # Choosing it once is not enough, and a low vote takes it away.
    assert Invention.liked(chosen) == {%{}, %{}}
    assert served.(chosen) == []
    assert Invention.liked(vote.(chosen, 3)) == {%{}, %{}}

    # «Preferito» is there, only at lunch or dinner, in sensible servings
    loved = vote.(chosen, 5)
    # and once a week. A repeat costs a lot but is not forbidden: one draw in
    # sixteen has it, so look at three.
    weeks = for seed <- 1..3, do: draw.(loved, seed)
    assert Enum.all?(weeks, &(length(&1) in 1..2))
    assert Enum.count(weeks, &match?([_], &1)) >= 2
    found = Enum.concat(weeks)

    for {key, m} <- found do
      assert String.ends_with?(key, ["lunch", "dinner"])
      items = m["items"] || dish["items"]
      assert Map.keys(items) == Map.keys(dish["items"])

      for {id, q} <- items,
          do: assert(q / dish["items"][id] >= 0.6 and q / dish["items"][id] <= 1.5)
    end

    # A saved dish counts as «Spesso» until it has a vote.
    {:ok, saved} = Invention.save(meal.body, dish, @today)
    assert {%{}, %{}} != Invention.liked(saved)
    assert Invention.liked(saved) |> elem(1) == %{dish["id"] => 4}
    assert Invention.liked(vote.(saved, 2)) == {%{}, %{}}

    # The rules of the proposals hold: never a refused or a personal product.
    assert served.(put_in(loved["ratings"], %{"sedanini" => 1})) == []
    mine = put_in(loved, ["recipes", dish["id"], "items", "my-buono"], 100)
    assert served.(put_in(mine["foods"], %{"my-buono" => Kitchens.food("my-buono", %{})})) == []

    # A dish composed by hand stays out, one invented before the mark does not.
    old = update_in(chosen, ["recipes", dish["id"]], &Map.delete(&1, "invented"))
    assert map_size(elem(Invention.liked(vote.(old, 5)), 0)) == 1
    by_hand = put_in(old, ["recipes", dish["id"], "steps"], [])
    assert Invention.liked(vote.(by_hand, 5)) == {%{}, %{}}

    # Among the dishes to choose from, a saved one is only in its list.
    ask = %{home: false, with: [], query: ""}

    found =
      Dispensa.Offers.find(saved, @today, "lunch", meal.foods, saved["recipes"], @today, ask)

    ids = for {list, offers} <- found, o <- offers, o.recipe["id"] == dish["id"], do: list
    assert ids == [:saved]
  end

  # ------------------------------------------------------- breakfast and snack

  @morning %{"silken" => 400, "banana" => 260, "sedanini" => 500}

  defp cream(changes) do
    invented(
      Map.merge(
        %{
          "nome" => "Crema di tofu vellutato al cacao",
          "stile" => "dolce",
          "perche" => "Cremosa e fresca.",
          "ingredienti" => [
            %{"codice" => "silken", "quantita" => 170},
            %{"codice" => "cacao", "quantita" => 8},
            %{"codice" => "banana", "quantita" => 100}
          ],
          "aromi" => ["cannella"],
          "passi" => ["Frulla il tofu vellutato con il cacao.", "Completa con la banana."],
          "minuti" => 5
        },
        changes
      )
    )
  end

  defp creams(names \\ ~w(dolce salato proteico)),
    do: invents(for style <- names, do: cream(%{"stile" => style, "nome" => "Crema #{style}"}))

  test "a breakfast has its styles, its products and its meal" do
    simulate(creams())
    meal = meal(%{"stock" => @morning}, "breakfast")
    assert {:ok, body} = Invention.reply(:home, asked("Tre idee", "breakfast"), meal)
    assert [dish, _, _] = last(body)["dishes"]
    assert dish["slots"] == ["breakfast"]
    assert Invention.recipe(dish)["slots"] == ["breakfast"]

    sent = request()
    schema = sent["text"]["format"]["schema"]["properties"]["piatti"]
    properties = schema["items"]["properties"]
    assert properties["stile"]["enum"] == ~w(dolce salato proteico)
    codes = properties["ingredienti"]["items"]["properties"]["codice"]["enum"]
    assert "silken" in codes
    # The pasta at home is not a breakfast.
    refute "sedanini" in codes
    refute sent["instructions"] =~ "pasta secca"
    refute sent["instructions"] =~ "gazpacho"
    assert sent["instructions"] =~ "Solo cibi vegani"
    assert Jason.decode!(hd(sent["input"])["content"])["pasto"] == "colazione"

    simulate(creams(~w(goloso salato proteico)))

    assert {:ok, body} =
             Invention.reply(:home, asked("Un dolce", "snack"), %{meal | slot: "snack"})

    assert [%{"slots" => ["snack"], "style" => "goloso"} | _] = last(body)["dishes"]
    assert request()["instructions"] =~ "dolce dopo cena"

    # Each meal keeps its own styles.
    simulate(creams(["cucinato"]))
    assert {:error, _} = Invention.reply(:home, asked("Tre idee", "breakfast"), meal)
  end

  test "a breakfast sends the same facts as a lunch, and nothing about the person" do
    person = fn body ->
      body
      |> Map.put("diary", %{"2026-12-22" => %{"weight" => 79.6}})
      |> Map.put("receipts", [%{"shop" => "Scontrino segreto"}])
      |> Map.put("name", "Nome Segreto")
    end

    facts = fn slot ->
      simulate(if slot == "lunch", do: invents(), else: creams(["dolce"]))
      meal = update_in(meal(%{}, slot).body, person)
      assert {:ok, _} = Invention.reply(:home, asked("Tre idee", slot), meal)
      sent = request()
      # The count of the tokens carries the same text.
      flush()
      {Jason.decode!(hd(sent["input"])["content"]), Jason.encode!(sent)}
    end

    {lunch, _} = facts.("lunch")
    {breakfast, raw} = facts.("breakfast")
    assert Map.keys(breakfast) == Map.keys(lunch)
    for word <- ["79.6", "segreto", "Segreto", "weight"], do: refute(raw =~ word)
  end

  defp flush do
    receive do
      {:request, _, _, _, _} -> flush()
    after
      0 -> :ok
    end
  end

  test "breakfasts and snacks have products of every kind, in the shops of the person" do
    alias Dispensa.Invention.Light
    assert Light.left_out() == []

    offered = fn slot, stores, changes ->
      meal = meal(%{"stock" => %{}, "stores" => stores}, slot)
      Invention.offered(Map.merge(meal, changes))
    end

    role = fn {_, food} -> Dispensa.Bands.info(food).role end
    all = %{"preferred" => ~w(Esselunga KoRo Lidl Tigros), "strict" => false}

    for shops <- [[], ["Esselunga"], ["KoRo"], ["Lidl"], ["Tigros"]],
        strict <- [false, true],
        slot <- ~w(breakfast snack) do
      list = offered.(slot, %{"preferred" => shops, "strict" => strict and shops != []}, %{})
      assert map_size(list) in 90..240, "#{shops} #{map_size(list)}"

      kinds =
        for {id, food} <- list, id != "olio", uniq: true do
          info = Dispensa.Bands.info(food)
          assert Light.suits?(info, slot), id
          refute Dispensa.Stores.outside?(food, shops), id
          elem(Light.group(info), 0)
        end

      for kind <- ~w(creamy drinks cereals breads fresh_fruit spreads sweeteners nuts savoury)a,
          do: assert(kind in kinds, "#{shops} #{kind}")
    end

    first = offered.("breakfast", all, %{})
    assert is_map_key(first, "silken")
    refute Enum.any?(first, &(role.(&1) in ~w(ice_cream candy pasta ready_soup)a))
    assert Enum.any?(offered.("snack", all, %{}), &(role.(&1) == :ice_cream))

    # In season, and in turns.
    refute is_map_key(first, "fr-albicocche")
    assert offered.("breakfast", all, %{}) == first
    days = for day <- 0..6, do: offered.("breakfast", all, %{date: Date.add(@today, day)})
    assert days |> Enum.flat_map(&Map.keys/1) |> Enum.uniq() |> length() > 1.4 * map_size(first)

    # What is at home comes first, if it can be a breakfast or the person asks for it.
    home = meal(%{"stock" => @morning}, "breakfast")

    assert home |> Map.put(:home, true) |> Invention.offered() |> Map.keys() ==
             ~w(banana olio silken)

    said = Map.merge(home, %{home: true, said: ["Parto dai sedanini"]})
    assert is_map_key(Invention.offered(said), "sedanini")
    # A vote brings a breakfast food, not a burger.
    loved = put_in(home.body["ratings"], %{"tempeh" => 5, "kiwi" => 5})
    refute is_map_key(Invention.offered(loved), "tempeh")

    nothing = %{home | stock: %{"sedanini" => 500}, home: true}
    simulate(creams())
    assert {:error, message} = Invention.reply(:home, asked("Tre idee", "breakfast"), nothing)
    assert message =~ "adatto a colazione"
    refute_received {:request, _, _, _, _}
  end

  test "the words of a breakfast can be those of its plant products" do
    meal = meal(%{"stock" => %{"silken" => 400}}, "breakfast")

    yogurt =
      Enum.find_value(Invention.offered(meal), fn {id, food} ->
        if Dispensa.Bands.info(food).role == :yogurt, do: id
      end)

    dish = fn id, step ->
      cream(%{"ingredienti" => [%{"codice" => id, "quantita" => 150}], "passi" => [step]})
    end

    simulate(invents([dish.(yogurt, "Versa lo yogurt in una ciotola.")]))
    assert {:ok, _} = Invention.reply(:home, asked("Tre idee", "breakfast"), meal)

    for {id, step} <- [
          {"silken", "Versa lo yogurt in una ciotola."},
          {yogurt, "Versa lo yogurt e il latte intero."},
          {yogurt, "Versa lo yogurt e un cucchiaio di miele."}
        ] do
      simulate(invents([dish.(id, step)]))
      assert {:error, _} = Invention.reply(:home, asked("Tre idee", "breakfast"), meal), step
    end
  end

  test "an invented breakfast comes back in the menus at breakfast only, once a week" do
    settings = Application.fetch_env!(:dispensa, Dispensa.Menu)
    on_exit(fn -> Application.put_env(:dispensa, Dispensa.Menu, settings) end)
    Application.put_env(:dispensa, Dispensa.Menu, steps: 15_000)
    week = "2027-01-11"

    for {slot, style} <- [{"breakfast", "dolce"}, {"snack", "goloso"}] do
      simulate(creams([style]))
      meal = meal(%{"stock" => @morning}, slot)
      {:ok, chat} = Invention.reply(:home, asked("Un’idea", slot), meal)
      dish = Map.put(hd(last(chat)["dishes"]), "id", "my-crema-#{slot}")
      {:ok, saved} = Invention.save(meal.body, dish, @today)
      loved = put_in(saved["recipe_ratings"], %{dish["id"] => 5})

      draw = fn body, seed ->
        body = put_in(body, ["weeks", week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})
        recipes = Kitchen.catalog("recipes")
        body = Kitchen.fill_missing(body, week, meal.foods, recipes, ~D[2027-01-11])
        meals = Kitchen.meals(body, week)
        assert map_size(meals) == 28
        for {key, %{"id" => id}} <- meals, id == dish["id"], do: key
      end

      for seed <- 1..2 do
        assert [key] = draw.(loved, seed)
        assert String.ends_with?(key, slot)
      end

      assert draw.(put_in(loved["recipe_ratings"], %{dish["id"] => 1}), 1) == []
      # A breakfast of five minutes does not enter one that takes longer.
      long = put_in(loved, ["recipes", dish["id"], "total"], 40)
      assert draw.(long, 1) == []
    end
  end

  test "a dish saved before the other meals existed stays at lunch and dinner" do
    dish = %{
      "id" => "my-vecchio",
      "name" => "Vecchio",
      "style" => "goloso",
      "items" => %{"sedanini" => 60, "tofu-affumicato" => 180},
      "seasoning" => [],
      "steps" => ["Cuoci."],
      "minutes" => 12
    }

    # The conversations of before have no meal in their dishes.
    assert Invention.recipe(dish)["slots"] == ~w(lunch dinner)
    {:ok, body} = Invention.save(meal().body, dish, @today)
    # The oldest recipes have no mark either.
    old = update_in(body, ["recipes", "my-vecchio"], &Map.delete(&1, "invented"))

    for body <- [body, old] do
      assert [%{"slots" => ~w(lunch dinner)}] = Invention.saved_dishes(body, "dinner")
      assert Invention.saved_dishes(body, "breakfast") == []
      assert Invention.saved_dishes(body, "snack") == []
      {recipes, votes} = Invention.liked(body)
      assert recipes["my-vecchio"]["slots"] == ~w(lunch dinner)
      assert votes == %{"my-vecchio" => 4}
    end
  end

  # ----------------------------------------------- saving what the app composes

  defp composed(slot, changes \\ %{}) do
    meal = meal(changes, slot)
    week = Kitchen.week_id(@today)
    key = Kitchen.key({Date.day_of_week(@today) - 1, slot})
    recipes = Kitchen.catalog("recipes")
    found = Kitchen.ideas(meal.body, week, key, meal.foods, recipes, @today, count: 60)
    {meal, for(%{recipe: r} <- found, is_binary(r["template"]), do: r)}
  end

  test "a dish composed by the app is saved for later without a request" do
    ask = %{home: false, with: [], query: ""}

    for slot <- ~w(breakfast lunch snack dinner) do
      {meal, recipes} = composed(slot)
      [recipe | _] = recipes
      id = recipe["id"]
      serving = Map.new(recipe["items"], fn {food, qty} -> {food, qty + 1} end)
      shown = Map.put(recipe, "serving", serving)
      assert {:ok, body} = Invention.save_recipe(meal.body, shown, "Perché è cremoso.", @today)

      # The menu does not change, and saving again does not either.
      assert Map.delete(body, "recipes") == Map.delete(meal.body, "recipes")
      assert Invention.save_recipe(body, shown, "Altro.", Date.add(@today, 1)) == {:ok, body}
      assert Kitchen.prune_dynamic_recipes(body) == body

      assert [%{"id" => ^id, "why" => "Perché è cremoso.", "items" => ^serving}] =
               Invention.saved_dishes(body, slot)

      # It counts as «Spesso», once, and is served only at its meals.
      {liked, votes} = Invention.liked(body)
      assert votes == %{id => 4}
      if recipe["template"] == "piatto", do: assert(liked == %{}), else: assert(liked[id])
      for {_, r} <- liked, do: assert(r["slots"] == recipe["slots"])

      found = Dispensa.Offers.find(body, @today, slot, meal.foods, %{}, @today, ask)
      assert [%{meal: %{"id" => ^id, "items" => ^serving}}] = found.saved
      same = Enum.sort(Map.keys(recipe["items"]))

      for {list, offers} <- found, list != :saved, %{recipe: r} <- offers do
        refute r["id"] == id
        refute Enum.sort(Map.keys(r["items"])) == same
      end

      gone = Invention.unsave(body, id)
      refute is_map_key(gone["recipes"], id)
      # A meal that has it keeps the recipe, without the mark.
      dish = %{"id" => id, "items" => serving}
      week = %{"meals" => %{}, "modes" => %{}, "seed" => 1}
      eaten = put_in(body, ["weeks", Kitchen.week_id(@today)], week)
      eaten = Kitchen.put_meal(eaten, @today, slot, dish, body["recipes"])
      kept = eaten |> Invention.unsave(id) |> Kitchen.prune_dynamic_recipes()
      assert is_map_key(kept["recipes"], id)
      assert Invention.saved(kept) == %{}
    end

    refute_received {:request, _, _, _, _}
  end

  test "saving a composed dish has the limits of the others" do
    {meal, [recipe | _]} = composed("snack")
    many = Map.new(1..60, &{"r#{&1}", %{"saved" => "2026-12-01"}})
    full = %{meal.body | "recipes" => many}
    assert {:error, message} = Invention.save_recipe(full, recipe, nil, @today)
    assert message =~ "60 piatti"
    # One that is already there is not a new one.
    there = put_in(full, ["recipes", recipe["id"]], Map.put(recipe, "saved", "2026-12-01"))
    assert Invention.save_recipe(there, recipe, nil, @today) == {:ok, there}

    for broken <- [
          %{},
          Map.delete(recipe, "id"),
          %{recipe | "slots" => []},
          %{recipe | "slots" => ["midnight"]},
          %{recipe | "items" => %{}},
          %{recipe | "items" => %{"banana" => -1}},
          Map.put(recipe, "serving", %{"banana" => 1, "x" => 2})
        ],
        do: assert({:error, _} = Invention.save_recipe(meal.body, broken, nil, @today))
  end

  test "a saved dish of the generator is never twice in a week of menus" do
    settings = Application.fetch_env!(:dispensa, Dispensa.Menu)
    on_exit(fn -> Application.put_env(:dispensa, Dispensa.Menu, settings) end)
    Application.put_env(:dispensa, Dispensa.Menu, steps: 15_000)
    week = "2027-01-11"

    for slot <- ~w(dinner snack) do
      {meal, [recipe | _]} = composed(slot)
      {:ok, body} = Invention.save_recipe(meal.body, recipe, nil, @today)
      body = put_in(body, ["weeks", week], %{"meals" => %{}, "modes" => %{}, "seed" => 1})
      recipes = Kitchen.catalog("recipes")
      body = Kitchen.fill_missing(body, week, meal.foods, recipes, ~D[2027-01-11])
      same = Enum.sort(Map.keys(recipe["items"]))

      ids =
        for {key, m} <- Kitchen.meals(body, week),
            items = Kitchen.items(m, Map.merge(recipes, body["recipes"])),
            Enum.sort(Map.keys(items)) == same do
          refute slot == "snack" and not String.ends_with?(key, "snack")
          m["id"]
        end

      # The same dish has one name in the calendar, however often it comes.
      assert length(Enum.uniq(ids)) <= 1
      assert is_binary(body["recipes"][recipe["id"]]["saved"])
    end
  end

  test "a cream comes back in the week with a blender and enough time, once" do
    settings = Application.fetch_env!(:dispensa, Dispensa.Menu)
    on_exit(fn -> Application.put_env(:dispensa, Dispensa.Menu, settings) end)
    Application.put_env(:dispensa, Dispensa.Menu, steps: 15_000)
    week = "2027-01-11"
    monday = ~D[2027-01-11]
    recipes = Kitchen.catalog("recipes")
    meal = meal(%{"stock" => %{}}, "snack")
    has = &Tools.put(&1, "frullatore", true)
    empty = %{"meals" => %{}, "modes" => %{}, "seed" => 1}
    body = put_in(meal.body, ["weeks", week], empty)
    options = [count: :all, minutes: :any]
    found = Kitchen.ideas(has.(body), week, "3-snack", meal.foods, recipes, monday, options)
    %{recipe: cream} = Enum.find(found, &(&1.recipe["template"] == "crema-cacao"))
    id = cream["id"]
    {:ok, saved} = Invention.save_recipe(body, cream, nil, @today)

    voted = body |> put_in(["recipes", id], cream) |> put_in(["recipe_ratings", id], 5)

    creams = fn body, minutes, seed ->
      times = Map.new(0..6, &{"#{&1}-snack", minutes})

      body =
        body
        |> Map.update("weekly_modes", times, &Map.merge(&1, times))
        |> put_in(["weeks", week, "seed"], seed)
        |> Kitchen.fill_missing(week, meal.foods, recipes, monday)

      meals = Kitchen.meals(body, week)
      assert map_size(meals) == 28

      for {_, m} <- meals, Kitchen.recipe(m, body["recipes"])["template"] == "crema-cacao", do: m
    end

    # Nobody said that the blender is there, and nobody is asked by a menu.
    loved = put_in(saved, ["recipe_ratings", id], 5)
    for body <- [saved, loved, voted], do: assert(creams.(body, "15", 1) == [])

    for seed <- 1..2, body <- [voted, loved], do: assert([_] = creams.(has.(body), "15", seed))

    # Ten minutes of work do not fit a snack of five.
    assert creams.(has.(voted), "5", 1) == []
  end

  test "a saved idea is not three dinners of a week" do
    settings = Application.fetch_env!(:dispensa, Dispensa.Menu)
    on_exit(fn -> Application.put_env(:dispensa, Dispensa.Menu, settings) end)
    Application.put_env(:dispensa, Dispensa.Menu, steps: 15_000)
    {week, monday} = {"2027-01-11", ~D[2027-01-11]}
    recipes = Kitchen.catalog("recipes")
    meal = meal(%{"stock" => %{}}, "dinner")
    body = put_in(meal.body, ["weeks", week], %{"meals" => %{}, "modes" => %{}, "seed" => 2})
    found = Kitchen.ideas(body, week, "3-dinner", meal.foods, recipes, monday, count: :all)
    idea = "idea-cotolette-lenticchie-pomodoro"
    %{recipe: recipe} = Enum.find(found, &(&1.recipe["template"] == idea))
    {:ok, body} = Invention.save_recipe(body, recipe, nil, @today)
    body = Kitchen.fill_missing(body, week, meal.foods, recipes, monday)

    served =
      for {key, m} <- Kitchen.meals(body, week),
          Kitchen.recipe(m, body["recipes"])["template"] == idea,
          do: key

    assert length(served) <= 1
  end

  # ------------------------------------------------------------ stricter checks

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

  test "a dish takes the time, the quantities and the foods it says" do
    foods = %{
      "sedanini" => 500,
      "tofu-affumicato" => 400,
      "olio" => 100,
      "lenticchie-secche" => 500
    }

    dry =
      Enum.find_value(Kitchen.catalog("catalog"), fn {id, food} ->
        if Dispensa.Bands.info(food).role == :dry_beans and
             Dispensa.Planner.suggestible_food?(id, food),
           do: id
      end)

    meal = meal(%{"stock" => Map.put(foods, dry, 500)})
    dose = fn id, qty -> %{"codice" => id, "quantita" => qty} end
    both = [dose.("tofu-affumicato", 180), dose.("sedanini", 60)]

    answer = fn change, minutes ->
      simulate(invents([invented(change)]))
      Invention.reply(:home, asked(), %{meal | minutes: minutes})
    end

    # The total time counts for every dish, not only where cooking is compulsory.
    assert {:error, late} = answer.(%{"minuti" => 16}, 15)
    assert late =~ "15 minuti"
    assert late =~ "Scegli un altro piatto"
    assert {:ok, _} = answer.(%{"minuti" => 15}, 15)
    assert {:ok, _} = answer.(%{"minuti" => 100}, nil)
    # Time written in the steps, and beans that nobody cooks in a quarter of an hour.
    assert {:error, _} = answer.(%{"passi" => ["Lascia in forno per 40 minuti."]}, 15)
    assert {:error, _} = answer.(%{"passi" => ["Metti in frigo per 2 ore."]}, 15)
    assert {:ok, _} = answer.(%{"passi" => ["Cuoci 10-12 minuti. Si conserva 2 ore."]}, 15)
    assert {:error, slow} = answer.(%{"ingredienti" => [dose.(dry, 70)]}, nil)
    assert slow =~ "impossibili"

    # The sum of a repeated product, and a quantity that nobody eats.
    twice = [dose.("sedanini", 100), dose.("sedanini", 100), dose.("tofu-affumicato", 180)]
    assert {:error, much} = answer.(%{"ingredienti" => twice}, 15)
    assert much =~ "quantità"
    once = [dose.("sedanini", 50), dose.("sedanini", 50), dose.("tofu-affumicato", 180)]
    assert {:ok, body} = answer.(%{"ingredienti" => once}, 15)
    assert [%{"items" => %{"sedanini" => 100}}] = last(body)["dishes"]
    assert {:error, _} = answer.(%{"ingredienti" => [dose.("olio", 60) | both]}, 15)

    # A product of the list that only the steps have.
    only = [dose.("sedanini", 60)]
    steps = &%{"ingredienti" => only, "passi" => [&1]}
    assert {:error, hidden} = answer.(steps.("Unisci il tofu alla pasta."), 15)
    assert hidden =~ "fuori dall’elenco"
    assert {:error, _} = answer.(steps.("Condisci con un filo d’olio."), 15)
    assert {:error, _} = answer.(steps.("Aggiungi un cucchiaino di zucchero."), 15)

    for good <- [
          "Cuoci in padella senza olio.",
          "Servi con una crema di basilico, senza tofu.",
          "Cuoci la pasta di lenticchie in acqua e sale.",
          "Aggiungi aceto di mele e verdure se vuoi."
        ],
        do: assert({:ok, _} = answer.(steps.(good), 15), good)
  end

  test "a wrong answer is not asked again by itself" do
    simulate(invents(for _ <- 1..3, do: invented(%{"minuti" => 50})))
    assert {:error, _} = Invention.reply(:home, asked(), meal())
    request()
    assert_receive {:request, _, _, _, _}
    refute_received {:request, @url, _, _, _}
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

  test "a saved dish waits for another meal, inside the rules of the person" do
    simulate(invents())
    meal = meal()
    {:ok, chat} = Invention.reply(:home, asked(), meal)
    [dish, other, _] = last(chat)["dishes"]
    {:ok, body} = Invention.save(meal.body, dish, @today)
    {:ok, body} = Invention.save(body, other, @today)
    assert Invention.save(body, other, @today) == {:ok, body}
    assert [_, _] = Invention.saved_dishes(body)

    find = fn body, slot, ask ->
      ask = Map.merge(%{home: false, with: [], query: ""}, ask)
      foods = meal.foods
      found = Dispensa.Offers.find(body, @today, slot, foods, body["recipes"], @today, ask)
      for %{recipe: r} <- found.saved, do: r["name"]
    end

    assert find.(body, "dinner", %{}) == [other["name"], dish["name"]] |> Enum.sort(:desc)
    assert find.(body, "breakfast", %{}) == []
    assert find.(body, "lunch", %{query: "golosa"}) == ["Pasta golosa"]
    assert find.(body, "lunch", %{with: ["fr-broccoli"]}) == []
    assert find.(%{body | "stock" => %{}}, "lunch", %{home: true}) == []
    assert length(find.(body, "lunch", %{home: true})) == 2
    refused = Map.put(body, "ratings", %{"sedanini" => 1})
    assert find.(refused, "lunch", %{}) == []
    avoiding = put_in(body["plan"]["avoid"], ["tofu"])
    assert find.(avoiding, "lunch", %{}) == []
    # Nor among the recipes found by their name.
    ask = %{home: false, with: [], query: "golosa"}

    found =
      Dispensa.Offers.find(avoiding, @today, "lunch", meal.foods, body["recipes"], @today, ask)

    assert found.book == []
    hated = Map.put(body, "recipe_ratings", %{dish["id"] => 1})
    assert find.(hated, "lunch", %{}) == [other["name"]]

    # The model knows them, so as not to propose them again.
    simulate(invents())
    {:ok, _} = Invention.reply(:home, asked(), %{meal | body: body})
    request()
    names = Jason.decode!(hd(request()["input"])["content"])["piatti_salvati"]
    assert Enum.sort(names) == Enum.sort([dish["name"], other["name"]])

    refute is_map_key(Invention.unsave(body, dish["id"])["recipes"], dish["id"])
    kept = Invention.unsave(hated, dish["id"])
    assert is_map_key(kept["recipes"], dish["id"])
    refute is_map_key(Invention.saved(kept), dish["id"])

    many = Map.new(1..60, &{"r#{&1}", %{"saved" => "2026-12-01"}})
    assert {:error, message} = Invention.save(%{body | "recipes" => many}, dish, @today)
    assert message =~ "60 piatti"
  end
end
