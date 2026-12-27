defmodule Dispensa.Discovery.RetailTest do
  use ExUnit.Case, async: true
  alias Dispensa.Discovery.{Retail, PublicProduct}
  alias Dispensa.{Catalog, Planner, Stores}

  test "tomato preserves require a specific aisle, not the parent or a shared prefix" do
    title = "Orti Polpa fine di Sicilia 400 g"
    row = %{"brand" => "Orti", "category" => "Passate e sughi / Polpe e pelati"}
    assert classify(title, "", row) == :simple
    assert classify("Passata rustica", "", %{"category" => "Passate e concentrati"}) == :simple
    assert classify(title, "", %{row | "category" => "Polpe e pelati / Sughi pronti"}) == :unknown
    refute classify("Polpa cappasanta atlantica", "", row) in [:simple, :approved]
    refute classify(title, "Polpa, latte", row) in [:simple, :panel, :approved]
  end

  test "legal descriptions identify simple foods across datasets without depending on macros" do
    nuts = %{"sales_name" => "Frutta secca in guscio di gran qualità"}
    assert classify("Gran misto", "Può contenere tracce di latte", nuts) == :simple
    assert classify("Mix", "", %{"sales_name" => "Arachidi tostate con guscio"}) == :simple

    assert classify("Sale viola", "", %{
             "sales_name" => "Sale alimentare estratto in montagna, non trattato"
           }) == :simple

    assert classify("Patate gialle", "", %{"sales_name" => "Patate da consumo pasta gialla"}) in [
             :approved,
             :simple
           ]

    assert classify("Infuso", "Malva 85%, verbena odorosa") == :panel
    refute classify("Infuso", "Malva, miele") in [:approved, :panel, :simple]

    refute classify("Gran misto", "", Map.put(nuts, "category", "Gelati / Stecchi")) in [
             :simple,
             :approved
           ]

    refute classify("Gran misto", "Siero di latte", nuts) in [:simple, :panel, :approved]
    refute classify("Gran misto", "", Map.put(nuts, "personal", true)) in [:simple, :approved]
  end

  test "simple titles are portable to OFF but compound foods and conflicting categories are not" do
    alias Dispensa.Discovery.StapleEvidence

    for title <- [
          "Frutta secca",
          "Passata di pomodoro",
          "Fiocchi di avena",
          "Semi di lino",
          "Aceto di riso"
        ] do
      assert StapleEvidence.off_staple?(%{"product_name" => title})

      refute StapleEvidence.off_staple?(%{
               "product_name" => title,
               "categories_tags" => ["en:ice-creams"]
             })

      refute StapleEvidence.off_staple?(%{
               "product_name" => title,
               "generic_name_all" => ["Barretta ricoperta"]
             })
    end

    for title <- [
          "Frutta secca pralinata",
          "Arachidi al miele",
          "Polpa di granchio",
          "Riso alla cantonese",
          "Tisana al latte"
        ] do
      refute StapleEvidence.whole_food?(title)
    end

    assert classify("Bicarbonato di sodio", "Carbonato acido di sodio E500ii", %{
             "category" => "Dispensa / Preparati in polvere"
           }) == :panel
  end

  test "suspect tables stay distinct from food identity" do
    alias Dispensa.Discovery.StapleEvidence
    refute StapleEvidence.off_staple?(%{"product_name" => "Fragole"})

    assert StapleEvidence.off_staple?(%{
             "product_name" => "Fragole",
             "categories_tags" => ["en:frozen-fruits"]
           })

    assert StapleEvidence.suspect_table?(%{"name" => "Riso Arborio", "fat" => 22, "kcal" => 224})

    assert StapleEvidence.suspect_table?(%{
             "name" => "Passata di pomodoro",
             "fat" => 2,
             "kcal" => 260
           })

    refute StapleEvidence.suspect_table?(%{
             "name" => "Polpa di avocado",
             "fat" => 15,
             "kcal" => 160
           })

    refute StapleEvidence.off_staple?(%{
             "product_name" => "Riso Arborio",
             "code" => "9780000000000"
           })
  end

  test "flavours of composite foods cannot stand in for their composition" do
    assert Retail.ambiguous_staple?("Pistacchio", ["en:frozen-desserts"])
    assert Retail.ambiguous_staple?("Asparagi", ["en:stuffed-pastas"])
    assert Retail.ambiguous_staple?("Rosmarino", ["en:salty-snacks"])
    refute Retail.ambiguous_staple?("Pistacchi salati", ["en:salty-snacks"])
    refute Retail.ambiguous_staple?("Pere allo sciroppo", ["en:desserts", "en:fruits-in-syrup"])
    assert classify("Insalata capricciosa", "") == :unknown
    assert classify("Insalata Grana DOP e olive", "") == :animal
    assert Dispensa.Barcode.blocked?("colorante: acido carminico")
    refute Dispensa.Barcode.blocked?("Farina a grana grossa")
  end

  test "a retailer composition or declaration has priority over OFF" do
    assert Retail.retailer_panel?(%{
             "ingredients" => "Farina di grano, sale. Può contenere latte"
           })

    assert Retail.retailer_panel?(%{"vegan_statement" => "Adatto ai vegani"})
    refute Retail.retailer_panel?(%{"ingredients" => "Vedere etichetta"})
    refute Retail.retailer_panel?(%{"ingredients" => " "})
    refute Retail.retailer_panel?(%{"ingredients" => "Può contenere tracce di latte."})
  end

  test "a GTIN alone cannot transfer a recipe or an animal verdict between flavours" do
    row = %{
      "name" => "Vellutata zucca e carote",
      "brand" => "Esempio 620g",
      "barcode" => "4006381333931"
    }

    off = %{
      "code" => row["barcode"],
      "brands" => "Orti, Esempio",
      "product_name" => "Vellutata con zucche e carote",
      "ingredients_text" => "Acqua, zucca, carote, latte scremato"
    }

    assert Retail.off_exclusion([row], off) == :off_animal

    assert Retail.off_exclusion([row], %{off | "product_name" => "Vellutata di patate"}) ==
             :identity_conflict

    assert Retail.off_exclusion([row], %{off | "brands" => "Diverso"}) == :identity_conflict
    refute Retail.off_exclusion([row, Map.put(row, "ingredients", "Acqua, zucca, carote")], off)

    trace =
      Map.merge(off, %{
        "ingredients_text" => "Acqua, zucca, carote, sale. Può contenere latte e uova.",
        "ingredients_analysis_tags" => ["en:non-vegan"],
        "allergens_tags" => ["en:milk", "en:eggs"]
      })

    refute Retail.off_exclusion([row], trace)
    assert Retail.corroborated_panel(row, trace)["ingredients"] == trace["ingredients_text"]
    refute Retail.corroborated_panel(row, %{trace | "allergens_tags" => ["en:fish"]})
    refute Retail.corroborated_panel(Map.put(row, "ingredients", "Acqua, zucca, carote"), trace)
  end

  test "vegan categories confirm eligibility independently of the size of one piece" do
    row = %{
      "name" => "Burger cavolo/quinoa",
      "barcode" => "4006381333931",
      "brand" => "Orti",
      "quantity" => "2 X 1 g",
      "pack" => 2,
      "unit" => "g",
      "source" => "https://example.test/burger-125-g-x-2-orti"
    }

    off = %{
      "code" => row["barcode"],
      "product_name" => "Burger cavolo quinoa",
      "brands" => "Orti",
      "categories_tags" => ["en:vegan-patties"],
      "product_quantity" => "125",
      "product_quantity_unit" => "g"
    }

    assert Retail.corroborated_panel(row, off)["pack"] == 250
    assert Retail.corroborated_panel(%{row | "pack" => 300}, off)["pack"] == 300
    refute Retail.corroborated_panel(row, %{off | "categories_tags" => ["en:vegetarian-patties"]})

    refute Retail.corroborated_panel(
             row,
             Map.put(off, "ingredients_text", "Uova, cavolo, quinoa")
           )
  end

  test "a cereal qualifier ends before the next ingredient" do
    for animal <- ["strutto", "uova", "latte in polvere", "burro"] do
      assert classify("Focaccia", "Farina di avena senza glutine, #{animal}, sale") == :animal
    end

    refute Dispensa.Discovery.ArchiveRecovery.animal?("Senza glutine, latte e uova")

    refute Dispensa.Discovery.ArchiveRecovery.animal?(
             "Farina di avena senza glutine, burro di cacao, può contenere latte"
           )
  end

  test "a matching plant ingredient supports missing tags but a title alone is insufficient" do
    assert Retail.matching_staple?("Susine bio", "SUSINE")
    assert Retail.matching_staple?("Chiodi di garofano interi", "Chiodi di garofano")
    assert Retail.matching_staple?("Sciroppo d'acero", "100% Sciroppo d'acero. Origine: Canada.")
    refute Retail.matching_staple?("Pura cellulosa", "Pura cellulosa")
    refute Retail.matching_staple?("Susine", "Susine, miele")
    refute Retail.matching_staple?("Susine", "Mele")
  end

  defp classify(name, text, extra \\ %{}) do
    row =
      Map.merge(
        %{
          "dataset" => "test",
          "external_id" => "one",
          "store" => "Tigros",
          "source" => "https://example.test/1",
          "name" => name,
          "ingredients" => text,
          "unit" => "g",
          "nutrition_issue" => "missing_table"
        },
        extra
      )

    Retail.evidence(row, PublicProduct.assess(row))
  end

  test "catalogue evidence survives absent macros without weakening animal and destination checks" do
    assert classify("Ceci", "Ceci, acqua, sale. Può contenere latte.") == :panel
    assert classify("Zucchero di canna", "") == :simple
    assert classify("Pita", "Farina di grano, acqua, sale, aromi, E471") == :panel
    assert classify("Pizza speciale", "") == :unknown
    assert classify("Tagliatelle ai funghi porcini", "") == :unknown
    assert classify("Rosmarino in vaso", "") == :destination
    assert classify("Indivia riccia", "Calibro: 200 g") == :simple

    for {name, ingredients} <- [
          {"Biscotti", "Farina, uova, zucchero"},
          {"Filetti di platessa", "Platessa, farina"},
          {"Frollini", "Farina, strutto"},
          {"Insalata russa", ""},
          {"Panettone ai lamponi", ""}
        ] do
      refute classify(name, ingredients) in [:simple, :approved, :panel, :claim]
    end

    assert classify("Gel", "Acqua, zucchero", %{"category" => "Cura persona / Corpo"}) ==
             :destination

    assert classify("Ceci", "Ceci", %{"personal" => true}) == :protected
  end

  defp decide_store(row) do
    row = Retail.normalize(row)
    Retail.classify(row, PublicProduct.assess_retail(row))
  end

  test "a drained table can feed a recipe but the jar cannot stand for its edible contents" do
    peas = %{
      "name" => "Piselli finissimi",
      "sales_name" => "Piselli finissimi sottovuoto",
      "dataset" => "merchant",
      "external_id" => "peas",
      "store" => "Tigros",
      "source" => "https://example.test/peas",
      "ingredients" => "Piselli; Acqua; Sale; Aroma naturale",
      "nutrition_issue" => "drained_basis",
      "unit" => "g",
      "pack" => 400,
      "kcal" => 71,
      "protein" => 5.6,
      "carbs" => 7,
      "fat" => 0.9
    }

    assert %{stage: :classified, attempted: [:legume | _], food: food} = decide_store(peas)
    assert food["weight_basis"] == "drained"
    assert is_nil(food["pack"])
    assert food["kcal"] == 71
    refute food["estimated"]
    assert food["nutrition_note"] =~ "sgocciolato"
    assert Dispensa.MenuForms.apply_to(food) == food

    for bad <- [
          %{"unit" => "ml"},
          %{"kcal" => nil},
          %{"carbs" => 99},
          %{"personal" => true},
          %{"ingredients" => "Piselli, prosciutto, sale"},
          %{"nutrition_issue" => "prepared_basis"},
          %{"nutrition_issue" => "ambiguous"},
          %{"ingredients_checked" => false},
          %{"nutrition_checked" => false},
          %{"name" => "Pane", "sales_name" => "", "ingredients" => "Farina, acqua, sale"}
        ] do
      refute decide_store(Map.merge(peas, bad)).stage == :classified
    end
  end

  test "the source can describe a staple without inventing its ingredients, pack or GTIN" do
    row = %{
      "dataset" => "merchant",
      "external_id" => "apples",
      "name" => "Mele Red Delicious",
      "unit" => "g",
      "store" => "Tigros",
      "source" => "https://example.test/apples",
      "category" => "Frutta e verdura / Mele",
      "pack" => 700,
      "ingredients" => "",
      "nutrition_issue" => "missing_table"
    }

    base = Map.new(Jason.decode!(File.read!("priv/catalog.json")), &{&1["id"], &1})
    estimated = Dispensa.Discovery.RetailStaples.estimate(row, base)
    assert estimated == Dispensa.Discovery.RetailStaples.estimate(estimated, base)
    assert %{stage: :classified, food: food} = decide_store(estimated)
    assert food["estimated"] == true
    assert food["weight_basis"] == "edible"
    assert food["nutrition_source"] == "mela"
    assert food["sale_pack"] == 700 and is_nil(food["pack"])
    assert food["ingredients"] == "" and is_nil(food["barcode"])
    assert Dispensa.Discovery.Screen.unlisted?(food)
  end

  test "claims and factory warnings do not remove actual animal ingredients" do
    alias Dispensa.Discovery.ArchiveRecovery

    for notice <- [
          "Fabbricato in uno stabilimento che utilizza latte",
          "Senza gelatina",
          "Senza latte derivati del latte e glutine; Naturalmente senza lattosio"
        ] do
      refute ArchiveRecovery.animal?("Zucchero; Pectina; " <> notice)
      assert ArchiveRecovery.animal?("Zucchero; Latte; " <> notice)
      assert ArchiveRecovery.animal?(notice <> "; Strutto")
    end

    assert ArchiveRecovery.animal?("Zucchero; gelatina animale")
  end

  test "sauces, uncooked bases and preserved foods keep the appropriate preparation" do
    row = %{
      "dataset" => "merchant",
      "external_id" => "42",
      "unit" => "g",
      "store" => "Tigros",
      "source" => "https://example.test/42",
      "pack" => 300
    }

    for {title, ingredients, kcal, protein, carbs, fat, role, basis} <- [
          {"Salsa tahini", "Acqua; Tahini 25% (pasta di sesamo); Sale; Rosmarino", 150, 4, 6, 14,
           :dip, nil},
          {"Base per focaccia", "Farina di grano tenero, acqua, lievito, olio di oliva, sale",
           293, 7, 42, 9, :pizza_dough, nil},
          {"Macedonia tropicale in succo",
           "Frutta in proporzione variabile (ananas, pesche, pere); Succo di ananas", 54, 0, 13,
           0, :fruit, "drained"},
          {"Pomodori secchi",
           "Pomodori secchi 50%, olio di semi di girasole, aceto di vino, acqua, sale", 193, 3, 7,
           16, :sundried_tomato, "drained"}
        ] do
      item =
        Map.merge(row, %{
          "name" => title,
          "ingredients" => ingredients,
          "kcal" => kcal,
          "protein" => protein,
          "carbs" => carbs,
          "fat" => fat
        })

      assert %{stage: :classified, attempted: [^role | _], food: f} = decide_store(item)
      assert f["weight_basis"] == basis
      if basis == "drained", do: assert(is_nil(f["pack"]))
    end
  end

  test "storage distinguishes the freezer from a short fridge limit after thawing" do
    row = %{
      "name" => "Burger di verdure surgelati",
      "storage" => "unknown",
      "storage_text" => "Nel congelatore (-18 C) vedi data. Nel frigorifero 24 ore.",
      "source" => "https://example.test/frozen"
    }

    assert Retail.normalize(row)["storage"] == "frozen"
    assert Retail.normalize(%{row | "storage" => "fridge"})["storage"] == "fridge"

    assert Retail.normalize(%{row | "storage_text" => "Non conservare nel congelatore"})[
             "storage"
           ] == "unknown"
  end

  test "an invalid barcode is only a supplier reference and cannot merge different stores" do
    row = %{
      "source" => "https://example.test/a",
      "dataset" => "supplier-a",
      "external_id" => "article-1",
      "store" => "Tigros",
      "barcode" => "12345671",
      "name" => "Ananas a fette",
      "ingredients" => "Ananas; Succo d'ananas",
      "unit" => "g",
      "pack" => 420,
      "kcal" => 63,
      "protein" => 0.4,
      "carbs" => 14,
      "fat" => 0
    }

    normalized = Retail.normalize(row)
    assert normalized["source_code"] == "12345671"
    assert normalized == Retail.normalize(normalized)
    assert %{stage: :classified, food: food} = PublicProduct.assess_retail(normalized)
    assert food["barcode"] == nil
    assert food["weight_basis"] == "drained"
    assert food["id"] == PublicProduct.assess_retail(%{normalized | "barcode" => nil}).food["id"]

    refute food["id"] ==
             PublicProduct.assess_retail(%{normalized | "dataset" => "supplier-b"}).food["id"]

    assert :identity in PublicProduct.assess_retail(Map.delete(normalized, "external_id")).reasons
  end

  test "current store evidence resolves missing names but never an animal or identity conflict" do
    row = %{
      "source" => "https://example.test/1",
      "store" => "Esselunga",
      "external_id" => "one",
      "dataset" => "retailer",
      "barcode" => "8005671000269",
      "name" => "Nome di fantasia",
      "sales_name" => "Polenta pronta",
      "ingredients" => "Acqua, farina di mais, sale",
      "unit" => "g",
      "nutrition_issue" => "missing_macros"
    }

    assert :identity in PublicProduct.assess(row).reasons
    check = fn r -> Retail.evidence(r, PublicProduct.assess_retail(r)) end
    assert check.(row) == :panel
    assert check.(%{row | "ingredients" => "Acqua, farina di mais, burro"}) == :animal
    assert check.(%{row | "sales_name" => ""}) == :identity
    assert check.(%{row | "ingredients" => "Può contenere latte"}) == :identity
    assert check.(%{row | "barcode" => "8008645016556"}) == :identity
    assert check.(%{row | "barcode" => "4260654783681"}) == :identity
    assert check.(Map.put(row, "personal", true)) == :protected
  end

  test "read exact shelf, declared product and panel together" do
    sale = %{
      "category" => "Formaggi e salumi / Formaggi",
      "sales_name" => "Specialità vegetale cremosa a base di bevanda alla mandorla"
    }

    assert classify("Mascarpone cremoso", "Bevanda alla mandorla 50%, olio di cocco", sale) ==
             :panel

    refute classify("Mascarpone cremoso", "Bevanda alla mandorla 50%, latte", sale) in [
             :panel,
             :simple,
             :approved
           ]

    assert classify("Crema", "", sale) == :destination
    assert classify("Infuso", "Tè verde*, All ingredients are organic") == :panel
    assert classify("Infuso", "Ingredients: ...") == :incomplete

    assert classify("Pizzoccheri", "", %{
             "category" => "Dispensa / Pasta / Pasta speciale",
             "dataset" => "tigros"
           }) == :simple

    assert classify("Pizzoccheri", "", %{"category" => "Primi piatti", "dataset" => "tigros"}) ==
             :unknown

    assert classify("Avocado maturo, 300 g", "Avocado") == :panel
    refute classify("Biscotti con avocado", "Avocado") in [:simple, :panel]
  end

  test "marketing text and packaging do not turn a simple food into a recipe" do
    assert classify("Verze, 1 Kg., Cat. I", "") == :simple
    assert classify("Castagne, 100 g", "Castagne cotte, sbucciate e pelate") == :panel
    assert classify("Sesamo semi 120 Grammi", "") == :simple
    assert classify("Semi di girasole bio, 250g", "Può contenere latte.") == :simple
    assert classify("Chiodi di garofano bio", "Chiodi di garofano") == :panel
    assert classify("Spezie, Cannella macinata, ideale per biscotti", "") == :simple
    assert classify("Biscotti alla cannella macinata", "") == :unknown
    assert classify("Maionese con erbe", "Maionese con erbe") == :unknown
    assert classify("Maionese con erbe", "Olio, acqua, soia, aceto, erbe") == :panel
    assert classify("Maionese con erbe", "Olio, acqua, uova, aceto, erbe") == :animal
  end

  test "internal retailer codes never become an invented barcode" do
    for {dataset, code} <- [{"tigros", "0"}, {"esselunga", "02530000093"}] do
      r = Retail.normalize(%{"dataset" => dataset, "barcode" => code, "external_id" => "123"})
      assert r["source_code"] == code
      assert is_nil(r["barcode"])
      assert r["external_id"] == "123"
    end

    assert Retail.normalize(%{"barcode" => " 8076809054881 "})["barcode"] == "8076809054881"
  end

  test "retailer descriptions distinguish ground coffee from a flavoured drink" do
    extra = %{"dataset" => "carrefour", "sales_name" => "Miscela di caffè tostato in grani"}
    assert classify("Crema e Gusto", "", extra) == :simple
    refute classify("Cappuccino", "", extra) in [:simple, :claim, :panel, :approved]

    assert classify("Aceto di vino rosso", "Vino, antiossidante E224", %{"dataset" => "tigros"}) in [
             :panel,
             :simple
           ]

    refute classify("Aceto di vino", "Vino, miele", %{"dataset" => "tigros"}) in [:panel, :simple]
  end

  test "only an explicit plant flavour can clear a misleading title" do
    assert classify("Affettato 100% vegetale gusto prosciutto", "Glutine di frumento, acqua") ==
             :claim

    assert classify("Affettato 100% vegetale gusto prosciutto", "Glutine di frumento, prosciutto") ==
             :animal

    assert classify("Tortiglioni N°83", "Semola di grano duro, acqua", %{
             "sales_name" => "Pasta di semola di grano duro"
           }) == :panel

    assert Retail.staple_title?("Mele Golden")
    refute Retail.staple_title?("Mezzelune zucca e formaggi")
    refute Retail.staple_title?("Torta di mele")
  end

  test "loose produce, rice and pasta need corroborating context" do
    retailer = %{"dataset" => "tigros", "category" => "Frutta e verdura / Ortaggi"}
    assert classify("Finocchi puliti", "Origine: Italia - Categoria: N.C.", retailer) == :simple

    assert classify(
             "Carote 500 g",
             "",
             Map.put(
               retailer,
               "sales_name",
               "Carote con residui inferiori al limite di misurabilità"
             )
           ) == :simple

    refute classify("Sformato di carote 500 g", "", retailer) in [:simple, :approved]
    assert classify("Agaricus bisporus bianco 200 g", "", retailer) == :simple

    assert classify("Riso Basmati", "", Map.put(retailer, "sales_name", "Riso lungo B")) in [
             :simple,
             :approved
           ]

    assert classify("Mafalde integrali", "", %{
             retailer
             | "category" => "Dispensa / Pasta integrale e speciale"
           }) == :simple

    refute classify("Mafalde integrali", "", retailer) in [:simple, :approved]
    refute classify("Carote con burro", "Carote, burro", retailer) in [:simple, :panel, :approved]
    refute classify("Caffè capsule cappuccino", "", retailer) in [:simple, :approved]
  end

  test "an explicitly plant based deli flavour does not waive ingredient or allergen checks" do
    extra = %{
      "sales_name" =>
        "Preparazione alimentare a base di glutine di frumento al gusto di prosciutto"
    }

    assert classify("Gusto prosciutto", "Acqua, glutine di frumento, sale", extra) in [
             :panel,
             :approved
           ]

    assert classify("Gusto prosciutto", "Acqua, glutine di frumento, carne di suino", extra) ==
             :animal

    assert classify(
             "Gusto prosciutto",
             "Acqua, glutine di frumento",
             Map.put(extra, "allergens", "Contiene: Latte")
           ) == :animal
  end

  test "a missing panel can be supplied by a matching OFF identity with a verified composition" do
    row = %{"barcode" => "4006381333931", "name" => "Dado vegetale", "brand" => "Esempio"}

    off = %{
      "code" => row["barcode"],
      "product_name" => "Dado vegetale Esempio",
      "ingredients_text" =>
        "salt, dehydrated vegetables, carrot, celery, may contain traces of milk"
    }

    assert Retail.corroborated_panel(row, off)["ingredients"] == off["ingredients_text"]
    refute Retail.corroborated_panel(row, %{off | "product_name" => "Altro"})
    refute Retail.corroborated_panel(row, %{off | "code" => "123"})
    refute Retail.corroborated_panel(row, %{off | "ingredients_text" => "salt, vegetables, milk"})
    refute Retail.corroborated_panel(row, Map.put(off, "allergens_tags", ["en:milk"]))
    refute Retail.corroborated_panel(row, Map.put(off, "ingredients_text_all", ["Latte, sale"]))
  end

  test "merging listings leaves voted and stocked legacy identities accessible" do
    foods = Dispensa.Kitchen.catalog("catalog")
    old = "tg-matt-gallette-patate-e-mais"
    new = "cf-8021581110812"
    assert Retail.same_pack?(foods[old], foods[new])
    assert Map.has_key?(Catalog.browse(foods, %{}), new)
    refute Map.has_key?(Catalog.browse(foods, %{}), old)

    for key <- ~w(stock ratings) do
      assert Map.has_key?(Catalog.browse(foods, %{key => %{old => 1}}), old)
    end

    refute Retail.corroborates?(foods[new], Map.put(foods[old], "pack", 999))
  end

  test "retailer enrichment preserves recorded values and merges only one GTIN" do
    f = %{"barcode" => "123", "store" => "Tigros", "salt" => 0}

    updates = %{
      "x" => %{
        "barcode" => "123",
        "stores" => %{"Esselunga" => "https://example.test"},
        "fields" => %{"salt" => 1, "fiber" => 2}
      }
    }

    once = Retail.apply_updates(%{"x" => f}, updates)
    assert Retail.apply_updates(once, updates) == once
    assert once["x"]["salt"] == 0 and once["x"]["fiber"] == 2
    assert Stores.outlets(once["x"]) == ["Tigros", "Esselunga"]
    staple = Retail.apply_updates(%{"x" => %{f | "store" => "Base"}}, updates)
    assert Stores.outlets(staple["x"]) == ["Base", "Esselunga"]
    other = %{"x" => %{f | "barcode" => "124"}}
    assert other == Retail.apply_updates(other, updates)
  end

  test "the bundled updates keep existing values, shop links and distinct catalogue identities" do
    foods = Dispensa.Kitchen.catalog("catalog")
    pending = Catalog.pending()
    assert MapSet.disjoint?(MapSet.new(Map.keys(foods)), MapSet.new(Map.keys(pending)))
    barcodes = for {_, f} <- Map.merge(foods, pending), f["barcode"], do: f["barcode"]
    assert length(barcodes) == length(Enum.uniq(barcodes))

    assert "Esselunga" in Stores.outlets(foods["off-7649990821887"])
    assert Dispensa.Bands.info(foods["cf-8008705013617"]).role == :warm_grain

    assert Enum.any?(foods, fn {_, f} ->
             f["name"] == "Mele Red Delicious IGP" and f["estimated"] == true and
               f["nutrition_source"] == "mela" and f["kcal"] == foods["mela"]["kcal"]
           end)

    for {_, f} <- Map.merge(foods, pending), f["nutrition_issue"] == "drained_basis" do
      assert f["weight_basis"] == "drained"
      assert is_nil(f["pack"])
    end
  end

  test "pending packaged foods remain searchable but never contribute unknown macros to totals" do
    pending = Catalog.pending()
    assert map_size(pending) > 0

    for {id, food} <- pending do
      refute Planner.suggestible_food?(id, food)
      refute Dispensa.Discovery.ArchiveRecovery.animal?(food["ingredients"])
    end
  end
end
