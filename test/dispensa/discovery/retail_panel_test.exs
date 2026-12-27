defmodule Dispensa.Discovery.RetailPanelTest do
  use ExUnit.Case, async: true

  alias Dispensa.Barcode
  alias Dispensa.Discovery.{ArchiveRecovery, PublicProduct, Retail}

  test "footnote markers cannot hide either a plant qualifier or an animal ingredient" do
    panel = "Zucchero, pasta di cacao¹, burro di cacao¹, nocciole. Può contenere latte"
    refute Barcode.blocked?(panel)
    refute ArchiveRecovery.animal?(panel)
    assert Barcode.blocked?("Zucchero, burro¹, burro di cacao²")
    assert ArchiveRecovery.animal?("Burro di cacao¹, latte², arachidi")
    assert ArchiveRecovery.animal?("Burro di cacao, miele⁴")

    product = Map.put(row(), "ingredients", panel)
    decision = PublicProduct.assess_retail(product)
    assert decision.food["ingredients"] == panel
    assert Retail.evidence(product, decision) in [:panel, :approved]
  end

  test "absence after an allergen only applies to that cell" do
    cells = """
    Uova e prodotti a base di uova Assenti
    Pesce e prodotti a base di pesce:Assenti
    Latte e prodotti a base di latte (incluso lattosio): Assenti
    Crostacei e prodotti a base di crostacei Assenti
    Molluschi: Assenti
    """

    refute PublicProduct.animal_allergen?(cells)
    assert PublicProduct.animal_allergen?(cells <> "Contiene uova")
    assert PublicProduct.animal_allergen?("Latte presente; uova assenti")
    assert PublicProduct.animal_allergen?("Latte, uova assenti")
    assert PublicProduct.animal_allergen?("Latte e prodotti a base di latte: Presenti")
  end

  test "the declared brand is not a meat ingredient in a potato product" do
    product =
      Map.merge(row(), %{
        "name" => "Lamb Weston Original Fries",
        "brand" => "Lamb Weston",
        "ingredients" => "Patate, olio di girasole, sale"
      })

    decision = PublicProduct.assess_retail(product)
    assert decision.food["name"] == product["name"]
    assert Retail.evidence(product, decision) in [:panel, :approved]

    for conflict <- [
          %{product | "brand" => "Altro"},
          %{product | "name" => "Lamb Weston Lamb Fries"},
          %{product | "ingredients" => "Patate, lamb, spezie"}
        ] do
      assert :animal in PublicProduct.assess_retail(conflict).reasons
    end
  end

  test "retailer assessment is not a vegan proof or an override for personal records" do
    product = Map.put(row(), "ingredients", "")
    decision = PublicProduct.assess_retail(product)
    assert :ingredients in decision.reasons
    assert :unknown == Retail.evidence(product, decision)
    assert :protected in PublicProduct.assess_retail(Map.put(product, "personal", true)).reasons
  end

  test "specific label transcription errors in a final dairy absence preserve all other ingredients" do
    for absence <- [
          "SENZA LATTE E DERIVANTI DEL LATTE.",
          "Senza latte, derivanti del latte e glutine.",
          "Senza latte. Derivati del latte e glutine. Naturalmente senza lattosio."
        ] do
      panel = "Acqua, avena, sale. " <> absence
      refute ArchiveRecovery.animal?(panel)
      assert ArchiveRecovery.animal?(panel <> " Latte in polvere")
      assert ArchiveRecovery.animal?("Burro, " <> panel)
    end

    assert ArchiveRecovery.animal?("Senza latte. Derivati del latte e glutine.")
  end

  test "live yogurt cultures with named strains leave dairy ingredients detectable" do
    panel =
      "Acqua, soia, fermenti vivi dello yogurt (Streptococcus thermophilus, Lactobacillus bulgaricus)"

    refute ArchiveRecovery.animal?(panel)
    assert ArchiveRecovery.animal?(panel <> ", yogurt")

    assert ArchiveRecovery.animal?(
             "Soia, fermenti vivi dello yogurt (Lactobacillus bulgaricus, latte)"
           )
  end

  test "a complete plant panel can support a matching role even with unfamiliar vocabulary" do
    panel =
      "Pomodori 76%, aceto di alcool, zucchero, sale, estratti di spezie, glicosidi steviolici"

    product =
      Map.merge(row(), %{
        "name" => "Ketchup",
        "ingredients" => panel,
        "nutrition_issue" => nil,
        "protein" => 1.4,
        "fat" => 0.1,
        "carbs" => 12,
        "kcal" => 64,
        "barcode" => "02500080203"
      })
      |> Retail.normalize()

    assert %{reasons: [:ingredients]} = d = PublicProduct.assess_retail(product)
    assert %{stage: :classified, food: food} = Retail.classify(product, d)
    assert food["roles"] == [["ketchup", "ketchup"]]
    assert is_nil(food["barcode"])
    assert food["ingredients"] == panel

    for attrs <- [
          %{"name" => "Preparato in polvere per ketchup"},
          %{"ingredients" => panel <> ", miele"},
          %{"ingredients_checked" => false},
          %{"nutrition_checked" => false},
          %{"personal" => true},
          %{"allergens" => "Contiene latte"},
          %{"category" => "Animali / Alimenti per cani"},
          %{"panel_source" => "https://example.test/third-party"}
        ] do
      changed = Map.merge(product, attrs)

      refute Retail.classify(changed, PublicProduct.assess_retail(changed)).stage == :classified,
             inspect(attrs)
    end
  end

  test "a grain drink cannot be labelled as soy because of the brand" do
    product =
      Map.merge(row(), %{
        "name" => "Bevanda vegetale a base di avena Testsoia",
        "brand" => "Testsoia",
        "ingredients" => "Acqua, avena 10%, inulina, olio di girasole, sale",
        "unit" => "ml",
        "nutrition_issue" => nil,
        "protein" => 1.4,
        "fat" => 1.2,
        "carbs" => 7.1,
        "kcal" => 45
      })

    decision = Retail.classify(product, PublicProduct.assess_retail(product))
    assert decision.food["roles"] == [["drink", "avena"]]
  end

  test "impossible salt and macro totals hold back the table, not the food" do
    product =
      row()
      |> Map.merge(%{
        "name" => "Nocciole",
        "ingredients" => "Nocciole tostate",
        "protein" => 14,
        "carbs" => 6,
        "fat" => 64,
        "salt" => 28,
        "kcal" => 656,
        "nutrition_issue" => nil
      })

    normalized = Retail.normalize(product)
    assert normalized["nutrition_issue"] == "ambiguous"
    assert normalized["salt"] == 28
    assessed = PublicProduct.assess_retail(normalized)
    assert :nutrition in assessed.reasons
    assert Retail.evidence(normalized, assessed) == :panel
    assert is_nil(Retail.normalize(%{product | "salt" => nil})["nutrition_issue"])
    assert is_nil(Retail.normalize(%{product | "unit" => "ml"})["nutrition_issue"])
  end

  defp row do
    %{
      "dataset" => "test",
      "store" => "Tigros",
      "source" => "https://example.test/synthetic",
      "external_id" => "synthetic",
      "unit" => "g",
      "name" => "Tavoletta fondente",
      "nutrition_issue" => "missing_table"
    }
  end
end
