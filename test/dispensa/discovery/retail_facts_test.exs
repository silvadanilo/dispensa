defmodule Dispensa.Discovery.RetailFactsTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest, only: [render_component: 2]
  alias Dispensa.Discovery.{PublicProduct, Retail, RetailFacts}
  alias Dispensa.{Packs, Portions}

  defp row(fields) do
    Map.merge(
      %{
        "dataset" => "eurospin",
        "store" => "Eurospin",
        "external_id" => "sample",
        "source" => "https://example.org/food",
        "name" => "Snack",
        "ingredients" => "Mais, sale",
        "unit" => "g",
        "storage" => "unknown",
        "kcal" => 407,
        "protein" => 12,
        "carbs" => 65,
        "fat" => 11,
        "unit_inferred" => true,
        "estimated" => true
      },
      fields
    )
    |> Retail.normalize()
  end

  defp assess(r), do: Retail.classify(r, PublicProduct.assess_retail(r))
  defp evidence(r), do: Retail.evidence(r, PublicProduct.assess_retail(r))

  test "a flavour preparation is screened down to the ingredients including the subingredients" do
    name = "Arachidi ricoperte gusto bacon"
    start = "ARACHIDI 50%, copertura (farina di riso), preparazione aromatica gusto bacon"
    product = fn suffix -> row(%{"name" => name, "ingredients" => start <> suffix}) end
    snack = product.(" 3% (sale, destrosio, aromi). Può contenere latte")
    assert evidence(snack) in [:panel, :approved]
    assert %{stage: :classified, attempted: [:savory_nuts]} = assess(snack)

    for suffix <- [
          "",
          " (bacon)",
          " (aromi, carne di maiale)",
          " (latte, aromi)",
          " (sale, aromi), pancetta"
        ] do
      refute evidence(product.(suffix)) in [:panel, :approved, :simple, :claim]
    end

    refute evidence(%{snack | "name" => "Arachidi ricoperte gusto pollo"}) in [
             :panel,
             :approved,
             :claim
           ]
  end

  test "soy ferment requires a corroborated vegan claim, never a contrary label" do
    plain = %{
      "name" => "Yogurt cremoso alla soia",
      "ingredients" => "",
      "description" => "Preparazione fermentata a base di soia",
      "nutrition_issue" => "missing_table"
    }

    assert evidence(row(plain)) == :animal
    vegan = Map.put(plain, "vegan_statement", "Adatto ai vegani")
    assert evidence(row(vegan)) == :claim
    assert row(vegan)["source_title"] == plain["name"]
    assert row(vegan)["name"] == "Preparazione fermentata cremosa alla soia"
    assert assess(row(vegan)).stage != :classified
    assert evidence(row(%{vegan | "ingredients" => "Soia, latte vaccino"})) == :animal
    assert evidence(row(Map.put(vegan, "personal", true))) == :protected
  end

  test "the commercial description prevents baby foods and alcoholic fillings entering the menu" do
    infant =
      row(%{
        "name" => "Purea di mela",
        "ingredients" => "Mela",
        "description" => "Alimento per l'infanzia"
      })

    assert evidence(infant) == :destination
    assert :destination in assess(infant).reasons

    filling =
      row(%{
        "name" => "Cioccolato",
        "ingredients" => "Cacao, zucchero, rum",
        "description" => "Cioccolato ripieno al rum"
      })

    assert evidence(filling) == :alcohol
    assert :alcohol in assess(filling).reasons
    assert RetailFacts.excluded(%{filling | "ingredients" => "Cacao, zucchero, aromi"}) == nil
  end

  test "use only the declared small upper bound and display the inequality" do
    attrs = %{
      "nutrition_issue" => "missing_macros",
      "fat" => nil,
      "kcal" => 312,
      "macro_upper_bounds" => %{"fat" => 0.5}
    }

    limited = row(attrs)
    assert limited["fat"] == 0.5
    assert limited["estimated"]
    assert limited["nutrition_issue"] == nil
    assert limited["limits"] == %{"grassi" => "<0,5 g"}
    html = render_component(&DispensaWeb.ProductParts.values/1, food: limited)
    assert html =~ "&lt;0,5"

    for extra <- [
          %{"macro_upper_bounds" => %{}},
          %{"macro_upper_bounds" => %{"fat" => 1.5}},
          %{"unit" => "ml"},
          %{"nutrition_basis" => "100ml"},
          %{"weight_basis" => "drained"},
          %{"protein" => nil},
          %{"kcal" => 70}
        ] do
      unresolved = row(Map.merge(attrs, extra))
      assert unresolved["fat"] == nil
      assert unresolved["nutrition_issue"] == "missing_macros"
    end
  end

  test "inferred base can use a corroborated dry denomination without inventing ingredients" do
    r =
      row(%{
        "name" => "Fagioli cannellini",
        "description" => "Fagioli cannellini secchi",
        "ingredients" => "",
        "kcal" => 330,
        "carbs" => 53,
        "protein" => 23,
        "fat" => 2
      })

    assert %{stage: :classified, attempted: [:dry_beans], food: food} = assess(r)
    assert food["ingredients"] == ""
    assert food["kcal"] == 330
    assert r["storage"] == "pantry" and r["storage_estimated"]

    for extra <- [
          %{"personal" => true},
          %{"manual_only" => true},
          %{"allergens" => "latte"},
          %{"sales_name" => "Ceci secchi"},
          %{"nutrition_issue" => "ambiguous"}
        ] do
      refute assess(Map.merge(r, extra)).stage == :classified
    end
  end

  test "shelled weight and aromatic paste quantities cannot turn into a whole pack or a pasta dish" do
    nuts =
      row(%{
        "name" => "Arachidi tostate",
        "ingredients" => "ARACHIDI in guscio tostate",
        "pack" => 300,
        "kcal" => 585,
        "carbs" => 15,
        "fat" => 47,
        "protein" => 24
      })

    assert %{stage: :classified, food: edible} = assess(nuts)
    assert edible["pack"] == nil and edible["weight_basis"] == "edible"
    assert edible["sale_pack"] == 300
    assert [step] = Packs.preparation_steps([], [edible])
    assert step =~ "gusci"

    paste =
      row(%{
        "name" => "Pasta di scalogno",
        "ingredients" => "Scalogno 72%, olio di girasole, sale",
        "kcal" => 265,
        "fat" => 23,
        "protein" => 2,
        "carbs" => 12
      })

    assert %{stage: :classified, attempted: [:soffritto], food: form} = assess(paste)
    assert Portions.base(:soffritto, form, 35) == 10
    assert Dispensa.Plates.sizes(form, Dispensa.Bands.info(form)) == [5, 10, 15]
    assert Portions.whole_pack(Map.put(form, "pack", 80)) == nil

    assert Dispensa.Plates.sizes(%{"salt" => 4.7}, %{
             role: :lupini,
             band: "P",
             label: "lupini",
             piece: nil
           }) == [25, 30, 35]
  end

  test "ready soup and dried beans need distinct preparations" do
    ready =
      row(%{
        "name" => "Pasta e fagioli",
        "ingredients" => "Acqua, fagioli, pasta di grano, carote",
        "description" => "Piatto pronto a base di fagioli e pasta",
        "kcal" => 55,
        "fat" => 0.5,
        "protein" => 3.3,
        "carbs" => 8
      })

    assert %{stage: :classified, attempted: [:ready_soup]} = assess(ready)

    dry =
      row(%{
        "name" => "Misto di legumi e cereali",
        "ingredients" => "Fagioli, orzo, piselli, lenticchie",
        "description" => "Misto di legumi e cereali secchi",
        "kcal" => 342,
        "protein" => 21,
        "carbs" => 54,
        "fat" => 1.4
      })

    assert %{stage: :classified, attempted: [:soak_soup]} = assess(dry)
  end

  test "deduced storage cannot displace an explicit retailer instruction" do
    fields = %{"description" => "Patate prefritte e surgelate"}
    assert row(fields)["storage_estimated"]
    assert row(fields)["storage"] == "frozen"
    assert row(Map.put(fields, "storage", "fridge"))["storage"] == "fridge"
    assert row(Map.put(fields, "storage_text", "Leggere la confezione"))["storage"] == "unknown"
  end
end
