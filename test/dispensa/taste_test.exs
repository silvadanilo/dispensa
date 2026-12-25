defmodule Dispensa.TasteTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Kitchen, Planner, Taste}

  @week "2026-12-21"
  @foods %{
    "riso" => %{"kcal" => 350},
    "tofu" => %{"kcal" => 130},
    "ceci" => %{"kcal" => 120},
    "olio" => %{"kcal" => 900}
  }

  defp dish(id, template, items), do: %{"id" => id, "template" => template, "items" => items}

  defp body(attrs) do
    dishes = [
      dish("a", "riso-tofu", %{"riso" => 80, "tofu" => 150, "olio" => 10}),
      dish("b", "riso-legumi", %{"riso" => 80, "ceci" => 150})
    ]

    Map.merge(Kitchen.initial(), %{"recipes" => Map.new(dishes, &{&1["id"], &1})})
    |> Map.merge(attrs)
  end

  defp affinity(body, recipe),
    do: body |> Taste.build(%{}, @foods, @week) |> Taste.affinity(recipe, @foods)

  test "a vote speaks for the same pair and technique, and vanishes when removed" do
    same_pair = dish("c", "bowl", %{"riso" => 60, "tofu" => 120})
    same_technique = dish("d", "riso-tofu", %{"riso" => 60, "ceci" => 120})
    unrelated = dish("e", "zuppa", %{"ceci" => 120, "tofu" => 80})

    liked = body(%{"recipe_ratings" => %{"a" => 5}})
    assert affinity(liked, same_pair) > affinity(liked, same_technique)
    assert affinity(liked, same_technique) > 0
    assert affinity(liked, unrelated) == 0

    refused = body(%{"recipe_ratings" => %{"a" => 1}})
    assert affinity(refused, same_pair) == -affinity(liked, same_pair)
    assert affinity(body(%{"recipe_ratings" => %{"a" => 3}}), same_pair) == 0
    assert affinity(body(%{}), same_pair) == 0
  end

  test "agreeing votes weigh more than one, but never more than a direct one" do
    many = for i <- 1..20, into: %{}, do: {"v#{i}", 5}

    recipes =
      Map.new(many, fn {id, _} -> {id, dish(id, "riso-tofu", %{"riso" => 80, "tofu" => 150})} end)

    target = dish("x", "riso-tofu", %{"riso" => 60, "tofu" => 120})
    strong = affinity(body(%{"recipes" => recipes, "recipe_ratings" => many}), target)
    assert strong > affinity(body(%{"recipe_ratings" => %{"a" => 5}}), target)
    assert strong <= 1.0
  end

  test "a logged dish waits for two weeks, planned or future ones do not count" do
    week = fn day, done -> %{"meals" => %{"#{day}-lunch" => %{"id" => "a", "done" => done}}} end
    build = &Taste.build(body(%{"weeks" => &1}), %{}, @foods, @week)

    eaten = build.(%{"2026-12-14" => week.(6, true)})
    assert Taste.recent(eaten, "a", "riso-tofu", 0) > Taste.recent(eaten, "a", "riso-tofu", 6)
    assert Taste.recent(eaten, "z", "riso-tofu", 0) < Taste.recent(eaten, "a", "riso-tofu", 0)
    assert Taste.recent(eaten, "z", "zuppa", 0) == 0

    old = build.(%{"2026-12-07" => week.(0, true)})
    assert Taste.recent(old, "a", "riso-tofu", 1) == 0
    assert Taste.recent(build.(%{"2026-12-14" => week.(6, false)}), "a", nil, 0) == 0
    assert Taste.recent(build.(%{"2026-12-28" => week.(0, true)}), "a", nil, 6) == 0
  end

  test "between equal dishes the planner follows the learned preference, then its reversal" do
    foods =
      for id <- ~w(riso tofu ceci farro), into: %{} do
        {id,
         %{
           "id" => id,
           "name" => id,
           "ingredients" => id,
           "kcal" => 200,
           "protein" => 10,
           "carbs" => 25,
           "fat" => 5
         }}
      end

    recipe = fn id, items ->
      Map.merge(dish(id, id, items), %{"slots" => ["lunch"], "mode" => "instant", "total" => 5})
    end

    recipes = [
      recipe.("uno", %{"riso" => 100, "tofu" => 100}),
      recipe.("due", %{"farro" => 100, "ceci" => 100})
    ]

    voted = dish("v", "altro", %{"riso" => 100, "tofu" => 100})

    choose = fn vote ->
      taste =
        Taste.build(
          body(%{"recipes" => %{"v" => voted}, "recipe_ratings" => %{"v" => vote}}),
          %{},
          foods,
          @week
        )

      opts = %{requested: [{0, "lunch"}], taste: taste, modes: %{}}
      Planner.portion_plan(foods, recipes, opts)[{0, "lunch"}].id
    end

    assert choose.(5) == "uno"
    assert choose.(1) == "due"
    assert choose.(5) == "uno"
  end

  test "votes on products speak for their family, without exceeding a full vote" do
    catalog = Kitchen.catalog("catalog")
    falafel = for {_, food} <- catalog, Bands.info(food).family == "falafel", do: food
    foods = ~w(a b c) |> Enum.zip(falafel) |> Map.new()

    families = &Taste.families(%{"ratings" => &1}, foods)

    assert families.(%{}) == %{}
    family = "falafel"
    assert families.(%{"a" => 5}) == %{family => 0.5}
    assert families.(%{"a" => 5, "b" => 5})[family] > 0.5
    assert families.(%{"a" => 5, "b" => 5, "c" => 5})[family] < 1
    assert families.(%{"a" => 5, "b" => 1})[family] == 0
    assert families.(%{"a" => 2})[family] < 0
    assert families.(%{"gone" => 5}) == %{}
  end
end
