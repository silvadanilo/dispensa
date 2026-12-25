defmodule Dispensa.ToolsTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Kitchen, Kitchens, Tools}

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

    for slot <- ~w(breakfast snack lunch) do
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
end
