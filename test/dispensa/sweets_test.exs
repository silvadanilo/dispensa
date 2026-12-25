defmodule Dispensa.SweetsTest do
  @moduledoc "How often a sweet, when, and how much of a week is new."
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Kitchen, Kitchens, Novelty, Planner, Sweets}

  @today ~D[2027-01-11]
  @week "2027-01-11"
  @next "2027-01-18"

  setup_all do
    %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
  end

  setup do: Ecto.Adapters.SQL.Sandbox.checkout(Dispensa.Repo)

  defp kitchen(more \\ %{}),
    do: Kitchen.initial() |> Kitchens.planned(%{}, @today) |> Map.merge(more)

  defp composed(body, c, seed \\ 3, week \\ @week) do
    body
    |> put_in(["weeks", week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})
    |> Kitchen.fill_missing(week, c.foods, c.recipes, Date.from_iso8601!(week))
  end

  defp snacks(body, c, week \\ @week) do
    known = Map.merge(c.recipes, body["recipes"])

    for {key, meal} <- Kitchen.meals(body, week), String.ends_with?(key, "-snack") do
      {key, meal, Sweets.kind(Kitchen.recipe(meal, known), Kitchen.items(meal, known), c.foods)}
    end
  end

  defp count(body, c), do: Enum.count(snacks(body, c), &elem(&1, 2))

  defp food(c, role),
    do: Enum.find_value(c.foods, fn {id, f} -> Bands.info(f).role == role && id end)

  test "what is sweet is read from the foods", c do
    kind = fn roles, steps ->
      items = Map.new(roles, &{food(c, &1), 50})
      Sweets.kind(%{"steps" => steps}, items, c.foods)
    end

    assert kind.([:plant_dessert], []) == :packet
    assert kind.([:cookies, :yogurt], []) == :packet
    assert kind.([:chocolate, :banana], ["Mangia il cioccolato con la banana."]) == :packet
    assert kind.([:chocolate, :silken], ["Sciogli il cioccolato e frullalo."]) == :home
    assert kind.([:silken, :cocoa], ["Frulla tutto."]) == :home
    assert kind.([:yogurt, :banana], []) == nil
    assert kind.([:bread, :compote], []) == nil
    assert kind.([:crackers, :hummus], []) == nil
  end

  test "the choice is read with care" do
    assert Sweets.get(%{}) == nil
    assert Sweets.get(%{"sweets" => %{"days" => "9"}}) == nil
    body = Sweets.put(%{}, %{"days" => "3-4"})
    assert Sweets.get(body) == %{"days" => "3-4", "place" => "snack", "made" => "any"}
    assert Sweets.put(%{}, %{"place" => "dinner"}) == %{}
    body = Sweets.put(body, %{"place" => "dinner"})
    assert Sweets.after_dinner?(body)
    refute Sweets.after_dinner?(Sweets.put(body, %{"days" => "0"}))
    assert Sweets.put(body, %{"days" => ""}) == %{}
  end

  test "the week moves towards the frequency", c do
    assert kitchen(%{"sweets" => %{"days" => "0"}}) |> composed(c) |> count(c) == 0
    some = kitchen(%{"sweets" => %{"days" => "3-4"}}) |> composed(c) |> count(c)
    assert some in 2..5
    assert kitchen(%{"sweets" => %{"days" => "5-7"}}) |> composed(c) |> count(c) >= 4
  end

  test "new sweets go after dinner, and a place given by hand stays", c do
    sweets = %{"days" => "3-4", "place" => "dinner", "made" => "home"}
    body = kitchen(%{"sweets" => sweets}) |> composed(c)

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

  describe "novelty" do
    defp logged(c) do
      body = composed(kitchen(), c)

      Enum.reduce(Map.keys(Kitchen.meals(body, @week)), body, fn key, body ->
        Kitchen.toggle_done(body, @week, key, Map.merge(c.recipes, body["recipes"]))
      end)
    end

    defp shares(body, c) do
      meter =
        Novelty.prepare(Map.put(body, "novelty", "usual"), c.recipes, c.foods, ~D[2027-01-18])

      known = Map.merge(c.recipes, body["recipes"])

      for {key, meal} <- Kitchen.meals(body, @next) do
        slot = key |> String.split("-") |> List.last()
        items = Kitchen.items(meal, known)
        Novelty.class(meter, Kitchen.recipe(meal, known), items, c.foods, slot)
      end
      |> Enum.frequencies()
    end

    test "without a choice, or without a history, nothing changes", c do
      assert Novelty.prepare(kitchen(), c.recipes, c.foods, @today) == nil
      new = kitchen(%{"novelty" => "usual"})
      assert Novelty.prepare(new, c.recipes, c.foods, @today) == nil
      assert composed(new, c)["weeks"] == composed(kitchen(), c)["weeks"]
      assert Novelty.get(%{"novelty" => "tanto"}) == nil
      assert Novelty.put(%{"novelty" => "few"}, "") == %{}
    end

    test "the levels change how far the week goes, and not what it is worth", c do
      body = logged(c)
      week = fn level -> body |> Novelty.put(level) |> composed(c, 5, @next) end

      energy = fn body ->
        known = Map.merge(c.recipes, body["recipes"])

        for {_, meal} <- Kitchen.meals(body, @next), reduce: 0 do
          sum -> sum + Planner.totals(c.foods, Kitchen.items(meal, known)).kcal
        end
      end

      none = week.("none")
      usual = week.("usual")
      assert shares(none, c)[:familiar] > shares(usual, c)[:familiar]
      assert Map.get(shares(usual, c), :variant, 0) >= 3
      assert_in_delta energy.(none), energy.(usual), 0.08 * energy.(usual)
    end
  end
end
