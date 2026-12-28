defmodule Dispensa.PlanTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Bands, Kitchen, Kitchens, Plan, Times, Wellness}

  @today ~D[2027-01-11]

  setup_all do
    %{foods: Kitchen.catalog("catalog")}
  end

  test "shared index keeps each preference separate and in order", %{foods: foods} do
    foods = Map.take(foods, ~w(riso tofu-affumicato ceci))
    words = ["riso", "tofu affumicato", "riso"]
    body = Kitchens.planned(Kitchen.initial(), %{}, @today) |> put_in(["plan", "favour"], words)
    opts = Plan.options(body, foods, Bands.index(foods))
    assert opts.wishes == Enum.map(words, &Plan.named(foods, [&1]))
    assert opts.likes == Plan.named(foods, words)
    assert hd(opts.wishes) != Enum.at(opts.wishes, 1)
  end

  defp build(draft, fields \\ Kitchens.fields()) do
    {:ok, limits} = Plan.limits(fields)
    {:ok, plan, notes} = Plan.build(draft, fields, limits)
    {plan, notes, limits}
  end

  # Whoever asks for a plan inside the cautions of the app.
  defp people do
    for sex <- ~w(male female),
        age <- [19, 40, 64],
        {height, weight} <- [{150, 48}, {172, 70}, {195, 130}],
        activity <- ~w(sedentary light moderate active),
        goal <- ~w(lose maintain gain),
        do: %{
          "sex" => sex,
          "age" => age,
          "height" => height,
          "weight" => weight,
          "activity" => activity,
          "goal" => goal
        }
  end

  test "whatever the model writes, the plan stays inside the cautions" do
    wild = [
      %{"kcal" => 400, "protein" => 900},
      %{"kcal" => 9000, "protein" => 5},
      %{"kcal" => nil, "protein" => nil, "days" => "tutti uguali", "shares" => []},
      %{"kcal" => "2.300", "protein" => "120 g", "days" => [1, 2, 3, 4, 5, 6, 7]},
      %{"kcal" => 2000, "protein" => 100, "days" => [500, 500, 500, 500, 500, 4000, 7500]},
      %{"shares" => %{"breakfast" => 97, "lunch" => 1, "snack" => 1, "dinner" => 1}}
    ]

    checked =
      for fields <- people(), {:ok, limits} <- [Plan.limits(fields)], draft <- wild do
        {:ok, plan, _} = Plan.build(draft, fields, limits)
        kg = fields["weight"]
        energy = 4 * (plan["protein"] + plan["carbs"]) + 9 * plan["fat"]

        assert plan["kcal"] in limits["kcal_min"]..limits["kcal_max"]
        assert plan["kcal"] >= 1500
        # No diet moves away from the maintenance by more than a sixth.
        assert abs(plan["kcal"] / plan["maintenance"] - 1) <= 0.16
        assert plan["protein"] >= floor(0.83 * kg)
        assert plan["protein"] <= ceil(2 * kg)
        assert_in_delta energy, plan["kcal"], 25
        assert plan["fat"] * 9 / plan["kcal"] >= 0.19 and plan["fat"] * 9 / plan["kcal"] <= 0.36
        assert plan["carbs"] * 4 / plan["kcal"] >= 0.44

        assert length(plan["days"]) == 7
        assert Enum.sum(plan["days"]) == plan["weekly_kcal"]
        assert_in_delta plan["weekly_kcal"] / 7, plan["kcal"], 0.02 * plan["kcal"]

        for day <- plan["days"] do
          assert day >= limits["kcal_min"] * 0.85 and day <= limits["kcal_max"] * 1.2
        end

        assert Enum.sum(Map.values(plan["shares"])) == 100
        for {_, share} <- plan["shares"], do: assert(share >= 5 and share <= 50)

        for times <- [plan["weekday_times"], plan["weekend_times"]], slot <- Kitchen.slots() do
          assert Times.valid?(times[slot])
        end
      end

    assert length(checked) > 300
  end

  test "the numbers moved by the server are explained" do
    {plan, notes, limits} = build(Kitchens.draft(%{"kcal" => 1200, "protein" => 400}))
    assert plan["kcal"] == limits["kcal_min"]
    assert [energy, protein] = notes
    assert energy =~ "intervallo prudente"
    assert protein =~ "in base al tuo peso"

    {_, notes, _} = build(Kitchens.draft())
    assert notes == []
  end

  test "outside the cautions there is no plan" do
    for change <- [
          %{"age" => 17},
          %{"age" => 70},
          %{"age" => 18.9},
          %{"weight" => 39, "height" => 175},
          %{"height" => 120}
        ] do
      assert {:error, message} = Plan.limits(Map.merge(Kitchens.fields(), change))
      assert is_binary(message)
    end
  end

  test "the first plan and the later corrections have different room" do
    {:ok, first} = Plan.limits(Kitchens.fields())
    {:ok, later} = Plan.limits(Kitchens.fields(), measured: true)
    assert later["kcal_min"] <= first["kcal_min"]
    assert later["kcal_max"] >= first["kcal_max"]
  end

  test "accepting keeps the habits of the settings and what was measured" do
    body = Kitchens.planned(Kitchen.initial(), %{}, @today)
    refute body["targets"]["pizza"]
    assert Plan.ready?(body)
    assert body["targets"]["kcal"] == 2450

    # Every meal takes its time from the plan, week days and week end.
    times = Kitchen.weekly_modes(body)
    assert times[{0, "lunch"}] == "15"
    assert times[{6, "lunch"}] == "30"

    body = put_in(body, ["targets", "pizza"], true)
    again = Plan.accept(body, Kitchens.plan(), Kitchens.fields(), @today, "manuale")
    assert again["weekly_dishes"]["2-dinner"]["id"]
    refute again["targets"]["pizza"]
    assert again["plan"]["source"] == "manuale"
  end

  test "a correction from the weight changes energy and leaves the rest of the plan" do
    body = Kitchens.planned(Kitchen.initial(), %{}, @today)
    {:ok, next} = Plan.adjust(body, 2400, Date.add(@today, 21))
    assert next["targets"]["kcal"] == 2400
    assert next["plan"]["source"] == "andamento"

    for key <- ~w(weekday_times weekend_times shares favour avoid stores breakfast variety),
        do: assert(next["plan"][key] == body["plan"][key])
  end

  test "a correction keeps the times, the shops and the budget chosen since then" do
    body = Kitchens.planned(Kitchen.initial(), %{"budget" => 70}, @today)
    stores = %{"preferred" => ["Lidl"], "strict" => true}
    {:ok, body} = Dispensa.Costs.set_budget(body, "95")
    body = body |> put_in(["weekly_modes", "0-lunch"], "5") |> Map.put("stores", stores)

    {:ok, next} = Plan.adjust(body, 2400, Date.add(@today, 21))
    assert next["weekly_modes"] == body["weekly_modes"]
    assert next["stores"] == stores
    assert Dispensa.Costs.budget(next) == 9500
  end

  test "a correction keeps the distance from the energy used that was agreed" do
    body = Kitchens.planned(Kitchen.initial(), %{}, @today)
    gap = &(&1["plan"]["kcal"] - &1["plan"]["maintenance"])
    {:ok, once} = Plan.adjust(body, 2550, @today)
    {:ok, twice} = Plan.adjust(once, 2600, @today)
    assert once["plan"]["kcal"] == 2550
    assert twice["plan"]["kcal"] == 2600
    assert gap.(once) == gap.(body)
    assert gap.(twice) == gap.(body)
  end

  describe "the words of the consultation" do
    defp kinds(foods, ids), do: for(id <- ids, uniq: true, do: Bands.info(foods[id]).family)

    test "what is liked means the kind, not every label that mentions it", %{foods: foods} do
      assert Enum.sort(kinds(foods, Plan.named(foods, ["tofu affumicato"]))) == [
               "tofu affumicato"
             ]

      assert "riso" in kinds(foods, Plan.named(foods, ["riso"]))
      refute Enum.any?(kinds(foods, Plan.named(foods, ["Riso"])), &(&1 =~ ~r/gallette|cocco/))
      # Plural and singular, capitals and accents make no difference.
      assert Plan.named(foods, ["fungo"]) == Plan.named(foods, ["Funghi"])
      assert Plan.named(foods, ["purè"]) == Plan.named(foods, ["pure"])

      for id <- Plan.named(foods, ["frutta"]),
          do: assert(Bands.info(foods[id]).role in ~w(banana fruit fresh_fruit)a)

      assert Plan.named(foods, ["piatti di mare"]) == MapSet.new()
    end

    test "what is avoided excludes it also as an ingredient", %{foods: foods} do
      ids = Plan.containing(foods, ["funghi"])
      assert Enum.any?(ids, &(Bands.info(foods[&1]).family == "funghi"))
      assert Enum.any?(ids, &(not (foods[&1]["name"] =~ ~r/fungh/iu)))
      assert Plan.containing(foods, []) == MapSet.new()
    end

    test "a wish that no shop can grant is said before accepting", %{foods: foods} do
      plan = Kitchens.plan(%{"favour" => ["piatti di mare", "gnocchi", "tempeh"]})
      assert [unknown] = Plan.ungranted(plan, foods)
      assert unknown =~ "«piatti di mare»"

      lidl = Map.merge(plan, %{"stores" => ["Lidl"], "only_stores" => true})
      assert [^unknown] = Plan.ungranted(lidl, foods)
      # Lidl now has gnocchi too. Simulate an assortment without them.
      limited =
        Map.drop(
          foods,
          Enum.filter(
            Plan.named(foods, ["gnocchi"]),
            &(not Dispensa.Stores.outside?(foods[&1], ["Lidl"]))
          )
        )

      assert [_, elsewhere] = Plan.ungranted(lidl, limited)
      assert elsewhere =~ "«gnocchi»"
      refute elsewhere =~ "tempeh"
    end
  end

  test "values agreed with a professional are taken as they are" do
    values = %{"kcal" => "2100", "protein" => "110", "carbs" => "270", "fat" => "65"}
    # Only after saying where they come from.
    assert {:error, _} = Plan.agreed(values)

    {:ok, plan, _} = Plan.agreed(Map.put(values, "agreed", "yes"))
    assert %{"kcal" => 2100, "protein" => 110, "carbs" => 270, "fat" => 65} = plan
    # Grams that do not add up to the energy are a typing error.
    assert {:error, _} = Plan.agreed(Map.merge(values, %{"agreed" => "yes", "fat" => "150"}))
  end

  test "the starting estimate is itself inside the limits" do
    for fields <- people(), {:ok, limits} <- [Plan.limits(fields)] do
      {:ok, start} = Wellness.estimate(fields)
      assert start["kcal"] in limits["kcal_min"]..limits["kcal_max"]
    end
  end
end
