defmodule Dispensa.FullPantryTest do
  @moduledoc "Coverage and properties of all recipes from a fully stocked catalogue."
  use ExUnit.Case, async: true
  import Dispensa.ComposerFixtures
  alias Dispensa.{Bands, DynamicRecipes, Kitchen, MealKind, Planner, Plates, Portions}
  alias Dispensa.DynamicRecipes.{Composer, Pantry, Templates}

  setup_all do
    foods = Kitchen.catalog("catalog")
    storage = Map.new(foods, fn {id, _} -> {id, 2000} end)
    body = Map.put(Kitchen.initial(), "stock", storage)
    full = DynamicRecipes.candidates(foods, body, true)
    composed = for {_, recipe} <- full, recipe["composed"], do: recipe
    %{foods: foods, storage: storage, full: full, composed: composed}
  end

  test "an unseasoned pair, strong cuisines together and out of place dressings are refused", %{
    foods: foods,
    composed: all
  } do
    grain = Enum.find(Map.values(foods), &(:dry_grain in roles(&1)))["id"]
    assert composed(foods, %{grain => 500, "tempeh" => 300}) == []

    assert length(all) > 100

    for r <- all do
      roles = for id <- Map.keys(r["items"]), role <- Map.keys(group(foods[id])), do: role
      seasoned_pasta = :pasta in roles and Enum.any?([:soy_sauce, :mayo, :salsa], &(&1 in roles))
      refute seasoned_pasta, r["name"]
      refute :soy_sauce in roles and :pesto in roles, r["name"]
      refute r["name"] =~ ~r/ con .* con /, r["name"]
      # Nothing is assumed beyond water.
      refute Enum.join(r["steps"], " ") =~ ~r/\b(sale|pepe|aglio|rosmarino|origano)\b/u
    end
  end

  test "a portion below the minimum or a taste of food is not a meal", %{
    foods: foods,
    composed: all
  } do
    assert MealKind.of("lunch", %{kcal: 400, protein: 15}) == :complete
    assert MealKind.of("dinner", %{kcal: 399, protein: 30}) == :light
    assert MealKind.of("lunch", %{kcal: 600, protein: 14.9}) == :light
    assert MealKind.of("snack", %{kcal: 600, protein: 30}) == :snack

    toscana = %{"toscana" => 400, "pane" => 100, "olio" => 20}
    assert {_, _} = propose(foods, toscana, "dinner")
    assert {:error, _} = propose(foods, %{"insalata" => 500, "pomodorini" => 500}, "dinner")

    for r <- all do
      short = Map.new(r["items"], fn {id, q} -> {id, ceil(q * 0.7) - 1} end)
      assert Portions.options(r, foods, nil, short) == []
    end
  end

  test "a composition takes as long as the same foods on a plate", %{foods: foods, composed: all} do
    pieces = fn items -> for {id, q} <- items, do: {foods[id], Bands.info(foods[id]), q} end
    total = &Plates.recipe(pieces.(&1["items"]))["total"]

    # Tempeh and fresh zucchini are both sliced: one after the other.
    sliced = composed(foods, %{"tempeh" => 300, "fr-zucchine" => 400, "olio" => 50})
    assert [_ | _] = sliced = Enum.filter(sliced, &is_map_key(&1["items"], "fr-zucchine"))
    for r <- sliced, do: assert(r["total"] == 20 and total.(r) == 20, r["name"])

    for r <- all,
        do: assert(r["total"] >= total.(r), "#{r["name"]}: #{r["total"]}")

    # One product at a time, also those with a label more generic than their name.
    for {id, food} <- foods,
        Bands.info(food).role in ~w(frozen_vegetable fresh_vegetable pasta dry_grain polenta)a,
        r <-
          composed(foods, %{id => 1000, "ceci" => 500, "tofu-affumicato" => 360, "olio" => 50}),
        do: assert(r["total"] >= total.(r), "#{food["name"]}, #{r["name"]}: #{r["total"]}")
  end

  test "all full-pantry variants have bounded doses, valid units and coherent times", %{
    foods: foods,
    storage: storage,
    full: full
  } do
    families = Templates.all() ++ Pantry.extras() ++ Composer.all()
    assert length(families) == length(Enum.uniq_by(families, & &1.id))
    assert MapSet.new(families, & &1.id) == MapSet.new(full, fn {_, r} -> r["template"] end)

    for {_, r} <- full do
      assert Planner.suggestible?(r, foods)
      assert r["minutes"] > 0 and r["minutes"] <= r["total"]

      case r["mode"] do
        "instant" -> assert r["minutes"] <= 5
        "express" -> assert r["minutes"] <= 5 or r["total"] <= 15
        "cook" -> :ok
      end

      assert map_size(r["items"]) >= 2
      assert Enum.all?(r["steps"], &(is_binary(&1) and String.length(&1) > 10))
      steps = Enum.join(r["steps"], " ")
      refute steps =~ ~r/\b(aglio|cannella|pepe|rosmarino|origano)\b/u

      if steps =~ ~r/\bsale\b/u do
        assert Enum.any?(Map.keys(r["items"]), &(Dispensa.Bands.info(foods[&1]).role == :salt))
      end

      base = r["items"]

      small =
        Map.new(base, fn {id, amount} ->
          {id, if(id in (r["whole"] || []), do: amount, else: Portions.minimum(id, amount))}
        end)

      for stock <- [storage, small],
          ratio <- [nil, {0.6, 0.03}, {1.65, 0.08}] do
        servings = Portions.options(r, foods, ratio, stock)
        assert servings != []

        for items <- servings do
          assert Planner.stocked?(items, stock)
          assert Map.keys(items) == Map.keys(base)

          for {id, q} <- items do
            assert q >= small[id] and q <= 1.3 * base[id]
            assert foods[id]["unit"] in ["g", "ml"]
          end

          for group <- r["linked"] || [], id <- group do
            # Integer rounding can move each of the two weights by at most half a unit.
            ref = hd(group)

            assert_in_delta items[id] / base[id],
                            items[ref] / base[ref],
                            0.5 / base[id] + 0.5 / base[ref] + 0.000001
          end
        end
      end
    end
  end
end
