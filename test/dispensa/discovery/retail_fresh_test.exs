defmodule Dispensa.Discovery.RetailFreshTest do
  use ExUnit.Case, async: true

  alias Dispensa.Discovery.RetailFresh

  defp identify(name, attrs \\ %{}) do
    RetailFresh.identify(Map.merge(%{"name" => name, "unit" => "g"}, attrs))
  end

  test "whole produce names, including varieties, formats and loose goods, point to edible cards" do
    base =
      "priv/products/fresco.json"
      |> File.read!()
      |> Jason.decode!()
      |> Map.new(&{&1["id"], &1})

    for {name, id} <- [
          {"Esselunga Natura Matura avocado Hass confezionato", "fr-avocado"},
          {"Arance Navelina confezionate in cassetta", "fr-arance"},
          {"Pere William’s verdi", "fr-pere"},
          {"Zucca Delica, 900 Gr., Cat. I", "fr-zucca"},
          {"Zucca Moscata di Provenza", "fr-zucca"},
          {"Rosette di cavolfiore bianco, 400 Gr., Cat. I", "fr-cavolfiore"},
          {"Cavolo cappuccio", "fr-cavolo-cappuccio"},
          {"Cavolo cappuccio rosso", "fr-cavolo-rosso"},
          {"Sedano rapa", "fr-sedano-rapa"},
          {"Sedano bianco", "fr-sedano"},
          {"Patate americane dolci", "fr-patate-dolci"},
          {"Mirtilli confezionati 125 g", "fr-mirtilli"},
          {"Melanzane tonde viola", "fr-melanzane"},
          {"Cipolle rosse bio, 500 Gr.", "fr-cipolle"},
          {"Cavolini di Bruxelles confezionati 350 g", "fr-cavolini"},
          {"Funghi champignon affettati", "fr-funghi"},
          {"Ravanelli con foglia", "fr-ravanelli"}
        ] do
      assert identify(name) == id, name
      assert %{"unit" => "g", "estimated" => true, "roles" => [_ | _]} = Map.fetch!(base, id)
    end
  end

  test "the original department and the stored category give the same result" do
    for key <- ["category", "retail_category"] do
      assert identify("Pere Abate", %{
               key => "Frutta e verdura / FRUTTA / MELE E PERE / PERE",
               "ingredients" => "CALIBRO: 80/85 CATEGORIA: I PROVENIENZA: ITALIA"
             }) == "fr-pere"

      refute identify("Albicocche", %{key => "Frutta e verdura / FRUTTA DISIDRATATA"})
      refute identify("Castagne", %{key => "Frutta e verdura / VERDURA / PRECOTTI"})
      refute identify("Asparagi", %{key => "Pasta fresca / Paste ripiene"})
      refute identify("Mango", %{key => "Gelati"})
      refute identify("Zucca", %{key => "Frutta e verdura / VERDURA / MELANZANE"})
    end
  end

  test "brand, origin and trace declarations do not mask the actual ingredient" do
    assert identify("Consumo Immediato, F.lli Orsero, Zucca Delica, 1.7 Kg., Cat. I", %{
             "brand" => "Fratelli Orsero",
             "ingredients" => "Zucca. Può contenere tracce di latte"
           }) == "fr-zucca"

    assert identify("Mango via aerea", %{
             "sales_name" => "Mango",
             "ingredients" => "Mango; Origine: Perù; Categoria: 1; Calibro: 11."
           }) == "fr-mango"

    refute identify("Avocado verde", %{"ingredients" => "Mango Kent"})
    refute identify("Mirtilli", %{"sales_name" => "Bis bosco"})
    refute identify("Kiwi", %{"sales_name" => "Preparazione fermentata alla frutta"})
    refute identify("Cipolle", %{"ingredients" => "Cipolle, sale"})
    refute identify("Cavolfiore", %{"ingredients" => "Calibro: 8. Cavolfiore, patate"})
    refute identify("Fagiolini", %{"ingredients" => "Fagiolini, acqua, sale"})
    refute identify("Zucca", %{"ingredients" => "Zucca 80%"})
  end

  test "do not borrow data across species, yields or preparations" do
    for name <- [
          "Clementine",
          "Mandarino cinese",
          "Fiori di zucca",
          "Semi di zucca tostati",
          "Funghi porcini",
          "Bietola pak choi",
          "Cipollotti",
          "Radicchio bianco Milano",
          "Insalata di rucola e pere",
          "Lamponi",
          "Carote",
          "Patate",
          "Mele Golden",
          "Pasta fresca di spinaci",
          "Mango disidratato",
          "Ananas al naturale",
          "Castagne del prete",
          "Carciofo grigliato",
          "Zucchine e melanzane"
        ] do
      refute identify(name), name
    end

    for attrs <- [
          %{"storage" => "frozen"},
          %{"unit" => "ml"},
          %{"weight_basis" => "drained"},
          %{"ingredients_checked" => false},
          %{"personal" => true},
          %{"ingredients_n" => 2}
        ] do
      refute identify("Zucca", attrs)
    end
  end
end
