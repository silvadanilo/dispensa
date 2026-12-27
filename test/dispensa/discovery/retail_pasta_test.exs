defmodule Dispensa.Discovery.RetailPastaTest do
  use ExUnit.Case, async: true

  alias Dispensa.Discovery.RetailPasta

  defp row(name, fields \\ %{}) do
    Map.merge(
      %{
        "name" => name,
        "unit" => "g",
        "category" => "Dispensa / Pasta / Pasta",
        "storage" => "pantry",
        "sales_name" => "Pasta di semola di grano duro",
        "ingredients" => "Semola di GRANO duro."
      },
      fields
    )
  end

  test "numbered shapes and joined sales descriptions identify the same dry pasta" do
    for name <- ["Spaghetti n°5", "Gnocchetti sardi n.35", "Pasta lumache", "Mezze penne rigate"] do
      assert RetailPasta.identify(row(name)) == {:pasta, "pasta di grano duro"}, name
    end

    paccheri =
      row("Mulino, Paccheri lisci di Gragnano IGP 500 g", %{
        "brand" => "Mulino",
        "sales_name" => "Pasta di semola di grano duroPACCHERI",
        "ingredients" =>
          "Semola di grano duro. Può contenere uova. Paese di coltivazione del grano: Italia. Paese di molitura: Italia."
      })

    assert {:pasta, _} = RetailPasta.identify(paccheri)
    refute RetailPasta.identify(%{paccheri | "name" => "Fusilli"})
  end

  test "the precise shelf and shape separate soup pasta and dry lasagne from the other cuts" do
    aisle = "Dispensa / Pasta all'uovo e pastina / Pastina di semola"

    for name <- ["Capellini spezzati n°58", "Ditali rigati", "Risoni", "Stelline"] do
      item = row(name, %{"category" => "", "retail_category" => aisle})
      assert {:small_pasta, "pastina"} = RetailPasta.identify(item)
    end

    assert {:small_pasta, _} = RetailPasta.identify(row("Fregula sarda tostata"))
    assert {:pasta, _} = RetailPasta.identify(row("Capellini"))
    assert {:lasagne, "sfoglia secca"} = RetailPasta.identify(row("Lasagne"))
    refute RetailPasta.identify(row("Lasagne", %{"category" => aisle}))
    refute RetailPasta.identify(row("Lasagne alla bolognese"))
  end

  test "dry pasta needs a semolina panel and independent evidence of its dry form" do
    plain = row("Fusilli", %{"category" => "", "storage" => "unknown"})
    refute RetailPasta.identify(plain)

    assert {:pasta, _} =
             RetailPasta.identify(%{
               plain
               | "sales_name" => "Pasta secca di semola di grano duro"
             })

    assert {:pasta, _} =
             RetailPasta.identify(
               row("Fusilli", %{
                 "sales_name" => "Pasta di semola di grano duro biologica",
                 "ingredients" => "Semola di grano duro*. *Biologico."
               })
             )

    for override <- [
          %{"ingredients" => ""},
          %{"ingredients" => "Semola integrale di grano duro"},
          %{"ingredients" => "Semola di grano duro, proteine di pisello"},
          %{"ingredients" => "Semola di grano duro. Può contenere soia. Uova 20%"},
          %{"ingredients" => "Semola di grano duro, olio, sale"},
          %{"ingredients" => "Farina di mais, farina di riso"},
          %{"storage" => "fridge"},
          %{"storage" => "frozen"},
          %{"unit" => "ml"},
          %{"weight_basis" => "cooked"},
          %{"sales_name_conflict" => true},
          %{"sales_name" => "Pasta di semola di grano duro arricchita"},
          %{"sales_name" => "Pasta fresca di semola di grano duro"},
          %{"category" => "Gastronomia / Pasta fresca / Pasta di semola"},
          %{"category" => "Pasta all'uovo"},
          %{"retail_category" => "Piatti pronti / Pasta"}
        ] do
      refute RetailPasta.identify(row("Fusilli", override)), inspect(override)
    end

    for name <- ["Gnocchi di patate", "Fusilli al pesto", "Spaghetti integrali", "Cous cous"] do
      refute RetailPasta.identify(row(name)), name
    end
  end
end
