defmodule Dispensa.SweetsPlacementTest do
  @moduledoc "Refilling and moving sweets in a week of curated products."
  use ExUnit.Case, async: true
  import Dispensa.SweetsFixtures
  alias Dispensa.Kitchen

  @today ~D[2027-01-11]
  @week "2027-01-11"

  setup_all do: curated() |> with_week()
  setup do: Ecto.Adapters.SQL.Sandbox.checkout(Dispensa.Repo)

  test "a single meal to fill counts the sweets that stay", c do
    body = c.usual_week
    days = for day <- 0..6, do: "#{day}-snack"
    none = again(Map.put(body, "sweets", %{"days" => "0"}), c, @week, days, [1])
    for {key, next} <- none, do: refute(List.keyfind(snacks(next, c), key, 0) |> elem(2))

    # The most of a week is there already: the next one is something else. A draw in
    # ten or so has no sweet at all: take the first one that has them.
    asked = kitchen(%{"sweets" => %{"days" => "1-2"}})
    full = Enum.find_value(1..4, &with_sweets(asked, c, &1))
    assert count(full, c) in 1..2
    plain = for {key, _, nil} <- snacks(full, c), do: key
    for {_, next} <- again(full, c, @week, plain, [1]), do: assert(count(next, c) <= 2)

    # On the last day of the week as well.
    sunday = ~D[2027-01-17]
    late = put_in(kitchen(%{"sweets" => %{"days" => "0"}}), ["weeks", @week], %{"meals" => %{}})
    late = put_in(late, ["weeks", @week, "seed"], 3) |> put_in(["weeks", @week, "modes"], %{})
    late = Kitchen.fill_missing(late, @week, c.foods, c.recipes, sunday)
    assert [{"6-snack", _, nil}] = snacks(late, c)
  end

  defp with_sweets(body, c, seed) do
    week = composed(body, c, seed)
    if count(week, c) > 0, do: week
  end

  test "new sweets go after dinner, and a place given by hand stays", c do
    sweets = %{"days" => "3-4", "place" => "dinner", "made" => "home"}
    asked = kitchen(%{"sweets" => sweets})
    body = Enum.find_value(1..4, &with_sweets(asked, c, &1))

    for {_, meal, kind} <- snacks(body, c),
        do: assert(Kitchen.after_dinner?(meal) == (kind != nil))

    {key, _, _} = Enum.find(snacks(body, c), &elem(&1, 2))
    {:ok, body} = Kitchen.after_dinner(body, @week, key, false, @today)
    refute Kitchen.after_dinner?(Kitchen.meals(body, @week)[key])

    again =
      body |> Kitchen.restart(@today) |> Kitchen.fill_missing(@week, c.foods, c.recipes, @today)

    refute Kitchen.after_dinner?(Kitchen.meals(again, @week)[key])

    # Without the choice the places it gave are gone, the ones of the person are not.
    {plain, _, _} =
      Enum.find(snacks(again, c), fn {k, m, _} -> k != key and !m["after_dinner"] end)

    {:ok, moved} = Kitchen.after_dinner(again, @week, plain, true, @today)

    back =
      moved
      |> Map.delete("sweets")
      |> Kitchen.restart(@today)
      |> Kitchen.fill_missing(@week, c.foods, c.recipes, @today)

    late = for {k, m, _} <- snacks(back, c), Kitchen.after_dinner?(m), do: k
    assert late == [plain]
  end

  test "an exchange leaves no trace of the usual place", c do
    body = kitchen(%{"sweets" => %{"days" => "5-7", "place" => "dinner"}}) |> composed(c)
    {:ok, body} = Kitchen.exchange(body, {@today, "snack"}, {~D[2027-01-12], "snack"})
    for key <- ~w(0-snack 1-snack), do: refute(Kitchen.meals(body, @week)[key]["by_taste"])
  end
end
