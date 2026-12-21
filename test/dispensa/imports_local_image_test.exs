defmodule Dispensa.Imports.LocalImageTest do
  use ExUnit.Case, async: true

  alias Dispensa.Imports.LocalImage

  test "OCR punctuation inside an isolated price never drops the entire column" do
    for token <- ["7/12", "7,12V", "7.12", "7’12", "€7;12"] do
      assert LocalImage.price_token(token) == "7,12"
    end

    assert LocalImage.price_token("−0/45") == "-0,45"

    for token <- ["7,1", "712", "7,123", "01/03/2026", "AB7,12", "250g"] do
      refute LocalImage.price_token(token)
    end
  end

  # Synthetic OCR geometry. The label column is skewed relative to the
  # independently scaled price column and includes a noisy discount label.
  @labels [
    %{label: "MUESLI", center: 60},
    %{label: "i SC0NT0 VALORE", center: 96},
    %{label: "SEDANO", center: 132}
  ]
  @prices [
    %{word: "5,31", y: 22, h: 20},
    %{word: "-0,44", y: 54, h: 20},
    %{word: "1,23", y: 86, h: 20}
  ]

  test "gradual vertical drift is valid even when a crop removes the heading" do
    expected = "MUESLI 5,31\nSCONTO -0,44\nSEDANO 1,23\nTOTALE 6,10"
    assert {:ok, ^expected} = LocalImage.align({@labels, true}, @prices, 80, "6,10")

    cropped = [%{label: "DESCR?", center: 10} | @labels]
    assert {:ok, ^expected} = LocalImage.align({cropped, false}, @prices, 80, "6,10")
  end

  test "missing and conflicting printed totals are never replaced with calculated amounts" do
    assert {:mismatch, text} = LocalImage.align({@labels, true}, @prices, 80, nil)
    refute text =~ "TOTALE"

    assert {:mismatch, mismatch} = LocalImage.align({@labels, true}, @prices, 80, "6,19")
    assert mismatch == text <> "\nTOTALE 6,19"
  end

  test "a full-width footer supplies only the date to independently aligned columns" do
    assert {:ok, text} = LocalImage.align({@labels, true}, @prices, 80, "6,10")
    page = "MUESLI 5,31\nTOTALE 5,31\nImporto pagato 5,31\n02-08-2031 10:30"
    clean = Dispensa.Imports.Scan.sanitize(page, :receipt)
    assert LocalImage.dated_columns(text, clean) == text <> "\nDATA 2031-08-02"
    assert LocalImage.dated_columns(text, "") == text
    assert LocalImage.dated_columns(text, clean <> "\nDATA 2031-08-03") == text
  end

  test "a dropped row, a sudden offset or unexplained negative value invalidates the pairing" do
    assert :error = LocalImage.align({@labels, true}, tl(@prices), 80, "6,10")

    shifted = List.update_at(@prices, 2, &%{&1 | y: 121})
    assert :error = LocalImage.align({@labels, true}, shifted, 80, "6,10")

    missing_discount = List.update_at(@labels, 1, &%{&1 | label: "CIOCCOLATO"})
    assert :error = LocalImage.align({missing_discount, true}, @prices, 80, "6,10")
  end
end
