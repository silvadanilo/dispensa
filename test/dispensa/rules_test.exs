defmodule Dispensa.RulesTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Discover, Invention, Kitchen, Kitchens, Offers, Pieces, Rules}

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
