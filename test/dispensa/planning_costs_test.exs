defmodule Dispensa.PlanningCostsTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Costs, Kitchen}

  @week "2025-01-06"
  @monday ~D[2025-01-06]
  @foods Map.new(~w(a b unknown fixed), fn id ->
           {id,
            %{
              "id" => id,
              "name" => id,
              "unit" => "g",
              "pack" => 250,
              "store" => "Base",
              "kcal" => 240,
              "protein" => 13,
              "carbs" => 29,
              "fat" => 8
            }}
         end)
  @recipes Map.new(Map.keys(@foods), fn id ->
             {id,
              %{
                "id" => id,
                "items" => %{id => 250},
                "mode" => "express",
                "slots" => if(id == "fixed", do: [], else: ["breakfast"])
              }}
           end)

  defp sample do
    pinned =
      Map.new(1..6, fn day ->
        {"#{day}-breakfast", %{"id" => "fixed", "pin" => true, "done" => day == 6}}
      end)

    body =
      Kitchen.initial()
      |> Map.put("weeks", %{@week => %{"meals" => pinned, "seed" => 1, "modes" => %{}}})
      |> Map.put("imports", %{
        "a" => %{
          "receipt" => %{
            "currency" => "EUR",
            "date" => @week,
            "total_cents" => 1650,
            "lines" => [
              %{"key" => "x", "paid_cents" => 1500, "packages" => 1},
              %{"key" => "y", "paid_cents" => 150, "packages" => 1}
            ]
          },
          "links" => %{"x" => "a", "y" => "b"},
          "price_basis" => %{
            "x" => %{"unit" => "g", "pack" => 250},
            "y" => %{"unit" => "g", "pack" => 250}
          }
        }
      })

    {body, pinned}
  end

  defp pick(body, day \\ @monday, slot \\ "0-breakfast") do
    {:ok, planned} = Kitchen.generate(body, @week, @foods, @recipes, :all, day)
    meals = Kitchen.meals(planned, @week)
    assert Map.delete(meals, slot) == Kitchen.meals(body, @week)
    assert planned["stock"] == body["stock"]
    meals[slot]["id"]
  end

  test "a tight budget rewards a lower known price but unknown is not a free alternative" do
    {body, _} = sample()
    {:ok, b} = Costs.set_budget(body, "18.00")
    assert Costs.planning(b, @foods, @week, @monday).remaining == 150
    assert pick(b) == "b"
    assert pick(put_in(b, ["ratings", "b"], 1)) != "b"
    assert pick(put_in(b, ["stock", "a"], 250)) == "a"
    assert pick(b, nil) == pick(body, nil)
    assert Costs.planning(b, @foods, @week, ~D[2025-01-13]) == %{}
  end

  test "a verified near expiry can break a tie, while expired or stale counts get no priority" do
    {body, _} = sample()
    body = Map.put(body, "stock", %{"a" => 250, "b" => 250})
    change = %{"after" => 250, "unit" => "g", "expiry" => @week}
    b = put_in(body, ["imports", "a", "changes"], %{"a" => change})
    assert pick(b) == "a"
    # On Tuesday a Monday gap is in the past. Check expiry on a slot
    # the planner may still edit and keep the historical gap empty.
    tuesday = update_in(b, ["weeks", @week, "meals"], &Map.delete(&1, "1-breakfast"))

    assert {:ok, planned} =
             Kitchen.generate(tuesday, @week, @foods, @recipes, :all, ~D[2025-01-07])

    refute Kitchen.meals(planned, @week)["0-breakfast"]
    assert Kitchen.meals(planned, @week)["1-breakfast"]["id"] == "b"

    # On Tuesday Monday's expiry has passed. The gap moves to a day still open to planning.
    with_history =
      update_in(b, ["weeks", @week, "meals"], fn meals ->
        {breakfast, rest} = Map.pop!(meals, "1-breakfast")
        Map.put(rest, "0-breakfast", breakfast)
      end)

    assert pick(with_history, ~D[2025-01-07], "1-breakfast") == "b"
    assert pick(put_in(b, ["imports", "a", "changes", "a", "expiry"], "2025-01-05")) == "b"

    for stale <- [
          put_in(b, ["stock", "a"], 200),
          put_in(b, ["imports", "a", "changes", "a", "undone"], true),
          put_in(b, ["imports", "other"], %{"changes" => %{"a" => change}})
        ] do
      assert Costs.planning(stale, @foods, @week, @monday).expiries == %{}
    end
  end
end
