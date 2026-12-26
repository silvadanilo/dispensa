defmodule Dispensa.SourcesTest do
  @moduledoc "Synthetic sites and recipes only: no test reaches the network."
  use ExUnit.Case, async: true

  alias Dispensa.{Corpus, Kitchen, Sources}
  alias Dispensa.Sources.{Importer, Mapping, Page, Record, Robots}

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
          {"coconut yogurt", :unknown},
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
          {"coconut milk yogurt", :unknown},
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
          {"vegan cream cheese", :unknown},
          {"butternut squash", :unknown},
          {"burro d'arachidi", "crema di arachidi"},
          {"peanut butter", "crema di arachidi"},
          {"crema di nocciole", :unknown},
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

    for tool <- ["Tortiera x cm", "mortaio", "Schiacciapatate", "Riga gnocchi", "stampini"] do
      assert line.(tool) == :ignore
    end

    assert line.("di tahin") == "tahina"
    assert line.("yogurt bianco di soia") == "soia fermentata bianca"
    assert line.("olio di semi di girasole") == "olio"
    assert line.("semi di cardamomo") == :ignore
    assert line.("malto di riso") == "sciroppo di riso"
    assert line.("crema di cacao e nocciole") == :unknown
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
    for line <- ["vegan almond yogurt", "plant-based oat yogurt", "yogurt vegetale di cocco"] do
      assert Mapping.line(line) == :unknown
    end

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

  test "what is cached of a page has no amounts, notes or instructions, and is not fetched again" do
    lines = ["2 1/2 cups silken tofu, at room temperature", "30 g cacao amaro (sifted)"]
    facts = Record.facts(recipe(%{"recipeIngredient" => lines}), "u")

    assert facts["names"] == ["silken tofu", "cacao amaro"]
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
end
