defmodule Dispensa.IdeasVegetableTest do
  @moduledoc "Name and recipe changes across alternative vegetables and repeated search seeds."
  use ExUnit.Case, async: true
  import Dispensa.IdeasFixtures
  alias Dispensa.Ideas

  setup_all do: catalog()

  test "a vegetable gives way to another one, in the name and in the steps", %{foods: foods} do
    id = "idea-cotoletta-croccante-crema-cannellini-broccoli-dorati"
    fennel = "Cotoletta croccante con crema di cannellini e finocchi dorati"

    # Fennel is in the book, and leaves only the kitchens that refuse it.
    names =
      Enum.reduce_while(1..30, MapSet.new(), fn seed, found ->
        name = elem(ideas(body(), foods, %{seed: seed}), 0)[id]["name"]
        found = MapSet.put(found, name)

        if fennel in found and Enum.any?(found, &(&1 =~ "broccoli")),
          do: {:halt, found},
          else: {:cont, found}
      end)

    assert fennel in names
    assert Enum.any?(names, &(&1 =~ "broccoli"))

    refused_fennel =
      for {food_id, food} <- foods,
          Dispensa.Bands.info(food).family == "finocchi",
          into: %{},
          do: {food_id, 1}

    refused = body(%{"ratings" => refused_fennel})

    for seed <- 1..30, {_, r} <- elem(ideas(refused, foods, %{seed: seed}), 0) do
      refute is_map_key(r["items"], "fr-finocchi")
      refute Enum.join([r["name"] | r["steps"]], " ") =~ ~r/finocchi/
    end

    # What is at home comes first, and the arrows offer the others.
    home = body(%{"stock" => %{"fr-finocchi" => 400}})
    recipe = elem(ideas(home, foods), 0)[id]
    assert recipe["name"] == fennel
    opts = %{month: 1, stock: %{}, home: false}
    others = Ideas.alternatives(recipe, recipe["items"], "fr-finocchi", body(), foods, opts)
    assert MapSet.subset?(MapSet.new(~w(fr-broccoli fr-cavolfiore)), MapSet.new(others))

    items = recipe["items"] |> Map.delete("fr-finocchi") |> Map.put("fr-broccoli", 300)
    changed = Ideas.change(recipe, recipe["items"], items, foods)
    assert changed["name"] =~ "broccoli dorati"
    assert Enum.any?(changed["steps"], &(&1 =~ "Taglia i broccoli"))
    refute Enum.join(changed["steps"], " ") =~ ~r/finocch|\{/
  end
end
