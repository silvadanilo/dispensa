defmodule Dispensa.MenuFormsTest do
  use ExUnit.Case, async: true

  alias Dispensa.{
    Bands,
    Barcode,
    DynamicRecipes,
    FoodProfile,
    Kitchen,
    Kitchens,
    MenuForms,
    Offers,
    Packs,
    Planner,
    Portions,
    Stock
  }

  alias DispensaWeb.Display

  @date ~D[2027-01-11]
  @cases [
    {"0520000295676", :tofu, "dinner", 60..240},
    {"8032974016123", :wrap, "dinner", 60..140},
    {"8001120931580", :dry_soup, "dinner", 50..105},
    {"8012666059683", :gnocchi, "dinner", 120..330},
    {"8000633054588", :olives, "dinner", 10..50},
    {"4388860692440", :chocolate, "snack", 5..35},
    {"4056489230915", :chips, "snack", 10..45},
    {"4061459516852", :ketchup, "dinner", 5..25},
    {"20068714", :fruit_juice, "snack", 80..260},
    {"20836573", :bun, "dinner", 55..140}
  ]

  setup_all do
    body = Kitchens.planned(Kitchen.initial(), %{"stores" => [], "favour" => []}, @date)
    %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes"), body: body}
  end

  defp offers(c, id, slot) do
    Offers.find(c.body, @date, slot, c.foods, c.recipes, @date, %{
      query: "",
      with: [id],
      home: false
    }).shop
  end

  test "all ten barcodes produce real replacements even without a preferred store", c do
    for {code, role, slot, range} <- @cases do
      id = "off-" <> code
      food = c.foods[id]
      assert %{eligible: true, role: ^role} = info = Bands.info(food)
      assert food == MenuForms.apply_to(food)
      assert FoodProfile.describe(food, info).portion > 0
      assert [idea | _] = offers(c, id, slot), code
      r = idea.recipe
      items = Kitchen.items(idea.meal, %{r["id"] => r})
      assert round(items[id]) in range
      assert map_size(items) > 1
      assert slot in r["slots"]
      assert Planner.suggestible?(r, c.foods)
      assert r["total"] >= r["minutes"] and r["minutes"] > 0
      assert r["steps"] != [] and Enum.all?(r["steps"], &(String.length(&1) > 10))
      steps = Enum.join(r["steps"], " ")

      case role do
        :ketchup ->
          assert r["template"] == "bun-burger"
          assert steps =~ "ketchup" and steps =~ "burger"

        :dry_soup ->
          assert steps =~ "acqua" and steps =~ "a secco"
          assert Display.serving(food, info, items[id]) =~ "a secco"
          assert r["total"] >= 30

        :gnocchi ->
          assert steps =~ ~r/cuoci|lessa/iu

        :olives ->
          assert Display.serving(food, info, items[id]) =~ "sgocciolati"

        :bun ->
          assert id in r["whole"]

        :fruit_juice ->
          assert food["unit"] == "ml"

        _ ->
          :ok
      end
    end
  end

  @base %{
    "id" => "off-synthetic",
    "name" => "Tofu naturale",
    "ingredients" => "Soia, acqua, aromi, E471",
    "unit" => "g",
    "source" => "https://example.test/label",
    "store" => "Altro",
    "archive" => true,
    "evidence" => "ingredients",
    "manual_only" => true,
    "kcal" => 151,
    "fat" => 9,
    "carbs" => 2,
    "protein" => 15
  }

  test "a trace with parentheses does not hide an ingredient in another sentence" do
    trace = "Soia. Può contenere tracce di cereali (grano, orzo) e latte."
    refute Barcode.blocked?(trace)
    assert Barcode.blocked?(trace <> " Ingredienti della salsa: latte.")

    for panel <- [trace, @base["ingredients"]] do
      assert %{role: :tofu, eligible: true} =
               @base |> Map.put("ingredients", panel) |> MenuForms.apply_to() |> Bands.info()
    end

    for change <- [
          %{"ingredients" => "Soia, latte"},
          %{"ingredients" => "Soia, uova"},
          %{"ingredients" => ""},
          %{"protein" => nil},
          %{"requires_cooking" => true},
          %{"id" => "my-42"},
          %{"archive" => false},
          %{"receipt_confirmation" => true},
          %{"vegan" => false},
          %{"verdict" => "review"},
          %{"name" => "Birra"},
          %{"duplicate_of" => "other"}
        ] do
      source = Map.merge(@base, change)
      assert source == MenuForms.apply_to(source)
      refute Planner.suggestible_food?(source["id"], source)
    end
  end

  test "a plausible energy sum does not validate a panel inconsistent with the ingredients" do
    food =
      Map.merge(@base, %{
        "name" => "Tortelloni vegetali",
        "ingredients" => "Pasta 60% (semola di grano duro, acqua), spinaci",
        "protein" => 0.3,
        "fat" => 2,
        "carbs" => 2,
        "kcal" => 27
      })

    assert :nutrition in MenuForms.barriers(food)
    assert MenuForms.apply_to(food) == food
  end

  test "diced tomato is a sauce and sweet soy sauce is not breakfast milk" do
    tomato = Map.merge(@base, %{"name" => "Dadolata", "ingredients" => "Pomodori a cubetti"})
    assert [sauce: _] = MenuForms.classify(tomato)

    soy =
      Map.merge(@base, %{
        "name" => "Soja sucrée",
        "ingredients" => "Sucre, sauce soja",
        "unit" => "ml",
        "kcal" => 260
      })

    assert [soy_sauce: _] = MenuForms.classify(soy)
  end

  test "formats refer to the product, not an incidental ingredient" do
    for {name, role} <- [
          {"Bastoncini di crusca", :cereal},
          {"Clementine biologiche", :fruit},
          {"Burger buns integrali", :bun},
          {"Burger di lenticchie", :patty},
          {"Zuppa pronta", :ready_soup},
          {"Patate al vapore", :oven_potatoes},
          {"Condimento per riso", :pickled},
          {"Pasta di semola integrale", :fresh_pasta},
          {"Tofu di ceci", :strips},
          {"Ketchup", :ketchup}
        ] do
      food =
        Map.merge(@base, %{
          "name" => name,
          "unit" => if(role == :ketchup, do: "ml", else: "g"),
          "kcal" => if(role == :fresh_pasta, do: 280, else: 130)
        })

      assert [{^role, _} | _] = MenuForms.classify(food)
    end
  end

  test "a measured piece cannot be split and packs are rounded only after stock", c do
    bun = MenuForms.apply_to(Map.merge(@base, %{"name" => "Burger Buns 4 x 75 g", "pack" => 300}))
    assert Packs.piece(bun) == 75
    assert Portions.base(:bun, bun, 85) == 75
    assert Portions.base(:bun, %{bun | "name" => "Burger Buns"}, 85) == 85
    id = "off-4061459516852"
    assert [offer | _] = offers(c, id, "lunch")
    r = offer.recipe
    items = Kitchen.items(offer.meal, %{r["id"] => r})
    at_home = put_in(c.body, ["stock"], r["items"])

    assert Enum.any?(DynamicRecipes.candidates(c.foods, at_home, true), fn {_, x} ->
             x["template"] == "bun-burger" and Map.has_key?(x["items"], id)
           end)

    assert Kitchen.shopping(%{"0-lunch" => offer.meal}, %{r["id"] => r}, c.foods, items) == []
    stock = %{id => items[id] - 1}
    rows = Kitchen.shopping(%{"0-lunch" => offer.meal}, %{r["id"] => r}, c.foods, stock)
    row = Enum.find(rows, &(&1.id == id))
    assert row.need == 1 and row.packs == 1 and row.buy == c.foods[id]["pack"]
    balance = Stock.reserve(Stock.new(%{id => stock[id] + row.buy}), items, 0, %{})
    assert balance.left[id] == row.buy - 1
    assert offers(%{c | body: put_in(c.body, ["ratings", id], 1)}, id, "lunch") == []
  end
end
