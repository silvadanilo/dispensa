defmodule Dispensa.AfterDinnerTest do
  @moduledoc "The snack of a day, eaten after dinner: always one portion, under one key."
  use ExUnit.Case, async: true

  alias Dispensa.{Extras, Kitchen, Kitchens, Planner}

  @today ~D[2027-01-13]
  @week "2027-01-11"
  @key "3-snack"

  setup_all do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")

    body =
      Kitchen.initial()
      |> Kitchens.planned(%{}, @today)
      |> Kitchen.compose(@week, foods, recipes, @today)

    %{foods: foods, recipes: recipes, body: body}
  end

  defp move(body, on? \\ true, key \\ @key),
    do: Kitchen.after_dinner(body, @week, key, on?, @today)

  defp snack(body, key \\ @key), do: Kitchen.meals(body, @week)[key]
  defp late?(body), do: Kitchen.after_dinner?(snack(body))

  defp change(body, value),
    do: update_in(body, ["weeks", @week, "meals", @key], &Map.merge(&1, value))

  test "the same portion under the same key, and back", c do
    {:ok, moved} = move(c.body)
    assert Map.delete(snack(moved), "after_dinner") == snack(c.body)
    assert Map.keys(Kitchen.meals(moved, @week)) == Kitchen.meals(c.body, @week) |> Map.keys()
    known = Map.merge(c.recipes, c.body["recipes"])

    assert Kitchen.reserved(moved, known, @today, []) ==
             Kitchen.reserved(c.body, known, @today, [])

    assert Kitchen.day_slots(moved, @week, 3) ==
             [{"breakfast", nil}, {"lunch", nil}, {"dinner", nil}, {"snack", :after_dinner}]

    assert Enum.map(Kitchen.day_slots(moved, @week, 4), &elem(&1, 0)) == Kitchen.slots()
    assert move(moved) == {:ok, moved}
    assert move(moved, false) == {:ok, c.body}
  end

  test "logged once, and what is logged does not move", c do
    known = Map.merge(c.recipes, c.body["recipes"])
    items = Kitchen.items(snack(c.body), known)
    stocked = Map.put(c.body, "stock", items)
    {:ok, moved} = move(stocked)
    done = Kitchen.toggle_done(moved, @week, @key, known)
    assert Enum.all?(done["stock"], fn {_, q} -> q == 0 end)
    assert late?(done)
    assert {:error, _} = move(done, false)
    assert Kitchen.toggle_done(done, @week, @key, known) |> late?()
    assert Planner.totals(c.foods, items).kcal > 0
  end

  test "a kept snack, the past, a closed meal and other meals stay where they are", c do
    assert {:error, text} = move(change(c.body, %{"pin" => true}))
    assert text =~ "Fissa"
    assert {:error, _} = move(c.body, true, "0-snack")
    assert {:error, _} = move(c.body, true, "3-dinner")
    assert {:error, _} = move(c.body, true, "9-snack")
    closed = put_in(c.body, ["weeks", @week, "modes", @key], "skip")
    assert {:error, _} = move(closed)
  end

  test "a dish the person chose can move, and stays after dinner when it changes", c do
    {:ok, moved} = move(c.body)
    dish = %{"id" => "yogurt-cacao", "pin" => true}
    chosen = Kitchen.put_meal(moved, ~D[2027-01-14], "snack", dish, c.recipes)
    assert late?(chosen)
    assert snack(chosen)["id"] == "yogurt-cacao"
    assert {:ok, back} = move(chosen, false)
    assert snack(back)["pin"]
    refute late?(back)
  end

  test "it is still after dinner when the week is composed again", c do
    {:ok, moved} = move(c.body)

    {:ok, again} =
      Kitchen.generate(
        moved,
        @week,
        c.foods,
        c.recipes,
        {:swap, {3, "snack"}, "any", false},
        @today
      )

    assert late?(again)
    refute snack(again)["id"] == snack(moved)["id"]

    reset = moved |> Kitchen.restart(@today) |> Kitchen.compose(@week, c.foods, c.recipes, @today)
    assert late?(reset)
    refute Kitchen.after_dinner?(snack(reset, "4-snack"))
  end

  test "a kitchen that never moved a snack is written as before", c do
    composed =
      c.body |> Kitchen.restart(@today) |> Kitchen.compose(@week, c.foods, c.recipes, @today)

    refute is_map_key(composed["weeks"][@week], "late")
    for {_, meal} <- Kitchen.meals(composed, @week), do: refute(is_map_key(meal, "after_dinner"))
  end

  test "the place comes back with the meal after «Salto» and «Fuori»", c do
    {:ok, moved} = move(c.body)

    for mode <- ~w(skip out) do
      change = &Kitchen.generate(&1, @week, c.foods, c.recipes, {:meals, &2}, @today)
      {:ok, closed} = change.(moved, %{{3, "snack"} => mode})
      assert snack(closed) == nil
      assert {"snack", :after_dinner} in Kitchen.day_slots(closed, @week, 3)
      {:ok, back} = change.(closed, %{{3, "snack"} => "15"})
      assert late?(back)
      refute is_map_key(back["weeks"][@week], "late")
    end

    {:ok, missed} = Kitchen.missed(moved, ~D[2027-01-14], "snack", "skip")
    assert missed["weeks"][@week]["late"] == [@key]
  end

  test "the place belongs to the day: two snacks change dish and not place", c do
    {:ok, moved} = move(c.body)
    here = {~D[2027-01-14], "snack"}
    there = {~D[2027-01-15], "snack"}
    {:ok, changed} = Kitchen.exchange(moved, here, there)
    assert late?(changed)
    refute Kitchen.after_dinner?(snack(changed, "4-snack"))
    assert snack(changed)["id"] == snack(moved, "4-snack")["id"]
    assert snack(changed, "4-snack")["id"] == snack(moved)["id"]
  end

  test "«Fissa» by hand protects a dish that was chosen", c do
    dish = %{"id" => "yogurt-cacao", "pin" => true}
    chosen = Kitchen.put_meal(c.body, ~D[2027-01-14], "snack", dish, c.recipes)
    assert {:ok, _} = move(chosen)
    kept = chosen |> Kitchen.pin(@week, @key, false) |> Kitchen.pin(@week, @key, true)
    assert snack(kept)["pin"]
    assert {:error, text} = move(kept)
    assert text =~ "Fissa"
  end

  test "what was eaten instead of it was eaten after dinner", c do
    {:ok, moved} = move(c.body)
    gelato = %{"name" => "Gelato", "kcal" => 200, "protein" => 3, "carbs" => 25, "fat" => 9}
    eaten = Extras.add(moved, ~D[2027-01-14], [gelato], "snack")
    assert Extras.free?(snack(eaten)) and late?(eaten)
    assert late?(Extras.reopen(eaten, ~D[2027-01-14], "snack"))
  end
end
