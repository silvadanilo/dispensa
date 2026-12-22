defmodule Dispensa.ImportsTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Imports, Kitchen}
  alias Dispensa.Imports.Review

  @dry %{"id" => "oats", "name" => "Fiocchi", "unit" => "g", "pack" => 125}
  @juice %{"id" => "juice", "name" => "Succo", "unit" => "ml", "pack" => 200}
  @foods %{"oats" => @dry, "juice" => @juice}
  @line %{
    "position" => 1,
    "key" => "p",
    "raw" => "FIOC. AV.",
    "gross_cents" => 320,
    "discount_cents" => 60,
    "paid_cents" => 260,
    "packages" => 2
  }
  @receipt %{
    "store_hint" => "Coop",
    "source" => "a",
    "currency" => "EUR",
    "total_cents" => 260,
    "lines" => [@line]
  }
  @sample %{
    "sources" => %{"a" => "unpersisted-original"},
    "receipt" => @receipt,
    "products" => [
      %{"key" => "p", "name" => "Fiocchi", "unit" => "g", "sources" => ["a"]},
      %{"key" => "q", "name" => "Succo", "unit" => "ml", "sources" => ["a"]}
    ],
    "observations" => [%{"key" => "q", "source" => "a", "visible" => 1, "unit" => "brick"}],
    "format" => "dispensa.review.v1"
  }

  setup do
    body =
      Kitchen.initial({:user, 8})
      |> Map.merge(%{
        "stock" => %{"oats" => 250, "juice" => 55, "other" => 11},
        "ratings" => %{"oats" => 4},
        "weeks" => %{"prior" => %{"locked" => true}}
      })

    {:ok, doc} = Review.parse(Jason.encode!(@sample))
    ref = Review.fingerprint(doc)
    [p, q] = rows = Review.rows(doc, @foods, %{}, "")
    {:ok, linked} = Imports.link(body, ref, p, @dry, "", false)
    {:ok, linked} = Imports.link(linked, ref, q, @juice, "", false)
    inv = Imports.inventory(linked, ref, rows, @foods)
    %{body: body, linked: linked, doc: doc, rows: rows, p: p, q: q, inv: inv, ref: ref}
  end

  defp count(n, unit), do: %{"quantity" => n, "unit" => unit, "mode" => "count"}

  defp staged(inv) do
    {:ok, changes} =
      Imports.changes(inv, %{"oats" => count("375", "g"), "juice" => count("35", "ml")}, false)

    changes
  end

  test "historical receipt records only confirmed details without applying stock or exposing source IDs",
       c do
    {:ok, body} = Imports.record(c.body, c.ref, c.doc, c.rows, "", "", false)
    assert Map.delete(body, "imports") == c.body
    item = Imports.entry(body, c.ref)

    assert item["receipt"] == %{
             "currency" => "EUR",
             "lines" => [@line],
             "total_cents" => 260,
             "date" => nil,
             "store" => nil
           }

    refute Jason.encode!(item) =~ "unpersisted-original"
    assert Imports.inventory(body, c.ref, c.rows, @foods) == []
    assert {:error, _} = Imports.record(body, c.ref, c.doc, c.rows, "Coop", "2032-05-01", true)
    assert {:error, _} = Imports.undo(body, c.ref)
    assert Imports.history(Kitchen.initial({:user, 9})) == %{}
  end

  test "invalid receipts, dates and unknown shops cannot be confirmed even as distinct", c do
    invalid = put_in(c.doc, ["receipt", "total_cents"], 1)

    for {doc, shop, date} <- [
          {invalid, "Coop", nil},
          {Map.delete(c.doc, "receipt"), "Coop", nil},
          {c.doc, "Coop", "2031-02-29"},
          {c.doc, "Unknown", "2032-02-29"}
        ] do
      assert {:error, _} = Imports.record(c.linked, c.ref, doc, c.rows, shop, date, true)
    end
  end

  test "similar totals and overlapping names warn without merging separate purchases", c do
    {:ok, saved} = Imports.record(c.body, c.ref, c.doc, c.rows, "Coop", "2032-02-29", false)
    assert Imports.similar(saved, c.ref, c.doc, c.rows) == []
    assert [_] = Imports.similar(saved, "crop", c.doc, [])

    assert [_] =
             Imports.similar(saved, "angle", %{}, [%{c.p | product: %{"name" => "FIOC-CHI!"}}])

    assert [] == Imports.similar(saved, "other", %{}, [%{c.p | product: %{"name" => "Riso"}}])
    assert {:error, _} = Imports.record(saved, "crop", c.doc, c.rows, "Coop", "2032-03-01", false)
    assert {:ok, next} = Imports.record(saved, "crop", c.doc, c.rows, "Coop", "2032-03-01", true)
    assert map_size(Imports.history(next)) == 2
    assert Imports.entry(next, c.ref) == Imports.entry(saved, c.ref)
    assert Imports.entry(next, "crop")["receipt"]["date"] == "2032-03-01"
  end

  test "aliases are explicit, scoped by retailer, and never silently reassigned", c do
    assert Imports.aliases(c.linked) == %{}
    assert Map.delete(c.linked, "imports") == c.body
    assert {:error, _} = Imports.link(c.body, c.ref, c.p, @dry, "", true)
    assert {:error, _} = Imports.link(c.body, c.ref, c.q, @juice, "Coop", true)
    {:ok, saved} = Imports.record(c.body, c.ref, c.doc, c.rows, "Coop", "", false)
    assert {:error, _} = Imports.link(saved, c.ref, c.p, @dry, "Aldi", true)
    {:ok, linked} = Imports.link(saved, c.ref, c.p, @dry, "Coop", true)
    key = Review.alias_key("Coop", "FIÒC AV")
    assert Imports.aliases(linked) == %{key => "oats"}
    other = Map.put(@dry, "id", "flakes")
    assert {:error, _} = Imports.link(linked, "new", c.p, other, "Coop", true)
    assert {:ok, next} = Imports.link(linked, "new", c.p, other, "Aldi", true)
    assert Imports.aliases(next)[key] == "oats"
    assert Imports.aliases(next)[Review.alias_key("Aldi", @line["raw"])] == "flakes"
    assert Imports.entry(next, c.ref)["receipt"] == Imports.entry(saved, c.ref)["receipt"]
  end

  test "expense-only rows, missing cards, barcode conflicts and unit conflicts cannot be linked",
       c do
    coded = put_in(c.p, [:product, "barcode"], "12345670")

    for {row, food} <- [
          {%{c.p | match: :excluded}, @dry},
          {put_in(c.p, [:product, "expense_only"], true), @dry},
          {c.p, nil},
          {coded, @dry},
          {coded, Map.put(@dry, "barcode", "4006381333931")},
          {c.p, @juice}
        ] do
      assert {:error, _} = Imports.link(c.body, c.ref, row, food, "", false)
    end

    assert {:ok, _} =
             Imports.link(c.body, c.ref, coded, Map.put(@dry, "barcode", "12345670"), "", false)
  end

  test "overlapping angles and receipt descriptions yield one count per linked food", c do
    second = %{c.p | key: "another", packages: 1, visible: 2}
    {:ok, linked} = Imports.link(c.linked, c.ref, second, @dry, "", false)
    rows = [%{c.p | visible: 1}, second]

    assert [%{count: 2, visible: 2, bought: 3, current: 250}] =
             inv = Imports.inventory(linked, c.ref, rows, @foods)

    assert {:ok, %{"oats" => %{"before" => 250, "after" => 250, "delta" => 0}}} =
             Imports.changes(inv, %{"oats" => count("2", "pack")}, false)

    assert [%{count: nil, bought: nil}] =
             Imports.inventory(
               linked,
               c.ref,
               [c.p, %{second | packages: nil, visible: nil}],
               @foods
             )
  end

  test "a purchase increment requires explicit new-purchase mode and a known purchased count",
       c do
    add = Map.put(count("2", "pack"), "mode", "add")
    assert {:error, _} = Imports.changes(c.inv, %{"oats" => add}, false)
    assert {:error, _} = Imports.changes(c.inv, %{"juice" => add}, true)

    assert {:ok, %{"oats" => %{"before" => 250, "after" => 500, "delta" => 250, "unit" => "g"}}} =
             Imports.changes(c.inv, %{"oats" => add}, true)
  end

  test "purchase price basis requires explicit confirmation and retains the original weight", c do
    assert is_nil(Imports.entry(c.linked, c.ref)["price_basis"]["p"])
    {:ok, linked} = Imports.link(c.linked, c.ref, c.p, @dry, "", false, true)
    assert %{"pack" => 125, "unit" => "g"} == Imports.entry(linked, c.ref)["price_basis"]["p"]
    {:ok, revised} = Imports.link(linked, c.ref, c.p, Map.put(@dry, "pack", 250), "", false)
    assert is_nil(Imports.entry(revised, c.ref)["price_basis"]["p"])
  end

  test "unknown or conflicting weights disable pack conversion while allowing manual weighing",
       c do
    for {label, food} <- [
          {%{}, Map.delete(@dry, "pack")},
          {%{"pack" => 130}, @dry},
          {%{"receipt_g" => 100}, @dry},
          {%{"label_review_required" => true}, @dry},
          {%{"net_g" => 225, "drained_g" => 125}, @dry},
          {%{}, Map.put(@dry, "drained_g", 125)}
        ] do
      row = %{c.p | product: Map.merge(c.p.product, label)}
      {:ok, linked} = Imports.link(c.linked, c.ref, row, food, "", false, true)
      assert is_nil(Imports.entry(linked, c.ref)["price_basis"]["p"])
      assert [%{pack: nil}] = inv = Imports.inventory(c.linked, c.ref, [row], %{"oats" => food})
      assert {:error, _} = Imports.changes(inv, %{"oats" => count("1", "pack")}, false)

      assert {:ok, %{"oats" => %{"after" => 42.5}}} =
               Imports.changes(inv, %{"oats" => count("42,5", "g")}, false)
    end
  end

  test "empty or partly invalid submissions cannot stage any change", c do
    assert {:error, _} = Imports.changes(c.inv, [], false)

    assert {:error, _} =
             Imports.changes(
               c.inv,
               %{"oats" => count("", "g"), "other" => count("5", "g")},
               false
             )

    for invalid <- [
          count("-1", "g"),
          count("1", "ml"),
          count("1.5", "pack"),
          count("9000", "pack"),
          Map.put(count("1", "pack"), "opened", "yes"),
          Map.put(count("1", "g"), "mode", "replace"),
          Map.put(count("1", "g"), "opened", "maybe"),
          Map.put(count("1", "g"), "expiry", "2032-02-31"),
          Map.put(count("1", "g"), "lot", ["invalid"]),
          Map.put(count("1", "g"), "shelf", String.duplicate("x", 101))
        ] do
      assert {:error, _} =
               Imports.changes(c.inv, %{"juice" => count("5", "ml"), "oats" => invalid}, true)
    end
  end

  test "staging accepts zero only when explicit, and keeps only permitted lot details", c do
    details = %{"lot" => "L2", "shelf" => "A", "opened" => "yes", "expiry" => "2032-02-29"}
    p = count("0", "ml") |> Map.merge(details) |> Map.put("after", 999)
    assert {:ok, %{"juice" => change}} = Imports.changes(c.inv, %{"juice" => p}, false)

    assert change ==
             Map.merge(details, %{"before" => 55, "after" => 0, "delta" => -55, "unit" => "ml"})

    assert c.linked["stock"] == c.body["stock"]

    assert {:ok, updated} =
             Imports.apply_changes(c.linked, c.ref, c.rows, %{"juice" => change}, false)

    assert updated["stock"] == Map.put(c.body["stock"], "juice", 0)
    assert Imports.entry(updated, c.ref)["changes"]["juice"] == change
  end

  test "all staged quantities must still match linked stock before applying", c do
    changes = staged(c.inv)
    stale = put_in(c.linked, ["stock", "juice"], 99)
    assert {:error, _} = Imports.apply_changes(stale, c.ref, c.rows, changes, true)
    assert {:error, _} = Imports.apply_changes(c.body, c.ref, c.rows, changes, true)
    assert {:error, _} = Imports.apply_changes(c.linked, c.ref, c.rows, %{}, true)
    assert {:ok, saved} = Imports.apply_changes(c.linked, c.ref, c.rows, changes, false)
    assert saved["stock"] == %{"oats" => 375, "juice" => 35, "other" => 11}
    assert Map.drop(saved, ~w(imports stock)) == Map.drop(c.body, ~w(stock))
    assert Imports.inventory(saved, c.ref, c.rows, @foods) == []
    assert {:error, _} = Imports.apply_changes(saved, c.ref, c.rows, changes, true)
    assert {:error, _} = Imports.link(saved, c.ref, c.p, Map.put(@dry, "id", "flakes"), "", false)
  end

  test "a second upload with overlapping items also requires explicit confirmation for stock",
       c do
    {:ok, saved} = Imports.apply_changes(c.linked, c.ref, c.rows, staged(c.inv), false)
    {:ok, duplicate} = Imports.link(saved, "angle", c.p, @dry, "", false)
    inv = Imports.inventory(duplicate, "angle", c.rows, @foods)
    {:ok, changes} = Imports.changes(inv, %{"oats" => count("375", "g")}, false)
    assert {:error, _} = Imports.apply_changes(duplicate, "angle", c.rows, changes, false)
    assert {:ok, next} = Imports.apply_changes(duplicate, "angle", c.rows, changes, true)
    assert next["stock"] == saved["stock"]
  end

  test "undo reverses only the original deltas, preserving later edits, aliases and purchases",
       c do
    {:ok, linked} = Imports.link(c.linked, c.ref, c.p, @dry, "Coop", true)
    {:ok, saved} = Imports.record(linked, c.ref, c.doc, c.rows, "Coop", nil, false)
    {:ok, changed} = Imports.apply_changes(saved, c.ref, c.rows, staged(c.inv), false)
    edits = %{changed | "stock" => %{"oats" => 400, "juice" => 15, "other" => 4}}
    assert {:ok, undone} = Imports.undo(edits, c.ref)
    assert undone["stock"] == %{"oats" => 275, "juice" => 35, "other" => 4}
    assert Imports.entry(undone, c.ref)["receipt"] == Imports.entry(saved, c.ref)["receipt"]
    assert Imports.aliases(undone) == Imports.aliases(saved)
    assert {:error, _} = Imports.undo(undone, c.ref)
    assert Imports.inventory(undone, c.ref, c.rows, @foods) == []
    assert {:error, _} = Imports.apply_changes(undone, c.ref, c.rows, staged(c.inv), true)
    assert {:error, _} = Imports.undo(put_in(changed, ["stock", "oats"], 124), c.ref)
  end

  test "cannot link a second row to an already-loaded food, avoids float drift on undo, and scopes similar()",
       c do
    {:ok, saved} = Imports.apply_changes(c.linked, c.ref, c.rows, staged(c.inv), false)
    second_row = %{c.p | key: "p2"}
    assert {:error, _} = Imports.link(saved, c.ref, second_row, @dry, "", false)

    # Float drift: 0.3 + 0.1 -> undo at remaining 0.1 must succeed cleanly at 0.
    base = put_in(c.linked, ["stock", "oats"], 0.3)
    inv = Imports.inventory(base, c.ref, [c.p], @foods)

    {:ok, add_one} =
      Imports.changes(
        inv,
        %{"oats" => %{"quantity" => "0,1", "unit" => "g", "mode" => "add"}},
        true
      )

    {:ok, added} = Imports.apply_changes(base, c.ref, [c.p], add_one, true)
    assert added["stock"]["oats"] == 0.4
    {:ok, undone} = Imports.undo(put_in(added, ["stock", "oats"], 0.1), c.ref)
    assert undone["stock"]["oats"] == 0

    # A tiny 1-item receipt must not trigger false duplicate alerts on large or distant receipts.
    {:ok, small} = Imports.record(c.body, c.ref, c.doc, [c.p], "Coop", "2026-01-01", false)

    large_rows = [
      c.p | for(i <- 1..15, do: %{c.p | key: "x#{i}", product: %{"name" => "Item#{i}"}})
    ]

    assert [] ==
             Imports.similar(
               small,
               "later",
               %{"receipt" => %{"date" => "2026-01-02", "store" => "Coop"}},
               large_rows
             )

    assert [] ==
             Imports.similar(
               small,
               "distant",
               %{"receipt" => %{"date" => "2026-03-01", "store" => "Coop"}},
               [c.p]
             )

    assert [] ==
             Imports.similar(
               small,
               "other-shop",
               %{"receipt" => %{"date" => "2026-01-02", "store" => "Lidl"}},
               [c.p]
             )

    # set_date and forget_alias
    {:ok, undated} = Imports.record(c.body, c.ref, c.doc, c.rows, "Coop", "", false)
    {:ok, dated} = Imports.set_date(undated, c.ref, "2026-05-10")
    assert Imports.entry(dated, c.ref)["receipt"]["date"] == "2026-05-10"
    assert {:error, _} = Imports.set_date(dated, c.ref, "2026-05-11")
    {:ok, aliased} = Imports.link(dated, c.ref, c.p, @dry, "Coop", true)
    [alias_key] = Map.keys(Imports.aliases(aliased))
    {:ok, forgotten} = Imports.forget_alias(aliased, alias_key)
    assert Imports.aliases(forgotten) == %{}
  end
end
