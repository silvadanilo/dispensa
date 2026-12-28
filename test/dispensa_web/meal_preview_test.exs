defmodule DispensaWeb.MealPreviewTest do
  use ExUnit.Case, async: true
  alias Dispensa.Happened
  alias DispensaWeb.MealPreview

  defp product do
    %{
      "id" => "test",
      "name" => "Bevanda 4 x 125",
      "pack" => 500,
      "unit" => "ml",
      "serving_g" => 125,
      "kcal" => 40,
      "protein" => 3,
      "carbs" => 4,
      "fat" => 2
    }
  end

  test "pieces, fractional packs and ml converge on the same dose, including after edits" do
    food = product()
    row = Happened.from_label(food, nil, 100) |> Map.put(:n, 0)
    units = MealPreview.units(row, food)

    for {unit, qty} <- [{"ml", "250"}, {"piece", "2"}, {"pack", "0,5"}, {"portion", "2"}] do
      change = MealPreview.dose(units, unit, qty)
      draft = MealPreview.put(%MealPreview{}, 0, change)
      [edited] = MealPreview.rows([row], draft, %{}, false)
      assert edited.amount == "250 ml"
      assert Happened.values(edited)["kcal"] == 100
      assert MealPreview.units(edited, food) == units
    end

    refute MealPreview.dose(units, "g", "20")
    refute MealPreview.dose(units, "pack", "50000")
    refute MealPreview.dose(units, "pack", "-1")
    refute MealPreview.dose(units, "ml", "0")

    assert %{qty: "0,5"} =
             MealPreview.preview(%{item: row, units: units, unit: "ml"}, "pack", "250")

    assert Enum.map(MealPreview.units(row, Map.put(food, "pack_estimated", true)), &elem(&1, 0)) ==
             ["ml", "portion"]
  end

  test "a new quantity in the sentence supersedes corrections, duplicates never inherit them" do
    row = Happened.from_label(product(), nil, 100) |> Map.put(:n, 0)
    draft = %MealPreview{removed: [0]} |> MealPreview.put(0, %{scale: 2})

    for fresh <- [[%{row | amount: "250 ml"}], [row, %{row | n: 1}]] do
      assert {%MealPreview{changes: changes, removed: []}, swaps} =
               MealPreview.reconcile(draft, %{0 => {"test", 100}}, [row], fresh)

      assert changes == %{}
      assert swaps == %{}
    end

    assert {%MealPreview{removed: [2], changes: %{2 => %{scale: 2}}}, %{}} =
             MealPreview.reconcile(draft, %{}, [row], [%{row | n: 2}])
  end

  test "a quantity-free entry never invents a weight or a pack" do
    {:ok, row} = Happened.by_hand("Dolce", %{"kcal" => "300"})
    assert [{"portion", _, 1.0}] = MealPreview.units(row, nil)
  end
end
