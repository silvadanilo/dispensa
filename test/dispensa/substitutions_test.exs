defmodule Dispensa.SubstitutionsTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Corpus, DynamicRecipes, Kitchen, Substitutions, Swaps}

  @tofu "tofu vellutato"
  @smoked "tofu affumicato"
  # The crema al cacao with its yogurt taken out: cocoa gives it its character.
  @cream %{with: ["cacao amaro"], taste: :sweet, blended: true}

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
    assert length(Corpus.current().sources) == length(ids)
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

    # What the kitchen already saved stays as it was.
    saved = %{"recipes" => %{id => recipe}}
    assert [_ | _] = pantry(stock, saved, %{corpus: Corpus.withdraw(proof, ["ext:0"])})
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
    plain = "off-4056489529743"
    assert Bands.info(foods[plain]).family == "tofu"

    assert Substitutions.in_dish(
             recipe,
             items,
             "tofu-affumicato",
             "tofu-affumicato",
             foods,
             "dinner"
           ) == nil

    assert %{status: :untested} =
             Substitutions.in_dish(recipe, items, "tofu-affumicato", plain, foods, "dinner")

    assert Substitutions.note(recipe, items, "tofu-affumicato", plain, foods, "dinner") ==
             "abbinamento da verificare"

    # A plate of pieces is not a written dish.
    assert Substitutions.note(
             %{"id" => "piatto-x"},
             items,
             "tofu-affumicato",
             plain,
             foods,
             "dinner"
           ) == nil
  end

  # ----------------------------------------------------- swaps of the week

  @today ~D[2026-12-21]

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
    plain = "off-4056489529743"
    # Sold only where this kitchen does not go: what is at home is all there is.
    shops = %{"preferred" => ["Lidl"], "strict" => true}
    foods = Map.update!(foods, plain, &Map.merge(&1, %{"store" => "Esselunga", "stores" => []}))
    recipes = Kitchen.catalog("recipes")

    options = fn grams ->
      %{body: body} = week(%{"stores" => shops, "stock" => %{plain => grams}})

      Swaps.options(%{body: body, foods: foods}, recipes, @today, 2, "tofu-affumicato", 100)
      |> Enum.find(&(&1.id == plain))
    end

    assert %{note: "abbinamento da verificare"} = options.(1000)
    assert options.(150) == nil
  end
end
