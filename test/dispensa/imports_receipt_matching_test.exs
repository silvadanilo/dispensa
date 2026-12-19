defmodule Dispensa.Imports.ReceiptMatchingTest do
  use ExUnit.Case, async: true
  alias Dispensa.Imports.{Review, Scan}

  @jam %{"name" => "Composta di albicocca", "brand" => "Solaria", "unit" => "g", "pack" => 180}
  @foods %{
    "jam" => @jam,
    "lemon" => %{@jam | "name" => "Composta di limone"},
    "small" => %{@jam | "pack" => 90, "brand" => "Fattoria"},
    "other" => %{@jam | "brand" => "Fattoria"},
    "nectar" => %{@jam | "name" => "Nettare di albicocca", "unit" => "ml"},
    "cake" => %{@jam | "name" => "Torta con composta di albicocca"}
  }

  defp review(raw, foods \\ @foods, aliases \\ %{}, store \\ nil) do
    {:ok, doc} = Scan.document(raw <> " 3,00\nTOTALE 3,00", [], :receipt)
    [row] = Review.rows(doc, foods, aliases, store)
    assert hd(row.lines)["raw"] == raw
    refute row.product["pack"]
    refute row.product["brand"]
    row
  end

  test "a shortened brand can lead or follow the description, even with OCR glyph substitutions" do
    for raw <- [
          "COMP0STA ALBICOCCA SOLAR",
          "SOLARIA COMPOSTA ALBI",
          "COMPOSTA ALBICOCCA 50,LAR",
          "SOLARIA COMP0SIA ALBICOCCA",
          "COMPOSTA ALBICOCCA 50L4RI"
        ] do
      assert %{match: :uncertain, candidates: ["jam"]} = review(raw)
    end
  end

  test "partial variants stay ambiguous and confirmed stores only reorder plausible options" do
    foods = Map.put(@foods, "jam", Map.put(@jam, "store", "Centro"))
    row = review("COMPOSTA ALBICOCCA", foods, %{}, "Centro")
    assert row.match == :uncertain
    assert hd(row.candidates) == "jam"
    assert Enum.sort(row.candidates) == ["jam", "other", "small"]
    assert %{match: :uncertain, candidates: ["lemon"]} = review("SOLARIA COMPOSTA LI")
    assert %{match: :none, candidates: []} = review("SOLARIA COMPOSTA UVA")
    assert %{match: :none, candidates: []} = review("SOLARIA COMPOSTA CO")
  end

  test "a literal brand takes precedence over a similar OCR spelling" do
    foods = Map.put(@foods, "other_brand", %{@jam | "brand" => "Solario"})
    assert %{match: :uncertain, candidates: ["jam"]} = review("SOLARIA COMPOSTA ALBICOCCA", foods)
  end

  test "a printed weight narrows to the right unit and pack without setting a quantity" do
    for raw <- [
          "COMPOSTA ALBICOCCA GR.180 S",
          "COMPOSTA ALBICOCCA 180 G S",
          "COMPOSTA ALBICOCCA GP. 180 S"
        ] do
      assert %{match: :uncertain, candidates: ["jam"], packages: nil} = review(raw)
    end

    assert %{candidates: ["small"]} = review("COMPOSTA ALBICOCCA G90")
    assert %{candidates: ["nectar"]} = review("NETTARE ALBICOCCA 18CL")

    for raw <- [
          "COMPOSTA ALBICOCCA 180ML",
          "COMPOSTA ALBICOCCA G100",
          "COMPOSTA ALBICOCCA G180 B",
          "COMPOSTA ALBICOCCA G180 G90"
        ] do
      assert %{match: :none, candidates: []} = review(raw)
    end
  end

  test "a doubled brand initial after the weight can suggest but never link a product" do
    for raw <- ["COMPOSTA ALBICOCCA GR.180 Ss", "COMPOSTA ALBICOCCA 180G SS"] do
      assert %{match: :uncertain, candidates: ["jam"], packages: nil} = review(raw)
    end

    for raw <- [
          "COMPOSTA ALBICOCCA 180G SF",
          "COMPOSTA ALBICOCCA 90G SS",
          "COMPOSTA ALBICOCCA SS",
          "COMPOSTA ALBICOCCA SS 180G",
          "COMPOSTA ALBICOCCA 180ML SS",
          "COMPOSTA ALBICOCCA 180G BB"
        ] do
      assert %{match: :none, candidates: []} = review(raw)
    end

    literal = Map.put(@foods, "other_brand", %{@jam | "brand" => "SS"})

    assert %{match: :uncertain, candidates: ["other_brand"]} =
             review("COMPOSTA ALBICOCCA 180G SS", literal)
  end

  test "neither a different brand nor a shared ingredient or generic term is enough" do
    for raw <- [
          "SOLARIA",
          "COMPOSTA",
          "ALBICOCCA",
          "COMPOSTA ALBICOCCA BOSCO",
          "REGINA ALBICOCCA"
        ] do
      assert %{match: :none, candidates: []} = review(raw)
    end

    assert %{match: :none, candidates: []} =
             review("SOLARIA COMPOSTA ALBICOCCA", Map.drop(@foods, ["jam"]))
  end

  test "a confirmed alias in the same store still takes precedence, a shelf photo never learns it" do
    raw = "COMPOSTA ALBI"
    aliases = %{Review.alias_key("Centro", raw) => "other"}
    assert %{match: :alias, candidates: ["other"]} = review(raw, @foods, aliases, "Centro")
    assert %{match: :uncertain} = review(raw, @foods, aliases, "Nord")
    {:ok, doc} = Scan.document("COMP0STA ALBICOCCA SOLAR", [], :shelf)
    assert [%{match: :none}] = Review.rows(doc, @foods, aliases, "Centro")
  end
end
