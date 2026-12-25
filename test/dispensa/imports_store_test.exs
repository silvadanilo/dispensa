defmodule Dispensa.Imports.StoreTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Discovery, Imports, Stores}
  alias Dispensa.Imports.{Resume, Review, Scan}

  @text """
  ORZO SOLE 2,40
  PERE 1,70
  TOTALE 4,10
  """

  setup do
    {:ok, doc} = Scan.document(@text, [], :receipt)
    ref = Review.fingerprint(doc)
    rows = Review.rows(doc, %{}, %{}, "")
    body = %{"stock" => %{}, "receipt_aliases" => %{"coop:orzo sole" => "altro"}}
    {:ok, saved} = Imports.record(body, ref, doc, rows, "", "2030-05-02", false)
    %{body: saved, ref: ref, rows: rows}
  end

  test "setting a missing retailer keeps the same receipt, links and stock", %{
    body: body,
    ref: ref,
    rows: [first, second] = rows
  } do
    food = %{"id" => "orzo", "unit" => "g", "pack" => 300}
    {:ok, linked} = Imports.link(body, ref, first, food, "", false, :one_per_line)
    {:ok, flagged} = Imports.set_others(linked, ref, %{second.key => true})
    change = %{"orzo" => %{"before" => 0, "after" => 300, "delta" => 300, "unit" => "g"}}
    {:ok, loaded} = Imports.apply_changes(flagged, ref, rows, change, false)

    assert {:ok, updated} = Imports.set_store(loaded, ref, "Lidl")
    assert updated == put_in(loaded, ["imports", ref, "receipt", "store"], "Lidl")
    assert {:ok, ^updated} = Imports.set_store(updated, ref, "Lidl")
    assert {:error, _} = Imports.set_store(updated, ref, "Coop")
    assert {:ok, doc} = Resume.open(updated, ref)
    assert %{"store_hint" => "Lidl", "store_verified" => true} = doc["receipt"]
    assert {:error, _} = Imports.record(updated, ref, doc, rows, "Lidl", "", true)
  end

  test "legacy receipts with an empty or absent retailer can still be reopened", %{
    body: body,
    ref: ref
  } do
    legacy = update_in(body, ["imports", ref], &Map.delete(&1, "receipt_scan"))

    for retailer <- [%{}, %{"store" => ""}] do
      original =
        update_in(legacy, ["imports", ref, "receipt"], fn receipt ->
          receipt |> Map.delete("store") |> Map.merge(retailer)
        end)

      assert {:ok, updated} = Imports.set_store(original, ref, "Lidl")
      assert {:ok, doc} = Resume.open(updated, ref)
      assert doc["receipt"]["store_hint"] == "Lidl"
    end
  end

  test "unknown receipts and non-retailers cannot be assigned", %{body: body, ref: ref} do
    assert {:error, _} = Imports.set_store(%{}, ref, "Lidl")
    assert {:error, _} = Imports.set_store(body, "missing", "Lidl")

    assert {:error, _} =
             Imports.set_store(%{"imports" => %{ref => %{"links" => %{}}}}, ref, "Lidl")

    for store <- [nil, "", "Base", "Altro", "Unknown", ["Lidl"]] do
      assert {:error, _} = Imports.set_store(body, ref, store)
    end
  end

  test "only confirmed receipt lines teach this kitchen, including when a store is added later",
       %{body: body, ref: ref, rows: [first, second]} do
    a = %{"id" => "a", "name" => "Orzo", "store" => "Altro"}
    b = %{"id" => "b", "name" => "Pere", "store" => "Lidl"}
    foods = %{"a" => a, "b" => b}
    {:ok, linked} = Imports.link(body, ref, first, a, "", false)
    assert Discovery.for_kitchen(foods, linked) == foods
    {:ok, saved} = Imports.set_store(linked, ref, "Coop")
    view = Discovery.for_kitchen(foods, saved)
    assert Stores.outlets(view["a"]) == ["Coop"]
    assert view["a"]["receipt_stores"] == ["Coop"]
    assert view["b"] == b
    assert Discovery.for_kitchen(foods, saved) == view
    assert Discovery.for_kitchen(foods, body) == foods
    assert Imports.aliases(saved) == Imports.aliases(body)
    assert saved["stock"] == %{}

    {:ok, changed} = Imports.link(saved, ref, first, b, "Coop", false)
    {:ok, both} = Imports.link(changed, ref, second, b, "Coop", false)
    next = Discovery.for_kitchen(foods, both)
    assert next["a"] == a
    assert next["b"]["receipt_stores"] == ["Coop"]
    assert Stores.shop(next["b"], ["Coop"]) == "Coop"
    refute Stores.stock_only?(next["b"], %{"preferred" => ["Coop"], "strict" => true})
    assert Stores.stock_only?(b, %{"preferred" => ["Coop"], "strict" => true})
    {:ok, others} = Imports.set_others(both, ref, %{first.key => true})
    {:ok, expense} = Dispensa.Imports.Batch.expense(others, ref, second, true)
    assert Discovery.for_kitchen(foods, expense) == foods
  end

  test "receipt references resolve only on exact identity and shelf-only rows are ignored", %{
    body: body,
    ref: ref,
    rows: [first | _]
  } do
    product = %{"id" => "product", "store" => "Altro", "barcode" => "4006381333931"}
    raw = %{product | "id" => "raw-4006381333931"}
    {:ok, saved} = Imports.set_store(body, ref, "Coop")
    {:ok, linked} = Imports.link(saved, ref, first, raw, "Coop", false)
    foods = %{"product" => product}
    assert Discovery.for_kitchen(foods, linked)["product"]["store"] == "Coop"

    assert Discovery.for_kitchen(foods, put_in(linked, ["imports", ref, "receipt", "lines"], [])) ==
             foods

    assert Discovery.for_kitchen(
             foods,
             put_in(linked, ["imports", ref, "receipt", "store"], "Unknown")
           ) == foods

    assert Discovery.for_kitchen(
             foods,
             put_in(linked, ["imports", ref, "links", first.key], "raw-1234")
           ) == foods
  end
end
