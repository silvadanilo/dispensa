defmodule Dispensa.ComposerTest do
  use ExUnit.Case, async: true

  import Dispensa.ComposerFixtures
  alias Dispensa.{DynamicRecipes, Kitchen, Planner}
  alias Dispensa.DynamicRecipes.{Components, Composer, Forms}

  setup_all do
    %{foods: Kitchen.catalog("catalog")}
  end

  defp product(attrs) do
    Map.merge(
      %{
        "id" => "sample",
        "brand" => "Prova",
        "store" => "Base",
        "unit" => "g",
        "pack" => 200,
        "kcal" => 350,
        "protein" => 10,
        "carbs" => 65,
        "fat" => 4,
        "source" => "https://example.org/sample"
      },
      attrs
    )
  end

  test "a new product inherits a culinary role from its form, not from its id or brand" do
    for {attrs, expected} <- [
          {%{"name" => "Orecchiette", "ingredients" => "Semola di grano duro, acqua"}, [:pasta]},
          {%{"name" => "Orzo perlato bio", "ingredients" => "Orzo"}, [:dry_grain]},
          {%{
             "name" => "Burger di lenticchie",
             "ingredients" => "Lenticchie, pangrattato, olio",
             "kcal" => 210,
             "protein" => 12,
             "carbs" => 22,
             "fat" => 8
           }, [:patty]},
          {%{
             "name" => "Broccoli surgelati",
             "ingredients" => "Broccoli",
             "kcal" => 30,
             "protein" => 3,
             "carbs" => 3,
             "fat" => 0.4
           }, [:frozen_vegetable]}
        ] do
      food = product(attrs)
      assert roles(food) == expected, attrs["name"]
      # Product gates still apply to every described form.
      assert roles(Map.put(food, "vegan", false)) == []
      assert roles(Map.put(food, "source", nil)) == []
      assert roles(Map.put(food, "ingredients", food["ingredients"] <> ", burro di latte")) == []
      assert roles(Map.put(food, "requires_cooking", true)) == []
    end
  end

  test "ambiguous forms and contradictory ingredients stay without a role" do
    for attrs <- [
          %{"name" => "Orecchiette", "ingredients" => "Semola di grano duro, cacao"},
          %{"name" => "Orecchiette pronte al pomodoro", "ingredients" => "Semola di grano duro"},
          %{
            "name" => "Fagioli borlotti secchi",
            "ingredients" => "Borlotti, sale",
            "kcal" => 160
          },
          %{"name" => "Crema di mandorle", "ingredients" => "Mandorle, aglio", "kcal" => 620},
          %{"name" => "Orzo perlato", "ingredients" => "Orzo", "kcal" => 130},
          %{"name" => "Farina di frumento", "ingredients" => "Frumento"}
        ] do
      assert roles(product(attrs)) == [], inspect(attrs)
    end
  end

  test "leaves count as ready only when the label says they are cooked" do
    leaves =
      &product(%{"name" => &1, "ingredients" => &2, "kcal" => 18, "carbs" => 2, "fat" => 0})

    cooked = &(leaves.(&1, &2) |> Map.put("protein", 2) |> roles())

    for {name, ingredients} <- [
          {"Bieta fresca", "Bieta"},
          {"Spinaci", "Spinaci"},
          {"Spinaci da cuocere al vapore", "Spinaci"},
          {"Verdure per ratatouille", "Zucchine, melanzane, peperoni"}
        ],
        do: assert(cooked.(name, ingredients) == [], name)

    assert cooked.("Bieta al naturale", "Bieta fresca, acqua") == [:ready_vegetable]
    assert cooked.("Spinaci in foglia", "Spinaci conservati in acqua") == [:ready_vegetable]
  end

  test "a raw soup mix is cooked, and nothing declared raw is only warmed up" do
    soup = fn name, ingredients ->
      %{"name" => name, "ingredients" => ingredients, "kcal" => 45, "carbs" => 8, "fat" => 0}
      |> product()
      |> Map.put("protein", 2)
      |> roles()
    end

    vegetables = "Patate, zucchine, carote"
    assert soup.("Minestrone fresco crudo", vegetables <> ", sale") == [:soup_mix]
    assert soup.("Minestrone fresco", vegetables <> ", sale") == [:soup_mix]
    assert soup.("Minestrone crudo", vegetables <> ", acqua, olio") == [:soup_mix]
    assert soup.("Minestrone", vegetables <> ", acqua, olio") == [:ready_soup]
    assert soup.("Ratatouille da cuocere", "Zucchine, melanzane, peperoni") == []
  end

  test "the knowledge base is consistent: every role can be prepared and named" do
    known = Components.roles()

    for {_, a, b} <- Composer.cores(), role <- [a, b], role != nil do
      assert role in known, inspect(role)
    end

    # What is sliced and then cooked keeps the hands busy: the times count it.
    for role <- known,
        %{cut: cut, prep: prep, total: total} = Components.fetch!(role),
        total >= 10 do
      assert cut == (prep =~ ~r/taglia|affetta/iu), "#{role}: #{prep}"
    end

    for form <- Forms.all() do
      assert form.words != []
      assert form.roles != []
      assert is_binary(form.label) or is_atom(form.label)
    end

    ids = Enum.map(Composer.all(), & &1.id)
    assert ids == Enum.uniq(ids)
  end

  test "a grain and a protein make a meal, and one more product never loses it", %{foods: foods} do
    grain = Enum.find(Map.values(foods), &(:dry_grain in roles(&1)))
    stock = %{"tempeh" => 200, "tamari" => 30, grain["id"] => 200}

    assert {recipe, items} = propose(foods, stock, "lunch")
    assert recipe["composed"]
    assert Planner.stocked?(items, stock)
    assert recipe["name"] =~ "tempeh"

    # The curry spread clashes with pasta. The dish keeps its other dressing.
    spread = "kr-crema-spalmabile-al-mango-e-curry-bio-380-g"
    base = %{"pasta" => 200, "funghi" => 300, "olio" => 50, "lievito" => 50}
    dish? = &Enum.any?(&1, fn r -> Map.has_key?(r["items"], "funghi") end)
    with_spread = composed(foods, Map.put(base, spread, 380))
    assert dish?.(composed(foods, base))
    assert dish?.(with_spread)

    refute Enum.any?(with_spread, fn r ->
             Map.has_key?(r["items"], spread) and Map.has_key?(r["items"], "pasta")
           end)
  end

  test "a clashing product never hides another one of the same role", %{foods: foods} do
    lentils = "tg-colfiorito-lenticchie-rosse-decorticate"
    olives = "kr-crema-spalmabile-di-olive-nere-bio-350-g"
    mango = "kr-crema-spalmabile-al-mango-e-curry-bio-380-g"
    base = %{"pasta" => 300, lentils => 300, olives => 100}
    dish? = fn r -> Enum.all?([lentils, "pasta", olives], &Map.has_key?(r["items"], &1)) end

    for stock <- [base, Map.put(base, mango, 100)] do
      assert Enum.any?(composed(foods, stock), dish?)
    end

    # A garnish voted down gives way instead of taking the dish with it.
    kitchen =
      Kitchen.initial()
      |> Map.put("stock", Map.put(base, mango, 100))
      |> Map.put("ratings", %{olives => 1})

    for {_, recipe} <- DynamicRecipes.candidates(foods, kitchen, true),
        do: refute(Map.has_key?(recipe["items"], olives))
  end

  test "the same pantry always gives the same proposal", %{foods: foods} do
    stock = %{"pasta" => 300, "funghi" => 300, "olio" => 50, "lievito" => 50, "ceci" => 400}
    assert propose(foods, stock, "lunch") == propose(foods, stock, "lunch")
  end
end
