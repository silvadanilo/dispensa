defmodule Dispensa.SubstitutionsTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Corpus, DynamicRecipes, Kitchen, Substitutions, Swaps}

  @tofu "tofu vellutato"
  @smoked "tofu affumicato"
  # The crema al cacao with its yogurt taken out: cocoa gives it its character.
  @cream %{with: ["cacao amaro"], taste: :sweet, blended: true}
  @today ~D[2026-12-21]

  defp corpus(ingredients) do
    Corpus.build(%{
      "version" => "test",
      "sources" =>
        for {{taste, forms, blended}, i} <- Enum.with_index(ingredients) do
          %{
            "id" => "ext:#{i}",
            "revision" => 1,
            "taste" => taste,
            "ingredients" => forms,
            "blended" => blended
          }
        end
    })
  end

  test "smoked tofu seen only in savoury dishes is not swapped, and says why" do
    result = Corpus.check(@cream, @smoked)

    assert result.status == :untested
    assert result.reason == "abbinamento da verificare"
    assert result.containing > 0
    assert result.pertinent == 0
    assert result.confirming == 0
    assert result.sources == []
    assert result.version == Corpus.manifest()["version"]
    assert Enum.all?(Corpus.current().sources, &(&1.taste == "savoury" or not has(&1, @smoked)))
  end

  defp has(source, form), do: Enum.any?(source.variants, &(form in &1))

  test "both tofus in one dish, or the smoked one with a sweetener, prove nothing" do
    corpus =
      corpus([
        {"sweet", [@tofu, @smoked, "cacao amaro"], [@tofu]},
        {"sweet", [@smoked, "sciroppo d’acero"], [@smoked]},
        {"sweet", [@smoked, "lamponi freschi"], [@smoked]},
        {"sweet", ["cacao amaro", "banana"], []}
      ])

    result = Corpus.check(@cream, @smoked, corpus)
    assert result.status == :untested
    assert %{containing: 3, pertinent: 2, confirming: 0} = result
  end

  test "an approved cream with silken tofu and cocoa proves the swap from yogurt" do
    result = Corpus.check(@cream, @tofu)

    assert result.status == :confirmed
    assert result.reason == nil
    assert result.sources == ["recipes:mousse"]
    assert result.confirming == 1

    # Withdrawn, it counts no more.
    assert %{status: :untested, sources: []} =
             Corpus.check(@cream, @tofu, Corpus.current(["recipes:mousse"]))
  end

  test "pairs in different recipes, savoury dishes and another use do not count" do
    corpus =
      corpus([
        {"sweet", [@smoked, "banana"], [@smoked]},
        {"sweet", ["cacao amaro", "banana"], []},
        {"savoury", [@smoked, "cacao amaro"], [@smoked]},
        {"sweet", [@smoked, "cacao amaro"], []}
      ])

    assert Corpus.check(@cream, @smoked, corpus).status == :untested
    # Nothing characterises the dish: nothing can be confirmed.
    assert Corpus.check(%{@cream | with: []}, @smoked, corpus).status == :untested
  end

  test "a documented clash excludes it in that context alone" do
    corpus = corpus([{"sweet", [@smoked, "cacao amaro"], [@smoked]}])

    clash = %{"candidate" => @smoked, "with" => "cacao amaro", "taste" => "sweet"}
    corpus = %{corpus | incompatible: [clash]}

    assert Corpus.check(@cream, @smoked, corpus).status == :excluded
    savoury = %{with: ["patate"], taste: :savoury, blended: false}
    assert Corpus.check(savoury, @smoked).status == :confirmed
  end

  test "a generic name proves each product of its kind, a precise one only itself" do
    corpus = fn forms, blended ->
      Corpus.build(%{
        "version" => "test",
        "sources" => [
          %{
            "id" => "ext:0",
            "revision" => "r",
            "taste" => "sweet",
            "ingredients" => forms,
            "blended" => blended
          }
        ]
      })
    end

    shake = %{with: ["banana"], taste: :sweet, blended: true}
    status = fn form, recipe -> Corpus.check(shake, form, recipe).status end
    generic = "generico:bevanda vegetale"
    any = corpus.(["banana", generic], ["banana", generic])

    for drink <- ["bevanda di soia", "bevanda di avena", "bevanda di riso", "bevanda di mandorla"] do
      assert status.(drink, any) == :confirmed
    end

    for other <- ["bevanda di cocco", "soia fermentata bianca", "tofu vellutato"] do
      assert status.(other, any) == :untested
    end

    soy = corpus.(["banana", "bevanda di soia"], ["banana", "bevanda di soia"])
    assert status.("bevanda di soia", soy) == :confirmed
    assert status.("bevanda di avena", soy) == :untested

    # Beside the candidate too.
    beside = %{with: ["bevanda di riso"], taste: :sweet, blended: true}
    assert Corpus.check(beside, "banana", any).status == :confirmed
  end

  test "two catalogue names of one food are one" do
    corpus =
      Corpus.build(%{
        "version" => "test",
        "sources" => [
          %{
            "id" => "ext:0",
            "revision" => "r",
            "taste" => "sweet",
            "ingredients" => ["banana", "soia fermentata bianca"]
          }
        ]
      })

    context = %{with: ["banana"], taste: :sweet, blended: false}
    assert Corpus.check(context, "yogurt di soia bianco", corpus).status == :confirmed
    assert Corpus.check(context, "yogurt di soia alla vaniglia", corpus).status == :untested
  end

  test "every recipe of the repository is a source, as it was read" do
    ids = Enum.map(Corpus.manifest()["sources"], & &1["id"])
    assert Enum.sort(ids) == Enum.sort(Map.keys(Corpus.recipes()))

    # A recipe that changed waits for somebody to read it again, then its digest
    # in priv/corpus.json is the one below.
    changed =
      for s <- Corpus.manifest()["sources"],
          digest = Corpus.digest(Corpus.recipes()[s["id"]]),
          digest != s["digest"],
          do: {s["id"], digest}

    assert changed == []
    # Beside them, only the recipes of other sites that were approved.
    assert length(Corpus.current().sources) ==
             length(ids) + length(Dispensa.Sources.approved())
  end

  test "a recipe that changed stops counting" do
    manifest = Corpus.manifest()

    sources =
      for s <- manifest["sources"],
          do: if(s["id"] == "recipes:mousse", do: Map.put(s, "digest", "old"), else: s)

    corpus = Corpus.build(%{manifest | "sources" => sources})
    assert Corpus.check(@cream, @tofu, corpus).status == :untested
  end

  # ------------------------------------------------------ the pantry technique

  defp pantry(stock, extra \\ %{}, opts \\ %{}) do
    foods = Kitchen.catalog("catalog")
    body = Map.merge(Kitchen.initial(), Map.merge(%{"stock" => stock}, extra))

    opts =
      Map.merge(%{requested: [{0, "dinner"}], modes: %{{0, "dinner"} => "any"}}, opts)

    for {id, r} <- DynamicRecipes.candidates(foods, body, true, opts),
        r["template"] == "pasta-tofu",
        do: {id, r}
  end

  @stock %{"sedanini" => 500, "olive" => 100, "lievito" => 100, "ld-pesto-rosso" => 100}

  test "smoked tofu at home and preferred does not become the cream of the pasta" do
    stock = Map.merge(@stock, %{"tofu-affumicato" => 400})
    assert pantry(stock, %{"ratings" => %{"tofu-affumicato" => 5}}) == []

    # No global exclusion: it stays good for the dishes that ask for it.
    foods = Kitchen.catalog("catalog")
    all = DynamicRecipes.candidates(foods, Map.put(Kitchen.initial(), "stock", stock), true)
    assert Enum.any?(all, fn {_, r} -> is_map_key(r["items"], "tofu-affumicato") end)
  end

  test "with an approved recipe the same swap comes back, and leaves with it" do
    stock = Map.merge(@stock, %{"tofu-affumicato" => 400})

    proof =
      corpus([{"savoury", [@smoked, "pasta di legumi"], [@smoked]}])

    assert [{id, recipe} | _] = pantry(stock, %{}, %{corpus: proof})
    assert is_map_key(recipe["items"], "tofu-affumicato")
    assert pantry(stock, %{}, %{corpus: Corpus.withdraw(proof, ["ext:0"])}) == []

    # Saved and voted, it is no new proposal without its proof, and stays readable.
    saved = %{"recipes" => %{id => recipe}, "recipe_ratings" => %{id => 5}}
    gone = Corpus.withdraw(proof, ["ext:0"])
    assert pantry(stock, saved, %{corpus: gone}) == []

    body = Map.merge(Kitchen.initial(), Map.put(saved, "stock", stock))
    foods = Kitchen.catalog("catalog")
    all = DynamicRecipes.expand(%{}, foods, body, true, %{corpus: gone})
    assert all[id] == %{recipe | "slots" => []}

    refute Substitutions.still_proven?(recipe, foods, gone)
    assert Substitutions.still_proven?(recipe, foods, proof)
  end

  # The pasta with smoked tofu, saved as when a recipe proved it.
  defp saved_swap do
    proof = corpus([{"savoury", [@smoked, "pasta di legumi"], [@smoked]}])
    stock = Map.merge(@stock, %{"tofu-affumicato" => 400})
    [{id, recipe} | _] = pantry(stock, %{}, %{corpus: proof})
    {id, recipe, stock}
  end

  test "a vote does not bring a saved swap back in a menu, and a kept meal stays" do
    {id, recipe, stock} = saved_swap()
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    recipe = Map.merge(recipe, %{"saved" => "2026-12-01", "mode" => "cook"})

    body =
      Map.merge(Kitchen.initial(), %{
        "stock" => stock,
        "tools" => %{"frullatore" => true},
        "recipes" => %{id => recipe},
        "recipe_ratings" => %{id => 5}
      })

    {:ok, next} = Kitchen.generate(body, "2026-12-21", foods, recipes, :all, @today)
    meals = next["weeks"]["2026-12-21"]["meals"]
    refute Enum.any?(meals, fn {_, meal} -> meal["id"] == id end)
    assert next["recipes"][id] == recipe

    kept = put_in(body["weeks"], %{"2026-12-21" => %{"seed" => 1, "meals" => %{}}})
    kept = put_in(kept, ["weeks", "2026-12-21", "meals", "0-dinner"], %{"id" => id})
    filled = Kitchen.fill_missing(kept, "2026-12-21", foods, recipes, @today)
    assert filled["weeks"]["2026-12-21"]["meals"]["0-dinner"] == %{"id" => id}
  end

  test "a proven swap stays written with the variant, with its sources" do
    {_, recipe, _} = saved_swap()

    assert recipe["proof"] == [
             %{
               "id" => "tofu-affumicato",
               "containing" => 1,
               "pertinent" => 1,
               "confirming" => 1,
               "sources" => ["ext:0"],
               "version" => "test"
             }
           ]
  end

  test "a saved swap proposed again shows the proof of today, on the meal too" do
    {id, recipe, stock} = saved_swap()

    other =
      Corpus.build(%{
        "version" => "later",
        "sources" => [
          %{
            "id" => "ext:b",
            "revision" => 1,
            "taste" => "savoury",
            "ingredients" => [@smoked, "pasta di legumi"],
            "blended" => [@smoked]
          }
        ]
      })

    again = Map.new(pantry(stock, %{"recipes" => %{id => recipe}}, %{corpus: other}))[id]
    assert [%{"sources" => ["ext:b"], "version" => "later"}] = again["proof"]

    meal = Kitchen.planned_meal(again, %{id: id, items: again["items"]}, true)
    assert meal["proof"] == again["proof"]
  end

  test "a swap proven in a dish stays written with the meal" do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    body = put_in(Kitchen.initial()["weeks"], %{"2026-12-21" => %{"meals" => %{}}})
    body = Kitchen.put_meal(body, @today, "snack", %{"id" => "banana-arachidi"}, recipes)
    items = recipes["banana-arachidi"]["items"]
    {qty, items} = Map.pop!(items, "arachidi")
    items = Map.put(items, "mandorle", qty)
    body = Dispensa.Dishes.put(body, @today, "snack", items, foods, recipes)

    meal = body["weeks"]["2026-12-21"]["meals"]["0-snack"]
    assert [%{"id" => "mandorle", "sources" => [_ | _], "version" => version}] = meal["proof"]
    assert version == Corpus.manifest()["version"]
  end

  test "an approved dish says itself whether the swapped food is creamed, and if it is sweet" do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    family = &Bands.info(foods[&1]).family

    # The mousse of the corpus blends its tofu, whatever its technique.
    mousse = recipes["mousse"]
    others = for id <- ~w(cacao fondente lamponi), do: family.(id)
    cream = corpus([{"sweet", [@smoked | others], [@smoked]}])

    assert %{status: :confirmed} =
             Substitutions.in_dish(
               mousse,
               mousse["items"],
               "silken",
               "tofu-affumicato",
               foods,
               "snack",
               cream
             )

    # Bread, hummus and broad beans are savoury, though eaten as a snack.
    snack = recipes["pane-fave"]
    savoury = corpus([{"savoury", [@smoked, family.("pane"), family.("fave")], []}])

    assert %{status: :confirmed} =
             Substitutions.in_dish(
               snack,
               snack["items"],
               "hummus",
               "tofu-affumicato",
               foods,
               "snack",
               savoury
             )

    # So is a technique for a light meal that the corpus never read.
    spread = %{"id" => "auto-crema-legumi-x", "template" => "crema-legumi"}
    savoury = corpus([{"savoury", [@smoked, family.("pane")], [@smoked]}])
    items = %{"ceci" => 125, "pane" => 45}

    assert %{status: :confirmed} =
             Substitutions.in_dish(
               spread,
               items,
               "ceci",
               "tofu-affumicato",
               foods,
               "snack",
               savoury
             )
  end

  test "the tempeh dish without potatoes can still be proven" do
    foods = Kitchen.catalog("catalog")
    plain = "off-4056489529743"
    stock = %{plain => 400, "fagiolini" => 400, "limone" => 100}
    body = Map.put(Kitchen.initial(), "stock", stock)
    proof = corpus([{"savoury", [Bands.info(foods[plain]).family, "fagiolini"], []}])
    opts = %{requested: [{0, "dinner"}], modes: %{{0, "dinner"} => "any"}, corpus: proof}

    assert Enum.any?(DynamicRecipes.candidates(foods, body, true, opts), fn {_, r} ->
             r["template"] == "tempeh-contorno"
           end)
  end

  test "a product nothing classifies is a form of its own" do
    foods = Kitchen.catalog("catalog")
    mine = &%{"id" => &1, "name" => &1, "manual_only" => true, "archive" => true}
    foods = Map.merge(foods, %{"a" => mine.("a"), "b" => mine.("b")})
    assert Bands.info(foods["a"]).family == nil
    recipe = Kitchen.catalog("recipes")["tofu-forno"]
    items = %{"a" => 10, "patate" => 300}

    assert %{status: :untested} =
             Substitutions.in_dish(recipe, items, "a", "b", foods, "dinner", corpus([]))

    # With it in the dish, only a recipe with that very product proves a swap.
    proves = fn forms ->
      proof = corpus([{"savoury", forms, []}])
      items = %{"a" => 10, "tofu-affumicato" => 100}
      plain = "off-4056489529743"

      Substitutions.in_dish(recipe, items, "tofu-affumicato", plain, foods, "dinner", proof).status
    end

    plain = Bands.info(foods["off-4056489529743"]).family
    assert proves.([plain, "id:a"]) == :confirmed
    assert proves.([plain, "id:b"]) == :untested
    assert proves.([plain]) == :untested
  end

  test "a changed dose waits to be read again" do
    idea = Enum.find(Corpus.recipes(), fn {id, _} -> String.starts_with?(id, "ideas:") end)

    for recipe <- [Corpus.recipes()["recipes:mousse"], elem(idea, 1)] do
      changed =
        case recipe["items"] do
          %{} = items -> Map.new(items, fn {food, g} -> {food, g + 1} end)
          [first | rest] -> [Map.update!(first, "g", &(&1 + 1)) | rest]
        end

      assert Corpus.digest(%{recipe | "items" => changed}) != Corpus.digest(recipe)
    end
  end

  test "the doses of the swap stay its own, however much or little the plan asks" do
    stock = Map.merge(@stock, %{"tofu-affumicato" => 2000, "sedanini" => 2000})
    proof = corpus([{"savoury", [@smoked, "pasta di legumi"], [@smoked]}])

    for kcal <- [900, 5000] do
      body = %{"targets" => %{"kcal" => kcal, "protein" => 60}}
      [{_, recipe} | _] = pantry(stock, body, %{corpus: proof})
      assert recipe["items"]["tofu-affumicato"] in 60..200
    end
  end

  test "the written silken cream and a plain tofu need no proof" do
    silken = pantry(Map.merge(@stock, %{"silken" => 400}))
    assert Enum.any?(silken, fn {_, r} -> is_map_key(r["items"], "silken") end)
  end

  # ------------------------------------------------------- whole dishes

  test "the same form is no substitution, another tofu in a dish is one" do
    foods = Kitchen.catalog("catalog")
    recipe = Kitchen.catalog("recipes")["tofu-forno"]
    items = recipe["items"]
    herbs = "off-8022822201863"
    assert Bands.info(foods[herbs]).family == "tofu alle erbe"

    assert Substitutions.in_dish(
             recipe,
             items,
             "tofu-affumicato",
             "tofu-affumicato",
             foods,
             "dinner"
           ) == nil

    assert %{status: :untested} =
             Substitutions.in_dish(recipe, items, "tofu-affumicato", herbs, foods, "dinner")

    assert Substitutions.note(recipe, items, "tofu-affumicato", herbs, foods, "dinner") ==
             "abbinamento da verificare"

    # Approved recipes of this very dish prove the plain one.
    assert %{status: :confirmed, sources: ["ext:" <> _ | _]} =
             Substitutions.in_dish(
               recipe,
               items,
               "tofu-affumicato",
               "off-4056489529743",
               foods,
               "dinner"
             )

    # A plate of pieces is not a written dish.
    assert Substitutions.note(
             %{"id" => "piatto-x"},
             items,
             "tofu-affumicato",
             herbs,
             foods,
             "dinner"
           ) == nil
  end

  # ----------------------------------------------------- swaps of the week

  # Two dinners of smoked tofu from the oven, and a protein target far away.
  defp week(changes) do
    meals = %{"0-dinner" => %{"id" => "tofu-forno"}, "1-dinner" => %{"id" => "tofu-forno"}}

    body =
      Kitchen.initial()
      |> Map.put("weeks", %{"2026-12-21" => %{"meals" => meals}})
      |> put_in(["targets", "protein"], 200)

    %{body: Map.merge(body, changes), foods: Kitchen.catalog("catalog")}
  end

  defp suggestion(kitchen) do
    Swaps.suggestion(kitchen, Kitchen.catalog("recipes"), @today, 2, ["tofu-affumicato"])
  end

  # Every form of the catalogue beside the foods of the dish, or none.
  defp all_proven(foods) do
    dish = Kitchen.catalog("recipes")["tofu-forno"]["items"] |> Map.keys()
    family = &Bands.info(foods[&1]).family
    rest = for id <- dish, id != "tofu-affumicato", do: family.(id)

    forms = foods |> Map.keys() |> Enum.map(family) |> Enum.reject(&is_nil/1) |> Enum.uniq()
    corpus(for form <- forms, do: {"savoury", [form | rest], []})
  end

  test "the swap suggested unasked needs an approved recipe for every form" do
    kitchen = week(%{})
    proven = all_proven(kitchen.foods)

    assert %{new: new} = suggestion(Map.put(kitchen, :corpus, proven))
    assert Bands.info(kitchen.foods[new]).family != "tofu affumicato"

    # With nothing approved the only suggestions left keep the form.
    case suggestion(Map.put(kitchen, :corpus, corpus([]))) do
      nil -> :ok
      %{new: other} -> assert Bands.info(kitchen.foods[other]).family == "tofu affumicato"
    end
  end

  test "a swap costs what it buys for all its meals, and past meals stay" do
    kitchen = week(%{"stock" => %{"tofu-affumicato" => 400}})
    recipes = Kitchen.catalog("recipes")
    plain = "off-4056489529743"

    after_swap =
      Swaps.apply(kitchen.body, kitchen.foods, recipes, @today, 2, "tofu-affumicato", plain)

    basket = Kitchen.basket(after_swap, kitchen.foods, recipes, @today, 2)
    row = Enum.find(basket.rows, &(&1.id == plain))
    dose = after_swap["weeks"]["2026-12-21"]["meals"]["0-dinner"]["items"][plain]
    assert row.need == 2 * dose

    # The evening already eaten is as it was.
    done = put_in(kitchen.body, ["weeks", "2026-12-21", "meals", "0-dinner", "done"], true)
    after_swap = Swaps.apply(done, kitchen.foods, recipes, @today, 2, "tofu-affumicato", plain)

    assert after_swap["weeks"]["2026-12-21"]["meals"]["0-dinner"] ==
             done["weeks"]["2026-12-21"]["meals"]["0-dinner"]
  end

  test "what another meal takes is not there for the swap" do
    foods = Kitchen.catalog("catalog")
    herbs = "off-8022822201863"
    # Sold only where this kitchen does not go: what is at home is all there is.
    shops = %{"preferred" => ["Lidl"], "strict" => true}
    foods = Map.update!(foods, herbs, &Map.merge(&1, %{"store" => "Esselunga", "stores" => []}))
    recipes = Kitchen.catalog("recipes")

    options = fn grams ->
      %{body: body} = week(%{"stores" => shops, "stock" => %{herbs => grams}})

      Swaps.options(%{body: body, foods: foods}, recipes, @today, 2, "tofu-affumicato", 100)
      |> Enum.find(&(&1.id == herbs))
    end

    assert %{note: "abbinamento da verificare"} = options.(1000)
    assert options.(150) == nil
  end
end
