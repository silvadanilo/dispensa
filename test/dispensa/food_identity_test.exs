defmodule Dispensa.FoodIdentityTest do
  use ExUnit.Case, async: true

  alias Dispensa.{
    Bands,
    DynamicRecipes,
    FoodIdentity,
    FoodProfile,
    Ideas,
    Kitchen,
    MenuForms,
    Packs,
    Planner,
    Portions,
    Tools
  }

  alias Dispensa.Discovery.{Client, Screen}
  alias Dispensa.DynamicRecipes.Ingredients

  @ean "4006381333931"
  @soy "Acqua, soia, cloruro di magnesio"
  @panel %{
    "energy-kcal_100g" => 134,
    "proteins_100g" => 14,
    "carbohydrates_100g" => 1.5,
    "fat_100g" => 8
  }

  defp discover(name, ingredients, panel, attrs \\ %{}) do
    record = %{
      "name" => name,
      "barcode" => @ean,
      "brand" => "Marca Nuova",
      "store" => "Lidl",
      "verdict" => "ingredients",
      "source" => Client.page_url(@ean)
    }

    product =
      Map.merge(
        %{
          "code" => @ean,
          "ingredients_text_it" => ingredients,
          "product_name_it" => name,
          "quantity" => "250 g",
          "nutriments" => panel
        },
        attrs
      )

    Screen.from_off(record, Jason.encode!(%{"status" => 1, "product" => product}))
  end

  defp card(name, ingredients \\ @soy, panel \\ @panel) do
    assert {:ok, food} = discover(name, ingredients, panel)
    MenuForms.discovered(food)
  end

  defp profile(f), do: FoodProfile.describe(f, Bands.info(f))

  defp recipes(food) do
    foods =
      Kitchen.catalog("catalog")
      |> Map.take(~w(pane pomodorini olio cacao sciroppo fondente))
      |> Map.put(food["id"], food)

    body = Tools.put(Kitchen.initial(), "frullatore", true)

    for {_, dish} <- DynamicRecipes.candidates(foods, body, false, %{use_food: food["id"]}),
        into: %{},
        do: {dish["template"], dish}
  end

  test "una nuova marca verificata entra davvero nelle ricette della stessa forma" do
    natural = card("Marca Nuova - Tofu naturale 250 g")
    smoked = card("Tofu affumicato Marca Nuova")
    silken = card("Marca Nuova Silken Tofu")
    catalog = Kitchen.catalog("catalog")

    for {food, original} <- [
          {natural, "ld-tofu-naturale"},
          {smoked, "tofu-affumicato"},
          {silken, "silken"}
        ] do
      assert Bands.info(food).eligible
      assert MenuForms.discovered(food) == food
      refute food["estimated"]
      assert food["protein"] == 14
      refute food["roles"]
      keys = [:identity, :practice, :recipes]
      assert Map.take(profile(food), keys) == Map.take(profile(catalog[original]), keys)
    end

    assert length(Enum.uniq(Enum.map([natural, smoked, silken], &Bands.info(&1).identity))) == 3
    # The reference is two 125 g pieces. The new pack is a single block.
    assert profile(natural).portion in Dispensa.Plates.sizes(natural, Bands.info(natural))
    refute profile(natural).portion == profile(catalog["ld-tofu-naturale"]).portion
    assert "crema-cacao" in profile(silken).recipes
    assert "pasta-tofu" in profile(silken).recipes
    assert "tofu-strapazzato" in profile(natural).recipes
    assert recipes(natural)["tofu-strapazzato"]["items"][natural["id"]] == 150
    assert recipes(silken)["crema-cacao"]["items"][silken["id"]] == 170
    refute recipes(silken)["tofu-strapazzato"]
    refute recipes(natural)["crema-cacao"]
    refute recipes(smoked)["crema-cacao"]
  end

  test "una nuova marca senza valutazione pubblica può prevalere per obiettivo e cede al veto" do
    original = Kitchen.catalog("catalog")["ld-tofu-naturale"]

    new =
      card("Marca Nuova Tofu classico", @soy, %{@panel | "proteins_100g" => 20, "fat_100g" => 5})

    foods =
      Kitchen.catalog("catalog")
      |> Map.take(~w(pane pomodorini olio ld-tofu-naturale))
      |> Map.put(new["id"], new)

    pick = fn body ->
      [recipe] =
        for {_, %{"template" => "tofu-strapazzato"} = r} <-
              DynamicRecipes.candidates(foods, body),
            do: r

      Map.take(recipe["items"], [new["id"], original["id"]]) |> Map.keys()
    end

    targets = %{"set" => true, "kcal" => 2000, "protein" => 210, "fat" => 75}
    body = Map.put(Kitchen.initial(), "targets", targets)
    assert is_number(Dispensa.Equivalents.estimate(original, :recipe))
    assert pick.(body) == [new["id"]]
    assert pick.(put_in(body, ["ratings", new["id"]], 1)) == [original["id"]]
    assert pick.(put_in(body, ["stock", original["id"]], 250)) == [original["id"]]
  end

  test "anche le idee scritte usano una nuova marca di tempeh o seitan" do
    for {name, ingredients, id} <- [
          {"Marca Nuova Tempeh di soia", "Soia, fermenti",
           "idea-spezzatino-tempeh-funghi-pane-tostato"},
          {"Marca Nuova Seitan al naturale", "Glutine di frumento, acqua, sale",
           "idea-seitan-funghi-crema-riso-basmati"}
        ] do
      new = card(name, ingredients)
      [model | rest] = Enum.find(Ideas.all(), &(&1["id"] == id))["items"]
      catalog = Kitchen.catalog("catalog")
      assert Bands.info(new).identity == Bands.info(catalog[model["id"]]).identity
      foods = Map.put(Map.take(catalog, Enum.map(rest, & &1["id"])), new["id"], new)
      {ideas, _} = Ideas.candidates(Kitchen.initial(), foods, %{month: 1})
      assert dish = Enum.find_value(ideas, fn {_, r} -> if r["template"] == id, do: r end)
      assert dish["items"][new["id"]] > 0
      refute Map.has_key?(dish["items"], model["id"])
      assert Planner.suggestible?(dish, foods)
    end
  end

  test "il burger usa i pezzi e i valori della marca scelta, senza copiare la confezione pilota" do
    for {size, protein} <- [{90, 14}, {120, 19}] do
      panel = Map.put(@panel, "proteins_100g", protein)

      assert {:ok, item} =
               discover("Marca Nuova Burger di soia 2 x #{size} g", "Soia, acqua, sale", panel, %{
                 "quantity" => "#{2 * size} g"
               })

      burger = MenuForms.discovered(item)
      assert Bands.info(burger).role == :patty
      assert profile(burger).portion == size
      assert Portions.base(:patty, burger, 110) == size
      assert profile(burger).per_portion["protein"] == protein * size / 100
      assert "bun-burger" in profile(burger).recipes
      assert "panino-burger" in profile(burger).recipes
      refute :microwave_burger in Keyword.keys(Bands.info(burger).roles)

      foods =
        Kitchen.catalog("catalog")
        |> Map.take(~w(off-20836573 pomodorini off-4061459516852 pane insalata hummus))
        |> Map.put(burger["id"], burger)

      dishes =
        Map.new(DynamicRecipes.candidates(foods, Kitchen.initial()), fn {_, r} ->
          {r["template"], r}
        end)

      assert dishes["panino-burger"]["items"][burger["id"]] == size
      dish = dishes["bun-burger"]
      assert dish["items"][burger["id"]] == size

      for portion <- Portions.options(dish, foods, Portions.ratio(2100, 110)),
          do: assert(portion[burger["id"]] == size)

      assert_in_delta Planner.totals(foods, %{burger["id"] => size}).protein,
                      protein * size / 100,
                      0.001
    end
  end

  test "la stima pubblica arriva prima della verifica, con fonte e base esplicite" do
    for {name, role} <- [
          {"Finocchi", :raw_vegetable},
          {"Rosmarino fresco", :spice},
          {"Zucchero semolato", :syrup},
          {"Olio extravergine di oliva", :oil},
          {"Limoni", :lemon}
        ] do
      food = card("Marca Nuova " <> name, name, %{})
      assert food["estimated"] and is_binary(food["nutrition_source"])
      assert food["nutrition_note"] =~ "Stima"
      assert %{eligible: true, role: ^role} = Bands.info(food)
      assert food == MenuForms.discovered(food)
    end

    lemon = card("Limoni", "Limoni", %{})
    assert lemon["sale_pack"] == 250
    assert lemon["pack"] == nil
    assert lemon["kcal"] == 10
    assert Packs.units(lemon) == [{"base", 1}]
    assert Packs.weight_unit(lemon) == "g di succo spremuto"
    assert profile(lemon).basis == "succo spremuto"
  end

  test "nessuna media per prodotti variabili, etichette incoerenti o basi ambigue" do
    for name <- ["Tofu", "Tempeh", "Seitan", "Burger vegetale"] do
      assert {:review, %{"nutrition_checked" => false}} =
               discover(name, @soy, Map.delete(@panel, "fat_100g"))
    end

    for {panel, attrs} <- [
          {%{"fat_100g" => -1}, %{}},
          {%{"proteins_100g" => "?"}, %{}},
          {%{}, %{"quantity" => ""}},
          {%{}, %{"categories_tags" => ["en:frozen-foods"]}},
          {%{}, %{"nutrition_data_per" => "prepared"}}
        ] do
      assert {:review, %{"nutrition_checked" => false}} =
               discover("Finocchi", "Finocchi", panel, attrs)
    end
  end

  test "il riconoscimento non certifica né promuove una scheda personale, duplicata o esclusa" do
    food = card("Tofu naturale")

    for attrs <- [
          %{"manual_only" => true},
          %{"id" => "my-esempio"},
          %{"duplicate_of" => "altro"},
          %{"vegan" => false},
          %{"verdict" => "review"},
          %{"requires_cooking" => true},
          %{"ingredients" => "Soia, latte vaccino"}
        ] do
      item = MenuForms.discovered(Map.merge(food, attrs))
      assert Ingredients.group(%{item["id"] => item}, %{}, true) == %{}
    end

    for name <- [
          "Tortelloni con tofu affumicato",
          "Tofu vellutato al cacao",
          "Crema di tempeh",
          "Tofu in polvere"
        ] do
      item = Map.put(food, "name", name)
      refute FoodIdentity.roles(item)
      roles = Bands.info(MenuForms.discovered(item)).roles
      refute Enum.any?(roles, fn {r, _} -> r in [:tofu, :tempeh, :smoked_tofu, :silken] end), name
    end
  end
end
