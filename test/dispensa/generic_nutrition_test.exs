defmodule Dispensa.GenericNutritionTest do
  use ExUnit.Case, async: true

  alias Dispensa.GenericNutrition, as: Nutrition

  defp food(name, extras \\ %{}), do: Map.merge(%{"name" => name, "unit" => "g"}, extras)

  test "completa solo i campi mancanti e conserva identità e fonti della referenza" do
    original =
      food("Limoni bio", %{
        "id" => "prova-1",
        "barcode" => "prova",
        "brand" => "Marca di prova",
        "store" => "Negozio",
        "pack" => 500,
        "source" => "https://example.org/scheda",
        "fat" => 0,
        "protein" => 0.9,
        "nutrition_note" => "Dati della confezione.",
        "nutrition_source" => "https://example.org/etichetta"
      })

    result = Nutrition.apply_to(original)
    assert result["kcal"] == 16
    assert result["estimated"]
    assert result["generic_nutrition_fields"] == ~w(kcal carbs fiber)
    assert result["generic_nutrition_source"] =~ "/008030"
    assert result["nutrition_note"] =~ "energia, carboidrati, fibre"
    assert result["nutrition_note"] =~ original["nutrition_note"]

    assert Map.drop(original, ["nutrition_note"]) ==
             Map.take(result, Map.keys(original) -- ["nutrition_note"])

    assert result == Nutrition.apply_to(result)
  end

  test "la base succo distingue i grammi spremuti dalla parte edibile del limone" do
    lemon = food("Limone di Siracusa IGP", %{"weight_basis" => "juice", "pack" => 500})
    assert Nutrition.identity(lemon) == :lemon
    result = Nutrition.apply_to(lemon)
    assert result["kcal"] == 10
    assert result["nutrition_source"] =~ "/008040"
    assert result["nutrition_note"] =~ "100 g di succo spremuto"
    assert result["pack"] == 500
    assert Nutrition.apply_to(Map.delete(lemon, "weight_basis"))["kcal"] == 16
  end

  test "il finocchio ammette la sola indicazione di provenienza del banco e segnala le tracce" do
    item =
      food("Finocchi puliti", %{
        "ingredients" => "Origine: Italia - Categoria: N.C.",
        "market_categories" => "Frutta e verdura > Finocchi"
      })

    assert Nutrition.identity(item) == :fennel
    result = Nutrition.apply_to(item)
    assert result["nutrition_note"] =~ "Grassi in tracce"
    assert result["nutrition_source"] =~ "/005320"
    assert Nutrition.identity(Map.delete(item, "market_categories")) == nil
  end

  test "distingue rosmarino fresco, essiccato e forma sconosciuta" do
    fresh = food("Rosmarino", %{"category" => ["Frutta e verdura", "AROMI"]})
    dried = food("Rosmarino essiccato", %{"ingredients" => "100% rosmarino"})
    assert Nutrition.identity(fresh) == :fresh_rosemary
    assert Nutrition.apply_to(fresh)["kcal"] == 110
    assert Nutrition.identity(dried) == :dried_rosemary
    assert Nutrition.apply_to(dried)["kcal"] == 322
    assert Nutrition.identity(food("Rosmarino")) == nil

    assert Nutrition.identity(
             food("Rosmarino foglie bio", %{"market_categories" => "Dispensa > Spezie"})
           ) == :dried_rosemary
  end

  test "olio per grammi o millilitri e zucchero bianco nelle rispettive forme" do
    oil =
      food("Olio extra vergine d’oliva", %{"ingredients" => "Olio extravergine di oliva 100%."})

    assert Nutrition.identity(oil) == :extra_virgin_olive_oil
    assert Nutrition.apply_to(oil)["fat"] == 99.9
    volume = Nutrition.apply_to(%{oil | "unit" => "ml"})
    assert volume["fat"] == 91.4
    assert volume["nutrition_note"] =~ "0,915 g/ml"
    assert Nutrition.identity(food("Olio di oliva")) == :olive_oil
    sugar = food("Zucchero bianco semolato", %{"ingredients" => "zucchero 100%"})
    assert Nutrition.identity(sugar) == :white_sugar
    assert Nutrition.apply_to(sugar)["kcal"] == 387
  end

  test "ingredienti, denominazione, forma, unità e base contraddittori escludono la stima" do
    for item <- [
          food("Tofu"),
          food("Tempeh al naturale"),
          food("Semi di finocchio"),
          food("Succo di limone"),
          food("Olio extravergine d'oliva al limone"),
          food("Olio di oliva", %{"ingredients" => "olio di oliva 97%, peperoncino"}),
          food("Zucchero di canna"),
          food("Zucchero", %{"ingredients" => "Zucchero, amido"}),
          food("Finocchio", %{"market_denomination" => "Finocchio grigliato"}),
          food("Finocchio", %{"weight_basis" => "juice"}),
          food("Finocchio", %{"unit" => "ml"}),
          food("Finocchio", %{"category" => ["Dispensa", "SPEZIE"]}),
          food("Rosmarino fresco", %{"storage" => "frozen"}),
          food("Limone", %{"unit_inferred" => true}),
          food("Limone", %{"nutrition_basis" => "Preparato secco"}),
          food("Limone", %{"unit" => nil})
        ] do
      assert is_nil(Nutrition.identity(item)), inspect(item)
      assert Nutrition.apply_to(item) == item
    end
  end

  test "la tabella completa, i dati illeggibili e le analisi incompatibili si conservano" do
    for values <- [
          %{"kcal" => 19, "protein" => 0.6, "carbs" => 3, "fat" => 0},
          %{"kcal" => "illeggibile"},
          %{"kcal" => 500},
          %{"fat" => 4},
          %{"protein" => 8},
          %{"sugars" => 20}
        ] do
      original = food("Limoni", values)
      assert Nutrition.apply_to(original) == original
    end
  end

  test "la bozza importata distingue campi assenti da errori e resta da verificare" do
    alias Dispensa.Product
    draft = %{"source" => "https://example.org/negozio"}

    row = %{
      "name" => "Rosmarino",
      "ingredients" => "Rosmarino",
      "store" => "Tigros",
      "brand" => "Marca",
      "unit" => "g",
      "pack" => "20",
      "kcal" => "",
      "protein" => "1,5"
    }

    category = %{"market_categories" => "Frutta e verdura", "manual_only" => false}

    assert {:ok, f} = Product.from_shared_form(row, draft, category)
    assert f["protein"] == 1.5 and f["kcal"] == 110 and f["estimated"]
    assert f["manual_only"] and f["source"] == draft["source"]
    assert f["generic_nutrition_fields"] == ~w(kcal carbs fat fiber)

    assert {:error, _} = Product.from_form(row, draft)
    assert {:error, _} = Product.from_shared_form(row, draft, %{})

    assert {:error, _} =
             Product.from_shared_form(row, draft, Map.put(category, "weight_basis", "prepared"))

    for invalid <- [
          %{"kcal" => "?"},
          %{"fat" => "140"},
          %{"fiber" => "n.d."},
          %{"name" => "Tofu"}
        ] do
      assert {:error, _} = Product.from_shared_form(Map.merge(row, invalid), draft, category)
    end

    complete = Map.merge(row, %{"fat" => "4", "kcal" => "104", "carbs" => "14"})
    assert {:ok, labelled} = Product.from_shared_form(complete, draft, category)
    refute labelled["estimated"]
    assert labelled["kcal"] == 104
    refute labelled["generic_nutrition_source"]
  end
end
