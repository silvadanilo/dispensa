defmodule Dispensa.RulesTest do
  use ExUnit.Case, async: true

  alias Dispensa.{
    Bands,
    Discover,
    Ideas,
    Invention,
    Kitchen,
    Kitchens,
    Offers,
    Pieces,
    Planner,
    Rules,
    Trials
  }

  @today ~D[2027-01-11]
  @week "2027-01-11"

  setup_all do
    %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
  end

  setup do: Ecto.Adapters.SQL.Sandbox.checkout(Dispensa.Repo)

  defp kitchen, do: Kitchens.planned(Kitchen.initial(), %{}, @today)
  defp menu, do: Kitchens.with_menu(kitchen(), @today)

  defp rule(body, about, feel, more \\ %{}) do
    attrs = Map.merge(%{"about" => about, "feel" => feel}, more)
    {:ok, body} = Rules.add(body, attrs, @today)
    body
  end

  defp composed(body, foods, recipes, seed \\ 3) do
    body
    |> put_in(["weeks", @week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})
    |> Kitchen.fill_missing(@week, foods, recipes, @today)
  end

  defp dishes(body, recipes) do
    known = Map.merge(recipes, body["recipes"])

    for {key, meal} <- Kitchen.meals(body, @week) do
      {key, Kitchen.recipe(meal, known), Kitchen.items(meal, known)}
    end
  end

  defp verdict(rules, recipe, slot, foods),
    do: Rules.verdict(rules, recipe, recipe["items"], slot, foods)

  describe "the state" do
    test "a rule of the person is kept, replaced and taken away" do
      body = kitchen() |> rule("tofu", "less", %{"form" => "cubetti"})

      assert [%{"from" => "you", "on" => true, "since" => "2027-01-11"}] =
               Rules.list(body, @today)

      body = rule(body, "tofu", "never", %{"form" => "cubetti"})
      assert [%{"feel" => "never", "id" => id}] = Rules.list(body, @today)

      body = Rules.revoke(body, id)
      assert Rules.list(body, @today) == []
      refute is_map_key(body, "rules")
    end

    test "a pause stands beside a taste and leaves it when it ends" do
      body = kitchen() |> rule("tofu", "less") |> rule("tofu", "pause", %{"days" => 14})
      assert length(Rules.active(body, @today)) == 2
      assert length(Rules.active(body, ~D[2027-01-25])) == 2
      assert [%{"feel" => "less"}] = Rules.active(body, ~D[2027-01-26])
    end

    test "a refused question never takes the place of a taste" do
      kinds = Rules.catalogue() |> Map.keys() |> Enum.sort()
      full = kinds |> Enum.take(60) |> Enum.reduce(kitchen(), &rule(&2, &1, "less"))
      guess = &%{"id" => "g#{&1}", "about" => "tofu", "feel" => "less", "from" => "guess"}
      body = Enum.reduce(1..70, full, &Rules.refuse(&2, guess.(&1), @today))

      assert length(Rules.list(body, @today)) == 60
      assert [%{"id" => "g70"} | _] = refused = Rules.refused(body)
      assert length(refused) == 60
      assert {:error, _} = Rules.add(body, %{"about" => "zuppa", "feel" => "less"}, @today)

      # The answers to the questions leave the room to the tastes.
      no = Enum.reduce(1..60, kitchen(), &Rules.refuse(&2, guess.(&1), @today))
      assert [%{"about" => "zuppa"}] = no |> rule("zuppa", "less") |> Rules.list(@today)
    end

    test "damaged rules are ignored" do
      dish = %{"id" => "a", "on" => true, "about" => "dish:x", "feel" => "never", "name" => "X"}
      kind = %{"id" => "b", "on" => true, "about" => "tofu", "feel" => "less"}

      for bad <- [
            Map.put(dish, "foods", "riso"),
            Map.put(dish, "foods", [%{}]),
            dish,
            Map.merge(dish, %{"foods" => ["riso"], "name" => %{}}),
            Map.put(kind, "name", %{}),
            Map.put(kind, "because", ["?"])
          ],
          do: assert(Rules.list(Map.put(kitchen(), "rules", [bad]), @today) == [])

      good = Map.put(dish, "foods", ["riso"])
      assert Rules.list(%{"rules" => [good, kind]}, @today) == [good, kind]
    end

    test "what cannot be read is refused, and ignored if it is already there" do
      for attrs <- [
            %{"about" => "unicorno", "feel" => "less"},
            %{"about" => "tofu", "feel" => "hate"},
            %{"about" => "tofu", "feel" => "less", "slot" => "brunch"},
            %{"about" => "riso", "form" => "cubetti", "feel" => "less"},
            %{"about" => "tofu", "feel" => "pause", "until" => "mai"},
            %{"about" => "tofu", "feel" => "pause", "until" => "2027-01-10"},
            %{"about" => "dish:x", "feel" => "pause", "days" => 3},
            %{"about" => "tofu", "feel" => "never", "from" => "guess"}
          ],
          do: assert({:error, _} = Rules.add(kitchen(), attrs, @today))

      body = Map.put(kitchen(), "rules", [%{"id" => "x", "about" => "tofu"}, "boh", nil])
      assert Rules.list(body, @today) == []
      assert Rules.week(body, @week) == []
    end
  end

  describe "verdict" do
    setup do
      %{
        cubes: %{
          "id" => "a",
          "name" => "Tofu a cubetti",
          "items" => %{"tofu-affumicato" => 180, "riso" => 70},
          "steps" => ["Taglia il tofu a cubetti e rosolalo."]
        },
        crumbs: %{
          "id" => "b",
          "name" => "Tofu sbriciolato",
          "items" => %{"tofu-affumicato" => 180, "riso" => 70},
          "steps" => ["Sbriciola il tofu in padella."]
        }
      }
    end

    test "tells the forms apart, and the meals", %{foods: foods, cubes: cubes, crumbs: crumbs} do
      rules = kitchen() |> rule("tofu", "never", %{"form" => "cubetti"}) |> Rules.active(@today)
      assert {:out, %{"about" => "tofu"}} = verdict(rules, cubes, "dinner", foods)
      assert {:ok, _, []} = verdict(rules, crumbs, "dinner", foods)

      rules = kitchen() |> rule("tofu", "never", %{"slot" => "lunch"}) |> Rules.active(@today)
      assert {:out, _} = verdict(rules, cubes, "lunch", foods)
      assert {:ok, _, []} = verdict(rules, cubes, "dinner", foods)
    end

    test "soft tastes only weigh, the most precise first", %{foods: foods, cubes: a, crumbs: b} do
      body = kitchen() |> rule("tofu", "less") |> rule("tofu", "more", %{"form" => "sbriciolato"})
      rules = Rules.active(body, @today)
      assert {:ok, less, _} = verdict(rules, a, "dinner", foods)
      assert {:ok, more, _} = verdict(rules, b, "dinner", foods)
      assert less > 0 and more < 0
    end

    test "raw and cooked vegetables are two things", %{foods: foods} do
      body = rule(kitchen(), "verdura", "never", %{"form" => "crudo"})
      rules = Rules.active(body, @today)

      salad = Enum.find_value(foods, fn {id, f} -> Bands.info(f).role == :salad && id end)
      raw = %{"id" => "r", "items" => %{salad => 60}, "steps" => ["Condisci l’insalata."]}
      cooked = %{"id" => "c", "items" => %{"funghi" => 200}, "steps" => ["Cuoci i funghi."]}

      assert {:out, _} = verdict(rules, raw, "lunch", foods)
      assert {:ok, _, _} = verdict(rules, cooked, "lunch", foods)
    end

    test "a vegetable is cooked by the order that names it", %{foods: foods} do
      find = fn role, family ->
        Enum.find_value(foods, fn {id, f} ->
          info = Bands.info(f)
          info.role == role && info.family == family && id
        end)
      end

      form = fn {role, family}, steps ->
        id = find.(role, family)
        assert is_binary(id)

        for form <- ~w(crudo cotto),
            rule = %{"about" => "verdura", "form" => form, "feel" => "less"},
            Rules.matches([rule], %{"steps" => steps}, %{id => 90}, foods) != [],
            do: form
      end

      salad = {:salad, "insalata"}
      leaves = {:leaves, "insalata"}
      tomato = {:tomato, "pomodorini"}
      carrots = {:vegetable, "carote"}

      for {food, steps} <- [
            {leaves, ["Versa la salsa sui ceci già cotti e mescola con l’insalata."]},
            {salad, ["Scalda la piadina, spalmala di hummus e farcisci con l’insalata."]},
            {salad, ["Servi il tofu passato in padella con l’insalata."]},
            {tomato, ["Scalda la piadina e farcisci con i pomodorini."]},
            {carrots, ["Lava e spunta le carote, poi tagliale a nastri o a bastoncini."]},
            {carrots, ["Taglia le carote a bastoncini da intingere nell’hummus."]},
            {carrots, ["Scalda la piadina, spalmala di hummus, farcisci con tofu e le carote."]}
          ],
          do: assert({steps, form.(food, steps)} == {steps, ["crudo"]})

      for {food, steps} <- [
            {salad, ["Rosola l’insalata in padella."]},
            {salad, ["Lava l’insalata, tagliala e saltala con l’olio."]},
            {tomato, ["Lava i pomodorini, tagliali a metà e falli appassire in padella."]},
            {tomato, ["Scaldalo in padella con i pomodorini interi."]},
            {carrots, ["Lava le carote, tagliale a nastri e saltale con poca acqua."]},
            {carrots, ["Taglia le carote a bastoncini. Cuocile in padella."]},
            {carrots, ["Rosola a parte tempeh e carote."]},
            {{:raw_vegetable, "cavolo cappuccio"},
             ["Unisci il cappuccio, poi salta a fuoco vivo."]}
          ],
          do: assert({steps, form.(food, steps)} == {steps, ["cotto"]})

      assert Rules.forms("carote") == ~w(crudo cotto)
    end

    test "a dish is the same in any quantity", %{foods: foods, cubes: cubes, crumbs: crumbs} do
      about = Rules.dish(cubes, cubes["items"])

      {:ok, body} =
        Rules.add(kitchen(), Map.merge(about, %{"feel" => "pause", "days" => 5}), @today)

      rules = Rules.active(body, @today)
      assert {:out, _} = verdict(rules, put_in(cubes, ["items", "riso"], 90), "lunch", foods)
      assert {:ok, _, _} = verdict(rules, %{crumbs | "items" => %{"riso" => 70}}, "lunch", foods)
    end
  end

  describe "the menus" do
    test "are the same without rules, and with rules that have no effect", ctx do
      %{foods: foods, recipes: recipes} = ctx
      base = composed(kitchen(), foods, recipes)["weeks"]
      guess = %{"id" => "g1", "about" => "tofu", "feel" => "less", "from" => "guess"}
      ended = rule(kitchen(), "tofu", "never")["rules"] |> Enum.map(&%{&1 | "on" => false})

      over = [
        %{
          "id" => "p",
          "about" => "tofu",
          "feel" => "pause",
          "until" => "2027-01-10",
          "from" => "you",
          "on" => true
        }
      ]

      for rules <- [[], ended, over, Rules.refuse(kitchen(), guess, @today)["rules"]] do
        body = Map.put(kitchen(), "rules", rules)
        assert composed(body, foods, recipes)["weeks"] == base
      end

      # A question nobody answered is written nowhere.
      assert Rules.guesses(kitchen(), recipes, foods, @today) == []
    end

    test "never serve what is excluded, in any meal", %{foods: foods, recipes: recipes} do
      body =
        kitchen()
        |> rule("tofu", "never", %{"form" => "cubetti"})
        |> rule("pasta", "never", %{"slot" => "dinner"})

      rules = Rules.active(body, @today)

      for seed <- 1..3, body = composed(body, foods, recipes, seed) do
        assert map_size(Kitchen.meals(body, @week)) == 28

        for {key, recipe, items} <- dishes(body, recipes) do
          slot = key |> String.split("-") |> List.last()
          assert {:ok, _, _} = Rules.verdict(rules, recipe, items, slot, foods), recipe["name"]
        end
      end
    end

    test "a second portion respects the lunch it becomes", %{foods: foods, recipes: recipes} do
      body =
        Kitchen.initial()
        |> Kitchens.planned(%{"double_dinner" => true}, @today)
        |> rule("tofu", "never", %{"slot" => "lunch"})
        |> composed(foods, recipes)

      rules = Rules.active(body, @today)

      for {key, recipe, items} <- dishes(body, recipes),
          String.ends_with?(key, "lunch"),
          do: assert({:ok, _, _} = Rules.verdict(rules, recipe, items, "lunch", foods))
    end

    test "a pause ends inside the week", %{foods: foods, recipes: recipes} do
      body = kitchen() |> rule("verdura", "pause", %{"until" => "2027-01-13"})
      body = composed(body, foods, recipes)

      for {key, recipe, items} <- dishes(body, recipes) do
        day = Date.add(@today, String.to_integer(String.first(key)))
        slot = key |> String.split("-") |> List.last()
        refute Rules.refuses?(body, recipe, items, {day, slot}, foods)
      end

      late = for {"6-" <> _, _, items} <- dishes(body, recipes), {id, _} <- items, do: foods[id]
      assert Enum.any?(late, &("verdura" in Rules.kinds(Bands.info(&1), &1)))
    end
  end

  describe "the meals already there" do
    test "a refusal takes away only what is still to eat", %{foods: foods, recipes: recipes} do
      today = ~D[2027-01-13]
      known = &Map.merge(recipes, &1["recipes"])
      body = menu()
      body = Kitchen.toggle_done(body, @week, "2-lunch", known.(body))
      body = Kitchen.pin(body, @week, "3-lunch", true)
      body = rule(body, "tofu", "never")
      next = Kitchen.drop_refused(body, recipes, foods, today)

      meals = Kitchen.meals(next, @week)
      for key <- ~w(0-lunch 1-lunch 2-lunch 3-lunch 4-dinner 4-snack), do: assert(meals[key])
      for key <- ~w(4-lunch 5-lunch 6-lunch), do: refute(meals[key])

      # And it is composed again, without that food.
      again = Kitchen.fill_missing(next, @week, foods, recipes, today)

      refute Rules.refuses?(
               body,
               %{},
               Kitchen.meals(again, @week)["5-lunch"]["items"],
               {today, "lunch"},
               foods
             )
    end

    test "a pause leaves the meals after it, a taste that only weighs leaves all", ctx do
      %{foods: foods, recipes: recipes} = ctx
      paused = rule(menu(), "tofu", "pause", %{"until" => "2027-01-14"})
      meals = paused |> Kitchen.drop_refused(recipes, foods, @today) |> Kitchen.meals(@week)
      refute meals["3-lunch"]
      assert meals["4-lunch"]

      soft = rule(menu(), "tofu", "less")
      assert Kitchen.drop_refused(soft, recipes, foods, @today) == soft
    end

    test "a second portion already cooked stays, one to cook goes with its dinner", ctx do
      %{foods: foods, recipes: recipes} = ctx
      known = Map.merge(recipes, menu()["recipes"])
      {:ok, body} = Kitchen.double(menu(), @today, "dinner", known, true)
      body = put_in(body, ["weeks", @week, "meals", "1-lunch", "pin"], false)
      body = rule(body, "tempeh", "never", %{"slot" => "lunch"})

      meals = body |> Kitchen.drop_refused(recipes, foods, @today) |> Kitchen.meals(@week)
      refute meals["0-dinner"]
      refute meals["1-lunch"]
      assert meals["1-dinner"]

      eaten = Kitchen.toggle_done(body, @week, "0-dinner", known)

      assert (eaten
              |> Kitchen.drop_refused(recipes, foods, @today)
              |> Kitchen.meals(@week))["1-lunch"]
    end
  end

  describe "the searches" do
    test "the other dishes of a meal weigh the soft tastes and leave out the hard ones", ctx do
      %{foods: foods, recipes: recipes} = ctx

      find =
        &Kitchen.ideas(&1, @week, "2-dinner", foods, recipes, @today, count: 40, minutes: :any)

      place = fn body, list ->
        rules = body |> rule("tofu", "never") |> Rules.active(@today)

        Enum.find_index(
          list,
          &match?({:out, _}, Rules.verdict(rules, &1.recipe, items(&1), "dinner", foods))
        )
      end

      plain = find.(menu())
      assert is_integer(place.(menu(), plain))

      # Still there for who wants it that evening.
      less = find.(rule(menu(), "tofu", "less"))
      assert place.(menu(), less) >= place.(menu(), plain)
      assert place.(menu(), find.(rule(menu(), "tofu", "never"))) == nil
    end

    test "the offers, the words and the saved dishes follow", %{foods: foods, recipes: recipes} do
      date = ~D[2027-01-13]
      ask = %{home: false, with: [], query: "tofu"}
      body = rule(menu(), "tofu", "never", %{"slot" => "dinner"})
      dish = Map.values(recipes) |> Enum.find(&(&1["id"] == "riso-spinaci"))
      {:ok, body} = Invention.save_recipe(body, dish, nil, @today)

      offers = Offers.find(body, date, "dinner", foods, recipes, @today, ask)
      rules = Rules.active(body, date)

      for {_, list} <- offers,
          dish <- list,
          do:
            assert({:ok, _, _} = Rules.verdict(rules, dish.recipe, items(dish), "dinner", foods))

      body = rule(body, "tempeh", "never", %{"slot" => "dinner"})
      assert Offers.barred(body, foods, "tempeh", {date, "dinner"}) == :never
      assert Offers.barred(body, foods, "tempeh", {date, "lunch"}) == nil
      lunch = Offers.find(body, date, "lunch", foods, recipes, @today, ask)
      assert Enum.any?(lunch.saved, &(&1.recipe["id"] == "riso-spinaci"))
    end

    test "a proposal is checked again when it is chosen", %{foods: foods, recipes: recipes} do
      date = ~D[2027-01-13]
      catalog = %{foods: foods, recipes: recipes, today: @today}

      {:ok, %{dishes: dishes}} =
        Discover.find(menu(), date, "dinner", foods, recipes, @today, :new)

      dish = Map.put(hd(dishes), :version, 1)
      choose = &Discover.choose(%{body: &1, version: 1}, dish, {date, "dinner"}, catalog)
      assert {:ok, _} = choose.(menu())

      topic = hd(Rules.topics(dish.recipe, items(dish), foods))
      body = rule(menu(), topic["about"], "never", %{"slot" => "dinner"})
      assert {:error, {:taste, _}} = choose.(body)
      assert {:ok, _} = choose.(rule(menu(), topic["about"], "less"))
    end

    test "what makes curious comes before in «Fammi scoprire»", ctx do
      %{foods: foods, recipes: recipes} = ctx
      find = &Discover.find(&1, ~D[2027-01-13], "dinner", foods, recipes, @today, :new, count: 40)

      place = fn {:ok, %{dishes: dishes}} ->
        Enum.find_index(dishes, fn dish ->
          Enum.any?(items(dish), fn {id, _} ->
            "falafel" in Rules.kinds(Bands.info(foods[id]), foods[id])
          end)
        end)
      end

      before = place.(find.(menu()))
      curious = place.(find.(rule(menu(), "falafel", "curious")))
      assert is_integer(curious)
      assert before == nil or curious <= before
    end

    test "the arrows skip what is excluded at that meal", %{foods: foods} do
      items = %{"tempeh" => 150, "funghi" => 150, "riso" => 70}
      body = rule(menu(), "tofu", "never", %{"slot" => "dinner"})

      tofu? = fn place ->
        %{body: body, foods: foods, month: 1, limit: 40, place: place}
        |> Pieces.alternatives(items, "tempeh")
        |> Enum.any?(&("tofu" in Rules.kinds(&1.info, &1.food)))
      end

      refute tofu?.({@today, "dinner"})
      assert tofu?.({@today, "lunch"})
    end

    test "another brand in an idea is judged by the steps of the idea", %{foods: foods} do
      {ideas, _} = Ideas.candidates(menu(), foods, %{month: 1})

      {_, wrap} =
        Enum.find(ideas, fn {_, r} -> r["template"] == "idea-piadina-tofu-affumicato-hummus" end)

      old = Enum.find(Map.keys(wrap["items"]), &(foods[&1]["name"] =~ ~r/tofu affumicato/i))
      brands = Ideas.alternatives(wrap, wrap["items"], old, menu(), foods, %{month: 1})
      assert brands != []

      ids = fn form, recipe ->
        %{
          body: rule(menu(), "tofu", "never", %{"form" => form}),
          foods: foods,
          month: 1,
          place: {@today, "dinner"},
          recipe: recipe
        }
        |> Pieces.choices(wrap["items"], old, [old | brands])
        |> Enum.filter(&(&1 in brands))
      end

      # The wrap has it in slices, a plate put together here has it diced.
      assert ids.("cubetti", wrap) == brands
      assert ids.("fette", wrap) == []
      assert ids.("cubetti", nil) == []
    end

    test "the arrows do not make a refused dish again", %{foods: foods} do
      items = %{"tempeh" => 150, "funghi" => 150, "riso" => 70}
      to = &%{body: &1, foods: foods, month: 1, limit: 40, place: {@today, "dinner"}}
      ids = &for(o <- Pieces.alternatives(to.(&1), items, "tempeh"), do: o.id)
      [first | _] = plain = ids.(menu())

      dish = %{
        "name" => "Quel piatto",
        "foods" => [first, "funghi", "riso"],
        "slot" => "dinner"
      }

      refused = rule(menu(), "dish:quello", "pause", Map.put(dish, "days", 14))
      assert first not in ids.(refused)
      assert plain -- ids.(refused) == [first]
      assert first in ids.(rule(menu(), "dish:quello", "less", dish))

      # «Mai più» about a dish at every meal is its vote.
      voted = fn vote, slots ->
        recipe = %{
          "id" => "quello",
          "slots" => slots,
          "items" => Map.new(dish["foods"], &{&1, 9})
        }

        menu()
        |> put_in(["recipes", "quello"], recipe)
        |> put_in(["recipe_ratings", "quello"], vote)
      end

      assert plain -- ids.(voted.(1, ["lunch", "dinner"])) == [first]
      assert first in ids.(voted.(2, ["lunch", "dinner"]))
      assert first in ids.(voted.(1, ["snack"]))
    end

    test "the pantry search puts last what is wanted less often", %{foods: foods} do
      dishes =
        for {id, food} <- [{"uno", "riso"}, {"due", "sedanini"}] do
          %{
            "id" => id,
            "name" => id,
            "slots" => ["dinner"],
            "mode" => "cook",
            "total" => 20,
            "items" => %{"tofu-affumicato" => 150, food => 80},
            "steps" => ["Cuoci."]
          }
        end

      search = fn body ->
        Planner.portion_plan(foods, dishes, %{
          requested: [{2, "dinner"}],
          stock_only: true,
          stock: %{"tofu-affumicato" => 400, "riso" => 400, "sedanini" => 400},
          tastes: Rules.active(body, @today)
        })[{2, "dinner"}].id
      end

      for {id, food} <- [{"due", "riso"}, {"uno", "sedanini"}] do
        about = hd(Rules.kinds(Bands.info(foods[food]), foods[food]))
        assert search.(rule(menu(), about, "less")) == id
      end
    end

    test "the pantry search finds no excluded dish", %{foods: foods, recipes: recipes} do
      body =
        Map.put(menu(), "stock", %{
          "tofu-affumicato" => 360,
          "riso" => 500,
          "funghi" => 450,
          "olio" => 500
        })

      search = &Kitchen.stock_meal(&1, @week, foods, recipes, {{2, "dinner"}, "any", []}, @today)
      assert {:ok, offer, _} = search.(body)
      assert is_map_key(offer.items, "tofu-affumicato")

      case search.(rule(body, "tofu", "never")) do
        {:ok, offer, _} -> refute is_map_key(offer.items, "tofu-affumicato")
        {:error, reason} -> assert reason == :unavailable
      end
    end

    test "a dish of the person is refused with its reason", %{foods: foods} do
      dish = %{
        "id" => "inv",
        "items" => %{"tofu-affumicato" => 180},
        "steps" => ["Taglia il tofu a cubetti."]
      }

      kitchen = %{foods: foods, stock: %{}, home: false, date: @today, slot: "dinner"}
      body = rule(menu(), "tofu", "never", %{"form" => "cubetti"})

      assert {:taste, %{"form" => "cubetti"}} =
               Invention.obstacle(dish, Map.put(kitchen, :body, body))

      assert Invention.obstacle(dish, Map.put(kitchen, :body, menu())) == nil
    end
  end

  describe "the guesses" do
    @plain "off-8002330032814"
    defp voted(body, dishes) do
      Enum.reduce(dishes, body, fn {id, name, vote, step}, body ->
        tofu = if id == "funghi", do: @plain, else: "tofu-affumicato"
        items = %{tofu => 150, id => 100}

        recipe = %{
          "id" => "my-#{id}",
          "name" => name,
          "slots" => ["dinner"],
          "items" => items,
          "steps" => [step]
        }

        body
        |> put_in(["recipes", "my-#{id}"], recipe)
        |> put_in(["recipe_ratings", "my-#{id}"], vote)
      end)
    end

    @cubes "Taglia il tofu a cubetti."
    @low [
      {"riso", "Riso e tofu", 2, @cubes},
      {"funghi", "Funghi e tofu", 1, @cubes},
      {"sedanini", "Pasta e tofu", 2, @cubes}
    ]
    @liked {"fagioli", "Tofu strapazzato", 5, "Sbriciola il tofu."}

    test "three dishes against and one in favour ask about the form", ctx do
      %{foods: foods, recipes: recipes} = ctx
      body = kitchen() |> voted([@liked | @low])
      assert [guess] = Rules.guesses(body, recipes, foods, @today)

      assert %{"about" => "tofu", "form" => "cubetti", "feel" => "less", "from" => "guess"} =
               guess

      assert guess["because"] =~ "voto basso a"
      assert guess["because"] =~ "«Tofu strapazzato»"
      assert Rules.ask(guess) == "Tofu a cubetti: ti piace meno?"

      # It is only a question.
      assert Rules.active(body, @today) == []

      {:ok, yes} = Rules.confirm(body, guess, @today)
      assert [%{"from" => "guess", "feel" => "less", "because" => _}] = Rules.active(yes, @today)
      assert Rules.guesses(yes, recipes, foods, @today) == []

      no = Rules.refuse(body, guess, @today)
      assert Rules.active(no, @today) == []
      assert Rules.guesses(no, recipes, foods, @today) == []

      # Taken away after a yes, it is not asked again either.
      gone = Rules.revoke(yes, guess["id"])
      assert Rules.active(gone, @today) == []
      assert Rules.guesses(gone, recipes, foods, @today) == []
      assert [again] = gone |> Rules.revoke(guess["id"]) |> Rules.guesses(recipes, foods, @today)
      assert again["id"] == guess["id"]
    end

    test "two dishes, or one that says the opposite, are not enough", ctx do
      %{foods: foods, recipes: recipes} = ctx
      few = kitchen() |> voted([@liked | Enum.take(@low, 2)])
      assert Rules.guesses(few, recipes, foods, @today) == []

      mixed = kitchen() |> voted([@liked, {"tempeh", "Tofu e tempeh", 5, @cubes} | @low])
      refute Enum.any?(Rules.guesses(mixed, recipes, foods, @today), &(&1["form"] == "cubetti"))
    end
  end

  describe "the guesses from cooking" do
    # Two weeks ago, so that no meal of these kitchens is in the way.
    defp cooked(body, dishes) do
      trials =
        for {{items, step, answers}, i} <- Enum.with_index(dishes) do
          Map.merge(answers, %{
            "date" => "2026-12-#{20 + i}",
            "slot" => "dinner",
            "dish" => "d#{i}",
            "items" => Map.merge(%{"tofu-affumicato" => 150}, items),
            "steps" => [step]
          })
        end

      Map.put(body, "trials", trials)
    end

    @bad %{"result" => "bad", "changes" => "nota-privata"}
    @failed [{%{"riso" => 70}, @cubes, @bad}, {%{"sedanini" => 70}, @cubes, @bad}]

    defp ask(body, %{foods: foods, recipes: recipes}),
      do: Rules.guesses(body, recipes, foods, @today)

    test "are asked like the others, and weigh only after a yes", ctx do
      body = cooked(kitchen(), @failed)
      assert [%{"about" => "tofu", "form" => "cubetti", "id" => id} = guess] = ask(body, ctx)
      assert guess["because"] == "In 2 pasti con tofu a cubetti hai segnato: piatto non riuscito."
      assert Rules.active(body, @today) == []

      # The same thing said by hand has the same id.
      by_hand = rule(kitchen(), "tofu", "less", %{"form" => "cubetti"})
      assert [%{"id" => ^id}] = Rules.list(by_hand, @today)

      {:ok, yes} = Rules.confirm(body, guess, @today)
      assert [%{"feel" => "less", "from" => "guess"} = kept] = Rules.active(yes, @today)
      refute inspect(kept) =~ "nota-privata"
      assert ask(yes, ctx) == []

      no = Rules.refuse(body, guess, @today)
      assert Rules.active(no, @today) == [] and ask(no, ctx) == []
      assert ask(Rules.revoke(yes, id), ctx) == []
    end

    test "join the question of the votes about the same food", ctx do
      body = kitchen() |> voted([@liked | @low]) |> cooked(@failed)
      assert [%{"form" => "cubetti", "because" => because} = guess] = ask(body, ctx)
      assert because =~ "voto basso a" and because =~ "In 2 pasti con tofu a cubetti"
      assert ask(Rules.refuse(body, guess, @today), ctx) == []
    end

    test "are never more than two, one for each food", ctx do
      dishes =
        for food <- ~w(riso sedanini),
            {step, extra} <- [{@cubes, "funghi"}, {"Tofu a fette.", "fagioli"}],
            do: {%{food => 70, extra => 100}, step, @bad}

      guesses = kitchen() |> cooked(dishes) |> ask(ctx)
      assert length(guesses) == 2
      assert [%{"about" => "tofu"}, %{"about" => other} = plain] = guesses
      assert other != "tofu" and not is_map_key(plain, "form")
      assert {:ok, _} = Rules.confirm(kitchen(), plain, @today)
    end

    test "are not made about a food that is liked, refused already or not wanted", ctx do
      body = cooked(kitchen(), @failed)
      liked = voted(body, [{"fagioli", "Tofu e fagioli", 5, @cubes}])
      assert ask(liked, ctx) == []

      # One dish that fails twice says something of the dish.
      assert kitchen() |> cooked(List.duplicate(hd(@failed), 2)) |> ask(ctx) == []

      for feel <- ~w(never less more), do: assert(body |> rule("tofu", feel) |> ask(ctx) == [])
    end
  end

  test "the minutes a plate really took keep it out of a shorter meal", ctx do
    %{foods: foods, recipes: recipes} = ctx
    # A dish voted 5 does not come back in every draw: with this one it does.
    seed = 5
    body = composed(kitchen(), foods, recipes, seed)

    # A plate put together by the search, for a lunch with little time.
    {_, recipe, items} =
      Enum.find(dishes(body, recipes), fn {key, r, _} ->
        key =~ "lunch" and r["template"] == "piatto"
      end)

    ids = items |> Map.keys() |> Enum.sort()
    past = "2026-12-28"
    meal = %{"id" => recipe["id"], "items" => items}

    loved =
      body
      |> put_in(["weeks"], %{past => %{"meals" => %{"0-lunch" => meal}, "modes" => %{}}})
      |> put_in(["recipe_ratings", recipe["id"]], 5)
      |> Kitchen.toggle_done(past, "0-lunch", Map.merge(recipes, body["recipes"]))

    known = Map.merge(recipes, loved["recipes"])

    {:ok, slow} =
      Trials.put(
        loved,
        ~D[2026-12-28],
        "lunch",
        %{"time" => "more", "minutes" => recipe["total"] + 200},
        known
      )

    lunches = fn body ->
      for {key, _, items} <- body |> composed(foods, recipes, seed) |> dishes(recipes),
          key =~ "lunch",
          do: items |> Map.keys() |> Enum.sort()
    end

    assert Dispensa.Times.limit(Kitchen.meal_mode(loved, @week, {0, "lunch"}))

    assert ids in lunches.(loved)
    refute ids in lunches.(slow)
  end

  test "a kitchen knows nothing of another one", %{foods: foods, recipes: recipes} do
    mine = menu() |> rule("tofu", "never")
    {:ok, a} = Dispensa.Repo.insert(%Kitchen{key: "user:9101", body: mine})
    {:ok, b} = Dispensa.Repo.insert(%Kitchen{key: "user:9102", body: menu()})

    assert Rules.active(Dispensa.Repo.reload(a).body, @today) != []
    other = Dispensa.Repo.reload(b).body
    assert Rules.active(other, @today) == []
    assert composed(other, foods, recipes)["weeks"] == composed(menu(), foods, recipes)["weeks"]
  end

  test "only the words of this meal go to the model" do
    body =
      kitchen()
      |> rule("tofu", "never", %{"form" => "cubetti"})
      |> rule("riso", "less", %{"slot" => "lunch"})
      |> rule("zucca", "curious")

    assert Rules.told(body, {@today, "dinner"}) == %{
             mai: ["tofu a cubetti"],
             volentieri: ["zucca"]
           }

    assert Rules.told(kitchen(), {@today, "dinner"}) == %{}
  end

  test "a form is not said twice" do
    for {kind, form} <- [{"tofu affumicato", "affumicato"}, {"tofu alle erbe", "erbe"}] do
      refute form in Rules.forms(kind)
      assert "cubetti" in Rules.forms(kind) or "fette" in Rules.forms(kind)
      # Also what was saved before.
      assert Rules.name(%{"about" => kind, "form" => form}) == kind
      {:ok, body} = Rules.add(%{}, %{"about" => kind, "form" => form, "feel" => "less"}, @today)
      assert [%{"about" => ^kind} = rule] = Rules.list(body, @today)
      refute rule["form"]
    end

    assert Rules.name(%{"about" => "tofu", "form" => "affumicato"}) == "tofu affumicato"
  end

  test "the words agree with the food" do
    say = &Rules.subject(%{"about" => &1, "form" => &2, "slot" => &3})
    assert say.("verdura", "crudo", nil) == "Verdura cruda"
    assert say.("zucchine", "cotto", "lunch") == "Zucchine cotte a pranzo"
    assert say.("cavolfiore", "cotto", nil) == "Cavolfiore cotto"

    assert Rules.feeling(%{"feel" => "pause", "until" => "2027-01-08"}) ==
             "In pausa fino all’8 gennaio"
  end

  defp items(dish), do: dish.meal["items"] || dish.recipe["items"]
end
