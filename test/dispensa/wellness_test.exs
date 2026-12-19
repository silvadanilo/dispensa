defmodule Dispensa.WellnessTest do
  use ExUnit.Case, async: true
  alias Dispensa.Wellness

  @person %{
    "age" => 40,
    "height" => 180,
    "weight" => 80,
    "sex" => "male",
    "activity" => "light",
    "goal" => "maintain"
  }

  defp estimate(fields), do: Wellness.estimate(Map.merge(@person, fields))

  test "uses the explicit Mifflin coefficients and one whole-day PAL including sport" do
    assert {:ok, m} = estimate(%{})
    assert m["basal"] == 1730
    assert m["maintenance"] == m["kcal"]
    assert m["kcal"] == 2768
    assert m["protein"] == 96
    assert m["salt"] == 5 and m["fiber"] == 25
    assert m["explanation"] =~ "meno di 5 g di sale"
    assert m["explanation"] =~ "sport incluso"

    assert {:ok, f} =
             estimate(%{
               "sex" => "female",
               "weight" => "80,5",
               "height" => "180.0",
               "age" => "40"
             })

    assert f["basal"] == 1569
    assert f["kcal"] == 2510
  end

  test "goal adjustments are bounded and non-cumulative" do
    assert {:ok, cut} = estimate(%{"goal" => "lose", "activity" => "high"})
    assert cut["kcal"] == 3160
    assert cut["maintenance"] == 3460
    assert cut["protein"] == 128
    assert {:ok, gain} = estimate(%{"goal" => "gain"})
    assert gain["kcal"] == 2906

    assert {:ok, gain} =
             estimate(%{
               "goal" => "gain",
               "age" => 21,
               "weight" => 100,
               "height" => 195,
               "activity" => "high"
             })

    assert gain["kcal"] - gain["maintenance"] == 200
  end

  test "missing or malformed input cannot fall back to another person's defaults" do
    for key <- Map.keys(@person) do
      assert {:error, _} = Wellness.estimate(Map.delete(@person, key))
      assert {:error, _} = estimate(%{key => ["male"]})
    end

    for invalid <- ["nan", "72kg", "-55", "5e1", 0, 10_000_000_000, "40,2.2"] do
      assert {:error, _} = estimate(%{"weight" => invalid})
    end

    assert {:error, _} = estimate(%{"age" => 19.5})
    assert {:error, _} = Wellness.estimate(nil)
  end

  test "does not propose targets outside the supported adult scope" do
    for flags <- [
          %{"age" => 17},
          %{"age" => 65},
          %{"height" => 1.80},
          %{"weight" => 52},
          %{"weight" => 120},
          %{"weight" => 70, "goal" => "lose"},
          %{"weight" => 103, "goal" => "gain"},
          %{
            "sex" => "female",
            "age" => 64,
            "height" => 150,
            "weight" => 45,
            "activity" => "sedentary"
          }
        ] do
      assert {:error, _} = estimate(flags)
    end

    for field <- ~w(caution clinical pregnancy pregnant breastfeeding eating_disorder) do
      assert {:error, reason} = estimate(%{field => true})
      assert reason =~ "professionista"
    end
  end

  test "all admissible proposals match their energy and pass server-side validation" do
    for activity <- ~w(sedentary light moderate high),
        sex <- ~w(male female),
        age <- [19, 42, 64],
        {height, weight} <- [{131, 60}, {147, 40}, {157, 54.1}, {175, 80}, {188, 95}],
        goal <- ~w(lose gain maintain),
        {:ok, proposal} <- [
          estimate(%{
            "activity" => activity,
            "sex" => sex,
            "age" => age,
            "goal" => goal,
            "height" => height,
            "weight" => weight
          })
        ] do
      macros = Map.take(proposal, ~w(kcal protein carbs fat))
      assert {:ok, ^macros} = Wellness.validate_targets(macros, proposal)

      assert abs(4 * (macros["protein"] + macros["carbs"]) + 9 * macros["fat"] - macros["kcal"]) <=
               2
    end
  end

  test "rejects inconsistent edits and keeps fixed references server-side" do
    assert {:ok, m} = estimate(%{})

    for {field, value} <- [
          {"kcal", "1234"},
          {"protein", "240"},
          {"carbs", "0"},
          {"fat", "9,8"},
          {"fat", nil}
        ] do
      assert {:error, _} = Wellness.validate_targets(Map.put(m, field, value), m)
    end

    assert {:ok, edited} = Wellness.validate_targets(%{m | "protein" => "96,5", "salt" => 100}, m)
    assert edited["protein"] == 96.5
    refute Map.has_key?(edited, "salt")
    assert {:ok, lean} = estimate(%{"weight" => 66})
    assert {:error, _} = Wellness.validate_targets(%{lean | "kcal" => lean["kcal"] - 30}, lean)
  end
end
