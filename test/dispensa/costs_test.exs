defmodule Dispensa.CostsTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Costs, Imports, Kitchen}

  @food %{
    "id" => "x",
    "name" => "Piselli",
    "unit" => "g",
    "pack" => 400,
    "protein" => 5,
    "store" => "Base"
  }
  @meals %{
    "0-lunch" => %{"items" => %{"x" => 100}, "done" => true},
    "1-dinner" => %{"items" => %{"x" => 650}},
    "2-lunch" => %{"items" => %{"x" => 300}, "done" => true}
  }
  @monday ~D[2025-01-06]

  defp kitchen do
    Kitchen.initial()
    |> Map.put("weeks", %{"2025-01-06" => %{"meals" => @meals}})
    |> Map.put("stock", %{"x" => 180})
  end

  defp buy(body, ref, date, paid, packs, opts \\ []) do
    row = %{
      key: "q",
      product: Map.merge(%{"name" => "Piselli"}, opts[:product] || %{}),
      match: :likely,
      lines: []
    }

    doc = %{
      "receipt" => %{
        "currency" => "EUR",
        "total_cents" => paid + 13,
        "lines" => [
          %{
            "key" => "q",
            "paid_cents" => paid,
            "gross_cents" => paid + 20,
            "discount_cents" => 20,
            "packages" => packs
          },
          %{"key" => nil, "paid_cents" => 13, "gross_cents" => 13, "discount_cents" => 0}
        ]
      }
    }

    {:ok, body} = Imports.record(body, ref, doc, [row], "", date, true)

    {:ok, body} =
      Imports.link(
        body,
        ref,
        row,
        opts[:food] || @food,
        "",
        false,
        Keyword.get(opts, :confirm, true)
      )

    body
  end

  defp costs(body, food \\ @food) do
    shopping = Kitchen.shopping(@meals, %{}, %{"x" => food}, body["stock"])
    Costs.summary(body, %{"x" => food}, %{}, @monday, 0, "week", shopping)
  end

  test "planning compares receipt prices without enabling a budget" do
    body = kitchen() |> buy("a", "2025-01-06", 200, 2)
    hints = Costs.planning(body, %{"x" => @food}, "2025-01-06", @monday)
    assert hints.unit_prices["x"].per_unit == 250
    refute Map.has_key?(hints, :remaining)
    refute Map.has_key?(hints, :prices)
  end

  test "discounted price is weighted across purchases and spent is dated, consumption is not counted twice" do
    b =
      kitchen()
      |> buy("a", "2025-01-08", 300, 2)
      |> buy("b", nil, 240, 1)
      |> buy("c", "2025-01-13", 800, 1)

    {:ok, b} = Costs.set_budget(b, "5,5")
    s = costs(b)
    assert s.spent == 313
    assert s.undated == 1
    assert s.prices["x"].per_unit == 450
    assert s.prices["x"].protein == 270
    assert s.prices["x"].unit == "kg"
    assert s.consumed == %{cents: 180, missing: 0}
    assert s.needed == %{cents: 360, missing: 0}
    assert s.balance == -123
    today = Costs.summary(b, %{"x" => @food}, %{}, @monday, 0, "today", [])
    assert today.consumed.cents == 45
    assert today.needed.cents == 0
    assert today.balance == s.balance
    assert costs(kitchen()).prices == %{}
  end

  test "confirmed expiry splits pantry use from new purchases in any order and shopping range" do
    meals = [
      {"0-breakfast", %{"items" => %{"x" => 100}, "done" => true}},
      {"1-lunch", %{"items" => %{"x" => 140}}},
      {"2-dinner", %{"items" => %{"x" => 260}, "pin" => true}},
      {"6-lunch", %{"items" => %{"x" => 150}}}
    ]

    b = kitchen() |> buy("a", "2025-01-06", 200, 1)
    {:ok, b} = Costs.set_budget(b, "10")
    change = %{"expiry" => "2025-01-07", "after" => 180, "unit" => "g"}
    foods = %{"x" => @food}
    week = "2025-01-06"

    b =
      b
      |> put_in(["weeks", week, "meals"], Map.new(meals))
      |> put_in(["imports", "a", "changes"], %{"x" => change})

    hints = Costs.planning(b, foods, week, @monday)
    list = fn rows -> Kitchen.shopping(rows, %{}, foods, b["stock"], [], hints) end
    assert [%{need: 410, buy: 800, packs: 2}] = list.(meals)
    assert list.(meals) == list.(Enum.reverse(meals))
    assert list.(Enum.take(meals, 2)) == []
    assert [%{need: 410}] = list.(Enum.drop(meals, 2))
    costs = Costs.summary(b, foods, %{}, @monday, 1, "today", [], hints)
    assert costs.needed.cents == 0
    assert costs.week.cents == 400
    assert costs.balance == 387

    # Once the stock has expired even the first unlogged meal needs a purchase.
    later = Costs.planning(b, foods, week, ~D[2025-01-08])
    assert [%{need: 550}] = Kitchen.shopping(meals, %{}, foods, b["stock"], [], later)
    assert [%{need: 370}] = Kitchen.shopping(meals, %{}, foods, b["stock"])
    assert b["stock"] == %{"x" => 180}
  end

  test "never invent a price for unknown, incompatible, unconfirmed or changed pack sizes" do
    for opts <- [
          [confirm: false],
          [product: %{"net_g" => 700, "drained_g" => 400}],
          [product: %{"receipt_g" => 399}],
          [product: %{"label_review_required" => true}],
          [food: %{@food | "unit" => "ml"}],
          [food: %{@food | "pack" => 200}]
        ] do
      s = kitchen() |> buy("a", nil, 230, 1, opts) |> costs()
      assert s.needed == %{cents: nil, missing: 1}
      assert s.prices == %{}
    end

    assert %{} == (kitchen() |> buy("a", nil, 200, nil) |> costs()).prices
  end

  test "purchases for others do not consume the weekly budget or inform personal prices" do
    b = kitchen() |> buy("a", "2025-01-08", 300, 2)
    {:ok, b} = Costs.set_budget(b, "5")
    receipt = Imports.entry(b, "a")["receipt"]
    assert {:error, _} = Imports.set_others(b, "a", %{"missing" => true})
    assert {:ok, split} = Imports.set_others(b, "a", %{"q" => true})
    assert Imports.entry(split, "a")["receipt"] == receipt
    assert Imports.personal_links(Imports.entry(split, "a")) == %{}
    s = costs(split)
    assert s.spent == 13
    assert s.prices == %{}
    assert Costs.planning(split, %{"x" => @food}, "2025-01-06", @monday).remaining == 487
    {:ok, restored} = Imports.set_others(split, "a", %{})
    assert costs(restored) == costs(b)
  end

  test "volume stays in litres, zero price is known, protein prices require a usable basis" do
    food = %{@food | "unit" => "ml", "protein" => 0}
    b = kitchen() |> buy("a", nil, 0, 1, food: food)
    assert %{per_unit: 0, unit: "l", protein: nil} = costs(b, food).prices["x"]
    assert costs(b, food).needed == %{cents: 0, missing: 0}

    assert %{protein: nil} =
             costs(b, Map.merge(food, %{"protein" => 1, "estimated" => true})).prices["x"]
  end

  test "budget is optional, accepts cents and preserves other kitchen data" do
    b = kitchen()
    assert {:ok, next} = Costs.set_budget(b, "10.05")
    assert Costs.euro(Costs.budget(next)) == "10,05 €"
    assert Costs.set_budget(next, "") == {:ok, b}

    for v <- ["1.234", "-2", "1e2", "3,2a", "999999", nil, %{}] do
      assert Costs.set_budget(b, v) == :error
    end

    assert Costs.euro(-540) == "-5,40 €"
    assert Costs.euro(-5) == "-0,05 €"
    assert {:ok, trimmed} = Costs.set_budget(b, " 12,50 ")
    assert Costs.budget(trimmed) == 1250
  end
end
