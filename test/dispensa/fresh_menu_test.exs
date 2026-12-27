defmodule Dispensa.FreshMenuTest do
  @moduledoc "Loose vegetables, potatoes and avocado take turns in the automatic menus."
  use ExUnit.Case, async: true
  import Dispensa.SweetsFixtures
  alias Dispensa.{Bands, Kitchen, Plates, Season}

  setup_all do: catalog()
  setup do: Ecto.Adapters.SQL.Sandbox.checkout(Dispensa.Repo)

  @rich ~w(fr-avocado fr-patate-dolci patate)

  defp used(body, c) do
    known = Map.merge(c.recipes, body["recipes"])

    for {_, meal} <- Kitchen.meals(body, "2027-01-11"),
        {id, _} <- Kitchen.items(meal, known),
        into: MapSet.new(),
        do: id
  end

  test "avocado and the potatoes come to the table, a different one each week", c do
    Dispensa.TestOptions.put(Dispensa.Menu, steps: 15_000)
    # The seed of the week after is seven more. Avocado comes about one week in
    # four, so not every four weeks in a row have it: these four do.
    rich = MapSet.new(@rich)

    # What is sold ready or frozen takes turns too, a kind at a time.
    packed = ~w(ready_vegetable frozen_vegetable frozen_spinach frozen_mushrooms green_beans
                artichokes)a

    {found, kinds} =
      Enum.reduce_while([42, 49, 56, 63], {MapSet.new(), MapSet.new()}, fn seed, {found, kinds} ->
        served = kitchen() |> composed(c, seed) |> used(c)
        found = MapSet.union(found, MapSet.intersection(served, rich))

        kinds =
          for id <- served, i = Bands.info(c.foods[id]), i.role in packed, into: kinds do
            i.family
          end

        result = {found, kinds}

        if "fr-avocado" in found and MapSet.size(found) >= 2 and MapSet.size(kinds) >= 9,
          do: {:halt, result},
          else: {:cont, result}
      end)

    assert "fr-avocado" in found
    assert MapSet.size(found) >= 2
    assert MapSet.size(kinds) >= 9, inspect(kinds)
  end

  test "avocado toast is a sweet breakfast with a banana, a savoury one with tomatoes", c do
    asked = %{
      must: [MapSet.new(["fr-avocado"])],
      requested: [{0, "breakfast"}],
      stores: %{"preferred" => ["Esselunga"], "strict" => true}
    }

    found = Dispensa.Breakfasts.complete(%{}, c.foods, asked)
    names = for {_, %{"template" => "colazione-avocado-toast"} = r} <- found, do: r["name"]
    assert "Avocado toast con banana" in names

    toast = Enum.find(Dispensa.Ideas.all(), &(&1["id"] =~ "avocado-toast-pomodorini-tofu"))
    assert "pomodorini" in Enum.map(toast["items"], & &1["id"])
  end

  test "what is sold loose is told from packs, tins and frozen food", c do
    loose = fn id -> Season.loose?(c.foods[id], Bands.info(c.foods[id])) end

    for id <- ~w(fr-avocado fr-patate-dolci patate fr-zucchine fr-lattuga mela),
        do: assert(loose.(id), id)

    for id <- ~w(tg-orogel-zucchine-a-fette-surgelate insalata tofu-affumicato off-3560071505097),
        do: refute(loose.(id), id)

    assert Season.preserved?(c.foods["off-3560071505097"])
    refute Season.preserved?(c.foods["fr-ananas"])
  end

  test "avocado goes with raw vegetables, not with the cooked ones", c do
    fits = fn id ->
      piece = &{Bands.info(c.foods[&1]), 0}
      Plates.accompaniments_fit?(%{"T" => piece.("fr-avocado"), "V" => piece.(id)})
    end

    for id <- ~w(pomodorini fr-cetrioli fr-lattuga fr-cavolo-cappuccio), do: assert(fits.(id), id)
    for id <- ~w(fr-broccoli fr-verza), do: refute(fits.(id), id)
  end
end
