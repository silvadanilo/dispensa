defmodule Dispensa.SimpleFoodsTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, FoodProfile, GenericNutrition, Kitchen, MenuForms, Packs, Product}
  alias Dispensa.Discovery.{Client, Screen}
  alias Dispensa.FoodIdentity.{Simple, Table}

  defp raw(name, attrs \\ %{}) do
    Map.merge(%{"name" => name, "unit" => "g", "brand" => "Esempio"}, attrs)
  end

  defp estimate(name, attrs \\ %{}), do: GenericNutrition.for_recipes(raw(name, attrs))

  test "ogni sinonimo della tabella, come nuova marca, conserva identità, valori e fonte" do
    for {key, profile} <- Table.profiles(), name <- profile.names do
      card = raw("Esempio " <> name <> " 250 g", %{"ingredients" => "100% " <> name})
      assert Simple.identity(card) == key, name
      food = GenericNutrition.apply_to(card)
      assert food["estimated"], name
      assert food["generic_nutrition_fields"] == ~w(kcal protein carbs fat fiber)
      assert Enum.map(food["generic_nutrition_fields"], &food[&1]) == profile.values
      assert String.starts_with?(food["generic_nutrition_source"], "https://")
      assert food["nutrition_note"] =~ profile.label
      assert food["generic_nutrition_source"] == profile.url
      assert Screen.valid_macros?(food)
      assert Simple.identity(food) == key
      assert food == GenericNutrition.for_recipes(food)

      mixed = Map.put(card, "ingredients", name <> ", acqua, sale")
      assert GenericNutrition.for_recipes(mixed) == mixed
    end
  end

  test "cultivar, singolari, plurali, marche e provenienza non cambiano la specie" do
    for {name, ingredient, kcal, key} <- [
          {"Esempio Mele Golden Delicious 1 kg", "Mela 100%", 52, "mela"},
          {"Mela Fuji bio", "Mele da agricoltura biologica", 52, "mela"},
          {"Pere William’s verdi", "Pera", 54, "pera"},
          {"Pera Abate Fetel", "Pere", 54, "pera"},
          {"Cachi mela", "Kaki", 77, "cachi"},
          {"Cipolla rossa di Tropea Calabria IGP", "Cipolle", 39, "cipolla"}
        ] do
      f = estimate(name, %{"ingredients" => ingredient})
      assert f["kcal"] == kcal
      assert f["nutrition_note"] =~ "USAV"
      assert Simple.identity(f) == key
    end

    loose =
      raw("Cachi mela", %{
        "unit" => nil,
        "ingredients" => "Calibro: 16-18",
        "category" => ["Frutta e verdura", "Cachi"]
      })

    result = GenericNutrition.for_recipes(loose)
    assert result["unit"] == "g" and result["kcal"] == 77 and result["estimated"]
    refute result["pack"]
    refute Simple.single_ingredient?(result)

    for attrs <- [
          %{"kcal" => 77},
          %{"unit_inferred" => true},
          %{"category" => []},
          %{"pack" => 4}
        ] do
      item = Map.merge(loose, attrs)
      assert item == GenericNutrition.for_recipes(item)
    end
  end

  test "le stime dipendono dalla forma e dalla base, anche fuori dall’ortofrutta" do
    for {name, other} <- [
          {"Mango", "Mango essiccato"},
          {"Cipolle", "Cipolla in polvere"},
          {"Spinaci", "Spinaci surgelati"},
          {"Basilico fresco", "Basilico essiccato"},
          {"Ceci secchi", "Farina di ceci"},
          {"Semi di lino", "Olio di semi di lino"},
          {"Riso integrale", "Riso bianco"},
          {"Mandorle", "Mandorle pelate"}
        ] do
      first = estimate(name)
      second = estimate(other)
      assert first["estimated"] and second["estimated"]
      assert Simple.identity(first) != Simple.identity(second)
      assert first["kcal"] != second["kcal"]
    end

    assert estimate("Ceci", %{"market_categories" => "Legumi secchi"})["estimated"]
    assert estimate("Clementine")["carbs"] == 10.32
    assert estimate("Clementine")["nutrition_note"] =~ "sottraendo le fibre"
    assert estimate("Olio di semi di girasole", %{"unit" => "ml"})["fat"] == 92
    banana = estimate("Banane", %{"pack" => 500})
    assert banana["sale_pack"] == 500 and is_nil(banana["pack"])
    assert Packs.weight_unit(banana) == "g di polpa"
  end

  test "nessuna media per piatti, misti, preparazioni variabili o forme incompatibili" do
    for item <- [
          raw("Ratatouille", %{
            "brand" => "Bonduelle",
            "ingredients" => "Melanzane, pomodori, cipolle, olio, peperoni"
          }),
          raw("Ratatouille Bonduelle"),
          raw("Mele e pere"),
          raw("Cipolle in agrodolce"),
          raw("Mele", %{"ingredients" => "Mele 92%, zucchero"}),
          raw("Pere", %{"ingredients" => "Pere, E471"}),
          raw("Macedonia"),
          raw("Misto per soffritto"),
          raw("Mele", %{"market_denomination" => "Purea di mela"}),
          raw("Mele", %{"off_categories" => ["en:fruit-juices"]}),
          raw("Lamponi", %{"storage" => "frozen"}),
          raw("Cipolle", %{"market_categories" => "Conserve"}),
          raw("Funghi misti"),
          raw("Riso cotto"),
          raw("Pistacchi salati"),
          raw("Patate al forno"),
          raw("Ceci"),
          raw("Lenticchie", %{"weight_basis" => "drained"}),
          raw("Basilico"),
          raw("Carote", %{"unit" => "ml"}),
          raw("Pere", %{"kcal" => 388}),
          raw("Tofu al naturale"),
          raw("Burger di soia"),
          raw("Seitan"),
          raw("Tempeh"),
          raw("Yogurt di soia"),
          raw("Pesto di basilico"),
          raw("Crema di mandorle")
        ] do
      assert GenericNutrition.for_recipes(item) == item, item["name"]
    end
  end

  test "l’etichetta prevale, la bozza condivisa distingue gli zeri dai campi vuoti" do
    params = %{
      "name" => "Mele Gala",
      "ingredients" => "Mele",
      "store" => "Tigros",
      "unit" => "g",
      "fat" => "0",
      "kcal" => "55",
      "protein" => "",
      "carbs" => ""
    }

    draft = %{"source" => "https://example.org/prova"}
    assert {:error, _} = Product.from_form(params, draft)
    assert {:ok, f} = Product.from_shared_form(params, draft, %{})
    assert f["fat"] == 0 and f["kcal"] == 55
    assert f["generic_nutrition_fields"] == ~w(protein carbs fiber)
    assert f["manual_only"]
    assert {:error, _} = Product.from_shared_form(%{params | "carbs" => "?"}, draft, %{})

    assert {:ok, done} =
             Product.from_shared_form(%{params | "carbs" => "13", "protein" => "0.5"}, draft, %{})

    refute done["estimated"]
    refute done["fiber"]
  end

  test "da una scheda pubblica senza tabella alle ricette della stessa frutta" do
    for {name, ingredient, model} <- [
          {"Mele Gala", "Mele", "mela"},
          {"Pere Abate", "Pere", "fr-pere"},
          {"Cachi mela", "Cachi", "fr-cachi"}
        ] do
      code = "4006381333931"

      record = %{
        "barcode" => code,
        "name" => name,
        "brand" => "Esempio",
        "store" => "Lidl",
        "verdict" => "ingredients",
        "source" => Client.page_url(code)
      }

      p = %{
        "code" => code,
        "product_name_it" => "Esempio " <> name,
        "ingredients_text_it" => ingredient,
        "quantity" => "1 kg",
        "nutriments" => %{}
      }

      assert {:ok, food} =
               Screen.from_off(record, Jason.encode!(%{"status" => 1, "product" => p}))

      f = MenuForms.discovered(food)
      assert f["estimated"]
      assert %{role: :fruit, eligible: true} = info = Bands.info(f)
      profile = FoodProfile.describe(f, info)
      base = Kitchen.catalog("catalog")[model]
      reference = FoodProfile.describe(base, Bands.info(base))
      assert profile.identity == reference.identity
      assert profile.recipes == reference.recipes
      assert profile.recipes != []
      assert profile.portion > 0
      assert profile.per_portion["kcal"] == profile.portion * f["kcal"] / 100
      refute Bands.info(Map.put(f, "manual_only", true)).eligible
    end
  end
end
