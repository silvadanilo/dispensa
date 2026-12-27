defmodule Dispensa.InventionTest do
  use ExUnit.Case, async: true, group: :owner_ai
  import Dispensa.FakeAi
  import Dispensa.InventionFixtures

  alias Dispensa.{
    AiAccess,
    Consultation,
    Invention,
    Kitchen,
    Planner,
    Repo,
    Talk
  }

  alias Ecto.Adapters.SQL.Sandbox

  @today ~D[2026-12-23]
  @url "https://api.openai.com/v1/responses"

  setup do
    owner = Sandbox.start_owner!(Repo, shared: false)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    :ok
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

  test "an empty pantry is told before spending anything" do
    simulate(invents())
    meal = %{meal(%{"stock" => %{}}) | home: true}
    assert {:error, message} = Invention.reply(:home, asked(), meal)
    assert message =~ "In casa"
    refute_received {:request, _, _, _, _}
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

  # ------------------------------------------------------- breakfast and snack

  test "a breakfast has its styles, its products and its meal" do
    simulate(creams())
    meal = meal(%{"stock" => morning()}, "breakfast")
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
      # The same pantry for both slots includes the mock response's exact
      # ingredients, independently of the rotating sample of available foods.
      pantry = Map.merge(morning(), %{"tofu-affumicato" => 360, "cacao" => 60})
      meal = update_in(meal(%{"stock" => pantry}, slot).body, person)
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
    home = meal(%{"stock" => morning()}, "breakfast")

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

  # ------------------------------------------------------------ stricter checks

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
    assert late =~ "Cambia piatto"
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

  test "a saved dish waits for another meal, inside the rules of the person" do
    simulate(invents())
    meal = curated_meal()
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
