defmodule Dispensa.SweetsTest do
  @moduledoc "How often a sweet, when, and how much of a week is new."
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Kitchen, Kitchens, Novelty, Planner, Sweets}

  @today ~D[2027-01-11]
  @week "2027-01-11"
  @next "2027-01-18"

  setup_all do
    c = %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
    Map.put(c, :usual_week, composed(kitchen(), c))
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

    assert kind.([:chocolate, :banana], ["Servi con il cioccolato fondente a pezzetti."]) ==
             :packet

    assert kind.([:chocolate, :silken], ["Fondi il cioccolato."]) == :home
    assert kind.([:silken, :cocoa], ["Frulla tutto."]) == :home
    assert kind.([:yogurt, :banana], []) == nil
    assert kind.([:bread, :compote], []) == nil
    assert kind.([:crackers, :hummus], []) == nil
  end

  test "a solid product with cocoa in its name is sweet, a drink is not", c do
    kind = fn name, role ->
      id = Enum.find_value(c.foods, fn {id, f} -> f["name"] == name && id end)
      assert Bands.info(c.foods[id]).role == role
      Sweets.kind(%{"steps" => []}, %{id => 40}, c.foods)
    end

    assert kind.("Granola Dark extra cioccolato", :cereal) == :packet
    assert kind.("Riso soffiato al cacao", :puffed) == :packet
    assert kind.("Crema di nocciole e cacao all'arancia", :nut_spread) == :home
    assert kind.("Soia Protein al cioccolato", :choc_drink) == nil
    assert kind.("Proteine vegane in polvere al cioccolato", :protein_powder) == nil

    # A product of the person has only its name.
    for {name, kind} <- [
          {"Ceci al cioccolato", :packet},
          {"Bevanda di soia al cacao", nil},
          {"Yogurt di soia al cacao", nil},
          {"Ceci tostati", nil}
        ] do
      food = %{"id" => "mio", "name" => name, "ingredients" => "", "manual" => true}
      assert Sweets.kind(%{"steps" => []}, %{"mio" => 40}, %{"mio" => food}) == kind
    end

    for role <- ~w(cereal yogurt fruit banana)a, id = food(c, role) do
      plain = not (c.foods[id]["name"] =~ ~r/cacao|cioc|choc/iu)
      if plain, do: assert(Sweets.kind(%{"steps" => []}, %{id => 40}, c.foods) == nil)
    end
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

  # Each meal of the week composed again by itself, as after a «Mai».
  # Each one is a whole search: few seeds are enough.
  defp again(body, c, week, keys, seeds) do
    for key <- keys, seed <- seeds do
      {_, open} = pop_in(body, ["weeks", week, "meals", key])
      open = put_in(open, ["weeks", week, "seed"], 10 * seed)
      filled = Kitchen.fill_missing(open, week, c.foods, c.recipes, Date.from_iso8601!(week))
      assert Kitchen.meals(filled, week)[key]
      {key, filled}
    end
  end

  test "a single meal to fill counts the sweets that stay", c do
    body = c.usual_week
    days = for day <- 0..6, do: "#{day}-snack"
    none = again(Map.put(body, "sweets", %{"days" => "0"}), c, @week, days, [1])
    for {key, next} <- none, do: refute(List.keyfind(snacks(next, c), key, 0) |> elem(2))

    # The most of a week is there already: the next one is something else.
    full = kitchen(%{"sweets" => %{"days" => "1-2"}}) |> composed(c)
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
      body = c.usual_week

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
      assert composed(new, c)["weeks"] == c.usual_week["weeks"]
      assert Novelty.get(%{"novelty" => "tanto"}) == nil
      assert Novelty.put(%{"novelty" => "few"}, "") == %{}
    end

    test "a single meal to fill respects «Nessuna»", c do
      body = c |> logged() |> Novelty.put("none") |> composed(c, 5, @next)
      meter = Novelty.prepare(body, c.recipes, c.foods, ~D[2027-01-18])

      keys = ~w(0-breakfast 2-dinner 3-snack 5-lunch)

      classes =
        for {key, next} <- again(body, c, @next, keys, [1, 2]) do
          known = Map.merge(c.recipes, next["recipes"])
          meal = Kitchen.meals(next, @next)[key]
          slot = String.slice(key, 2..-1//1)
          items = Kitchen.items(meal, known)
          recipe = Kitchen.recipe(meal, known)
          Novelty.class(meter, recipe, items, c.foods, slot)
        end

      # It weighs the choice and is not a ban: over 72 draws a main meal in four is
      # not a known dish.
      assert Enum.count(classes, &(&1 == :familiar)) > length(classes) / 2
    end

    test "a diary begun this week is known from the next meal on", c do
      thursday = ~D[2027-01-14]
      known = &Map.merge(c.recipes, &1["recipes"])

      shops = %{"stores" => %{"preferred" => ["Lidl", "Esselunga"], "strict" => true}}

      begun = fn seed ->
        for day <- 0..2, slot <- Kitchen.slots(), reduce: composed(kitchen(shops), c, seed) do
          body -> Kitchen.toggle_done(body, @week, "#{day}-#{slot}", known.(body))
        end
      end

      refill = fn body ->
        body
        |> Kitchen.restart(thursday)
        |> Kitchen.fill_missing(@week, c.foods, c.recipes, thursday)
      end

      far = fn body ->
        meter = Novelty.prepare(Map.put(body, "novelty", "none"), c.recipes, c.foods, thursday)

        for {<<day, "-", slot::binary>>, meal} <- Kitchen.meals(body, @week), day >= ?3 do
          items = Kitchen.items(meal, known.(body))
          Novelty.class(meter, Kitchen.recipe(meal, known.(body)), items, c.foods, slot)
        end
        |> Enum.count(&(&1 != :familiar))
      end

      # One week alone says little: the count moves with every food added.
      {none, any} =
        for seed <- 1..3, body = begun.(seed), reduce: {0, 0} do
          {none, any} ->
            {none + far.(refill.(Map.put(body, "novelty", "none"))), any + far.(refill.(body))}
        end

      # Over twelve draws it is 0.4 of the count without a choice.
      assert none < any * 0.6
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
