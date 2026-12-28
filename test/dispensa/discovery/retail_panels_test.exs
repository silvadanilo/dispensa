defmodule Dispensa.Discovery.RetailPanelsTest do
  use ExUnit.Case, async: true

  alias Dispensa.Discovery.{PublicProduct, Retail}
  alias Dispensa.MenuForms

  defp evidence(name, ingredients, attrs \\ %{}) do
    row =
      %{
        "dataset" => "shop",
        "store" => "Esselunga",
        "external_id" => "test",
        "source" => "https://example.org/shop",
        "unit" => "g",
        "nutrition_issue" => "missing_table",
        "name" => name,
        "ingredients" => ingredients
      }
      |> Map.merge(attrs)
      |> Retail.normalize()

    {Retail.evidence(row, PublicProduct.assess_retail(row)), row}
  end

  test "each panel of a multi-flavour pack is checked even after traces" do
    first = "Acqua, zucchero, limone. Può contenere latte"
    assert {:panel, _} = evidence("Ghiaccioli assortiti", first <> "; acqua, fragole")

    for ingredient <- ["latte in polvere", "miele", "aroma naturale di miele di manuka"] do
      assert {:animal, _} =
               evidence("Ghiaccioli assortiti", first <> "; acqua, " <> ingredient, %{
                 "vegan_statement" => "Adatto ai vegani"
               })
    end
  end

  test "advice is distinct from composition and the complete title survives" do
    for {title, sale, panel} <- [
          {"Topping alla frutta", "Guarnizione per gelati, dolci, yogurt e macedonie",
           "Zucchero, fragole, limone"},
          {"Noodles chicken taste", "Noodles istantanei al gusto pollo",
           "Noodles (farina di grano), sale, aromi"},
          {"Spezie per pollo al forno", "Condimento in polvere con spezie per pollo al forno",
           "Sale, aglio, cipolla"},
          {"Senape", "Senape con vino bianco", "Semi di senape, aceto, vino bianco"}
        ] do
      attrs = %{"sales_name" => sale}
      assert {reason, r} = evidence(title, panel, attrs)
      assert reason in [:panel, :approved]
      assert r["source_sales_name"] == sale
      assert r["ingredients"] == panel
      assert {:animal, _} = evidence(title, panel <> ", brodo di pollo", attrs)
      assert {:animal, _} = evidence(title, panel, Map.put(attrs, "allergens", "Contiene latte"))
    end

    assert {:simple, %{"source_title" => "Caffè solubile per latte"}} =
             evidence("Caffè solubile per latte", "", %{"sales_name" => "100% caffè solubile"})

    assert {:simple, _} =
             evidence("CAFFE' PER LATTE SOLUBILE", "", %{"sales_name" => "Caffè solubile"})

    assert {:panel, _} =
             evidence("Air-Fry Mix Pollo", "Spezie (paprika, cipolla, aglio); sale", %{
               "sales_name" => "Insaporitore con paprika, cipolla e aglio"
             })

    assert {:panel, _} =
             evidence("Perline al cacao", "Zucchero; Cacao in polvere", %{
               "sales_name" => "Perline per aromatizzare il latte"
             })

    assert {:animal, _} = evidence("Caffè solubile con latte", "Caffè, latte")
  end

  test "trace warning echoed in the heading has to match the actual panel" do
    attrs = %{"allergens" => "Contiene : Glutine, Latte Può contenere glutine e latte"}

    assert {:panel, _} =
             evidence("Piselli", "Piselli, cipolle, può contenere glutine e latte", attrs)

    assert {:animal, _} = evidence("Piselli", "Piselli, cipolle", attrs)

    assert {:animal, _} =
             evidence("Piselli", "Piselli, latte, può contenere glutine e latte", attrs)

    assert {:panel, _} =
             evidence("Bevanda di avena", "Acqua, avena, non contiene né latte né soia")

    assert {:animal, _} =
             evidence("Bevanda di avena", "Acqua, avena, non contiene né latte né soia, miele")

    assert {:destination, _} =
             evidence("Tisana", "Finocchio", %{
               "sales_name" => "Complemento alimentare a base di erbe",
               "vegan_statement" => "Adatto ai vegani"
             })
  end

  test "retail packaging does not change pure erythritol, blends remain distinct" do
    f = %{
      "name" => "Eritritolo Bio 400 g",
      "unit" => "g",
      "kcal" => 0,
      "carbs" => 100,
      "fat" => 0,
      "protein" => 0,
      "ingredients" => "Edulcorante: eritritolo, Senza glutine"
    }

    assert MenuForms.pure_erythritol?(f)
    refute MenuForms.pure_erythritol?(Map.put(f, "protein", nil))
    refute MenuForms.pure_erythritol?(Map.put(f, "ingredients", "Eritritolo, stevia"))
  end

  test "a final warning repeating two traces is not a second ingredient list" do
    tail =
      "Può contenere tracce di latte, senape e uovo; AVVERTENZA: il prodotto non può essere consumato da chi è allergico a latte e uova"

    assert {:panel, _} = evidence("Biscotti", "Farina, olio, zucchero. " <> tail)
    assert {:animal, _} = evidence("Biscotti", "Farina, latte. " <> tail)
    assert {:animal, _} = evidence("Biscotti", "Farina, olio. " <> tail <> "; burro")
  end

  test "unopened storage and the dry goods aisle do not imply a prepared dish" do
    assert Dispensa.Storage.retail_instruction(
             "Conservare in luogo asciutto. Dopo l’apertura in frigo."
           ) == "pantry"

    assert Dispensa.Storage.retail_instruction(
             "Per un consumo immediato a temperatura ambiente, diversamente in frigorifero."
           ) == "fridge"

    refute Dispensa.Storage.retail_instruction("Dopo l’apertura conservare in luogo asciutto")
    assert {:unknown, _} = evidence("Carciofi trifolati", "", %{"menus" => ["gastronomia"]})
  end
end
