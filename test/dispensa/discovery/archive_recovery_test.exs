defmodule Dispensa.Discovery.ArchiveRecoveryTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Discovery.ArchiveBrands, Discovery.ArchiveRefusals}

  alias Dispensa.Discovery.{
    ArchiveCatalog,
    ArchiveForms,
    ArchivePhotos,
    ArchiveRecovery,
    Enrichment
  }

  @words MapSet.new(
           ~w(farina frumento acqua sale olio girasole ceci cipolla spezie lievito zucchero mele)
         )

  @raw %{
    "code" => "4006381333931",
    "product_name" => "Burger di ceci",
    "brands" => "Marca di prova",
    "ingredients_text" => "Ceci, acqua, cipolla, olio di girasole, sale",
    "ingredients_analysis_tags" => ["en:vegan"],
    "labels_tags" => [],
    "unknown_ingredients_n" => 0,
    "ingredients_n" => 5,
    "quantity" => "200 g",
    "product_quantity" => "200",
    "product_quantity_unit" => "g",
    "nutriments" => %{
      "energy-kcal_100g" => 190,
      "proteins_100g" => 8,
      "carbohydrates_100g" => 20,
      "fat_100g" => 8,
      "salt_100g" => 1.1
    }
  }

  defp card(raw),
    do: %{
      "code" => raw["code"],
      "name" => raw["product_name"],
      "brand" => raw["brands"],
      "shops" => ["Altro"]
    }

  defp read(change \\ %{}, values \\ %{}) do
    raw = Map.merge(@raw, change)
    raw = Map.update!(raw, "nutriments", &Map.merge(&1, values))
    ArchiveRecovery.read(card(raw), raw, @words)
  end

  defp refused(change, values \\ %{}) do
    assert {:error, obstacles} = read(change, values)
    Enum.map(obstacles, &if(is_tuple(&1), do: elem(&1, 0), else: &1))
  end

  defp unlisted(name, labels),
    do: %{
      "product_name" => name,
      "ingredients_text" => nil,
      "ingredients_analysis_tags" => [],
      "ingredients_n" => nil,
      "unknown_ingredients_n" => nil,
      "labels_tags" => labels
    }

  test "a whole plant staple survives the offline and live checks without a vegan label" do
    raw = unlisted("Zucchero di canna", [])

    values = %{
      "energy-kcal_100g" => 400,
      "carbohydrates_100g" => 100,
      "fat_100g" => 0,
      "proteins_100g" => 0,
      "salt_100g" => 0
    }

    assert {:ok, %{"ingredients" => "", "evidence" => "single"}, _} = read(raw, values)
    assert {:error, _} = read(Map.put(raw, "ingredients_n", 2), values)
    assert {:error, _} = read(Map.put(raw, "ingredients_text_it", "Latte"), values)
    product = @raw |> Map.merge(raw) |> Map.put("nutriments", values)
    item = Map.delete(card(product), "shops")
    assert {[entry], _} = ArchiveCatalog.build([item], %{}, %{product["code"] => product}, %{})
    assert %{"store" => "Altro", "roles" => [["sugar", _]]} = Dispensa.MenuForms.apply_to(entry)
    record = %{"barcode" => product["code"], "name" => raw["product_name"], "brand" => "Prova"}
    body = Jason.encode!(%{"status" => 1, "product" => product})

    assert {:ok, %{"evidence" => "single", "ingredients" => ""}} =
             Dispensa.Discovery.Screen.from_off(record, body)
  end

  test "the OFF draft, live check and offline recovery keep a separate Italian sales description" do
    raw =
      Map.merge(unlisted("Dolce Alba", []), %{
        "generic_name_it" => "Zucchero semolato",
        "generic_name" => "Sugar"
      })

    values = %{
      "energy-kcal_100g" => 400,
      "carbohydrates_100g" => 100,
      "fat_100g" => 0,
      "proteins_100g" => 0,
      "salt_100g" => 0
    }

    assert {:ok,
            %{
              "sales_name" => "Zucchero semolato",
              "name" => "Dolce Alba",
              "evidence" => "single"
            }, _} = read(raw, values)

    assert {:error, _} = read(Map.put(raw, "generic_name_it", "Confetti al latte"), values)
    assert {:error, _} = read(Map.put(raw, "generic_name", "Sugar with milk"), values)
    product = @raw |> Map.merge(raw) |> Map.put("nutriments", values)
    record = %{"barcode" => product["code"], "name" => raw["product_name"], "brand" => "Prova"}
    body = Jason.encode!(%{"status" => 1, "product" => product})

    assert {:ok, %{"sales_name" => "Zucchero semolato", "evidence" => "single"}} =
             Dispensa.Discovery.Screen.from_off(record, body)
  end

  test "a readable card is accepted with the values of the source" do
    assert {:ok, food, %{rules: [:additives], strict: true}} = read()

    assert %{
             "kcal" => 190.0,
             "protein" => 8.0,
             "unit" => "g",
             "pack" => 200.0,
             "estimated" => false
           } =
             food
  end

  test "animal ingredients refuse the card in any language, traces and homonyms do not" do
    for text <- [
          "Ceci, latte",
          "Ceci, burro",
          "Kichererbsen, Vollmilchpulver",
          "Pois chiches, miel",
          "Cizrna, mléko",
          "Ceci, E120"
        ] do
      assert :animal_ingredient in refused(%{
               "ingredients_text" => text,
               "labels_tags" => ["en:vegan"]
             })
    end

    for text <- [
          "Ceci, acqua. Può contenere tracce di latte e uova.",
          "Ceci, latte di cocco, sale",
          "Ceci, burro di cacao, zucchero",
          "Pois chiches, beurre de cacao",
          "Ceci. Puede contener trazas de huevo."
        ] do
      assert {:ok, _, _} = read(%{"ingredients_text" => text, "labels_tags" => ["en:vegan"]})
    end
  end

  test "the generic vegan tag alone never proves an unlisted recipe" do
    assert :only_vegan_tag in refused(unlisted("Frico con formaggio", ["en:vegan"])) or
             :animal_name in refused(unlisted("Frico con formaggio", ["en:vegan"]))

    assert [:only_vegan_tag] = refused(unlisted("Burger della casa", ["en:vegan"]))
    assert [:no_ingredients] = refused(unlisted("Burger vegano", []))

    assert {:ok, food, %{rules: [:vegan_name], strict: true}} =
             read(unlisted("Burger vegano", ["en:vegan"]))

    assert food["ingredients"] == ""
    assert food["evidence"] == "label"
    assert food["vegan_claim"] == "nome"
    assert food["nutrition_note"] =~ "Lista degli ingredienti assente"
  end

  test "a partial percentage in the name never proves a single plant" do
    bare = %{"ingredients_text" => nil, "unknown_ingredients_n" => nil, "ingredients_n" => nil}

    assert {:ok, _, %{rules: rules}} = read(Map.put(bare, "product_name", "100% papaya"))
    assert :named_plant in rules

    for name <- ["41% papaya", "Papaya 41 %", "Gallette di lenticchie 99,5%", "Mango % 60"] do
      assert :no_ingredients in refused(Map.put(bare, "product_name", name)), name
    end
  end

  test "a cream or two flavours need a list, whatever the vegan tag says" do
    bare = %{
      "ingredients_text" => nil,
      "unknown_ingredients_n" => nil,
      "ingredients_n" => nil,
      "labels_tags" => ["en:vegan"]
    }

    for name <- ["Crema di nocciole", "Crema al pistacchio", "Mandorla mela saraceno"] do
      assert :only_vegan_tag in refused(Map.put(bare, "product_name", name)), name
    end

    for name <- ["Crema 100% arachidi", "Funghi porcini"] do
      assert {:ok, _, %{rules: rules}} = read(Map.put(bare, "product_name", name)), name
      assert :named_plant in rules
    end
  end

  test "a certified mark covers one name, never a different variant" do
    mark = ["en:vegan", "en:european-vegetarian-union-vegan"]
    same = Map.put(unlisted("Triangolini MAIS", mark), "product_name_it", "triangolini mais")
    assert {:ok, %{"ingredients" => ""}, %{rules: [:vegan_mark]}} = read(same)
    assert [:name_variant] = refused(Map.put(same, "product_name_it", "Triangolini riso"))
  end

  test "a brand needs its own source and the claim on that very product" do
    kioene = Map.put(unlisted("Burger agli spinaci", ["en:vegan"]), "brands", "Kioene")
    assert {:ok, _, %{rules: [:vegan_brand], strict: false}} = read(kioene)
    assert [:no_ingredients] = refused(Map.put(kioene, "labels_tags", []))
    assert [:only_vegan_tag] = refused(Map.put(kioene, "brands", "Vemondo"))
    refute ArchiveBrands.source("Kioene", "I'meat green burger")
    assert "https://" <> _ = ArchiveBrands.source("Lidl, Violife")
  end

  test "a name and a panel of different foods refuse the card" do
    change = %{"product_name" => "Fagioli cannellini", "ingredients_text" => "Mele, zucchero"}
    assert [:other_recipe] = refused(change)
  end

  test "an additive of unknown origin needs a vegan claim" do
    change = %{"ingredients_text" => "Ceci, acqua, aromi, E471, sale"}
    assert [:uncertain_additive] = refused(change)
    assert {:ok, _, _} = read(Map.put(change, "labels_tags", ["en:vegan"]))
    assert {:ok, _, _} = read(%{"ingredients_text" => "Ceci, vitamina C"})
  end

  test "salt never blocks the catalogue, an impossible figure does" do
    snack = %{"product_name" => "Patatine fritte", "ingredients_text" => "Mele, olio, sale"}
    values = %{"energy-kcal_100g" => 540, "carbohydrates_100g" => 50, "fat_100g" => 35}
    assert {:ok, _, _} = read(snack, Map.put(values, "salt_100g", 4.5))
    assert [:salt_implausible] = refused(snack, Map.put(values, "salt_100g", 6.8))
  end

  test "missing values are never filled and incoherent tables stay out" do
    assert [:missing_nutrition] = refused(%{}, %{"proteins_100g" => nil})
    assert [:energy] = refused(%{}, %{"energy-kcal_100g" => 90})

    assert {:ok, food, _} = read(%{}, %{"sugars_100g" => 40})
    refute Map.has_key?(food, "sugars")
    assert food["nutrition_note"] =~ "omesso"
  end

  test "fibre counted in the carbohydrates is declared, a table over 100 g is refused" do
    counted = %{
      "energy-kcal_100g" => 160,
      "carbohydrates_100g" => 25,
      "fiber_100g" => 20,
      "fat_100g" => 8
    }

    assert {:ok, %{"carbs" => 25.0} = food, %{rules: rules, strict: false}} = read(%{}, counted)
    assert :fibre_in_carbs in rules
    assert food["nutrition_note"] =~ "anche le fibre"

    nuts = %{
      "energy-kcal_100g" => 603,
      "proteins_100g" => 26.3,
      "carbohydrates_100g" => 23,
      "fat_100g" => 42,
      "fiber_100g" => 14
    }

    assert [:mass] = refused(%{}, nuts)
  end

  test "figures of the cooked food are not those of the dry one" do
    change = %{"product_name" => "Spaghetti", "ingredients_text" => "Farina, acqua"}
    cooked = %{"energy-kcal_100g" => 150, "carbohydrates_100g" => 28, "fat_100g" => 0.7}
    assert [:base_implausible] = refused(change, cooked)
  end

  test "the unit is read, or declared as a deduction, never converted" do
    bare = %{"quantity" => nil, "product_quantity" => nil, "product_quantity_unit" => nil}
    # Rule of the owner, 25/12/2026: with no unit the table is in grams.
    assert {:ok, food, %{rules: rules, strict: true}} = read(bare)
    assert :unit_deduced in rules
    assert %{"unit" => "g", "unit_inferred" => true, "estimated" => true, "pack" => nil} = food

    sauce = Map.merge(bare, %{"product_name" => "Salsa", "ingredients_text" => "Mele, sale"})
    thin = %{"energy-kcal_100g" => 45, "carbohydrates_100g" => 9, "fat_100g" => 0}
    assert [:unit] = refused(sauce, Map.put(thin, "proteins_100g", 2))
  end

  test "the energy and the fat of an oil prove the basis of its table" do
    oil = %{
      "product_name" => "Olio extravergine di oliva",
      "ingredients_text" => "Olio di oliva",
      "quantity" => "1 l",
      "product_quantity" => "1000",
      "product_quantity_unit" => "ml",
      "serving_size" => "10 g"
    }

    none = %{"proteins_100g" => 0, "carbohydrates_100g" => 0, "salt_100g" => 0}
    by_weight = Map.merge(none, %{"energy-kcal_100g" => 900, "fat_100g" => 100})
    by_volume = Map.merge(none, %{"energy-kcal_100g" => 824, "fat_100g" => 91.6})
    between = Map.merge(none, %{"energy-kcal_100g" => 860, "fat_100g" => 95.5})

    assert {:ok, %{"unit" => "g", "pack" => nil}, _} = read(oil, by_weight)
    assert {:ok, %{"unit" => "ml"}, _} = read(oil, by_volume)
    assert [:oil_basis] = refused(oil, between)
  end

  test "coffee, alcohol and supplements are not foods to weigh" do
    assert :infusion in refused(%{"product_name" => "Caffè macinato"})
    assert :alcohol in refused(%{"product_name" => "Birra chiara"})
    assert :supplement in refused(%{"product_name" => "Magnesio in compresse"})
  end

  test "a card refused by hand stays out whatever its content becomes" do
    for code <- ArchiveRefusals.codes(),
        do: assert(:read_and_refused in refused(%{"code" => code}))
  end

  test "the audit records both readings, and only a missing unit can reach the menus" do
    bare =
      Map.merge(@raw, %{
        "quantity" => nil,
        "product_quantity" => nil,
        "product_quantity_unit" => nil
      })

    item =
      Map.merge(card(bare), %{
        "unit" => nil,
        "ingredients" => bare["ingredients_text"],
        "reason" => "Avviso storico.",
        "kcal" => 190,
        "protein" => 8,
        "carbs" => 20,
        "fat" => 8
      })

    code = bare["code"]
    {[food], results} = ArchiveCatalog.audit([item], %{}, %{code => bare}, %{})
    assert %{"unit_inferred" => true, "pack" => nil, "id" => "off-" <> ^code} = food
    assert %{status: status, second: %{rules: [_ | _], before: [_, _]}} = results[code]
    assert status != :catalog
    assert %{role: :patty, eligible: true} = Bands.info(food)
    refute Bands.info(Map.put(food, "manual_only", true)).eligible

    # Any other deduction keeps the food for the diary only.
    fibre =
      update_in(
        bare["nutriments"],
        &Map.merge(&1, %{
          "energy-kcal_100g" => 160,
          "carbohydrates_100g" => 25,
          "fiber_100g" => 20,
          "fat_100g" => 8
        })
      )

    {[food], _} = ArchiveCatalog.audit([item], %{}, %{code => fibre}, %{})
    assert %{"manual_only" => true} = food
    refute Bands.info(food).eligible

    milk = Map.put(bare, "ingredients_text", "Ceci, latte")
    {[], results} = ArchiveCatalog.audit([item], %{}, %{code => milk}, %{})
    assert %{second: %{obstacles: ["animal_ingredient"]}} = results[code]
  end

  test "the liquid of preserved vegetables is never counted as food" do
    beans = %{
      "product_name" => "Olive verdi",
      "ingredients_text" => "Olive, acqua, sale",
      "ingredients_n" => 3
    }

    food = fn quantity, grams ->
      raw =
        Map.merge(@raw, Map.merge(beans, %{"quantity" => quantity, "product_quantity" => grams}))

      raw = Map.put(raw, "labels_tags", ["en:vegan"])
      {[food], _} = ArchiveCatalog.audit([card(raw)], %{}, %{raw["code"] => raw}, %{})
      food
    end

    assert %{"pack" => nil, "weight_basis" => "drained"} = food.("400 g", "400")

    assert %{"pack" => 240, "drained_g" => 240, "net_g" => 400} =
             food.("400 g (240 g sgocciolato)", "400")
  end

  test "the published catalogue keeps recovered cards out of every proposal" do
    foods = "priv/products/off_auto.json" |> File.read!() |> Jason.decode!()
    manual = Enum.filter(foods, & &1["manual_only"])
    assert length(manual) > 2_000

    for food <- manual do
      refute Bands.info(food).eligible
    end

    refused = MapSet.new(ArchiveRefusals.codes(), &("off-" <> &1))
    assert Enum.filter(foods, &(&1["id"] in refused)) == []
  end

  test "a vegan claim read on the package counts for that revision, in the menus too" do
    # Sheet of 24/12/2026: "Prodotto vegano" on the front of the pack.
    {code, %{"revision" => revision}} =
      Enum.find(ArchivePhotos.claims(), fn {_, c} -> c["kind"] == "vegan" end)

    change = %{
      "code" => code,
      "last_modified_t" => revision,
      "product_name" => "Mattonella del giorno",
      "product_name_it" => nil,
      "labels_tags" => ["en:vegan"],
      "ingredients_text" => nil,
      "ingredients_text_it" => nil
    }

    assert {:ok, food, %{strict: true, rules: rules}} = read(change)
    assert :vegan_photo in rules
    assert food["vegan_claim"] == "confezione"
    assert food["evidence"] == "label"
    assert food["nutrition_note"] =~ "Lista degli ingredienti assente"

    # Another revision, a missing tag and an animal ingredient undo the proof.
    assert [:only_vegan_tag] = refused(%{change | "last_modified_t" => revision + 1})
    assert [_ | _] = refused(%{change | "labels_tags" => []})
    assert :animal_ingredient in refused(%{change | "ingredients_text" => "Farina, latte"})
    assert :animal_name in refused(%{change | "product_name" => "Frico con formaggio Montasio"})

    for {code, claim} <- ArchivePhotos.claims() do
      assert is_integer(claim["revision"]) and claim["claim"] =~ ~r/v[eé]g|вега|100% plant/iu
      assert ArchivePhotos.url(code) =~ ~r{^https://images\.openfoodfacts\.org/.+/\S+\.400\.jpg$}
    end
  end

  test "a vegan claim opens the menus only to a food whose whole name is known" do
    card = %{
      "archive" => true,
      "ingredients" => "",
      "unit" => "g",
      "kcal" => 230,
      "protein" => 12,
      "fat" => 10,
      "salt" => 1.0,
      "vegan_claim" => "confezione"
    }

    form = &ArchiveForms.labelled(Map.merge(card, &1))

    for {name, role} <- [
          {"Burger vegano ai peperoni", :patty},
          {"Seitan biologico", :strips},
          {"Affettato vegetale", :slices},
          {"Ragù di soia", :ready_sauce}
        ] do
      assert {^role, _} = form.(%{"name" => name}), name
      refute form.(%{"name" => name, "vegan_claim" => nil}), name
      refute form.(%{"name" => name, "vegan_claim" => "tag"}), name
    end

    assert {:crackers, "taralli"} = form.(%{"name" => "Taralli al finocchio", "kcal" => 450})
    assert {:pasta, "pasta di ceci"} = form.(%{"name" => "Fusilli 100% ceci", "kcal" => 345})
    assert {:drink, "avena"} = form.(%{"name" => "Avena da bere", "unit" => "ml"})

    for name <- [
          "Mattonella del giorno",
          "Pasta e fagioli",
          "Taralli dolci al cioccolato",
          "Seitan e verdure",
          "Preparato per burger"
        ] do
      refute form.(%{"name" => name, "kcal" => 450}), name
    end
  end

  test "a finished food is known by its noun, and its figures confirm it" do
    form = &ArchiveForms.finished(%{"name" => &1, "unit" => "g"})

    for {name, found} <- [
          {"Piadina integrale con olio EVO", {:wrap, "piadina integrale"}},
          {"Gnocchi di patate", {:gnocchi, "gnocchi di patate"}},
          {"Mini Burger con spinaci", {:patty, "burger vegetale"}},
          {"Tofu affumicato bio", {:smoked_tofu, "tofu affumicato"}},
          {"Pistacchio gelato alla soia", {:ice_cream, "gelato al pistacchio"}},
          {"Croissant all'albicocca", {:pastry, "cornetto all’albicocca"}},
          {"Bonelle le gelées", {:candy, "caramelle"}},
          {"Vegan shape shake", {:shake, "shake"}}
        ],
        do: assert(form.(name) == found, name)

    for name <- [
          "Gnocchi al ragù",
          "Gnocchetti sardi",
          "Hamburger rolls",
          "Preparato per gelato",
          "Tortilla chips",
          "Torta veg al tofu",
          "Cornetti di riso",
          "Topping caramello"
        ],
        do: refute(form.(name), name)

    assert ArchiveForms.finished(%{"name" => "Gelato", "unit" => "ml"}) == nil
  end

  test "what the owner asked for can be proposed, each as what it is" do
    foods = Dispensa.Kitchen.catalog("catalog")

    for {code, role} <- [
          {"8056471821011", :wrap},
          {"4056489529743", :tofu},
          {"07861301", :tofu},
          {"8001762011251", :crackers}
        ],
        info = Dispensa.Bands.info(foods["off-" <> code]),
        do: assert(%{role: ^role, eligible: true} = info, code)

    for {name, brand, role} <- [
          {"Gnocchi di patate", "Ciemme", :gnocchi},
          {"Burger-Bio Spinaci", "Despar", :patty},
          {"Pistacchio gelato alla soia", "JoyVeg", :ice_cream},
          {"Vegan shape shake", "Foodspring", :shake}
        ] do
      food =
        Enum.find_value(foods, fn {_, f} -> f["name"] == name && f["brand"] =~ brand && f end)

      assert %{role: ^role, eligible: true} = Dispensa.Bands.info(food), name
    end

    # The card had the salt written as sodium: 4.75 g. The package says 1.91.
    assert %{"salt" => 1.91, "pack" => 300.0} = foods["off-8056471821011"]

    # With no weight on the pack, a burger is served by the dose.
    burger = Enum.find_value(foods, fn {_, f} -> f["name"] == "Burger-Bio Spinaci" && f end)
    assert burger["pack"] == nil
    assert Enum.any?(Dispensa.Plates.sizes(burger, Dispensa.Bands.info(burger)), &(&1 in 70..90))
  end

  test "claimed foods in the menus stay out when a plan avoids an ingredient" do
    foods = Dispensa.Kitchen.catalog("catalog")

    claimed =
      for {id, %{"vegan_claim" => _} = food} <- foods,
          Dispensa.Bands.info(food).eligible,
          do: {id, food}

    assert length(claimed) > 100
    avoided = Dispensa.Plan.containing(foods, ["sedano"])

    for {id, food} <- claimed do
      refute food["manual_only"], id
      assert food["vegan_claim"] in ["nome", "confezione"]
      assert food["ingredients"] == "" and food["evidence"] in ["label", "single"], id
      if food["evidence"] == "label", do: assert(id in avoided, id)
    end
  end

  test "a table read on the photo replaces the whole OFF table and its unit" do
    {code, reading} =
      Enum.find(ArchivePhotos.tables(), fn {_, t} ->
        t["unit"] == "g" and t["values"]["kcal"] > 300 and is_nil(t["values"]["fiber"])
      end)

    raw = %{
      "code" => code,
      "last_modified_t" => reading["revision"],
      "nutriments" => %{"energy-kcal_100g" => 9.0, "fiber_100g" => 44.0}
    }

    {read, unit} = ArchivePhotos.with_table(raw, code)
    assert unit == "g"
    assert read["nutriments"]["energy-kcal_100g"] == reading["values"]["kcal"]
    # A figure missing from the photo stays unknown, it is not taken from OFF.
    refute Map.has_key?(read["nutriments"], "fiber_100g")
    # Another revision could show another package.
    stale = %{raw | "last_modified_t" => reading["revision"] + 1}
    assert ArchivePhotos.with_table(stale, code) == {stale, nil}
  end

  test "every published table read on a photo is legible, complete and confirmed by its kJ" do
    for {code, t} <- ArchivePhotos.tables() do
      v = t["values"]
      assert Enum.all?(~w(kcal protein carbs fat), &is_number(v[&1])), code
      assert t["unit"] in ~w(g ml) and is_integer(t["revision"])
      assert abs(t["kj"] / 4.184 - v["kcal"]) <= max(3, v["kcal"] * 0.03), code
      assert ArchivePhotos.url(code, ArchivePhotos.tables()) =~ "nutrition"
    end
  end

  test "nutrients left out of a reading never come back from Open Food Facts" do
    foods = Dispensa.Kitchen.catalog("catalog")

    closed =
      for {_, %{"nutrition_note" => note, "barcode" => code} = f} <- foods,
          f["archive"],
          Map.has_key?(ArchivePhotos.tables(), code) or note =~ "omesso: nella fonte",
          do: f

    corn_oil = foods["off-8030582000190"]
    assert corn_oil in closed
    refute corn_oil["fiber"]
    assert Enum.any?(closed, &(&1["nutrition_note"] =~ "omesso: nella fonte"))

    for food <- closed do
      cards = %{food["id"] => food}
      assert Enrichment.due(%{foods: cards, enrichment: %{}}, 100) == [], food["id"]

      supplement =
        Map.merge(%{"fiber" => 5.7, "salt" => 1.0, "sugars" => 9.0, "saturated" => 9.0}, food)

      assert Enrichment.merge(cards, %{food["barcode"] => supplement}) == cards, food["id"]
    end
  end

  test "two panels of one product do not vouch for a word, two products do" do
    product = %{
      "ingredients_analysis_tags" => ["en:vegan"],
      "unknown_ingredients_n" => 0,
      "ingredients_text_it" => "Ceci, ingredienteignoto",
      "ingredients_text" => "Chickpeas, ingredienteignoto"
    }

    refute "ingredienteignoto" in ArchiveRecovery.vocabulary(%{"1" => product})
    assert "ingredienteignoto" in ArchiveRecovery.vocabulary(%{"1" => product, "2" => product})
  end

  test "a missing fibre figure never excuses more nutrients than the food weighs" do
    heavy = %{
      "energy-kcal_100g" => 460,
      "proteins_100g" => 15,
      "carbohydrates_100g" => 86,
      "fat_100g" => 4.5,
      "salt_100g" => 0.4
    }

    assert refused(%{}, heavy) == [:mass]
    # The same gap in the energy is accepted when the weight is possible.
    assert {:ok, _, _} =
             read(%{}, %{heavy | "energy-kcal_100g" => 420, "carbohydrates_100g" => 76})

    for {_, %{"archive" => true, "protein" => p, "carbs" => c, "fat" => f} = food} <-
          Dispensa.Kitchen.catalog("catalog"),
        is_nil(food["fiber"]) do
      assert p + c + f + (food["salt"] || 0) <= 105.05, food["id"]
    end
  end

  test "a figure declared as a limit is not a measurement" do
    assert {:ok, %{"salt" => 1.1}, _} = read()

    for modifier <- [%{"salt_modifier" => "<"}, %{"sodium_modifier" => "≤"}] do
      assert {:ok, food, _} = read(%{}, modifier)
      refute Map.has_key?(food, "salt")
    end

    assert {:ok, food, _} = read(%{}, %{"fiber_100g" => 0.5, "fiber_modifier" => "<"})
    refute Map.has_key?(food, "fiber")
    assert refused(%{}, %{"fat_modifier" => "~"}) == [:missing_nutrition]
  end
end
