defmodule Dispensa.Discovery.RetailStaplesTest do
  use ExUnit.Case, async: true

  alias Dispensa.Culinary.Label
  alias Dispensa.Discovery.{RetailStaples, Screen}
  alias Dispensa.MenuForms

  setup_all do
    base =
      "priv/catalog.json"
      |> File.read!()
      |> Jason.decode!()
      |> Map.new(&{&1["id"], &1})

    %{base: base}
  end

  defp row(name, fields \\ %{}) do
    Map.merge(%{"name" => name, "unit" => "g", "nutrition_issue" => "missing_table"}, fields)
  end

  test "generic estimates use the original edible card without needing a barcode", %{base: base} do
    for {name, id} <- [
          {"Mele Red Delicious IGP", "mela"},
          {"Esselunga Naturama mele Granny Smith confezionate", "mela"},
          {"Mela Val di Non DOP", "mela"},
          {"Banane Bio, 700 Gr.", "banana"},
          {"Lamponi, 125 Gr., Cat. I", "lamponi"},
          {"Carote del Fucino IGP 1 kg", "carote"},
          {"Patate di Bologna DOP, 1.5 Kg., Cat. I", "patate"},
          {"Pomodoro Datterino, 250 Gr., Cat. I", "pomodorini"},
          {"Mandorle sgusciate senza sale", "mandorle"},
          {"Nocciole tostate e sgusciate", "nocciole"},
          {"Olio extra vergine di oliva", "olio"},
          {"Sciroppo d’acero", "sciroppo"},
          {"Riso Basmati", "riso"},
          {"Passata di pomodoro", "passata"}
        ] do
      assert RetailStaples.identify(row(name)) == id, name
      assert RetailStaples.template(row(name), base) == Map.fetch!(base, id), name
    end
  end

  test "packaging, brand, variety and traces are distinct from other ingredients" do
    assert RetailStaples.identify(
             row("Consumo Immediato, F.lli Orsero, Banane Vassoio Bio, 800 Gr.", %{
               "brand" => "Fratelli Orsero",
               "ingredients" => "Banane"
             })
           ) == "banana"

    assert RetailStaples.identify(
             row("MELE GOLDEN DELICIOUS", %{
               "ingredients" =>
                 "CALIBRO: 80/85 CATEGORIA: 1 PROVENIENZA: ITALIA VARIETÀ: GOLDEN DELICIOUS"
             })
           ) == "mela"

    assert RetailStaples.identify(
             row("Mandorle pelate", %{"ingredients" => "Mandorle. Può contenere tracce di latte"})
           ) == "mandorle"

    assert RetailStaples.identify(
             row("Passata di pomodoro", %{"ingredients" => "Pomodori, sale."})
           ) == "passata"
  end

  test "no borrowing from related foods, prepared forms, contradictory panels or departments" do
    for item <- [
          row("Mele cotte"),
          row("Mele", %{"ingredients" => "Mele 50%"}),
          row("Mele", %{"sales_name" => "Purea di mele"}),
          row("Mele", %{"category" => "Frutta disidratata"}),
          row("Banane", %{"retail_category" => "Gelati"}),
          row("Carote", %{"storage" => "frozen"}),
          row("Lamponi", %{"ingredients" => "Lamponi, zucchero"}),
          row("Patate dolci"),
          row("Patate al forno"),
          row("Pomodorini", %{"retail_category" => "Dispensa / Pelati"}),
          row("Pomodorini", %{"ingredients" => "Pomodorini, succo di pomodoro"}),
          row("Mandorle in guscio"),
          row("Mandorle sgusciate", %{"ingredients" => "Mandorle, sale"}),
          row("Nocciole al naturale"),
          row("Olio EVO al limone"),
          row("Olio EVO 750 ml"),
          row("Riso basmati pronto"),
          row("Passata di pomodoro", %{"ingredients" => "Pomodoro, olio"}),
          row("Insalata mista", %{"ingredients" => "Lattuga, noci"})
        ] do
      refute RetailStaples.identify(item), inspect(item)
    end
  end

  test "the same plain vegetable trio can be sold fresh or frozen", %{base: base} do
    row =
      row("Misto per soffritto tagliato e lavato", %{
        "category" => "Frutta e verdura / Verdura fresca / Verdure in busta",
        "sales_name" => "Soffritto t.v. gr 150",
        "storage" => "unknown",
        "ingredients" => "Carote,cipolle, SEDANO in proporzione variabile"
      })

    estimate = RetailStaples.estimate(row, base)
    assert estimate["nutrition_source"] == "soffritto"
    assert estimate["nutrition_note"] =~ "Proporzioni variabili"
    assert estimate["storage"] == "unknown"
    refute RetailStaples.identify(%{row | "ingredients" => "Carote, cipolle, sedano, olio"})
    refute RetailStaples.identify(%{row | "category" => "Preparati per brodo"})
    refute RetailStaples.identify(%{row | "sales_name" => "Soffritto cotto"})
  end

  test "plain frozen vegetables and ready leaves match the corresponding bases" do
    mix =
      row("Misto per soffritto", %{
        "storage" => "frozen",
        "ingredients" => "Vegetali in proporzione variabile: carote, sedano, cipolla."
      })

    assert RetailStaples.identify(mix) == "soffritto"
    refute RetailStaples.identify(%{mix | "storage" => "fridge"})
    refute RetailStaples.identify(%{mix | "ingredients" => "Carote, sedano, cipolla, olio"})

    salad =
      row("Insalata Iceberg", %{
        "ingredients" => "Lattuga iceberg",
        "retail_category" => "Frutta e verdura / Insalate in busta"
      })

    assert RetailStaples.identify(salad) == "insalata"
    refute RetailStaples.identify(%{salad | "ingredients" => "Lattuga iceberg, pane"})
  end

  test "identity is independent of missing data, but estimates never supersede labels", %{
    base: base
  } do
    for field <- ~w(kcal protein fat carbs sugars salt fiber saturated) do
      item = row("Mela", %{field => 0})
      assert RetailStaples.identify(item) == "mela"
      refute RetailStaples.template(item, base)
    end

    for issue <- [nil, "ambiguous", "missing_macros", "prepared_basis", "drained_basis"] do
      refute RetailStaples.template(row("Mela", %{"nutrition_issue" => issue}), base)
    end

    refute RetailStaples.template(row("Mela", %{"unit" => "ml"}), base)
    refute RetailStaples.template(row("Mela", %{"weight_basis" => "drained"}), base)
    refute RetailStaples.template(row("Mela"), %{})
    refute RetailStaples.template(row("Mela"), put_in(base, ["mela", "brand"], "Privato"))
  end

  defp estimated(base, name) do
    template = RetailStaples.template(row(name), base)

    template
    |> Map.take(~w(kcal carbs protein fat))
    |> Map.merge(%{
      "id" => "public-sample",
      "name" => name,
      "unit" => "g",
      "ingredients" => "",
      "public_label" => true,
      "archive" => true,
      "source" => "https://example.org/sample",
      "estimated" => true,
      "nutrition_source" => template["id"],
      "weight_basis" => "edible",
      "evidence" => "single",
      "manual_only" => true
    })
  end

  test "public generic cards can pass the menu gates without a barcode or invented panel", %{
    base: base
  } do
    for {name, role} <- [
          {"Mele Granny Smith confezionate", :fresh_fruit},
          {"Banane bio", :fresh_fruit},
          {"Lamponi, 125 Gr., Cat. I", :fresh_fruit},
          {"Pomodoro datterino giallo", :tomato},
          {"Carote 1 kg", :carrot},
          {"Patate gialle", :potatoes},
          {"Mandorle sgusciate", :nuts},
          {"Nocciole tostate", :nuts},
          {"Olio EVO", :oil},
          {"Riso basmati", :rice},
          {"Sciroppo d’acero", :syrup}
        ] do
      item = estimated(base, name)
      assert {^role, _} = Label.denomination(item)
      assert [{^role, _} | _] = Label.staple(item)
      decision = MenuForms.decision(item)
      assert decision.stage == :classified, inspect({name, decision})
      assert [^role | _] = decision.attempted
      assert decision.food["ingredients"] == ""
      assert Screen.unlisted?(decision.food)
    end
  end

  test "a stale or copied estimate cannot establish a single public ingredient", %{base: base} do
    item = estimated(base, "Mele Granny Smith confezionate")

    for attrs <- [
          %{"estimated" => false},
          %{"public_label" => false},
          %{"weight_basis" => "drained"},
          %{"nutrition_source" => "banana"},
          %{"name" => "Mele disidratate"},
          %{"retail_category" => "Frutta secca"},
          %{"ingredients" => "Mele, zucchero"},
          %{"sales_name" => "Mele con latte"},
          %{"ingredients_checked" => false},
          %{"personal" => true},
          %{"id" => "my-sample"},
          %{"receipt_confirmation" => true},
          %{"duplicate_of" => "public-other"}
        ] do
      modified = Map.merge(item, attrs)
      refute Label.denomination(modified), inspect(attrs)
      assert Label.staple(modified) == []
    end

    assert Label.staple(%{item | "protein" => nil}) == []
  end
end
