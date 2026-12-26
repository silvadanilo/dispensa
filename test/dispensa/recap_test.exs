defmodule Dispensa.RecapTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Balance, Discovery, Extras, Kitchen, Kitchens, Plan, Recap}
  alias DispensaWeb.Board

  # A week across the change of the year: Monday 28 December to 3 January.
  @monday ~D[2026-12-28]
  @sunday ~D[2027-01-03]

  setup do
    owner = Ecto.Adapters.SQL.Sandbox.start_owner!(Dispensa.Repo, shared: false)
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(owner) end)
    %{foods: Discovery.current().foods, recipes: Kitchen.catalog("recipes")}
  end

  defp kitchen,
    do:
      Kitchen.initial()
      |> Kitchens.planned(%{}, ~D[2026-12-01])
      |> Kitchens.with_menu(@monday)

  defp log(body, date, slots \\ Kitchen.slots()) do
    for slot <- slots, reduce: body do
      body ->
        key = Kitchen.key({Date.day_of_week(date) - 1, slot})
        put_in(body, ["weeks", Kitchen.week_id(date), "meals", key, "done"], true)
    end
  end

  defp logged(body, offsets), do: Enum.reduce(offsets, body, &log(&2, Date.add(@monday, &1)))

  defp mode(body, date, slot, value) do
    week = Kitchen.week_id(date)
    key = Kitchen.key({Date.day_of_week(date) - 1, slot})
    meals = Map.delete(body["weeks"][week]["meals"], key)

    body
    |> put_in(["weeks", week, "meals"], meals)
    |> put_in(["weeks", week, "modes", key], value)
  end

  defp recap(c, body, today \\ @sunday, monday \\ @monday),
    do: Recap.week(body, c.foods, Map.merge(c.recipes, body["recipes"]), monday, today)

  defp states(r), do: Enum.map(r.days, & &1.state)

  # A target that the four meals of the test menu meet exactly.
  defp on_target(c, body) do
    kcal = Balance.day(log(body, @monday), c.foods, c.recipes, @monday).totals.kcal

    body
    |> put_in(["targets", "kcal"], round(kcal))
    |> put_in(["targets", "protein"], 10)
    |> put_in(["targets", "fiber"], 1)
    |> put_in(["plan", "days"], nil)
  end

  test "a complete week across the year", c do
    body = on_target(c, kitchen()) |> logged(0..6)
    r = recap(c, body)

    assert r.sunday == @sunday
    assert states(r) == List.duplicate(:full, 7)
    assert {r.full, r.near} == {7, 7}
    assert r.average.days == 7
    assert r.dishes == 2
    assert r.new_dishes == nil
    assert r.advice == nil
    assert r.spent == nil
    assert DispensaWeb.RecapParts.range(@monday, @sunday) == "28 dicembre 2026 - 3 gennaio"
  end

  test "partial, empty and future days of a week still going", c do
    body = kitchen() |> logged([0]) |> log(Date.add(@monday, 1), ["lunch"])
    r = recap(c, body, Date.add(@monday, 3))

    assert r.current?
    assert states(r) == [:full, :partial, :empty, :empty, :future, :future, :future]
    [_, partial, empty | _] = r.days
    assert Enum.map(partial.missing, & &1.slot) == ~w(breakfast snack dinner)
    assert partial.kcal > 0
    assert partial.near? == nil
    assert length(empty.missing) == 4
    assert r.average.days == 1
  end

  test "an empty week", c do
    r = recap(c, kitchen())
    refute r.logged?
    assert {r.full, r.average, r.advice, r.dishes, r.weight} == {0, nil, nil, 0, nil}
  end

  test "a meal out with nothing written leaves the energy unknown", c do
    body = kitchen() |> mode(@monday, "dinner", "out")
    body = log(body, @monday, ~w(breakfast lunch snack))
    body = Enum.reduce(Kitchen.slots(), body, &mode(&2, Date.add(@monday, 1), &1, "out"))
    [first, second | _] = recap(c, body).days

    assert first.state == :partial
    assert [%{slot: "dinner", out?: true}] = first.missing
    assert {second.state, second.logged?, second.kcal} == {:partial, false, 0}
  end

  test "a skipped meal does not make the day partial", c do
    body = kitchen() |> mode(@monday, "snack", "skip")
    body = log(body, @monday, ~w(breakfast lunch dinner))
    assert [%{state: :full, missing: []} | _] = recap(c, body).days
  end

  test "each day has its own target", c do
    days = [2000, 2100, 2200, 2300, 2400, 2500, 2600]
    body = put_in(kitchen(), ["plan", "days"], days)
    r = recap(c, body)

    assert Enum.map(r.days, & &1.target) == days
    assert Plan.target(body, @sunday).kcal == 2600
    assert Board.target(body, @sunday) == Plan.target(body, @sunday)
  end

  test "the figures are those of Oggi and Andamento", c do
    body = kitchen() |> logged([0, 1, 2, 4, 6]) |> log(Date.add(@monday, 3), ["lunch"])

    {:ok, body} =
      {:ok, Extras.add(body, Date.add(@monday, 2), [%{"name" => "Gelato", "kcal" => 280}])}

    r = recap(c, body)
    andamento = Balance.intake(body, c.foods, c.recipes, @sunday, 7)

    for key <- ~w(kcal protein fiber salt days)a,
        do: assert_in_delta(r.average[key], andamento[key], 0.001)

    assigns = %{body: body, foods: c.foods, recipes: Map.merge(c.recipes, body["recipes"])}

    for day <- r.days do
      oggi = Board.day(assigns, day.date)
      assert_in_delta day.kcal, oggi.eaten.kcal, 0.001
      assert_in_delta day.protein, oggi.eaten.protein, 0.001
      assert day.target == oggi.target.kcal
    end

    assert r.extras == %{count: 1, kcal: 280}
    assert Enum.at(r.days, 2).extras_kcal == 280
  end

  test "new dishes are counted against the earlier diary", c do
    body = kitchen() |> Kitchens.with_menu(@monday) |> logged(0..1)
    before = Date.add(@monday, -1)
    body = log(body, before, ["lunch"])
    assert %{dishes: 2, new_dishes: 1} = recap(c, body)
  end

  test "the weight needs enough measures", c do
    weigh = fn body, days ->
      progress =
        for i <- days, into: %{} do
          {Date.to_iso8601(Date.add(@sunday, -i)), %{"weight" => 80.0 + i / 14}}
        end

      Map.put(body, "progress", progress)
    end

    assert recap(c, weigh.(kitchen(), 0..3)).weight == nil
    assert_in_delta recap(c, weigh.(kitchen(), 0..27)).weight, -6 / 14, 0.02
  end

  test "money comes from the receipts of the week", c do
    receipt = fn date, cents ->
      %{
        "receipt" => %{
          "currency" => "EUR",
          "date" => date,
          "total_cents" => cents,
          "lines" => []
        },
        "links" => %{},
        "for_others" => %{},
        "price_basis" => %{}
      }
    end

    body =
      Map.put(kitchen(), "imports", %{
        "a" => receipt.("2026-12-29", 1250),
        "b" => receipt.("2026-12-20", 900)
      })

    assert recap(c, body).spent == 1250
  end

  describe "the advice" do
    test "protein under the target comes first, with the lowest day", c do
      body = on_target(c, kitchen()) |> logged(0..6) |> put_in(["targets", "protein"], 999)
      assert {:protein, %{days: 7, target: 999.0, lowest: %Date{}}} = recap(c, body).advice
    end

    test "nothing is said from two days", c do
      body = on_target(c, kitchen()) |> logged(0..1) |> put_in(["targets", "protein"], 999)
      assert recap(c, body, Date.add(@monday, 1)).advice == nil
    end

    test "fibre under the target, unless extras hide much of it", c do
      body = on_target(c, kitchen()) |> logged(0..6) |> put_in(["targets", "fiber"], 999)
      assert {:fiber, %{target: 999.0}} = recap(c, body).advice

      body =
        Enum.reduce(0..6, body, fn i, body ->
          Extras.add(body, Date.add(@monday, i), [%{"name" => "Pizza", "kcal" => 1500}])
        end)

      assert recap(c, body).advice == nil
    end

    test "the same meal missing twice", c do
      body = on_target(c, kitchen()) |> logged([0, 1, 2])
      body = log(body, Date.add(@monday, 3), ~w(breakfast lunch snack))
      body = log(body, Date.add(@monday, 4), ~w(breakfast lunch snack))
      assert {:meal, %{slot: "dinner", out: 0, dates: [_, _]} = f} = recap(c, body).advice

      assert DispensaWeb.RecapParts.advice_text({:meal, f}) =~
               "La cena non è stata segnata 2 volte (giovedì, venerdì)"
    end

    test "a meal out already in the usual week asks for nothing", c do
      body = on_target(c, kitchen()) |> logged(0..6)
      body = Enum.reduce([3, 4], body, &mode(&2, Date.add(@monday, &1), "dinner", "out"))
      assert {:meal, %{out: 2}} = recap(c, body).advice

      body =
        body
        |> put_in(["weekly_modes", "3-dinner"], "out")
        |> put_in(["weekly_modes", "4-dinner"], "out")

      assert recap(c, body).advice == nil
    end

    test "a dish with a good vote is worth repeating, and salt is never advice", c do
      body = on_target(c, kitchen()) |> put_in(["targets", "salt"], 0.1) |> logged(0..6)
      assert recap(c, body).advice == nil

      key = Kitchen.key({0, "lunch"})
      id = body["weeks"][Kitchen.week_id(@monday)]["meals"][key]["id"]
      body = put_in(body, ["recipe_ratings", id], 5)
      r = recap(c, body)
      assert r.best.vote == 5
      assert {:repeat, %{id: ^id}} = r.advice
    end
  end

  test "the latest week is this one only with three full days", c do
    body = kitchen() |> Kitchens.with_menu(Date.add(@monday, -7))
    today = Date.add(@monday, 2)
    latest = &Recap.latest(&1, c.foods, Map.merge(c.recipes, &1["recipes"]), today)

    assert latest.(body) == nil
    assert latest.(logged(body, [0, 1])) == nil
    assert latest.(logged(body, [-3])).monday == Date.add(@monday, -7)
    assert latest.(logged(body, [-3, 0, 1, 2])).monday == @monday
  end
end
