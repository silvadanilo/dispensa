defmodule Dispensa.Discovery.StapleEvidenceTest do
  use ExUnit.Case, async: true

  alias Dispensa.Discovery.StapleEvidence

  defp evidence(name, attrs) do
    attrs |> Map.put("name", name) |> StapleEvidence.evidence()
  end

  test "loose vegetables require both the produce department and a weight sale" do
    produce = %{"menus" => ["verdura"], "variable_weight" => 1, "unit_of_measure" => "kg"}

    assert evidence("Patatine da forno", produce) == :simple
    assert evidence("Minestrone intero confezionato", produce) == :simple

    assert evidence("Patate per arrosto", Map.put(produce, "category", "Ortaggi freschi")) ==
             :simple

    refute evidence("Patatine da forno", %{produce | "variable_weight" => 0})
    refute evidence("Patatine da forno", %{produce | "menus" => ["verdura", "gastronomia"]})
    refute evidence("Patatine da forno", Map.put(produce, "category", "Surgelati"))
    refute evidence("Minestrone pronto", produce)
    refute evidence("Patatine da forno al rosmarino", produce)
  end

  test "unfilled semolina shapes need a specific aisle and an unseasoned name" do
    shelf = %{"category" => "Pasta fresca / Pasta di semola"}
    assert evidence("Testarolo intero da 350 g.", shelf) == :simple
    assert evidence("Testaroli tagliati in vaschetta 420g.", shelf) == :simple
    assert evidence("Orecchiette pugliesi", shelf) == :simple

    refute evidence("Testarolo intero", %{})
    refute evidence("Testarolo intero", %{"category" => "Pasta fresca / Piatti pronti"})
    refute evidence("Testaroli con pesto", shelf)
    refute evidence("Orecchiette alle cime di rapa", shelf)
    refute evidence("Testarolo intero", Map.put(shelf, "sales_name", "Piatto da riscaldare"))
    refute evidence("Testarolo intero", Map.put(shelf, "ingredients", "Farina, uova"))
  end

  test "a descriptive passata title can identify a preserve but not a prepared sauce" do
    branded = %{"brand" => "Esempio"}

    assert evidence(
             "Esempio, Tradizione Italiana Passata Rustica, Densa e Gustosa - 500 g",
             branded
           ) == :simple

    refute evidence("Passata rustica con verdure", branded)
    refute evidence("Passata rustica", Map.put(branded, "category", "Piatti pronti"))
    refute evidence("Passata rustica", Map.put(branded, "description", "Crema di lenticchie"))
  end
end
