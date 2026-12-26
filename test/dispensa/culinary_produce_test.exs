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
end
