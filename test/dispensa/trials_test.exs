defmodule Dispensa.TrialsTest do
  use ExUnit.Case, async: false

  alias Dispensa.{
    Consultation,
    Dishes,
    DynamicRecipes,
    Extras,
    FakeAi,
    Invention,
    Kitchen,
    Kitchens,
    Repo,
    Trials
  }

  alias Ecto.Adapters.SQL.Sandbox

  @monday ~D[2026-12-21]

  @lunch Kitchens.plate("lunch")

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
  end

  defp foods, do: Kitchen.catalog("catalog")

  defp kitchen,
    do: Kitchen.initial() |> Kitchens.planned(%{}, @monday) |> Kitchens.with_menu(@monday)

  defp known(body), do: Map.merge(Kitchen.catalog("recipes"), body["recipes"])
  defp meal(body, date, slot \\ "lunch"), do: Kitchens.meal(body, date, slot)

  defp recipe(body, date, slot \\ "lunch"),
    do: Kitchen.recipe(meal(body, date, slot), known(body))

  defp toggle(body, date, slot \\ "lunch") do
    key = Kitchen.key({Date.day_of_week(date) - 1, slot})
    Kitchen.toggle_done(body, Kitchen.week_id(date), key, known(body))
  end

  defp put(body, date, answers, slot \\ "lunch"),
    do: Trials.put(body, date, slot, answers, known(body))

  defp say(body, date, answers, slot \\ "lunch") do
    {:ok, body} = put(body, date, answers, slot)
    body
  end

  defp tuesday, do: Date.add(@monday, 1)

  test "one tap is enough, and the dish goes with it as it was" do
    body = kitchen() |> toggle(@monday) |> say(@monday, %{"result" => "good"})
    dish = recipe(body, @monday)

    assert [trial] = body["trials"]
    assert trial["date"] == "2026-12-21" and trial["slot"] == "lunch"
    assert trial["dish"] == dish["id"] and trial["name"] == dish["name"]
    assert trial["items"] == @lunch and trial["steps"] == dish["steps"]
    assert trial["total"] == dish["total"] and trial["template"] == "piatto"
    assert trial["version"] == Trials.version(@lunch, dish["steps"])
    assert Trials.get(body, @monday, "lunch") == trial
  end

  test "the same answer twice is one, a correction takes its place, and it can go away" do
    logged = kitchen() |> toggle(@monday)
    body = say(logged, @monday, %{"result" => "good"})
    assert say(body, @monday, %{"result" => "good"}) == body

    answers = %{
      "result" => "soso",
      "texture" => "wet",
      "time" => "more",
      "minutes" => "35",
      "amount" => "right",
      "again" => "changed",
      "changes" => "  meno\nacqua "
    }

    assert [%{"minutes" => 35, "changes" => "meno acqua", "texture" => "wet"}] =
             say(body, @monday, answers)["trials"]

    assert {:ok, ^logged} = Trials.remove(body, @monday, "lunch", known(body))
  end

  test "only known answers are kept, and minutes make sense" do
    body = kitchen() |> toggle(@monday)
    assert {:ok, ^body} = put(body, @monday, %{"result" => "ottimo", "other" => "x"})
    assert {:ok, ^body} = put(body, @monday, %{"changes" => 3, "minutes" => "50"})
    more = %{"time" => "more"}

    for bad <- ["0", "-5", "35.5", "tanto", "9999", [], "10"],
        do: assert({:error, _} = put(body, @monday, Map.put(more, "minutes", bad)), inspect(bad))

    assert [%{"time" => "more"} = trial] =
             say(body, @monday, Map.put(more, "minutes", " "))["trials"]

    refute trial["minutes"]

    long = say(body, @monday, %{"changes" => String.duplicate("a", 900)})
    assert String.length(hd(long["trials"])["changes"]) == 200
  end

  test "it is about a dish that somebody cooked and logged" do
    body = kitchen()
    assert {:error, _} = put(body, @monday, %{"result" => "good"})
    assert {:error, _} = put(body, @monday, %{"result" => "good"}, "breakfast")

    body = toggle(body, @monday)
    assert Trials.prepared?(meal(body, @monday), recipe(body, @monday))

    # Five minutes with a banana.
    body = toggle(body, @monday, "snack")
    refute Trials.prepared?(meal(body, @monday, "snack"), recipe(body, @monday, "snack"))
    assert Trials.open?(meal(body, @monday, "snack"), recipe(body, @monday, "snack"))

    # Cooked the day before.
    second = Map.merge(meal(body, @monday), %{"ready" => "2026-12-21/0-lunch"})
    refute Trials.open?(second, recipe(body, @monday))

    # A pack to open, whatever it takes to warm it up.
    one = %{"done" => true, "items" => %{"zuppa" => 300}}
    refute Trials.open?(one, %{"total" => 5})

    free = Extras.add(kitchen(), @monday, [%{"name" => "Pizza", "kcal" => 800}], "lunch")
    assert {:error, _} = put(free, @monday, %{"result" => "good"})
    refute Trials.open?(meal(free, @monday), nil)
  end

  test "taking the meal back sets the answers aside, the same dish finds them again" do
    logged = kitchen() |> toggle(@monday)
    body = say(logged, @monday, %{"result" => "good"})
    back = toggle(body, @monday)

    assert Trials.all(back) == []
    refute Trials.get(back, @monday, "lunch")
    assert meal(back, @monday) == meal(kitchen(), @monday)
    assert Trials.get(toggle(back, @monday), @monday, "lunch")["result"] == "good"

    # Other doses, or another dish, are not what was tried.
    more = Dishes.put(back, @monday, "lunch", %{@lunch | "sedanini" => 80}, foods(), known(back))
    assert Trials.all(toggle(more, @monday)) == []
    dinner = Kitchens.plate("dinner")
    other = back |> Dishes.put(@monday, "lunch", dinner, foods(), known(back)) |> toggle(@monday)
    refute Trials.get(other, @monday, "lunch")
    assert [%{"items" => ^dinner}] = say(other, @monday, %{"result" => "bad"})["trials"]
  end

  test "a new version of the dish leaves the answer and the diary as they were" do
    body = kitchen() |> toggle(@monday)
    [dish, before] = [recipe(body, @monday), body["weeks"]]
    body = say(body, @monday, %{"time" => "more", "minutes" => 50})
    assert body["weeks"] == before

    changed = put_in(body, ["recipes", dish["id"], "steps"], ["Un altro procedimento."])
    assert changed["trials"] == body["trials"]
    last = Trials.last(changed, dish["id"], tuesday(), "lunch")
    assert last["steps"] == dish["steps"]
    assert Trials.reworded?(last, recipe(changed, tuesday()))

    # A correction speaks of the dish that was tried.
    corrected = say(changed, @monday, %{"result" => "good"})
    assert hd(corrected["trials"])["steps"] == dish["steps"]

    # Those minutes were not of these steps.
    assert Trials.timed(known(body), body)[dish["id"]]["total"] == 50
    assert Trials.timed(known(changed), changed) == known(changed)
  end

  test "a recipe of the book is still the one of the diary when its doses change" do
    body = kitchen()
    id = "quinoa-tofu"

    recipe = %{
      "id" => id,
      "name" => "Quinoa",
      "items" => %{"riso" => 70, "tempeh" => 100},
      "total" => 20
    }

    body = Kitchen.put_meal(body, @monday, "lunch", %{"id" => id}, %{id => recipe})
    week = Kitchen.week_id(@monday)
    body = Kitchen.toggle_done(body, week, "0-lunch", %{id => recipe})
    {:ok, body} = Trials.put(body, @monday, "lunch", %{"result" => "good"}, %{id => recipe})
    assert Trials.last(body, id, tuesday(), "lunch")["items"] == recipe["items"]
  end

  test "the same version has the same mark, in any order and with any number" do
    steps = ["Uno.", "Due."]
    mark = Trials.version(%{"a" => 1, "b" => 2.5}, steps)
    assert mark == Trials.version(%{"b" => 2.50, "a" => 1.0}, steps)
    refute mark == Trials.version(%{"a" => 1, "b" => 2}, steps)
    refute mark == Trials.version(%{"a" => 1, "b" => 2.5}, Enum.reverse(steps))
  end

  test "the last time comes before the meal, with doses only when they are worth it" do
    items = %{@lunch | "sedanini" => 80}

    body =
      kitchen()
      |> toggle(@monday)
      |> say(@monday, %{"result" => "good"})
      |> then(&Dishes.put(&1, tuesday(), "lunch", items, foods(), known(&1)))

    id = meal(body, @monday)["id"]
    assert meal(body, tuesday())["id"] == id
    refute Trials.last(body, id, @monday, "lunch")
    last = Trials.last(body, id, @monday, "dinner")
    assert last == Trials.last(body, id, tuesday(), "lunch")
    assert Trials.latest(body) == %{id => last}

    assert Trials.doses(last, items) == @lunch
    refute Trials.doses(last, @lunch)
    refute Trials.doses(nil, items)
    refute Trials.doses(last, %{"riso" => 80})

    for wrong <- [
          %{"result" => "bad"},
          %{"again" => "no"},
          %{"amount" => "little"},
          %{"texture" => "dry"}
        ],
        do: refute(Trials.doses(Map.merge(last, wrong), items))
  end

  test "real minutes count when longer, as work, until the person says otherwise" do
    body = kitchen() |> toggle(@monday) |> say(@monday, %{"time" => "more", "minutes" => 45})
    id = meal(body, @monday)["id"]
    plain = known(body)
    timed = Trials.timed(plain, body)

    assert timed[id]["total"] == 45 and timed[id]["stated"] == plain[id]["total"]
    assert timed[id]["hands"] == plain[id]["hands"] + 45 - plain[id]["total"]
    assert Map.delete(timed, id) == Map.delete(plain, id)
    assert Trials.timed(timed, body) == timed
    assert Trials.untimed(timed[id]) == plain[id]

    # What is saved is the recipe, not the time of one evening.
    empty = Kitchen.initial()
    assert DynamicRecipes.remember(empty, timed[id])["recipes"][id] == plain[id]
    {:ok, saved} = Invention.save_recipe(empty, timed[id], nil, @monday)
    assert saved["recipes"][id]["total"] == plain[id]["total"]
    refute saved["recipes"][id]["stated"]

    # «Di più» without a number does not forget the number of before.
    later = body |> toggle(tuesday())
    assert Trials.timed(plain, say(later, tuesday(), %{"time" => "more"})) == timed
    assert Trials.timed(plain, say(later, tuesday(), %{"time" => "said"})) == plain
    assert Trials.timed(plain, toggle(body, @monday)) == plain
  end

  test "another dish made from a slow one starts from the minutes of the recipe" do
    body = kitchen() |> toggle(@monday) |> say(@monday, %{"time" => "more", "minutes" => 45})
    stated = recipe(body, @monday)["total"]
    timed = Trials.timed(known(body), body)
    # Something only the person adds: it is a dish of its own.
    items = Map.put(@lunch, "banana", 100)
    body = Dishes.put(body, tuesday(), "lunch", items, foods(), timed)
    assert %{"mode" => "manual", "total" => ^stated} = recipe(body, tuesday())
  end

  test "a dish that takes longer here does not stay in a shorter meal" do
    body = kitchen()
    day = tuesday()

    change =
      &Kitchen.schedule(&1, Kitchen.week_id(day), foods(), &2, %{}, %{{1, "lunch"} => "30"}, day)

    id = meal(body, day)["id"]

    {:ok, same} = change.(body, known(body))
    assert meal(same, day)["id"] == id

    body = body |> toggle(@monday) |> say(@monday, %{"time" => "more", "minutes" => 90})
    {:ok, other} = change.(body, Trials.timed(known(body), body))
    refute meal(other, day)["id"] == id
    assert other["trials"] == body["trials"]
  end

  test "a dish that takes longer here says so also when it is found again" do
    found = fn body, minutes, only ->
      only = &(is_nil(&1.name) and only.(&1))
      options = [count: 1, only: only, minutes: minutes]
      recipes = Trials.timed(known(body), body)
      week = Kitchen.week_id(tuesday())
      Kitchen.ideas(body, week, "1-dinner", foods(), recipes, tuesday(), options)
    end

    # A plate put together by the search, cooked the day before.
    [%{recipe: %{"id" => id} = plate}] = found.(kitchen(), nil, fn _ -> true end)
    assert plate["template"] == "piatto"
    ids = Enum.sort(Map.keys(plate["items"]))
    same = &(Enum.sort(for({id, _} <- &1.parts, do: id)) == ids)

    body =
      kitchen()
      |> then(&Dishes.put(&1, @monday, "lunch", plate["items"], foods(), known(&1)))
      |> toggle(@monday)

    slow = say(body, @monday, %{"time" => "more", "minutes" => 90})
    total = plate["total"]
    assert [%{recipe: %{"id" => ^id, "total" => ^total}}] = found.(body, :any, same)

    assert [%{recipe: %{"id" => ^id, "total" => 90, "stated" => ^total}}] =
             found.(slow, :any, same)

    # That dinner is too short for it now.
    assert found.(slow, nil, same) == []

    # An invention with the same products is cooked in another way: its minutes
    # say nothing of the plate.
    invented =
      plate
      |> Map.drop(~w(template hands minutes))
      |> Map.merge(%{"id" => "inventato", "mode" => "manual", "invented" => true})
      |> Map.merge(%{"name" => "Un’altra cosa", "steps" => ["Cuoci tutto in forno."]})

    other =
      body
      |> put_in(["recipes", "inventato"], invented)
      |> put_in(["recipe_ratings", "inventato"], 4)
      |> update_in(["weeks", Kitchen.week_id(@monday), "meals", "0-lunch"], fn meal ->
        %{meal | "id" => "inventato"}
      end)
      |> say(@monday, %{"time" => "more", "minutes" => 90})

    assert Trials.timed(known(other), other)["inventato"]["stated"] == total
    assert [%{recipe: %{"id" => ^id, "total" => ^total}}] = found.(other, nil, same)
  end

  test "the minutes of a dish made with what is at home count, whatever its seasoning" do
    {ideas, _} = Dispensa.Ideas.candidates(kitchen(), foods(), %{month: 12})
    template = "idea-polenta-lenticchie-funghi-trifolati"
    {id, idea} = Enum.find(ideas, fn {_, r} -> r["template"] == template end)

    cooked = fn {id, recipe, pantry} ->
      items = recipe["items"]
      meal = %{"id" => id, "items" => items, "pantry" => pantry}
      key = ["weeks", Kitchen.week_id(@monday), "meals", "0-lunch"]

      kitchen()
      |> put_in(key, meal)
      |> put_in(["recipes", id], recipe)
      |> toggle(@monday)
      |> say(@monday, %{"time" => "more", "minutes" => 90})
    end

    body = cooked.({id, idea, Dispensa.Ideas.pantry(idea)})
    assert hd(body["trials"])["steps"] != idea["steps"]
    assert Trials.timed(%{id => idea}, body)[id]["total"] == 90

    # A dish of the book has its own words for the pantry.
    {id, dish} = Enum.find(Kitchen.catalog("recipes"), fn {_, r} -> r["pantry"]["steps"] end)
    body = cooked.({id, dish, dish["pantry"]})
    assert Trials.timed(%{id => dish}, body)[id]["total"] == 90
    # With other steps it is not the dish that was tried.
    other = Map.merge(dish, %{"steps" => ["Altro."], "pantry" => nil})
    assert Trials.timed(%{id => other}, body)[id]["total"] == dish["total"]
  end

  test "«Lo rifaresti? No» changes no menu and no vote" do
    body = kitchen() |> toggle(@monday)
    said = say(body, @monday, %{"again" => "no"})
    assert Map.delete(said, "trials") == body
    assert Trials.timed(known(said), said) == known(said)
    assert Kitchen.available?(said, recipe(said, @monday), foods())
  end

  test "the origin of a dish is one thing, having made it another" do
    body = kitchen()
    dish = recipe(body, @monday)
    assert Trials.origin(dish) == :app
    assert Trials.origin(Kitchen.catalog("recipes") |> Map.values() |> hd()) == :book
    assert Trials.origin(%{"template" => "idea-polenta-lenticchie-funghi-trifolati"}) == :book
    [scheme | _] = Map.keys(Dispensa.Schemes.all())
    assert Trials.origin(%{"template" => scheme}) == :app
    assert Trials.origin(%{"mode" => "manual", "invented" => true}) == :ai
    assert Trials.origin(%{"mode" => "manual", "steps" => [], "slots" => ["lunch"]}) == :own

    assert Trials.made(body, dish["id"]) == {0, nil}
    body = body |> toggle(@monday) |> toggle(tuesday())
    assert Trials.made(body, dish["id"]) == {2, tuesday()}
    key = ["weeks", "2026-12-21", "meals", "1-lunch", "ready"]
    assert Trials.made(put_in(body, key, "2026-12-21/0-dinner"), dish["id"]) == {1, @monday}
  end

  test "the question comes once per meal, stops when ignored and obeys the person" do
    body = kitchen()
    assert Trials.ask?(body, @monday, "lunch")
    one = Trials.asked(body, @monday, "lunch")
    refute Trials.ask?(one, @monday, "lunch")
    assert Trials.ask?(one, @monday, "dinner")
    refute Trials.last_call?(one)

    three = one |> Trials.asked(@monday, "dinner") |> Trials.asked(tuesday(), "lunch")
    assert Trials.last_call?(three) and Trials.asking(three) == :quiet
    refute Trials.ask?(three, tuesday(), "dinner")

    # An answer, even one looked for later, says that it is welcome.
    answered = three |> toggle(@monday) |> say(@monday, %{"result" => "soso"})
    assert Trials.asking(answered) == :on

    off = Trials.prompts(answered, false)
    assert Trials.asking(off) == :off
    assert Trials.asking(say(off, @monday, %{"result" => "good"})) == :off
    assert Trials.asking(Trials.prompts(off, true)) == :on
    assert Trials.asking(Trials.prompts(three, true)) == :on
    assert body |> Trials.prompts(false) |> Trials.prompts(true) == body
  end

  test "a meal taken back was not a question ignored" do
    log = &(&1 |> toggle(&2) |> Trials.asked(&2, "lunch"))
    wednesday = Date.add(@monday, 2)
    three = kitchen() |> log.(@monday) |> log.(tuesday()) |> log.(wednesday)
    assert Trials.asking(three) == :quiet

    back = toggle(three, wednesday)
    assert Trials.asking(back) == :on
    # The same meal is not asked about twice, and does not count twice.
    refute Trials.ask?(back, wednesday, "lunch")
    again = back |> toggle(wednesday) |> toggle(wednesday)
    assert again["trial_prompts"] == back["trial_prompts"]

    # Once answered it was not ignored, and the others keep their count.
    answered = kitchen() |> log.(@monday) |> say(@monday, %{"result" => "good"})
    later = answered |> log.(tuesday()) |> toggle(@monday)
    assert later["trial_prompts"]["ignored"] == 1
  end

  test "damaged answers are ignored" do
    body = kitchen() |> toggle(@monday) |> say(@monday, %{"result" => "bad"})
    [trial] = body["trials"]

    for bad <- [
          Map.delete(trial, "items"),
          %{trial | "items" => "riso"},
          %{trial | "items" => %{"riso" => "70"}},
          %{trial | "steps" => "Cuoci."},
          %{trial | "result" => %{}},
          Map.put(trial, "changes", %{}),
          Map.put(trial, "minutes", "35")
        ] do
      body = Map.put(body, "trials", [bad])
      assert Trials.all(body) == [] and Trials.latest(body) == %{}
      assert Trials.suggestions(body, foods()) == []
      assert Trials.timed(known(body), body) == known(body)
    end

    assert Trials.all(%{body | "trials" => [Map.delete(trial, "steps")]}) != []

    for bad <- ["?", ["?"], %{"asked" => "?", "ignored" => "2"}] do
      body = Map.put(body, "trial_prompts", bad)
      assert Trials.asking(body) == :on and not Trials.last_call?(body)
      assert Trials.ask?(body, tuesday(), "lunch")
      assert Trials.asked(body, tuesday(), "lunch")["trial_prompts"]["ignored"] == 1
      assert is_map(Trials.prompts(body, false)["trial_prompts"])
    end
  end

  test "the limits of what is written are said and kept" do
    body = kitchen() |> toggle(@monday)
    long = %{"time" => "more", "minutes" => "1441"}
    assert {:error, message} = put(body, @monday, long)
    assert message =~ "1.440 minuti"
    assert {:error, ^message} = put(body, @monday, %{long | "minutes" => 2000})
    assert {:ok, _} = put(body, @monday, %{long | "minutes" => "1440"})

    # An accent on another is still one letter.
    heavy = String.duplicate("a" <> String.duplicate("\u0301", 200), 200)
    assert String.length(heavy) == 200
    kept = say(body, @monday, %{"result" => "good", "changes" => heavy})
    assert byte_size(hd(kept["trials"])["changes"] || "") <= 800
    plain = say(body, @monday, %{"changes" => String.duplicate("è", 300)})
    assert String.length(hd(plain["trials"])["changes"]) == 200
  end

  test "the oldest answers leave after two hundred" do
    old =
      for n <- 1..230 do
        date = ~D[2025-01-01] |> Date.add(n) |> Date.to_iso8601()
        %{"date" => date, "slot" => "dinner", "dish" => "x", "items" => %{}, "result" => "good"}
      end

    body = kitchen() |> Map.put("trials", old) |> toggle(@monday)
    trials = say(body, @monday, %{"result" => "good"})["trials"]
    assert length(trials) == 200
    assert hd(trials)["date"] == "2026-12-21"
    refute Enum.any?(trials, &(&1["date"] == "2025-01-02"))
  end

  test "older kitchens work, with the card once written in the meal" do
    body = kitchen() |> toggle(@monday)
    refute is_map_key(body, "trials") or is_map_key(body, "trial_prompts")
    assert Trials.all(body) == [] and Trials.suggestions(body, foods()) == []
    assert Trials.all(Map.put(body, "trials", "?")) == []

    path = ["weeks", "2026-12-21", "meals", "0-lunch", "trial"]
    old = put_in(body, path, %{"texture" => "firm", "total" => 40, "yield_g" => 300})

    assert Trials.get(old, @monday, "lunch") == %{
             "texture" => "hard",
             "time" => "more",
             "minutes" => 40
           }

    new = say(old, @monday, Trials.get(old, @monday, "lunch"))
    assert [%{"minutes" => 40, "texture" => "hard"}] = new["trials"]
    assert new["weeks"] == body["weeks"]
    assert {:ok, ^body} = Trials.remove(old, @monday, "lunch", known(old))
  end

  describe "suggestions" do
    defp tofu(body, date, answers, beside, step \\ "Taglia il tofu a cubetti e rosolalo.") do
      items = Map.merge(%{"tofu-affumicato" => 150}, beside)
      id = "d-#{date}"

      recipe = %{"id" => id, "name" => id, "items" => items, "total" => 20, "steps" => [step]}
      recipes = Map.put(known(body), id, recipe)
      week = Kitchen.week_id(date)
      key = Kitchen.key({Date.day_of_week(date) - 1, "lunch"})
      body = Kitchen.put_meal(body, date, "lunch", %{"id" => id, "items" => items}, recipes)
      body = Kitchen.toggle_done(body, week, key, recipes)
      {:ok, body} = Trials.put(body, date, "lunch", answers, recipes)
      body
    end

    test "a guess needs two meals that went wrong with the same food and form" do
      one =
        tofu(kitchen(), @monday, %{"texture" => "dry", "changes" => "segreto"}, %{"riso" => 70})

      assert Trials.suggestions(one, foods()) == []

      two = tofu(one, tuesday(), %{"result" => "bad"}, %{"sedanini" => 70})

      assert Trials.suggestions(two, foods()) == [
               %{
                 "about" => "tofu",
                 "form" => "cubetti",
                 "feel" => "less",
                 "from" => "guess",
                 "because" => "In 2 pasti con tofu a cubetti hai segnato: consistenza asciutta."
               }
             ]

      # Another form is another fact, and one good time is enough to doubt.
      other = tofu(one, tuesday(), %{"result" => "bad"}, %{}, "Sbriciola il tofu.")
      assert Trials.suggestions(other, foods()) == []
      good = tofu(two, Date.add(@monday, 2), %{"result" => "good"}, %{})
      assert Trials.suggestions(good, foods()) == []
      soso = tofu(two, Date.add(@monday, 2), %{"result" => "soso"}, %{})
      assert Trials.suggestions(soso, foods()) == Trials.suggestions(two, foods())
    end

    test "two failed dishes name one food, not everything on the plate" do
      bad = %{"result" => "bad"}
      once = tofu(kitchen(), @monday, bad, %{"riso" => 70, "funghi" => 100})
      # The same dish again says nothing more of its foods.
      same = tofu(once, tuesday(), bad, %{"riso" => 80, "funghi" => 100})
      assert Trials.suggestions(same, foods()) == []

      body = tofu(once, tuesday(), bad, %{"riso" => 70, "funghi" => 100, "fagioli" => 60})

      assert [%{"about" => "tofu", "because" => because}] =
               Trials.suggestions(body, foods())

      assert because =~ "piatto non riuscito"
    end

    test "the same dish with another brand or another rice is not another dish" do
      bad = %{"result" => "bad"}

      rices =
        for {id, f} <- foods(), info = Dispensa.Bands.info(f), info.family == "riso", do: id

      [one, other | _] = Enum.sort(rices)
      body = tofu(kitchen(), @monday, bad, %{one => 70})
      assert Trials.suggestions(tofu(body, tuesday(), bad, %{other => 70}), foods()) == []
      assert [_] = Trials.suggestions(tofu(body, tuesday(), bad, %{"sedanini" => 70}), foods())
    end
  end

  test "neither the consultation nor an invented dish sends what was said" do
    FakeAi.simulate(FakeAi.says())
    answers = %{"result" => "bad", "changes" => "nota-privata"}
    body = kitchen() |> toggle(@monday) |> say(@monday, answers)

    talk = Map.merge(Consultation.empty(), %{"fields" => Kitchens.fields(), "consent_on" => "x"})
    {:ok, talk} = Consultation.add_user(talk, "Come va?")
    Consultation.reply(:home, talk, body, foods(), tuesday())

    meal = %{
      body: body,
      foods: foods(),
      recipes: known(body),
      today: tuesday(),
      date: tuesday(),
      slot: "dinner",
      meals: for(s <- Kitchen.slots(), do: %{slot: s, state: :empty, name: nil}),
      eaten: %{kcal: 0, protein: 0},
      target: %{kcal: 2000, protein: 120},
      stock: %{},
      home: false,
      minutes: 15,
      soon: []
    }

    talk = Invention.load(:home).body |> Invention.about(tuesday(), "dinner")
    {:ok, talk} = Consultation.add_user(talk, "Proponimi tre piatti")
    Invention.reply(:home, talk, meal)

    sent = requests([])
    assert Enum.any?(sent, &(&1 =~ "Come va?")) and Enum.any?(sent, &(&1 =~ "Proponimi"))
    refute Enum.any?(sent, &(&1 =~ "nota-privata" or &1 =~ "trials"))
  end

  defp requests(known) do
    receive do
      {:request, _, _, _, payload} -> requests([payload | known])
    after
      0 -> known
    end
  end

  test "two kitchens share nothing" do
    mine = Kitchens.ready({:user, 71}, &(Kitchens.with_menu(&1, @monday) |> toggle(@monday)))
    other = Kitchens.ready({:user, 72}, &(Kitchens.with_menu(&1, @monday) |> toggle(@monday)))
    answers = %{"changes" => "solo mio", "time" => "more", "minutes" => 60}
    {:ok, _} = Kitchen.save(mine, say(mine.body, @monday, answers))

    assert [%{"changes" => "solo mio"}] = Kitchen.load({:user, 71}).body["trials"]
    theirs = Kitchen.load({:user, 72}).body
    assert theirs == other.body and Trials.all(theirs) == []
    assert Trials.timed(known(theirs), theirs) == known(theirs)
    refute inspect(Kitchen.catalog("recipes"), limit: :infinity) =~ "solo mio"
  end
end
