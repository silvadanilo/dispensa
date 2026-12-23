defmodule Dispensa.Imports.RecoveryIdentitiesTest do
  use ExUnit.Case, async: true
  alias Dispensa.Imports.{Recovery, Review}

  @code "4335619451780"
  @id "raw-" <> @code
  @item %{
    "name" => "Tofu affumicato",
    "brand" => "Germoglio",
    "barcode" => @code,
    "store" => "Coop",
    "also_at" => %{"Lidl" => "origin"},
    "source" => "https://spesaveg.com/prodotto/" <> @code,
    "verdict" => "ingredients"
  }

  defp identities(item, foods \\ %{}) do
    Recovery.identities(%{candidates: %{@code => item}}, foods)
  end

  defp row(name, fields \\ %{}) do
    %{
      key: "p1",
      match: :none,
      product: Map.merge(%{"name" => name}, fields),
      lines: [%{"raw" => name}]
    }
  end

  test "retail identity is stable across incomplete nutrition and unavailable pack data" do
    indexed = identities(@item)
    assert indexed[@id]["id"] == @id
    assert indexed[@id]["barcode"] == @code
    assert indexed[@id]["pack"] == nil
    assert indexed[@id]["unit"] == nil

    preview = %{
      "source" => "https://it.openfoodfacts.org/product/" <> @code,
      "reason" => "Manca la tabella",
      "unit" => "g",
      "pack" => 180,
      "protein" => 15
    }

    identity = identities(Map.put(@item, "preview", preview))[@id]
    assert identity["source"] == @item["source"]
    assert identity["pack"] == 180
    assert identity["preview"] == preview
    assert identity["reason"] == "Manca la tabella"
    refute Map.has_key?(identity, "protein")
    refute Map.has_key?(identity, "kcal")
    assert Recovery.identity_id(identity) == @id
    refute Map.has_key?(identities(@item, %{"my-private" => %{"barcode" => @code}}), @id)
  end

  test "a source identifies only a curated local product and disappears once completed" do
    local = Recovery.identities(%{candidates: %{}}, %{})
    f = Enum.find(Map.values(local), &String.starts_with?(&1["name"], "Aranciata"))
    id = "raw-local-" <> Review.fingerprint(f["source"])
    assert Recovery.identity_id(f) == id
    assert local[id] == f
    assert f["unit"] == "ml" and f["pack"] == 1500

    assert %{"p1" => [^id]} =
             Recovery.suggestions([row("ARANCIATA ZERO ZUCCH 1,5L")], local, "Lidl")

    assert %{} == Recovery.suggestions([row("ARANCIATA ZERO 500 ML")], local, "Lidl")
    refute Map.has_key?(identities(@item, %{"my" => Map.take(f, ["source"])}), id)

    for source <- [nil, "", "Etichetta personale", "https://example.org"] do
      refute Recovery.identity_id(%{"source" => source})
    end
  end

  test "a seitan candidate remains linkable before nutrition is complete" do
    item =
      Map.merge(@item, %{
        "name" => "Seitan affumicato",
        "preview" => %{"ingredients" => "Seitan, sale"}
      })

    options = identities(item)
    assert options[@id]["ingredients"] == "Seitan, sale"
    assert %{"p1" => [@id]} = Recovery.suggestions([row("SEITAN AFFUMICATO")], options, "Lidl")
  end

  test "blocked, duplicate and mismatched codes cannot become index identities" do
    for changes <- [
          %{"check" => "blocked"},
          %{"check" => "duplicate"},
          %{"barcode" => "4056489068211"},
          %{"barcode" => nil},
          %{"preview" => %{"ingredients" => "Latte e miele"}},
          %{"preview" => %{"ingredients" => "Seitan, uova"}}
        ] do
      refute Map.has_key?(identities(Map.merge(@item, changes)), @id)
    end
  end

  test "a promoted bakery item preserves old receipt links and separates traces from ingredients" do
    foods = Dispensa.Kitchen.catalog("catalog")
    pita = foods["ld-pane-pita"]
    original = "https://it.openfoodfacts.org/product/4750640000000001000000"
    id = "raw-local-" <> Review.fingerprint(original)
    assert Recovery.identity_id(pita) == id
    assert pita["barcode"] == nil
    assert pita["kcal"] == 237 and pita["salt"] == 0.84
    assert pita["fiber"] == nil
    refute Dispensa.Barcode.blocked?(pita["ingredients"])
    refute pita["ingredients"] =~ "latte"
    assert pita["traces"] =~ "latte"
    assert Dispensa.Barcode.blocked?("Farina, acqua, latte. Può contenere tracce di uova.")
    refute Map.has_key?(Recovery.identities(%{candidates: %{}}, foods), id)

    body = %{
      "receipt_aliases" => %{"lidl:pane pita" => id},
      "stock" => %{},
      "imports" => %{"sample" => %{"links" => %{"p1" => id}, "price_basis" => %{"p1" => nil}}}
    }

    updated = Dispensa.Imports.Identities.resolve(body, foods)

    assert updated ==
             body
             |> put_in(["receipt_aliases", "lidl:pane pita"], "ld-pane-pita")
             |> put_in(["imports", "sample", "links", "p1"], "ld-pane-pita")

    assert Dispensa.Imports.Identities.resolve(body, %{"my-food" => %{"source" => original}}) ==
             body
  end

  test "a nominal weight alone cannot identify bread or override a different variety" do
    foods = Map.take(Dispensa.Kitchen.catalog("catalog"), ["ld-pane-pita"])

    for {shop, label} <- [
          {"Lidl", "PANE"},
          {"Lidl", "PANE 160 G"},
          {"Lidl", "PANE PITA 650G"},
          {"Lidl", "PANE PITA INTEGRALE"},
          {"Tigros", "PANE PITA"}
        ] do
      {:ok, doc} = Dispensa.Imports.Scan.document(label <> " 1,00\nTOTALE 1,00", [], :receipt)
      assert [%{match: :none, candidates: []}] = Review.rows(doc, foods, %{}, shop)
    end
  end

  test "suggestions respect the shop and variant even for rows with nutritional matches" do
    raw = identities(@item)
    r = %{row("TOFU AFFUMICATO GR 180") | match: :uncertain}
    assert Recovery.suggestions([r], raw, "Coop") == %{"p1" => [@id]}
    assert Recovery.suggestions([r], raw, "Lidl") == %{"p1" => [@id]}

    for shop <- ["", "Tigros", nil] do
      assert Recovery.suggestions([r], raw, shop) == %{}
    end

    for skip <- [
          %{r | match: :excluded},
          %{r | lines: []},
          row("TOFU NATURALE"),
          row("TOFU AFFUMICATO 180G 300G"),
          row("TOFU AFFUMICATO", %{"brand" => "Altro"})
        ] do
      assert Recovery.suggestions([skip], raw, "Lidl") == %{}
    end
  end

  test "known sizes and explicit barcodes rule out contradictions" do
    raw = identities(Map.put(@item, "preview", %{"unit" => "g", "pack" => 180}))

    assert Recovery.suggestions([row("EAN", %{"barcode" => @code})], raw, "Lidl") == %{
             "p1" => [@id]
           }

    assert Recovery.suggestions([row("TOFU AFFUMICATO 180g")], raw, "Lidl") == %{"p1" => [@id]}

    for skip <- [
          row("TOFU AFFUMICATO 180ml"),
          row("TOFU AFFUMICATO 150g"),
          row("TOFU AFFUMICATO", %{"barcode" => "4056489068211"}),
          row("TOFU AFFUMICATO", %{"barcode_candidate" => @code}),
          row("TOFU NATURALE", %{"barcode" => @code}),
          row("TOFU AFFUMICATO 160 G", %{"barcode" => @code})
        ] do
      assert Recovery.suggestions([skip], raw, "Lidl") == %{}
    end
  end

  test "multiple plausible identities require a choice and display up to four IDs" do
    codes = ~w(0520000295676 17752275 20001568 4056489068198 4056489230410)

    candidates =
      Map.new(codes, &{&1, Map.merge(@item, %{"name" => "Tofu naturale", "barcode" => &1})})

    raw = Recovery.identities(%{candidates: candidates}, %{})
    assert %{"p1" => ids} = Recovery.suggestions([row("TOFU NATURALE")], raw, "Lidl")
    assert length(ids) == 4 and length(Enum.uniq(ids)) == 4
    assert Enum.all?(ids, &Map.has_key?(raw, &1))
  end
end
