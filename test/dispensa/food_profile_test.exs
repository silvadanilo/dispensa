defmodule Dispensa.FoodProfileTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Bands, FoodProfile, Kitchen, Packs, Portions}
  alias Dispensa.Discovery.{ArchiveCatalog, ArchiveRecovery}

  test "practicality uses separate costs, adjustable without changing measurements" do
    for {method, score} <- [air: 10, drain: 9, heat: 9, slice: 8, pan: 7, soak: 2] do
      assert FoodProfile.practice(method).score == score
    end

    base = FoodProfile.practice(:soak)
    quick = FoodProfile.practice(:soak, %{advance: 0, batch: 0})
    assert quick.score > base.score
    assert Map.delete(quick, :score) == Map.delete(base, :score)
    assert base.advance == 12
  end

  test "one focaccella is a serving and the retail pack has six" do
    f = Kitchen.catalog("catalog")["off-80417927"]
    assert f["barcode"] == "8076809546478"
    assert f["source"] =~ "80417927"
    assert f["evidence"] == "ingredients"
    assert f["review_notes"] =~ "E471"
    assert f["official_stores"]["Carrefour"]["date"] == "2026-12-24"
    assert f["pack"] == 198
    assert Packs.piece(f) == 33
    assert Portions.fixed_serving?(f)
    refute Portions.whole_pack(f)
    assert Bands.info(f).eligible
    p = FoodProfile.describe(f, Bands.info(f), %{paid: 300, quantity: 198})
    assert p.portion == 33
    assert_in_delta p.per_portion["kcal"], 114.18, 0.01
    assert_in_delta p.per_energy["protein"], 2.168, 0.001
    assert p.prices == %{hundred: 152, serving: 50, protein: 404}
    assert FoodProfile.scale(%{"fiber" => 0}, 33) == %{"fiber" => 0.0}
    assert FoodProfile.describe(f, Bands.info(f)).prices.protein == nil
    meals = %{"0-snack" => %{"items" => %{f["id"] => 33}}}
    foods = %{f["id"] => f}
    assert [%{need: 33, packs: 1, buy: 198}] = Kitchen.shopping(meals, %{}, foods, %{})
    assert Kitchen.shopping(meals, %{}, foods, %{f["id"] => 33}) == []
  end

  test "a portion is compared only to known, agreed targets" do
    portion = %{"fiber" => 0, "protein" => 20, "kcal" => 240}
    targets = %{"set" => true, "protein" => 100, "kcal" => 2400, "fiber" => 25, "salt" => 5}

    assert FoodProfile.shares(targets, portion) == %{
             "fiber" => 0.0,
             "protein" => 20.0,
             "kcal" => 10.0
           }

    assert FoodProfile.shares(%{targets | "set" => false}, portion) == %{}
    assert FoodProfile.shares(targets, nil) == %{}
  end

  test "animal ingredients in another language and unresolved OFF conflicts block a reviewed panel" do
    raw = %{
      "code" => "12345678",
      "review" => "compatibile",
      "panels" => ["farina, aromi, E471", "wheat, milk"],
      "names" => ["Pane"],
      "ingredients_text" => "farina, aromi, E471"
    }

    assert {:error, [:source_or_ingredients]} =
             ArchiveCatalog.reviewed(raw, ["Altro"], MapSet.new(), MapSet.new())

    assert {:error, [:off_non_vegan]} =
             ArchiveCatalog.reviewed(
               Map.put(raw, "ingredients_analysis_tags", ["en:non-vegan"]),
               ["Altro"],
               MapSet.new(),
               MapSet.new()
             )
  end

  test "only the reviewed simple foods use the corresponding CREA estimate" do
    apple = Kitchen.catalog("catalog")["off-4056489186373"]
    assert apple["estimated"]
    assert %{eligible: true, role: :fruit} = Bands.info(apple)
    assert apple["nutrition_source"] =~ "007120"
    assert apple["nutrition_note"] =~ "CREA"
    assert is_nil(apple["salt"])
    assert is_nil(apple["pack"])
  end

  test "all reviewed products retain their source and menu boundary" do
    for {_, %{"reviewed_off" => true} = f} <- Kitchen.catalog("catalog") do
      assert f["source"] =~ ~r"(openfoodfacts\.org/product/|carrefour\.it/p/)"
      refute ArchiveRecovery.animal?(f["ingredients"])
      assert f["evidence"] in ["ingredients", "label"]
      assert Bands.info(f).eligible == (f["manual_only"] != true)
      assert Enum.all?(~w(kcal protein carbs fat), &is_number(f[&1]))
      refute Map.has_key?(f, "b12")
    end
  end
end
