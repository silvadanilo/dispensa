defmodule Dispensa.Discovery.RetailCollisionsTest do
  use ExUnit.Case, async: true
  alias Dispensa.Discovery.{PublicProduct, RetailCollisions}

  @code "4006381333931"

  defp item(id, name, category, extra \\ %{}) do
    Map.merge(
      %{
        "dataset" => "market",
        "store" => "Market",
        "external_id" => id,
        "barcode" => @code,
        "source" => "https://market.example/items/#{id}",
        "name" => name,
        "category" => category
      },
      extra
    )
  end

  defp water(id, name, brand) do
    item(id, name, "Bevande / Acqua / Minerali", %{
      "brand" => brand,
      "sales_name" => "Acqua minerale naturale"
    })
  end

  defp tea(id, name) do
    item(id, name, "Bevande / TE' FREDDO", %{
      "ingredients" => "Acqua, infuso di foglie di the nero, limone",
      "sales_name" => "Bevanda di the"
    })
  end

  test "mixed beverages keep individual references, order and source codes without a GTIN" do
    rows = [
      water("1", "Acqua naturale", "Fonte"),
      water("2", "Acqua naturale", "Valle"),
      water("3", "Acqua frizzante", "Fonte"),
      item("4", "Birra rossa", "Birre / Bottiglie"),
      item("5", "Cola zero", "Bibite / Cola", %{"sales_name" => "Bevanda analcolica"}),
      tea("6", "Tè al limone"),
      item("7", "Sciroppo di menta", "Sciroppi", %{
        "barcode" => "0" <> @code,
        "sales_name" => "Sciroppo di menta"
      })
    ]

    result = RetailCollisions.separate(rows)
    assert RetailCollisions.separate(result) == result

    assert result ==
             Enum.map(rows, fn row ->
               Map.merge(row, %{"barcode" => nil, "source_code" => row["barcode"]})
             end)

    ids = Enum.map(result, &PublicProduct.assess_retail(&1).food["id"])
    assert Enum.all?(ids, &String.starts_with?(&1, "public-ref-"))
    assert length(Enum.uniq(ids)) == length(rows)
  end

  test "separating different food counters does not approve animal ingredients" do
    cake = item(1, "Crostata di mele", "Torte fresche", %{"ingredients" => "Farina, uova"})

    for other <- [
          item(2, "Morbido", "Formaggio da banco", %{"ingredients" => "Latte, sale, caglio"}),
          item(3, "Salame", "Salumi", %{"ingredients" => "Carne di suino, sale"})
        ] do
      for row <- RetailCollisions.separate([cake, other]) do
        assert is_nil(row["barcode"])
        assert :animal in PublicProduct.assess_retail(row).reasons
      end
    end
  end

  test "variants, conflicting panels or insufficient evidence keep the whole group together" do
    still = water(1, "Acqua naturale", "Fonte")
    sparkling = water(2, "Acqua frizzante", "Fonte")
    tea = tea(3, "Tè al limone")
    conflict = Map.put(tea(4, "Tè al limone"), "ingredients", "Latte")

    for rows <- [
          [still, sparkling],
          [tea, tea(4, "Tè alla pesca")],
          [tea, still, tea(4, "Tè zero")],
          [tea, still, conflict],
          [tea, still, item(4, "Specialità", "Pasticceria")],
          [tea, still, water(4, "Acqua naturale", "FONTE")]
        ] do
      assert RetailCollisions.separate(rows) == rows
    end
  end

  test "shared stores, missing or reused local references and URL aliases prevent a split" do
    water = water(1, "Acqua naturale", "Fonte")
    tea = tea(2, "Tè alla pesca")

    for override <- [
          %{"dataset" => "other"},
          %{"store" => "Elsewhere"},
          %{"external_id" => ""},
          %{"external_id" => "1"},
          %{"source" => water["source"] <> "?ref=other"},
          %{"source_code" => "different"}
        ] do
      rows = [water, Map.merge(tea, override)]
      assert RetailCollisions.separate(rows) == rows
    end

    rows = [water, tea, Map.put(water, "barcode", nil)]
    assert RetailCollisions.separate(rows) == rows
  end
end
