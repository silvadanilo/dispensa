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

  alias Dispensa.Discovery.{ArchiveCatalog, Screen}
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

    for name <- ["Farro con verdure", "Orzo", "Orzo solubile", "Riso al curry"] do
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

  test "a specific vegan mark supports only known products, without inventing their ingredients" do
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
      assert :ingredients = ArchiveCatalog.select(mix, labelled(mix, [mark]))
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

  test "an unbranded product needs an exact source, ingredients and either a pack or a confirmed store" do
    card = %{@card | "brand" => nil}
    assert :identity = ArchiveCatalog.select(card, raw(card))
    assert {:ok, food} = ArchiveCatalog.select(%{card | "shops" => ["MD"]}, raw(card))
    assert food["brand"] == ""
    pack = Map.put(card, "pack", 500)
    source = Map.put(raw(pack), "quantity", "500 g")
    assert {:ok, _} = ArchiveCatalog.select(pack, source)
    assert :source = ArchiveCatalog.select(pack, Map.put(source, "quantity", "250 g"))
    assert :identity = ArchiveCatalog.select(pack, Map.put(source, "brands", "Altra"))
    assert :identity = ArchiveCatalog.select(%{pack | "ingredients" => ""}, source)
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

    for quantity <- ["400 g", "400 g, 450 g sgocciolato", "3×240g sgocciolato", ""] do
      assert :drained = ArchiveCatalog.select(card, Map.put(raw(card), "quantity", quantity))
    end

    for quantity <- ["400 g, 240 g sgocciolato", "400g (sgocciolato 240g)"] do
      assert {:ok, food} = ArchiveCatalog.select(card, Map.put(raw(card), "quantity", quantity))
      assert %{"net_g" => 400, "pack" => 240, "drained_g" => 240} = food
      assert Bands.info(food).role == :legume
      meals = %{"0-lunch" => %{"items" => %{food["id"] => 241}}}
      assert [%{packs: 2}] = Kitchen.shopping(meals, %{}, %{food["id"] => food}, %{}, [])
    end
  end

  test "missing ingredients need a precise single plant and explicit vegan evidence" do
    card = %{@card | "name" => "Farina di ceci", "ingredients" => ""}
    assert :ingredients = ArchiveCatalog.select(card, raw(card))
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
          %{"code" => "4006381333932"},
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

    assert {[], %{duplicate: 1}} =
             ArchiveCatalog.build([other], %{}, %{"12345670" => raw(other)}, foods)

    personal = Kitchens.food("my-card", %{"barcode" => code})
    local = Discovery.for_kitchen(foods, %{"foods" => %{"my-card" => personal}})
    assert local["my-card"] == personal
    refute Bands.info(local[food["id"]]).eligible
    assert Bands.info(food).eligible
  end

  # Only these fields differ from the compact source. Their expected values
  # come from the labels and are tested independently of the importer.
  @photo_changes %{
    "20968588" => ~w(unit pack kcal salt ingredients allergens traces),
    "13508654" => ~w(unit pack ingredients allergens),
    "4056489545798" => ~w(unit pack),
    "4056489228561" => ~w(kcal protein fat carbs salt sugars saturated fiber traces),
    "4335619145306" => ~w(brand pack traces)
  }

  test "every exported product has a menu portion, with original nutrition and warnings preserved" do
    %{"items" => cards} =
      "priv/discovery/off-20261222.json.gz" |> File.read!() |> :zlib.gunzip() |> Jason.decode!()

    by_code = Map.new(cards, &{&1["code"], &1})
    rows = Jason.decode!(File.read!("priv/products/off_auto.json"))
    assert rows != []

    for food <- rows do
      card = Map.fetch!(by_code, food["barcode"])
      changed = Map.get(@photo_changes, food["barcode"], [])
      if changed != [], do: assert(food["nutrition_note"] =~ "24/12/2026")

      cond do
        "unit" in changed ->
          assert card["reason"] == @unit_warning
          assert food["unit"] == "g" and food["estimated"] == false
          refute food["unit_inferred"]

        food["unit_inferred"] ->
          assert card["reason"] == @unit_warning
          assert is_nil(card["unit"]) and is_nil(card["pack"])
          assert food["estimated"] == true
          assert food["unit"] == "g" or Bands.info(food).role == :oil

        true ->
          assert is_nil(card["reason"])
          assert food["unit"] == card["unit"]
      end

      for key <-
            ~w(kcal protein fat carbs salt sugars saturated fiber allergens traces) -- changed,
          do: assert(food[key] == card[key])

      assert food["name"] == card["name"]
      unless "brand" in changed, do: assert(food["brand"] == (card["brand"] || ""))
      assert food["id"] == "off-" <> card["code"]
      if card["gluten"], do: assert(food["gluten"])

      unless "ingredients" in changed,
        do: assert(food["ingredients"] == (card["ingredients"] || ""))

      unless "pack" in changed, do: assert(food["pack"] == (food["drained_g"] || card["pack"]))
      info = Bands.info(food)
      assert info.eligible

      if Plates.role?(info.role) do
        assert Plates.sizes(food, info) != []
        assert Enum.all?(Plates.sizes(food, info), &(&1 > 0))
      else
        assert info.role in Breakfasts.roles() or
                 Enum.any?(DynamicRecipes.Templates.all(), &((&1.roles[info.role] || 0) > 0))
      end
    end
  end

  test "the audit records the actual decision and keeps the published barcode for a duplicate" do
    kept = %{@card | "code" => "8002330244996"}
    unknown = %{@card | "code" => "12345670", "name" => "Miscela", "ingredients" => "Farro, ceci"}
    items = [@card, kept, unknown]
    sources = Map.new(items, &{&1["code"], raw(&1)})
    assert {[food], results} = ArchiveCatalog.audit(items, %{}, sources, %{})
    assert food["barcode"] == kept["code"]
    assert results[kept["code"]].status == :accepted
    assert results[@card["code"]].status == :duplicate
    assert %{status: :form, detail: :no_role} = results[unknown["code"]]
    assert {[food], results} == ArchiveCatalog.audit(Enum.reverse(items), %{}, sources, %{})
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
      assert :form = ArchiveCatalog.select(other, source.(other))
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
      refute match?({:ok, _}, ArchiveCatalog.select(changed, source.(changed)))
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
      assert [idea | _] = Offers.find(body, day, "lunch", foods, recipes, day, ask).shop
      assert idea.recipe["template"] == template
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

    for id <- ~w(off-4056489983507 off-8445290574527), do: refute(Bands.info(foods[id]).eligible)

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

    for code <- ~w(8007213006524 8019730065199 8003170086203), do: refute(foods["off-" <> code])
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

    for code <- ~w(8019730096971 8056249419846 8019730009469), do: refute(foods["off-" <> code])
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
            do: q

      assert Enum.uniq(portions) == [size]
    end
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
    refute foods["off-8019730113685"]
    refute foods["off-8019730007540"]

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
    for code <- ~w(80129226 8058269190323 8018848017229), do: refute(foods["off-" <> code])
  end
end
