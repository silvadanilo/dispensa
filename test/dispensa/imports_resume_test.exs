defmodule Dispensa.Imports.ResumeTest do
  use ExUnit.Case, async: true

  alias Dispensa.Imports
  alias Dispensa.Imports.{Resume, Review, Scan}

  @text """
  2x ORZO 3,04
  SCONTO -0,14
  SHOPPER BIO 0,07
  1× Orzo 1,52
  ZUCCHINE 2,51
  TOTALE 7,00
  """

  defp recorded(text \\ @text, date \\ "") do
    {:ok, doc} = Scan.document(text, [], :receipt)
    ref = Review.fingerprint(doc)
    rows = Review.rows(doc, %{}, %{}, "")
    {:ok, body} = Imports.record(%{"stock" => %{"a" => 40}}, ref, doc, rows, "Coop", date, false)
    {body, ref, doc}
  end

  defp legacy(body, ref) do
    update_in(body, ["imports", ref], &Map.delete(&1, "receipt_scan"))
  end

  test "legacy receipts keep their reference, raw lines, positions and edited store and date" do
    for {text, date} <- [
          {@text, ""},
          {@text, "2024-01-20"},
          {@text <> "DATA 2024-01-20", "2024-01-20"}
        ] do
      {original, ref, doc} = recorded(text, date)
      b = legacy(original, ref)
      item = Imports.entry(b, ref)
      assert Resume.eligible?(item, ref)
      assert {:ok, reopened} = Resume.open(b, ref)
      assert reopened["receipt"]["store_hint"] == "Coop"
      assert reopened["receipt"]["date"] == item["receipt"]["date"]
      assert reopened["receipt"]["lines"] == doc["receipt"]["lines"]
      assert reopened["receipt"]["food_lines"] == 3
      assert Review.totals(reopened) == Review.totals(doc)
      assert reopened["products"] == doc["products"]
      assert reopened["auto_apply"] == false

      assert [%{key: "p1", packages: 3, paid: 442}, %{key: "p2", packages: nil}] =
               Review.rows(reopened, %{}, %{}, "Coop")

      assert {:error, _} = Imports.record(b, ref, reopened, [], "", "", true)
      assert b["stock"] == %{"a" => 40}
    end
  end

  test "new scans can be recovered after correcting a scanned date" do
    {b, ref, doc} = recorded(@text <> "DATA 2024-01-20", "2024-02-20")
    assert Resume.eligible?(Imports.entry(b, ref))
    assert {:ok, reopened} = Resume.open(b, ref)
    assert reopened["receipt"]["date"] == "2024-02-20"
    assert reopened["products"] == doc["products"]
    refute Resume.eligible?(Imports.entry(legacy(b, ref), ref), ref)
  end

  test "no receipt from another kitchen, invalid total or broken line can be opened" do
    {b, ref, _} = recorded()
    assert {:error, _} = Resume.open(%{}, ref)
    assert {:error, _} = Resume.open(b, "missing")
    assert {:error, _} = Resume.open(b, nil)

    assert {:error, _} =
             Resume.open(put_in(b, ["imports", ref, "receipt", "total_cents"], 600), ref)

    for {field, value} <- [{"raw", nil}, {"position", 0}, {"discount_cents", 999}] do
      invalid = put_in(b, ["imports", ref, "receipt", "lines", Access.at(0), field], value)
      assert {:error, _} = Resume.open(invalid, ref)
    end
  end

  test "JSON sources with the same item keys cannot be resumed as receipt scans" do
    {_, _, scan} = recorded()
    json = put_in(scan, ["sources", "scan"], "local reference")
    doc = put_in(json, ["products", Access.at(0), "expense_only"], true)
    rows = Review.rows(doc, %{}, %{}, "")
    ref = Review.fingerprint(doc)
    {:ok, b} = Imports.record(%{}, ref, doc, rows, "", "", false)
    refute Resume.eligible?(Imports.entry(b, ref), ref)
    assert {:error, _} = Resume.open(b, ref)
    assert {:error, _} = Resume.open(legacy(b, ref), ref)
    refute Resume.scan?(put_in(scan, ["products", Access.at(0), "expense_only"], true))
  end

  test "existing links and movements survive, and expense-only choices block further linking" do
    {b, ref, _} = recorded()

    item =
      Imports.entry(b, ref)
      |> Map.merge(%{
        "links" => %{"p1" => "id"},
        "changes" => %{"id" => %{"after" => 100}},
        "expense_only" => %{"p2" => true}
      })

    b = put_in(b, ["imports", ref], item)
    {:ok, doc} = Resume.open(b, ref)
    food = %{"id" => "id", "name" => "Orzo", "unit" => "g", "pack" => 100}
    foods = %{"id" => food}
    [a, excluded] = rows = Review.rows(doc, foods, %{}, "Coop")
    assert Imports.inventory(b, ref, rows, foods) == []
    assert {:error, _} = Imports.link(b, ref, a, food, "", false)
    assert {:error, _} = Imports.link(b, ref, excluded, food, "", false)
    assert Imports.entry(b, ref) == item
  end
end
