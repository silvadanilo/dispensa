defmodule Dispensa.CulinaryProduceTest do
  use ExUnit.Case, async: true

  alias Dispensa.Culinary.Produce

  defp classify(name, panel, overrides \\ %{}, tags \\ []) do
    food =
      Map.merge(
        %{"archive" => true, "unit" => "g", "kcal" => 54, "protein" => 0.4, "fat" => 0.2},
        overrides
      )

    Produce.classify(food, name, panel, MapSet.new(tags))
  end

  test "fruit conserved in its own juice and fresh fruit salads have distinct portions" do
    assert classify("ananas al naturale", "ananas, succo di ananas, acido citrico.") == [
             fruit: "frutta sgocciolata"
           ]

    assert classify("macedonia tradizionale", "ananas, mela, kiwi, uva", %{}, [
             "en:fresh-fruit-salad"
           ]) == [fruit: "macedonia fresca"]

    assert classify("ananas", "succo di ananas da concentrato (60%), acqua, aromi") == []
  end

  test "leafy salads support a whole simple ingredient list" do
    assert classify("mista armoniosa", "indivia riccia, radicchio rosso, songino.") == [
             salad: "insalata"
           ]

    assert classify("insalata", "lattuga, spinaci, olio di semi, ceci") == []
    assert classify("misto da cuocere", "lattuga, spinaci") == [cook_veg: "ortaggi"]
  end

  test "preserved tomatoes and caper berries follow their actual forms" do
    assert classify(
             "conserve di pomodoro",
             "pomodoro, prodotto in uno stabilimento che utilizza sedano"
           ) == [sauce: "pomodoro"]

    assert classify("frutti di cappero", "fleur de câpres, eau, vinaigre de sel") == [
             capers: "frutti di cappero"
           ]

    assert classify(
             "pomodoro ciliegino secco",
             "pomodoro ciliegino secco (pomodoro ciliegino 87%, sale)",
             %{"kcal" => 143}
           ) == [sundried_tomato: "pomodori secchi"]

    assert classify("pomodoro ciliegino secco", "pomodori secchi, olio, sale", %{"kcal" => 143}) ==
             []
  end

  test "prunes require either dry or explicit rehydration evidence" do
    assert classify(
             "prugne california",
             "prugne secche extra large, conservante: sorbato di potassio",
             %{"kcal" => 229}
           ) == [dried_fruit: "prugne secche"]

    assert classify("prugne denocciolate", "prugne, acqua.", %{"kcal" => 73}, ["en:dried-fruits"]) ==
             [dried_fruit: "prugne reidratate"]

    assert classify("prugne denocciolate", "prugne, acqua.", %{"kcal" => 73}) == []
  end

  test "drained mixed legumes require a whole panel and explicit weight basis" do
    panel =
      "legumi in proporzione variabile (ceci biologici, fagioli borlotti, fagioli red kidney) acqua"

    assert classify("mix di legumi", panel, %{
             "kcal" => 77,
             "protein" => 5,
             "weight_basis" => "drained"
           }) == [legume: "legumi cotti"]

    assert classify("mix di legumi", panel, %{"kcal" => 77, "protein" => 5}) == []
  end

  test "frozen and cook-required product flags retain their separate classification" do
    assert classify("ananas", "ananas, succo di ananas", %{}, ["en:frozen-foods"]) == []
    assert classify("ananas", "ananas, succo di ananas", %{"requires_cooking" => true}) == []
    assert classify("fave fini", "fave 100%", %{"protein" => 6}) == []
  end

  test "multilingual preserves require a fruit and sweetener panel plus gel or fruit pulp" do
    attrs = %{"kcal" => 250}

    assert classify(
             "raspberry fruit spread",
             "cane sugar, raspberries, gelling agent: pectins",
             attrs
           ) == [jam: "confettura"]

    assert classify(
             "bio-bitterorangenmarmelade",
             "rohrzucker, bitterorangen mit schale, geliermittel: pektine",
             attrs
           ) == [jam: "confettura"]

    assert classify(
             "confiture de châtaignes",
             "sciroppo di manioca, purea di castagne 48%",
             attrs
           ) == [jam: "confettura"]

    assert classify("biscuit alla marmellata", "sugar, oranges, pectin, flour", attrs) == []
    assert classify("marmelade", "sucre, gélifiant: pectine, vinaigre", attrs) == []
  end

  test "pure fruit pouches allow minute lemon juice and vitamins" do
    assert classify("spremi e gusta", "pera (99,9%), vitamina c, succo di limone concentrato") ==
             [puree: "frutta frullata"]

    assert classify("pera banana", "pera 80%, banana 20%", %{}, ["it:purea-di-frutta"]) == [
             puree: "frutta frullata"
           ]

    assert classify("frullato da bere", "acqua, pera, succo di pera") == []
    assert classify("polpa di pesca concentrata", "pesche biologiche") == []
  end

  test "whole dates and ready-to-serve coconut preserve their forms" do
    assert classify("organic pitted dates", "organic pitted deglet noor dates", %{"kcal" => 300}) ==
             [dried_fruit: "datteri"]

    assert classify("cocco tagliato", "cocco", %{"kcal" => 360, "fat" => 33, "protein" => 3}) == [
             nuts: "cocco fresco"
           ]

    assert classify("cocco", "cocco", %{"kcal" => 360, "fat" => 33, "protein" => 3}) == []
  end

  test "nuts and seeds require intact food and respect roast or salt evidence" do
    attrs = %{"kcal" => 580, "protein" => 15, "fat" => 40}

    assert classify(
             "mix benessere",
             "low salt content - peanuts, almonds, cranberries, goji berries",
             attrs
           ) == [trail_mix: "mix di frutta secca"]

    assert classify("mix benessere", "mandorle, mirtilli, cioccolato", attrs) == []

    assert classify(
             "organic sprouted sunflower seeds",
             "organic sprouted sunflower seeds, sea salt",
             attrs
           ) == [savory_seeds: "semi di girasole"]
  end
end
