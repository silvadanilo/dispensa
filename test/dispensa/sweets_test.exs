defmodule Dispensa.SweetsTest do
  @moduledoc "How often a sweet appears and how it is classified."
  use ExUnit.Case, async: true
  import Dispensa.SweetsFixtures, only: [catalog: 0, food: 2, kitchen: 1, composed: 2, count: 2]
  alias Dispensa.{Bands, Sweets}

  setup_all do: catalog()
  setup do: Ecto.Adapters.SQL.Sandbox.checkout(Dispensa.Repo)

  test "what is sweet is read from the foods", c do
    kind = fn roles, steps ->
      items = Map.new(roles, &{food(c, &1), 50})
      Sweets.kind(%{"steps" => steps}, items, c.foods)
    end

    assert kind.([:plant_dessert], []) == :packet
    assert kind.([:cookies, :yogurt], []) == :packet
    assert kind.([:chocolate, :banana], ["Mangia il cioccolato con la banana."]) == :packet
    assert kind.([:chocolate, :silken], ["Sciogli il cioccolato e frullalo."]) == :home

    assert kind.([:chocolate, :banana], ["Servi con il cioccolato fondente a pezzetti."]) ==
             :packet

    assert kind.([:chocolate, :silken], ["Fondi il cioccolato."]) == :home
    assert kind.([:silken, :cocoa], ["Frulla tutto."]) == :home
    assert kind.([:yogurt, :banana], []) == nil
    assert kind.([:bread, :compote], []) == nil
    assert kind.([:crackers, :hummus], []) == nil
  end

  test "a solid product with cocoa in its name is sweet, a drink is not", c do
    kind = fn name, role ->
      id = Enum.find_value(c.foods, fn {id, f} -> f["name"] == name && id end)
      assert Bands.info(c.foods[id]).role == role
      Sweets.kind(%{"steps" => []}, %{id => 40}, c.foods)
    end

    assert kind.("Granola Dark extra cioccolato", :cereal) == :packet
    assert kind.("Riso soffiato al cacao", :puffed) == :packet
    assert kind.("Crema di nocciole e cacao all'arancia", :nut_spread) == :home
    assert kind.("Soia Protein al cioccolato", :choc_drink) == nil
    assert kind.("Proteine vegane in polvere al cioccolato", :protein_powder) == nil

    # A product of the person has only its name.
    for {name, kind} <- [
          {"Ceci al cioccolato", :packet},
          {"Bevanda di soia al cacao", nil},
          {"Yogurt di soia al cacao", nil},
          {"Ceci tostati", nil}
        ] do
      food = %{"id" => "mio", "name" => name, "ingredients" => "", "manual" => true}
      assert Sweets.kind(%{"steps" => []}, %{"mio" => 40}, %{"mio" => food}) == kind
    end

    for role <- ~w(cereal yogurt fruit banana)a, id = food(c, role) do
      plain = not (c.foods[id]["name"] =~ ~r/cacao|cioc|choc/iu)
      if plain, do: assert(Sweets.kind(%{"steps" => []}, %{id => 40}, c.foods) == nil)
    end
  end

  test "the choice is read with care" do
    assert Sweets.get(%{}) == nil
    assert Sweets.get(%{"sweets" => %{"days" => "9"}}) == nil
    body = Sweets.put(%{}, %{"days" => "3-4"})
    assert Sweets.get(body) == %{"days" => "3-4", "place" => "snack", "made" => "any"}
    assert Sweets.put(%{}, %{"place" => "dinner"}) == %{}
    body = Sweets.put(body, %{"place" => "dinner"})
    assert Sweets.after_dinner?(body)
    refute Sweets.after_dinner?(Sweets.put(body, %{"days" => "0"}))
    assert Sweets.put(body, %{"days" => ""}) == %{}
  end

  test "the week moves towards the frequency", c do
    assert kitchen(%{"sweets" => %{"days" => "0"}}) |> composed(c) |> count(c) == 0
    some = kitchen(%{"sweets" => %{"days" => "3-4"}}) |> composed(c) |> count(c)
    assert some in 2..5
    assert kitchen(%{"sweets" => %{"days" => "5-7"}}) |> composed(c) |> count(c) >= 4
  end
end
