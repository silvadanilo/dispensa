defmodule Dispensa.PlatesTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Bands, Kitchen, Plates, Times}
  alias Dispensa.DynamicRecipes.Components

  setup_all do
    %{foods: Kitchen.catalog("catalog")}
  end

  test "seasoned rice accepts a small finish but no additional pasta sauce", %{foods: foods} do
    rice = Bands.info(foods["off-8055118488440"])
    assert rice.role == :ready_meal
    refute Plates.accompaniments_fit?(%{"U" => {rice, 300}, "T" => {%{role: :ready_sauce}, 150}})
    assert Plates.accompaniments_fit?(%{"U" => {rice, 300}, "T" => {%{role: :seeds}, 10}})
  end

  # Words that name one food, to find a sentence written for another dish.
  @named ~w(broccoli carote spinaci funghi zucchine zucca fagiolini pomodorini insalata cavolo
    cavolfiore ratatouille carciofi mais piselli edamame ceci lenticchie fagioli cannellini
    borlotti lupini tofu tempeh falafel burger polpette straccetti riso pasta farro quinoa orzo
    patate polenta gnocchi pane piadina friselle hummus pesto olive tahina lievito limone soia)

  defp plate(foods, items) do
    Plates.recipe(for {id, qty} <- items, food = foods[id], do: {food, Bands.info(food), qty})
  end

  defp words(text), do: text |> String.downcase() |> String.split(~r/[^\p{L}]+/u, trim: true)

  # The last letter changes between "carota" and "carote".
  defp same?(a, b), do: String.starts_with?(b, String.slice(a, 0, max(String.length(a) - 1, 3)))

  # The foods a step talks about although they are not in the dish.
  defp foreign(recipe, foods) do
    own =
      Enum.flat_map(recipe["items"], fn {id, _} ->
        food = foods[id]
        info = Bands.info(food)
        words("#{food["name"]} #{food["ingredients"]} #{info.label} #{info.family}")
      end)

    for step <- recipe["steps"],
        word <- words(step),
        word in @named,
        not Enum.any?(own, &same?(word, &1)),
        do: {recipe["name"], word, step}
  end

  test "a product can state its own time, checked on its label", %{foods: foods} do
    food = foods["cotolette-vemondo"]
    info = Bands.info(food)

    assert info.eligible
    assert {info.band, info.role} == {"P", :patty}
    assert Plates.minutes(food, info) == 5
    assert Plates.minutes(Map.delete(food, "minutes"), info) == 15
  end

  test "sweet potatoes are a base of their own, never called potatoes", %{foods: foods} do
    info = Bands.info(foods["fr-patate-dolci"])
    assert {info.band, info.role, info.family} == {"B", :potatoes, "patate dolci"}

    recipe = plate(foods, [{"fr-patate-dolci", 300}, {"fr-spinaci", 200}, {"lenticchie", 200}])
    text = Enum.join([recipe["name"] | recipe["steps"]], " ")
    assert text =~ "patate dolci"
    refute text =~ ~r/patate(?! dolci)/iu
    # They cook slowly, and the written directions for potatoes are not theirs.
    assert recipe["total"] == 40
    refute Dispensa.DynamicRecipes.Templates.accepts?("padellata", :potatoes, "patate dolci")
    assert Dispensa.DynamicRecipes.Templates.accepts?("padellata", :potatoes, "patate")
  end

  test "fresh produce has a dedicated role and an edible weight", %{foods: foods} do
    for {id, role} <- [
          {"fr-castagne", :raw_chestnuts},
          {"fr-cipolle", :soffritto},
          {"fr-limoni", :citrus_pulp},
          {"fr-lime", :citrus_pulp}
        ] do
      assert %{eligible: true, role: ^role} = Bands.info(foods[id])
      assert foods[id]["store"] == foods["fr-patate-dolci"]["store"]
      assert foods[id]["weight_basis"] in ["pulp", "edible"]
    end
  end

  test "cutlets of a known weight are served whole", %{foods: foods} do
    food = foods["cotolette-vemondo"]
    info = Bands.info(food)

    assert Plates.sizes(food, info) == [100, 200]
    assert Plates.sizes(food, Map.put(info, :side, true)) == [100]
    refute Bands.name(food, info) =~ "100"
  end

  test "a plant drink is never called like the cereal it is made of", %{foods: foods} do
    names =
      for {_, food} <- foods, info = Bands.info(food), info.role == :drink, uniq: true do
        String.downcase(Bands.name(food, info))
      end

    assert "bevanda di avena" in names
    refute Enum.any?(names, &(&1 in ~w(avena riso soia mandorla mandorle cocco nocciola)))
  end

  test "no step names a food that is not in the dish, whatever the product", %{foods: foods} do
    # Alone and beside each kind of base, because the closing sentence depends on it.
    beside = [nil, "ld-minestrone", "ld-filone", "ld-piadina", "ld-pinsa", "sedanini", "riso"]
    assert Enum.all?(tl(beside), &foods[&1])

    pieces = for {id, food} <- foods, Plates.role?(Bands.info(food).role), do: id
    assert length(pieces) > 500

    wrong =
      for id <- pieces, other <- beside do
        items = for piece <- Enum.uniq([id, other]), piece, do: {piece, 100}
        recipe = plate(foods, items)
        assert recipe["steps"] != [], recipe["name"]
        foreign(recipe, foods)
      end

    assert wrong |> List.flatten() |> Enum.uniq() == []
  end

  test "carrots are prepared as carrots, broccoli as broccoli", %{foods: foods} do
    dish = &plate(foods, %{"edamame" => 130, &1 => 150, "riso" => 60})
    text = &(&1["steps"] |> Enum.join(" ") |> String.downcase())

    carrots = dish.("carote")
    assert carrots["name"] == "Edamame con carote e basmati"
    assert text.(carrots) =~ "carote"
    refute text.(carrots) =~ "broccoli"

    broccoli = dish.("broccoli")
    assert text.(broccoli) =~ "broccoli"
    refute text.(broccoli) =~ "carote"
  end

  test "a vegetable has its own name on the plate, not that of its family", %{foods: foods} do
    vegetables = for {id, f} <- foods, i = Bands.info(f), i.band == "V", do: {id, f, i}
    assert length(vegetables) > 100
    named = @named ++ ~w(melanzane peperoni bieta kimchi crauti asparagi cetrioli)

    wrong =
      for {id, food, info} <- vegetables, Plates.role?(info.role) do
        name = plate(foods, %{"tofu-affumicato" => 180, id => 200})["name"]
        # Rocket or lettuce is a salad, and champignons are mushrooms.
        said = ~w(tofu insalata) ++ words("#{food["name"]} #{food["ingredients"]}")
        said = if Enum.any?(said, &same?("champignon", &1)), do: ["funghi" | said], else: said
        said = if "verdi" in said and "fagioli" in said, do: ["fagiolini" | said], else: said

        for word <- words(name),
            word in named,
            not Enum.any?(said, &same?(word, &1)),
            do: {food["name"], name}
      end

    assert List.flatten(wrong) == []

    name = &plate(foods, %{"tofu-affumicato" => 180, &1 => 200})["name"]
    assert name.("kimchi") == "Tofu affumicato con kimchi"
    assert name.("tg-bonduelle-ratatouille") == "Tofu affumicato con ratatouille"
  end

  test "the mushroom species belongs to the title only when it identifies the product" do
    info = %{role: :fresh_vegetable, family: "funghi", band: "V", label: "funghi"}
    assert Plates.word(%{"name" => "Fungo prataiolo"}, info) == "prataioli"
    assert Plates.word(%{"name" => "Porcini a cubetti 300 g"}, info) == "porcini"
    assert Plates.word(%{"name" => "Funghi misti con porcini"}, info) == "funghi"
    assert Plates.word(%{"name" => "Porcini e champignon"}, info) == "funghi"
  end

  test "chard keeps the market name without renaming unrelated fillings" do
    info = %{role: :fresh_vegetable, family: "bieta", band: "V", label: "bietole"}
    assert Plates.word(%{"name" => "Coste biologiche"}, info) == "coste"
    assert Plates.word(%{"name" => "ERBETTE"}, info) == "erbette"
    assert Plates.word(%{"name" => "Bieta"}, info) == "bieta"

    assert Plates.word(%{"name" => "Spinaci alle erbette"}, %{info | family: "spinaci"}) ==
             "spinaci"
  end

  test "a plate left without some pieces names each of the others once", %{foods: foods} do
    name = fn ids -> plate(foods, Map.new(ids, &{&1, 100}))["name"] end

    assert name.(~w(fr-zucchine)) == "Zucchine"
    assert name.(~w(fr-zucchine tahina)) == "Zucchine con tahina"
    assert name.(~w(fr-zucchine riso)) == "Zucchine con basmati"
    assert name.(~w(fr-zucchine sedanini)) == "Sedanini di lenticchie rosse con zucchine"
    assert name.(~w(tofu-affumicato tahina)) == "Tofu affumicato con tahina"
    assert name.(~w(tofu-affumicato fr-zucchine riso)) == "Tofu affumicato con zucchine e basmati"
  end

  test "with two proteins the legumes are named with the sides", %{foods: foods} do
    items = [{"edamame", 86}, {"tofu-affumicato", 180}, {"broccoli", 200}]
    name = plate(foods, items)["name"]

    assert String.starts_with?(name, "Tofu affumicato")
    assert name =~ "broccoli"
    assert name =~ "edamame"
  end

  test "what almost cooks itself counts as quick, what is cleaned or stirred does not", %{
    foods: foods
  } do
    for {ids, total, hands} <- [
          # A pot, a pan and a block of tofu that is ready to eat.
          {~w(sedanini tg-bonduelle-ratatouille tofu-affumicato lievito), 15, 5},
          {~w(cotolette-vemondo tg-bonduelle-ratatouille), 8, 5},
          {~w(falafel off-20757755 es-755261), 15, 5},
          # One block to slice is little work as well.
          {~w(tempeh tg-bonduelle-ratatouille sedanini), 15, 5},
          # Wheat pasta is for who has fifteen minutes.
          {~w(tempeh tg-bonduelle-ratatouille pasta), 20, 15},
          {~w(ld-tofu-classico es-755261), 15, 5},
          # Vegetables to clean are cooking, polenta has to be stirred.
          {~w(sedanini fr-zucchine), 15, 15},
          {~w(tempeh fr-zucchine), 20, 20},
          {~w(tempeh off-8002330008833), 15, 15},
          # Three things on the stove at once as well.
          {~w(cotolette-vemondo spinaci sedanini), 15, 15}
        ] do
      recipe = plate(foods, Map.new(ids, &{&1, 100}))
      assert {recipe["total"], recipe["hands"]} == {total, hands}, inspect(ids)
      assert Times.easy?(recipe) == (hands == 5)
    end
  end

  test "the minutes are those of the food, not of its kind", %{foods: foods} do
    total = fn ids -> plate(foods, Map.new(ids, &{&1, 100}))["total"] end

    for {id, minutes} <- [
          # The water boils in seven, then five for lentils and eleven for wheat.
          {"sedanini", 15},
          {"pasta", 20},
          {"off-8002330008833", 15},
          {"kr-polenta-bio-2-kg", 50},
          {"kr-quinoa-bianca-bio-2-kg", 20},
          {"off-8001120120137", 25},
          {"kr-lenticchie-rosse-bio-2-kg", 20},
          {"tg-garden-gourmet-sensational-burger-di-soia", 15},
          {"off-8012666008568", 15},
          {"off-3560070122134", 20},
          {"fr-spinaci", 10},
          {"fr-zucchine", 15},
          {"fr-zucca", 20},
          {"off-8056772711127", 3}
        ] do
      assert Plates.role?(Bands.info(foods[id]).role), id
      assert total.([id]) == minutes, "#{foods[id]["name"]}: #{total.([id])}"
    end

    # With two foods in the name the slowest one decides.
    for {role, name, minutes} <- [
          {:dry_grain, "Quinoa e riso integrale", 25},
          {:dry_grain, "Farro e bulgur", 30},
          {:dry_grain, "Riso e farro precotti", 20},
          {:pasta, "Fusilli di semola e lenticchie", 20},
          {:fresh_vegetable, "Zucchine e melanzane", 20},
          {:fresh_vegetable, "Spinaci e bietole", 15},
          {:polenta, "Polenta RAPIDA", 15}
        ],
        do: assert(Components.minutes(role, name) == minutes, name)

    # The pans work together: the slowest piece decides.
    assert total.(~w(sedanini tofu-affumicato tg-bonduelle-ratatouille lievito)) == 15
    assert total.(~w(pasta tofu-affumicato tg-bonduelle-ratatouille)) == 20
    # Slicing does not: the second piece to cut takes five minutes more.
    assert total.(~w(sedanini tempeh fr-funghi)) == 20
    assert total.(~w(sedanini tempeh funghi)) == 15
    assert total.(~w(tempeh fr-spinaci)) == 15
    assert total.(~w(tempeh fr-zucca)) == 20
    # The slowest pan has the time to wait for the knife.
    assert total.(~w(off-8001120120137 tempeh fr-funghi)) == 25

    # The water for the pasta goes on before the tofu is sliced.
    [first | _] = plate(foods, %{"tofu-affumicato" => 180, "sedanini" => 60})["steps"]
    assert first =~ "Pesa la pasta"
  end

  test "a saved plate takes the words of today and keeps the rest", %{foods: foods} do
    plate = plate(foods, %{"edamame" => 130, "carote" => 150, "riso" => 60})
    old = %{"steps" => ["Dividi i broccoli in cimette."], "extra" => "resta", "total" => 99}
    old = Map.merge(plate, old)
    gone = put_in(old, ["items", "prodotto-tolto"], 10)
    mine = %{"mode" => "manual", "items" => %{"riso" => 60}, "steps" => ["Come vuoi."]}

    saved = Plates.reword(%{"a" => old, "b" => gone, "c" => mine}, foods)
    assert saved["a"] == Map.put(plate, "extra", "resta")
    # Without one of its products there is nothing to write from.
    assert saved["b"] == gone
    assert saved["c"] == mine
  end

  test "at home a serving stops at what is there, and what is left can be one", %{foods: foods} do
    at_home = fn id, home, whole ->
      info = Bands.info(foods[id])
      Plates.at_home(Plates.sizes(foods[id], info, 1.0, whole), foods[id], info, home, whole)
    end

    for {home, servings} <- [
          {1000, [120, 180]},
          {150, [120, 150]},
          {110, [110]},
          {60, []},
          {0, []}
        ] do
      assert at_home.("tofu-affumicato", home, false) == servings
    end

    # Half a wrap is not a small wrap.
    assert at_home.("piadina", 200, false) == [100]
    assert at_home.("piadina", 60, false) == []

    # A product to use whole finishes the open pack, then takes one at a time.
    for {home, servings} <- [{540, [180]}, {300, [300]}, {180, [180]}, {40, []}] do
      assert at_home.("tofu-affumicato", home, true) == servings
    end
  end
end
