defmodule Dispensa.Discovery.RetailFrozenTest do
  use ExUnit.Case, async: true

  alias Dispensa.Discovery.RetailFrozen

  @plain %{
    "unit" => "g",
    "kcal" => 31,
    "protein" => 2.5,
    "carbs" => 3.5,
    "fat" => 0.4,
    "ingredients" => "",
    "barcode" => nil
  }

  defp identify(name, attrs \\ %{}) do
    @plain |> Map.put("name", name) |> Map.merge(attrs) |> RetailFrozen.identify()
  end

  test "single vegetables with a matching sale description require full cooking" do
    for {name, sale, label} <- [
          {"Bio Fagiolini novelli 1,5 kg", "Fagiolini biologici surgelati", "fagiolini"},
          {"Spinaci a cubetti 500 g", "Spinaci in foglia surgelati", "spinaci"},
          {"Punte di asparagi", "Punte di asparagi surgelate", "asparagi"},
          {"Carciofi a spicchi", "Carciofi tagliati a spicchi, surgelati", "carciofi"},
          {"Bieta da costa a tocchetti", "Bietole da costa surgelate", "bietole"},
          {"Cimette di rapa", "Cime di rapa scottate e surgelate", "cime di rapa"},
          {"CAVOLFIORE ROSETTE", "Cavolfiore a rosette. Surgelato", "cavolfiore"},
          {"Cavolo nero foglia a foglia", "Cavolo nero surgelato", "cavolo nero"},
          {"Carote a rondelle", "Carote a fette. Surgelate", "carote"},
          {"Funghi porcini a cubi", "Funghi porcini tagliati a cubi, congelati", "funghi porcini"}
        ] do
      assert identify("Orto " <> name, %{"brand" => "Orto", "sales_name" => sale}) ==
               {:cook_veg, label}
    end
  end

  test "a frozen department or storage may complete the name but cannot contradict it" do
    for field <- ["category", "retail_category"] do
      assert identify("BIETA COSTA", %{
               field => "Surgelati e gelati / Verdure e legumi / Verdure e contorni / Contorni"
             }) == {:cook_veg, "bietole"}

      refute identify("Spinaci surgelati", %{field => "Surgelati e gelati / Piatti pronti"})
      refute identify("Cicoria surgelata", %{field => "Surgelati / Spinaci"})
    end

    assert identify("Zucca a cubetti", %{
             "storage" => "frozen",
             "ingredients" => "Ingredienti: zucca 100%. Può contenere latte"
           }) == {:cook_veg, "zucca"}

    refute identify("Zucca a cubetti")
    refute identify("Zucca surgelata", %{"storage" => "fridge"})
    refute identify("Zucca decongelata")
  end

  test "onions and soy beans use their own portions and cooking methods" do
    assert identify("Cipolla rossa a cubetti surgelata") == {:soffritto, "cipolla"}
    refute identify("Cipolla intera surgelata")
    refute identify("Aglio tritato surgelato")

    assert identify("Soia Edamame in baccello. Surgelata", %{
             "kcal" => 127,
             "protein" => 11.5,
             "carbs" => 6.2,
             "fat" => 5.0
           }) == {:cooked_edamame, "edamame"}

    assert identify("Pisellini primavera", %{
             "sales_name" => "Piselli. Surgelati",
             "kcal" => 68,
             "protein" => 4.9,
             "carbs" => 7.5,
             "fat" => 0.7
           }) == {:cook_veg, "piselli"}

    refute identify("Fagioli borlotti surgelati")
  end

  test "conflicts, composite dishes, uncertain yields and implausible panels stay out" do
    for attrs <- [
          %{"sales_name" => "Zucchine surgelate"},
          %{"sales_name" => "Spinaci con burro surgelati"},
          %{"ingredients" => "Spinaci 96%, sale, olio"},
          %{"ingredients" => "Spinaci 85%"},
          %{"ingredients" => "Spinaci, latte"},
          %{"ingredients" => "Biete"},
          %{"ingredients_checked" => false},
          %{"nutrition_checked" => false},
          %{"estimated" => true},
          %{"personal" => true},
          %{"id" => "my-item"},
          %{"unit" => "ml"},
          %{"weight_basis" => "drained"},
          %{"drained_g" => 100},
          %{"protein" => nil},
          %{"carbs" => nil},
          %{"salt" => 1.5},
          %{"kcal" => 120, "fat" => 10}
        ] do
      refute identify("Spinaci surgelati", attrs), inspect(attrs)
    end

    for name <- ["Spinaci alla crema", "Torta di spinaci", "Spinaci e carote", "Fiori di zucca"] do
      refute identify(name, %{"sales_name" => "Spinaci surgelati"})
    end
  end
end
