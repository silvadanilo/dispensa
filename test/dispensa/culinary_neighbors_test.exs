defmodule Dispensa.CulinaryNeighborsTest do
  use ExUnit.Case, async: true

  alias Dispensa.Culinary.Neighbors
  alias Dispensa.Kitchen

  @rice "off-3560071052621"
  @prunes "cf-8005120204699"
  @beer "cf-4260134390293"

  setup_all do
    foods = Map.take(Kitchen.catalog("catalog"), [@rice, @prunes, @beer])
    %{foods: foods, index: Neighbors.build(foods)}
  end

  test "finds a similar eligible food by form, ingredients and composition", %{
    foods: foods,
    index: index
  } do
    query =
      Map.merge(foods[@rice], %{
        "id" => "off-unknown",
        "name" => "Riso Basmati",
        "manual_only" => true
      })

    assert [%{id: @rice, role: :dry_grain, score: score, evidence: evidence, conflicts: []} | _] =
             Neighbors.suggest(index, query)

    assert score > 0.4
    assert "ingredienti identici" in evidence
    assert "valori nutrizionali simili" in evidence
  end

  test "an exact list of ingredients cannot establish whether a beer contains alcohol", %{
    foods: foods,
    index: index
  } do
    query =
      Map.merge(foods[@beer], %{
        "id" => "off-unknown",
        "name" => "Kozel Premium Lager",
        "manual_only" => true,
        "off_categories" => []
      })

    assert %{conflicts: conflicts, evidence: evidence} =
             Enum.find(Neighbors.suggest(index, query), &(&1.id == @beer))

    assert "ingredienti identici" in evidence
    assert "presenza di alcol diversa o da verificare" in conflicts
  end

  test "reports conflicts in weight basis and mandatory cooking", %{foods: foods, index: index} do
    query =
      Map.merge(foods[@prunes], %{
        "id" => "off-unknown",
        "weight_basis" => "edible",
        "requires_cooking" => true
      })

    assert %{conflicts: conflicts} =
             Enum.find(Neighbors.suggest(index, query), &(&1.id == @prunes))

    assert "cottura obbligatoria diversa" in conflicts
    assert "base di peso diversa o da verificare" in conflicts
  end

  test "skips personal products, manual-only entries and the query itself", %{foods: foods} do
    manual = Map.merge(foods[@rice], %{"id" => "off-manual", "manual_only" => true})
    personal = Map.put(foods[@rice], "id", "my-private")
    index = Neighbors.build(Map.merge(foods, %{"off-manual" => manual, "my-private" => personal}))

    refute Map.has_key?(index.entries, "off-manual")
    refute Map.has_key?(index.entries, "my-private")
    refute Enum.any?(Neighbors.suggest(index, foods[@rice]), &(&1.id == @rice))
    assert Neighbors.suggest(index, personal) == []
    assert Neighbors.suggest(index, %{"id" => "off-empty"}) == []
  end
end
