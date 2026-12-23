defmodule Dispensa.Imports.RecoveryTest do
  use ExUnit.Case, async: true
  alias Dispensa.Imports.Recovery

  @ean "4335619451780"
  @item %{
    "store" => "Coop",
    "name" => "Tofu rosso",
    "brand" => "Germoglio",
    "barcode" => @ean,
    "also_at" => %{"Lidl" => "source"},
    "preview" => %{"pack" => 150, "unit" => "g"}
  }
  @index Recovery.index(%{foods: %{}, candidates: %{@ean => @item}})
  defp row(name),
    do: %{key: "x", match: :none, lines: [%{"paid_cents" => 100}], product: %{"name" => name}}

  test "only public terms, retailer and unresolved foods qualify for lookup" do
    missing = row("TOFU ROSSO 150G QZPRIVATE 12345")
    assert %{"x" => %{query: ["tofu", "rosso"]}} = Recovery.plan([missing], %{}, "Lidl", @index)
    assert Recovery.plan([missing], %{"x" => "id"}, "Lidl", @index) == %{}
    assert Recovery.plan([missing], %{}, "", @index) == %{}

    for r <- [
          %{missing | match: :alias},
          %{missing | match: :uncertain},
          %{missing | match: :excluded},
          %{missing | lines: []},
          row("SEITAN CON PANNA"),
          row("LATTE INTERO")
        ] do
      assert Recovery.plan([r], %{}, "Lidl", @index) == %{}
    end

    assert %{"x" => %{query: [], drafts: []}} =
             Recovery.plan([row("SIGLA QWXZ BIO")], %{}, "Lidl", @index)
  end

  test "seitan can be searched and matched to a receipt without sending private terms" do
    item = Map.put(@item, "name", "Seitan al naturale")
    index = Recovery.index(%{foods: %{}, candidates: %{@ean => item}})
    assert Recovery.manual("Seitan") == ["seitan"]

    assert %{"x" => %{query: ["seitan"], drafts: [%{"barcode" => @ean}]}} =
             Recovery.plan([row("SEITAN")], %{}, "Lidl", index)
  end

  test "preview fields are available offline, only for the selected shop" do
    r = row("TOFU ROSSO")

    assert %{"x" => %{drafts: [%{"store" => "Lidl", "pack" => 150}]}} =
             Recovery.plan([r], %{}, "Lidl", @index)

    assert %{"x" => %{drafts: []}} = Recovery.plan([r], %{}, "Tigros", @index)
    assert %{"x" => %{drafts: []}} = Recovery.plan([row("TOFU VERDE")], %{}, "Lidl", @index)
  end

  test "retail references retain public words and deduplicate promoted cards by source" do
    foods = Map.take(Dispensa.Kitchen.catalog("catalog"), ["ld-pane-pita"])
    index = Recovery.index(%{foods: foods, candidates: %{}})
    %{"x" => pita} = Recovery.plan([row("PANE PITA QZPRIVATE")], %{}, "Lidl", index)
    assert pita.query == ["pane", "pita"]
    assert pita.drafts == []

    %{"x" => bread} = Recovery.plan([row("PANE PITA")], %{}, "Lidl", index)

    hit = %{
      "source" => "https://it.openfoodfacts.org/product/4750640000000001000000",
      "name" => "Pane pita",
      "store" => "Lidl",
      "barcode" => nil
    }

    assert Recovery.merge(bread, "Lidl", [hit], foods) == []

    draft = %{hit | "source" => "https://it.openfoodfacts.org/product/1234567890123456789012"}
    assert Recovery.merge(bread, "Lidl", [draft, draft], %{}) == [draft]
    assert Recovery.merge(bread, "Tigros", [draft], %{}) == []
    assert Recovery.merge(bread, "Lidl", [draft], %{"private" => draft}) == []

    assert Recovery.merge(
             bread,
             "Lidl",
             [%{draft | "source" => "https://example.org/1234567890123456789012"}],
             %{}
           ) == []
  end

  test "the same barcode is shown once and never duplicated in a private catalogue" do
    plan = Recovery.plan([row("TOFU ROSSO")], %{}, "Lidl", @index)["x"]
    hit = Map.put(@item, "kcal", 110)
    assert [%{"kcal" => 110, "store" => "Lidl"}] = Recovery.merge(plan, "Lidl", [hit, hit], %{})
    assert [] == Recovery.merge(plan, "Lidl", [hit], %{"private" => @item})
    assert [] == Recovery.merge(%{plan | drafts: []}, "Tigros", [hit], %{})
  end

  test "printed weights rule out a wrong format, including decimal litres" do
    for name <- [
          "TOFU ROSSO 125g",
          "TOFU ROSSO 1,5kg",
          "TOFU ROSSO 150ml",
          "TOFU ROSSO 150g 300g"
        ] do
      assert %{"x" => %{drafts: []}} = Recovery.plan([row(name)], %{}, "Lidl", @index)
    end

    assert %{"x" => %{drafts: [%{"pack" => 150}]}} =
             Recovery.plan([row("TOFU ROSSO 150 G")], %{}, "Lidl", @index)

    assert %{"x" => %{drafts: [%{"pack" => 1500}]}} =
             Recovery.plan([row("ARANCIATA ZERO 1,5 L")], %{}, "Lidl", @index)
  end

  test "manual queries can specify new product names but not numbers, URLs or codes" do
    assert Recovery.manual("Sorgo Germogliato") == ~w(sorgo germogliato)

    for txt <- ["http://test.it", "23456789", "ABC@abc.com", "Latte", "SOIA 250g", "bio"] do
      assert Recovery.manual(txt) == []
    end
  end
end
