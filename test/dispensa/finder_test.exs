defmodule Dispensa.FinderTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Finder, Kitchen}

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
end
