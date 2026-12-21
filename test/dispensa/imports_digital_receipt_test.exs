defmodule Dispensa.Imports.DigitalReceiptTest do
  use ExUnit.Case, async: true

  alias Dispensa.Imports.{DigitalReceipt, Review, Scan}

  @sample """
  Lidl Italia S.r.l.
  Via Esempio 45
  RIEPILOGO DIGITALE DI ACQUISTO
  DESCRIZIONE IVA PREZZO(€)
  FARRO SOLE   4% 4,20
  Cad 1,40 Pz. 3
  Coupon Lidl Points 4% -1,00
  ARTICOLI DA CUCINA-1234567
      22% 2,00
  Coupon Lidl Points 22% -0,40
  TE VERDE 10% 1,30
  Coupon Lidl Points 10% −0,10
  VALORE SCONTI 1,50
  SUBTOTALE 6,00
  TOTALE COMPLESSIVO 6,00
  DI CUI IVA 0,58
  Lidl Pay 6,00
  Sconto a pagare 6,00
  Importo pagato 6,00
  21-03-2030 16:23
  DOCUMENTO N. 9999-0000
  """

  test "full or cropped digital receipts preserve the order of discounted items" do
    assert DigitalReceipt.layout?("FARRO SOLE\nCad 1,40 Pz. 3\nTE VERDE")
    assert DigitalReceipt.layout?("FARRO SOLE\nCoupon Lidl Points")
    refute DigitalReceipt.layout?("FARRO 1,30 V\nARTICOLI 1\nTOTALE 1,30")

    clean = Scan.sanitize(@sample, :receipt)

    assert clean ==
             String.trim("""
             3x FARRO SOLE 4,20
             SCONTO -1,00
             ARTICOLI DA CUCINA 2,00
             SCONTO -0,40
             TE VERDE 1,30
             SCONTO -0,10
             TOTALE 6,00
             DATA 2030-03-21
             """)

    assert Scan.sanitize(clean, :receipt) == clean
    assert {:ok, doc} = Scan.document(clean, [], :receipt)
    assert {:ok, pasted} = Scan.document(@sample, [], :receipt)
    assert pasted == put_in(doc, ["receipt", "store_hint"], "Lidl")
    assert Review.fingerprint(pasted) == Review.fingerprint(doc)
    assert {:ok, ^pasted} = Review.parse(Jason.encode!(pasted))
    assert {:ok, ^doc} = Review.parse(Jason.encode!(doc))
    assert Review.totals(doc) == %{gross: 750, discount: 150, paid: 600, valid?: true}
    assert %{"food_lines" => 2, "lines" => [a, b, c]} = doc["receipt"]
    assert %{"packages" => 3, "paid_cents" => 320} = a
    assert %{"key" => nil, "paid_cents" => 160} = b
    assert %{"key" => "p2", "paid_cents" => 120} = c
    assert [%{packages: 3, paid: 320}, %{paid: 120}] = Review.rows(doc, %{}, %{}, nil)
  end

  test "retailer hints survive a cropped header without retaining private lines" do
    for raw <- [
          "LIDL ITALIA S.R.L. a socio unico\nVia Esempio 45\nAVENA 4% 2,00\nTOTALE 2,00",
          "AVENA 4% 2,00\nCoupon Lid1 Points 4% -0,20\nTOTALE 1,80",
          "AVENA 4% 2,00\nTOTALE 2,00\nLidl Pay 2,00"
        ] do
      assert DigitalReceipt.store_hint(raw) == "Lidl"
      assert {:ok, doc} = Scan.document(raw, [], :receipt)
      assert Review.totals(doc).valid?
      assert %{"store_hint" => "Lidl", "store_verified" => false} = doc["receipt"]
      assert [%{"name" => "AVENA"}] = doc["products"]
      assert is_nil(DigitalReceipt.store_hint(Scan.sanitize(raw, :receipt)))
      refute Jason.encode!(doc) =~ "Esempio"
    end
  end

  test "a screenshot title survives navigation icons and agrees with a repeated footer" do
    title = "< 21 mar 2030 ☆ ⋮\n"
    cropped = @sample |> String.split("Importo pagato") |> hd()

    for text <- [title <> cropped, title <> @sample, @sample] do
      assert {:ok, doc} = Scan.document(text, [], :receipt)
      assert doc["receipt"]["date"] == "2030-03-21"
      assert Review.totals(doc).valid?
      assert length(doc["receipt"]["lines"]) == 3
    end

    assert {:ok, ambiguous} = Scan.document("22 mar 2030\n" <> @sample, [], :receipt)
    assert is_nil(ambiguous["receipt"]["date"])
    assert Review.totals(ambiguous).valid?
  end

  test "a product brand, receipt layout or generic coupon never selects Lidl" do
    for text <- [
          "LIDL AVENA 2,00",
          "AVENA LIDL ITALIA 2,00",
          "LIDL ITALIA AVENA 2,00",
          "COUPON 4% -0,20",
          "RIEPILOGO DIGITALE DI ACQUISTO\nAVENA 4% 1,00\nTOTALE 1,00"
        ] do
      assert is_nil(DigitalReceipt.store_hint(text))
    end
  end

  test "the payment amount and the subtotal cannot replace the printed total" do
    for replacement <- ["", "TOTALE 6,10"] do
      text = String.replace(@sample, "TOTALE COMPLESSIVO 6,00", replacement)
      assert {:ok, doc} = Scan.document(text, [], :receipt)
      assert %{paid: 600, valid?: false} = Review.totals(doc)
      assert length(doc["receipt"]["lines"]) == 3
    end
  end

  test "an inconsistent or unreadable count never defaults to a single pack" do
    for pieces <- ["Cad 1,40 Pz. 4", "Cad 1,40 Pz. O", "Cad 0,00 Pz. 0"] do
      clean = @sample |> String.replace("Cad 1,40 Pz. 3", pieces) |> Scan.sanitize(:receipt)
      assert clean =~ "VERIFICA QUANTITÀ"
      assert Scan.sanitize(clean, :receipt) == clean
      assert {:error, message} = Scan.document(clean, [], :receipt)
      assert message =~ "pezzi"
    end
  end

  test "a standalone VAT and price needs a label, and discounts cannot skip a rejected row" do
    for label <- ["", "CLIENTE 12345678", "???", "DESCRIZIONE IVA PREZZO"] do
      text = "RISO 4% 2,50\n#{label}\n10% 1,00\nCoupon Lidl Points 10% -0,30\nTOTALE 2,20"
      clean = Scan.sanitize(text, :receipt)
      assert clean =~ "VERIFICA ARTICOLO"
      refute clean =~ "CLIENTE"
      assert Scan.sanitize(clean, :receipt) == clean
      assert {:error, _} = Scan.document(clean, [], :receipt)
    end
  end

  test "wrapped food with multiple coupons, a missing minus sign and strict manual edits" do
    text = "ORZO\n4% 2.80\nCoupon Lidl Points 4% - 0,20\nCoupon Lidl Points 4% 0,10-\nTOTALE 2,50"
    assert {:ok, doc} = Scan.document(text, [], :receipt)
    assert [%{"name" => "ORZO"}] = doc["products"]
    assert %{discount: 30, paid: 250, valid?: true} = Review.totals(doc)
    unsigned = String.replace(text, "0,10-", "0,10")
    assert Scan.sanitize(unsigned, :receipt) =~ "VERIFICA SCONTO"
    assert {:error, _} = Scan.document(unsigned, [], :receipt)

    for line <- ["???", "CLIENTE TEST 1,00", "TOTALE 2,50"] do
      assert {:error, _} =
               Scan.document(
                 "ORZO 2,50\nARTICOLI DA CUCINA 1,00\n#{line}\nTOTALE 3,50",
                 [],
                 :receipt
               )
    end
  end
end
