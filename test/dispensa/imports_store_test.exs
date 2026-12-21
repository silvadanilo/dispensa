defmodule Dispensa.Imports.StoreTest do
  use ExUnit.Case, async: true

  alias Dispensa.Imports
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
end
