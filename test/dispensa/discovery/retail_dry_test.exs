defmodule Dispensa.Discovery.RetailDryTest do
  use ExUnit.Case, async: true

  alias Dispensa.Discovery.RetailDry

  defp row(attrs \\ %{}) do
    Map.merge(
      %{
        "name" => "Fagioli cannellini",
        "sales_name" => "FAGIOLI CANNELLINI SECCHI",
        "ingredients" => "",
        "unit" => "g",
        "unit_inferred" => true,
        "kcal" => 325,
        "protein" => 22,
        "carbs" => 46,
        "fat" => 2,
        "salt" => 0
      },
      attrs
    )
  end

  test "dry legumes require matching names and an explicit dry form" do
    assert RetailDry.identify(row()) == {:dry_beans, "fagioli cannellini"}

    assert RetailDry.identify(
             row(%{
               "name" => "Lenticchie rosse decorticate",
               "sales_name" => "LENTICCHIE ROSSE SECCHE DECORTICATE",
               "protein" => 25,
               "carbs" => 49
             })
           ) == {:split_lentils, "lenticchie"}

    assert RetailDry.identify(
             row(%{"name" => "Piselli verdi", "sales_name" => "PISELLI VERDI SPEZZATI SECCHI"})
           ) == {:dry_split_pulses, "piselli"}

    assert RetailDry.identify(row(%{"sales_name" => "FAGIOLI CANNELLINI"})) == nil
    assert RetailDry.identify(row(%{"sales_name" => "FAGIOLI BORLOTTI SECCHI"})) == nil
  end

  test "dry denominated rice and flour use their measured macros" do
    rice =
      row(%{
        "name" => "Riso versatile",
        "sales_name" => "RISO RIBE PARBOILED",
        "kcal" => 349,
        "protein" => 7,
        "carbs" => 78,
        "fat" => 0.8
      })

    assert RetailDry.identify(rice) == {:rice, "riso"}

    flour =
      row(%{
        "name" => "Farina 0 di grano tenero per pizze e focacce",
        "sales_name" => "FARINA DI GRANO TENERO TIPO 0",
        "kcal" => 356,
        "protein" => 12,
        "carbs" => 73,
        "fat" => 1,
        "salt" => 0.3
      })

    assert RetailDry.identify(flour) == {:flour, "farina di frumento"}

    assert RetailDry.identify(%{
             flour
             | "name" => "Farina di mais per polenta bramata gialla",
               "sales_name" => "FARINA DI MAIS PER POLENTA BRAMATA",
               "protein" => 7.5,
               "carbs" => 74
           }) == {:cornmeal, "farina di mais"}
  end

  test "does not infer a role for inconsistent panels, non-plain foods or held records" do
    for changes <- [
          %{"sales_name" => ""},
          %{"name" => "Chips di fagioli cannellini"},
          %{"sales_name" => "FAGIOLI CANNELLINI SECCHI CON SALE"},
          %{"ingredients" => "Fagioli, sale"},
          %{"allergens" => "Contiene latte"},
          %{"kcal" => 90, "protein" => 6, "carbs" => 15, "fat" => 0.3},
          %{"salt" => 1.5},
          %{"storage" => "frozen"},
          %{"weight_basis" => "drained"},
          %{"unit" => "ml"},
          %{"nutrition_basis" => "100ml"},
          %{"sales_name_conflict" => true},
          %{"retail_hold" => true},
          %{"nutrition_checked" => false},
          %{"vegan" => false}
        ] do
      assert RetailDry.identify(row(changes)) == nil
    end
  end
end
