defmodule Dispensa.RebalanceTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Kitchen, Rebalance}

  # Monday to Sunday, with "today" on Wednesday.
  @week "2026-12-14"
  @today ~D[2026-12-16]
  @base %{"store" => "Shop", "unit" => "g"}
  @foods %{
    "big" => Map.merge(@base, %{"kcal" => 700, "protein" => 38, "carbs" => 85, "fat" => 23}),
    "light" => Map.merge(@base, %{"kcal" => 250, "protein" => 14, "carbs" => 30, "fat" => 8}),
    "cheese" => Map.merge(@base, %{"kcal" => 250, "protein" => 14, "carbs" => 30, "fat" => 8}),
    "feast" => Map.merge(@base, %{"kcal" => 1500, "protein" => 60, "carbs" => 180, "fat" => 60})
  }
  @names %{"big" => "Piatto ricco", "light" => "Piatto leggero", "feast" => "Pranzo fuori"}

  defp foods do
    @foods
    |> Map.new(fn {id, f} -> {id, Map.merge(f, %{"id" => id, "name" => @names[id] || id})} end)
    |> put_in(["cheese", "vegan"], false)
  end

  defp recipe(id, food, slots, mode \\ "instant") do
    %{
      "id" => id,
      "name" => "Ricetta #{id}",
      "slots" => slots,
      "mode" => mode,
      "items" => %{food => 100},
      "steps" => []
    }
  end

  defp recipes do
    rest = ~w(lunch snack dinner)

    Map.new(
      [
        recipe("rich", "big", ["breakfast" | rest]),
        recipe("small", "light", rest),
        recipe("dairy", "cheese", rest),
        recipe("out", "feast", [], "manual")
      ],
      &{&1["id"], &1}
    )
  end

  defp body(meals) do
    Kitchen.initial()
    |> Map.update!("targets", &Map.put(&1, "pizza", false))
    |> put_in(["weeks", @week], %{"meals" => meals, "seed" => 1, "modes" => %{}})
  end

  defp logged(id), do: %{"id" => id, "done" => true, "used" => %{}}

  defp after_feast(extra \\ %{}) do
    Map.merge(
      %{
        "2-breakfast" => logged("rich"),
        "2-lunch" => logged("out"),
        "2-snack" => %{"id" => "small"},
        "2-dinner" => %{"id" => "rich"},
        "1-dinner" => %{"id" => "rich"},
        "3-dinner" => %{"id" => "rich"}
      },
      extra
    )
    |> body()
  end

  defp propose(body, date \\ @today, home? \\ false),
    do: Rebalance.propose(body, date, foods(), recipes(), @today, home?)

  test "a large logged meal lightens only what is left of the day" do
    body = after_feast()
    assert {:ok, r} = propose(body)

    assert [%{slot: "dinner", before: before, after: later}] = r.rows
    assert before.name == "Ricetta rich"
    assert later.name == "Ricetta small"
    assert r.total.kcal < r.before.kcal

    old = Kitchen.meals(body, @week)
    assert Kitchen.meals(r.body, @week) == Map.put(old, "2-dinner", %{"id" => "small"})
    assert r.body["stock"] == body["stock"]
    assert Kitchen.meal_modes(r.body, @week) == Kitchen.meal_modes(body, @week)
  end

  test "pinned meals and meals before the last logged one are never requested" do
    pinned = after_feast(%{"2-dinner" => %{"id" => "rich", "pin" => true}})
    assert Rebalance.open_slots(pinned, @today, @today) == ["snack"]

    skipped = after_feast(%{"2-breakfast" => %{"id" => "rich"}})
    assert Rebalance.open_slots(skipped, @today, @today) == ~w(snack dinner)
    assert {:ok, r} = propose(skipped)
    assert r.assumed == ["breakfast"]
    assert Kitchen.meals(r.body, @week)["2-breakfast"] == %{"id" => "rich"}
  end

  test "past days, days without a log and finished days have nothing to change" do
    past = body(%{"1-lunch" => logged("out"), "1-dinner" => %{"id" => "rich"}})
    assert Rebalance.open_slots(past, ~D[2026-12-15], @today) == []
    assert propose(past, ~D[2026-12-15]) == {:error, :none}

    assert propose(body(%{"2-dinner" => %{"id" => "rich"}})) == {:error, :none}
    assert propose(after_feast(%{"2-dinner" => logged("rich")})) == {:error, :none}
  end

  test "a day already within tolerance is left alone" do
    targets = %{"kcal" => 1400, "protein" => 76, "carbs" => 170, "fat" => 46}
    body = body(%{"2-lunch" => logged("rich"), "2-dinner" => %{"id" => "rich"}})
    body = update_in(body["targets"], &Map.merge(&1, targets))

    assert Rebalance.propose(body, @today, foods(), recipes(), @today) == {:error, :balanced}
  end

  test "suggestions stay vegan and respect votes and cooking time" do
    for {field, id} <- [{"ratings", "light"}, {"recipe_ratings", "small"}] do
      assert propose(put_in(after_feast(), [field, id], 1)) == {:error, :unavailable}
    end

    cook = put_in(after_feast(), ["weeks", @week, "modes"], %{"2-dinner" => "cook"})
    assert propose(cook) == {:error, :unavailable}
  end

  test "home-only proposals need the pantry, and missing products are listed otherwise" do
    assert {:ok, %{rows: [%{missing: ["Piatto leggero"]}]}} = propose(after_feast())
    assert propose(after_feast(), @today, true) == {:error, :unavailable}

    stocked = put_in(after_feast(), ["stock", "light"], 200)
    assert {:ok, %{rows: [%{missing: []}], stock_only: true}} = propose(stocked, @today, true)
    # The unchanged snack uses the first portion.
    short = put_in(after_feast(), ["stock", "light"], 100)
    assert {:ok, %{rows: [%{missing: ["Piatto leggero"]}]}} = propose(short)
  end

  test "home-only meals never count on the same portion twice" do
    heavy = fn extra -> after_feast(Map.merge(%{"2-snack" => %{"id" => "rich"}}, extra)) end
    stocked = fn body, qty -> put_in(body, ["stock", "light"], qty) end
    slots = fn r -> Enum.map(r.rows, & &1.slot) end

    assert {:ok, both} = propose(stocked.(heavy.(%{}), 200), @today, true)
    assert slots.(both) == ~w(snack dinner)

    # One portion at home can replace one dish only.
    assert {:ok, one} = propose(stocked.(heavy.(%{}), 100), @today, true)
    assert [%{missing: []}] = one.rows

    # A pinned dinner has already claimed the only portion.
    pinned = heavy.(%{"2-dinner" => %{"id" => "small", "pin" => true}})
    assert propose(stocked.(pinned, 100), @today, true) == {:error, :unavailable}
    assert {:ok, free} = propose(stocked.(pinned, 200), @today, true)
    assert slots.(free) == ["snack"]
  end
end
