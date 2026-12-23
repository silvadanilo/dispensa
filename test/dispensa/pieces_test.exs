defmodule Dispensa.PiecesTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Bands, Kitchen, Kitchens, Pairings, Pieces}

  setup_all do
    foods = Kitchen.catalog("catalog")
    %{kitchen: %{body: Kitchens.planned(Kitchen.initial()), foods: foods, minutes: 30, month: 12}}
  end

  # The families that a pairing excludes from the same plate.
  defp clashes(kitchen, items, ids) do
    table = Pairings.table()
    family = &Bands.info(kitchen.foods[&1]).family

    for id <- ids,
        other <- Map.keys(items),
        family.(id) && family.(other),
        Pairings.score(table, family.(id), family.(other)) <= -2,
        do: {id, other}
  end

  test "changing a piece checks again the choices of the others", %{kitchen: kitchen} do
    items = %{"tofu-affumicato" => 180, "broccoli" => 200, "riso" => 80}
    rest = &Map.delete(&1, "riso")
    proteins = Pieces.choices(kitchen, items, "tofu-affumicato")
    bases = Pieces.choices(kitchen, items, "riso")
    assert hd(bases) == "riso" and length(bases) > 5
    assert clashes(kitchen, rest.(items), bases -- ["riso"]) == []

    # At least one other protein does not go with everything that was offered.
    changed =
      for new <- proteins -- ["tofu-affumicato"],
          items = Pieces.replace(kitchen, items, "tofu-affumicato", new),
          lost = clashes(kitchen, rest.(items), bases -- ["riso"]),
          lost != [],
          do: {items, Enum.map(lost, &elem(&1, 0))}

    assert changed != []

    for {items, lost} <- changed do
      left = Pieces.choices(kitchen, items, "riso", bases)
      assert clashes(kitchen, rest.(items), left -- ["riso"]) == []
      assert lost -- left == lost
      # What still goes well keeps its order, and new choices come after.
      kept = Enum.filter(bases, &(&1 in left))
      assert List.starts_with?(left, kept)
      assert left == Enum.uniq(left) and length(left) <= length(bases) + length(lost)
    end
  end

  test "looking through the same piece never moves the list", %{kitchen: kitchen} do
    items = %{"tofu-affumicato" => 180, "broccoli" => 200, "riso" => 80}
    list = Pieces.choices(kitchen, items, "riso")

    for new <- list do
      items = Pieces.replace(kitchen, items, "riso", new)
      assert Pieces.choices(kitchen, items, new, list) == list
    end
  end
end
