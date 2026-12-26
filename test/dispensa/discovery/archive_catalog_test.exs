defmodule Dispensa.Discovery.ArchiveCatalogTest do
  use ExUnit.Case, async: true

  alias Dispensa.{
    Bands,
    Breakfasts,
    Discovery,
    DynamicRecipes,
    Kitchen,
    Kitchens,
    Offers,
    Plan,
    Plates,
    Portions,
    Stores
  }

  alias Dispensa.Discovery.{ArchiveCatalog, ArchiveChoices, ArchivePhotos, Enrichment, Screen}
  alias DispensaWeb.Display

  @unit_warning "Unità mancante o discordante. Verifica se i valori sono per 100 g o 100 ml."

  @card %{
    "code" => "4006381333931",
    "name" => "Lenticchie rosse",
    "brand" => "Marca di prova",
    "shops" => ["Altro"],
    "ingredients" => "Lenticchie rosse secche",
    "unit" => "g",
    "kcal" => 340,
    "protein" => 25,
    "carbs" => 55,
    "fat" => 2
  }

  defp raw(card) do
    %{
      "code" => card["code"],
      "product_name" => card["name"],
      "brands" => card["brand"],
      "ingredients_text" => card["ingredients"],
      "ingredients_analysis_tags" => ["en:vegan"],
      "unknown_ingredients_n" => 0,
      "ingredients_n" => 1,
      "serving_size" => if(card["unit"], do: "100 #{card["unit"]}"),
      "nutriments" => %{
        "energy-kcal_100g" => card["kcal"],
        "proteins_100g" => card["protein"],
        "carbohydrates_100g" => card["carbs"],
        "fat_100g" => card["fat"]
      }
    }
  end

  defp labelled(card, extra \\ []), do: Map.put(raw(card), "labels_tags", ["en:vegan" | extra])

  test "a vegan declaration can support a partly parsed recipe, never an animal ingredient" do
    card = %{@card | "ingredients" => "Lenticchie rosse, rosmarino"}
    counts = %{"unknown_ingredients_n" => 1, "ingredients_n" => 2}
    assert :ingredients = ArchiveCatalog.select(card, Map.merge(raw(card), counts))
    data = Map.merge(labelled(card), counts)
    assert {:ok, _} = ArchiveCatalog.select(card, data)
    assert :ingredients = ArchiveCatalog.select(card, Map.put(data, "ingredients_n", 1))

    for text <- [
          "Lenticchie, latte",
          "Lenticchie, miele",
          "Lenticchie, E120",
          "Lenticchie, lanolina"
        ] do
      changed = %{card | "ingredients" => text}
      assert :ingredients = ArchiveCatalog.select(changed, Map.merge(labelled(changed), counts))
    end
  end

  test "the photographed yogurt resolves just the original OFF milk and cultures warning" do
    %{"items" => items} =
      "priv/discovery/off-20261222.json.gz" |> File.read!() |> :zlib.gunzip() |> Jason.decode!()

    card = Enum.find(items, &(&1["code"] == "4056489466581"))

    data =
      Map.merge(labelled(card), %{
        "last_modified_t" => 1_774_478_939,
        "quantity" => "500 g",
        "ingredients_analysis_tags" => ~w(en:palm-oil-free en:vegan en:vegetarian),
        "allergens_tags" => ~w(en:milk en:soybeans),
        "ingredients_n" => 13
      })

    data =
      update_in(
        data["nutriments"],
        &Map.merge(&1, %{
          "salt_100g" => 0.17,
          "fiber_100g" => 0.17,
          "saturated-fat_100g" => 0.4,
          "sugars_100g" => 1.8
        })
      )

    assert {:ok, food} = ArchiveCatalog.select(card, data)
    assert Bands.info(food).role == :yogurt
    assert food["ingredients"] =~ "modifizierte Stärke, Stärke"
    assert food["allergens"] =~ "latte"
    refute food["traces"]
    refute food["fiber"]

    for changes <- [
          %{"last_modified_t" => 1},
          %{"ingredients_text_it" => "Latte"},
          %{"allergens_tags" => ~w(en:milk en:eggs en:soybeans)},
          %{"ingredients_analysis_tags" => ~w(en:non-vegan)},
          %{"product_name_it" => "Yogurt con miele"}
        ] do
      assert :review = ArchiveCatalog.select(card, Map.merge(data, changes))
    end

    assert :review = ArchiveCatalog.select(Map.update!(card, "reason", &(&1 <> " Altro.")), data)

    assert :nutrition =
             ArchiveCatalog.select(card, Map.put(data, "data_quality_errors_tags", ["error"]))

    foods = %{food["id"] => food}
    assert Enrichment.due(%{foods: foods, enrichment: %{}}, 100) == []
    assert Enrichment.merge(foods, %{food["barcode"] => Map.put(food, "fiber", 0.17)}) == foods
    chickpeas = Kitchen.catalog("catalog")["off-4056489228561"]
    refute chickpeas["fiber"]
    existing = %{chickpeas["id"] => chickpeas}
    entry = %{chickpeas["barcode"] => Map.put(chickpeas, "fiber", 1.3)}
    assert Enrichment.merge(existing, entry) == existing
  end

  test "source formatting and a secondary serving never change a package's weight" do
    foods = Kitchen.catalog("catalog")
    sauce = foods["off-20300623"]
    assert %{"pack" => 400.0, "unit" => "g", "estimated" => true} = sauce
    assert sauce["nutrition_note"] =~ "non è stata convertita"
    assert Bands.info(sauce).role == :ready_sauce

    assert %{"pack" => 1000.0, "unit" => "ml", "estimated" => false, "kcal" => 53.0} =
             foods["off-4056489633969"]

    assert Bands.info(foods["off-8019730049953"]).role == :pan_bread
    card = %{@card | "name" => "Lenticchie \"rosse\""}

    assert {:ok, _} =
             ArchiveCatalog.select(
               card,
               Map.put(raw(card), "product_name", "Lenticchie&nbsp;&#34;rosse&#34;")
             )

    assert :source =
             ArchiveCatalog.select(
               card,
               Map.put(raw(card), "product_name", "Lenticchie&nbsp;&#34;gialle&#34;")
             )
  end

  test "only an isolated unit warning and a solid form allow an estimated weight" do
    card = Map.merge(@card, %{"unit" => nil, "reason" => @unit_warning})
    assert {:ok, food} = ArchiveCatalog.select(card, raw(card))
    assert %{"estimated" => true, "unit_inferred" => true, "unit" => "g", "pack" => nil} = food

    for key <-
          ~w(quantity product_quantity product_quantity_unit serving_size serving_quantity serving_quantity_unit) do
      assert :review = ArchiveCatalog.select(card, Map.put(raw(card), key, "1"))
    end

    for change <- [%{"reason" => @unit_warning <> " Altro."}, %{"pack" => 500}] do
      assert :review = ArchiveCatalog.select(Map.merge(card, change), raw(card))
    end

    # A full pack and a serving that disagree do not establish a unit.
    source = Map.merge(raw(@card), %{"quantity" => "500 g", "serving_size" => "100 ml"})
    assert :source = ArchiveCatalog.select(@card, source)
    assert :source = ArchiveCatalog.select(@card, Map.put(source, "serving_quantity_unit", "g"))

    assert :source =
             ArchiveCatalog.select(@card, Map.put(source, "serving_size", "100 g / 100 ml"))

    drink = %{card | "name" => "Bevanda di avena", "ingredients" => "Acqua, avena"}
    refute match?({:ok, _}, ArchiveCatalog.select(drink, raw(drink)))
  end

  test "oil energy and fat must agree with the basis, even for an explicit vegan label" do
    oil = %{
      @card
      | "name" => "Olio extravergine d’oliva",
        "ingredients" => "",
        "protein" => 0,
        "carbs" => 0
    }

    for {unit, kcal, fat} <- [{"ml", 824, 91.6}, {"g", 900, 100}] do
      card = %{oil | "unit" => unit, "kcal" => kcal, "fat" => fat}
      assert {:ok, food} = ArchiveCatalog.select(card, labelled(card))
      assert Bands.info(food).role == :oil
      assert food["unit"] == unit
      assert food["estimated"] == false
      unknown = Map.merge(card, %{"unit" => nil, "reason" => @unit_warning})
      assert {:ok, inferred} = ArchiveCatalog.select(unknown, labelled(unknown))
      assert inferred["unit"] == unit
      assert inferred["unit_inferred"] and inferred["estimated"]
      wrong = %{card | "unit" => if(unit == "g", do: "ml", else: "g")}
      assert :form = ArchiveCatalog.select(wrong, labelled(wrong))
      blend = %{card | "name" => "Olio extravergine d’oliva con peperoncino"}
      assert :ingredients = ArchiveCatalog.select(blend, labelled(blend))
    end
  end

  test "grain identity excludes soluble barley, mixtures and contradictory evidence" do
    grain = %{@card | "ingredients" => "", "protein" => 12, "carbs" => 69}

    for name <- ["Farro", "Farro perlato bio", "Orzo perlato", "Orzo in chicchi", "Quinoa bianca"] do
      card = %{grain | "name" => name}
      assert {:ok, food} = ArchiveCatalog.select(card, labelled(card))
      assert Screen.single?(food)
      assert Bands.info(food).role == :dry_grain
      assert food["ingredients"] == ""

      assert :ingredients =
               ArchiveCatalog.select(card, Map.put(labelled(card), "ingredients_n", 2))
    end

    soluble = %{grain | "name" => "Orzo solubile"}
    assert {:ok, drink} = ArchiveCatalog.select(soluble, labelled(soluble))
    assert %{role: :soluble, eligible: true} = Bands.info(drink)

    for name <- ["Farro con verdure", "Orzo", "Riso al curry"] do
      card = %{grain | "name" => name}
      assert :ingredients = ArchiveCatalog.select(card, labelled(card))
    end

    for text <- ["Orzo", "Orzo tostato", "Orzo solubile"] do
      card = %{grain | "name" => "Orzo", "ingredients" => text}
      assert :form = ArchiveCatalog.select(card, raw(card))
    end

    barley = %{grain | "name" => "Orzo decorticato"}
    assert {:ok, barley} = ArchiveCatalog.select(barley, labelled(barley))
    info = Bands.info(barley)
    assert %{family: "cereali", role: :slow_grain} = info
    assert Plates.minutes(barley, info) > 30
    assert "barley" in Plan.containing(%{"barley" => barley}, ["glutine"])
  end

  test "the plant in a seed oil must agree across both fields, including other languages" do
    oil = %{
      @card
      | "name" => "Olio di semi di arachidi",
        "unit" => "ml",
        "protein" => 0,
        "carbs" => 0,
        "fat" => 92,
        "kcal" => 828
    }

    for text <- ["Olio di semi di arachide.", "Olio di arachidi"] do
      card = %{oil | "ingredients" => text}
      assert {:ok, food} = ArchiveCatalog.select(card, raw(card))
      assert Bands.info(food).role == :oil
    end

    for text <- ["Olio di mais", "Huile de graines de tournesol.", "Olio di arachide e soia"] do
      card = %{oil | "ingredients" => text}
      assert :form = ArchiveCatalog.select(card, raw(card))
    end
  end

  test "a short name cannot explain a sweetened cereal or a salty nut mix" do
    rice = Map.merge(@card, %{"name" => "Riso soffiato", "ingredients" => "", "sugars" => 22})

    nuts =
      Map.merge(@card, %{
        "name" => "Anacardi",
        "ingredients" => "",
        "salt" => 1.1,
        "kcal" => 590,
        "protein" => 20,
        "carbs" => 26,
        "fat" => 45
      })

    for {card, key} <- [{rice, "sugars"}, {nuts, "salt"}] do
      source = put_in(labelled(card), ["nutriments", key <> "_100g"], card[key])
      assert :form = ArchiveCatalog.select(card, source)
      plain = Map.delete(card, key)
      assert {:ok, _} = ArchiveCatalog.select(plain, labelled(plain))
    end
  end

  test "a vegan mark on an unfamiliar recipe supports catalogue use only" do
    card = %{@card | "name" => "Fusilli di lenticchie", "ingredients" => ""}
    mark = "en:european-vegetarian-union-vegan"
    assert :ingredients = ArchiveCatalog.select(card, labelled(card))
    assert {:ok, food} = ArchiveCatalog.select(card, labelled(card, [mark]))
    assert %{"ingredients" => "", "vegan_mark" => "V-Label Vegan", "evidence" => "label"} = food
    assert Bands.info(food).family == "pasta di legumi"
    refute Bands.info(Map.delete(food, "vegan_mark")).eligible
    refute Bands.info(Map.put(food, "manual_only", true)).eligible
    assert Plan.containing(%{"a" => food}, []) == MapSet.new()
    assert "a" in Plan.containing(%{"a" => food}, ["sesamo"])

    for name <- ["Fusilli ripieni", "Piatto pronto", "Pasta di lenticchie con sugo"] do
      mix = %{card | "name" => name}

      assert {:ok, %{"manual_only" => true, "ingredients" => ""} = product} =
               ArchiveCatalog.select(mix, labelled(mix, [mark]))

      refute Bands.info(product).eligible
    end

    for change <- [
          %{"allergens_tags" => ["en:eggs"]},
          %{"ingredients_analysis_tags" => []},
          %{"ingredients_text_it" => "Latte"},
          %{"product_name_it" => "Pasta al burro"}
        ] do
      refute match?(
               {:ok, _},
               ArchiveCatalog.select(card, Map.merge(labelled(card, [mark]), change))
             )
    end
  end

  test "an unbranded food can be identified without a pack, store or valid GTIN" do
    card = %{@card | "brand" => nil}
    assert {:ok, %{"store" => "Altro", "pack" => nil}} = ArchiveCatalog.select(card, raw(card))
    assert {:ok, food} = ArchiveCatalog.select(%{card | "shops" => ["MD"]}, raw(card))
    assert food["brand"] == ""
    pack = Map.put(card, "pack", 500)
    source = Map.put(raw(pack), "quantity", "500 g")
    assert {:ok, _} = ArchiveCatalog.select(pack, source)
    assert :source = ArchiveCatalog.select(pack, Map.put(source, "quantity", "250 g"))
    assert :identity = ArchiveCatalog.select(pack, Map.put(source, "brands", "Altra"))
    assert :source = ArchiveCatalog.select(%{pack | "ingredients" => ""}, source)
    page = %{card | "code" => "4006381333932"}
    assert {:ok, unscannable} = ArchiveCatalog.select(page, raw(page))
    assert unscannable["id"] == "off-4006381333932"
    assert unscannable["source"] == "https://it.openfoodfacts.org/product/4006381333932"
    assert is_nil(unscannable["barcode"])
    assert :review = Screen.admit(unscannable)
    assert :identity = ArchiveCatalog.select(page, raw(card))
  end

  test "an unknown package stays unknown and the serving is dry" do
    assert {:ok, food} = ArchiveCatalog.select(@card, raw(@card))
    assert food["pack"] == nil
    assert Bands.info(food).role == :dry_lentils
    assert Enum.all?(Plates.sizes(food, Bands.info(food)), &(&1 in 60..85))
    meals = %{"0-lunch" => %{"items" => %{food["id"] => 75}}}

    assert [%{need: 75, packs: nil, buy: 75}] =
             Kitchen.shopping(meals, %{}, %{food["id"] => food}, %{}, [])
  end

  test "only an explicit net and drained pair can set the usable weight of a tin" do
    card = %{
      @card
      | "name" => "Ceci",
        "ingredients" => "Ceci reidratati, acqua, sale",
        "kcal" => 120,
        "protein" => 7,
        "carbs" => 18
    }

    for quantity <- ["400 g", "3×240g sgocciolato", ""] do
      assert {:ok, food} = ArchiveCatalog.select(card, Map.put(raw(card), "quantity", quantity))
      assert %{"pack" => nil, "weight_basis" => "drained"} = food
      assert Display.serving(food, Bands.info(food), 130) == "130 g sgocciolati"
      meals = %{"0-lunch" => %{"items" => %{food["id"] => 130}}}

      assert [%{need: 130, packs: nil, buy: 130}] =
               Kitchen.shopping(meals, %{}, %{food["id"] => food}, %{}, [])
    end

    assert :drained =
             ArchiveCatalog.select(
               card,
               Map.put(raw(card), "quantity", "400 g, 450 g sgocciolato")
             )

    for text <- ["Mela, cavolo, acqua", "Ceci secchi", "Ceci surgelati, acqua"] do
      other = %{card | "ingredients" => text}
      assert :drained = ArchiveCatalog.select(other, raw(other))
    end

    for quantity <- ["400 g, 240 g sgocciolato", "400g (sgocciolato 240g)"] do
      assert {:ok, food} = ArchiveCatalog.select(card, Map.put(raw(card), "quantity", quantity))
      assert %{"net_g" => 400, "pack" => 240, "drained_g" => 240} = food
      assert Bands.info(food).role == :legume
      meals = %{"0-lunch" => %{"items" => %{food["id"] => 241}}}
      assert [%{packs: 2}] = Kitchen.shopping(meals, %{}, %{food["id"] => food}, %{}, [])
    end
  end

  test "a precise staple can stand alone without a vegan badge, but contradictory evidence still wins" do
    card = %{@card | "name" => "Farina di ceci", "ingredients" => ""}
    assert {:ok, %{"evidence" => "single"}} = ArchiveCatalog.select(card, raw(card))
    source = Map.put(raw(card), "labels_tags", ["en:vegan"])
    assert {:ok, food} = ArchiveCatalog.select(card, source)
    assert Screen.single?(food)
    assert food["ingredients"] == ""
    assert Bands.info(food).eligible
    refute Bands.info(Map.put(food, "manual_only", true)).eligible
    refute Bands.info(Map.put(food, "evidence", "label")).eligible
    mix = Map.put(card, "name", "Farina di ceci con preparato")

    assert :ingredients =
             ArchiveCatalog.select(mix, Map.put(raw(mix), "labels_tags", ["en:vegan"]))

    assert :ingredients =
             ArchiveCatalog.select(card, Map.put(source, "allergens_tags", ["en:milk"]))

    assert :ingredients = ArchiveCatalog.select(card, Map.put(source, "unknown_ingredients_n", 1))
  end

  test "a vegan tag never overrides a flag, inconsistent source, ambiguous recipe or bad values" do
    for change <- [
          %{"manual_only" => true},
          %{"reason" => "Verificare"},
          %{"vegan" => false},
          %{"code" => "invalid-code"},
          %{"brand" => ""},
          %{"protein" => nil},
          %{"unit" => nil},
          %{"kcal" => 200},
          %{"saturated" => 3},
          %{"sugars" => 80},
          %{"salt" => 31.47},
          %{"requires_cooking" => true},
          %{"ingredients" => "Può contenere tracce di lenticchie"},
          %{"ingredients" => "Gluten"},
          %{"ingredients" => "Riso integrale"},
          %{"ingredients" => "Lenticchie reidratate, acqua"},
          %{"ingredients" => "Lenticchie rosse, latte"},
          %{"ingredients" => "Lenticchie, aromi"},
          %{"ingredients" => "Lenticchie secche, da cuocere prima del consumo"},
          %{"ingredients" => "Lenticchie, E472b"},
          %{"ingredients" => "Lenticchie, E471"}
        ] do
      card = Map.merge(@card, change)
      refute match?({:ok, _}, ArchiveCatalog.select(card, raw(card))), inspect(change)
    end

    for change <- [
          %{"code" => "12345670"},
          %{"unknown_ingredients_n" => 1},
          %{"ingredients_analysis_tags" => ["en:vegan", "en:maybe-vegan"]},
          %{"labels_tags" => ["en:non-vegan"]},
          %{"product_name_it" => "Lenticchie con carne"},
          %{"ingredients_text_it" => "Lenticchie e burro"},
          %{"quantity" => "500 ml"},
          %{"quantity" => %{}},
          %{"brands" => "Un'altra marca"},
          %{"ingredients_text" => "Lenticchie e carote"},
          %{"data_quality_errors_tags" => ["error"]}
        ] do
      refute match?({:ok, _}, ArchiveCatalog.select(@card, Map.merge(raw(@card), change))),
             inspect(change)
    end
  end

  test "store evidence, duplicate identities and a personal card are kept separate" do
    code = @card["code"]
    links = %{"MD" => %{"store" => [code]}, "Coop" => %{"store" => [], "brand" => [code]}}
    reviews = %{code => raw(@card)}
    assert {[food], %{accepted: 1}} = ArchiveCatalog.build([@card], links, reviews, %{})
    assert Stores.outlets(food) == ["MD"]
    foods = %{food["id"] => food}
    assert {[], %{existing: 1}} = ArchiveCatalog.build([@card], links, reviews, foods)
    other = Map.put(@card, "code", "12345670")

    assert {[twin], %{accepted: 1}} =
             ArchiveCatalog.build([other], %{}, %{"12345670" => raw(other)}, foods)

    assert twin["id"] != food["id"]
    assert Screen.known?(Screen.known(foods), twin)

    personal = Kitchens.food("my-card", %{"barcode" => code})
    local = Discovery.for_kitchen(foods, %{"foods" => %{"my-card" => personal}})
    assert local["my-card"] == personal
    refute Bands.info(local[food["id"]]).eligible
    assert Bands.info(food).eligible
  end

  # Only these fields differ from the compact source. Their expected values
  # come from the labels and are tested independently of the importer.
  @photo_changes %{
    "4056289451893" => ~w(unit saturated),
    "4335619023314" => ~w(allergens traces),
    "4056489466581" => ~w(ingredients fiber),
    "8030582509570" => ~w(allergens traces),
    "8003440136744" => ~w(ingredients allergens traces),
    "8002330113087" => ~w(kcal protein fat carbs sugars saturated fiber),
    "8002330175672" => ~w(unit pack kcal protein fat carbs sugars saturated salt fiber),
    "8056450920131" => ~w(protein),
    "20968588" => ~w(unit pack kcal salt ingredients allergens traces),
    "13508654" => ~w(unit pack ingredients allergens),
    "4056489545798" => ~w(unit pack),
    "4056489228561" => ~w(kcal protein fat carbs salt sugars saturated fiber traces),
    "4335619145306" => ~w(brand pack traces)
  }

  test "a recovered card only fills what the compact one lacked, or says what it left out" do
    %{"items" => cards} =
      "priv/discovery/off-20261222.json.gz" |> File.read!() |> :zlib.gunzip() |> Jason.decode!()

    by_code = Map.new(cards, &{&1["code"], &1})

    for food <- Jason.decode!(File.read!("priv/products/off_auto.json")),
        "off-" <> code = food["id"],
        card = by_code[code],
        not owner_choice?(card),
        second_reading?(food, card) do
      if table = photo_table(food) do
        for key <- ~w(kcal protein fat carbs salt sugars saturated fiber),
            do: assert(food[key] == nil or abs(food[key] - table["values"][key]) <= 0.01, code)

        assert food["unit"] == table["unit"]
        assert food["nutrition_note"] =~ "letti sulla foto"
      else
        for key <- ~w(kcal protein fat carbs),
            do: assert(card[key] == nil or abs(food[key] - card[key]) <= 0.05, code)

        for key <- ~w(salt sugars saturated fiber),
            card[key] != nil and food[key] != nil,
            do: assert(abs(food[key] - card[key]) <= 0.05, code)

        if food["unit"] != card["unit"] do
          assert food["estimated"] or
                   (food["previous_unit"] == card["unit"] and
                      is_binary(food["unit_source"]) and is_binary(food["nutrition_note"])),
                 code
        end
      end

      if food["estimated"], do: assert(food["unit_inferred"] || food["nutrition_note"], code)
      if food["ingredients"] == "", do: assert(food["evidence"] != "ingredients", code)
    end
  end

  defp photo_table(%{"id" => "off-" <> code, "nutrition_note" => note}) do
    if note =~ "letti sulla foto", do: ArchivePhotos.tables()[code]
  end

  defp photo_table(_), do: nil

  # `ArchiveChoicesTest` checks these, whose values may come from a table.
  defp owner_choice?(card), do: Map.has_key?(ArchiveChoices.choices(), card["code"])

  # Only the second reading can pass over a stored warning or a missing value.
  defp second_reading?(food, card) do
    not Map.has_key?(@photo_changes, card["code"]) and
      (owner_choice?(card) or food["unit"] != card["unit"] or card["reason"] != nil or
         Enum.any?(
           ~w(kcal protein fat carbs salt sugars saturated fiber),
           &(card[&1] != food[&1])
         ) or
         (food["ingredients"] || "") != (card["ingredients"] || "") or card["name"] == nil or
         food["name"] == ArchivePhotos.claims()[card["code"]]["name"])
  end

  test "exported products preserve identity, values and warnings; only menu products have roles" do
    %{"items" => cards} =
      "priv/discovery/off-20261222.json.gz" |> File.read!() |> :zlib.gunzip() |> Jason.decode!()

    by_code = Map.new(cards, &{&1["code"], &1})
    rows = Jason.decode!(File.read!("priv/products/off_auto.json"))
    assert rows != []

    for food <- rows,
        not second_reading?(food, Map.fetch!(by_code, String.trim_leading(food["id"], "off-"))) do
      "off-" <> code = food["id"]
      card = Map.fetch!(by_code, code)
      assert food["barcode"] == Dispensa.Barcode.normalize(code)
      assert food["source"] == "https://it.openfoodfacts.org/product/" <> code
      changed = Map.get(@photo_changes, code, [])
      if changed != [], do: assert(food["nutrition_note"] =~ "24/12/2026")

      cond do
        "unit" in changed ->
          assert card["reason"] == @unit_warning
          assert food["unit"] == if(code == "8002330175672", do: "ml", else: "g")
          refute food["estimated"]
          refute food["unit_inferred"]

        food["unit_inferred"] ->
          assert card["reason"] == @unit_warning
          assert is_nil(card["unit"]) and is_nil(card["pack"])
          assert food["estimated"] == true
          assert food["unit"] == "g" or Bands.info(food).role == :oil

        true ->
          if card["reason"], do: assert(code in ~w(4056489466581 8030582509570))
          assert food["unit"] == card["unit"]
      end

      for key <-
            ~w(kcal protein fat carbs salt sugars saturated fiber allergens traces) -- changed,
          do: assert(food[key] == card[key])

      if food["original_name"] do
        assert food["original_name"] == (card["name"] || card["ingredients"])
        assert %URI{scheme: "https", host: host} = URI.parse(food["name_source"])
        assert is_binary(host) and host != ""
      else
        assert food["name"] == (card["name"] || card["ingredients"])
      end

      unless "brand" in changed, do: assert(food["brand"] == (card["brand"] || ""))
      assert food["id"] == "off-" <> card["code"]
      if card["gluten"], do: assert(food["gluten"])

      unless "ingredients" in changed,
        do: assert(food["ingredients"] == (card["ingredients"] || ""))

      cond do
        food["weight_basis"] == "drained" and is_number(food["drained_g"]) ->
          assert food["pack"] == food["drained_g"]
          assert food["sale_pack"] == card["pack"]
          assert food["nutrition_note"] =~ "sgocciolat"

        food["weight_basis"] in ["drained", "pulp"] ->
          assert is_nil(food["pack"])

        (food["nutrition_note"] || "") =~ "Pesa solo la parte" ->
          assert is_nil(food["pack"])

        "pack" not in changed ->
          assert food["pack"] == (food["drained_g"] || card["pack"])

        true ->
          assert is_number(food["pack"])
      end

      info = Bands.info(food)
      assert info.eligible == (food["manual_only"] != true)

      cond do
        food["manual_only"] ->
          assert info.roles == []
          refute Dispensa.Planner.suggestible_food?(food["id"], food)

        Plates.role?(info.role) ->
          assert Plates.sizes(food, info) != []
          assert Enum.all?(Plates.sizes(food, info), &(&1 > 0))

        true ->
          assert info.role in Breakfasts.roles() or
                   Enum.any?(DynamicRecipes.Templates.all(), &((&1.roles[info.role] || 0) > 0))
      end
    end
  end

  test "the audit retains both codes of a possible duplicate and rejects repeated OFF IDs" do
    kept = %{@card | "code" => "8002330244996"}
    unknown = %{@card | "code" => "12345670", "name" => "Miscela", "ingredients" => "Farro, ceci"}
    items = [@card, kept, unknown]
    sources = Map.new(items, &{&1["code"], raw(&1)})
    assert {foods, results} = ArchiveCatalog.audit(items, %{}, sources, %{})
    assert Enum.map(foods, & &1["barcode"]) == ~w(12345670 4006381333931 8002330244996)
    assert results[kept["code"]].status == :accepted
    assert results[@card["code"]].status == :accepted
    assert %{status: :catalog, detail: :no_recipe} = results[unknown["code"]]
    assert {foods, results} == ArchiveCatalog.audit(Enum.reverse(items), %{}, sources, %{})
    assert_raise ArgumentError, fn -> ArchiveCatalog.audit([kept | items], %{}, sources, %{}) end
  end

  test "a reviewed recipe matches the full list and still needs an appropriate preparation" do
    card = %{
      @card
      | "name" => "Fusilli lenticchie rosse",
        "ingredients" => "100% FARINA DI LENTICCHIE ROSSE BIO"
    }

    source = fn c -> Map.put(raw(c), "unknown_ingredients_n", 1) end
    assert {:ok, food} = ArchiveCatalog.select(card, source.(card))
    assert Bands.info(food).family == "pasta di legumi"

    for extra <- [", altro", ", aromi", ", miele", ", E471"] do
      other = Map.update!(card, "ingredients", &(&1 <> extra))
      assert :ingredients = ArchiveCatalog.select(other, source.(other))
    end

    assert :ingredients =
             ArchiveCatalog.select(card, Map.put(source.(card), "ingredients_text_it", "Latte"))

    for name <- ["Preparato per pasta", "Pasta ripiena", "Pasta sfoglia", "Farina per pasta"] do
      other = %{card | "name" => name}

      case ArchiveCatalog.select(other, source.(other)) do
        :form -> :ok
        {:ok, food} -> assert food["manual_only"]
      end
    end
  end

  test "the two tramezzini have one cold 150 g serving and a traceable ingredient panel" do
    foods = Kitchen.catalog("catalog")
    id = "off-20968588"
    f = Map.fetch!(foods, id)

    assert %{
             "pack" => 150,
             "store" => "Lidl",
             "kcal" => 274,
             "salt" => 1.18,
             "gluten" => true,
             "evidence" => "ingredients",
             "vegan_mark" => "V-Label Vegan"
           } = f

    assert f["ingredients"] =~ "11% tofu"
    assert f["traces"] =~ "uova"
    assert f["allergens"] =~ "senape"
    assert %{role: :sandwich, band: "U", eligible: true} = info = Bands.info(f)

    for word <- ~w(soia frumento glutine senape avena basilico),
        do: assert(id in Plan.containing(%{id => f}, [word]))

    for scale <- [0.6, 1, 1.8], do: assert(Plates.sizes(f, info, scale) == [150])
    assert Plates.at_home([150], f, info, 149) == []
    assert Plates.at_home([150], f, info, 149, true) == []
    refute Plates.base_fits?(info, Bands.info(foods["pasta"]))
  end

  test "a photo cannot be applied to another revision or override a conflict" do
    card = %{
      @card
      | "code" => "20968588",
        "name" => "Tramezzini con tofu, zucchine e pomodori",
        "brand" => "Vemondo, Lidl",
        "ingredients" => "",
        "unit" => nil,
        "kcal" => 276,
        "carbs" => 26.8,
        "protein" => 6.4,
        "fat" => 15
    }

    card = Map.put(card, "reason", @unit_warning)

    data =
      labelled(card, ["en:european-vegetarian-union-vegan"])
      |> Map.put("last_modified_t", 1_786_972_830)

    assert {:ok, %{"pack" => 150}} = ArchiveCatalog.select(card, data)

    for changes <- [
          %{"last_modified_t" => 1},
          %{"labels_tags" => ["en:vegan"]},
          %{"allergens_tags" => ["en:milk"]},
          %{"unknown_ingredients_n" => 1},
          %{"ingredients_text" => "Uova"},
          %{"code" => "12345670"}
        ] do
      refute match?({:ok, _}, ArchiveCatalog.select(card, Map.merge(data, changes)))
    end
  end

  test "an Italian exclusion also matches the original foreign panel" do
    foods = Kitchen.catalog("catalog")

    for {id, words} <- [
          {"off-11994211", ~w(frumento avena nocciole)},
          {"off-4056489633969", ~w(avena colza soia)},
          {"off-4056489466581", ~w(soia latte amido zucchero)},
          {"off-8030582509570", ~w(sedano latte soia glutine)},
          {"off-20300623", ~w(pomodori peperoni peperoncino aglio prezzemolo)},
          {"off-4260718298311", ~w(frumento avena orzo cacao girasole)},
          {"off-8003712004184", ~w(basilico pinoli patate girasole)},
          {"off-8001250019653", ~w(frumento lenticchie fave piselli)},
          {"off-4061458024068", ~w(ceci sesamo aglio colza)},
          {"off-4305720064865", ~w(frumento orzo)},
          {"off-4335619087378", ~w(soia)},
          {"off-20122522", ~w(spinaci pomodori)},
          {"off-20047238", ~w(anacardi)},
          {"off-8016419200278", ~w(piselli)},
          {"off-8004350730039", ~w(frumento glutine)},
          {"off-3560070218196", ~w(frumento grano)},
          {"off-4056489631521", ~w(frumento riso)},
          {"off-5055534301517", ~w(mandorle)},
          {"off-8052747931842", ~w(mais riso)},
          {"off-8001200043554", ~w(frumento glutine)},
          {"off-8018211901148", ~w(frumento soia sesamo lupino)},
          {"off-4052917650713", ~w(frumento)},
          {"off-8002885005653", ~w(frumento)},
          {"off-8015282001562", ~w(frumento farro glutine)},
          {"off-8012666052608", ~w(soia)}
        ],
        word <- words do
      assert id in Plan.containing(Map.take(foods, [id]), [word]), "#{word}: #{id}"
    end

    buckwheat = foods["off-8016323026575"]

    for panel <- [buckwheat["ingredients"], "Farine de blé noir", "Harina de trigo sarraceno"] do
      item = %{buckwheat | "ingredients" => panel}
      assert MapSet.size(Plan.containing(%{item["id"] => item}, ["frumento"])) == 0
    end
  end

  test "photographed values replace the wrong table without changing total carbs for polyols" do
    foods = Kitchen.catalog("catalog")
    vegetables = foods["off-8002330113087"]

    assert %{"kcal" => 62, "pack" => 450.0, "protein" => 2.2, "carbs" => 11.4, "fat" => 0.3} =
             vegetables

    assert Bands.info(vegetables).family == "verdure miste"
    assert Plates.minutes(vegetables, Bands.info(vegetables)) == 9

    assert %{"unit" => "ml", "kcal" => 41, "pack" => 1000, "protein" => 3.9} =
             foods["off-8002330175672"]

    chocolate = foods["off-8056450920131"]
    assert chocolate["polyols"] == 38.8
    assert chocolate["carbs"] >= chocolate["polyols"]

    for code <- ~w(20634629 10558676),
        do: refute(foods["off-" <> code])

    for {code, role} <- [
          {"8006440013596", :savory_nuts},
          {"8005120226448", :savory_nuts},
          {"8056459024069", :puree},
          {"8011515953059", :dry_beans}
        ] do
      food = foods["off-" <> code]
      assert %{eligible: true, role: ^role} = Bands.info(food)
      assert is_binary(food["nutrition_note"])
    end
  end

  test "requests respect the new serving sizes, cooking, exclusions, shops and votes" do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    day = ~D[2027-01-11]
    profile = %{"stores" => [], "favour" => [], "kcal" => 1800, "protein" => 95}
    fields = %{Kitchens.fields() | "sex" => "female", "weight" => 65, "height" => 160}
    body = Kitchens.planned(Kitchen.initial(), profile, day, fields)
    assert body["targets"]["kcal"] == 1800
    assert body["plan"]["maintenance"] > 1800

    find = fn kitchen, slot, ids ->
      Offers.find(kitchen, day, slot, foods, recipes, day, %{query: "", with: ids, home: false}).shop
    end

    falafel = "off-4056289451893"
    cake = "off-4335619023314"

    for id <- [falafel, cake, "off-8030582509570"] do
      assert Screen.requires_cooking?(foods[id])
      assert is_binary(foods[id]["label_instructions"])
      refute Dispensa.Planner.suggestible_food?(id, Map.delete(foods[id], "cooked_in_recipe"))
    end

    assert %{"vegan_mark" => "V-Label Vegan", "saturated" => 1.1, "pack" => nil} = foods[falafel]
    assert [lunch | _] = find.(body, "lunch", [falafel])
    assert Enum.join(lunch.recipe["steps"]) =~ "Cuoci i falafel"
    assert lunch.recipe["total"] >= 15

    strict =
      Kitchens.planned(
        Kitchen.initial(),
        Map.merge(profile, %{"stores" => ["Tigros"], "only_stores" => true}),
        day,
        fields
      )

    assert find.(strict, "lunch", [falafel]) == []

    for {id, slot} <- [{cake, "breakfast"}, {falafel, "lunch"}] do
      assert find.(put_in(body, ["ratings", id], 1), slot, [id]) == []
      assert find.(put_in(body, ["plan", "avoid"], ["sesamo"]), slot, [id]) == []
    end

    assert [breakfast | _] = find.(body, "breakfast", [cake])
    assert breakfast.recipe["total"] == 12
    assert Enum.join(breakfast.recipe["steps"]) =~ "10 minuti"

    assert Enum.all?(
             Portions.options(breakfast.recipe, foods, Portions.ratio(3100, 120)),
             &(&1[cake] == 75)
           )

    assert Portions.options(
             breakfast.recipe,
             foods,
             nil,
             Map.put(breakfast.recipe["items"], cake, 74)
           ) == []

    for {id, sizes, step} <- [
          {"off-8055118488006", [100, 150], "gazpacho freddo"},
          {"off-4335619280786", [5, 10], "grattugiato vegetale"},
          {"off-8030582509570", [350], "bollire per almeno 3 minuti"},
          {"off-8015944006423", [350], "Scalda la zuppa"}
        ] do
      assert [_ | _] = dishes = find.(body, "dinner", [id])

      for idea <- dishes do
        assert idea.meal["items"][id] in sizes
        assert map_size(idea.meal["items"]) >= 2
        assert Enum.join(idea.recipe["steps"]) =~ step

        if id == "off-8055118488006" do
          roles = for {code, _} <- idea.meal["items"], do: Bands.info(foods[code]).role
          assert Enum.any?(roles, &(&1 in [:legume, :pulse, :edamame]))
          refute :oil in roles
        end
      end

      if length(sizes) == 2 do
        food = foods[id]
        refute Portions.whole_pack(food)
        assert Plates.sizes(food, Bands.info(food), 1.8, true) == sizes
        assert Plates.at_home(sizes, food, Bands.info(food), List.last(sizes) - 1) == [hd(sizes)]
      end
    end
  end

  test "avocado and canned legumes use edible grams for breakfast, salad and shopping" do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    day = ~D[2027-01-11]
    body = Kitchens.planned(Kitchen.initial(), %{"stores" => [], "favour" => []}, day)
    avo = "off-2017360001682"
    beans = "off-8019730009469"
    assert Display.serving(foods[avo], Bands.info(foods[avo]), 65) == "65 g di polpa"

    for id <- [
          beans,
          "off-20009809",
          "off-8005360000402",
          "off-8019730106243",
          "off-3083680012836",
          "off-3560070334940"
        ] do
      assert %{"weight_basis" => "drained", "pack" => nil} = foods[id]
      assert Display.serving(foods[id], Bands.info(foods[id]), 160) == "160 g sgocciolati"
    end

    assert foods["off-8019730106243"]["store"] == "Altro"
    assert Bands.info(foods["off-3083680012836"]).role == :legume
    assert Bands.info(foods["off-3560070334940"]).role == :ready_vegetable
    # Pedon I Pronti: ready-to-eat pouch, declared per 100 g as sold,
    # with a confirmed net usable pack (not canned beans to drain).
    for id <- ~w(off-8008703157962 off-8008703157948) do
      assert %{"weight_basis" => "as_sold", "pack" => 250.0} = foods[id]
      assert %{eligible: true, role: :stewed_legume} = info = Bands.info(foods[id])
      assert Display.serving(foods[id], info, 160) == "160 g"
    end

    ask = %{query: "", with: [avo], home: false}
    assert [toast | _] = Offers.find(body, day, "breakfast", foods, recipes, day, ask).shop
    assert toast.recipe["items"][avo] == 65
    assert Enum.join(toast.recipe["steps"]) =~ "pesa la polpa"
    ideas = Offers.find(body, day, "lunch", foods, recipes, day, %{ask | with: [avo, beans]})
    assert salad = Enum.find(ideas.shop, &(&1.recipe["name"] =~ ~r"Insalata di ceci.* avocado"))
    assert salad.meal["items"][avo] in 50..80
    assert Enum.join(salad.recipe["steps"]) =~ "Sgocciola"
    meals = %{"0-lunch" => salad.meal}

    shopping =
      Kitchen.shopping(meals, %{salad.recipe["id"] => salad.recipe}, foods, %{avo => 10}, [])

    for id <- [avo, beans] do
      assert row = Enum.find(shopping, &(&1.id == id))
      assert is_nil(row.packs)
      assert row.buy == salad.meal["items"][id] - if(id == avo, do: 10, else: 0)
    end
  end

  test "snacks and British Style are accompaniments and keep their own stock and votes" do
    foods = Kitchen.catalog("catalog")
    assert foods["off-4056489496298"]["protein"] == 0
    assert foods["off-8003440136744"]["ingredients"] =~ "farina di frumento"
    assert foods["off-8003440136744"]["traces"] == "senape"

    assert %{role: :chips, eligible: true} = Bands.info(foods["off-4056489230892"])

    assert %{role: :sandwich_slice, band: "T", eligible: true} =
             Bands.info(foods["off-4056489496298"])

    refute Portions.whole_pack(foods["off-4056489230892"])
    assert %{role: :candy, eligible: true} = Bands.info(foods["off-8003440136744"])
    assert Dispensa.Packs.piece(foods["off-8003440136744"]) == 4
    assert Dispensa.Planner.suggestible_food?("off-8003440136744", foods["off-8003440136744"])

    assert %{"name" => "Nocciole sgusciate", "store" => "MD"} = foods["off-8019730052212"]
    assert %{"brand" => "Jordans", "barcode" => nil} = foods["off-11994211"]
    assert Dispensa.Finder.fits?(foods["off-11994211"], "11994211")

    for code <-
          ~w(8001120722461 8001120599520 3560071083991 3560070981236 3560070122165 3560070444359) do
      assert foods["off-" <> code]["barcode"] == code
    end
  end

  test "a pressed juice needs its full matching panel and a liquid unit" do
    juice = %{
      @card
      | "name" => "Granatapfelsaft",
        "ingredients" => "Granatapfelsaft",
        "unit" => "ml",
        "protein" => 0,
        "carbs" => 12,
        "fat" => 0,
        "kcal" => 48
    }

    source = fn card -> Map.put(raw(card), "unknown_ingredients_n", 1) end
    assert {:ok, food} = ArchiveCatalog.select(juice, source.(juice))
    assert food["roles"] == [["fruit_juice", "succo di melagrana"]]

    for changed <- [
          %{juice | "ingredients" => "Granatapfelsaft, Sirup"},
          %{juice | "unit" => "g"},
          %{juice | "name" => "Granatapfelsaft Konzentrat"}
        ] do
      case ArchiveCatalog.select(changed, source.(changed)) do
        {:ok, food} -> assert food["manual_only"]
        reason -> assert reason in [:ingredients, :form]
      end
    end
  end

  test "dry soup pasta and cooking cream have specific recipes even when other packs rank first" do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    day = ~D[2027-01-11]
    body = Kitchens.planned(Kitchen.initial(), %{"stores" => [], "favour" => []}, day)

    for {id, template, amount, step} <- [
          {"off-8001120895721", "pastina-legumi", 60, "legumi già cotti"},
          {"off-8008845071119", "pastina-legumi", 60, "pastina a secco"},
          {"off-8052747931842", "pastina-legumi", 60, "pastina a secco"},
          {"off-8003712008632", "pasta-cremosa", 50, "senza farla bollire"},
          {"off-4056489695417", "pasta-cremosa", 50, "broccoli"}
        ] do
      ask = %{query: "", with: [id], home: false}
      offers = Offers.find(body, day, "lunch", foods, recipes, day, ask)
      assert idea = Enum.find(offers.shop, &(&1.recipe["template"] == template))
      assert idea.recipe["items"][id] == amount
      assert Enum.join(idea.recipe["steps"]) =~ step
      assert idea.recipe["total"] in [15, 20]
      never = put_in(body, ["ratings", id], 1)
      assert Offers.find(never, day, "lunch", foods, recipes, day, ask).shop == []
    end

    for text <- ["Semola di grano duro, zucchero", "Farina di grano duro, lievito"] do
      card = %{
        @card
        | "name" => "Stelline",
          "ingredients" => text,
          "carbs" => 70,
          "protein" => 11
      }

      assert :form = ArchiveCatalog.select(card, raw(card))
    end
  end

  test "previously pantry-only snacks keep traces separate from their ingredients" do
    foods = Kitchen.catalog("catalog")

    for id <- ~w(ld-nutella kr-cornetti-di-lenticchie-bio-con-arachidi-150-g off-4056489126737) do
      if id != "off-4056489126737" do
        assert foods[id]["traces"] == "latte"
        refute foods[id]["ingredients"] =~ "latte"
      end

      opts = %{requested: [{0, "snack"}], must: [MapSet.new([id])]}
      assert Enum.any?(Breakfasts.candidates(foods, opts), fn {_, r} -> r["items"][id] end)
    end
  end

  test "existing archive identities distinguish dry udon from unconfirmed products" do
    foods = Kitchen.catalog("catalog")
    udon = foods["off-4056489631521"]
    assert %{eligible: true, role: :pasta} = info = Bands.info(udon)
    assert hd(Plates.recipe([{udon, info, 90}])["steps"]) =~ "a secco"

    assert %{eligible: true, role: :wrap} = Bands.info(foods["off-4056489983507"])
    refute Bands.info(foods["off-8445290574527"]).eligible

    for id <- ~w(off-8000003042009 off-8017070101027 off-8032077011490),
        do: assert(foods[id]["gluten"])
  end

  test "the 150 g Mulan pack is heated in a water bath, not boiled like fresh pasta" do
    foods = Kitchen.catalog("catalog")
    id = "off-8053369401720"
    food = foods[id]
    assert %{role: :steamed_dumplings, band: "U"} = info = Bands.info(food)
    assert food["pack"] == 150
    assert food["nutrition_note"] =~ "750 W"
    assert Plates.sizes(food, info) == [150]
    assert Plates.minutes(food, info) == 10
    assert Plates.at_home([150], food, info, 149) == []
    refute Plates.base_fits?(info, Bands.info(foods["pane"]))
    day = ~D[2027-01-11]
    body = Kitchens.planned(Kitchen.initial(), %{"stores" => [], "favour" => []}, day)
    ask = %{query: "", with: [id], home: false}
    recipes = Kitchen.catalog("recipes")
    assert [_ | _] = dishes = Offers.find(body, day, "lunch", foods, recipes, day, ask).shop

    for idea <- dishes do
      assert idea.meal["items"][id] == 150
      assert map_size(idea.meal["items"]) >= 2
      assert Enum.join(idea.recipe["steps"]) =~ "bagnomaria per 3–5 minuti"
    end

    stock = %{id => 150, "pomodorini" => 150}
    home = Map.put(body, "stock", stock)
    assert DynamicRecipes.candidates(foods, home, true, %{use_food: id, max_total: 5}) == %{}
    never = put_in(body, ["ratings", id], 1)
    assert Offers.find(never, day, "lunch", foods, recipes, day, ask).shop == []

    assert [_ | _] =
             pantry = Map.values(DynamicRecipes.candidates(foods, home, true, %{use_food: id}))

    for dish <- pantry do
      assert dish["items"][id] == 150
      assert Enum.join(dish["steps"]) =~ "bagnomaria"
    end

    assert Offers.find(
             put_in(body, ["plan", "avoid"], ["sesamo"]),
             day,
             "lunch",
             foods,
             recipes,
             day,
             ask
           ).shop == []
  end

  test "a dry bean has its own dose, soaking time and boiling instructions even in pantry recipes" do
    foods = Kitchen.catalog("catalog")
    id = "off-8001120722416"
    dry = foods[id]
    assert %{role: :dry_beans, family: "ceci"} = info = Bands.info(dry)
    assert Enum.all?(Plates.sizes(dry, info), &(&1 in 60..80))
    assert Display.serving(dry, info, 70) == "70 g a secco"
    assert Plates.minutes(dry, info) == 840
    assert id in Plan.named(foods, ["legumi"])

    stock = %{id => 500, "pane" => 110, "off-8017104008537" => 300, "ld-pesto-basilico" => 90}
    body = Map.put(Kitchen.initial(), "stock", stock)
    opts = %{use_food: id}

    for limit <- [5, 15, 30] do
      assert DynamicRecipes.candidates(foods, body, true, Map.put(opts, :max_total, limit)) == %{}
    end

    assert [_ | _] = dishes = Map.values(DynamicRecipes.candidates(foods, body, true, opts))

    for recipe <- dishes do
      assert recipe["items"][id] == 70
      assert recipe["total"] == 840
      assert hd(recipe["steps"]) =~ "ammollo"
      assert hd(recipe["steps"]) =~ "bollire in acqua nuova"
    end

    for {code, net, drained} <- [
          {"8001120710857", 326, 285},
          {"11077282", 340, 150},
          {"8001120666956", 520, 260}
        ] do
      assert %{"pack" => ^drained, "drained_g" => ^drained, "net_g" => ^net} =
               foods["off-" <> code]
    end
  end

  test "neither a partial pack nor use_whole can create a fraction of a fixed serving" do
    foods = Kitchen.catalog("catalog")

    for {id, one, pack} <- [
          {"off-20968588", 150, 150},
          {"off-4335619145306", 80, 160},
          {"cotolette-vemondo", 100, 100}
        ] do
      food = foods[id]
      info = Bands.info(food)
      sizes = Plates.sizes(food, info)
      assert Plates.at_home(sizes, food, info, one - 1) == []
      assert Plates.at_home(sizes, food, info, one + 13) == [one]
      recipe = Plates.recipe([{food, info, one}])
      ratio = Portions.ratio(2100, 100)
      marked = %{id => true}
      assert [] = Portions.options(recipe, foods, ratio, %{id => pack - 1}, marked)

      assert [%{^id => ^pack}] =
               Portions.options(recipe, foods, ratio, %{id => pack + 13}, marked)

      assert Enum.all?(Portions.options(recipe, foods, ratio), &(rem(&1[id], one) == 0))

      opts = %{use_food: id, max_total: 5}
      body = Map.put(Kitchen.initial(), "stock", %{id => one, "pane" => 150})
      assert [_ | _] = dishes = Map.values(DynamicRecipes.candidates(foods, body, true, opts))
      assert Enum.all?(dishes, &(&1["total"] <= 5 and &1["items"][id] == one))
      short = put_in(body, ["stock", id], one - 1)
      assert %{} == DynamicRecipes.candidates(foods, short, true, opts)
    end
  end

  test "a small pack of fresh berries does not make frozen fruit or preserves interchangeable" do
    foods = Kitchen.catalog("catalog")

    for code <- ~w(2117930005628 8033971900149 8058301760057) do
      assert %{role: :fresh_fruit} = Bands.info(foods["off-" <> code])
    end

    assert %{eligible: true, role: :stew_fruit} = Bands.info(foods["off-8007213006524"])

    pineapple = foods["off-8019730065199"]
    assert %{eligible: true, role: :fruit, label: "frutta sgocciolata"} = Bands.info(pineapple)
    assert pineapple["weight_basis"] == "drained"
    assert pineapple["estimated"]
    assert is_nil(pineapple["pack"])
    assert pineapple["sale_pack"] == 825
    pear = foods["off-8003170086203"]
    assert %{eligible: true, role: :fruit_juice} = info = Bands.info(pear)
    refute Keyword.has_key?(info.roles, :fresh_fruit)
    assert pear["unit"] == "g"
    assert pear["estimated"]
    refute pear["pack"]
  end

  test "Gias and Vemondo can actually be requested, with cooking, stock, votes and exclusions respected" do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    day = ~D[2027-01-11]
    body = Kitchens.planned(Kitchen.initial(), %{"stores" => [], "favour" => []}, day)
    gias = "off-8017104008537"
    sandwich = "off-20968588"
    f = foods[gias]
    assert f["store"] == "Esselunga"
    assert %{band: "V", role: :frozen_vegetable} = info = Bands.info(f)
    assert Plates.sizes(f, info) == [150, 225, 300]
    assert Plates.minutes(f, info) == 5

    ask = fn b, ids, home ->
      Offers.find(b, day, "lunch", foods, recipes, day, %{query: "", with: ids, home: home})
    end

    for id <- [gias, sandwich] do
      assert [_ | _] = ask.(body, [id], false).shop
      assert [] = ask.(put_in(body, ["ratings", id], 1), [id], false).shop
    end

    stock = %{sandwich => 150, gias => 225}
    home = Map.put(body, "stock", stock)
    assert [offer | _] = ask.(home, [sandwich, gias], true).home
    assert offer.recipe["items"][sandwich] == 150
    assert offer.recipe["items"][gias] in [150, 225]
    assert offer.recipe["total"] == 5
    assert Enum.any?(offer.recipe["steps"], &String.contains?(&1, "completa cottura"))
    assert Enum.any?(offer.recipe["steps"], &String.contains?(&1, "servili freddi"))
    assert [] = ask.(put_in(home, ["plan", "avoid"], ["senape"]), [sandwich], true).home
    assert [] = ask.(put_in(home, ["stock", sandwich], 149), [sandwich], true).home
  end

  test "label readings distinguish drained legumes, cooked portions and missing lists" do
    foods = Kitchen.catalog("catalog")

    assert %{
             "pack" => 230,
             "net_g" => 360,
             "drained_g" => 230,
             "kcal" => 103,
             "carbs" => 14.5,
             "protein" => 6.7,
             "fat" => 0.6,
             "salt" => 0.82,
             "saturated" => 0.1,
             "sugars" => 0.6
           } = beans = foods["off-4056489228561"]

    refute beans["fiber"]
    assert beans["traces"] =~ "sedano"

    for code <- ~w(8001120666826 8019730009483) do
      assert %{"drained_g" => 240, "pack" => 240, "net_g" => 400} = foods["off-" <> code]
    end

    assert %{"pack" => 160, "brand" => "Vemondo", "minutes" => 5} =
             sticks = foods["off-4335619145306"]

    assert sticks["traces"] =~ "senape"
    assert Plates.sizes(sticks, Bands.info(sticks)) == [80, 160]
    assert Plates.at_home([80, 160], sticks, Bands.info(sticks), 110) == [80]
    potatoes = foods["off-8002330112080"]
    assert Plates.minutes(potatoes, Bands.info(potatoes)) == 10
    assert hd(Plates.recipe([{potatoes, Bands.info(potatoes), 200}])["steps"]) =~ "in padella"

    assert %{"pack" => 200, "ingredients" => "", "evidence" => "label"} =
             foods["off-4056489545798"]

    assert %{"pack" => 200, "allergens" => "sesamo, senape"} = curry = foods["off-13508654"]
    assert curry["ingredients"] =~ "54% ceci"
    assert "off-4056489545798" in Plan.containing(foods, ["sesamo"])
    assert "off-13508654" in Plan.containing(foods, ["senape"])
  end

  test "portions and steps distinguish dried, fresh, cooked and frozen foods" do
    foods = Kitchen.catalog("catalog")

    for {code, role, range, step, dry} <- [
          {"8019730056753", :dry_grain, 50..85, "a secco", true},
          {"8012666053551", :warm_grain, 105..250, "Scalda", false},
          {"8019730056692", :dry_split_pulses, 60..80, "ammollo", true},
          {"8016979521455", :textured_protein, 40..60, "a secco", true},
          {"8019730038902", :fresh_pasta, 80..125, "Lessala", false},
          {"8019730069500", :pasta, 50..100, "a secco", true},
          {"8019730018584", :pan_bread, 55..85, "cotti anche al centro", false},
          {"8019730014906", :oven_potatoes, 150..250, "ancora surgelate a completa cottura",
           false}
        ] do
      food = Map.fetch!(foods, "off-" <> code)
      info = Bands.info(food)
      assert info.role == role
      sizes = Plates.sizes(food, info)
      assert Enum.all?(sizes, &(&1 in range))
      assert String.contains?(Display.serving(food, info, hd(sizes)), "a secco") == dry
      recipe = Plates.recipe([{food, info, hd(sizes)}])
      assert Enum.any?(recipe["steps"], &String.contains?(&1, step))
    end

    refute foods["off-75288754"]
    # The identified Karisma package is soluble barley, measured dry.
    assert %{eligible: true, role: :soluble} = Bands.info(foods["off-8019730096971"])
    assert foods["off-8019730096971"]["unit"] == "g"
    assert foods["off-8019730096971"]["name_source"]
    # 900 kcal and 99.9 g of fat are the figures of 100 g, not of 100 ml.
    assert %{"unit" => "g", "pack" => nil} = oil = foods["off-8056249419846"]
    assert Bands.info(oil).role == :oil
    assert "off-8019730056692" in Plan.named(foods, ["legumi"])
  end

  test "only potatoes already cooked can just be heated" do
    card = %{
      @card
      | "name" => "Patate al vapore",
        "ingredients" => "Patate",
        "kcal" => 85,
        "protein" => 2,
        "carbs" => 19,
        "fat" => 0.1
    }

    assert {:ok, food} = ArchiveCatalog.select(card, raw(card))
    assert Bands.info(food).role == :warm_potatoes
    recipe = Plates.recipe([{food, Bands.info(food), 200}])
    assert hd(recipe["steps"]) =~ "Scalda le patate già cotte"
    unknown = %{card | "name" => "Patate grigliate al rosmarino"}
    assert :form = ArchiveCatalog.select(unknown, raw(unknown))
  end

  test "pantry recipes name the actual rice and respect exclusions even for a requested product" do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    day = ~D[2027-01-11]
    week = Kitchen.week_id(day)
    tofu = "off-17752275"
    rice = "off-8001128000059"
    stock = %{tofu => 300, rice => 130, "carote" => 200, "tamari" => 15}
    request = {{0, "lunch"}, "any", [], tofu}

    body = Kitchen.initial() |> Kitchens.planned(%{}, day) |> Map.put("stock", stock)
    assert {:ok, offer, draft} = Kitchen.stock_meal(body, week, foods, recipes, request, day)
    assert offer.items[tofu] && offer.items[rice]
    assert offer.recipe["name"] =~ "Riso vialone nano"
    assert hd(offer.recipe["steps"]) =~ "riso vialone nano a secco"
    assert draft["stock"] == stock

    excluded = put_in(body, ["plan", "avoid"], ["sesamo"])

    assert {:error, :unavailable} =
             Kitchen.stock_meal(excluded, week, foods, recipes, request, day)

    known = Map.put(excluded, "stock", %{"pasta" => 85, "ld-pesto-basilico" => 28})

    assert {:ok, _, _} =
             Kitchen.stock_meal(known, week, foods, recipes, {{0, "lunch"}, "express", []}, day)

    known = put_in(known, ["plan", "avoid"], ["pasta"])

    assert {:error, :unavailable} =
             Kitchen.stock_meal(known, week, foods, recipes, {{0, "lunch"}, "express", []}, day)
  end

  test "juices, chestnuts and cocoa have their own serving in snacks or breakfasts" do
    foods = Kitchen.catalog("catalog")
    candidates = Breakfasts.candidates(foods, %{}) |> Map.values()

    for {role, size, pattern} <- [
          {:fruit_juice, 150, "succo"},
          {:chestnuts, 60, "castagne"},
          {:cocoa, 5, "porridge-cacao"}
        ] do
      assert Enum.any?(candidates, fn recipe ->
               recipe["template"] == "spuntino-" <> pattern or
                 recipe["template"] == "colazione-" <> pattern
             end)

      portions =
        for recipe <- candidates,
            {id, q} <- recipe["items"],
            Bands.info(foods[id]).role == role,
            do: {recipe["template"], q}

      assert {if(role == :cocoa, do: "colazione-", else: "spuntino-") <> pattern, size} in portions

      for {template, q} <- portions do
        expected =
          case {role, template} do
            {:cocoa, "colazione-tortino-cacao"} -> 8
            {:cocoa, "spuntino-crema-cacao"} -> 6
            _ -> size
          end

        assert q == expected
      end
    end
  end

  test "ice cream, pastries, candies and shakes are a snack with its own serving" do
    foods = Kitchen.catalog("catalog")
    candidates = Breakfasts.candidates(foods, %{}) |> Map.values()

    for {role, size, template, after_dinner?} <- [
          {:ice_cream, 90, "spuntino-gelato", true},
          {:pastry, 50, "spuntino-dolce-forno", true},
          {:candy, 10, "spuntino-caramelle", true},
          {:shake, 30, "spuntino-shake", false}
        ] do
      found = Enum.filter(candidates, &(&1["template"] == template))
      assert found != [], template
      assert Enum.all?(found, &(&1["slots"] == ["snack"])), template

      for recipe <- found do
        assert [^size] =
                 for({id, q} <- recipe["items"], Bands.info(foods[id]).role == role, do: q)

        assert Enum.join(recipe["steps"], " ") =~ "dopo cena" == after_dinner?
      end
    end

    # A dessert is never part of a lunch or of a dinner.
    refute Enum.any?([:ice_cream, :pastry, :candy, :shake], &(&1 in Plates.roles()))
  end

  test "a strict MD week uses promoted foods, excludes Mai and keeps unconfirmed stores out" do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    today = ~D[2027-01-11]
    week = Kitchen.week_id(today)

    body =
      Kitchens.planned(Kitchen.initial(), %{"stores" => ["MD"], "only_stores" => true}, today)

    assert foods["off-8019730041230"]["store"] == "Altro"
    assert Bands.info(foods["off-8019730069524"]).family == "pasta di legumi"
    assert Bands.info(foods["off-8019730069548"]).family == "pasta di legumi"
    assert foods["off-8019730009865"]["drained_g"] == 240
    assert foods["off-8019730036366"]["pack"] == nil
    # The unit missing from the archive is read on the photo of the label.
    assert %{"unit" => "ml", "kcal" => 31.0} = foods["off-8019730113685"]
    assert %{"unit" => "g", "kcal" => 266.0} = foods["off-8019730007540"]

    used = fn body ->
      result = Kitchen.compose(body, week, foods, recipes, today)
      Kitchen.sum(Kitchen.meals(result, week), Map.merge(recipes, result["recipes"]))
    end

    chosen = used.(body)
    assert Stores.outside_items(chosen, foods, ["MD"]) == []
    assert id = Enum.find(Map.keys(chosen), &String.starts_with?(&1, "off-801973"))
    excluded = body |> put_in(["ratings", id], 1) |> put_in(["stock", id], 1000)
    refute Map.has_key?(used.(excluded), id)
  end

  test "seitan is a cooked protein, not a dry mix or a personal preference" do
    food = Kitchen.catalog("catalog")["off-8017596122452"]
    assert food["gluten"]
    assert %{eligible: true, band: "P", role: :strips} = info = Bands.info(food)
    recipe = Plates.recipe([{food, info, 120}])
    assert Enum.any?(recipe["steps"], &String.contains?(&1, "seitan"))
    mix = %{@card | "name" => "Preparato per seitan", "ingredients" => "Glutine di frumento"}
    assert :form = ArchiveCatalog.select(mix, raw(mix))
  end

  test "recipe names reflect the actual nuts and the flour of legume pasta" do
    foods = Kitchen.catalog("catalog")
    assert Bands.info(foods["off-8002352333333"]).label =~ "anacardi"
    assert Bands.info(foods["off-8025367000670"]).label =~ "pistacchio"
    assert Bands.info(foods["off-4260456257823"]).family == "pasta di legumi"

    assert Bands.info(foods["off-8018848017229"]).label == "semi di canapa"

    assert %{role: :seeds, eligible: true} = Bands.info(foods["off-80129226"])
    refute Bands.info(foods["off-8058269190323"]).eligible
  end
end
