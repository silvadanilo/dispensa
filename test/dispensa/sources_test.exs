defmodule Dispensa.SourcesTest do
  @moduledoc "Synthetic sites and recipes only: no test reaches the network."
  use ExUnit.Case, async: true

  alias Dispensa.{Corpus, Kitchen, Sources}
  alias Dispensa.Sources.{Amount, Course, Importer, Mapping, Page, Record, Robots, Vegan}

  @source %{"id" => "demo", "url" => "https://www.demo.test/", "status" => "allowed"}

  defp recipe(fields) do
    Map.merge(
      %{
        "@type" => "Recipe",
        "name" => "Chocolate tofu mousse",
        "recipeIngredient" => ["300 g silken tofu", "2 tbsp cocoa powder", "a pinch of salt"],
        "recipeInstructions" => [%{"@type" => "HowToStep", "text" => "Blend it all."}]
      },
      fields
    )
  end

  defp html(data),
    do: ~s(<html><script type="application/ld+json">#{Jason.encode!(data)}</script></html>)

  # A site as a map of URL to answer, telling the test what was asked and waited.
  defp run(pages, opts \\ []) do
    test = self()

    get = fn url ->
      send(test, {:get, url})

      case Map.get(pages, url) do
        nil -> {:ok, 404, [], ""}
        {status, headers} -> {:ok, status, headers, ""}
        body -> {:ok, 200, [], body}
      end
    end

    sleep = &send(test, {:sleep, &1})
    Importer.run(@source, [get: get, sleep: sleep, date: "2026-12-26"] ++ opts)
  end

  defp seen(kind, acc \\ []) do
    receive do
      {^kind, value} -> seen(kind, [value | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  defp site(robots, urls, pages) do
    locs = Enum.map_join(urls, &"<url><loc>#{&1}</loc></url>")

    Map.merge(
      %{
        "https://www.demo.test/robots.txt" => robots,
        "https://www.demo.test/sitemap_index.xml" =>
          "<sitemapindex><sitemap><loc>https://www.demo.test/post-sitemap.xml</loc></sitemap></sitemapindex>",
        "https://www.demo.test/post-sitemap.xml" => "<urlset>#{locs}</urlset>"
      },
      pages
    )
  end

  test "robots rules: our group, the longest rule, crawl delay and AI crawlers" do
    text = """
    User-agent: *
    Crawl-delay: 7
    Disallow: /private/
    Allow: /private/open/
    Disallow: /*?s=
    Sitemap: https://www.demo.test/map.xml
    """

    robots = Robots.parse(text, "DispensaRecipeBot")
    assert robots.delay == 7.0
    assert robots.sitemaps == ["https://www.demo.test/map.xml"]
    refute robots.ai_closed
    refute Robots.allowed?(robots, "https://www.demo.test/private/a")
    assert Robots.allowed?(robots, "https://www.demo.test/private/open/a")
    refute Robots.allowed?(robots, "https://www.demo.test/x?s=tofu")

    named = "User-agent: *\nDisallow:\n\nUser-agent: DispensaRecipeBot\nDisallow: /"
    refute Robots.allowed?(Robots.parse(named, "DispensaRecipeBot"), "https://www.demo.test/a")

    shut = "User-agent: GPTBot\nUser-agent: CCBot\nDisallow: /"
    assert Robots.parse(shut, "DispensaRecipeBot").ai_closed
  end

  test "the recipe of a page is found in its JSON-LD graph, and only there" do
    assert %{"name" => "Chocolate tofu mousse"} =
             Page.recipe(html(%{"@graph" => [%{"@type" => "WebPage"}, recipe(%{})]}))

    assert Page.recipe("<ul class=\"recipeIngredient\"><li>tofu</li></ul>") == nil
    assert Page.unescape("Mum&#8217;s &amp; Dad&#x27;s") == "Mum’s & Dad's"
  end

  test "lines in two languages become forms, and doubts stay unknown" do
    for {line, form} <- [
          {"1 block (14 oz) extra firm tofu", "tofu"},
          {"200 g di tofu vellutato", "tofu vellutato"},
          {"150 g tofu affumicato", "tofu affumicato"},
          {"1 cup unsweetened soy milk or any plant milk", "bevanda di soia"},
          {"2 cucchiai di sciroppo d'acero", "sciroppo d’acero"},
          {"3 tbsp peanut butter", "crema di arachidi"},
          {"1 tbsp peanut oil", "olio"},
          {"sun-dried tomatoes in oil", "pomodori secchi"},
          {"cacao amaro in polvere", "cacao amaro"},
          {"1 tsp garlic powder", :ignore},
          {"apple cider vinegar", :ignore},
          {"1 tsp almond extract", :ignore},
          {"sale e pepe", :ignore},
          {"15 oz can coconut milk", "latte di cocco"},
          {"1 cup oat flour", "farina di avena"},
          {"vegan butter", "margarina vegetale"},
          {"butter", :unknown},
          {"apple juice", "succo di mela"},
          {"rice syrup", "sciroppo di riso"},
          {"16 oz silken soft tofu", "tofu vellutato"},
          {"firm silken tofu", "tofu vellutato"},
          {"smoked firm tofu", "tofu affumicato"},
          {"firm or silken tofu", "tofu"},
          {"soft tofu", :unknown},
          {"chickpea tofu", :unknown},
          {"1 cup soy yogurt", "soia fermentata bianca"},
          {"1 cup vegan yogurt", "generico:yogurt vegetale"},
          {"coconut yogurt", "yogurt di cocco"},
          {"cacao nibs", :unknown},
          {"1/2 cup peanuts", "frutta secca"},
          {"panna di soia da cucina", "panna vegetale"},
          {"panna da montare", "panna da montare"},
          {"latte vegetale", "generico:bevanda vegetale"},
          {"latte vegetale a scelta", "generico:bevanda vegetale"},
          {"latte vegetale di soia", "bevanda di soia"},
          {"latte vegetale di cocco", :unknown},
          {"1 cup non-dairy milk", "generico:bevanda vegetale"},
          {"plant milk such as soy", "generico:bevanda vegetale"},
          {"almond or soy milk", "bevanda di mandorla"},
          {"vegan condensed milk", :unknown},
          {"vegan chocolate milk", :unknown},
          {"yogurt vegetale", "generico:yogurt vegetale"},
          {"panna vegetale", "generico:panna vegetale"},
          {"vegan sour cream", :unknown},
          {"vegan whipped cream", "panna da montare"},
          {"vegan ice cream", :unknown},
          {"mixed nuts", "generico:frutta secca"},
          {"chopped walnuts", "frutta secca"},
          {"nut butter", "generico:crema di frutta secca"},
          {"legumi a scelta", "generico:legumi"},
          {"leafy greens", "generico:verdura a foglia"},
          {"green onions", :ignore},
          {"all-purpose flour", "farina"},
          {"farina tipo", "farina"},
          {"farina di riso", "farina di riso"},
          {"gluten-free flour mix", :unknown},
          {"flour tortillas", "piadina"},
          {"corn or flour tortillas", "piadina"},
          {"pasta sfoglia", "pasta sfoglia"},
          {"reserved pasta water", :ignore},
          {"recipe chickpea flour tofu", :unknown},
          {"pumpkin spice", :ignore},
          {"pumpkin or sunflower seeds", "semi"},
          {"strawberry jam", "confettura"},
          {"apple cider", :unknown},
          {"unsweetened applesauce", "purea di mela"},
          {"di fiocchi d’avena", "avena"},
          {"Brussels sprouts", "cavolini"},
          {"mezzo porro", "porri"},
          {"pesca noce", "pesca"},
          {"- cans white beans including the liquid brine from one", "fagioli"},
          {"tamarind paste", :unknown},
          {"fette biscottate di farro", :unknown},
          {"tahina o altro burro di frutta secca", "tahina"},
          {"succo di mezzo limone", "limone"},
          {"2 tbsp lime juice", :ignore},
          {"1 tbsp dijon mustard", :ignore}
        ] do
      assert {line, Mapping.line(line)} == {line, form}
    end
  end

  test "foods only a recipe asks for are read by their names" do
    for {line, form} <- [
          {"2 fogli di alga nori", "alga nori"},
          {"8 fogli di pasta fillo", "pasta fillo"},
          {"6 sheets phyllo pastry", "pasta fillo"},
          {"12 sheets rice paper", "carta di riso"},
          {"fogli di carta di riso", "carta di riso"},
          {"300 g topinambur", "topinambur"},
          {"10 fiori di zucca", "fiori di zucca"},
          {"young green jackfruit", "jackfruit"},
          {"agretti o barba di frate", "agretti"},
          {"2 tbsp green curry paste", :ignore}
        ] do
      assert {line, Mapping.line(line)} == {line, form}
    end
  end

  test "a product is the form its name says, where the family is broader" do
    foods = Kitchen.catalog("catalog")

    for {id, form} <- [
          {"off-5708776000945", "sciroppo d’acero"},
          {"off-8003170055179", "soia fermentata bianca"},
          {"off-4056489466581", "soia fermentata bianca"},
          {"off-4335619113480", "carta di riso"},
          {"off-8000005037706", "panna da montare"},
          {"orasi-crema-da-cucina", "panna vegetale"},
          {"tg-valsoia-yosoi-bianco-cremoso", "soia fermentata bianca"}
        ] do
      assert {id, Corpus.form(foods[id])} == {id, form}
    end

    # A date in a cake or filled with something else is not a date to cook with.
    for name <- ["Dolce ai datteri e noci", "Datteri farciti con anacardi"] do
      food = %{"id" => "x", "name" => name, "roles" => [["dried_fruit", "frutta essiccata"]]}
      refute Corpus.form(food) == "datteri"
    end
  end

  test "every form of the mapping is one of a product of the catalogue" do
    forms = MapSet.new(Kitchen.catalog("catalog"), fn {_, food} -> Corpus.form(food) end)
    generics = Corpus.generics()
    assert Enum.reject(Mapping.forms() -- Map.keys(generics), &MapSet.member?(forms, &1)) == []

    # «crema di noci» and the like are kinds the catalogue may hold under another name.
    for {generic, members} <- generics do
      assert Enum.any?(members, &MapSet.member?(forms, &1)), generic
    end
  end

  test "only facts are kept, to be reviewed, and a recipe mostly unknown is dropped" do
    {record, _} =
      Record.build(recipe(%{}), @source, "https://www.demo.test/mousse/", "2026-12-26")

    assert Enum.sort(Map.keys(record)) ==
             Enum.sort(~w(id source url title kind taste forms blended revision date status))

    assert %{
             "kind" => "crema dolce",
             "taste" => "sweet",
             "forms" => ["cacao amaro", "tofu vellutato"],
             "blended" => ["tofu vellutato"],
             "status" => "da rivedere",
             "url" => "https://www.demo.test/mousse/"
           } = record

    unknown = recipe(%{"recipeIngredient" => ["tofu", "rice", "tamarind paste", "yuzu"]})
    assert {nil, %{unknown: 2}} = Record.build(unknown, @source, "u", "2026-12-26")

    savoury = recipe(%{"name" => "Tofu scramble", "recipeIngredient" => ["tofu", "olive oil"]})

    assert {%{"taste" => "savoury", "blended" => []}, _} =
             Record.build(savoury, @source, "u", "d")
  end

  test "one request at a time, two seconds apart or the crawl delay, on its own host" do
    url = "https://www.demo.test/tofu-mousse/"
    away = "https://elsewhere.test/tofu/"
    moved = "https://www.demo.test/tofu-moved/"
    hidden = "https://www.demo.test/private/tofu/"

    pages =
      site("User-agent: *\nDisallow: /private/", [url, away, moved, hidden], %{
        url => html(recipe(%{})),
        moved => {301, [{"location", away}]}
      })

    stats = run(pages)
    assert [%{"url" => ^url}] = stats.records
    asked = seen(:get)
    refute Enum.any?(asked, &(&1 in [away, hidden]))
    waits = seen(:sleep)
    assert length(waits) == length(asked) - 1
    assert Enum.all?(waits, &(&1 >= 2000))

    run(site("User-agent: *\nCrawl-delay: 10", [url], %{url => html(recipe(%{}))}))
    assert Enum.all?(seen(:sleep), &(&1 == 10_000))
  end

  test "a site closed to AI crawlers, or one asking to slow down, is left alone" do
    closed = %{"https://www.demo.test/robots.txt" => "User-agent: ClaudeBot\nDisallow: /"}
    assert %{records: [], errors: ["closed to AI crawlers"]} = run(closed)
    assert seen(:get) == ["https://www.demo.test/robots.txt"]

    urls = for i <- 1..5, do: "https://www.demo.test/tofu-#{i}/"
    pages = site("", urls, Map.new(urls, &{&1, {429, []}}))
    assert %{stopped: true, records: []} = run(pages)
    assert Enum.count(seen(:get), &(&1 in urls)) == 1

    busy = %{"https://www.demo.test/sitemap_index.xml" => {429, []}}
    assert %{records: [], errors: ["asked to slow down" <> _]} = run(busy)
    refute "https://www.demo.test/sitemap.xml" in seen(:get)

    failing = %{"https://www.demo.test/robots.txt" => {500, []}}
    assert %{errors: ["robots.txt: " <> _]} = run(failing)
  end

  test "a plant milk that is not named is not taken for soy" do
    for line <- ["1 cup plant milk", "vegan milk", "non-dairy milk", "latte vegetale"] do
      refute "bevanda di soia" in Mapping.lines([line]).forms
    end
  end

  test "a note in brackets that says which tofu it is stays" do
    forms = &Mapping.lines([&1]).forms

    assert forms.("300 g tofu (silken)") == ["tofu vellutato"]
    assert forms.("300 g tofu (smoked)") == ["tofu affumicato"]
    assert forms.("300 g tofu (not silken)") == ["tofu"]
    assert forms.("300 g tofu (silken or firm)") == ["tofu"]

    facts = Record.facts(recipe(%{"recipeIngredient" => ["300 g tofu (smoked)"]}), "u")
    assert facts["names"] == ["smoked tofu"]
  end

  test "foods of the catalogue are read by their own name, and not by a borrowed one" do
    for {line, form} <- [
          {"2 medium sweet potatoes", "patate dolci"},
          {"300 g di patate americane", "patate dolci"},
          {"russet or sweet potatoes", "patate"},
          {"sweet potato fries", :unknown},
          {"sweet potato noodles", :unknown},
          {"sweet potato starch", :ignore},
          {"1 can full-fat coconut milk", "latte di cocco"},
          {"coconut milk beverage", :unknown},
          {"coconut milk or any plant milk", :unknown},
          {"coconut milk yogurt", "yogurt di cocco"},
          {"1 can coconut cream", "crema di cocco"},
          {"coconut whipped cream", :unknown},
          {"coconut sugar", :ignore},
          {"coconut flour", :unknown},
          {"coconut aminos", :unknown},
          {"unsweetened shredded coconut", "cocco grattugiato"},
          {"sweetened shredded coconut", :unknown},
          {"blanched almond flour", "farina di mandorle"},
          {"almond flour tortillas", :unknown},
          {"brown rice flour", "farina di riso"},
          {"glutinous rice flour", :unknown},
          {"all-purpose or spelt flour", "farina"},
          {"3 stalks celery", "sedano"},
          {"celery salt", :ignore},
          {"celery root", "sedano rapa"},
          {"fresh cherries", "ciliegie"},
          {"cherry or grape tomatoes", "pomodorini"},
          {"dried cherries", :unknown},
          {"mango", "mango"},
          {"watermelon radish", :unknown},
          {"pomegranate molasses", :ignore},
          {"vegan parmesan", "grattugiato vegetale"},
          {"vegan cream cheese", "formaggio spalmabile"},
          {"cream cheese frosting", :unknown},
          {"butternut squash", "zucca"},
          {"burro d'arachidi", "crema di arachidi"},
          {"peanut butter", "crema di arachidi"},
          {"crema di nocciole", "crema di nocciole"},
          {"pineapple juice", :unknown},
          {"buttercream", :unknown},
          {"una tazzina da caffè di olio", "olio"}
        ] do
      assert {line, Mapping.line(line)} == {line, form}
    end
  end

  test "a product proves by its own name what a recipe says of it" do
    foods = Dispensa.Kitchen.catalog("catalog")
    read = foods |> Map.values() |> MapSet.new(&Dispensa.Corpus.form/1)

    for form <-
          ["patate dolci", "latte di cocco", "crema di cocco", "farina di avena"] ++
            ["cocco grattugiato", "farina di mandorle", "vino bianco", "kimchi"],
        do: assert(form in read, form)

    assert Dispensa.Corpus.form(foods["fr-patate-dolci"]) == "patate dolci"
  end

  test "tools are no food, and look-alikes keep their own name" do
    line = &Mapping.line/1

    for tool <-
          ["Tortiera x cm", "mortaio", "Schiacciapatate", "Riga gnocchi", "stampini"] ++
            ["mattarello", "vasetti di vetro", "una ciotola", "centrifuga per insalata"] do
      assert line.(tool) == :ignore
    end

    assert line.("un vasetto di ceci") == "ceci"
    assert line.("conchiglioni") == "pasta"

    assert line.("di tahin") == "tahina"
    assert line.("yogurt bianco di soia") == "soia fermentata bianca"
    assert line.("olio di semi di girasole") == "olio"
    assert line.("semi di cardamomo") == :ignore
    assert line.("malto di riso") == "sciroppo di riso"
    assert line.("crema di cacao e nocciole") == "crema spalmabile al cacao"
  end

  test "a name inside another food's is read for what it is" do
    for {line, form} <- [
          {"patate a pasta gialla", "patate"},
          {"riso semi integrale", "riso"},
          {"panini morbidi al sesamo", "pane"},
          {"carciofini sott’olio", "carciofi"},
          {"pomodorini secchi sott'olio", "pomodori secchi"},
          {"salsa di pomodoro", "sugo"},
          {"proteine isolate di patate", :unknown},
          {"proteine isolate di soia o di pisello", "proteine vegetali"},
          {"acqua di governo dei ceci", :ignore},
          {"olio di conserva dei pomodori secchi", :ignore},
          {"polvere di peperone crusco", :ignore},
          {"vino di riso", :ignore},
          {"pan di spagna al cacao", :unknown},
          {"fiori di zucchine", :unknown},
          {"rotolo di pasta per la pizza", :unknown}
        ] do
      assert {line, Mapping.line(line)} == {line, form}
    end
  end

  test "wine and sweeteners never stop a recipe, white wine stays" do
    for line <- ["vino rosso", "birra fredda", "tè verde", "sciroppo di datteri", "malto di mais"] do
      assert {line, Mapping.line(line)} == {line, :ignore}
    end

    assert Mapping.line("bicchiere di vino bianco o prosecco") == "vino bianco"
    assert Mapping.line("seitan alla birra") == "straccetti"
  end

  test "Italian names of foods the catalogue has" do
    for {line, form} <- [
          {"seitan al naturale", "straccetti"},
          {"salsiccia vegetale", "salsiccia vegetale"},
          {"formaggio spalmabile vegetale", "formaggio spalmabile"},
          {"ricotta di soia", "ricotta vegetale"},
          {"panna da cucina veg", "generico:panna vegetale"},
          {"farina di castagne", "farina di castagne"},
          {"semola rimacinata", "semola"},
          {"farina manitoba tipo + altra per il piano", "farina"},
          {"fregola sarda", "pasta"},
          {"verdure miste di stagione", "verdure miste"},
          {"latte", "generico:bevanda vegetale"}
        ] do
      assert {line, Mapping.line(line)} == {line, form}
    end
  end

  test "an amount is read as a number and a unit, never as text" do
    for {line, measure} <- [
          {"200 g di farina", [200, "g"]},
          {"Ceci 250 g", [250, "g"]},
          {"tofu: 200 g", [200, "g"]},
          {"1.200 g di patate", [1200, "g"]},
          {"1,5 kg di zucca", [1500, "g"]},
          {"30 cl di latte di soia", [300, "ml"]},
          {"un litro di latte di soia", [1000, "ml"]},
          {"farina 00 150 g", [150, "g"]},
          {"farina tipo 1", nil},
          {"cioccolato al 70% 80 g", [80, "g"]},
          {"un cucchiaio abbondante di olio", [1.3, "cucchiaio"]},
          {"un cucchiaio e mezzo di tahina", [1.5, "cucchiaio"]},
          {"1 e 1/2 tazza di riso", [1.5, "tazza"]},
          {"5 o 6 cucchiai d’olio", [5.5, "cucchiaio"]},
          {"2-3 carote", [2.5, "pezzo"]},
          {"1 cipolla grossa", [1.3, "pezzo"]},
          {"mezza zucca", [0.5, "pezzo"]},
          {"½ limone", [0.5, "pezzo"]},
          {"una decina di olive", [10, "pezzo"]},
          {"1 peperone (circa 150 g)", [150, "g"]},
          {"2 panetti di tofu da 180 g", [360, "g"]},
          {"4 pomodori (circa 150 g cad.)", [600, "g"]},
          {"1 barattolo (400 g)", [400, "g"]},
          {"1 vasetto di ceci (240 g) (220 g sgocciolati)", [220, "g cotto"]},
          {"1 lattina di ceci da 400 g (240 g sgocciolati)", [240, "g cotto"]},
          {"2 lattine di ceci da 400 g (240 g sgocciolati)", [480, "g cotto"]},
          {"160 g di zucca cotta (circa 200 g da cruda)", [200, "g crudo"]},
          {"1 lattina di ceci", [1, "lattina"]},
          {"2 cups cooked rice", [2, "tazza cotto"]},
          {"1 tazza di lenticchie (cotte)", [1, "tazza cotto"]},
          {"1 tazza di fagioli cotti (anche quelli secchi, una volta cotti)", [1, "tazza cotto"]},
          {"8 oz tofu", [226.8, "g"]},
          {"sale q.b.", [0, "qb"]},
          {"1 l di olio per friggere", [0, "qb"]},
          {"80 g di pasta a testa", nil},
          {"qualche cucchiaio di latte", nil},
          {"porro o 1 spicchio d'aglio", nil},
          {"tortiera da 24 cm", nil},
          {"una decina di cimette di broccoli", nil}
        ] do
      assert {line, Amount.read(line)} == {line, measure}
    end
  end

  test "grams follow the form, and what cannot be weighed has none" do
    for {line, form, grams} <- [
          {"2 cucchiai di olio", "olio", 20},
          {"1 cucchiaino di lievito", "lievito", 1.67},
          {"2 carote", "carote", 160},
          {"2 pomodori", "pomodorini", 240},
          {"10 pomodorini", "pomodorini", 150},
          {"2 cetriolini sottaceto", "cetrioli", 30},
          {"1 lattina di ceci", "ceci", 240},
          {"1 lattina di pelati", "sugo", 400},
          {"100 g di ceci secchi", "ceci", 230},
          {"100 g di ceci", "ceci", 100},
          {"100 g di lenticchie", "lenticchie", 230},
          {"100 g di lenticchie lessate", "lenticchie", 100},
          {"100 g di piselli (da crudi)", "piselli", 100},
          {"250 g di riso cotto", "riso", 100},
          {"200 g di riso crudo (500 g cotto)", "riso", 200},
          {"200 g di riso (già cotto)", "riso", 80},
          {"350 g di polenta cotta", "polenta", 100},
          {"1 tazza di lenticchie (cotte)", "lenticchie", 170},
          {"2 fette di pane", "pane", 80},
          {"2 pezzi di seitan", "straccetti", nil},
          {"1 cucchiaio di zenzero", "zucca", nil}
        ] do
      name =
        line |> Mapping.unbracket() |> String.replace(~r/\A\d+ (g di )?/, "")

      assert {line, Amount.grams(Amount.read(line), form, name)} == {line, grams}
    end
  end

  test "the list holds the grams of a form only when all its lines are weighed" do
    amounts = fn lines, method ->
      facts =
        Record.facts(
          recipe(%{
            "name" => "Zuppa di ceci",
            "recipeIngredient" => lines,
            "recipeInstructions" => method
          }),
          "https://www.demo.test/zuppa/"
        )

      {:ok, entry} =
        Sources.entry(facts, Map.merge(@source, %{"language" => "it", "site" => "D"}))

      entry["amounts"]
    end

    lines = [
      "200 g di ceci",
      "1 carota",
      "50 g di carote",
      "2 cucchiai di olio",
      "olio q.b.",
      "pasta",
      "q.b. di lievito alimentare",
      "farina di ceci e farina di riso 100 g"
    ]

    assert amounts.(lines, "Cuocete.") == %{"ceci" => 200, "carote" => 130, "olio" => 20}

    assert amounts.(lines, "Lasciate i ceci in ammollo.")["ceci"] == 460
    assert amounts.(["200 g di ceci", "carote"], "") == %{"ceci" => 200}
    assert amounts.(["ceci", "carote"], "") == nil
  end

  test "a cache without measures and a page of several recipes give no amounts" do
    facts = Record.facts(recipe(%{"recipeIngredient" => ["200 g ceci", "1 carota"]}), "u")
    source = Map.merge(@source, %{"language" => "it", "site" => "D"})

    for old <- [Map.delete(facts, "measures"), Map.put(facts, "several", true)] do
      assert {:ok, entry} = Sources.entry(old, source)
      refute Map.has_key?(entry, "amounts")
    end
  end

  test "what is left of an amount is not part of a name" do
    lines = ["o di farina di ceci", "q.b. farina", "qualche oliva nera", "raso di cannella"]
    facts = Record.facts(recipe(%{"recipeIngredient" => lines}), "u")

    assert facts["names"] == ["farina di ceci", "farina", "oliva nera", "cannella"]
  end

  test "drinks left to the cook's choice are all in the recipe" do
    forms = &Mapping.lines([&1]).forms

    for line <- ["1 cup almond or soy milk", "latte di soia o di mandorla"] do
      assert forms.(line) == ["bevanda di soia|bevanda di mandorla"]
    end

    assert forms.("soy milk or water") == ["bevanda di soia"]
    assert Mapping.lines(["almond or soy milk"]).mapped == 1
  end

  test "whole peanuts are dried fruit, their butter and oil are not" do
    assert Mapping.line("arachidi tostate") == "frutta secca"
    assert Mapping.line("1/4 cup peanuts") == "frutta secca"
    assert Mapping.line("peanut butter") == "crema di arachidi"
    assert Mapping.line("olio di arachidi") != "frutta secca"
    assert Mapping.line("peanut oil") != "frutta secca"
  end

  test "a noun shared by two foods is read with the first of them" do
    assert Mapping.line("2 tbsp peanut or almond butter") == "crema di arachidi"
    assert Mapping.line("peanut or cashew butter") == "crema di arachidi"
    assert Mapping.line("almond, peanut, or cashew butter") == "crema di mandorle"
    assert Mapping.line("peanut or sesame oil") != "frutta secca"
    assert Mapping.line("walnut or olive oil") == "olio"
    assert Mapping.line("peanuts or cashews") == "frutta secca"
    assert Mapping.line("vegan buttercream frosting") == :unknown
    assert Mapping.line("vegan butter") == "margarina vegetale"
  end

  test "a flavoured drink is not the plain one, generic or named" do
    for line <- [
          "latte vegetale al cacao",
          "latte vegetale alla vaniglia",
          "bevanda di soia al cioccolato",
          "vanilla plant milk"
        ] do
      assert Mapping.line(line) == :unknown
    end

    assert Mapping.line("latte vegetale a scelta") == "generico:bevanda vegetale"
    assert Mapping.line("latte di soia al naturale") == "bevanda di soia"
  end

  test "another food after «or» names no second drink, a flavoured yogurt is not plain" do
    forms = &Mapping.lines([&1]).forms

    assert forms.("soy milk or almond butter") == ["bevanda di soia"]
    assert forms.("latte di soia o mandorle tritate") == ["bevanda di soia"]
    assert forms.("soy milk or almond milk") == ["bevanda di soia|bevanda di mandorla"]

    for line <- [
          "yogurt vegetale alla fragola",
          "yogurt di soia ai mirtilli",
          "blueberry soy yogurt"
        ] do
      assert Mapping.line(line) == :unknown
    end

    assert Mapping.line("yogurt di soia al naturale") == "soia fermentata bianca"
  end

  test "a yogurt or a drink of another base is not left to the cook" do
    for line <- ["vegan almond yogurt", "plant-based oat yogurt"] do
      assert Mapping.line(line) == :unknown
    end

    assert Mapping.line("yogurt vegetale di cocco") == "yogurt di cocco"
    assert Mapping.line("yogurt vegetale di soia") == "soia fermentata bianca"
    assert Mapping.line("vegan unsweetened yogurt") == "generico:yogurt vegetale"
  end

  test "a choice of drinks proves either one, never one beside the other" do
    corpus =
      Corpus.build(%{
        "version" => "test",
        "sources" => [
          %{
            "id" => "ext:either",
            "revision" => 1,
            "taste" => "sweet",
            "ingredients" => ["banana", "bevanda di soia|bevanda di mandorla"],
            "blended" => []
          }
        ]
      })

    status = fn with, candidate ->
      context = %{with: with, taste: "sweet", blended: false}
      Corpus.check(context, candidate, corpus).status
    end

    assert status.(["banana"], "bevanda di soia") == :confirmed
    assert status.(["banana"], "bevanda di mandorla") == :confirmed
    assert status.(["banana", "bevanda di soia"], "bevanda di mandorla") == :untested
  end

  test "one generic drink is one drink, never two in the same dish" do
    corpus =
      Corpus.build(%{
        "version" => "test",
        "sources" => [
          %{
            "id" => "ext:generic",
            "revision" => 1,
            "taste" => "sweet",
            "ingredients" => ["banana", "generico:bevanda vegetale"],
            "blended" => []
          }
        ]
      })

    status = fn with, candidate ->
      Corpus.check(%{with: with, taste: "sweet", blended: false}, candidate, corpus).status
    end

    assert status.(["banana"], "bevanda di mandorla") == :confirmed
    assert status.(["banana", "bevanda di soia"], "bevanda di mandorla") == :untested
  end

  test "a cream of a named base is not the one the cook picks" do
    for line <- ["panna vegetale di cocco", "panna vegetale a base di avena"] do
      refute Mapping.line(line) == "generico:panna vegetale"
    end

    assert Mapping.line("panna vegetale") == "generico:panna vegetale"
    assert Mapping.line("panna vegetale di soia") == "panna vegetale"
  end

  test "removing a source removes its entries" do
    registry = %{"sources" => [@source, %{"id" => "gone", "status" => "removed"}]}
    records = [%{"source" => "demo"}, %{"source" => "gone"}, %{"source" => "unknown"}]
    assert Sources.records(records, registry) == [%{"source" => "demo"}]
  end

  test "a site the owner included is read, and our own rules still hold" do
    url = "https://www.demo.test/tofu-mousse/"
    hidden = "https://www.demo.test/private/tofu/"
    robots = "User-agent: GPTBot\nDisallow: /\n\nUser-agent: *\nDisallow: /private/"
    pages = site(robots, [url, hidden], %{url => html(recipe(%{}))})
    test = self()

    get = fn asked ->
      send(test, {:get, asked})
      if body = pages[asked], do: {:ok, 200, [], body}, else: {:ok, 404, [], ""}
    end

    source = Map.put(@source, "included_by_owner", "said so")
    stats = Importer.run(source, get: get, sleep: fn _ -> :ok end, date: "d")

    assert [%{"url" => ^url}] = stats.records
    refute hidden in seen(:get)
  end

  test "what is cached of a page has no amount text, notes or instructions, and is not fetched again" do
    lines = ["2 1/2 cups silken tofu, at room temperature", "30 g cacao amaro (sifted)"]
    facts = Record.facts(recipe(%{"recipeIngredient" => lines}), "u")

    assert facts["names"] == ["silken tofu", "cacao amaro"]
    assert facts["measures"] == [[2.5, "tazza"], [30, "g"]]
    assert facts["blends"]
    refute Jason.encode!(facts) =~ "Blend it all"

    url = "https://www.demo.test/tofu-mousse/"
    test = self()
    pages = site("", [url], %{url => html(recipe(%{}))})

    keep = fn url, facts -> send(test, {:kept, {url, facts}}) end
    assert [_] = run(pages, keep: keep).records
    assert [{^url, %{"title" => "Chocolate tofu mousse"} = kept}] = seen(:kept)

    seen(:get)
    assert [_] = run(pages, known: %{url => kept}, keep: keep).records
    refute url in seen(:get)
    assert seen(:kept) == []
  end

  test "only the approved records prove a swap, and only they have a link" do
    records = [
      %{"id" => "ext:demo:a", "source" => "demo", "status" => "da rivedere"},
      %{
        "id" => "ext:demo:b",
        "source" => "demo",
        "status" => "approvata",
        "url" => "https://www.demo.test/b/",
        "title" => "B"
      }
    ]

    registry = %{"sources" => [Map.put(@source, "site", "Demo")]}
    approved = Sources.approved(records)
    assert Enum.map(approved, & &1["id"]) == ["ext:demo:b"]

    assert Sources.links(["ext:demo:a", "ext:demo:b", "recipes:x"], approved, registry) ==
             [%{url: "https://www.demo.test/b/", title: "B", site: "Demo"}]
  end

  test "two sites stay held, and the repository holds only reviewed records" do
    registry = Sources.registry()
    allowed = Map.new(Sources.allowed(registry), &{&1["id"], URI.parse(&1["url"]).host})

    for id <- ~w(veggiesdontbite lovingitvegan), do: refute(Map.has_key?(allowed, id))

    records = Sources.read(Sources.records_path())
    ids = MapSet.new(Corpus.current().sources, & &1.id)

    for record <- records do
      assert %{"status" => "approvata", "reviewer" => "Claude", "reviewed" => "2" <> _} = record
      assert MapSet.member?(ids, record["id"])
      host = allowed[record["source"]]

      assert String.replace_prefix(URI.parse(record["url"]).host, "www.", "") ==
               String.replace_prefix(host, "www.", "")
    end
  end

  # A page without recipe data, as a blog writes it.
  defp blog(title, body, section \\ "Primi Piatti") do
    """
    <html><head><meta property="og:title" content="#{title} - Mrs.Demo">
    <meta property="og:site_name" content="Mrs. Demo - Cucina Vegetale">
    <meta property="article:section" content="#{section}"></head><body>
    <nav><ul><li>Ingredienti</li><li>Ristoranti</li></ul></nav>
    <ul><li><a href="/glossario/">Ingredienti</a></li><li><a href="/x/">Viaggi</a></li></ul>
    #{body}</body></html>
    """
  end

  test "the ingredients written in paragraphs are read, and nothing else of them" do
    page =
      blog("Pasta di prova", """
      <h2><mark>INGREDIENTI </mark>x 2 persone (teglia da 20 cm o un'area che sia molto simile)</h2>
      <p>PER LA SALSA:</p>
      <p>1 piccolo pezzetto di sedano</p>
      <p>Mezzo limone, il succo</p>
      <p><em>200 g di spaghetti &#10062; ❋</em></p>
      <p>🔸 Q.b. lattuga, pomodoro, cetriolo</p>
      <p>Q.b. scorza grattugiata / cocco rapé</p>
      <p>250 g di ceci, già cotti</p>
      <p>Per servire (facoltativo):</p>
      <p>❋ Questi ingredienti possono essere usati anche senza glutine, per una ricetta diversa.</p>
      <h2>PROCEDIMENTO</h2><p>Frulla tutto.</p>
      """)

    recipe = Page.recipe(page)
    assert recipe["name"] == "Pasta di prova"
    assert recipe["recipeCategory"] == "Primi Piatti"
    assert recipe["recipeInstructions"] == "Frulla tutto."
    refute recipe["several"]

    assert Record.facts(recipe, "u")["names"] == [
             "sedano",
             "limone",
             "spaghetti ❎",
             "lattuga",
             "pomodoro",
             "cetriolo",
             "scorza grattugiata",
             "cocco rapé",
             "ceci"
           ]
  end

  test "lines broken in one paragraph, and no method heading" do
    page =
      blog("Ceci di prova", """
      <p><strong>Ingredienti</strong> per due</p>
      <p>ceci cotti 200 grammi<br>salsa di soia, vino, olio<br>cipolla (se ne metti tanta, conta le calorie!)</p>
      <p>Soffriggi la cipolla, aggiungi i ceci e lascia cuocere per dieci minuti.</p>
      <p>pane</p>
      """)

    assert Page.recipe(page)["recipeIngredient"] == [
             "ceci cotti 200 grammi",
             "salsa di soia",
             "vino",
             "olio",
             "cipolla"
           ]
  end

  test "several sections are one dish, a numbered title several recipes" do
    body = """
    <h3>ingredienti</h3><p>rucola</p><p>noci</p>
    <h3>ingredienti</h3><p>basilico</p><p>noci</p>
    <h3>PROCEDIMENTO</h3><p>Frulla.</p>
    """

    assert %{"several" => true, "recipeIngredient" => ["rucola", "noci", "basilico"]} =
             recipe = Page.recipe(blog("3 pesti di prova", body))

    assert Record.facts(recipe, "u")["several"]
    refute Page.recipe(blog("3 ingredienti per un pesto di prova", body))["several"]
  end

  test "news, reviews and pages with one line are no recipe" do
    assert Page.recipe(blog("Una notizia", "<p>Gli ingredienti della settimana sono tanti.</p>")) ==
             nil

    one = "<h2>Ingredienti</h2><p>tofu</p><h2>Procedimento</h2>"
    two = "<h2>Ingredienti</h2><p>tofu</p><p>riso</p><h2>Procedimento</h2>"
    assert Page.recipe(blog("Una riga", one)) == nil
    assert Page.recipe(blog("Un prodotto", two, "Recensioni")) == nil
    assert Page.recipe(blog("Due righe", two))
  end

  test "an animal food is told apart from the plant one" do
    for name <- [
          "2 uova",
          "albume",
          "miele",
          "prosciutto cotto",
          "filetti di tonno",
          "latte vaccino",
          "mozzarella di bufala",
          "parmigiano reggiano",
          "uova senza guscio",
          "latte intero senza lattosio",
          "pollo non surgelato"
        ] do
      assert Vegan.culprit(["ceci", name]) == name
    end

    plant =
      [
        "uova di lino",
        "senza uova",
        "gnocchi senza latte e uova",
        "sostituto dell'uovo",
        "Sostituzione delle uova"
      ] ++
        ["miele vegano", "miele di tarassaco", "miele o sciroppo d’agave", "tonno di ceci"] ++
        [
          "salsiccia vegetale",
          "burro",
          "panna",
          "ricotta",
          "besciamella",
          "pesche",
          "latte di soia"
        ]

    assert Vegan.culprit(plant) == nil
  end

  test "the course is said only when the category is clear" do
    assert Course.of("Primi Piatti") == "primo"
    assert Course.of("Senza glutine Secondi Piatti") == "secondo"
    assert Course.of("Main Dish, Soup") == "zuppa"
    assert Course.of("Antipasti & Aperitivi Contorni & Snack") == nil
    assert Course.of("Ricette") == nil
  end

  test "an Italian recipe little recognised is browsed as partial, a non-vegan one is not" do
    italian = Map.merge(@source, %{"site" => "Demo", "language" => "it"})

    facts = %{
      "url" => "https://www.demo.test/a/",
      "title" => "Ceci e altro",
      "category" => "Primi",
      "names" => ["ceci", "tamarindo", "yuzu"],
      "blends" => false,
      "revision" => "r"
    }

    assert {:ok, %{"partial" => true, "course" => "primo", "forms" => ["ceci"], "more" => 2}} =
             Sources.entry(facts, italian)

    assert Sources.entry(facts, %{italian | "language" => "en"}) == :dropped
    assert Sources.entry(%{facts | "names" => ["yuzu"]}, italian) == :dropped

    whole = %{facts | "names" => ["ceci", "riso"], "category" => ""}
    assert {:ok, entry} = Sources.entry(whole, italian)
    refute Map.has_key?(entry, "partial") or Map.has_key?(entry, "course")

    assert {:ok, %{"partial" => true}} = Sources.entry(Map.put(whole, "several", true), italian)
    assert Sources.entry(%{facts | "names" => ["ceci", "uova"]}, italian) == {:not_vegan, "uova"}
  end

  test "what the site adds to a title goes, a dash of the title stays" do
    for {raw, clean} <- [
          {"Curry con patate dolci - Demo Veg - Cucina Vegetale", "Curry con patate dolci"},
          {"Curry rosso | Demo Veg", "Curry rosso"},
          {"Curry rosso -Demo. Veg", "Curry rosso"},
          {"Zuppa di ceci - Video ricetta", "Zuppa di ceci"},
          {"Zuppa di ceci - VIDEO", "Zuppa di ceci"},
          {"Zuppa di ceci - Ricetta - Veg Blogger", "Zuppa di ceci"},
          {"Zuppa di ceci- Vegblogger - Secondi", "Zuppa di ceci"},
          {"Pane di segale - senza lievito", "Pane di segale - senza lievito"},
          {"Stir-fry di verdure", "Stir-fry di verdure"}
        ] do
      assert Sources.clean_title(raw, "Demo Veg") == clean
    end
  end

  test "a page of many Italian recipes is no recipe" do
    italian = Map.merge(@source, %{"site" => "Demo", "language" => "it"})

    facts = %{
      "url" => "https://www.demo.test/b/",
      "category" => "",
      "names" => ["ceci", "riso"],
      "blends" => false,
      "revision" => "r"
    }

    for title <- [
          "7 ricette di stagione",
          "3 porridge golosi",
          "Zucca: 5 idee facili",
          "Corso di cucina vegetale",
          "Frullati da provare: ricette da provare"
        ] do
      assert Sources.entry(Map.put(facts, "title", title), italian) == :dropped, title
    end

    for title <- [
          "Crackers 3 ingredienti",
          "Ciambella 7 vasetti",
          "Riso pronto in 10 minuti",
          "2 ingredienti: i cracker"
        ] do
      assert {:ok, _} = Sources.entry(Map.put(facts, "title", title), italian), title
    end
  end

  test "a sweet is told by its foods, never by the «dolce» of an ingredient" do
    kind = fn title, names ->
      facts = %{
        "url" => "https://www.demo.test/c/",
        "title" => title,
        "category" => "",
        "names" => names,
        "blends" => false,
        "revision" => "r"
      }

      {record, _} = Record.from(facts, @source, "")
      {record["kind"], record["taste"]}
    end

    assert {"piatto", "savoury"} = kind.("Curry con patate dolci", ["ceci", "patate dolci"])
    assert {"piatto", "savoury"} = kind.("Torta salata", ["farina", "spinaci"])
    assert {"piatto", "sweet"} = kind.("Delizia", ["farina", "zucchero", "mele"])
    assert {"piatto", "savoury"} = kind.("Delizia", ["farina", "zucchero", "ceci"])
  end

  test "a meat that the same line says fake is no animal food" do
    assert Vegan.culprit(["salsiccia o burger di fake meat", "salsicce di soia"]) == nil
    assert Vegan.culprit(["salsiccia"]) == "salsiccia"
    assert Vegan.culprit(["miele"]) == "miele"
  end

  test "a note in brackets that says an animal food is not lost" do
    italian = Map.merge(@source, %{"site" => "Demo", "language" => "it"})

    read = fn milk ->
      lines = ["200 g ceci", "pomodori", "100 ml di " <> milk]

      Record.facts(
        recipe(%{"name" => "Ceci", "recipeIngredient" => lines}),
        "https://www.demo.test/a/"
      )
    end

    assert Sources.entry(read.("latte (vaccino)"), italian) ==
             {:not_vegan, "100 ml di latte vaccino"}

    assert {:ok, _} = Sources.entry(read.("latte (vegetale)"), italian)
    assert {:ok, _} = Sources.entry(read.("latte (per me di soia)"), italian)
  end

  test "an older list is kept for the sites not read this time" do
    new = [%{"id" => "b", "url" => "u2", "site" => "Letto"}]

    old = [
      %{"id" => "a", "url" => "u1", "site" => "Non letto"},
      %{"id" => "c", "url" => "u3", "site" => "Letto"},
      %{"id" => "d", "url" => "u4", "site" => "Rimosso"}
    ]

    assert Sources.merge(new, old, ["Non letto"]) == [hd(old), hd(new)]
  end

  test "a source may say which paths hold its recipes" do
    urls =
      for path <- ~w(ricette/tofu veg/tofu news/tofu ricette),
          do: "https://www.demo.test/#{path}/"

    pages = site("", urls, %{})
    source = Map.put(@source, "paths", ["/ricette/", "/veg/"])

    get = fn url ->
      send(self(), {:get, url})
      if body = pages[url], do: {:ok, 200, [], body}, else: {:ok, 404, [], ""}
    end

    Importer.run(source, get: get, sleep: fn _ -> :ok end, date: "d")
    asked = seen(:get)

    assert Enum.sort(Enum.filter(asked, &(&1 in urls))) ==
             Enum.sort(Enum.take(urls, 2))
  end

  test "a source may give its sitemaps, with the Italian pages as alternates" do
    map = "https://www.demo.test/recipes-sitemap.xml"
    url = "https://www.demo.test/it/tofu/"

    pages = %{
      "https://www.demo.test/robots.txt" => "",
      map => """
      <urlset><url><loc>https://www.demo.test/tofu/</loc>
      <xhtml:link rel="alternate" hreflang="it" href="#{url}" /></url></urlset>
      """,
      url => html(recipe(%{}))
    }

    source = Map.merge(@source, %{"url" => "https://www.demo.test/it/", "sitemaps" => [map]})

    get = fn asked ->
      if body = pages[asked], do: {:ok, 200, [], body}, else: {:ok, 404, [], ""}
    end

    stats = Importer.run(source, get: get, sleep: fn _ -> :ok end, date: "d")
    assert [%{"url" => ^url}] = stats.records
  end

  @tag :tmp_dir
  test "raw pages on disk are read without the network", %{tmp_dir: dir} do
    url = "https://www.demo.test/tofu/"
    File.write!(Path.join(dir, "a.gz"), :zlib.gzip(url <> "\n" <> html(recipe(%{}))))
    File.write!(Path.join(dir, "b.gz"), :zlib.gzip("https://www.demo.test/x/\n<p>niente</p>"))

    assert [{^url, %{"title" => "Chocolate tofu mousse"}}, {"https://www.demo.test/x/", nil}] =
             Importer.saved(dir)
  end
end
