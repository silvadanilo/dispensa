defmodule Dispensa.BarcodeTest do
  use ExUnit.Case, async: true
  alias Dispensa.Barcode

  @code "4335619451780"

  defp preview(fields) do
    product = Map.put_new(fields, "code", @code)
    Barcode.preview(Jason.encode!(%{"status" => 1, "product" => product}), @code)
  end

  test "rejects malformed or invalid GTINs before attempting a request" do
    for value <- [nil, 123, "", "00000000", "4335619451781", "4335619451780?url", "../12345678"] do
      assert {:error, "Controlla il codice a barre" <> _} = Barcode.lookup(value)
    end
  end

  test "requires a valid response matching the requested barcode" do
    assert {:error, _} = Barcode.preview("not JSON", @code)
    assert {:error, _} = Barcode.preview(~s({"status":0}), @code)
    assert {:error, _} = preview(%{"code" => "12345678"})
  end

  test "builds a draft in Italian using only values per 100" do
    assert {:ok, draft} =
             preview(%{
               "product_name_it" => " Bevanda alla soia ",
               "product_name" => "Soy drink",
               "brands" => "Marca",
               "ingredients_text_it" => "Acqua, soia (10%), sale",
               "ingredients_text" => "Water, soybeans (10%), salt",
               "quantity" => "0,5 L",
               "nutriments" => %{
                 "energy-kcal_100g" => 39,
                 "proteins_100g" => "3,5",
                 "fat_100g" => 2.1,
                 "carbohydrates_100g" => 0,
                 "proteins_serving" => 7
               }
             })

    assert %{
             "barcode" => @code,
             "name" => "Bevanda alla soia",
             "brand" => "Marca",
             "source" => "https://it.openfoodfacts.org/product/" <> @code,
             "unit" => "ml",
             "pack" => 500.0,
             "ingredients" => "Acqua, soia (10%), sale",
             "kcal" => 39,
             "protein" => 3.5,
             "fat" => 2.1,
             "carbs" => 0,
             "gluten" => false,
             "verdict" => "compatible",
             "reason" => reason
           } = draft

    assert reason =~ "etichetta"
  end

  test "does not fill missing macros with zero or assume a multipack is a single piece" do
    assert {:ok, draft} =
             preview(%{
               "quantity" => "2 panetti da 90 grammi",
               "product_quantity" => 90,
               "product_quantity_unit" => "g",
               "nutriments" => %{
                 "fat_100g" => -1,
                 "proteins_100g" => 102,
                 "carbohydrates_100g" => "n.d.",
                 "energy-kcal_serving" => 120
               }
             })

    for field <- ~w(kcal fat carbs protein pack), do: assert(Map.fetch!(draft, field) == nil)
    assert draft["verdict"] == "review"
    assert draft["ingredients"] == ""
  end

  test "uses the generic label only as a fallback and keeps gluten separate from vegan hints" do
    assert {:ok, %{"gluten" => true, "unit" => "g", "pack" => 500.0}} =
             preview(%{"ingredients_text" => "Semola di GRANO duro", "quantity" => "0.5 kg"})

    assert {:ok, %{"gluten" => false}} = preview(%{"ingredients_text" => "Grano saraceno"})
    assert {:ok, %{"gluten" => true}} = preview(%{"allergens_tags" => ["en:gluten"]})
  end

  test "conflicting or uncertain OFF metadata cannot produce a positive hint" do
    for {tag, expected} <- [{"en:non-vegan", "blocked"}, {"en:maybe-vegan", "review"}] do
      assert {:ok, %{"verdict" => ^expected}} =
               preview(%{
                 "ingredients_text" => "Ceci, sale",
                 "ingredients_analysis_tags" => [tag]
               })
    end

    assert {:ok, %{"verdict" => "review"}} =
             preview(%{"ingredients_text" => "Ceci, sale", "allergens_tags" => ["en:milk"]})

    assert {:ok, %{"verdict" => "blocked"}} =
             preview(%{
               "ingredients_text" => "Latte",
               "ingredients_analysis_tags" => ["en:vegan"]
             })
  end

  test "recognises simple ingredients without a vegan label, even with trace warnings" do
    for ingredients <- [
          "Ceci 60%, acqua e sale. Può contenere tracce di LATTE e UOVA.",
          "Cacao, burro di cacao, zucchero",
          "Latte di cocco",
          "Burro di arachidi",
          "Yogurt di soia",
          "Ceci, senza latte e uova",
          "Lenticchie rosse. Può contenere latte"
        ] do
      assert {"compatible", _} = Barcode.classify(ingredients)
    end
  end

  test "recognises multilingual plant homonyms and trace notices without assuming a complete panel" do
    for ingredients <- [
          "Pâte de dattes, cacahuètes. Peut contenir SOJA, LAIT.",
          "Sémola de trigo duro. Puede contener trazas de huevo.",
          "Beurre de cacao, sucre"
        ] do
      refute Barcode.blocked?(ingredients)
      refute match?({"blocked", _}, Barcode.classify(ingredients))
    end
  end

  test "blocks animal ingredients even with ambiguous flavourings or plant alternatives" do
    for ingredients <- [
          "_Latte_ senza lattosio",
          "Uova, aromi",
          "Ceci, gelatina",
          "Ceci, grasso animale",
          "Proteine di origine animale",
          "Lenticchie con mortadella",
          "Ceci e _latte_vaccino_",
          "Yogurt di soia con miele",
          "Ceci (può contenere tracce di frutta a guscio), burro",
          "Pancetta, olio",
          "Ceci, E120",
          "Soia, miele",
          "Ceci, burro di cacao e burro",
          "Latte di cocco, panna",
          "Può contenere tracce di latte.\nIngredienti: riso e tonno"
        ] do
      assert {"blocked", _} = Barcode.classify(ingredients)
    end
  end

  test "plant alternatives and optional cross-contamination warnings do not indicate animal ingredients" do
    for label <- [
          "Alternativa allo yogurt al cocco",
          "Panna vegetale",
          "Burro di cacao, latte di nocciole",
          "Soy milk, almond butter",
          "Senza ingredienti di origine animale",
          "Può contenere tracce di latte"
        ] do
      refute Barcode.blocked?(label)
    end
  end

  test "unknown words, missing information and uncertain additives all require review" do
    for ingredients <- [
          nil,
          "",
          "Tracce di uova",
          "Avena, aromi",
          "Soia e E471",
          "Ceci, gelatina vegetale",
          "Olio, ingrediente sconosciuto"
        ] do
      assert {"review", _} = Barcode.classify(ingredients)
    end
  end

  test "accepts singular plant substitutes, gr/e pack labels, exact float weights and unknown gluten" do
    for label <- [
          "Latte di mandorla",
          "Burro di nocciola",
          "Burro di karite",
          "Carne vegetale",
          "Soya milk, cashew butter, shea butter"
        ] do
      refute Barcode.blocked?(label)
    end

    assert {:ok, %{"unit" => "g", "pack" => 500.0}} = preview(%{"quantity" => "500 gr"})
    assert {:ok, %{"unit" => "g", "pack" => 500.0}} = preview(%{"quantity" => "500 g e"})
    assert {:ok, %{"unit" => "g", "pack" => 290.0}} = preview(%{"quantity" => "0.29 kg"})
    assert {:ok, %{"gluten" => nil}} = preview(%{"ingredients_text" => ""})
  end
end
