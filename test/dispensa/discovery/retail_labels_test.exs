defmodule Dispensa.Discovery.RetailLabelsTest do
  use ExUnit.Case, async: true

  alias Dispensa.Discovery.{PublicProduct, Retail, RetailLabels}
  alias Dispensa.{Packs, Planner}

  # Use the versioned transcription for the admission test. All changes to the
  # listing and counterexamples below are synthetic, with no live pages.
  @proof File.read!("priv/discovery/retail-labels.json")
         |> Jason.decode!()
         |> Enum.find(&(&1["product"]["barcode"] == "8017596126009"))

  defp listing do
    Map.merge(@proof["listing"], %{
      "nutrition_issue" => "missing_table",
      "unit_inferred" => true,
      "estimated" => true,
      "ingredients" => "",
      "allergens" => "",
      "storage" => "unknown"
    })
  end

  test "a photograph of one SKU cannot classify the whole assortment" do
    assert [other, variant] = rows = RetailLabels.expand([listing()])
    assert rows == RetailLabels.expand(rows)
    assert other["name"] == "Cotolette di soia"
    assert other["ingredients"] == "" and is_nil(other["barcode"]) and is_nil(other["kcal"])
    assert Retail.evidence(other, PublicProduct.assess_retail(other)) == :unknown
    row = Retail.normalize(variant)
    assert RetailLabels.verified_panel?(row)
    assert row["source"] == listing()["source"]
    assert row["source_title"] == listing()["name"]
    assert row["review_source"] == @proof["review"]
    assert row["panel_source"] == row["nutrition_source"]
    assert row["nutrition_source"] == @proof["photo"]
    assert row["ingredients"] =~ "tracce di uova e latte"
    assert row["storage"] == "fridge"
    refute row["estimated"]
    assert %{stage: :classified, food: f} = Retail.classify(row, PublicProduct.assess_retail(row))
    assert f["roles"] == [["patty", "secondo vegetale"]]
    assert f["kcal"] == 180 and f["protein"] == 16 and f["fat"] == 4.3 and f["carbs"] == 17
    assert f["iron"] == 3.5 and f["b12"] == 0.54 and is_nil(f["calcium"])
    assert f["whole_pieces"] and Packs.piece(f) == 25
    assert Planner.suggestible_food?(f["id"], f)
    info = Dispensa.Bands.info(f)
    sizes = Dispensa.Plates.sizes(f, info)
    assert sizes == [75, 100, 125, 150, 175, 200]
    assert Dispensa.Plates.at_home(sizes, f, info, 90) == [75]
    assert Dispensa.Plates.at_home(sizes, f, info, 50) == []
    assert Dispensa.Plates.word(f, info) == "nuggets di soia"
  end

  test "a changed or protected retailer listing wins even without a complete table" do
    for {k, v} <- [
          {"external_id", "different"},
          {"dataset", "other"},
          {"brand", "other"},
          {"name", "Nuggets di soia"},
          {"description", "Altra ricetta"},
          {"source", "https://example.org"},
          {"quantity", "2x200g"},
          {"pack", 400},
          {"unit", "ml"},
          {"sales_name", "Formaggio"},
          {"barcode", "123"},
          {"ingredients", "uova"},
          {"allergens", "Contiene latte"},
          {"vegan_statement", "Adatto ai vegani"},
          {"nutrition_issue", "ambiguous"},
          {"protein", 0},
          {"fiber", 0},
          {"iron", 0},
          {"storage", "frozen"},
          {"personal", true},
          {"manual_only", true},
          {"receipt_confirmation", true},
          {"id", "my-test"},
          {"verdict", "blocked"}
        ] do
      row = Map.put(listing(), k, v)
      assert RetailLabels.expand([row]) == [row], k
    end

    repeated = [listing(), listing()]
    assert RetailLabels.expand(repeated) == repeated

    official = %{
      "name" => "Confezione rivista",
      "barcode" => "08017596126009",
      "ingredients" => "Latte"
    }

    assert RetailLabels.expand([listing(), official]) == [listing(), official]
  end

  test "an empty shared placeholder can use a checked retailer table, preserving its ID" do
    proof =
      Jason.decode!(File.read!("priv/discovery/retail-labels.json"))
      |> Enum.find(&(&1["product"]["barcode"] == "8003170090095"))

    old =
      Map.merge(proof["archive_match"], %{
        "archive" => true,
        "retail_hold" => true,
        "manual_only" => true,
        "barcode" => "8003170090095",
        "id" => "public-8003170090095",
        "unit" => "g",
        "nutrition_issue" => "missing_table",
        "storage" => "unknown",
        "ingredients" => "",
        "evidence" => "spesaveg"
      })

    assert {:retail, f} = card = RetailLabels.complete({:pending, old})
    assert f["id"] == old["id"] and f["index_source"] == old["source"]
    assert f["source"] == proof["listing"]["source"] and f["nutrition_source"] == f["source"]
    assert f["review_source"] == proof["review"] and f["label_photo"] == proof["photo"]
    assert f["ingredients"] =~ "senape e lupini" and f["allergens"] =~ "sedano"
    assert f["kcal"] == 249 and f["protein"] == 13 and f["storage"] == "fridge"
    assert f["whole_pieces"] and Packs.piece(f) == 80
    assert Planner.suggestible_food?(f["id"], f)
    assert RetailLabels.complete(card) == card

    for {key, value} <- [
          {"id", "my-item"},
          {"personal", true},
          {"receipt_confirmation", true},
          {"barcode", "123"},
          {"source", "https://example.org"},
          {"store", "Altro"},
          {"brand", "Altro"},
          {"name", "Altro"},
          {"ingredients", "Uova"},
          {"allergens", "latte"},
          {"protein", 0},
          {"pack", 200},
          {"spesaveg_verdict", "blocked"},
          {"storage", "frozen"}
        ] do
      input = {:pending, Map.put(old, key, value)}
      assert RetailLabels.complete(input) == input
    end
  end

  test "an arbitrary URL or a changed transcription is never proof" do
    [_, variant] = RetailLabels.expand([listing()])
    refute RetailLabels.verified_panel?(%{"review_source" => @proof["review"]})

    for {k, v} <- [
          {"ingredients", "proteine di uovo"},
          {"name", "Cotolette di soia"},
          {"barcode", nil},
          {"pack", 400},
          {"review_source", "https://example.org/"},
          {"fat", 0},
          {"panel_source", nil},
          {"source_title", "altro"}
        ] do
      refute RetailLabels.verified_panel?(Map.put(variant, k, v))
    end

    for item <- [
          Map.put(variant, "ingredients", "Uova e latte"),
          Map.put(variant, "personal", true),
          Map.put(variant, "allergens", "Contiene latte")
        ] do
      refute PublicProduct.assess_retail(item).stage == :classified
    end
  end
end
