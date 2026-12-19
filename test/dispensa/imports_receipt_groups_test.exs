defmodule Dispensa.Imports.ReceiptGroupsTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Costs, Imports, Kitchen}
  alias Dispensa.Imports.{Review, Scan}

  test "a second reading needs matching words and must not reinterpret a weight or a flavour" do
    alias Dispensa.Imports.ReceiptLabels
    assert ReceiptLabels.confusable?("MARMELLATA MONOOLE", "MARMELLATA MONDOLE")
    assert ReceiptLabels.confusable?("RISO ROSSO SOTA", "RISO ROSSO SOIA")
    refute ReceiptLabels.confusable?("SUCCO MELE ROSSE", "SUCCO MELE VERDI")
    refute ReceiptLabels.confusable?("SUCCO MELE G125", "SUCCO MELE G120")
    refute ReceiptLabels.confusable?("SOTA", "SOIA")
  end

  test "repeated products group by spelling while all raw prices and discounts survive" do
    text = """
    BISCOTTI AVENA 50,LEM 2,10
    _SCONTO VALORE -0,12
    RISO ROSSO 2,60
    BISCOTTI AVENA SOLEM 2,10
    BISCOTTI AVENA SOLEMÙ 2,10
    TOTALE 8,78
    """

    assert {:ok, doc} = Scan.document(text, [], :receipt)
    assert {:ok, ^doc} = Review.parse(Jason.encode!(doc))

    assert [
             %{
               product: %{"name" => "BISCOTTI AVENA SOLEM"},
               lines: [first, _, _],
               paid: 618,
               packages: nil
             },
             %{paid: 260}
           ] = Review.rows(doc, %{}, %{}, nil)

    assert first["raw"] == "BISCOTTI AVENA 50,LEM"
    assert first["discount_cents"] == 12
    assert Review.totals(doc).valid?
  end

  test "a corrupted discount with no visible minus is flagged instead of becoming a purchase" do
    for noise <- ["___SCONTO VALORE", "lFEEONTO VALORE", "| SCONTO VALORE"] do
      input = "Mandorle 2,20\n#{noise} 0,14\nTOTALE 2,34"
      clean = Scan.sanitize(input, :receipt)
      assert clean =~ "VERIFICA SCONTO"
      assert {:error, msg} = Scan.document(clean, [], :receipt)
      assert msg =~ "sconto alla riga 2"
      assert {:error, _} = Scan.document(input, [], :receipt)
    end
  end

  test "group a single interior typo only against repeated evidence, never combine sizes, flavours or prices" do
    text = """
    MARMELLAIA MORE FATTORIA 2,01
    MARMELLATA MORE FATTORIA 2,01
    MARMELLATA MORE FATTORIA 2,01
    MARMELLATA PERE FATTORIA 2,01
    MARMELLAIA MORE FATTORIA 3,21
    AVENA 150 G 2,01
    AVENA 100 G 2,01
    RISO ROSSO 2,01
    RISO ROSA 2,01
    """

    assert {:ok, doc} = Scan.document(text, [], :receipt)
    assert length(doc["products"]) == 7
    assert [%{lines: [_, _, _]} | rest] = Review.rows(doc, %{}, %{}, nil)
    assert Enum.all?(rest, &(length(&1.lines) == 1))
  end

  test "a scanned line is a package for inventory and prices only after explicit confirmation" do
    food = %{"id" => "o", "name" => "Orzo", "unit" => "g", "pack" => 300}
    foods = %{"o" => food}
    {:ok, doc} = Scan.document("ORZO 2,12\nORZO 2,12\nSCONTO -0,04\nTOTALE 4,20", [], :receipt)
    [row] = Review.rows(doc, foods, %{}, "")
    ref = Review.fingerprint(doc)
    {:ok, b} = Costs.set_budget(Kitchen.initial({:user, 8}), "10")
    {:ok, b} = Imports.record(b, ref, doc, [row], "", "", false)

    for approval <- [false, true, :one_per_line] do
      {:ok, linked} = Imports.link(b, ref, row, food, "", false, approval)
      [item] = Imports.inventory(linked, ref, [row], foods)
      prices = Costs.planning(linked, foods, "2026-03-02", ~D[2026-03-03]).prices

      if approval == :one_per_line do
        assert item.count == 2 and item.bought == 2
        assert %{"o" => %{paid: 420, quantity: 600}} = prices
      else
        refute item.count
        refute item.bought
        assert prices == %{}
      end

      assert linked["stock"] == b["stock"]
      assert Imports.entry(linked, ref)["receipt"] == Imports.entry(b, ref)["receipt"]
    end
  end
end
