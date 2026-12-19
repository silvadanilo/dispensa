defmodule Dispensa.Imports.ReviewTest do
  use ExUnit.Case, async: true
  alias Dispensa.Imports.Review

  @product %{"key" => "x", "name" => "Fragole", "brand" => "Colle", "sources" => ["a"]}
  @line %{
    "position" => 1,
    "key" => "x",
    "raw" => "FRAG. COLLE",
    "gross_cents" => 300,
    "discount_cents" => 50,
    "paid_cents" => 250,
    "packages" => 2
  }
  @receipt %{
    "source" => "a",
    "currency" => "EUR",
    "total_cents" => 250,
    "lines" => [@line],
    "store_hint" => "Centro"
  }
  @obs %{"key" => "x", "source" => "a", "visible" => 2, "unit" => "vaschetta"}
  @sample %{
    "format" => "dispensa.review.v1",
    "sources" => %{"a" => "Foto A", "b" => "Foto B"},
    "products" => [@product],
    "receipt" => @receipt,
    "observations" => [@obs]
  }
  @food %{
    "name" => "Fragole",
    "brand" => "Colle",
    "unit" => "g",
    "pack" => 400,
    "barcode" => "12345670"
  }

  defp parse(doc), do: doc |> Jason.encode!() |> Review.parse()

  defp match_product(fields, foods, aliases \\ %{}, store \\ nil) do
    {:ok, doc} = parse(%{@sample | "products" => [Map.merge(@product, fields)]})
    [row] = Review.rows(doc, foods, aliases, store)
    row
  end

  test "rejects oversized, malformed, ambiguous or executable-looking document structures" do
    for v <- [
          nil,
          "[]",
          "",
          "<<",
          String.duplicate(" ", 524_289),
          String.duplicate("[", 30) <> String.duplicate("]", 30),
          ~s({"format":"a","format":"b"})
        ] do
      assert {:error, _} = Review.parse(v)
    end

    for attrs <- [
          %{"format" => "v2"},
          %{"scope" => "public"},
          %{"auto_apply" => true},
          %{"command" => "some string"},
          %{"sources" => %{"a" => ["other"]}},
          %{"products" => []},
          %{"products" => [@product, @product]},
          %{"products" => List.duplicate(@product, 201)},
          %{"observations" => "a"},
          %{"receipt" => []},
          %{"recipe_test" => %{"actual_stock_change" => true}}
        ] do
      assert {:error, _} = parse(Map.merge(@sample, attrs))
    end

    # Source values are opaque, including URLs. They are never fetched.
    assert {:ok, _} = parse(put_in(@sample, ["sources", "a"], "https://example.invalid/anything"))
  end

  test "invalid references, measurements and amounts reject the entire document" do
    for attrs <- [
          %{"key" => "../x"},
          %{"sources" => ["z"]},
          %{"name" => "n\0ul"},
          %{"brand" => []},
          %{"barcode" => "12345671"},
          %{"pack" => 200},
          %{"unit" => "lb"},
          %{"requires_cooking" => "no"},
          %{"unit" => "g", "pack" => 0},
          %{"net_g" => 80, "drained_g" => 100},
          %{"per_100_g" => %{"protein" => 105}},
          %{"per_100_g" => %{"kcal" => "75"}}
        ] do
      assert {:error, _} = parse(%{@sample | "products" => [Map.merge(@product, attrs)]})
    end

    for attrs <- [%{"key" => "z"}, %{"source" => "z"}, %{"unit" => "kg"}, %{"visible" => -1}] do
      assert {:error, _} = parse(%{@sample | "observations" => [Map.merge(@obs, attrs)]})
    end

    for attrs <- [
          %{"position" => 0},
          %{"key" => "z"},
          %{"packages" => 0},
          %{"paid_cents" => 249},
          %{"gross_cents" => 300.0},
          %{"discount_cents" => -1},
          %{"paid_cents" => nil}
        ] do
      assert {:error, _} = parse(put_in(@sample, ["receipt", "lines"], [Map.merge(@line, attrs)]))
    end

    for attrs <- [
          %{"currency" => "USD"},
          %{"date" => "2026-02-31"},
          %{"total_cents" => "100"},
          %{"source" => "z"},
          %{"lines" => [@line, @line]},
          %{"food_lines" => 2}
        ] do
      assert {:error, _} = parse(%{@sample | "receipt" => Map.merge(@receipt, attrs)})
    end
  end

  test "reformatting JSON leaves the SHA-256 document identity unchanged" do
    {:ok, doc} = parse(@sample)
    {:ok, again} = @sample |> Jason.encode!(pretty: true) |> Review.parse()
    ref = Review.fingerprint(doc)
    assert ref =~ ~r/\A[0-9a-f]{64}\z/
    assert ref == Review.fingerprint(again)
    refute ref == Review.fingerprint(put_in(doc, ["receipt", "date"], "2026-01-02"))
  end

  test "discounts apply once, receipt lines keep their identities, overlapping views are not additive" do
    second = %{@line | "position" => 2, "discount_cents" => 25, "paid_cents" => 275}

    bag = %{
      @line
      | "position" => 3,
        "key" => nil,
        "raw" => "BAG",
        "gross_cents" => 7,
        "discount_cents" => 0,
        "paid_cents" => 7,
        "packages" => nil
    }

    doc =
      @sample
      |> put_in(["receipt", "lines"], [@line, second, bag])
      |> put_in(["receipt", "total_cents"], 532)
      |> Map.put("observations", [@obs, %{@obs | "source" => "b", "visible" => 4}])

    {:ok, doc} = parse(doc)
    assert %{paid: 532, gross: 607, discount: 75, valid?: true} = Review.totals(doc)

    assert [%{packages: 4, visible: 4, paid: 525, lines: [@line, ^second]}] =
             Review.rows(doc, %{}, %{}, nil)
  end

  test "total mismatch is visible but unresolved, unknown quantities remain unknown" do
    for total <- [251, nil] do
      doc =
        @sample
        |> put_in(["receipt", "total_cents"], total)
        |> put_in(["receipt", "lines"], [%{@line | "packages" => nil}])
        |> Map.delete("observations")

      {:ok, doc} = parse(doc)
      assert %{paid: 250, valid?: false} = Review.totals(doc)
      assert [%{visible: nil, packages: nil}] = Review.rows(doc, %{}, %{}, nil)
    end

    {:ok, doc} = parse(Map.delete(@sample, "receipt"))
    assert [%{visible: 2, packages: nil, paid: nil}] = Review.rows(doc, %{}, %{}, nil)
  end

  test "receipt aliases apply only within the confirmed retailer, after an unambiguous barcode" do
    aliases = %{Review.alias_key(" Centro ", "fràg colle") => "old"}
    assert aliases[Review.alias_key("Centro", "2x FRAG. COLLE")] == "old"
    foods = %{"old" => Map.delete(@food, "barcode"), "new" => @food}
    assert %{match: :alias, candidates: ["old"]} = match_product(%{}, foods, aliases, "Centro")

    for store <- ["Nord", nil, ""] do
      assert %{match: :uncertain} = match_product(%{}, foods, aliases, store)
    end

    code = %{"barcode" => "12345670"}
    assert %{match: :barcode, candidates: ["new"]} = match_product(code, foods, aliases, "Centro")
    assert %{match: :uncertain} = match_product(code, %{"a" => @food, "b" => @food})
    assert %{match: :uncertain} = match_product(Map.put(code, "brand", "Other"), foods)

    assert %{match: :excluded, candidates: [], paid: 250} =
             match_product(Map.put(code, "expense_only", true), foods, aliases, "Centro")
  end

  test "hinted brand, package or variant mismatches never become likely matches" do
    hints = %{"catalog_id_hint" => "f", "candidates" => ["f"]}

    for other <- [
          %{"name" => "Pesche"},
          %{"brand" => "Valle"},
          %{"unit" => "ml"},
          %{"pack" => 420},
          %{"name" => "Fragole in sciroppo"},
          %{"name" => "Confettura di fragole"}
        ] do
      fields = Map.merge(hints, %{"unit" => "g", "pack" => 400})
      assert match_product(fields, %{"f" => Map.merge(@food, other)}).match in [:uncertain, :none]
    end

    assert match_product(hints, %{"f" => @food}).match == :likely
    other = %{@food | "name" => "Piselli al vapore"}
    assert match_product(%{"name" => "Asparagi al vapore"}, %{"f" => other}).candidates == []
  end

  test "field comparison distinguishes conflicts, unknowns, measured zeroes and weight bases" do
    product = %{
      "per_100_g" => %{"sugars" => 0, "kcal" => 25},
      "net_g" => 410,
      "drained_g" => 210,
      "requires_cooking" => true
    }

    food = Map.merge(@food, %{"kcal" => 27, "saturated" => 0})
    row = match_product(product, %{"f" => food})
    assert Enum.any?(row.warnings, &String.contains?(&1, "cuocere"))
    assert Enum.any?(row.warnings, &String.contains?(&1, "sgocciolato"))
    by_label = Map.new(Review.comparison(row.product, food), &{&1.field, &1})
    assert %{status: :conflict, incoming: 25, catalog: 27} = by_label["Energia (kcal)"]
    assert %{status: :incoming, incoming: 0, catalog: nil} = by_label["Zuccheri"]
    assert %{status: :catalog, incoming: nil, catalog: 0} = by_label["Saturi"]
    assert %{status: :missing} = by_label["Proteine"]
    assert by_label["Netto (g)"].incoming == 410
    assert by_label["Sgocciolato (g)"].incoming == 210
  end

  test "an additional shelf does not authorize another purchase and a suggested code is not an observed one" do
    later =
      Map.merge(@product, %{
        "key" => "y",
        "barcode_candidate" => "12345670",
        "sources" => ["c"],
        "nutrition_basis" => "Prodotto secco",
        "external_sources" => ["https://example.invalid/label"]
      })

    {:ok, first} = parse(@sample)

    {:ok, second} =
      parse(%{
        @sample
        | "products" => [@product, later],
          "sources" => Map.put(@sample["sources"], "c", "Another shelf")
      })

    assert Review.fingerprint(first) == Review.fingerprint(second)

    assert %{match: :uncertain, candidates: ["one"]} =
             List.last(Review.rows(second, %{"one" => @food}, %{}, nil))

    for fields <- [
          %{"barcode_candidate" => "12345671"},
          %{"external_sources" => [%{}]},
          %{"nutrition_basis" => 123}
        ] do
      assert {:error, _} = parse(%{second | "products" => [@product, Map.merge(later, fields)]})
    end
  end
end
