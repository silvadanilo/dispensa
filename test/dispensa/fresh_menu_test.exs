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
    # The seed of the week after is seven more.
    weeks = for seed <- [0, 7, 14, 21], do: kitchen() |> composed(c, seed) |> used(c)
    found = for id <- @rich, Enum.any?(weeks, &(id in &1)), do: id

    assert "fr-avocado" in found
    assert length(found) >= 2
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
