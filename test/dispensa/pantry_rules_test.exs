defmodule Dispensa.PantryRulesTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Corpus, DynamicRecipes, Kitchen, Planner, Portions}
  alias Dispensa.DynamicRecipes.{Composer, Ingredients, Pantry, Templates}

  setup_all do
    %{foods: Kitchen.catalog("catalog")}
  end

  defp dishes(foods, stock, family, opts \\ %{}) do
    kitchen = Map.put(Kitchen.initial(), "stock", stock)

    for {_, r} <- DynamicRecipes.candidates(foods, kitchen, true, opts),
        r["template"] == family,
        do: r
  end

  # A cream of another tofu needs an approved recipe: here is one for the test.
  defp creams do
    sources =
      for {form, i} <- Enum.with_index(["tofu affumicato", "tofu alle erbe"]) do
        %{
          "id" => "ext:#{i}",
          "taste" => "savoury",
          "ingredients" => [form, "pasta"],
          "blended" => [form]
        }
      end

    %{corpus: Corpus.build(%{"version" => "test", "sources" => sources})}
  end

  test "a fruit base can bind a crunchy breakfast without yogurt or a drink", %{foods: f} do
    granola = "tg-rigoni-di-asiago-natu-granola-bio-avena-e-semi"
    puree = "kr-purea-di-pere-bio-350-g"
    cashews = "kr-anacardi-premium-sgusciati-1-kg"

    for {stock, present, absent} <- [
          {%{"mela" => 135, "cruesli" => 55}, ~r/Grattugiane.*cereali/, ~r/banana|granella/},
          {%{"lamponi" => 135, granola => 55}, ~r/lamponi.*salsa/, ~r/mela|biscotti/},
          {%{"banana" => 135, "biscotti" => 35, "nocciole" => 16}, ~r/banana.*nocciole.*biscotti/,
           ~r/cereali/},
          {%{puree => 105, granola => 55, cashews => 16}, ~r/purea.*anacardi.*cereali/,
           ~r/Lava|Schiaccia/}
        ] do
      [meal] = dishes(f, stock, "frutta-croccante")
      assert meal["items"] == stock
      assert meal["slots"] == ["breakfast"]
      text = Enum.join(meal["steps"], " ")
      assert text =~ present
      refute text =~ absent
      refute text =~ ~r/soia|yogurt|bevanda/
    end

    assert dishes(f, %{"banana" => 135, "biscotti" => 35}, "frutta-croccante") == []
    assert dishes(f, %{"lamponi" => 135, "cruesli" => 55}, "frutta-croccante") == []
    assert dishes(f, %{"mela" => 94, granola => 55}, "frutta-croccante") == []
  end

  test "porridge can use dates or nuts without assuming a plant drink", %{foods: f} do
    for {food, grams, expected} <- [
          {"es-491185", 35, "datteri"},
          {"mandorle", 20, "mandorle"}
        ] do
      stock = %{"avena" => 65, food => grams}
      [meal] = dishes(f, stock, "porridge")
      assert meal["items"] == stock
      assert meal["name"] =~ expected
      steps = Enum.join(meal["steps"], " ")
      assert steps =~ expected
      assert steps =~ "acqua"
      refute steps =~ ~r/bevanda|banana|arachidi/
    end
  end

  test "tofu sauce needs flavour and the pasta scales with the tofu", %{foods: f} do
    for id <- ~w(ld-tofu-naturale silken) do
      stock = %{"pasta" => 95, id => 150}
      assert dishes(f, stock, "pasta-tofu") == []
      assert dishes(f, Map.put(stock, "nocciole", 15), "pasta-tofu") == []
      [seasoned] = dishes(f, Map.put(stock, "ld-olive-verdi", 25), "pasta-tofu")
      assert Enum.join(seasoned["steps"]) =~ ~r/olive denocciolate.*Frullalo.*rondelle/
      assert seasoned["items"][id] == if(id == "silken", do: 135, else: 120)
    end

    for id <- ~w(tofu-affumicato ld-tofu-basilico) do
      stock = %{"pasta" => 95, id => 90}
      assert dishes(f, stock, "pasta-tofu") == []
      [meal] = dishes(f, stock, "pasta-tofu", creams())
      steps = Enum.join(meal["steps"], " ")
      assert steps =~ "cottura"
      refute steps =~ ~r/pesto|olive|lievito|granella/
      assert Portions.options(meal, f, nil, stock) == [%{"pasta" => 71, id => 90}]
    end
  end

  test "pantry toppings have their own serving, technique and compatible dish", %{foods: f} do
    pesto = "ld-pesto-basilico"
    spread = "kr-crema-spalmabile-alle-melanzane-bio-380-g"
    potato = %{"patate-pronte" => 250, "lenticchie" => 150}
    toast = %{"pane" => 120, "ceci" => 160}

    for {family, base, extra, grams, expected} <- [
          {"pane-legumi", toast, pesto, 25, "pesto"},
          {"pane-legumi", toast, spread, 30, "melanzane"},
          {"insalata-patate", potato, "hummus", 62, "hummus"},
          {"insalata-patate", potato, pesto, 25, "pesto"},
          {"zuppa", %{"es-403043" => 330}, "nocciole", 22, "granella"},
          {"zuppa", %{"es-403043" => 330}, pesto, 20, "spirale"}
        ] do
      assert dishes(f, base, family) == []
      [meal] = dishes(f, Map.put(base, extra, 150), family)
      assert meal["items"] == Map.put(base, extra, grams)
      steps = Enum.join(meal["steps"], " ")
      assert steps =~ expected
      refute steps =~ ~r/olio|crostini|limone|pomodorini|tahina/
    end
  end

  test "keep a two-star flavouring only when a plain sauce would otherwise be incomplete", %{
    foods: f
  } do
    for {id, needs_olives} <- [{"ld-tofu-naturale", true}, {"tofu-affumicato", false}] do
      kitchen =
        Kitchen.initial()
        |> Map.put("stock", %{"pasta" => 95, id => 120, "ld-olive-verdi" => 25})
        |> put_in(["ratings", "ld-olive-verdi"], 2)

      sauces = fn b ->
        for {_, r} <- DynamicRecipes.candidates(f, b, true, creams()),
            r["template"] == "pasta-tofu",
            do: Map.has_key?(r["items"], "ld-olive-verdi")
      end

      assert sauces.(kitchen) == [needs_olives]
      vetoed = put_in(kitchen, ["ratings", "ld-olive-verdi"], 1)
      assert sauces.(vetoed) == if(needs_olives, do: [], else: [false])
    end
  end

  test "steaming can be an intermediate step, not permission to serve a product cold", %{foods: f} do
    potatoes = f["es-755606"]
    assert potatoes["requires_cooking"]
    assert potatoes["label_instructions"] =~ "Cuoci prima"
    assert Ingredients.eligible?(potatoes)
    assert %{role: :oven_potatoes} = info = Dispensa.Bands.info(potatoes)
    assert Enum.join(Dispensa.Plates.recipe([{potatoes, info, 200}])["steps"]) =~ ~r/cuocile/iu
    refute Planner.suggestible_food?("es-755606", Map.delete(potatoes, "cooked_in_recipe"))
  end

  test "cold grain pouches and the three-grain mix use the stated preparation", %{foods: f} do
    for {id, label, total} <- [
          {"tg-riso-gallo-avena-pronta-da-gustare", "avena in chicchi", 5},
          {"tg-riso-gallo-orzo-pronto-da-gustare", "orzo", 5},
          {"es-107138", "riso, farro e orzo", 7}
        ] do
      item = Map.put(Map.fetch!(f, id), "id", "sample")
      foods = Map.put(f, "sample", item)
      stock = %{"sample" => item["pack"], "es-412673" => 150}
      [meal] = dishes(foods, stock, "insalata-cereali")
      assert meal["name"] =~ label
      assert meal["name"] =~ "fave"
      assert meal["total"] == total
      assert String.contains?(Enum.join(meal["steps"]), "Scalda il cereale") == (total == 7)
      assert dishes(foods, Map.put(stock, "banana", 125), "porridge") == []

      for patch <- [%{"brand" => "Sample"}, %{"pack" => 1}, %{"ingredients" => "Orzo secco"}] do
        edited = Map.put(foods, "sample", Map.merge(item, patch))
        assert dishes(edited, stock, "insalata-cereali") == []
      end
    end
  end

  test "a potato salad only uses cooked potatoes, pulses and an available dressing or vegetable",
       %{foods: f} do
    stock = %{"tg-ortonuovo-patate-al-rosmarino" => 250, "edamame" => 130, "tahina" => 20}
    [dish] = dishes(f, stock, "insalata-patate")
    assert dish["name"] =~ "rosmarino"
    assert dish["mode"] == "instant"
    assert Enum.join(dish["steps"]) =~ "tahina"
    refute Enum.join(dish["steps"]) =~ ~r/limone|fagiolini|pomodorini/
    assert dishes(f, Map.delete(stock, "edamame"), "insalata-patate") == []
    assert dishes(f, Map.delete(stock, "tahina"), "insalata-patate") == []

    for id <- ~w(patate es-755606 es-602611) do
      assert dishes(f, %{id => 350, "ceci" => 200, "limone" => 15}, "insalata-patate") == []
    end
  end

  test "an ingredient list can contradict the flavour or form on the front", %{foods: f} do
    for {id, role, ingredients} <- [
          {"soia", :drink, "Acqua, soia, zucchero e cacao"},
          {"latte-avena", :drink, "Avena, acqua, basilico"},
          {"ld-soia", :drink, "Acqua, soia e purea di frutta congelata"},
          {"tg-valsoia-avena-drink", :drink, "Avena, acqua, caffè"},
          {"alpro-cacao", :choc_drink, "Acqua, soia, cacao e peperoncino"},
          {"tg-alpro-soia-fermentata-bianca", :yogurt, "Soia, aglio e spezie"},
          {"mandorle", :nuts, "Mandorle tostate al cioccolato"},
          {"nocciole", :nuts, "Nocciole, sale marino"},
          {"avena", :oats, "Fiocchi di avena, cioccolato al caramello"},
          {"avena", :oats, "Avena. Necessita di cottura"},
          {"ceci", :legume, "Ceci, acqua, sale. Cuocere per almeno 15 minuti"},
          {"ceci", :legume, "Ceci. Il prodotto deve essere cotto prima del consumo"}
        ] do
      item = Map.fetch!(f, id)
      assert Map.has_key?(Ingredients.group(%{id => item}, %{}, true), role), id
      updated = Map.put(item, "ingredients", ingredients)

      for pantry <- [false, true] do
        refute Map.has_key?(Ingredients.group(%{id => updated}, %{}, pantry), role), ingredients
      end
    end
  end

  test "new staples require matching form and flavour even when a user requests them", %{foods: f} do
    for {id, role, changes} <- [
          {"off-8002330124458", :orange_juice, %{"ingredients" => "Arance e carote"}},
          {"off-4056489126737", :orange_juice, %{"name" => "Bibita all'arancia"}},
          {"tg-alpro-barista-avena", :drink, %{"ingredients" => "Avena, cacao e acqua"}},
          {"es-411058", :sauce, %{"ingredients" => "Pomodoro concentrato e sale"}},
          {"es-377160", :ready_sauce, %{"ingredients" => "Pomodoro e sale"}},
          {"sciroppo", :maple, %{"ingredients" => "Acqua e aroma di acero"}},
          {"tg-zaini-emilia-bottoni-di-cioccolato-fondente", :chocolate,
           %{"ingredients" => "Zucchero e nocciole"}},
          {"kr-cacao-in-polvere-fortemente-sgrassato-fairtrade-500-g", :cocoa,
           %{"ingredients" => "Fave di cacao e zucchero"}},
          {"es-729080", :gnocchi, %{"ingredients" => "Patate, frumento, ripieno di spinaci"}},
          {"tg-de-cecco-gnocchi-di-patate-fresche", :gnocchi, %{"name" => "Gnocchi sardi"}},
          {"fave", :roasted_broad_beans, %{"ingredients" => "Fave, acqua e sale"}},
          {"es-403043", :soup, %{"name" => "Preparato secco per zuppa di legumi con cereali"}},
          {"kimchi", :kimchi, %{"ingredients" => "Cavolo cinese, spezie e salsa di pesce"}},
          {"ld-fette-integrali", :rusks, %{"ingredients" => "Frumento, rosmarino e olio"}},
          {"ld-gallette-mais", :cakes, %{"ingredients" => "Mais con peperoncino"}},
          {"es-377131", :ready_sauce, %{"ingredients" => "Basilico e olio"}},
          {"kr-crema-di-mandorle-bianca-500-g", :nut_spread,
           %{"ingredients" => "Mandorle e aglio"}},
          {"kr-crema-spalmabile-alle-melanzane-bio-380-g", :savory_spread,
           %{"ingredients" => "Nocciole e cacao"}},
          {"kr-composta-spalmabile-di-fragole-bio-460-g", :compote,
           %{"ingredients" => "Fragole, peperoncino"}},
          {"kr-farro-soffiato-bio-400-g", :puffed, %{"name" => "Farro perlato secco"}},
          {"ld-bevanda-riso", :drink, %{"ingredients" => "Acqua, riso e cacao"}},
          {"es-412508", :legume, %{"name" => "Borlotti secchi"}},
          {"es-491185", :dates, %{"ingredients" => "Datteri con ripieno di cacao"}},
          {"kr-anacardi-premium-sgusciati-1-kg", :cashews, %{"ingredients" => "Anacardi e sale"}},
          {"kr-noci-pecan-sgusciate-1-kg", :nuts, %{"ingredients" => "Noci pecan e curry"}},
          {"kr-banana-essiccata-a-fettine-bio-1-kg", :dried_fruit,
           %{"ingredients" => "Banana in polvere"}},
          {"tg-ventura-ceci-tostati-salati", :roasted_chickpeas,
           %{"ingredients" => "Ceci secchi"}}
        ] do
      item = Map.put(Map.fetch!(f, id), "id", "sample")
      assert Map.has_key?(Ingredients.group(%{"sample" => item}, %{}, true), role), id

      for patch <- [
            changes,
            %{"source" => nil},
            %{"vegan" => false},
            %{"unit" => "kg"},
            %{"ingredients" => item["ingredients"] <> ", burro di latte"}
          ] do
        edited = %{"sample" => Map.merge(item, patch)}
        refute Map.has_key?(Ingredients.group(edited, %{}, true), role), inspect({id, patch})
      end
    end
  end

  test "beans have separate directions and deadlines for a ready sauce or a tomato base", %{
    foods: f
  } do
    ready = %{"ceci" => 235, "es-377160" => 130}
    [r] = dishes(f, ready, "legumi-sugo")
    assert r["items"] == ready
    assert r["total"] == 15
    assert Enum.join(r["steps"]) =~ "Scalda il sugo pronto"
    refute Enum.join(r["steps"]) =~ ~r/soffritto|passata|pane/
    assert [^r] = dishes(f, Map.put(ready, "soffritto", 40), "legumi-sugo")

    assert [%{"ceci" => 199, "es-377160" => 110}] =
             Portions.options(r, f, nil, Map.put(ready, "es-377160", 110))

    for dry <- ~w(kr-ceci-bio-2-kg kr-fagioli-neri-bio-2-kg edamame-tostati) do
      assert dishes(f, %{dry => 250, "es-377160" => 130}, "legumi-sugo") == []
    end

    plain = %{"lenticchie" => 235, "es-411058" => 175}
    assert dishes(f, plain, "legumi-sugo") == []
    stock = Map.put(plain, "soffritto", 35)
    [r] = dishes(f, stock, "legumi-sugo")
    assert r["total"] == 25
    assert Enum.join(r["steps"]) =~ "passata sul soffritto"
    refute Enum.join(r["steps"]) =~ "sugo pronto"
    b = Map.put(Kitchen.initial(), "stock", stock)
    query = %{key: {1, "dinner"}, mode: "express", skip: [], food: "es-411058", max_total: 20}
    plan = fn q -> Kitchen.stock_meal(b, "2026-12-21", f, %{}, q, ~D[2026-12-22]) end
    assert {:error, :unavailable} = plan.(query)
    assert {:ok, %{items: ^stock}, _} = plan.(%{query | max_total: 30})
  end

  test "a ready dressing works with drained pulses and is kept in proportion", %{foods: f} do
    for {id, amount, title} <- [
          {"ld-pesto-rosso", 30, "pesto rosso"},
          {"kr-crema-spalmabile-alle-melanzane-bio-380-g", 35, "melanzane"}
        ] do
      stock = %{"ceci" => 230, id => amount}
      [meal] = dishes(f, stock, "insalata-pesto")
      assert meal["items"] == stock
      assert meal["name"] =~ title
      assert Enum.join(meal["steps"]) =~ "pronti da mangiare"
      refute Enum.join(meal["steps"]) =~ ~r/olio|pane|pomodorini|scalda|insalata/
      assert [reduced] = Portions.options(meal, f, nil, Map.put(stock, "ceci", 184))
      assert reduced == %{"ceci" => 184, id => round(0.8 * amount)}
      assert dishes(f, %{"piselli" => 230, id => amount}, "insalata-pesto") == []
      assert dishes(f, %{"ceci" => 160, id => amount}, "insalata-pesto") == []
    end
  end

  test "silken tofu and cocoa need syrup for a soft cream without chocolate", %{foods: f} do
    stock = %{"silken" => 200, "sciroppo" => 10, "cacao" => 10, "lamponi" => 100}
    [r] = dishes(f, stock, "crema-cacao")
    assert Enum.join(r["steps"]) =~ ~r/sciroppo d’acero.*frigorifero.*lamponi/
    refute Enum.join(r["steps"]) =~ ~r/cioccolato|fondente|bagnomaria/
    assert [amounts] = Portions.options(r, f, nil, stock)
    assert amounts == %{"silken" => 121, "sciroppo" => 10, "cacao" => 6, "lamponi" => 85}
    refute Map.has_key?(amounts, "fondente")
    assert dishes(f, Map.delete(stock, "sciroppo"), "crema-cacao") == []

    assert dishes(f, Map.put(Map.delete(stock, "silken"), "ld-tofu-naturale", 200), "crema-cacao") ==
             []
  end

  test "cocoa drinks, juice and roasted soy have distinct uses", %{foods: f} do
    breakfast = %{"cruesli" => 60, "alpro-cacao" => 200, "mela" => 140}
    [r] = dishes(f, breakfast, "cereali-bevanda")
    assert Map.keys(r["items"]) == ["alpro-cacao", "cruesli"]
    assert Enum.join(r["steps"]) =~ "bevanda di soia al cacao"
    refute Enum.join(r["steps"]) =~ ~r/mela|frutta/
    assert dishes(f, %{"ld-muesli-rossi" => 100, "alpro-cacao" => 200}, "cereali-bevanda") == []

    dried = "kr-banana-essiccata-a-fettine-bio-1-kg"
    [mix] = dishes(f, %{"edamame-tostati" => 30, dried => 25}, "mix-frutta")
    assert Enum.join(mix["steps"]) =~ ~r/soia già tostata.*frutta essiccata/
    assert dishes(f, %{"edamame" => 130, dried => 25}, "mix-frutta") == []
    [snack] = dishes(f, %{"off-4056489126737" => 180, "mandorle" => 17}, "spuntino-croccante")
    assert Enum.join(snack["steps"]) =~ "il succo di arancia"
    refute Enum.join(snack["steps"]) =~ "spremuta"
  end

  test "gnocchi use a fresh serving, the sauce on hand and proportional quantities", %{foods: f} do
    for product <- ~w(es-729080 tg-de-cecco-gnocchi-di-patate-fresche),
        {id, qty, expected, absent} <- [
          {"passata", 170, ~r/sobbollire/, ~r/pesto|pomodorini/},
          {"pomodorini", 180, ~r/Lava e taglia i pomodorini/, ~r/pesto|passata/},
          {"es-377131", 130, ~r/Scalda il sugo pronto/, ~r/pesto|pomodorini/},
          {"ld-pesto-basilico", 38, ~r/pesto fuori dal fuoco/, ~r/sugo|pomodoro/}
        ] do
      stock = %{product => 200, id => qty}
      [meal] = dishes(f, stock, "gnocchi")
      assert meal["items"] == %{product => 250, id => qty}
      assert [serving] = Portions.options(meal, f, nil, stock)
      assert serving == %{product => 200, id => round(qty * 0.8)}
      assert Enum.join(meal["steps"]) =~ expected
      refute Enum.join(meal["steps"]) =~ absent
      assert dishes(f, %{product => 174, id => qty}, "gnocchi") == []
    end

    dry = "tg-garofalo-gnocchi-sardi-n-36-pasta-secca"
    assert dishes(f, %{dry => 300, "passata" => 170}, "gnocchi") == []
  end

  test "the rice bowl accepts a cold or reheated base but never dry rice or fish sauce",
       %{foods: f} do
    stock = %{"riso-pronto" => 220, "kimchi" => 55, "arachidi" => 16}
    [meal] = dishes(f, stock, "bowl-kimchi")
    assert meal["total"] == 9
    assert hd(meal["steps"]) =~ "Scalda il cereale"
    assert meal["items"] == stock
    refute Enum.join(meal["steps"]) =~ ~r/edamame|carote|limone/
    assert dishes(f, Map.delete(stock, "arachidi"), "bowl-kimchi") == []
    assert dishes(f, Map.put(Map.delete(stock, "riso-pronto"), "riso", 220), "bowl-kimchi") == []

    cold = %{
      "tg-valfrutta-quinoa-bianca-e-rossa-al-vapore" => 220,
      "kimchi" => 55,
      "edamame" => 130
    }

    [bowl] = dishes(f, cold, "bowl-kimchi")
    assert bowl["total"] == 7
    refute Enum.join(bowl["steps"]) =~ ~r/Scalda|arachidi/
    changes = put_in(f, ["kimchi", "ingredients"], "Cavolo e salsa di pesce")
    assert dishes(changes, stock, "bowl-kimchi") == []
  end

  test "roasted pulses can be a crunchy garnish but cannot replace drained pulses", %{foods: f} do
    [soup] = dishes(f, %{"es-403043" => 300, "fave" => 25}, "zuppa")
    assert Enum.join(soup["steps"]) =~ "legumi tostati"
    refute Enum.join(soup["steps"]) =~ "pane"
    assert dishes(f, %{"es-403043" => 300, "fave" => 17}, "zuppa") == []
    assert dishes(f, %{"fave" => 180, "pasta" => 100}, "pasta-legumi") == []
    assert dishes(f, %{"es-412673" => 35, "mandorle" => 20}, "spuntino-croccante") == []
    assert [_] = dishes(f, %{"fave" => 30, "mandorle" => 20}, "spuntino-croccante")
  end

  test "savoury and sweet substitutions have distinct doses and procedures", %{foods: f} do
    almond = "kr-crema-di-mandorle-bianca-500-g"
    eggplant = "kr-crema-spalmabile-alle-melanzane-bio-380-g"
    compote = "kr-composta-spalmabile-di-fragole-bio-460-g"
    cashews = "kr-anacardi-premium-sgusciati-1-kg"
    dried = "kr-banana-essiccata-a-fettine-bio-1-kg"

    for {family, stock, expected, absent} <- [
          {"pane-pomodoro", %{"pane" => 120, "pomodorini" => 170, "olio" => 10}, ~r/olio.*pane/,
           ~r/pesto|olive|foglie/},
          {"pane-pomodoro", %{"pane" => 120, "pomodorini" => 170, "ld-pesto-basilico" => 32},
           ~r/pesto.*pane/, ~r/olio|olive|foglie/},
          {"gallette", %{"ld-fette" => 42, compote => 25}, ~r/fette biscottate.*composta/,
           ~r/gallette|arachidi/},
          {"pane-frutta", %{"ld-fette" => 60, almond => 25}, ~r/mandorle.*fette biscottate/,
           ~r/pane|arachidi/},
          {"tartine", %{"ld-gallette-mais" => 38, eggplant => 32}, ~r/gallette/, ~r/pane|hummus/},
          {"pasta-pomodoro", %{"pasta" => 100, "es-377131" => 130}, ~r/già pronto/,
           ~r/pomodorini|sobbollire/},
          {"mix-frutta", %{cashews => 22, dried => 25}, ~r/anacardi.*essiccata/,
           ~r/Sbuccia|cioccolato/},
          {"datteri-ripieni", %{"es-491185" => 45, almond => 16}, ~r/nocciolo.*mandorle/,
           ~r/cioccolato/},
          {"coppa-croccante",
           %{"ld-bevanda-riso" => 225, "kr-farro-soffiato-bio-400-g" => 35, dried => 24},
           ~r/essiccata.*soffiato/, ~r/arachidi|soia/}
        ] do
      [meal] = dishes(f, stock, family)
      assert meal["items"] == stock
      assert Enum.join(meal["steps"]) =~ expected
      refute Enum.join(meal["steps"]) =~ absent
    end

    assert dishes(f, %{"ld-fette" => 60, eggplant => 40}, "pane-frutta") == []
    assert dishes(f, %{"ld-gallette-mais" => 40, eggplant => 40}, "gallette") == []
    assert dishes(f, %{"ld-gallette-mais" => 40, almond => 25}, "tartine") == []
  end

  test "ready uses and special products require a matching label", %{foods: f} do
    for {id, role, changes} <- [
          {"tofu-rosso", :ready_tofu,
           [%{"brand" => "Sample"}, %{"pack" => 300}, %{"ingredients" => "Soia e olio"}]},
          {"quinoa-piselli", :quinoa_mix,
           [%{"brand" => "Sample"}, %{"ingredients" => "Quinoa, piselli"}]},
          {"es-720154", :microwave_burger, [%{"brand" => "Sample"}, %{"pack" => 250}]},
          {"tg-bonduelle-il-tuo-tocco-edamame-al-naturale", :edamame,
           [%{"brand" => "Sample"}, %{"ingredients" => "Edamame secchi"}]},
          {"ceci", :legume,
           [
             %{"name" => "Ceci e peperoni in lattina"},
             %{"name" => "Ceci in lattina con cioccolato"}
           ]},
          {"riso-pronto", :grain,
           [%{"name" => "Basmati con verdure pronto"}, %{"ingredients" => "Basmati e cacao"}]},
          {"es-231103", :jam, [%{"ingredients" => "Lamponi e peperoncino"}]},
          {"burro", :peanut, [%{"ingredients" => "Arachidi e aglio"}]},
          {"arachidi", :powder, [%{"ingredients" => "Arachidi e vaniglia"}]},
          {"tempeh", :tempeh, [%{"name" => "Tempeh di soia al cacao"}]},
          {"kr-mais-bio-in-scatola-140-g", :corn,
           [%{"name" => "Mais secco"}, %{"name" => "Mais da popcorn"}]}
        ] do
      input = %{id => f[id]}
      assert Map.has_key?(Ingredients.group(input, %{}, true), role), id
      refute Map.has_key?(Ingredients.group(input, input, true), role)

      for patch <-
            changes ++
              [
                %{"unit" => "ml"},
                %{"name" => f[id]["name"] <> " surgelato"},
                %{"ingredients" => f[id]["ingredients"] <> " da consumare previa cottura"},
                %{"requires_cooking" => true},
                %{"vegan" => false},
                %{"ingredients" => f[id]["ingredients"] <> ", latte vaccino"},
                %{"manual_only" => true},
                %{"duplicate_of" => "sample"},
                %{"source" => nil},
                %{"nutrition_checked" => false}
              ] do
        updated = Map.merge(f[id], patch)

        refute Map.has_key?(Ingredients.group(%{id => updated}, %{}, true), role),
               inspect({id, patch})
      end
    end
  end

  test "trusted curated directions do not override a questionable product label", %{foods: f} do
    recipes = Kitchen.catalog("recipes")
    b = Map.put(Kitchen.initial(), "stock", recipes["toscana"]["items"])
    request = {{1, "lunch"}, "express", []}

    for patch <- [
          %{"source" => " "},
          %{"nutrition_checked" => false},
          %{"manual_only" => true},
          %{"ingredients" => ""},
          %{"ingredients" => "Legumi e pollo"},
          %{"ingredients" => "Legumi. Cottura obbligatoria"},
          %{"duplicate_of" => "sample"}
        ] do
      foods = Map.update!(f, "toscana", &Map.merge(&1, patch))

      assert {:error, :unavailable} =
               Kitchen.stock_meal(b, "2026-12-21", foods, recipes, request, ~D[2026-12-22]),
             inspect(patch)
    end
  end

  test "avoid duplicating corn and omit incompatible cocoa toppings from fruit yogurt",
       %{foods: f} do
    base = %{"quinoa-piselli" => 220, "edamame" => 140, "kr-mais-bio-in-scatola-140-g" => 100}
    [dish] = dishes(f, base, "insalata-cereali")
    assert map_size(dish["items"]) == 2
    refute dish["items"]["kr-mais-bio-in-scatola-140-g"]
    refute Enum.join(dish["steps"]) =~ "Sgocciola il mais"
    peas = %{"quinoa-piselli" => 220, "piselli" => 155}
    assert dishes(f, peas, "insalata-cereali") == []

    fruit = %{"tg-alpro-soia-fermentata-al-mango" => 190, "crispies" => 20, "banana" => 100}
    assert dishes(f, fruit, "coppa-frutta") == []
    [bowl] = dishes(f, Map.put(fruit, "mandorle", 20), "coppa-frutta")
    refute bowl["items"]["crispies"]
    refute Enum.join(bowl["steps"]) =~ "crispies"
    assert bowl["items"]["mandorle"]
  end

  test "powder, dry products and ready tofu have specific instructions", %{foods: f} do
    for {family, stock, required, prohibited} <- [
          {"pane-frutta", %{"pane" => 90, "arachidi" => 22}, ~r/polvere.*acqua/u, ~r/banana/},
          {"fiocchi-freddi", %{"avena" => 60, "alpro-cacao" => 250}, ~r/frigorifero/,
           ~r/cuoci/iu},
          {"patate-legumi", %{"patate" => 340, "bocconcini" => 50, "passata" => 180},
           ~r/reidratali/, ~r/sgocciolati/},
          {"pasta-ragu-secco", %{"pasta" => 100, "beamy" => 30, "passata" => 300},
           ~r/preparato secco/, ~r/tofu/i},
          {"insalata-cereali", %{"quinoa" => 200, "tofu-rosso" => 110}, ~r/tofu rosso pronto/,
           ~r/legumi/},
          {"piadina", %{"piadina" => 100, "tofu-rosso" => 120, "insalata" => 50},
           ~r/tofu rosso pronto/, ~r/legumi|hummus/},
          {"burger-contorno", %{"burger-melanzane" => 200, "broccoli" => 240}, ~r/microonde/,
           ~r/olio|legumi/},
          {"frullato", %{"banana" => 110, "soia" => 230}, ~r/Frulla/, ~r/cacao|arachidi/},
          {"curry-pronto", %{"curry" => 215, "riso-pronto" => 225}, ~r/Scalda il cereale/,
           ~r/secco/}
        ] do
      [r] = dishes(f, stock, family)
      text = Enum.join(r["steps"], " ")
      assert text =~ required, family
      refute text =~ prohibited, family
      assert Enum.sort(Map.keys(stock)) == Enum.sort(Map.keys(r["items"]))
    end
  end

  test "frozen products are never served cold or confused with cooked vegetables", %{foods: f} do
    for {id, role} <- [{"spinaci", :frozen_spinach}, {"funghi", :frozen_mushrooms}] do
      item = %{id => f[id]}
      assert Ingredients.group(item, %{}) == %{}
      assert Map.keys(Ingredients.group(item, %{}, true)) == [role]

      for patch <- [
            %{"unit" => "ml"},
            %{"requires_cooking" => true},
            %{"ingredients" => "Verdure miste"},
            %{"manual_only" => true}
          ] do
        assert Ingredients.group(%{id => Map.merge(f[id], patch)}, %{}, true) == %{}
      end

      # Another frozen product keeps a cooked role, never the one of a ready vegetable.
      for patch <- [%{"brand" => "Unknown"}, %{"pack" => 90}] do
        other = Ingredients.group(%{id => Map.merge(f[id], patch)}, %{}, true)
        assert Map.keys(other) == [:frozen_vegetable]
      end

      for {base, qty} <- [{"riso", 85}, {"patate", 310}, {"sedanini", 80}] do
        stock = %{id => 160, base => qty, "olio" => 8}
        [r] = dishes(f, stock, "padellata")
        instructions = Enum.join(r["steps"], " ")
        assert instructions =~ "surgelati"
        assert instructions =~ if(id == "spinaci", do: "spinaci", else: "funghi")
        assert String.contains?(instructions, "pasta") == (base == "sedanini")
        assert String.contains?(instructions, "patate") == (base == "patate")
        assert String.contains?(instructions, "basmati") == (base == "riso")
        refute instructions =~ ~r/tofu|tempeh|lievito|soffritto/i
        assert r["mode"] == "cook"
        assert [serving] = Portions.options(r, f, nil, stock)
        assert Planner.stocked?(serving, stock)
      end
    end

    stock = %{"riso" => 90, "funghi" => 160, "tempeh" => 150}
    assert dishes(f, stock, "padellata") == []
  end

  test "two condiments cannot take the place of a side, even when both are available", %{foods: f} do
    base = %{"tempeh" => 150, "limone" => 15, "olio" => 10}
    assert dishes(f, base, "tempeh-contorno") == []
    assert dishes(f, Map.put(base, "carote", 250), "tempeh-contorno") == []
    [plate] = dishes(f, Map.put(base, "fagiolini", 160), "tempeh-contorno")
    text = Enum.join(plate["steps"])
    assert text =~ "fagiolini"
    refute text =~ ~r/patate|quinoa/
    assert dishes(f, %{"spinaci" => 200, "olio" => 10, "lievito" => 10}, "padellata") == []
    assert dishes(f, %{"pasta" => 90, "limone" => 12, "lievito" => 12}, "pasta-limone") == []
    assert dishes(f, %{"mela" => 120, "alpro-cacao" => 250}, "frullato") == []
    [shake] = dishes(f, %{"mela" => 120, "soia" => 250, "cacao" => 8}, "frullato")
    refute shake["items"]["cacao"]
    refute Enum.join(shake["steps"]) =~ ~r/banana|cacao/
  end

  test "a single wrap weighs 120 g in its verified three-piece pack and 100 g for the generic", %{
    foods: f
  } do
    for {id, weight} <- [{"ld-piadina", 120}, {"piadina", 100}] do
      for pack <- [id, "sample-wrap"] do
        foods = Map.put(f, pack, Map.put(f[id], "id", pack))
        stock = %{"hummus" => 70, pack => weight}
        assert dishes(foods, Map.put(stock, pack, weight - 1), "piadina") == []
        [dish] = dishes(foods, stock, "piadina")
        assert dish["items"][pack] == weight

        for ratio <- [nil, {0.6, 0.05}, {1.6, 0.03}],
            items <- Portions.options(dish, foods, ratio, stock) do
          assert items[pack] == weight
        end
      end
    end
  end

  test "a full burger or marinara stays whole even under a different catalogue id", %{foods: f} do
    for {id, quantity, family, sides} <- [
          {"pizza-marinara", 375, "marinara", %{"insalata" => 35}},
          {"pizza-marinara", 375, "marinara-orto", %{"funghi" => 120, "olio" => 6}},
          {"burger", 110, "panino-burger", %{"pane" => 85, "insalata" => 30}},
          {"es-720154", 200, "burger-contorno", %{"broccoli" => 250}}
        ] do
      product = Map.put(f[id], "id", "sample")
      foods = Map.put(f, "sample", product)
      stock = Map.put(sides, "sample", quantity)
      [meal] = dishes(foods, stock, family)
      assert meal["pizza"] == (id == "pizza-marinara")
      assert meal["whole"] == ["sample"]
      assert Enum.join(meal["steps"]) =~ ~r/completa cottura|cuocili al microonde/
      less = Map.put(stock, "sample", quantity - 1)
      assert dishes(foods, less, family) == []

      for ratio <- [nil, {0.6, 0.05}, {1.6, 0.03}] do
        assert Portions.options(meal, foods, ratio, less) == []
        assert [serving | _] = Portions.options(meal, foods, ratio, stock)
        assert serving["sample"] == quantity
        assert Planner.stocked?(serving, stock)
      end
    end
  end

  test "all full-pantry variants have bounded doses, valid units and coherent times", %{
    foods: foods
  } do
    storage = Map.new(foods, fn {id, _} -> {id, 2000} end)
    b = Map.put(Kitchen.initial(), "stock", storage)
    full = DynamicRecipes.candidates(foods, b, true)
    families = Templates.all() ++ Pantry.extras() ++ Composer.all()
    assert length(families) == length(Enum.uniq_by(families, & &1.id))
    assert MapSet.new(families, & &1.id) == MapSet.new(full, fn {_, r} -> r["template"] end)

    for {_, r} <- full do
      assert Planner.suggestible?(r, foods)
      assert r["minutes"] > 0 and r["minutes"] <= r["total"]
      assert r["mode"] == "cook" or r["minutes"] <= 5
      assert map_size(r["items"]) >= 2
      assert Enum.all?(r["steps"], &(is_binary(&1) and String.length(&1) > 10))
      steps = Enum.join(r["steps"], " ")
      refute steps =~ ~r/\b(aglio|cannella|pepe|rosmarino|origano)\b/u

      if steps =~ ~r/\bsale\b/u do
        assert Enum.any?(Map.keys(r["items"]), &(Dispensa.Bands.info(foods[&1]).role == :salt))
      end

      base = r["items"]

      small =
        Map.new(base, fn {id, amount} ->
          {id, if(id in (r["whole"] || []), do: amount, else: Portions.minimum(id, amount))}
        end)

      for stock <- [storage, small],
          ratio <- [nil, {0.6, 0.03}, {1.65, 0.08}] do
        servings = Portions.options(r, foods, ratio, stock)
        assert servings != []

        for items <- servings do
          assert Planner.stocked?(items, stock)
          assert Map.keys(items) == Map.keys(base)

          for {id, q} <- items do
            assert q >= small[id] and q <= 1.3 * base[id]
            assert foods[id]["unit"] in ["g", "ml"]
          end

          for group <- r["linked"] || [], id <- group do
            # Integer rounding can move each of the two weights by at most half a unit.
            ref = hd(group)

            assert_in_delta items[id] / base[id],
                            items[ref] / base[ref],
                            0.5 / base[id] + 0.5 / base[ref] + 0.000001
          end
        end
      end
    end
  end
end
