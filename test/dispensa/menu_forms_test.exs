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

  test "bread requiring heat and topped pizzas have their own baked meals", c do
    for {id, template, portion} <- [
          {"off-8024370061234", "pane-infornato", 80..180},
          {"off-8051597880102", "pizza-insalata", 145..315},
          {"off-7613036865531", "sfoglia", 65..145}
        ] do
      assert [idea | _] = offers(c, id, "dinner")
      recipe = idea.recipe
      assert recipe["template"] == template
      assert Enum.join(recipe["steps"], " ") =~ "forno"
      assert recipe["total"] > recipe["minutes"]
      assert round(Kitchen.items(idea.meal, %{recipe["id"] => recipe})[id]) in portion
    end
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
          assert r["template"] in ["bun-burger", "burger-cipolle-croccanti"]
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

  test "frozen vegetables and prepared dishes are served cooked, not as ice cream", c do
    for {code, role} <- [
          {"8003495535219", :breaded_vegetable},
          {"8003495535226", :breaded_vegetable},
          {"8003495534410", :frozen_vegetable},
          {"8053369400013", :spring_rolls}
        ] do
      id = "cf-" <> code
      food = c.foods[id]
      assert %{eligible: true, role: ^role} = Bands.info(food)
      assert [idea | _] = offers(c, id, "dinner"), code
      assert Kitchen.items(idea.meal, %{idea.recipe["id"] => idea.recipe})[id] > 0
      assert Enum.join(idea.recipe["steps"], " ") =~ ~r/cuoci|cottura/iu
      refute "snack" in idea.recipe["slots"]
    end
  end

  test "the culinary form takes precedence over broad categories and misleading product names",
       c do
    for {id, role} <- [
          {"cf-4001686017043", :candy},
          {"cf-8002213016504", :flour},
          {"cf-8000935403053", :savory_spread},
          {"off-8001120653970", :savory_spread},
          {"off-8003799143035", :fresh_vegetable},
          {"off-4388860711424", :fresh_vegetable},
          {"off-1230000068277", :plant_mince},
          {"off-8027403006936", :crackers},
          {"off-8000571082957", :risotto},
          {"off-14112171", :pasta},
          {"off-8001120866240", :sundried_tomato},
          {"off-8005360003601", :savory_spread},
          {"off-3560071489229", :steamed_dumplings},
          {"off-3270190024989", :frozen_vegetable}
        ] do
      assert %{eligible: true, role: ^role} = Bands.info(c.foods[id])
    end

    assert Barcode.blocked?("Spigole, acqua, sale")
    refute Barcode.blocked_name?(c.foods["off-8027403006936"])
    assert c.foods["off-14112171"]["nutrition_source"] =~ "/3.jpg"
    assert c.foods["off-14112171"]["protein"] == 14
  end

  test "complete panels recover food with a commercial name into a plausible meal", c do
    for {id, role, slot, range} <- [
          {"cf-8006862008965", :salad, "dinner", 20..200},
          {"cf-8006862002154", :salad, "dinner", 20..200},
          {"cf-8001440009853", :legume, "dinner", 60..300},
          {"cf-3083681068184", :corn, "dinner", 20..200},
          {"cf-0000080298311", :jam, "breakfast", 5..60},
          {"cf-8030705019924", :pasta, "dinner", 40..150},
          {"off-8001200024133", :pasta, "dinner", 40..150},
          {"off-5600872800330", :nut_spread, "breakfast", 5..50},
          {"cf-8003130126550", :chips, "snack", 5..50},
          {"cf-8001060004474", :olives, "dinner", 5..60},
          {"cf-0000080937579", :ready_sauce, "dinner", 30..200},
          {"cf-8012666009947", :starch, "dinner", 2..30},
          {"cf-8002411102245", :oven_potatoes, "dinner", 80..350}
        ] do
      food = c.foods[id]
      assert %{eligible: true, role: ^role} = Bands.info(food)
      assert Planner.suggestible_food?(id, food)
      assert [idea | _] = offers(c, id, slot), id
      recipe = idea.recipe
      items = Kitchen.items(idea.meal, %{recipe["id"] => recipe})
      assert round(items[id]) in range
      assert map_size(items) > 1
      assert Planner.suggestible?(recipe, c.foods)
      assert recipe["steps"] != []
    end

    assert c.foods["cf-8006862008965"]["ingredients"] =~ "Indivia"
    assert c.foods["cf-8006862008965"]["pack"] == 170
    refute Bands.info(c.foods["off-0811961022631"]).eligible
    refute Bands.info(c.foods["off-8004263674864"]).eligible
    refute Bands.info(c.foods["off-8017596013408"]).eligible
  end

  test "the random review recovers known vegan forms in genuine meal replacements", c do
    for {id, role, slot, range} <- [
          {"off-8009149000195", :cornmeal, "dinner", 40..150},
          {"off-8413122709225", :jam, "breakfast", 5..60},
          {"off-8004151000010", :coffee, "breakfast", 10..120},
          {"off-8009750901751", :dried_fruit, "snack", 5..80},
          {"off-8057733610077", :stock_cube, "dinner", 1..6},
          {"off-8002622031082", :savory_spread, "dinner", 5..70},
          {"off-8032853504543", :sweet_spread, "breakfast", 5..60},
          {"off-8000047101236", :wrap, "dinner", 40..200},
          {"off-8006040485007", :drink, "breakfast", 80..350},
          {"off-8055118488068", :ready_soup, "dinner", 100..500},
          {"off-8009550000074", :starch, "dinner", 2..30},
          {"off-4640071950192", :cooking_cream, "dinner", 10..120},
          {"cf-8004690610008", :pasta, "dinner", 35..180},
          {"off-8009004800137", :coffee, "breakfast", 10..120},
          {"cf-8014601011565", :flour, "dinner", 30..150},
          {"cf-3560070449392", :seasoned_vegetable, "dinner", 20..200}
        ] do
      food = c.foods[id]
      assert %{eligible: true, role: ^role} = Bands.info(food), id
      assert Planner.suggestible_food?(id, food)
      assert [idea | _] = offers(c, id, slot), id
      recipe = idea.recipe
      items = Kitchen.items(idea.meal, %{recipe["id"] => recipe})
      assert round(items[id]) in range, id
      assert map_size(items) > 1
      assert Planner.suggestible?(recipe, c.foods)
      assert recipe["steps"] != []
    end

    for id <- ~w(off-8004151000010 off-8009004800137) do
      food = c.foods[id]
      assert food["unit"] == "ml"
      assert food["estimated"] == true
      assert food["as_sold_nutrition"]["unit"] == "g"
      assert food["as_sold_nutrition"]["kcal"] > 300
      assert food["nutrition_source"] =~ "174139"
      assert food["pack"] == nil
    end

    for id <-
          ~w(off-0810104622370 off-8005493004308 off-8017596005427 off-8034139270913 off-8001551020167) do
      refute Bands.info(c.foods[id]).eligible, id
    end

    cream = c.foods["off-8032853504543"]
    refute Barcode.blocked_name?(cream)
    contradictory = Map.merge(cream, %{"ingredients" => "Latte vaccino", "manual_only" => true})
    assert MenuForms.apply_to(contradictory)["manual_only"]
  end

  test "soluble herbal tea is prepared with water using the packet's dry amount", c do
    id = "cf-8001840326376"
    food = c.foods[id]
    assert %{eligible: true, role: :soluble} = Bands.info(food)
    assert food["unit"] == "g"
    assert [idea | _] = offers(c, id, "snack")
    recipe = idea.recipe
    items = Kitchen.items(idea.meal, %{recipe["id"] => recipe})
    assert round(items[id]) in 3..10
    assert Enum.join(recipe["steps"]) =~ "acqua"
  end

  test "the rejected animal products are absent from the shared catalogue", c do
    codes = ~w(80475941 8012666073146 8001186033204 8012666073139 8051827390845
      8002202004185 3560070823765 8001115177207 8711239049471)

    refute Enum.any?(c.foods, fn {_, food} -> food["barcode"] in codes end)

    for name <- ~w(mazzancolle totani branzino orata trippa scampi) do
      assert Barcode.blocked?(name)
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

  test "SpesaVeg photos retain basis, edible packs and distinct product variants" do
    foods = Kitchen.catalog("catalog")

    assert %{
             "pack" => 500.0,
             "unit" => "g",
             "kcal" => 349,
             "carbs" => 67,
             "fat" => 2,
             "protein" => 12,
             "nutrition_source" => photo
           } = foods["off-8001300401407"]

    assert photo =~ "/800/130/040/1407/nutrition_it.7."
    assert %{"pack" => nil, "unit" => "g", "fat" => 100} = foods["off-8002330061098"]
    assert %{"drained_g" => 240, "pack" => 240.0} = foods["off-4335619146693"]
    assert is_nil(foods["off-3041263932575"]["sugars"])
    assert foods["off-8012666009893"]["kcal"] == 409
    assert foods["off-8020926003598"]["roles"] == [["pizza_base", "base per pinsa"]]
    assert foods["off-8005110007248"]["roles"] == [["ready_soup", "pisarei e fagioli"]]
  end

  test "a sweet onion is a condiment and remilled semolina is flour" do
    for {name, expected} <- [
          {"Cipolla rossa caramellata", :dip},
          {"Semola rimacinata di grano duro", :flour},
          {"Farina W 170", :flour},
          {"Farina tipo 00", :flour}
        ] do
      assert [{^expected, _}] =
               MenuForms.classify(Map.merge(@base, %{"name" => name, "kcal" => 340}))
    end
  end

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

  test "a sweet has a breakfast, a snack and separate portions at the end of real meals", c do
    code = "8002114990026"
    id = "off-" <> code
    f = c.foods[id]
    assert f["source"] == Dispensa.Discovery.Carrefour.snapshot()[code]["url"]
    assert f["index_source"] == "https://spesaveg.com/prodotto/" <> code
    assert {f["pack"], f["unit"], f["kcal"], f["protein"]} == {750, "g", 377, 8.1}
    assert %{eligible: true, role: :pastry, band: "D"} = info = Bands.info(f)
    assert Bands.shape(info) == :pacco
    assert Bands.many(info.band) == "Dolci"
    assert FoodProfile.describe(f, info).portion == 50

    for {slot, range} <- [
          {"breakfast", 40..95},
          {"snack", 25..65},
          {"lunch", 35..35},
          {"dinner", 35..35}
        ] do
      assert [o | _] = offers(c, id, slot)
      r = o.recipe
      recipes = %{r["id"] => r}
      items = Kitchen.items(o.meal, recipes)
      assert round(items[id]) in range
      assert map_size(items) > 1
      assert Planner.suggestible?(r, c.foods)

      if slot in ~w(lunch dinner) do
        assert r["dessert"] == id
        assert List.last(r["steps"]) =~ "a parte"

        assert_in_delta Planner.totals(c.foods, items).kcal -
                          Planner.totals(c.foods, Map.delete(items, id)).kcal,
                        131.95,
                        0.001

        assert [] == Kitchen.shopping(%{("0-" <> slot) => o.meal}, recipes, c.foods, items)

        assert [%{need: 35, packs: 1, buy: 750}] =
                 Kitchen.shopping(
                   %{("0-" <> slot) => o.meal},
                   recipes,
                   c.foods,
                   Map.delete(items, id)
                 )
      end
    end

    assert offers(%{c | body: put_in(c.body, ["ratings", id], 1)}, id, "dinner") == []
  end

  test "receipt identity stays separate from a portion, with no guessed drained yield", c do
    for {id, slot} <- [
          {"ld-banane-bio", "breakfast"},
          {"ld-lattughino-bio", "dinner"},
          {"ld-champignons-terza", "dinner"},
          {"ld-zuppa-con-lenticchie", "lunch"},
          {"ld-spremuta-arancia-1l", "snack"}
        ] do
      assert c.foods[id]["receipt_confirmation"]
      assert [o | _] = offers(c, id, slot)
      assert o.recipe["items"][id] > 0
    end

    mushrooms = c.foods["ld-champignons-terza"]
    assert mushrooms["weight_basis"] == "drained"
    assert is_nil(mushrooms["pack"])
  end

  test "a plant alternative needs qualifying evidence and a usable panel", c do
    for {code, role, slot} <-
          [
            {"03251331", :drink, "breakfast"},
            {"8053853072078", :sandwich_slice, "lunch"},
            {"8054314401420", :egg_mix, "dinner"}
          ] ++
            Enum.map(
              ~w(0701197223356 0701197223417 0701197223431 0701197223455 0701197223486),
              &{&1, :grated, "dinner"}
            ) do
      id = "off-" <> code
      assert %{role: ^role, eligible: true} = info = Bands.info(c.foods[id])
      assert FoodProfile.describe(c.foods[id], info).portion > 0
      assert [o | _] = offers(c, id, slot)
      steps = Enum.join(o.recipe["steps"], " ")
      if role == :egg_mix, do: assert(steps =~ "acqua fredda" and steps =~ "cottura")
      if role == :grated, do: assert(steps =~ "grattugi")
    end

    f =
      Map.merge(@base, %{
        "name" => "Affettato al prosciutto crudo",
        "off_categories" => ["en:meat-alternatives"]
      })

    assert :vegan in MenuForms.barriers(f)
    qualified = Map.put(f, "off_vegan_tag", true)
    refute :vegan in MenuForms.barriers(qualified)

    for ingredient <- ["Soia, prosciutto crudo", "Soia, latte", "Soia, albume d’uovo"] do
      unsafe = Map.put(qualified, "ingredients", ingredient)
      assert :vegan in MenuForms.barriers(unsafe)
      assert MenuForms.apply_to(unsafe)["manual_only"]
    end
  end

  test "OFF parent categories cannot turn raw dough into a snack or fruit into deli slices" do
    base =
      Map.merge(@base, %{
        "off_vegan_tag" => true,
        "off_categories" => ["en:sweet-pastries-and-pies"],
        "kcal" => 345
      })

    assert [] == MenuForms.classify(Map.put(base, "name", "Brisèe rotonda"))

    assert [dried_fruit: _] =
             MenuForms.classify(
               Map.merge(base, %{
                 "name" => "Kiwi dried slices",
                 "ingredients" => "Kiwi, zucchero",
                 "off_categories" => ["en:dried-fruits"]
               })
             )
  end

  test "dry sheets, fresh sheets and cooked squash lead to different preparations", c do
    for {code, role, template} <- [
          {"8003039016242", :fresh_lasagne, "lasagne-zucca"},
          {"3560071360757", :lasagne, "lasagne-legumi"},
          {"8012169001301", :cannelloni, "cannelloni-tofu"},
          {"3083681141948", :roasted_squash, "zucca-rosolata"}
        ] do
      id = "off-" <> code
      assert %{eligible: true, role: ^role} = Bands.info(c.foods[id])
      assert [o | _] = offers(c, id, "dinner")
      assert o.recipe["template"] == template
      assert o.recipe["items"][id] > 0
    end

    assert MenuForms.classify(%{
             @base
             | "name" => "Lasagne al ragù vegetale",
               "ingredients" => "Semola, pomodoro, legumi",
               "kcal" => 340
           }) == []

    refute Barcode.blocked?("Semoule. Peut contenir des traces d'œufs.")
    assert Barcode.blocked?("Semola, uova. Peut contenir des traces de soja.")
  end

  test "pure erythritol is measured in grams and baked in a complete recipe", c do
    id = "off-8054181989441"
    f = c.foods[id]
    assert %{eligible: true, role: :erythritol} = info = Bands.info(f)
    assert FoodProfile.describe(f, info).portion == 5
    assert FoodProfile.scale(f, 5)["kcal"] == 0
    assert FoodProfile.scale(f, 5)["carbs"] > 4
    refute Portions.whole_pack(f)

    for slot <- ["breakfast", "snack"] do
      assert [o | _] = offers(c, id, slot)
      r = o.recipe
      assert r["name"] =~ "Tortino"
      assert r["items"][id] in 2..8
      assert map_size(r["items"]) == 5
      assert r["total"] >= 30 and r["minutes"] == 8
      assert Enum.join(r["steps"]) =~ "180 °C"
    end

    for change <- [
          %{"kcal" => 400},
          %{"kcal" => nil},
          %{"protein" => nil},
          %{"ingredients" => "Eritritolo, zucchero"}
        ] do
      assert :nutrition in MenuForms.barriers(Map.merge(f, change))
    end

    assert :nutrition in MenuForms.barriers(c.foods["off-8009750251672"])
  end

  test "the ingredient list and the category distinguish sweet from savoury snacks", c do
    assert Bands.info(c.foods["off-4099200065878"]).role == :cereal
    assert Bands.info(c.foods["off-8017977034169"]).role == :crackers
    assert Bands.info(c.foods["off-8017995101591"]).role == :savory_spread
    assert Bands.info(c.foods["off-8020340481828"]).role == :pasta
  end

  test "catalogue variants with misleading or incomplete names use the verified culinary form",
       c do
    for {id, role} <- [
          {"off-8022780020513", :fruit},
          {"off-8013455900094", :chips},
          {"cf-8000605820388", :crackers},
          {"off-7613035382923", :pizza_dough},
          {"off-8002885008340", :cakes},
          {"off-8033210891702", :glaze},
          {"off-3831001845652", :cookies},
          {"off-8054144880129", :grated},
          {"off-7000334774182", :beverage},
          {"off-8002885001945", :flour},
          {"off-4056489487364", :cinnamon},
          {"off-8001840340396", :infusion},
          {"off-8010247011204", :cookies},
          {"off-2003020035364", :glaze},
          {"off-8055687420063", :flatbread}
        ] do
      assert %{eligible: true, role: ^role} = Bands.info(c.foods[id]), id
    end

    pineapple = c.foods["off-8022780020513"]
    assert pineapple["weight_basis"] == "drained"
    assert [idea | _] = offers(c, pineapple["id"], "breakfast")
    assert Enum.join(idea.recipe["steps"], " ") =~ "Sgocciola la frutta"

    bar = c.foods["off-8016225365703"]
    assert Bands.info(bar).role == :bar
    assert [idea | _] = offers(c, bar["id"], "snack")
    assert idea.recipe["items"][bar["id"]] == 25
    assert bar["id"] in idea.recipe["whole"]

    cola = c.foods["off-8019730010670"]
    assert cola["name"] == "Casado Cola"
    assert cola["unit"] == "ml" and cola["pack"] == 2_000
    assert cola["kcal"] == 16 and cola["sugars"] == 3.8
    assert Bands.info(cola).role == :beverage

    chicory = c.foods["off-8025658022213"]
    assert %{eligible: true, role: :coffee} = Bands.info(chicory)
    assert chicory["unit"] == "ml" and chicory["estimated"]
    assert chicory["as_sold_nutrition"]["kcal"] == 335
    assert chicory["as_sold_nutrition"]["pack"] == 250
    refute chicory["pack"]
    assert [idea | _] = offers(c, chicory["id"], "breakfast")
    assert Enum.join(idea.recipe["steps"], " ") =~ "moka"
  end

  test "concentrated drinks are measured before dilution and have an actual snack", c do
    for {id, unit, kcal} <- [
          {"off-8006063902901", "g", 200},
          {"off-8718692610729", "ml", 280}
        ] do
      food = c.foods[id]
      assert %{eligible: true, role: :soluble} = info = Bands.info(food)
      assert food["weight_basis"] == "as_sold" and food["unit"] == unit
      assert food["kcal"] == kcal
      assert FoodProfile.describe(food, info).portion == 15
      refute Portions.whole_pack(food)
      assert [idea | _] = offers(c, id, "snack")
      assert idea.recipe["items"][id] > 0
      assert Enum.join(idea.recipe["steps"], " ") =~ "diluizione"
      assert [] == MenuForms.classify(Map.delete(food, "weight_basis"))
    end
  end

  test "retail products are recovered from their verified form and composition", c do
    for {id, role} <- [
          {"cf-8004690278246", :flour},
          {"cf-8001250120540", :pasta},
          {"cf-8001250120731", :small_pasta},
          {"cf-8001250120809", :small_pasta},
          {"cf-8012666061907", :flour},
          {"cf-8014601046208", :flour},
          {"cf-8012666029891", :capers},
          {"cf-8012666025848", :pickled},
          {"cf-8005120225564", :dried_fruit},
          {"cf-8028618005158", :trail_mix},
          {"cf-8012666028108", :salad},
          {"off-8006040414069", :yogurt},
          {"off-4056489749455", :choc_drink},
          {"off-8006040259080", :soft_cheese},
          {"off-8012666049356", :ready_meal},
          {"cf-8012666053490", :oven_meal},
          {"off-8003495510995", :soup_mix},
          {"off-8001735026237", :savory_nuts}
        ] do
      assert %{eligible: true, role: ^role} = Bands.info(c.foods[id]), id
    end

    assert c.foods["off-3560070026142"]["manual_only"]
    assert :confirmation in MenuForms.barriers(c.foods["off-3560070026142"])
    assert c.foods["off-4056489469087"]["manual_only"]

    stock = c.foods["cf-8003802021428"]
    assert %{eligible: true, role: :stock_cube} = Bands.info(stock)
    assert stock["unit"] == "g" and stock["pack"] == 200 and stock["estimated"]
    assert stock["as_prepared_nutrition"]["unit"] == "ml"
    assert stock["salt"] == 56.25
  end

  test "already seasoned main dishes receive a side or finishing ingredient, not another sauce",
       c do
    for id <- ["cf-8012666053490", "off-8012666049356", "off-8014741931297"] do
      info = Bands.info(c.foods[id])
      complete = %{"U" => {info, id}}

      refute Dispensa.Plates.accompaniments_fit?(
               Map.put(complete, "T", {%{role: :ready_sauce}, "sauce"})
             )

      assert Dispensa.Plates.accompaniments_fit?(Map.put(complete, "T", {%{role: :oil}, "oil"}))
      assert [idea | _] = offers(c, id, "dinner"), id

      for item <- Map.keys(idea.recipe["items"]), item != id do
        refute Bands.info(c.foods[item]).role in [:ready_sauce, :rich_sauce, :sauce, :pesto], id
      end
    end
  end

  test "recovered products can be used with their associated supermarket as a strict constraint",
       c do
    for {id, store, slot} <- [
          {"cf-8001250120540", "Carrefour", "dinner"},
          {"off-4056489749455", "Lidl", "snack"},
          {"off-8002330005771", "Esselunga", "dinner"}
        ] do
      body =
        Kitchens.planned(
          Kitchen.initial(),
          %{"stores" => [store], "only_stores" => true, "favour" => []},
          @date
        )

      assert [idea | _] = offers(%{c | body: body}, id, slot), id
      items = Kitchen.items(idea.meal, %{idea.recipe["id"] => idea.recipe})
      assert items[id] > 0
      assert Dispensa.Stores.outside_items(items, c.foods, [store]) == []
      assert idea.recipe["steps"] != []
    end
  end

  test "taco shells and fresh foods generate meals with their own preparation", c do
    body =
      Kitchens.planned(
        Kitchen.initial(),
        %{"stores" => ["Carrefour"], "only_stores" => true, "favour" => []},
        @date
      )

    id = "cf-7311312008220"
    assert [idea | _] = offers(%{c | body: body}, id, "dinner")
    r = idea.recipe
    items = Kitchen.items(idea.meal, %{r["id"] => r})
    assert items[id] == 45
    assert id in r["whole"]
    assert Dispensa.Stores.outside_items(items, c.foods, ["Carrefour"]) == []
    assert Enum.any?(Dispensa.Tools.needed(r), &("forno" in &1))

    for {id, slot, range, wording} <- [
          {"fr-castagne", "snack", 40..130, ~r/lessa.*25–35 minuti/iu},
          {"fr-cipolle", "dinner", 10..75, ~r/soffritto/iu},
          {"fr-limoni", "dinner", 3..20, ~r/polpa edibile/iu},
          {"fr-lime", "dinner", 3..20, ~r/polpa edibile/iu}
        ] do
      assert [idea | _] = offers(c, id, slot), id
      r = idea.recipe
      items = Kitchen.items(idea.meal, %{r["id"] => r})
      assert round(items[id]) in range
      assert Enum.join(r["steps"], " ") =~ wording
      assert Planner.suggestible?(r, c.foods)
    end
  end

  test "verified food forms and translated names produce real meals", c do
    for {id, role, slot, range} <- [
          {"cf-3560070582730", :cereal, "breakfast", 25..95},
          {"cf-8000121800024", :sweetener_blend, "breakfast", 1..5},
          {"cf-8021581110492", :cakes, "snack", 10..75},
          {"cf-8033971233230", :crackers, "snack", 10..70},
          {"off-0202017353074", :crispy_onion, "dinner", 3..15},
          {"off-8001010078074", :glaze, "dinner", 3..20},
          {"off-8002330008895", :puree, "snack", 40..150},
          {"off-8003170017030", :citrus_pulp, "dinner", 3..20},
          {"off-8005110004018", :ready_soup, "dinner", 130..620},
          {"off-8008705009108", :roasted_pulses, "snack", 10..60},
          {"off-8024985010528", :puree, "snack", 40..150}
        ] do
      assert %{eligible: true, role: ^role} = Bands.info(c.foods[id])
      assert [idea | _] = offers(c, id, slot), id
      r = idea.recipe
      items = Kitchen.items(idea.meal, %{r["id"] => r})
      assert round(items[id]) in range, id
      assert Planner.suggestible?(r, c.foods)
    end

    assert c.foods["off-8003170017030"]["pack"] == nil
    assert c.foods["off-8003170017030"]["sale_pack"] == 500
    assert c.foods["off-8003170017030"]["weight_basis"] == "pulp"
    assert Dispensa.Invention.Checks.portion(c.foods["cf-8000121800024"]) == %{massimo: 5}
  end

  test "retailer supplements require labelled quantities and preserve limits", c do
    cards = Jason.decode!(File.read!("priv/products/carrefour_spesaveg.json"))

    for card <- cards do
      code = card["barcode"]
      assert {^code, _} = Dispensa.Discovery.Carrefour.listing(card["source"])
      assert Barcode.normalize(code) == code
      assert MenuForms.barriers(card) == []
      assert card["pack"] > 0 and card["unit"] in ["g", "ml"]
      assert card["estimated"] == false
      assert Enum.all?(~w(kcal protein carbs fat), &is_number(card[&1]))
    end

    assert Bands.info(c.foods["cf-8052575090025"]).role == :jam
    assert Packs.piece(c.foods["cf-8012666054428"]) == 75
    assert Packs.piece(c.foods["cf-8027890009151"]) == 100
    refute c.foods["cf-8032804430471"]["salt"]
    tacos = c.foods["cf-7311312008220"]
    assert %{eligible: true, role: :taco_shell} = Bands.info(tacos)
    assert Packs.piece(tacos) == 11.25
    assert tacos["whole_pieces"]
    assert tacos["cooked_in_recipe"]
  end

  test "retailer panels distinguish ready drinks, dry mixes and cooked foods", c do
    for {id, role} <- [
          {"cf-8001440137006", :beverage},
          {"cf-5449000164124", :beverage},
          {"cf-8000340571019", :fruit_juice},
          {"cf-0000080682059", :vinegar},
          {"off-8017596015631", :spice},
          {"off-20535179", :stew_fruit},
          {"cf-8012666053070", :slow_grain},
          {"cf-8008703002606", :dry_soup},
          {"cf-8008703002637", :risotto},
          {"cf-8008481809824", :ready_meal},
          {"off-8049033280012", :oven_meal},
          {"off-8025916303306", :oven_potatoes},
          {"off-8002785008402", :grain}
        ] do
      assert %{eligible: true, role: ^role} = Bands.info(c.foods[id]), id
    end

    quinoa = c.foods["off-8002785008402"]
    assert quinoa["weight_basis"] == "drained"
    assert quinoa["pack"] == 240 and quinoa["sale_pack"] == 400
    assert quinoa["kcal"] == 42
    assert c.foods["off-8025916303306"]["cooked_in_recipe"]
    assert c.foods["off-8049033280012"]["cooked_in_recipe"]
    refute Bands.info(c.foods["off-5060335632685"]).eligible
    refute Bands.info(c.foods["cf-5410228235927"]).eligible
  end

  test "culinary forms preserve drained portions, individual sheets and dough ingredients", c do
    for {id, role} <- [
          {"cf-8012666011032", :rich_sauce},
          {"cf-8012666027163", :sundried_tomato},
          {"cf-4002359021862", :ready_meal},
          {"cf-8053369401744", :spring_rolls},
          {"cf-4013200880040", :rice_paper},
          {"cf-8016225000208", :sugar},
          {"off-8001120833112", :baking_yeast},
          {"cf-8003000368103", :baking_starter},
          {"off-8002330099008", :puree},
          {"off-3560070259564", :stew_fruit},
          {"off-8001120713834", :ready_vegetable}
        ] do
      assert %{eligible: true, role: ^role} = Bands.info(c.foods[id]), id
    end

    assert c.foods["cf-8012666027163"]["weight_basis"] == "drained"
    assert Packs.piece(c.foods["cf-4013200880040"]) == 50 / 9
    assert Portions.base(:rice_paper, c.foods["cf-4013200880040"], 40) == 39
    assert Packs.piece(c.foods["cf-4002359021862"]) == 160
    assert c.foods["cf-8053369401744"]["cooked_in_recipe"]

    for {id, store, slot} <- [
          {"cf-4013200880040", "Carrefour", "dinner"},
          {"cf-8016225000208", "Carrefour", "breakfast"},
          {"off-8001120833112", "Coop", "breakfast"}
        ] do
      body =
        Kitchens.planned(Kitchen.initial(), %{"stores" => [store], "only_stores" => true}, @date)

      assert [idea | _] = offers(%{c | body: body}, id, slot), id
      items = Kitchen.items(idea.meal, %{idea.recipe["id"] => idea.recipe})
      assert items[id] > 0
      assert Dispensa.Stores.outside_items(items, c.foods, [store]) == []
      assert idea.recipe["steps"] != []
    end
  end

  test "retail labels preserve edible quantities and distinguish mixes and ready drinks", c do
    for {id, role} <- [
          {"cf-8009004809598", :stock_cube},
          {"cf-8005110550515", :sauce},
          {"cf-8005120208468", :nuts},
          {"cf-5997347541202", :seeds},
          {"cf-8000080004372", :jam},
          {"cf-8022780020223", :fruit},
          {"off-4056489509936", :drink},
          {"off-8006280060019", :popping},
          {"off-8000550503213", :coffee},
          {"off-8006805220027", :beverage},
          {"cf-8006890383867", :beverage},
          {"cf-8896860365579", :patty_mix},
          {"cf-8009550006403", :batter},
          {"cf-8003440136911", :candy}
        ] do
      assert %{eligible: true, role: ^role} = Bands.info(c.foods[id]), id
    end

    assert Packs.piece(c.foods["cf-8005110550515"]) == 220

    assert %{"pack" => nil, "sale_pack" => 750.0, "weight_basis" => "pulp"} =
             c.foods["cf-8005120208468"]

    assert %{"pack" => 565.0, "weight_basis" => "as_sold"} = c.foods["cf-8022780020223"]
    assert c.foods["off-8006280060019"]["cooked_in_recipe"]
    assert c.foods["off-8000550503213"]["estimated"]
    assert c.foods["off-8000550503213"]["as_sold_nutrition"]["unit"] == "g"
    assert c.foods["off-8006805220027"]["unit"] == "ml"
    assert c.foods["off-8006805220027"]["unit_source"]
    assert c.foods["cf-8003440136911"]["whole_pieces"]
    assert Packs.piece(c.foods["cf-8003440136911"]) == 15
    refute Bands.info(c.foods["cf-5410228235927"]).eligible
    refute Bands.info(c.foods["cf-8001620024218"]).eligible

    for {id, store, slot} <- [
          {"cf-8022780020223", "Carrefour", "breakfast"},
          {"cf-8006890383867", "Carrefour", "snack"},
          {"off-8006280060019", "Conad", "snack"}
        ] do
      body =
        Kitchens.planned(
          Kitchen.initial(),
          %{"stores" => [store], "only_stores" => true},
          @date
        )

      assert [idea | _] = offers(%{c | body: body}, id, slot), id
      items = Kitchen.items(idea.meal, %{idea.recipe["id"] => idea.recipe})
      assert items[id] > 0
      assert Dispensa.Stores.outside_items(items, c.foods, [store]) == []
      assert idea.recipe["steps"] != []
    end
  end

  test "dry cereals, composite soups and snacks retain their verified preparation", c do
    for {id, role} <- [
          {"off-4335619349506", :roasted_soy},
          {"off-8001300417491", :slow_grain},
          {"off-8017596030931", :dry_grain},
          {"off-8017596031075", :dry_grain},
          {"off-8002670502640", :soup_mix},
          {"off-8002330004651", :baking_starter},
          {"off-8012666013548", :coffee},
          {"off-8019730096971", :soluble},
          {"off-3560071150495", :infusion},
          {"off-8013624011019", :dry_grain},
          {"off-4099200857411", :filled_pasta},
          {"cf-8052745709047", :soft_cheese},
          {"cf-8007640825569", :bar}
        ] do
      assert %{eligible: true, role: ^role} = Bands.info(c.foods[id]), id
    end

    assert c.foods["off-8001300417491"]["previous_ingredients"] =~ "50 minuti"
    assert c.foods["off-8017596030931"]["previous_ingredients"] =~ "30-35 minuti"
    assert c.foods["off-8012666013548"]["as_sold_nutrition"]["pack"] == 500
    assert c.foods["off-8012666013548"]["unit"] == "ml"
    assert c.foods["off-8019730096971"]["unit"] == "g"
    assert Packs.piece(c.foods["off-8002330004651"]) == 12.5

    for {id, store, slot} <- [
          {"off-4335619349506", "Lidl", "snack"},
          {"off-8017596031075", "Eurospin", "dinner"},
          {"off-8002670502640", "Coop", "dinner"}
        ] do
      body =
        Kitchens.planned(
          Kitchen.initial(),
          %{"stores" => [store], "only_stores" => true},
          @date
        )

      assert [idea | _] = offers(%{c | body: body}, id, slot), id
      items = Kitchen.items(idea.meal, %{idea.recipe["id"] => idea.recipe})
      assert items[id] > 0
      assert Dispensa.Stores.outside_items(items, c.foods, [store]) == []
      assert idea.recipe["steps"] != []
    end
  end

  test "soluble coffee instructions and sugar-free candy panels do not create false exclusions",
       c do
    for id <- ~w(off-8002330025731 off-8007100050296) do
      food = c.foods[id]
      assert %{eligible: true, role: :soluble} = Bands.info(food)
      refute Barcode.blocked_name?(food)

      assert Barcode.blocked_name?(
               Map.put(food, "ingredients", "Caffè solubile, latte in polvere")
             )
    end

    for id <- ~w(off-8002895081647 off-80852773) do
      food = c.foods[id]
      assert %{eligible: true, role: :candy} = info = Bands.info(food)
      assert MenuForms.polyol_candy?(food)
      assert food["polyols"] == nil
      assert FoodProfile.describe(food, info).portion == 4
      assert Dispensa.Invention.Checks.portion(food) == %{massimo: 8}
      refute MenuForms.polyol_candy?(Map.put(food, "sugars", nil))
      assert [idea | _] = offers(c, id, "snack")
      items = Kitchen.items(idea.meal, %{idea.recipe["id"] => idea.recipe})
      assert items[id] in 2..8
      assert Enum.join(idea.recipe["steps"]) =~ "polioli"
    end

    for {id, role} <- [
          {"cf-8003130142260", :chips},
          {"cf-8076809513456", :ready_sauce},
          {"off-4056489658917", :dip},
          {"off-4335619378612", :sandwich_slice},
          {"off-4335619057555", :dried_fruit},
          {"off-8010250315122", :fruit},
          {"off-9100000804262", :oil},
          {"tg-kikkoman-salsa-di-soia-con-il-43-di-sale-in-meno", :soy_sauce}
        ] do
      assert %{eligible: true, role: ^role} = Bands.info(c.foods[id]), id
    end

    assert c.foods["off-4335619057555"]["pack"] == 80
    assert c.foods["off-9100000804262"]["unit"] == "ml"
    assert c.foods["off-9100000804262"]["previous_unit"] == "g"

    assert c.foods["tg-kikkoman-salsa-di-soia-con-il-43-di-sale-in-meno"]["previous_nutrition"][
             "kcal"
           ] == 107.0
  end
end
