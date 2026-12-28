defmodule Dispensa.Discovery.PublicProductTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Bands, Kitchen, Kitchens, MenuForms}
  alias Dispensa.Discovery.PublicProduct

  defp sample(overrides \\ %{}) do
    Map.merge(
      %{
        "barcode" => "4006381333931",
        "brand" => "Orto Luna",
        "name" => "Orto Luna Cavatelli di semola di grano duro 500 g",
        "source" => "https://example.test/1",
        "unit" => "g",
        "pack" => 500,
        "ingredients" => "Semola di grano duro, acqua. Può contenere latte.",
        "protein" => 10,
        "carbs" => 53,
        "fat" => 1,
        "kcal" => 266
      },
      overrides
    )
  end

  test "OFF needs a specific mark, matching identity and no conflicts without a panel" do
    row =
      sample(%{
        "name" => "Medaglioni ai legumi",
        "ingredients" => "",
        "kcal" => 248,
        "protein" => 6.3,
        "fat" => 8.3,
        "carbs" => 35
      })

    raw = %{
      "code" => row["barcode"],
      "product_name" => row["name"],
      "ingredients_text" => "",
      "last_modified_t" => 123,
      "labels_tags" => ["en:vegan", "en:veganok"],
      "ingredients_analysis_tags" => ["en:vegan"]
    }

    assert %{stage: :classified, food: %{"vegan_mark" => "VEGANOK", "evidence" => "label"}} =
             PublicProduct.assess_off(row, raw)

    assert :review == PublicProduct.assess(Map.put(row, "vegan_mark", "VEGANOK")).stage

    for changes <- [
          %{"code" => "20685812"},
          %{"product_name" => "Altro"},
          %{"labels_tags" => ["en:vegan"]},
          %{"allergens_tags" => ["en:milk"]},
          %{"ingredients_text_all" => ["uova"]},
          %{"ingredients_analysis_tags" => ["en:non-vegan"]}
        ] do
      assert :review == PublicProduct.assess_off(row, Map.merge(raw, changes)).stage
    end

    assert :review == PublicProduct.assess_off(Map.put(row, "protein", nil), raw).stage
  end

  test "a reviewed photo corrects only the OCR panel for its exact revision" do
    alias Dispensa.Discovery.OffProof
    text = "100% pesca. 100 g AR* suggerimento con latte"

    raw = %{
      "code" => "5060751080114",
      "last_modified_t" => 1_783_532_268,
      "ingredients_text" => text,
      "ingredients_text_all" => [text, "uova"]
    }

    assert OffProof.correct_panel(raw)["ingredients_text_all"] == ["100% pesca", "uova"]
    later = Map.update!(raw, "last_modified_t", &(&1 + 1))
    assert OffProof.correct_panel(later) == later
  end

  test "reviewed panels fill only empty lists and cannot hide a contradictory panel" do
    alias Dispensa.Discovery.OffProof

    raw = %{
      "code" => "8017596141538",
      "last_modified_t" => 1_781_263_461,
      "ingredients_text" => "",
      "ingredients_text_all" => [],
      "labels_tags" => ["en:vegan"],
      "ingredients_analysis_tags" => ["en:vegan"]
    }

    fixed = OffProof.correct_panel(raw)
    assert OffProof.verified_panel?(fixed, fixed["ingredients_text"])
    refute OffProof.verified_panel?(fixed, "farina")
    other = Map.put(raw, "ingredients_text_all", ["uova"])
    assert OffProof.correct_panel(other) == other

    refute OffProof.verified_panel?(
             Map.put(fixed, "allergens_tags", ["en:milk"]),
             fixed["ingredients_text"]
           )
  end

  test "a snack title agrees with a rice cake denomination when the grain is confirmed" do
    row =
      sample(%{
        "name" => "Orto Luna Selezione Risette Snack 100% Riso Bio 130 g",
        "sales_name" => "Gallette di riso",
        "ingredients" =>
          "Riso* 60%, riso integrale* 39%, sale, *Ingredienti da agricoltura biologica. Può contenere latte.",
        "pack" => 130,
        "kcal" => 381,
        "protein" => 7.8,
        "carbs" => 83,
        "fat" => 1.6
      })

    assert %{stage: :classified, food: %{"roles" => [["cakes", _]]}} = PublicProduct.assess(row)

    for change <- [
          %{"ingredients" => ""},
          %{"ingredients" => "Mais, sale"},
          %{"ingredients" => "Riso, latte, sale"},
          %{"name" => "Gallette snack ricoperte di cioccolato"}
        ] do
      refute PublicProduct.assess(Map.merge(row, change)).stage == :classified
    end
  end

  test "legal olive oil descriptions can identify a shop listing with no barcode" do
    row =
      sample(%{
        "dataset" => "mercato",
        "external_id" => "olivo-1",
        "barcode" => nil,
        "name" => "Orto Luna Valleverde Olio Extra Vergine di Oliva 100% Italiano 1 L",
        "sales_name" =>
          "Olio extra vergine di oliva. Olio di oliva di categoria superiore ottenuto direttamente dalle olive e unicamente mediante procedimenti meccanici",
        "ingredients" => "",
        "unit" => "ml",
        "pack" => 1000,
        "kcal" => 824,
        "protein" => 0,
        "carbs" => 0,
        "fat" => 91.6
      })

    assert %{stage: :classified, food: food} = PublicProduct.assess(row)
    assert "public-ref-" <> _ = food["id"]
    assert food["roles"] == [["oil", "olio di oliva"]]
    assert food["evidence"] == "single"
    assert food["pack"] == 1000 and food["barcode"] == nil
    assert food["sales_name"] == row["sales_name"] and food["ingredients"] == ""

    for change <- [
          %{"name" => "Condimento con olio extra vergine"},
          %{"name" => "Olio di semi"},
          %{"ingredients" => "Latte"},
          %{"sales_name" => row["sales_name"] <> " con aroma di limone"}
        ] do
      refute PublicProduct.assess(Map.merge(row, change)).stage == :classified
    end
  end

  test "rice wafers are food and coffee pods are not rice wafers" do
    base =
      sample(%{
        "name" => "Cialde di riso e mais",
        "ingredients" => "Farina di riso 50%, farina di mais 49%, sale marino.",
        "kcal" => 365,
        "carbs" => 80,
        "protein" => 6.8,
        "fat" => 1.4
      })

    assert %{stage: :classified, food: %{"roles" => [["cakes", _]]}} = PublicProduct.assess(base)

    refute PublicProduct.assess(Map.put(base, "name", "Cialde di caffè")).food["roles"] == [
             ["cakes", "gallette"]
           ]
  end

  test "complete panels recognize baking and drink ingredients without admitting conflicts" do
    for ingredients <- [
          "Farina di grano, vino bianco (contiene solfiti), olio di oliva, sale",
          "Farina di frumento, lievito di birra, olio di girasole altoleico, E471",
          "Acqua, sciroppo di glucosio, estratto di tè, aroma naturale di pesca",
          "Mais, zucchero, estratto di malto d’orzo. Può contenere latte.",
          "Semoule de blé dur, eau"
        ] do
      assert PublicProduct.compatible?(ingredients), ingredients
    end

    for other <- ["strutto", "miele", "latte", "estratto misterioso", "grasso", "E120"] do
      refute PublicProduct.compatible?("Farina, olio, lievito di birra, " <> other), other
    end

    refute PublicProduct.compatible?("vino rosso")
  end

  test "public panels distinguish fruit, olives, bread, grains and lemon seasoning" do
    for {name, ingredients, kcal, role} <- [
          {"Passata di frutta", "Lamponi, zucchero, pectina", 225, :jam},
          {"Oliva taggiasca denocciolata", "Oliva taggiasca, acqua, sale", 194, :olives},
          {"Panini soffiati", "Farina di grano tenero, acqua, lievito di birra", 245, :bread},
          {"Orzo per zuppe e insalate", "Ingredienti orzo perlato precotto", 345, :dry_grain}
        ] do
      assert [{^role, _}] =
               Dispensa.Culinary.Label.independent(
                 sample(%{"name" => name, "ingredients" => ingredients, "kcal" => kcal})
               )
    end

    lemon =
      sample(%{
        "name" => "Condimento agrumato",
        "ingredients" => "Succo di limone 99%, conservante: metabisolfito di potassio",
        "unit" => "ml",
        "kcal" => 26,
        "protein" => 0.4,
        "carbs" => 5,
        "fat" => 0.2
      })

    assert %{stage: :classified, food: %{"roles" => [["lemon", _]]}} = PublicProduct.assess(lemon)
  end

  test "the same pulse needs a coherent preparation state, weight and panel" do
    alias Dispensa.Discovery.OffProof
    tags = ~w(en:canned-foods en:canned-chickpeas)

    raw = %{
      "product_name" => "Ceci",
      "product_name_all" => ["Ceci"],
      "last_modified_t" => 1,
      "ingredients_text" => "",
      "ingredients_text_all" => [],
      "generic_name_all" => [],
      "categories_tags" => tags
    }

    assert OffProof.staple_type(raw) == "canned_pulses"

    for extra <- ~w(en:dried-chickpeas en:frozen-foods en:meals) do
      refute OffProof.staple_type(%{raw | "categories_tags" => [extra | tags]})
    end

    refute OffProof.staple_type(
             Map.merge(raw, %{
               "categories_tags" => ["en:wheat-flours"],
               "labels_tags" => ["en:no-gluten"]
             })
           )

    canned =
      sample(%{
        "name" => "Ceci",
        "ingredients" => "",
        "staple_type" => "canned_pulses",
        "pack" => 400,
        "kcal" => 106,
        "carbs" => 15,
        "protein" => 7,
        "fat" => 2
      })

    assert %{
             stage: :classified,
             food: %{
               "roles" => [["legume", _]],
               "weight_basis" => "drained",
               "sale_pack" => 400,
               "pack" => nil,
               "estimated" => true
             }
           } = PublicProduct.assess(canned)

    dry = %{canned | "staple_type" => "dried_pulses"}
    refute :classified == PublicProduct.assess(dry).stage

    assert %{stage: :classified, food: %{"roles" => [["dry_beans", _]], "pack" => 400}} =
             PublicProduct.assess(%{
               dry
               | "protein" => 20,
                 "carbs" => 50,
                 "fat" => 6,
                 "kcal" => 334
             })

    refute :classified == PublicProduct.assess(%{canned | "name" => "Ceci al burro"}).stage
  end

  test "whole nuts require edible quantities and separate salted snacks" do
    row =
      sample(%{
        "name" => "Pistacchi tostati e salati",
        "ingredients" => "",
        "staple_type" => "whole_nuts",
        "kcal" => 566,
        "protein" => 20,
        "carbs" => 9,
        "fat" => 50,
        "salt" => 1
      })

    assert %{stage: :classified, food: food} = PublicProduct.assess(row)
    assert [["savory_nuts", _]] = food["roles"]
    assert food["weight_basis"] == "edible"
    assert food["sale_pack"] == 500
    assert is_nil(food["pack"])
    assert [prep, "Servi."] = Dispensa.Packs.preparation_steps(["Servi."], [food])
    assert prep =~ "gusci"
  end

  test "short names need an explicit type, a matching table and an empty panel" do
    alias Dispensa.Discovery.OffProof
    tags = ~w(en:durum-wheat-pasta en:dry-pastas)

    raw = %{
      "product_name" => "Fusilli",
      "product_name_all" => ["Fusilli"],
      "last_modified_t" => 1,
      "ingredients_text" => "",
      "ingredients_text_all" => [],
      "generic_name_all" => [],
      "categories_tags" => tags
    }

    assert OffProof.staple_type(raw) == "dry_durum_pasta"

    for overrides <- [
          %{"categories_tags" => ["en:dry-pastas"]},
          %{"categories_tags" => ["en:durum-wheat-pasta"]},
          %{"categories_tags" => ["en:durum-wheat-pasta-with-egg" | tags]},
          %{"labels_tags" => ["en:no-gluten"]},
          %{"allergens_tags" => ["en:milk"]},
          %{"ingredients_text_all" => ["Uova"]},
          %{"product_name_all" => ["Fusilli", "Pasta fresca"]}
        ] do
      refute OffProof.staple_type(Map.merge(raw, overrides))
    end

    pasta =
      sample(%{
        "name" => "Fusilli",
        "ingredients" => "",
        "kcal" => 354,
        "protein" => 13,
        "carbs" => 71,
        "fat" => 1.5
      })

    refute PublicProduct.assess(pasta).stage == :classified
    typed = Map.put(pasta, "staple_type", OffProof.staple_type(raw))

    assert %{
             stage: :classified,
             food: %{"gluten" => true, "ingredients" => "", "roles" => [["pasta", _]]}
           } = PublicProduct.assess(typed)

    for change <- [
          %{"name" => "Fusilli al pesto"},
          %{"ingredients" => "Uova"},
          %{"ingredients_n" => 3},
          %{"personal" => true},
          %{"fat" => 4},
          %{"kcal" => 310},
          %{"protein" => nil},
          %{"unit" => "ml"}
        ] do
      refute PublicProduct.assess(Map.merge(typed, change)).stage == :classified
    end
  end

  test "oil units must agree with the table and whole rice needs the longer method" do
    oil =
      sample(%{
        "name" => "Olio EVO",
        "staple_type" => "olive_oil",
        "ingredients" => "",
        "unit" => "ml",
        "kcal" => 828,
        "protein" => 0,
        "carbs" => 0,
        "fat" => 92
      })

    assert :classified == PublicProduct.assess(oil).stage
    refute :classified == PublicProduct.assess(Map.put(oil, "unit", "g")).stage

    rice =
      sample(%{
        "name" => "Riso Venere",
        "staple_type" => "rice",
        "ingredients" => "",
        "kcal" => 355,
        "protein" => 8,
        "fat" => 2,
        "carbs" => 76
      })

    assert %{stage: :classified, food: %{"roles" => [["slow_grain", _]]}} =
             PublicProduct.assess(rice)
  end

  test "precise denominations without a panel still need a consistent table and no conflicting evidence" do
    for {name, role, e, p, c, f} <- [
          {"Gallette di farro", "cakes", 347, 11, 67, 2.5},
          {"Pasta di semola di grano duro", "pasta", 350, 12, 72, 1.5},
          {"Passata di pomodoro", "sauce", 28, 1, 5, 0.2}
        ] do
      row =
        sample(%{
          "name" => name,
          "ingredients" => "",
          "kcal" => e,
          "protein" => p,
          "carbs" => c,
          "fat" => f
        })

      assert %{stage: :classified, food: %{"roles" => [[^role, _] | _]}} =
               PublicProduct.assess(row)

      for change <- [
            %{"name" => name <> " con uova"},
            %{"ingredients" => "latte"},
            %{"allergens" => "latte"},
            %{"protein" => nil},
            %{"ingredients_n" => 4},
            %{"personal" => true}
          ] do
        assert PublicProduct.assess(Map.merge(row, change)).stage == :review
      end
    end
  end

  test "dried tomato panel identifies the preparation behind a generic title" do
    row =
      sample(%{
        "name" => "Pomodori del sole",
        "ingredients" => "Pomodori secchi, sale, E330",
        "kcal" => 171,
        "protein" => 10.7,
        "carbs" => 30,
        "fat" => 0.9,
        "salt" => 22.7
      })

    assert %{stage: :classified, food: %{"roles" => [["sundried_tomato", _] | _]}} =
             PublicProduct.assess(row)

    assert PublicProduct.assess(Map.put(row, "ingredients", "Pomodori secchi, acciughe")).stage ==
             :review
  end

  test "a French bakery panel stays intact and animal ingredients still block it" do
    panel =
      "Farine de blé, huile d'olive 12,8%, huile de palme, lévure de bière, ciboulette 2,2%, sel, farine de blé malté. Peut contenir graines de sesame, soja"

    assert PublicProduct.compatible?(panel)
    refute PublicProduct.compatible?("Farine de blé, beurre, sel")
    refute PublicProduct.compatible?("Farine de blé, lait, sel")
  end

  test "salted tomatoes use a small garnish in both engines" do
    food = %{"salt" => 22.7}
    assert Dispensa.Portions.base(:sundried_tomato, food, 25) == 8

    refute Dispensa.Portions.whole_pack(%{
             "menu_form" => true,
             "roles" => [["sundried_tomato", "pomodori secchi"]],
             "pack" => 250,
             "kcal" => 171
           })

    assert Dispensa.Plates.sizes(food, %{
             role: :sundried_tomato,
             label: "pomodori secchi",
             piece: nil,
             band: "U"
           }) == [8]

    assert Dispensa.Portions.base(:sundried_tomato, %{}, 25) == 25
  end

  defp sugar do
    sample(%{
      "name" => "Orto Luna Zucchero di canna 1 kg",
      "ingredients" => "",
      "kcal" => 400,
      "carbs" => 100,
      "fat" => 0,
      "protein" => 0,
      "pack" => 1000
    })
  end

  test "the sales description distinguishes an extruded snack from a spread" do
    row =
      sample(%{
        "name" => "Snack peanut butter",
        "sales_name" => "Cornetti di mais con crema di arachidi - prodotto estruso",
        "ingredients" => "Farina di mais 60%, burro di arachidi 30%, olio di girasole, sale",
        "kcal" => 495,
        "fat" => 25,
        "protein" => 15,
        "carbs" => 52
      })

    assert %{stage: :classified, food: %{"roles" => [["chips", _]]}} = PublicProduct.assess(row)
  end

  test "retail defaults preserve unknown nutrition and local identities" do
    row =
      Map.merge(sugar(), %{
        "barcode" => nil,
        "external_id" => "ABC",
        "dataset" => "fresh",
        "store" => "Amazon Fresh",
        "nutrition_issue" => "missing_table",
        "unit_inferred" => true,
        "kcal" => nil,
        "protein" => nil,
        "carbs" => nil,
        "fat" => nil,
        "storage" => "frozen",
        "storage_estimated" => true
      })

    fresh = PublicProduct.assess(row)
    other = PublicProduct.assess(%{row | "dataset" => "eurospin", "store" => "Eurospin"})
    assert fresh.food["id"] != other.food["id"]
    assert :nutrition in fresh.reasons
    assert fresh.observation["unit_inferred"]
    assert fresh.observation["storage"] == "frozen"
    assert fresh.observation["storage_estimated"]
    assert is_nil(fresh.food["protein"])
  end

  test "a supplier's sales description resolves an opaque title without changing it" do
    row =
      Map.merge(sugar(), %{
        "name" => "Le Perle 1 kg",
        "sales_name" => "Zucchero semolato",
        "ingredients" => nil
      })

    assert %{stage: :classified, food: f, observation: obs} = PublicProduct.assess(row)
    assert f["name"] == row["name"] and f["sales_name"] == obs["sales_name"]
    assert f["ingredients"] == "" and f["evidence"] == "single"
    assert Bands.info(f).role == :sugar

    for change <- [
          %{"name" => "Biscotto allo zucchero"},
          %{"name" => "Riso basmati"},
          %{"ingredients_n" => 2},
          %{"ingredients" => "Zucchero, latte"},
          %{"sales_name" => "Zucchero con miele"},
          %{"sales_name" => "Zucchero per cani"},
          %{"sales_name" => "Preparato con zucchero"}
        ] do
      assert PublicProduct.assess(Map.merge(row, change)).stage == :review, inspect(change)
    end

    pasta = sample(%{"name" => "I Ricci", "sales_name" => "Cavatelli freschi di grano duro"})

    assert %{stage: :classified, food: %{"roles" => [["fresh_pasta", _]]}} =
             PublicProduct.assess(pasta)
  end

  test "processing and composition together determine a usable form without an ingredient list" do
    for {sale, role, kcal, protein, carbs, fat} <- [
          {"Ceci secchi", :dry_beans, 340, 20, 50, 6},
          {"Ceci cotti al vapore", :legume, 130, 7, 21, 2},
          {"Fiocchi d’avena integrali sottili", :oats, 370, 14, 61, 7},
          {"Mandorle pelate tostate", :nuts, 600, 20, 9, 54},
          {"Semi di zucca sgusciati tostati", :seeds, 570, 30, 10, 46},
          {"Fragole liofilizzate", :dried_fruit, 320, 5, 70, 2},
          {"Cocco in scaglie", :coconut, 650, 7, 10, 65},
          {"Cicoria solubile", :soluble, 330, 4, 70, 1}
        ] do
      row =
        sample(%{
          "name" => "Le Delizie",
          "sales_name" => sale,
          "ingredients" => "",
          "kcal" => kcal,
          "protein" => protein,
          "fat" => fat,
          "carbs" => carbs
        })

      result = PublicProduct.assess(row)
      assert result.stage == :classified, inspect({sale, result})
      assert %{eligible: true, role: ^role} = Bands.info(result.food)

      if role == :legume,
        do: assert(result.food["sale_pack"] == 500 and is_nil(result.food["pack"]))
    end

    for {sale, k} <- [{"Ceci secchi", 130}, {"Ceci al vapore", 340}] do
      row =
        sample(%{"name" => "Le Delizie", "sales_name" => sale, "ingredients" => "", "kcal" => k})

      assert :nutrition in PublicProduct.assess(row).reasons
    end
  end

  test "a simple food requires neither a shop, tag nor transcribed ingredients in any channel" do
    alias Dispensa.Discovery.Screen

    for name <- ["Zucchero", "Zucchero semolato", sugar()["name"]] do
      row = Map.put(sugar(), "name", name)

      assert %{
               stage: :classified,
               food: %{"evidence" => "single", "ingredients" => "", "roles" => [["sugar", _]]}
             } = PublicProduct.assess(Map.delete(row, "ingredients"))

      assert {:ok, %{"evidence" => "single"}} = Screen.admit(row)

      assert {:ok, %{"evidence" => "single"}} =
               Screen.admit_link(Map.delete(row, "barcode"), "ingredients")
    end

    for change <- [
          %{"name" => "Zucchero filato"},
          %{"ingredients_n" => 2},
          %{"name" => "Biscotto con zucchero"},
          %{"ingredients" => "Zucchero, latte"},
          %{"allergens" => "Contiene uova"},
          %{"ingredients" => ["latte"]},
          %{"protein" => nil},
          %{"nutrition_basis" => "serving"},
          %{"nutrition_basis" => "100ml"},
          %{"receipt_confirmation" => true}
        ] do
      assert PublicProduct.assess(Map.merge(sugar(), change)).stage == :review
    end
  end

  test "source-only identities stay distinct and never substitute for a malformed GTIN" do
    row = Map.merge(sugar(), %{"barcode" => nil, "external_id" => 42, "dataset" => "one"})
    assert %{stage: :classified, food: first} = PublicProduct.assess(row)

    assert %{stage: :classified, food: second} =
             PublicProduct.assess(Map.put(row, "dataset", "two"))

    assert first["barcode"] == nil
    assert first["id"] != second["id"]
    assert first["roles"] == second["roles"]
    assert :identity in PublicProduct.assess(Map.put(row, "barcode", "12345671")).reasons
    assert :identity in PublicProduct.assess(Map.delete(row, "dataset")).reasons
  end

  test "a missing nutrition panel does not turn a single food into an unknown ingredient" do
    row = Map.drop(sugar(), ~w(kcal carbs fat protein))
    assert %{stage: :review, reasons: [:nutrition], food: food} = PublicProduct.assess(row)
    assert food["evidence"] == "single"
    assert is_nil(food["fat"])
  end

  test "offers keep provenance, precision and the distinction between absent, free and unavailable" do
    one = PublicProduct.assess(sugar())
    assert one.observation["offers"] == []

    offers = [
      %{
        "store" => "A",
        "geographic_context" => "Nord",
        "collection_date" => "2026-01-10",
        "price" => "1.20",
        "unit_price" => "2.405",
        "price_unit" => "kg",
        "out_of_stock" => false
      },
      %{"store" => "B", "price" => 0, "list_price" => 2, "promotion" => "omaggio"},
      %{"store" => "A", "price" => -1, "out_of_stock" => true}
    ]

    many =
      PublicProduct.assess(
        Map.merge(sugar(), %{
          "offers" => offers,
          "currency" => "EUR",
          "external_id" => "x1",
          "dataset" => "A",
          "private_note" => "ignore"
        })
      )

    assert many.food == one.food
    assert %{"external_id" => "x1", "offers" => [a, b, c]} = many.observation
    assert a == Map.put(hd(offers), "currency", "EUR")
    assert b["price"] == "0" and b["list_price"] == "2"
    assert c["out_of_stock"] and not Map.has_key?(c, "price")
    refute Map.has_key?(many.observation, "private_note")

    assert [%{"price" => "1.49"}] =
             PublicProduct.assess(Map.put(sugar(), "price", 1.49)).observation["offers"]
  end

  test "an unseen branded public label and a second source give the same culinary decision and a real dish" do
    first = sample()

    second =
      sample(%{
        "name" => "Cavatelli di semola di grano duro",
        "brand" => "",
        "source" => "https://other.example.test/pasta",
        "barcode" => "12345670"
      })

    for f <- [first, second] do
      assert %{stage: :classified, food: food} = PublicProduct.assess(f)
      assert food["name"] == f["name"]
      assert food["ingredients"] == f["ingredients"]
      refute Map.has_key?(food, "off_categories")
      assert %{eligible: true, role: :fresh_pasta} = Bands.info(food)
      assert MenuForms.apply_to(food) == food
      id = food["id"]
      day = ~D[2027-01-11]
      foods = Map.put(Kitchen.catalog("catalog"), id, food)
      kitchen = Kitchens.planned(Kitchen.initial(), %{"stores" => [], "favour" => []}, day)

      ideas =
        Kitchen.ideas(kitchen, "2027-01-11", "0-dinner", foods, Kitchen.catalog("recipes"), day,
          with: [MapSet.new([id])],
          same: true,
          minutes: :any,
          count: 10
        )

      assert Enum.any?(ideas, fn idea ->
               q = Kitchen.items(idea.meal, %{idea.recipe["id"] => idea.recipe})[id]
               is_number(q) and q > 0 and idea.recipe["steps"] != []
             end)

      refute Map.has_key?(Kitchen.catalog("catalog"), id)
    end
  end

  test "only an unambiguous whole title and matching composition establish a single ingredient" do
    f =
      sample(%{
        "name" => "Orto Luna Farina di grano tenero tipo 00 1 kg",
        "ingredients" => "Può contenere latte",
        "kcal" => 345,
        "carbs" => 73
      })

    assert %{
             stage: :classified,
             food: %{"evidence" => "single", "roles" => [["flour", _]]} = food
           } = PublicProduct.assess(f)

    assert food["ingredients"] == f["ingredients"]

    for change <- [
          %{"name" => "Preparato con farina di grano tenero"},
          %{"ingredients" => "Farina e ingrediente misterioso"},
          %{"kcal" => 60, "carbs" => 3}
        ] do
      assert PublicProduct.assess(Map.merge(f, change)).stage == :review
    end
  end

  test "aisle, incoming roles, nutrition or a claim cannot override evidence or manual holds" do
    for {fields, reason} <- [
          {%{
             "menus" => ["vegetariano-e-vegano"],
             "ingredients" => "ingrediente sconosciuto",
             "roles" => [["tofu", "tofu"]]
           }, :ingredients},
          {%{"name" => "Pasta vegana", "ingredients" => "Semola di grano duro, uovo"}, :animal},
          {%{"allergens" => "Potrebbe contenere: Soia; Contiene: Latte"}, :animal},
          {%{"allergens" => "Contiene : Uova Potrebbe contenere : Soia"}, :animal},
          {%{"barcode" => "12345671"}, :identity},
          {%{"nutrition_issue" => "prepared_basis"}, :nutrition},
          {%{"name" => "Omogeneizzato di piselli"}, :destination},
          {%{"fat" => nil}, :nutrition},
          {%{"id" => "my-a"}, :protected},
          {%{"manual_only" => true}, :protected}
        ] do
      assert %{stage: :review, reasons: reasons, food: f} = PublicProduct.assess(sample(fields))
      assert reason in reasons
      assert MenuForms.apply_to(f)["manual_only"]
    end

    refute PublicProduct.animal_allergen?(
             "Contiene : Soia Potrebbe contenere : Latte Non contiene : Uova"
           )

    assert PublicProduct.compatible?(
             "Ceci, acqua, sale, aromi naturali, E471. Può contenere latte"
           )

    refute PublicProduct.compatible?("Ceci, acqua, sale, aromi naturali, E471, latte")
  end

  test "unknown basis is not a missing unit. Gram fallback remains an estimate" do
    f = sample(%{"unit" => nil})
    result = PublicProduct.assess(f)
    assert result.food["estimated"] and result.food["unit"] == "g"
    refute result.food["pack"]

    assert :nutrition in PublicProduct.assess(Map.put(f, "nutrition_issue", "unknown_basis")).reasons
  end

  test "only a new discovery can separate a jar's sale weight from its drained weight" do
    f =
      sample(%{
        "id" => "source-jar",
        "name" => "Ceci",
        "ingredients" => "Ceci, acqua e sale",
        "discovered" => true,
        "pack" => 250.0,
        "protein" => 6,
        "carbs" => 17,
        "fat" => 2,
        "kcal" => 120
      })

    # A stored card may already have stock measured on its original basis.
    assert MenuForms.discovered(f) == f

    assert %{"sale_pack" => 250.0, "pack" => nil, "weight_basis" => "drained"} =
             fresh = MenuForms.new_discovery(f)

    assert MenuForms.discovered(fresh) == fresh
    assert MenuForms.new_discovery(fresh) == fresh
    assert Dispensa.Discovery.Screen.tokens(fresh) == Dispensa.Discovery.Screen.tokens(f)
  end

  test "an admitted discovery keeps its identity and classification on repeated reads" do
    f = sample(%{"id" => "source-25", "discovered" => true})

    assert %{"id" => "source-25", "roles" => [["fresh_pasta", _]]} =
             found = MenuForms.discovered(f)

    assert MenuForms.discovered(found) == found

    for change <- [
          %{"id" => "my-25"},
          %{"manual_only" => true},
          %{"duplicate_of" => "other"},
          %{"discovered" => false}
        ] do
      protected = Map.merge(f, change)
      assert MenuForms.discovered(protected) == protected
    end
  end
end
