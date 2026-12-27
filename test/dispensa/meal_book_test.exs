defmodule Dispensa.MealBookTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Extras, Happened, Kitchen, Kitchens, MealBook}
  alias DispensaWeb.MealPreview

  @today ~D[2026-12-01]
  @food Kitchens.food("my-test")
  @foods %{"my-test" => @food}
  @row %{"name" => "Snack", "amount" => "1", "kcal" => 120, "source" => "scritto da te"}

  test "old unassigned entries stay separate while old replacements share a meal" do
    rows =
      for {id, slot} <- [{"a", nil}, {"b", nil}, {"c", "dinner"}, {"d", "dinner"}],
          do: Map.merge(@row, %{"id" => id, "slot" => slot})

    body = Map.put(Kitchen.initial(), "extras", %{Date.to_iso8601(@today) => rows})
    assert %{"rows" => [%{"id" => "a"}]} = MealBook.logged(body, @today, "a")
    assert %{"rows" => [%{"id" => "c"}, %{"id" => "d"}]} = MealBook.logged(body, @today, "d")
    refute MealBook.logged(Kitchen.initial(), @today, "a")
  end

  test "distinct additions from the same day and deduplicated portions, newest first" do
    other = Map.put(@row, "name", "Birra")

    body =
      Kitchen.initial()
      |> Extras.add(Date.add(@today, -1), [@row, other])
      |> Extras.add(@today, [@row])
      |> Extras.add(@today, [other, @row])

    assert [%{"name" => "Birra, Snack"} = both, %{"name" => "Snack"}] =
             MealBook.recent(body, @today, %{}, %{})

    fav = MealBook.save_favourite(body, both["rows"], nil, "Pasto")
    assert [%{"rows" => rows}] = MealBook.favourites(fav)
    assert rows == [other, @row]
    assert MealBook.save_favourite(fav, rows, nil, "Pasto") == fav
    assert MealBook.recent(Kitchen.initial(), @today, %{}, %{}) == []
  end

  test "saved estimates keep units, doses, included ingredients and bounds through JSON" do
    base =
      Happened.common()
      |> Enum.find(&(&1["name"] == "Pizza margherita"))
      |> Happened.common_serving()

    item = %{base | factor: 1.5}
    row = item |> Happened.entry() |> Jason.encode!() |> Jason.decode!()
    restored = MealBook.restore(row, %{})
    assert Happened.values(restored) == Happened.values(item)
    assert restored.includes == base.includes
    assert restored.serving_size == base.serving_size
    assert restored.factor == 1.5
    assert MealPreview.units(restored, nil) == MealPreview.units(item, nil)
  end

  test "a missing or outside product never spends stock or substitutes another label" do
    row = Happened.entry(Happened.from_label(@food, nil, 70))
    assert %{unavailable: true, food: nil} = missing = MealBook.restore(row, %{})
    assert Happened.values(missing)["kcal"] == 70
    outside = row |> Map.drop(~w(food qty)) |> Map.put("product_id", "my-test")
    assert %{product_id: "my-test", food: nil} = MealBook.restore(outside, @foods)
  end

  test "an edit after replenishing stock only deducts the original debit plus any extra" do
    item = Happened.from_label(@food, nil, 250)

    body =
      Kitchen.initial()
      |> put_in(["stock", "my-test"], 100)
      |> Extras.add(@today, [Happened.entry(item)])

    [row] = Extras.on(body, @today)
    assert row["used"] == 100
    recall = {:edit, MealBook.logged(body, @today, row["id"])}
    restored = body |> put_in(["stock", "my-test"], 500) |> MealBook.before(recall)

    for {factor, left} <- [{1, 500}, {1.5, 375}, {0.2, 550}] do
      items =
        MealBook.debits([Map.merge(item, %{factor: factor, n: -1, take_stock: true})], recall)

      assert MealPreview.stock(items, restored)[-1] == {600, left}
      assert {:ok, logged, _} = Happened.apply(restored, items, %{date: @today, slot: nil})
      assert logged["stock"]["my-test"] == left
    end
  end
end
