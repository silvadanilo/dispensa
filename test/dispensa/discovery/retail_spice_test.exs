defmodule Dispensa.Discovery.RetailSpiceTest do
  use ExUnit.Case, async: true

  alias Dispensa.Discovery.{ArchiveChoices, RetailSpice, RetailTitles}

  defp row(name, fields \\ %{}), do: Map.merge(%{"name" => name, "unit" => "g"}, fields)

  test "a precise commercial description can identify a dry herb without ingredients" do
    for key <- ~w(category retail_category) do
      herb =
        row("ROSMARINO FOGLIE VASETTO", %{
          "sales_name" => "Rosmarino foglie essiccato",
          key => "Dispensa / Spezie e insaporitori / Spezie"
        })

      assert RetailSpice.identify(herb) == {"usda:171333", :spice, "rosmarino secco"}
      refute RetailSpice.identify(Map.put(herb, key, "Verdura / Aromi"))
      refute RetailSpice.identify(Map.put(herb, "storage", "frozen"))
      refute RetailSpice.identify(Map.put(herb, "unit", "ml"))
      refute RetailSpice.identify(Map.put(herb, "sales_name_conflict", true))
    end
  end

  test "a recognized spice does not stand for a mix, an extract, or a different plant" do
    product = row("Curcuma macinata", %{"sales_name" => "Curcuma essiccata e macinata"})
    assert {"usda:172231", :spice, _} = RetailSpice.identify(product)

    for key <- ~w(ingredients sales_name),
        conflict <- [
          "Zenzero in polvere",
          "Curcuma 90%, pepe nero",
          "Curcuma e miele",
          "Estratto di curcuma"
        ] do
      refute RetailSpice.identify(Map.put(product, key, conflict))
    end

    refute RetailSpice.identify(Map.put(product, "allergens", "Contiene: Latte"))
    refute RetailSpice.identify(Map.put(product, "ingredients_checked", false))
    refute RetailSpice.identify(Map.put(product, "weight_basis", "drained"))
  end

  test "the saffron recipe requires powder and does not use threads or implausible packs" do
    spice =
      row("Leprotto Zafferano 4 x 0,16 g", %{
        "sales_name" => "Zafferano in polvere",
        "brand" => "Leprotto"
      })

    assert {"usda:170934", :saffron, "zafferano in polvere"} = RetailSpice.identify(spice)
    refute RetailSpice.identify(Map.put(spice, "pack", 300))
    refute RetailSpice.identify(Map.put(spice, "ingredients", "Zafferano in pistilli"))
    refute RetailSpice.identify(row("Zafferano in stimmi"))
    refute RetailSpice.identify(row("Zafferano"))
    refute RetailSpice.identify(row("Preparato per risotto allo zafferano"))
  end

  test "normalization of serving suggestions and trace warnings preserves the actual form" do
    item =
      row("Linea Oro, Salvia in foglie, Confezione da 15g, Ideale per carni", %{
        "ingredients" => "Foglie di salvia essiccate. Può contenere latte."
      })

    assert {"usda:170935", :spice, _} = item |> RetailTitles.normalize() |> RetailSpice.identify()
  end

  test "all mappings use existing dry references and suitable savoury forms" do
    for {name, id} <- [
          {"Alloro secco", "170917"},
          {"Semi di carvi", "170918"},
          {"Cumino macinato", "170923"},
          {"Zenzero in polvere", "170926"},
          {"Maggiorana essiccata", "170928"},
          {"Pepe nero macinato", "170931"},
          {"Peperoncino in polvere", "170932"},
          {"Salvia secca", "170935"},
          {"Timo essiccato", "170938"},
          {"Origano essiccato", "171328"},
          {"Paprika dolce", "171329"},
          {"Rosmarino secco", "171333"},
          {"Curcuma macinata", "172231"}
        ] do
      expected = "usda:" <> id
      assert {^expected, :spice, _} = RetailSpice.identify(row(name))
      assert ArchiveChoices.references()[expected]["values"]["kcal"] > 0
    end

    for name <- [
          "Peperoncino extra piccante macinato",
          "Pepe nero in grani",
          "Rosmarino fresco",
          "Curcuma latte",
          "Pepe verde e zenzero",
          "Paprika forte",
          "Tisana salvia",
          "Curry",
          "Zenzero candito",
          "Zenzero fresco",
          "Anice stellato",
          "Timo in vaso",
          "Patate al rosmarino",
          "Peperoncino di Cayenna",
          "Cumino nero"
        ] do
      refute RetailSpice.identify(row(name)), name
    end
  end
end
