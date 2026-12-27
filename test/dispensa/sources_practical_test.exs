defmodule Dispensa.SourcesPracticalTest do
  @moduledoc "Invented pages only."
  use ExUnit.Case, async: true

  alias Dispensa.Sources
  alias Dispensa.Sources.{Practical, Record}

  defp recipe(fields),
    do:
      Map.merge(
        %{
          "name" => "Polpette di prova",
          "recipeIngredient" => ["200 g ceci", "100 g spinaci"],
          "recipeInstructions" => "Impastate e cuocete in padella."
        },
        fields
      )

  defp page(body),
    do: "<html><body><h2>Ingredienti</h2><p>ceci</p>#{body}</body></html>"

  defp facts(fields, body \\ "", savoury? \\ true),
    do: Practical.facts(recipe(fields), page(body), savoury?)

  defp minutes(prep, cook, total),
    do: facts(%{"prepTime" => prep, "cookTime" => cook, "totalTime" => total})["minutes"]

  test "minutes of work and in all, from ISO 8601 durations" do
    assert minutes("PT20M", "PT1H30M", "PT250M") == %{"active" => 20, "total" => 250}
    assert minutes("PT20M", "PT10M", nil) == %{"active" => 20, "total" => 30}
    assert minutes("PT15M", nil, "P1DT2H") == %{"active" => 15, "total" => 1560}
    # A total shorter than a part, or broken by the site, is the sum of the parts.
    assert minutes("PT20M", "PT10M", "PT5M") == %{"active" => 20, "total" => 30}
    assert minutes("PT20M", "PT10M", "PT-499557H5M") == %{"active" => 20, "total" => 30}
    assert minutes("PT-499557H5M", "PT10M", "PT-499557H5M") == nil
    # So long a preparation holds a rise: it is not work.
    assert minutes("PT840M", "PT35M", nil) == %{"total" => 875}
    assert minutes("PT0M", "PT0M", "PT0M") == nil
    assert minutes("PT9999H", nil, nil) == nil
  end

  test "servings are people, never pieces" do
    serves = fn yield, savoury? -> facts(%{"recipeYield" => yield}, "", savoury?)["serves"] end

    assert serves.(["4", "4-6 persone"], true) == 5
    assert serves.("2 porzioni", false) == 2
    assert serves.(["4"], true) == 4
    assert serves.(["4"], false) == nil
    assert serves.(["24"], true) == nil

    for pieces <- ["15 biscotti", "1 teglia", "2 vasetti da 250 g"] do
      assert serves.([String.first(pieces), pieces], true) == nil
    end
  end

  test "a page read from its text gives minutes and servings from its lines" do
    body = """
    <h2>INGREDIENTI x 2 o 3 persone</h2><p>ceci</p>
    <p>Tempo di preparazione: 20 minuti</p><p>Tempo di cottura</p><p>1 ora e 10 minuti</p>
    """

    assert %{"serves" => 3, "minutes" => %{"active" => 20, "total" => 90}} =
             facts(%{"amountLines" => []}, body)

    assert facts(%{"amountLines" => []}, "<p>Per 4 persone</p>")["serves"] == 4
  end

  test "tools that the dish cannot do without" do
    tools = fn method, fields ->
      facts(Map.put(fields, "recipeInstructions", method))["tools"]
    end

    assert tools.("Frullate i ceci. Infornate per 20 minuti.", %{}) == ["frullatore", "forno"]
    assert tools.("Frulliamo tutto.", %{}) == ["frullatore"]

    for none <- [
          "Unite la zucca già cotta in forno.",
          "Aggiungete il pane al forno di ieri e il frullato pronto.",
          "Stendete su carta da forno e friggete.",
          "In alternativa usate la friggitrice ad aria.",
          "Potete frullare gli avanzi per un sugo.",
          "Sciogliete il cioccolato nel microonde o a bagnomaria.",
          "Friggete. Prova anche questa: torta al forno. Infornate."
        ] do
      assert tools.(none, %{}) == nil, none
    end

    assert tools.("Cuocete in forno o in friggitrice ad aria.", %{}) == ["forno"]

    assert tools.("Cuocete in friggitrice ad aria, oppure in forno.", %{
             "name" => "Ceci in friggitrice ad aria"
           }) == ["friggitrice"]

    listed = fn line -> facts(%{"recipeIngredient" => ["ceci", line]})["tools"] end
    assert listed.("Frullatore a immersione") == ["frullatore"]
    assert listed.("Frullatore o tritatutto") == nil
  end

  defp keeps(text, title \\ "Polpette di prova"),
    do: facts(%{"name" => title}, "<h3>Conservazione</h3><p>#{text}</p>")["keeps"]

  test "how long the finished dish keeps, the lower of a range" do
    assert keeps("Si conservano in frigorifero per 3-4 giorni.") == %{"fridge" => 3}

    assert keeps("In frigo un paio di giorni, e potete congelarle.") ==
             %{"fridge" => 2, "freezer" => true}

    assert keeps("A temperatura ambiente 2 giorni, oppure in frigorifero per una settimana.") ==
             %{"fridge" => 7}

    assert keeps("In frigo per 2 giorni o fino a 3 mesi in freezer.") ==
             %{"fridge" => 2, "freezer" => true}

    assert keeps("Potete congelare questi burger.", "Hamburger di prova") == %{"freezer" => true}
  end

  test "a part, an ingredient, a rest or a doubt says nothing" do
    for none <- [
          "Lasciate riposare in frigo per 2 ore.",
          "Lasciate l'impasto in frigorifero a riposare per 2 giorni.",
          "Potete conservare l'impasto in frigorifero per 2 giorni.",
          "La salsa si conserva in frigorifero per 5 giorni.",
          "Le creme si conservano in frigorifero per 2 giorni.",
          "Conservate il tofu avanzato in frigo per 3 giorni.",
          "Si conservano a temperatura ambiente per 3 giorni.",
          "Sconsigliamo di congelarle.",
          "Non si possono congelare.",
          "Potete usare anche gli spinaci surgelati.",
          "Potete congelarle prima della cottura."
        ] do
      assert keeps(none) == nil, none
    end

    assert keeps("La maionese invece si conserva in frigo 5 giorni.", "Carciofi con maionese") ==
             nil

    # One «no» is enough.
    assert keeps("Si possono congelare. Meglio non congelarle.") == nil
  end

  test "comments and other recipes of the page are not read" do
    body = "<h3>Commenti</h3><p>Si conservano in frigorifero 9 giorni.</p>"
    assert facts(%{}, body)["keeps"] == nil
  end

  test "only the facts are cached and listed, none of a page of several recipes" do
    html = page("<p>Le polpette si conservano in frigorifero per 2 giorni.</p>")

    recipe =
      recipe(%{
        "prepTime" => "PT10M",
        "recipeYield" => "4 persone",
        "recipeInstructions" => "Infornate le polpette."
      })

    facts = Record.facts(recipe, "https://demo.test/a", html)

    assert %{
             "minutes" => %{"active" => 10, "total" => 10},
             "serves" => 4,
             "tools" => ["forno"],
             "keeps" => %{"fridge" => 2}
           } = facts

    refute Jason.encode!(facts) =~ "Infornate"
    source = %{"id" => "demo", "site" => "Demo", "language" => "it"}
    assert {:ok, entry} = Sources.entry(facts, source)

    assert Map.take(entry, ~w(minutes serves tools keeps)) ==
             Map.take(facts, ~w(minutes serves tools keeps))

    assert {:ok, entry} = Sources.entry(Map.put(facts, "several", true), source)
    assert Map.take(entry, ~w(minutes serves tools keeps)) == %{}
  end
end
