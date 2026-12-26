defmodule Dispensa.MenuGazpachoSearchTest do
  @moduledoc "Distribution and nutrition of a specific dish across production-budget menu draws."
  alias Dispensa.{Bands, Kitchen, Kitchens, Menu, Planner}
  use ExUnit.Case, async: true
  import Dispensa.MenuSearchFixtures

  @today ~D[2027-01-11]

  setup_all do: %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
  setup do: Dispensa.TestOptions.put(Menu, [])

  # Twelve production-budget redraws can take over one minute on a shared runner.
  @tag timeout: 120_000
  test "a cold gazpacho with pulses can be chosen in a 1,800 kcal week", c do
    id = "off-8055118488006"
    fields = %{Kitchens.fields() | "sex" => "female", "weight" => 65, "height" => 160}
    plan = %{"stores" => ~w(Tigros Esselunga), "kcal" => 1800, "protein" => 95}

    body =
      Kitchen.initial()
      |> Kitchens.planned(plan, @today, fields)
      |> Kitchen.rating("ratings", id, 5, c.recipes, @today)

    assert body["targets"]["kcal"] == 1800
    assert body["plan"]["maintenance"] > 1800

    # Gazpacho is occasional. Measure the distribution across twelve weeks
    # so a single pair of meals does not decide the majority salt check.
    servings =
      for {meals, known} <- redraws(c, body, 12),
          {slot, meal} <- meals,
          items = Kitchen.items(meal, known),
          items[id] do
        assert String.ends_with?(slot, ["-lunch", "-dinner"])
        assert items[id] in [100, 150]
        assert Enum.join(known[meal["id"]]["steps"]) =~ "gazpacho freddo"
        roles = for {code, _} <- items, do: Bands.info(c.foods[code]).role
        assert Enum.any?(roles, &(&1 in [:legume, :pulse, :edamame]))
        refute :oil in roles
        day = String.to_integer(String.first(slot))

        portions =
          for {key, m} <- meals, String.starts_with?(key, "#{day}-"), do: Kitchen.items(m, known)

        {day, portions}
      end

    assert servings != []

    salts =
      for {_, portions} <- servings do
        Enum.sum(
          for items <- portions, {code, q} <- items, g = c.foods[code]["salt"], do: g * q / 100
        )
      end

    # Salt is a soft limit: a day can go over the reference of 5 g, up to a third
    # at no cost. The average day stays there, and none goes far beyond: one draw
    # in dozens passes 7.5 g by little.
    assert Enum.max(salts) <= 8
    assert Enum.sum(salts) / length(salts) <= 6.5

    for {day, portions} <- servings do
      totals = Enum.map(portions, &Planner.totals(c.foods, &1))
      kcal = Enum.at(body["plan"]["days"], day)
      assert_in_delta Enum.sum(Enum.map(totals, & &1.kcal)), kcal, kcal * 0.08
      protein = Enum.sum(Enum.map(totals, & &1.protein))
      assert Float.round(protein / body["targets"]["protein"], 2) >= 0.8
    end
  end
end
