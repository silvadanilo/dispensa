defmodule Dispensa.Discovery.RetailTest do
  use ExUnit.Case, async: true
  alias Dispensa.Discovery.{Retail, PublicProduct}
  alias Dispensa.{Catalog, Planner, Stores}

  defp classify(name, text, extra \\ %{}) do
    row =
      Map.merge(
        %{
          "dataset" => "test",
          "external_id" => "one",
          "store" => "Tigros",
          "source" => "https://example.test/1",
          "name" => name,
          "ingredients" => text,
          "unit" => "g",
          "nutrition_issue" => "missing_table"
        },
        extra
      )

    Retail.evidence(row, PublicProduct.assess(row))
  end

  test "catalogue evidence survives absent macros without weakening animal and destination checks" do
    assert classify("Ceci", "Ceci, acqua, sale. Può contenere latte.") == :panel
    assert classify("Zucchero di canna", "") == :simple
    assert classify("Pita", "Farina di grano, acqua, sale, aromi, E471") == :panel
    assert classify("Pizza speciale", "") == :unknown
    assert classify("Tagliatelle ai funghi porcini", "") == :unknown
    assert classify("Rosmarino in vaso", "") == :destination
    assert classify("Indivia riccia", "Calibro: 200 g") == :simple

    for {name, ingredients} <- [
          {"Biscotti", "Farina, uova, zucchero"},
          {"Filetti di platessa", "Platessa, farina"},
          {"Frollini", "Farina, strutto"},
          {"Insalata russa", ""},
          {"Panettone ai lamponi", ""}
        ] do
      refute classify(name, ingredients) in [:simple, :approved, :panel, :claim]
    end

    assert classify("Gel", "Acqua, zucchero", %{"category" => "Cura persona / Corpo"}) ==
             :destination

    assert classify("Ceci", "Ceci", %{"personal" => true}) == :protected
  end

  test "retailer enrichment preserves recorded values and merges only one GTIN" do
    f = %{"barcode" => "123", "store" => "Tigros", "salt" => 0}

    updates = %{
      "x" => %{
        "barcode" => "123",
        "stores" => %{"Esselunga" => "https://example.test"},
        "fields" => %{"salt" => 1, "fiber" => 2}
      }
    }

    once = Retail.apply_updates(%{"x" => f}, updates)
    assert Retail.apply_updates(once, updates) == once
    assert once["x"]["salt"] == 0 and once["x"]["fiber"] == 2
    assert Stores.outlets(once["x"]) == ["Tigros", "Esselunga"]
    staple = Retail.apply_updates(%{"x" => %{f | "store" => "Base"}}, updates)
    assert Stores.outlets(staple["x"]) == ["Base", "Esselunga"]
    other = %{"x" => %{f | "barcode" => "124"}}
    assert other == Retail.apply_updates(other, updates)
  end

  test "the bundled updates keep existing values, shop links and distinct catalogue identities" do
    foods = Dispensa.Kitchen.catalog("catalog")
    pending = Catalog.pending()
    assert MapSet.disjoint?(MapSet.new(Map.keys(foods)), MapSet.new(Map.keys(pending)))
    barcodes = for {_, f} <- Map.merge(foods, pending), f["barcode"], do: f["barcode"]
    assert length(barcodes) == length(Enum.uniq(barcodes))

    assert "Esselunga" in Stores.outlets(foods["off-7649990821887"])
    assert Dispensa.Bands.info(foods["cf-8008705013617"]).role == :warm_grain

    assert Enum.any?(foods, fn {_, f} ->
             f["name"] == "Mele Red Delicious IGP" and f["estimated"] == true and
               f["nutrition_source"] == "mela" and f["kcal"] == foods["mela"]["kcal"]
           end)

    for {_, f} <- Map.merge(foods, pending), f["nutrition_issue"] == "drained_basis" do
      assert f["weight_basis"] == "drained"
      assert is_nil(f["pack"])
    end
  end

  test "pending packaged foods remain searchable but never contribute unknown macros to totals" do
    pending = Catalog.pending()
    assert map_size(pending) > 0

    for {id, food} <- pending do
      refute Planner.suggestible_food?(id, food)
      refute Dispensa.Discovery.ArchiveRecovery.animal?(food["ingredients"])
    end
  end
end
