defmodule Dispensa.FinderTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Finder, Kitchen}

  test "a separate sales denomination is searchable together with the displayed name" do
    item = %{"id" => "new", "name" => "La Nuvola", "sales_name" => "Farina integrale di riso"}
    foods = %{"new" => item}

    assert [^item] =
             Finder.search(foods, "nuvola integrale riso", prepared: Finder.prepare(foods))
  end

  test "a singular finds the plural, and a plural the singular" do
    assert Finder.has?("cotolette vegetali", "cotoletta")
    assert Finder.has?("funghi trifolati", "fungo")
    assert Finder.has?("uova", "uovo")
    assert Finder.has?("zucchina", "zucchine")
    refute Finder.has?("pancake e panna", "pane")
    refute Finder.has?("cotolette", "cotolettina")
    refute Finder.has?("uve", "uva")
  end

  test "the pantry and the catalogue search find a cutlet written in the singular" do
    foods = Kitchen.catalog("catalog")
    found = Finder.search(foods, "cotoletta", limit: 40)

    assert "cotolette-vemondo" in Enum.map(found, & &1["id"])
    assert Finder.fits?(foods["cotolette-vemondo"], "cotoletta vemondo")
  end

  test "the name on the pack, short label and commercial name find the same product" do
    food = Kitchen.catalog("catalog")["alpro-cacao"]

    for query <- [
          "alpro plant protein chocolate",
          "bevanda di soia al cacao",
          "ALPRO, CIOCCOLATO"
        ] do
      assert Finder.fits?(food, query)
    end
  end

  test "a meal accepts full references and still matches numbers in the product name" do
    item = %{"id" => "off-11994211", "archive" => true, "name" => "Fiocchi 500 g"}
    foods = %{item["id"] => item}
    assert Finder.search(foods, "11994") == [item]
    assert Finder.search(foods, "11994", exact_codes: true) == []
    assert Finder.search(foods, "11994211", exact_codes: true) == [item]
    assert Finder.search(foods, "500 fiocchi", exact_codes: true) == [item]
  end

  test "store-only updates use the public search text and return the current product" do
    id = "alpro-cacao"
    food = Kitchen.catalog("catalog")[id] |> Map.put("store", "Test")
    foods = %{id => food}
    prepared = Finder.prepare(foods)
    assert prepared.extra == %{}
    assert Finder.search(foods, "alpro cacao", prepared: prepared) == [food]
    assert Finder.search(foods, "alpro cacao") == [food]

    changed = put_in(foods, [id, "search_name"], "Zucchero sintetico")
    assert Map.has_key?(Finder.prepare(changed).extra, id)
    assert Finder.search(changed, "sintetico") == [changed[id]]
  end

  test "indexed results include private overrides only in their kitchen and keep exact totals" do
    base = Kitchen.catalog("catalog")
    private = %{"id" => "mine", "name" => "Cotolette speciali", "barcode" => "00990077"}

    foods =
      base |> Map.put("mine", private) |> put_in(["alpro-cacao", "name"], "Cotoletta speciale")

    prepared = Finder.prepare(foods)

    for query <- ["cotoletta", "speciale cotoletta", "00990077", "zzzzzzzz"] do
      words = Finder.words(query)

      total =
        Enum.count(foods, fn {_, food} ->
          is_nil(food["duplicate_of"]) and Finder.fits?(food, words)
        end)

      {rows, count} = Finder.page(foods, query, prepared: prepared, limit: 3)
      assert count == total
      assert length(rows) == min(total, 3)
      assert rows == Enum.take(Finder.search(foods, query, limit: map_size(foods)), 3)
    end

    assert Finder.page(foods, "00990", prepared: prepared, exact_codes: true) == {[], 0}
    assert Finder.page(base, "00990077", prepared: prepared) == {[], 0}
  end
end
