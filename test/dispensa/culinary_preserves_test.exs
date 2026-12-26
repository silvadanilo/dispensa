defmodule Dispensa.CulinaryPreservesTest do
  use ExUnit.Case, async: true

  alias Dispensa.Culinary.Preserves

  defp food(fields \\ %{}) do
    Map.merge(
      %{"archive" => true, "unit" => "g", "kcal" => 175, "fat" => 11.0, "pack" => 190},
      fields
    )
  end

  test "explicit oil percentage incompatible with whole nutrition yields a transparent drained estimate" do
    f = food()
    name = "ciliegino secchi"

    ingredients =
      "pomodori ciliegini secchi reidratati 57,9%, olio extra vergine di oliva 41,6%, aceto di vino, sale"

    assert Preserves.classify(f, name, ingredients, MapSet.new()) ==
             [drained_preserve: "pomodori secchi sgocciolati"]

    f = Map.put(f, "roles", [["drained_preserve", "pomodori secchi sgocciolati"]])
    estimate = Preserves.prepare(f, :drained_preserve)
    assert estimate["weight_basis"] == "drained"
    assert estimate["pack"] == nil
    assert estimate["sale_pack"] == 190
    assert estimate["estimated"]
    assert estimate["fat"] == 11.0
    assert estimate["nutrition_note"] =~ "come stima"
  end

  test "oily mushroom preserve keeps the complete product and its nutritional values" do
    f = food(%{"kcal" => 304, "fat" => 32, "pack" => 180})

    ingredients =
      "funghi misti 65% (agaricus bisporus 70%, pleurotus ostreatus 30%), olio di semi di girasole, sale, aglio"

    assert Preserves.classify(
             f,
             "misto funghi trifolati",
             ingredients,
             MapSet.new(["en:canned-mushrooms"])
           ) ==
             [oil_preserve: "funghi conservati sott’olio"]

    updated =
      Preserves.prepare(
        Map.put(f, "roles", [["oil_preserve", "funghi conservati sott’olio"]]),
        :oil_preserve
      )

    assert updated["weight_basis"] == "as_sold"
    assert updated["pack"] == 180
    assert updated["estimated"]
  end

  test "inconsistent or ambiguous weight bases stay unresolved" do
    ingredients = "carciofi 60%, olio di semi di girasole 36%, aceto di vino, sale"

    assert Preserves.classify(
             food(%{"kcal" => 550, "fat" => 58}),
             "carciofi interi",
             ingredients,
             MapSet.new()
           ) == []

    assert Preserves.classify(
             food(%{"kcal" => 447, "fat" => 48}),
             "carciofi grigliati",
             ingredients,
             MapSet.new()
           ) == []

    assert Preserves.classify(
             food(),
             "pomodori secchi",
             "pomodori secchi 62%, olio di oliva, aceto, sale",
             MapSet.new()
           ) == []

    assert Preserves.classify(
             food(%{"unit" => "ml"}),
             "ciliegino secchi",
             "pomodori secchi, olio di oliva",
             MapSet.new()
           ) == []
  end

  test "prepared salads and concentrated tomato products get specific uses" do
    assert Preserves.classify(
             food(),
             "insalata capricciosa",
             "ortaggi misti, sedano rapa, carote, peperoni, olio di semi di girasole",
             MapSet.new()
           ) ==
             [dressed_salad: "insalata capricciosa"]

    assert Preserves.classify(
             food(%{"kcal" => 92}),
             "organic tomato paste",
             "organic tomato paste (51%), organic tomato puree (48%), salt",
             MapSet.new()
           ) ==
             [tomato_paste: "concentrato di pomodoro"]

    assert Preserves.classify(
             food(%{"kcal" => 38}),
             "sapori di sicilia 6 pz",
             "salsa pronta di pomodoro, pomodori",
             MapSet.new()
           ) == []
  end
end
