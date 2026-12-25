defmodule Dispensa.ToolsTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Invention, Kitchen, Kitchens, Tools}

  @today ~D[2027-01-13]
  @week "2027-01-11"

  setup_all do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")
    body = Kitchens.planned(Kitchen.initial(), %{}, @today)
    %{foods: foods, recipes: recipes, body: body}
  end

  defp steps(text), do: %{"steps" => [text]}

  test "a kitchen says that a tool is there, that it is not, or nothing", %{body: body} do
    assert Tools.get(body) == %{}
    has = Tools.put(body, "frullatore", true)
    assert Tools.get(has) == %{"frullatore" => true}
    assert Tools.get(Tools.put(has, "forno", false)) == %{"frullatore" => true, "forno" => false}
    assert Tools.put(has, "frullatore", nil) == body
    # A value nobody knows is no answer.
    assert Tools.get(%{"tools" => %{"frullatore" => "forse", "laser" => true}}) == %{}
  end

  test "the needs are read from the steps, and an alternative is not a need" do
    assert Tools.needed(steps("Frulla la banana con il latte.")) == [["frullatore"]]
    assert Tools.needed(steps("Aggiungi la frutta frullata.")) == []
    assert Tools.needed(steps("Cuoci in padella o in friggitrice ad aria.")) == []
    assert Tools.needed(steps("Rivesti una teglia con carta forno.")) == []
    assert [both] = Tools.needed(steps("Cuoci in friggitrice ad aria o in forno."))
    assert Enum.sort(both) == ~w(forno friggitrice)
    assert Tools.needed(Map.put(steps("Frulla."), "tools", [])) == []
  end

  test "baking is read from the verbs, and an air fryer does it too", %{body: body} do
    for text <- [
          "Cuoci al forno per 20 minuti.",
          "Cuoci le patate a spicchi al forno.",
          "Inforna a 180 °C per 20 minuti.",
          "Condisci i ceci e infornali.",
          "Gratinale al forno per 5 minuti.",
          "Metti in forno caldo."
        ] do
      assert Tools.needed(steps(text)) == [~w(forno friggitrice)], text
      no = Tools.put(body, "forno", false)
      assert Tools.missing(no, steps(text)) == []
      assert Tools.missing(Tools.put(no, "friggitrice", true), steps(text)) == []
      assert Tools.missing(Tools.put(no, "friggitrice", false), steps(text)) == ["forno"]
    end

    for text <- [
          "Scalda le patate al forno in padella.",
          "Cuoci la pasta e aggiungi le verdure al forno.",
          "Cuoci in padella o al forno.",
          "Cuoci le patate al forno in padella.",
          "Servi con le melanzane al forno."
        ],
        do: assert(Tools.needed(steps(text)) == [], text)
  end

  test "an alternative for one action leaves the needs of the others" do
    blender = ["frullatore"]
    oven = ~w(forno friggitrice)

    for {text, needs} <- [
          {"Frulla il tofu e cuoci in forno oppure in padella.", [blender]},
          {"Frulla il tofu, cuoci in padella o in forno.", [blender]},
          {"Frulla i ceci e cuocili in forno o in friggitrice ad aria.", [blender, oven]},
          {"Cuoci in forno, in friggitrice ad aria o in padella.", []},
          {"Frulla o schiaccia con una forchetta.", []},
          {"Riduci in crema con il mixer o il frullatore.", [blender]}
        ],
        do: assert(Tools.needed(steps(text)) == needs, text)
  end

  test "a microwave that only heats is no need, one that cooks is" do
    for text <- [
          "Scalda i cereali al microonde e sgranali.",
          "Riscalda la quinoa e i broccoli separatamente al microonde, seguendo le due confezioni.",
          "Sciacqua i cannellini, scaldali al microonde e schiacciali.",
          "Scalda i ceci già cotti al microonde.",
          "Versa la zuppa in una ciotola da microonde."
        ],
        do: assert(Tools.needed(steps(text)) == [], text)

    for text <- [
          "Cuoci le patate a pezzi al microonde finché sono tenere.",
          "Cuoci i broccoli al microonde e scalda il riso.",
          "Sciogli il cioccolato al microonde."
        ],
        do: assert(Tools.needed(steps(text)) == [["microonde"]], text)

    burger = Dispensa.DynamicRecipes.Components.prep(:microwave_burger, "burger")
    assert Tools.needed(steps(burger)) == [["microonde"]]
  end

  test "one tool of two is enough, and only a known absence is missing", %{body: body} do
    recipe = %{"tools" => [["forno", "friggitrice"]]}
    assert Tools.missing(body, recipe) == []
    assert [_] = Tools.unknown(body, recipe)

    no = Tools.put(body, "forno", false)
    assert Tools.missing(no, recipe) == []
    assert Tools.unknown(no, recipe) == ["friggitrice"]
    assert Tools.missing(Tools.put(no, "friggitrice", false), recipe) != []

    yes = Tools.put(no, "friggitrice", true)
    assert {Tools.missing(yes, recipe), Tools.unknown(yes, recipe)} == {[], []}
  end

  test "without a blender nothing asks for it, in the week and among the choices", c do
    body = Tools.put(c.body, "frullatore", false)
    composed = Kitchen.compose(body, @week, c.foods, c.recipes, @today)
    known = Map.merge(c.recipes, composed["recipes"])

    for {_, meal} <- Kitchen.meals(composed, @week),
        do: assert(Tools.missing(body, Kitchen.recipe(meal, known)) == [])

    for slot <- ~w(breakfast snack) do
      dishes =
        Kitchen.ideas(body, @week, "3-#{slot}", c.foods, c.recipes, @today,
          count: :all,
          minutes: :any,
          ask_tools: true
        )

      assert dishes != []
      for dish <- dishes, do: assert(Tools.missing(body, dish.recipe) == [], dish.recipe["name"])
    end

    refute Kitchen.available?(body, c.recipes["mousse"], c.foods)
    assert Kitchen.available?(c.body, c.recipes["mousse"], c.foods)
  end

  test "without a tool the meals to come lose the dishes that need it, the others stay", c do
    dish = %{"id" => "x", "name" => "X", "items" => %{"banana" => 80}, "tools" => ["frullatore"]}
    meal = %{"id" => "x"}

    meals = %{
      "1-snack" => meal,
      "2-snack" => Map.put(meal, "done", true),
      "3-snack" => Map.put(meal, "after_dinner", true),
      "4-snack" => Map.put(meal, "pin", true),
      "5-snack" => %{"id" => "yogurt-cacao"}
    }

    body =
      c.body
      |> Map.put("recipes", %{"x" => dish})
      |> Map.put("weeks", %{@week => %{"meals" => meals, "modes" => %{}, "seed" => 1}})

    recipes = Map.put(c.recipes, "x", dish)
    assert Kitchen.drop_unusable(body, recipes, @today) == body
    plan = Kitchen.drop_unusable(Tools.put(body, "frullatore", false), recipes, @today)
    plan = plan["weeks"][@week]
    assert plan["meals"] == Map.delete(meals, "3-snack")
    # The next dish will be after dinner too.
    assert plan["late"] == ["3-snack"]
  end

  test "a saved dish says which tool is missing", c do
    dish = %{"id" => "x", "items" => %{"banana" => 80}, "steps" => ["Frulla la banana."]}
    kitchen = %{body: c.body, foods: c.foods, stock: %{}, home: false}
    assert Invention.obstacle(dish, kitchen) == nil
    kitchen = %{kitchen | body: Tools.put(c.body, "frullatore", false)}
    assert Invention.obstacle(dish, kitchen) == {:tools, ["frullatore"]}
  end
end
