defmodule Dispensa.EquivalentsTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Equivalents, Kitchen}

  defp variant(role, name) do
    Equivalents.variant(role, Atom.to_string(role), %{"name" => name, "unit" => "g"})
  end

  test "keep flavour and preparation separate from brand" do
    classic = variant(:hummus, "Hummus classico")
    assert classic == variant(:hummus, "Hummus di ceci bio")
    refute classic == variant(:hummus, "Hummus Guacamole")
    refute classic == variant(:hummus, "Hummus con barbabietola")
    refute variant(:tofu, "Tofu bianco") == variant(:tofu, "Tofu affumicato")
    refute variant(:tofu, "Tofu bianco") == variant(:tofu, "Tofu al basilico")
    refute variant(:legume, "Ceci") == variant(:legume, "Ceci con olio EVO")
    refute variant(:falafel, "Falafel di ceci") == variant(:falafel, "Falafel con ceci e spinaci")
    refute variant(:falafel, "Falafel di ceci") == variant(:falafel, "Falafel di lenticchie")
  end

  test "calorie improvement at equal price, known surcharge and unknown prices" do
    options = for id <- ~w(a b), do: %{id: id, priority: 1, rank: id, variant: :classic}
    old = %{"id" => "a", "kcal" => 200}
    price = %{paid: 200, quantity: 100}

    pick = fn kcal, prices ->
      foods = %{"a" => old, "b" => %{"id" => "b", "kcal" => kcal}}
      opts = %{familiar: MapSet.new(["a"]), unit_prices: prices}
      hd(Equivalents.order(options, foods, opts, :direct)).id
    end

    assert pick.(170, %{"a" => price, "b" => price}) == "b"
    assert pick.(171, %{"a" => price, "b" => price}) == "a"
    assert pick.(170, %{"a" => price, "b" => %{price | paid: 210}}) == "a"
    assert pick.(170, %{"a" => price}) == "a"
    assert pick.(200, %{}) == "a"
  end

  test "public estimates are conditional on the actual product card" do
    f = Kitchen.catalog("catalog")["cotolette-vemondo"]
    assert Equivalents.estimate(f, :direct) == 7.925
    assert Equivalents.estimate(f, :recipe) == 7.425
    assert is_nil(Equivalents.estimate(Map.put(f, "kcal", 500), :direct))
  end
end
