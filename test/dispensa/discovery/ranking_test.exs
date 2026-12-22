defmodule Dispensa.Discovery.RankingTest do
  use ExUnit.Case, async: true
  alias Dispensa.Discovery.Ranking

  @targets %{"kcal" => 2000, "protein" => 120, "fiber" => 25, "salt" => 5}
  @base %{
    "id" => "base",
    "name" => "Campione",
    "brand" => "Prova",
    "store" => "Lidl",
    "unit" => "g",
    "kcal" => 150,
    "protein" => 14,
    "carbs" => 8,
    "fat" => 6,
    "fiber" => 3,
    "salt" => 0.6,
    "estimated" => false
  }

  # Distinct names and brands keep the variety rule out of the comparison.
  defp food(id, changes \\ %{}),
    do: Map.merge(@base, Map.merge(%{"id" => id, "name" => id, "brand" => id}, changes))

  defp rank(foods, opts \\ []) do
    pairs = Enum.map(foods, &{&1, opts[:recipes][&1["id"]]})
    known = Map.new(foods ++ (opts[:known] || []), &{&1["id"], &1})
    targets = opts[:targets] || @targets
    Ranking.rank(pairs, targets, opts[:goal], opts[:ratings] || %{}, known)
  end

  defp ids(foods, opts \\ []), do: foods |> rank(opts) |> Enum.map(& &1.food["id"])

  test "protein is compared with energy, not just with weight" do
    lean = food("magro", %{"kcal" => 120, "protein" => 14})
    rich = food("grasso", %{"kcal" => 450, "protein" => 24})
    assert ids([rich, lean]) == ["magro", "grasso"]
  end

  test "more fibre and less salt both help" do
    best = food("ottimo", %{"fiber" => 9, "salt" => 0.2})
    fibre = food("fibroso", %{"fiber" => 9})
    salty = food("salato", %{"salt" => 1.8})
    assert ids([salty, food("medio"), fibre, best]) == ~w(ottimo fibroso medio salato)
  end

  test "a missing value never beats a declared one and is always disclosed" do
    for key <- ~w(fiber salt), value <- [0, 0.2, 1, 5, 40] do
      [declared] = rank([food("noto", %{key => value})])

      for unknown <- [Map.delete(food("ignoto"), key), food("ignoto", %{key => nil})] do
        [missing] = rank([unknown])
        assert missing.score <= declared.score
        assert Enum.any?(missing.cautions, &(&1 =~ "Dato mancante"))
      end
    end

    [both] = rank([Map.drop(food("ignoto"), ~w(fiber salt))])
    assert both.cautions == ["Dato mancante: fibre e sale"]
    refute Enum.any?(both.reasons, &(&1 =~ ~r/sale|fibre/))
  end

  test "a declared zero is not a missing value" do
    [item] = rank([food("zero", %{"salt" => 0, "fiber" => 0})])
    assert item.cautions == []
    assert "poco sale" in item.reasons
  end

  test "the same values rank lower when estimated" do
    guess = food("abc", %{"estimated" => true})
    assert [%{food: %{"id" => "xyz"}}, estimate] = rank([guess, food("xyz")])
    assert "Valori stimati" in estimate.cautions
  end

  test "personal targets change the order" do
    protein = food("proteico", %{"protein" => 11, "fiber" => 3})
    fibre = food("fibroso", %{"protein" => 7.5, "fiber" => 5})
    foods = [protein, fibre]
    assert ids(foods, targets: %{@targets | "protein" => 200}) == ~w(proteico fibroso)
    assert ids(foods, targets: %{@targets | "protein" => 50}) == ~w(fibroso proteico)
  end

  test "energy density only matters with a weight goal" do
    light = food("leggero", %{"kcal" => 100, "protein" => 10, "fiber" => 4})
    dense = food("denso", %{"kcal" => 400, "protein" => 40, "fiber" => 16})
    score = fn goal -> Map.new(rank([light, dense], goal: goal), &{&1.food["id"], &1.score}) end

    assert score.("lose")["leggero"] > score.("lose")["denso"]
    assert score.("gain")["leggero"] < score.("gain")["denso"]
    assert_in_delta score.(nil)["leggero"], score.(nil)["denso"], 0.001
    assert [%{reasons: reasons}] = rank([light], goal: "lose")
    assert "poche calorie" in reasons
  end

  test "votes on similar names raise or lower a product" do
    known = [food("a", %{"name" => "Tofu bio"}), food("b", %{"name" => "Hummus di ceci"})]
    tofu = food("t", %{"name" => "Tofu affumicato"})
    hummus = food("h", %{"name" => "Hummus ceci"})
    opts = &[known: known, ratings: &1]

    assert ids([tofu, hummus], opts.(%{"a" => 5, "b" => 1})) == ~w(t h)
    assert ids([tofu, hummus], opts.(%{"a" => 1, "b" => 5})) == ~w(h t)

    [first, last] = rank([tofu, hummus], opts.(%{"a" => 5, "b" => 1}))
    assert "simile a Tofu bio, che ti piace" in first.reasons
    refute Enum.any?(last.reasons, &(&1 =~ "simile"))
  end

  test "ease breaks an otherwise equal comparison" do
    recipes = %{"pronto" => %{"mode" => "instant"}, "rapido" => %{"mode" => "express"}}
    foods = Enum.map(~w(altro rapido pronto), &food/1)
    assert ids(foods, recipes: recipes) == ~w(pronto rapido altro)
  end

  test "a product without a nutritional strength is not suggested" do
    broth = food("brodo", %{"kcal" => 5, "protein" => 0.5, "fiber" => 0, "salt" => 0.1})
    oil = food("olio", %{"kcal" => 900, "protein" => 0, "fiber" => 0, "salt" => 0})
    assert rank([broth, oil]) == []
  end

  test "drinks use a larger portion than solid food" do
    drink = %{"kcal" => 33, "protein" => 4, "fiber" => 0.5, "salt" => 0.1}
    assert [_] = rank([food("bevanda", Map.put(drink, "unit", "ml"))])
    [ml] = rank([food("bevanda", Map.put(drink, "unit", "ml"))])
    [g] = rank([food("bevanda", drink)])
    assert ml.score > g.score
  end

  test "at most two of a kind, and one cut of the same label" do
    tofu = for n <- 1..4, do: food("tofu#{n}", %{"name" => "Tofu numero", "kcal" => 140 + n})

    cuts =
      for cut <- ~w(Granulare Bocconcini Straccetti),
          do: food(cut, %{"name" => cut, "brand" => "KoRo"})

    result = ids(tofu ++ cuts)
    assert Enum.count(result, &String.starts_with?(&1, "tofu")) == 2
    assert length(result) == 3
  end

  test "the order does not depend on the input order" do
    foods = for n <- 1..12, do: food("p#{n}", %{"name" => "Prova#{<<96 + n>>}"})
    assert ids(foods) == ids(Enum.reverse(foods))
  end
end
