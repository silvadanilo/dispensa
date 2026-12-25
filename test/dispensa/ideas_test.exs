defmodule Dispensa.IdeasTest do
  use ExUnit.Case, async: false

  alias Dispensa.{
    Bands,
    Barcode,
    Dishes,
    Greens,
    Ideas,
    Kitchen,
    Kitchens,
    Menu,
    Offers,
    Planner,
    Taste,
    Times
  }

  @today ~D[2027-01-11]
  @week "2027-01-11"
  @shops ~w(Esselunga KoRo Lidl Tigros)

  setup_all do
    %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
  end

  defp body(changes \\ %{}) do
    Kitchen.initial()
    |> Kitchens.planned(%{"stores" => @shops}, @today, Kitchens.fields())
    |> Map.merge(changes)
  end

  defp ideas(body, foods, opts \\ %{}) do
    {recipes, votes} = Ideas.candidates(body, foods, Map.merge(%{month: 1}, opts))
    {Map.new(recipes, fn {_, r} -> {r["template"], r} end), votes}
  end

  test "every idea is vegan, complete and made of products the menus may use", %{foods: foods} do
    ideas = Ideas.all()
    assert length(Enum.uniq_by(ideas, & &1["id"])) == length(ideas)

    for idea <- ideas do
      several = Enum.filter(idea["items"], & &1["or"])
      assert length(several) <= 1
      choices = Enum.flat_map(several, &[&1 | &1["or"]])
      words = Enum.flat_map(choices, &[&1["called"], &1["the"], &1["do"]])
      texts = [idea["name"], idea["why"] | idea["seasoning"] ++ idea["steps"] ++ words]

      # Every vegetable has its words, and the text has a place for them.
      assert Enum.all?(words, &is_binary/1), idea["name"]
      if several == [], do: refute(idea["name"] =~ "{called}")
      assert "{do}" in idea["steps"] == (several != []), idea["name"]
      refute Regex.match?(~r/\{(?!called\}|the\}|do\})/, Enum.join(texts, " ")), idea["name"]

      refute Enum.any?(texts, &Barcode.blocked?/1), idea["name"]
      assert "idea-" <> _ = idea["id"]
      assert idea["minutes"] in 5..30
      assert idea["steps"] != []

      for %{"id" => id, "g" => grams} <- idea["items"] ++ choices do
        assert Planner.suggestible_food?(id, foods[id]), "#{idea["name"]}: #{id}"
        assert Bands.info(foods[id]).eligible, "#{idea["name"]}: #{id}"
        assert grams > 0
      end

      for choice <- if(choices == [], do: [nil], else: choices) do
        items = Map.new(idea["items"] -- several, &{&1["id"], &1["g"]})
        items = if choice, do: Map.put(items, choice["id"], choice["g"]), else: items
        assert round(Planner.totals(foods, items).kcal) in 400..950, idea["name"]
      end
    end
  end

  test "a product without a known shop gives way to one that can be found", %{foods: foods} do
    {ideas, _} = ideas(body(), foods)
    kebab = ideas["idea-kebab-vegetale-piadina"]["items"]
    # The book names one whose shop nobody knows.
    refute is_map_key(kebab, "off-7649990821887")

    for {_, r} <- ideas, {id, _} <- r["items"], do: refute(foods[id]["store"] == "Altro")

    # At home it is found.
    {ideas, _} = ideas(body(%{"stock" => %{"off-7649990821887" => 160}}), foods)
    assert is_map_key(ideas["idea-kebab-vegetale-piadina"]["items"], "off-7649990821887")
  end

  test "votes, strict shops and an empty pantry are respected", %{foods: foods} do
    never = %{"cotolette-vemondo" => 1, "fr-cavolo-cappuccio" => 1}
    {ideas, _} = ideas(body(%{"ratings" => never}), foods)
    for {_, r} <- ideas, {id, _} <- r["items"], do: refute(is_map_key(never, id))
    # Nothing else is a cabbage: the idea stays out.
    refute is_map_key(ideas, "idea-kebab-vegetale-piadina")
    assert is_map_key(ideas, "idea-pinsa-bianca-porri-stufati-cotoletta-strisce")

    stores = %{"preferred" => ["Lidl"], "strict" => true}
    {ideas, _} = ideas(body(%{"stores" => stores}), foods)

    for {_, r} <- ideas, {id, _} <- r["items"] do
      assert foods[id]["store"] == "Base" or "Lidl" in Dispensa.Stores.outlets(foods[id])
    end

    assert {none, _} = ideas(body(), foods, %{home: true, stock: %{}})
    assert none == %{}
  end

  test "the roles written in the book admit their products", %{foods: foods} do
    frozen = "es-602101"
    {ideas, _} = ideas(body(%{"ratings" => %{frozen => 1}}), foods)

    items = ideas["idea-polenta-lenticchie-funghi-trifolati"]["items"]
    assert [other] = for({id, _} <- items, Bands.info(foods[id]).family == "funghi", do: id)
    refute other == frozen

    for idea <- Ideas.all(), %{"roles" => roles} = item <- idea["items"] do
      assert to_string(Bands.info(foods[item["id"]]).role) in roles
    end
  end

  test "a vote belongs to the idea, whatever the brands", %{foods: foods} do
    {ideas, _} = ideas(body(), foods)
    recipe = ideas["idea-kebab-vegetale-piadina"]
    old = %{recipe | "id" => "idea-kebab-vegetale-piadina-altra"}
    voted = &%{"recipes" => %{old["id"] => old}, "recipe_ratings" => %{old["id"] => &1}}

    assert {_, votes} = ideas(body(voted.(5)), foods)
    assert votes == %{recipe["id"] => 5}

    {ideas, _} = ideas(body(voted.(1)), foods)
    refute is_map_key(ideas, recipe["template"])

    # The last vote counts, also when it goes down or away with other brands.
    body = put_in(body(voted.(5)), ["recipes", recipe["id"]], recipe)
    assert Ideas.vote(body, recipe) == 5
    lower = Kitchen.rating(body, "recipe_ratings", recipe["id"], 2, %{}, @today)
    assert Ideas.vote(lower, old) == 2
    assert Kitchen.rating(body, "recipe_ratings", recipe["id"], 0, %{})["recipe_ratings"] == %{}
  end

  test "a refusal holds for the archived brands and the meals to come", %{foods: foods} = ctx do
    {ideas, _} = ideas(body(), foods)
    recipe = Map.delete(ideas["idea-polenta-lenticchie-funghi-trifolati"], "proposed")
    other = %{recipe | "id" => recipe["id"] <> "-altra"}
    saved = %{recipe["id"] => recipe, other["id"] => other}
    recipes = Map.merge(ctx.recipes, saved)

    meals = %{
      "1-dinner" => %{"id" => other["id"]},
      "2-dinner" => %{"id" => other["id"], "done" => true},
      "3-dinner" => %{"id" => "p1"}
    }

    body =
      put_in(body(%{"recipes" => saved}), ["weeks", @week], %{
        "meals" => meals,
        "modes" => %{},
        "seed" => 1
      })

    ask = %{home: false, with: [], query: "polenta trifolati"}

    names = fn body ->
      found = Offers.find(body, @today, "dinner", foods, recipes, @today, ask)
      for {_, list} <- found, o <- list, do: o.recipe["name"]
    end

    assert recipe["name"] in names.(body)
    body = Kitchen.rating(body, "recipe_ratings", recipe["id"], 1, recipes, @today)
    refute Kitchen.available?(body, other, foods)
    refute recipe["name"] in names.(body)
    assert Enum.sort(Map.keys(body["weeks"][@week]["meals"])) == ["2-dinner", "3-dinner"]
  end

  test "a leftover from another shop does not hide what can be bought", %{foods: foods} do
    id = "idea-polenta-lenticchie-funghi-trifolati"
    polenta? = &(Bands.info(foods[&1]).family == "polenta")
    kinds = for {food, f} <- foods, polenta?.(food), Planner.suggestible_food?(food, f), do: food
    stores = %{"preferred" => @shops, "strict" => true}
    coop = Enum.find(kinds, &(foods[&1]["store"] == "Coop"))
    assert coop

    polentas = fn grams, opts ->
      body = body(%{"stores" => stores, "stock" => %{coop => grams}})
      {recipes, _} = Ideas.candidates(body, foods, Map.merge(%{month: 1}, opts))

      for {_, %{"template" => ^id} = r} <- recipes, {food, _} <- r["items"], polenta?.(food) do
        food
      end
    end

    # One gram is no serving. With enough of it, other meals may still need it.
    assert [bought] = polentas.(1, %{})
    assert foods[bought]["store"] in @shops
    assert Enum.sort(polentas.(500, %{})) == Enum.sort([coop, bought])
  end

  test "a food to avoid counts in the seasoning and the directions too", %{foods: foods} do
    ragu = "idea-pasta-ragu-soia"
    {ideas, _} = ideas(body(), foods)
    assert recipe = ideas[ragu]
    assert Kitchen.available?(body(), recipe, foods)

    body = put_in(body(), ["plan", "avoid"], ["alloro"])
    {left, _} = ideas(body, foods)
    assert Map.keys(ideas) -- Map.keys(left) == [ragu]
    # The archived one cannot be found by name either.
    refute Kitchen.available?(body, recipe, foods)

    {left, _} = ideas(put_in(body(), ["plan", "avoid"], ["aglio"]), foods)
    assert map_size(left) > 0
    for {_, r} <- left, do: refute(Enum.join(r["steps"], " ") =~ ~r/\baglio\b/)
  end

  test "an idea already on the table is the same one with other brands", ctx do
    settings = Application.fetch_env!(:dispensa, Dispensa.Menu)
    on_exit(fn -> Application.put_env(:dispensa, Dispensa.Menu, settings) end)
    Application.put_env(:dispensa, Dispensa.Menu, [])

    {ideas, _} = ideas(body(), ctx.foods)
    recipe = ideas["idea-polenta-lenticchie-funghi-trifolati"]
    other = %{Map.delete(recipe, "proposed") | "id" => recipe["id"] <> "-altra"}

    # Pinned with its own servings, and loved: the week does not repeat it.
    pinned = %{"id" => other["id"], "items" => other["items"], "pin" => true}
    week = %{"meals" => %{"0-dinner" => pinned}, "modes" => %{}, "seed" => 1}

    body =
      %{"recipes" => %{other["id"] => other}, "recipe_ratings" => %{other["id"] => 5}}
      |> body()
      |> put_in(["weeks", @week], week)

    filled = Kitchen.fill_missing(body, @week, ctx.foods, ctx.recipes, @today)
    meals = Kitchen.meals(filled, @week)
    assert map_size(meals) == 28

    same =
      for {k, m} <- meals, filled["recipes"][m["id"]]["template"] == recipe["template"], do: k

    assert same == ["0-dinner"]

    # Another dish instead of it is not the same idea again.
    key = {0, "dinner"}

    opts = %{
      requested: [key],
      avoid: %{key => [other["id"]]},
      stores: body["stores"],
      only: &(&1.id == recipe["id"])
    }

    assert Menu.choices(ctx.foods, [recipe, other], opts, 5) == []
    assert [_ | _] = Menu.choices(ctx.foods, [recipe, other], %{opts | avoid: %{}}, 5)

    eaten = put_in(week, ["meals", "0-dinner", "done"], true)
    taste = Taste.build(put_in(body, ["weeks", @week], eaten), %{}, ctx.foods, @week)
    assert Taste.recent(taste, recipe["template"], nil, 1) > 1
  end

  test "who has five minutes finds ideas to put together", %{foods: foods} = ctx do
    quick = for %{"minutes" => 5} = idea <- Ideas.all(), do: idea
    assert length(quick) >= 12

    for idea <- quick do
      items = Map.new(idea["items"], &{&1["id"], &1["g"]})
      totals = Planner.totals(foods, items)
      assert round(totals.kcal) in 550..800, idea["name"]
      assert totals.protein >= 25, idea["name"]
      refute Enum.join(idea["steps"], " ") =~ ~r/padella|forno|less[ao]|rosola/i, idea["name"]
    end

    modes = for day <- 0..6, slot <- ~w(lunch dinner), into: %{}, do: {"#{day}-#{slot}", "5"}
    body = body(%{"weekly_modes" => modes})
    week = %{"meals" => %{}, "modes" => %{}, "seed" => 1}
    body = put_in(body, ["weeks", @week], week)
    settings = Application.fetch_env!(:dispensa, Dispensa.Menu)
    on_exit(fn -> Application.put_env(:dispensa, Dispensa.Menu, settings) end)
    Application.put_env(:dispensa, Dispensa.Menu, [])
    body = Kitchen.fill_missing(body, @week, foods, ctx.recipes, @today)

    ideas =
      for {_, meal} <- Kitchen.meals(body, @week),
          recipe = body["recipes"][meal["id"]],
          Ideas.idea?(recipe),
          do: recipe

    assert length(ideas) >= 2
    assert Enum.all?(ideas, &(Times.needed(&1) <= 5 and &1["total"] <= 15))
  end

  test "an idea that almost cooks itself is quick, whatever the clock says", ctx do
    %{foods: foods} = ctx
    easy = for %{"hands" => 5} = idea <- Ideas.all(), do: idea
    assert length(easy) >= 12

    for idea <- easy do
      assert idea["minutes"] in 6..15, idea["name"]

      for %{"id" => id} <- idea["items"], food = foods[id] do
        refute Greens.kind(food, Bands.info(food)) == :fresh, idea["name"]
      end
    end

    {ideas, _} = ideas(body(), foods)
    sedanini = ideas["idea-sedanini-ratatouille-tofu-affumicato"]
    assert %{"total" => 15, "hands" => 5} = sedanini
    assert Times.easy?(sedanini)
  end

  test "a slower product in the place of another makes the idea longer", %{foods: foods} do
    id = "idea-polenta-lenticchie-funghi-trifolati"
    {ideas, _} = ideas(body(), foods)
    assert ideas[id]["total"] == 15

    slow = "kr-polenta-bio-2-kg"
    {ideas, _} = ideas(body(%{"stock" => %{slow => 500}}), foods, %{stock: %{slow => 500}})
    assert is_map_key(ideas[id]["items"], slow)
    assert Times.needed(ideas[id]) == 50 and ideas[id]["total"] == 50

    # The arrows do not offer it when the meal leaves fifteen minutes.
    {ideas, _} = ideas(body(), foods)
    items = ideas[id]["items"]
    now = Enum.find(Map.keys(items), &(Bands.info(foods[&1]).role == :polenta))
    opts = %{stock: %{slow => 500}, month: 1, home: true}
    other = &Ideas.alternatives(ideas[id], items, now, body(), foods, Map.put(opts, :minutes, &1))
    assert slow in other.(nil)
    refute slow in other.(15)

    # Every idea of the week tells the time of its slowest substitute.
    for {_, recipe} <- ideas, do: assert(Times.needed(recipe) <= recipe["total"])
  end

  test "a favourite idea with two brands is one favourite", %{foods: foods} = ctx do
    # The brand voted some weeks ago and the one proposed today.
    {ideas, _} = ideas(body(), foods)
    now = ideas["idea-sedanini-ratatouille-tofu-affumicato"]
    old = Map.merge(now, %{"id" => "idea-sedanini-old", "slots" => []})

    opts = %{
      requested: [{0, "lunch"}],
      minutes: %{{0, "lunch"} => 5},
      recipe_ratings: %{now["id"] => 5, old["id"] => 5},
      seed: 1,
      kcal: 2100,
      protein: 100
    }

    recipes = [now, old | Map.values(ctx.recipes)]
    assert [%{dish: dish, pieces: nil}] = Menu.remembered(foods, recipes, opts)
    assert dish == now["id"]
  end

  test "a vegetable gives way to another one, in the name and in the steps", %{foods: foods} do
    id = "idea-cotoletta-croccante-crema-cannellini-broccoli-dorati"
    names = &(ideas(&1, foods) |> elem(0) |> get_in([id, "name"]))
    fennel = "Cotoletta croccante con crema di cannellini e finocchi dorati"

    # Fennel is in the book, and leaves only the kitchens that refuse it.
    seeds = for seed <- 1..30, do: elem(ideas(body(), foods, %{seed: seed}), 0)[id]["name"]
    assert fennel in seeds
    assert Enum.any?(seeds, &(&1 =~ "broccoli"))

    refused = body(%{"ratings" => %{"fr-finocchi" => 1}})

    for seed <- 1..30, {_, r} <- elem(ideas(refused, foods, %{seed: seed}), 0) do
      refute is_map_key(r["items"], "fr-finocchi")
      refute Enum.join([r["name"] | r["steps"]], " ") =~ ~r/finocchi/
    end

    # What is at home comes first, and the arrows offer the others.
    home = body(%{"stock" => %{"fr-finocchi" => 400}})
    assert names.(home) == fennel
    recipe = elem(ideas(home, foods), 0)[id]
    opts = %{month: 1, stock: %{}, home: false}
    others = Ideas.alternatives(recipe, recipe["items"], "fr-finocchi", body(), foods, opts)
    assert MapSet.subset?(MapSet.new(~w(fr-broccoli fr-cavolfiore)), MapSet.new(others))

    items = recipe["items"] |> Map.delete("fr-finocchi") |> Map.put("fr-broccoli", 300)
    changed = Ideas.change(recipe, recipe["items"], items, foods)
    assert changed["name"] =~ "broccoli dorati"
    assert Enum.any?(changed["steps"], &(&1 =~ "Taglia i broccoli"))
    refute Enum.join(changed["steps"], " ") =~ ~r/finocch|\{/
  end

  test "with the pantry alone the seasoning is not taken for granted", ctx do
    {ideas, _} = ideas(body(), ctx.foods)
    recipe = ideas["idea-piadina-calda-cotoletta-hummus-cavolo-cappuccio-aceto"]
    assert ["Ti servono anche: aceto di mele, pepe nero." | steps] = recipe["steps"]

    week = %{"meals" => %{}, "modes" => %{}, "seed" => 1}
    body = put_in(body(%{"stock" => recipe["items"]}), ["weeks", @week], week)

    asked = [home: true, minutes: :any, count: 50]
    offers = Kitchen.ideas(body, @week, "0-dinner", ctx.foods, ctx.recipes, @today, asked)

    assert %{meal: meal} = Enum.find(offers, &(&1.recipe["name"] == recipe["name"]))
    shown = Kitchen.recipe(meal, %{meal["id"] => recipe})

    assert ["Se li hai, usa anche: aceto di mele, pepe nero. Altrimenti saltali." | ^steps] =
             shown["steps"]
  end

  test "another brand keeps the dish, another food makes a new one", %{foods: foods} do
    {ideas, _} = ideas(body(), foods)
    recipe = ideas["idea-polenta-lenticchie-funghi-trifolati"]
    polenta = "off-8002330008833"
    opts = %{month: 1, stock: %{}, home: false}

    assert [_, _ | _] =
             others = Ideas.alternatives(recipe, recipe["items"], polenta, body(), foods, opts)

    assert Enum.all?(others, &(Bands.info(foods[&1]).family == "polenta"))
    refute polenta in others
    assert foods[hd(others)]["store"] != "Altro"

    body =
      put_in(body(%{"recipes" => %{recipe["id"] => recipe}}), ["weeks", @week], %{
        "meals" => %{"0-dinner" => %{"id" => recipe["id"], "items" => recipe["items"]}}
      })

    put = fn new ->
      items = recipe["items"] |> Map.delete(polenta) |> Map.put(new, 65)
      body = Dishes.put(body, @today, "dinner", items, foods, body["recipes"])
      {body["recipes"][Kitchen.meals(body, @week)["0-dinner"]["id"]], items}
    end

    {same, items} = put.(hd(others))
    assert same["name"] == recipe["name"]
    assert same["steps"] == recipe["steps"]
    assert same["items"] == items
    refute same["id"] == recipe["id"]
    refute is_map_key(same, "proposed")

    {other, _} = put.("es-154125")
    refute Ideas.idea?(other)

    # Chosen with the pantry alone, its seasoning stays optional with that brand.
    pantry = %{"steps" => ["Se li hai, usa anche: aglio. Altrimenti saltali."]}
    body = put_in(body, ["weeks", @week, "meals", "0-dinner", "pantry"], pantry)

    for {new, kept} <- [{hd(others), true}, {"es-154125", false}] do
      items = recipe["items"] |> Map.delete(polenta) |> Map.put(new, 65)
      body = Dishes.put(body, @today, "dinner", items, foods, body["recipes"])
      meal = Kitchen.meals(body, @week)["0-dinner"]
      assert is_map_key(meal, "pantry") == kept

      if kept do
        assert ["Se li hai, usa anche: " <> _ | steps] = meal["pantry"]["steps"]
        assert steps == tl(body["recipes"][meal["id"]]["steps"])
      end
    end
  end

  test "a week has some ideas, each of them once, and keeps its recipes", ctx do
    body = put_in(body(), ["weeks", @week], %{"meals" => %{}, "modes" => %{}, "seed" => 1})
    settings = Application.fetch_env!(:dispensa, Dispensa.Menu)
    on_exit(fn -> Application.put_env(:dispensa, Dispensa.Menu, settings) end)
    # The search of the app: the short one of the tests depends on chance.
    Application.put_env(:dispensa, Dispensa.Menu, [])

    body = Kitchen.fill_missing(body, @week, ctx.foods, ctx.recipes, @today)

    ideas =
      for {key, meal} <- Kitchen.meals(body, @week),
          recipe = body["recipes"][meal["id"]],
          Ideas.idea?(recipe) do
        assert String.ends_with?(key, ["lunch", "dinner"])
        recipe["template"]
      end

    assert length(ideas) in 2..5
    assert Enum.uniq(ideas) == ideas
  end
end
