defmodule Dispensa.Discovery.ArchiveCatalogTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Breakfasts, Discovery, Kitchen, Kitchens, Plates, Stores}
  alias Dispensa.Discovery.{ArchiveCatalog, Screen}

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
      "serving_size" => "100 g",
      "nutriments" => %{
        "energy-kcal_100g" => card["kcal"],
        "proteins_100g" => card["protein"],
        "carbohydrates_100g" => card["carbs"],
        "fat_100g" => card["fat"]
      }
    }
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

  test "every exported product has a menu portion, with original nutrition and warnings preserved" do
    %{"items" => cards} =
      "priv/discovery/off-20261222.json.gz" |> File.read!() |> :zlib.gunzip() |> Jason.decode!()

    by_code = Map.new(cards, &{&1["code"], &1})
    rows = Jason.decode!(File.read!("priv/products/off_auto.json"))
    assert rows != []

    for food <- rows do
      card = Map.fetch!(by_code, food["barcode"])
      assert is_nil(card["reason"])

      for key <- ~w(unit kcal protein fat carbs salt sugars saturated fiber allergens traces),
          do: assert(food[key] == card[key])

      assert food["ingredients"] == (card["ingredients"] || "")
      assert food["pack"] == (food["drained_g"] || card["pack"])
      info = Bands.info(food)
      assert info.eligible

      if Plates.role?(info.role) do
        assert Plates.sizes(food, info) != []
        assert Enum.all?(Plates.sizes(food, info), &(&1 > 0))
      else
        assert info.role in Breakfasts.roles()
      end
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
    refute Map.has_key?(used.(put_in(body, ["ratings", id], 1)), id)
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
