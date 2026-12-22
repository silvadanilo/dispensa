defmodule Dispensa.Imports.ScanTest do
  use ExUnit.Case, async: true

  alias Dispensa.Imports.{Review, Scan}

  test "receipt amounts are line totals in cents, discounts are applied before grouping" do
    text = """
    2x FARRO 3,04 V
    SCONTO VALORE -0,25
    SHOPPER BIO 0,07
    1x Farro 1.52
    SCONTO -0,10
    PERE 1,70
    TOTALE COMPLESSIVO 5,98
    03/01/2026 10:47
    """

    assert {:ok, doc} = Scan.document(text, [], :receipt)
    assert {:ok, ^doc} = Review.parse(Jason.encode!(doc))
    assert %{"date" => "2026-01-03", "food_lines" => 3, "lines" => [a, b, c, d]} = doc["receipt"]
    assert a["paid_cents"] == 279
    assert a["position"] == 1
    assert a["raw"] == "2x FARRO"
    assert c["key"] == a["key"]
    assert is_nil(b["key"])
    assert is_nil(d["packages"])
    assert [%{packages: 3, paid: 421}, %{packages: nil}] = Review.rows(doc, %{}, %{}, nil)
    assert Review.totals(doc) == %{gross: 633, discount: 35, paid: 598, valid?: true}
  end

  test "missing and discordant totals remain visible, never copied from the computed sum" do
    for extra <- ["", "\nTOTALE 1,05"] do
      assert {:ok, doc} = Scan.document("ORZO 1,00" <> extra, [], :receipt)
      refute Review.totals(doc).valid?
      assert is_nil(doc["receipt"]["date"])
      assert {:ok, ^doc} = Review.parse(Jason.encode!(doc))
    end
  end

  test "OCR returns editable products and no payment or loyalty data" do
    raw = """
    P. IVA 12345678901
    Via Esempio 33
    CARTA FEDELTÀ 4012345678901
    2x Ceci € 3,41 V
    SCONTO VALORE -0,05
    TOTALE COMPLESSIVO 3,36
    DI CUI IVA 0,31
    BANCOMAT ****4242 3,36
    PAGAMENTO ELETTRONICO 3,36
    RESTO 0,00
    13/04/2026 11:10:33
    """

    assert Scan.sanitize(raw, :receipt) ==
             "2x Ceci 3,41\nSCONTO -0,05\nTOTALE 3,36\nDATA 2026-04-13"

    assert Scan.sanitize("Punti 8549842\nFave\nmail@localhost\nBANCOMAT", :shelf) == "Fave"
  end

  test "a discount cannot jump over a rejected OCR row" do
    raw = "Farina 2,10\n???\nSCONTO -0,20\nTOTALE 1,90"
    clean = Scan.sanitize(raw, :receipt)
    assert clean =~ "VERIFICA ARTICOLO"
    assert {:error, _} = Scan.document(clean, [], :receipt)
  end

  test "Italian issue dates keep only a validated day, including after the payment" do
    for printed <- [
          "DATA: 7/4/2031 ORA 9.05",
          "07 – 04 – 2031 09 : 05 : 33",
          "Data di acquisto 07.04.31",
          "7 aprile 2031, 09:05",
          "DOCUMENTO N. 1234-5678 DEL 7/4/2031",
          "07-04-2031 09:05 DOCUMENTO N. 1234-5678"
        ] do
      raw = "RISO 1,20\nTOTALE 1,20\nPAGAMENTO ELETTRONICO 1,20\n" <> printed
      clean = Scan.sanitize(raw, :receipt)
      assert clean == "RISO 1,20\nTOTALE 1,20\nDATA 2031-04-07"
      assert {:ok, doc} = Scan.document(clean, [], :receipt)
      assert doc["receipt"]["date"] == "2031-04-07"
      assert Review.totals(doc).valid?
    end
  end

  test "conflicting or unrelated dates cannot set the purchase date or suppress items" do
    items = "RISO 1,20\nTOTALE 1,20"

    for text <- [
          "SCADENZA 12/04/2031",
          "DATA DI NASCITA 12/04/1993",
          "Buono valido fino al 15-01-2032",
          "DOCUMENTO N. 1234-5678",
          "DATA 29/02/2031 10:34",
          "DATA 07/04/2031 09:05\n08/04/2031 09:05"
        ] do
      assert Scan.sanitize(items <> "\n" <> text, :receipt) == items
    end

    assert {:error, _} = Scan.document(items <> "\nDATA 07/04/2031\n08/04/2031", [], :receipt)
  end

  test "edits reject missing prices, invalid dates, impossible discounts and ambiguous totals" do
    for row <- [
          "SCONTO -0,10\nFarro 2,10",
          "Orzo 1,20\nSCONTO -1,21",
          "Orzo 1,20\nPere",
          "Orzo 1,20\nTOTALE 1,20\nTOTALE 1,20",
          "0x Orzo 1,20",
          "1001x Farina 0,21",
          "Orzo 1,20\nDATA 2026-02-31",
          "Orzo 1,20\nCLIENTE TEST 1,29",
          "Reso -1,90",
          "Orzo 1,20\nSHOPPER",
          String.duplicate("x", 64001),
          <<255>>
        ] do
      assert {:error, _} = Scan.document(row, [], :receipt)
    end
  end

  test "same product in overlapping shelf photos contributes a single observation" do
    text = """
    4006381333931
    2x Zuppa | Marca | 4006381333931
    3x Zuppa | Marca
    Farina
    2x farina
    """

    assert {:ok, doc} = Scan.document(text, ["4006381333931"], :shelf)
    assert {:ok, ^doc} = Review.parse(Jason.encode!(doc))
    assert is_nil(doc["receipt"])
    assert length(doc["products"]) == 2
    assert Enum.sort(Enum.map(doc["observations"], & &1["visible"])) == [2, 3]
    assert Enum.all?(doc["observations"], &is_nil(&1["remaining"]))

    assert Enum.any?(
             doc["products"],
             &(&1["name"] == "Zuppa" and &1["barcode"] == "4006381333931")
           )
  end

  test "shelf barcode alone is a private candidate and cannot identify unrelated labels" do
    for {text, codes} <- [{"4006381333931", []}, {"", ["4006381333931"]}] do
      assert {:ok, doc} = Scan.document(text, codes, :shelf)
      assert [%{"barcode" => "4006381333931"}] = doc["products"]
      assert doc["auto_apply"] == false
      assert {:ok, ^doc} = Review.parse(Jason.encode!(doc))
    end

    for text <- ["Mele || 4006381333932", "0x Farro", "Cliente Mario", "Pera | 12345678"] do
      assert {:error, _} = Scan.document(text, [], :shelf)
    end

    assert {:error, _} = Scan.document("Mele", ["not-a-code"], :shelf)
  end

  @tag :tmp_dir
  test "invalid image content never becomes a path list, metadata or returned error details", %{
    tmp_dir: temp
  } do
    path = Path.join(temp, "invalid.jpg")
    File.write!(path, "private path\nnot a jpeg")
    assert {:error, message} = Scan.read(path, :receipt)
    refute message =~ "private"
    refute message =~ temp
    assert File.exists?(path)
  end

  test "accepts common retail product words (Via Verde Bio, Carta forno, Cassa acqua), Unicode minus, repeated dates, accent search and FF fill bytes" do
    text = """
    Cannellini Via Verde Bio 1,19
    Carta forno 1,99
    Cassa acqua 1,80
    *Piselli 2,49
    SCONTO −0,50
    TOTALE 6,97
    DATA 2026-04-13
    13/04/2026
    """

    assert {:ok, doc} = Scan.document(text, [], :receipt)
    assert Review.totals(doc) == %{gross: 747, discount: 50, paid: 697, valid?: true}
    assert doc["receipt"]["date"] == "2026-04-13"

    # Implausible cashier code date and positive Promozione line
    assert is_nil(Dispensa.Imports.ReceiptDate.parse("03.04.05"))
    assert {:error, _} = Scan.document("PROMOZIONE PASTA 2,50\nTOTALE 2,50", [], :receipt)

    # Accented outlets/brand/ingredients search
    foods = %{
      "f1" => %{
        "id" => "f1",
        "name" => "Bevanda d'avena",
        "brand" => "Caffè Bio",
        "store" => "NaturaSì",
        "ingredients" => "Acqua, avena, caffè"
      }
    }

    assert [%{"id" => "f1"}] = Review.search(foods, "NaturaSì caffè", "", [])

    # Valid JPEG with 0xFF 0xFF fill byte before EOI (0xFFD9)
    jpeg =
      Base.decode64!(
        "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgFBgcGBQgHBgcJCAgJDBMMDAsLDBgREg4THBgdHRsYGxofIywlHyEqIRobJjQnKi4vMTIxHiU2OjYwOiwwMTD/wAALCAABAAEBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAACP/EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AP7//2Q=="
      )

    <<head::binary-size(byte_size(jpeg) - 2), 0xFF, 0xD9>> = jpeg
    padded = <<head::binary, 0xFF, 0xFF, 0xD9>>
    assert {:ok, _} = Dispensa.Imports.Jpeg.clean(padded)
  end
end
