defmodule Dispensa.ProgressTest do
  use ExUnit.Case, async: true
  alias Dispensa.Progress

  @body %{
    "profile" => %{"weight" => 77.8, "saved_on" => "2026-12-19"},
    "targets" => %{"kcal" => 2100}
  }

  test "same-day check-ins update a private dated entry without changing the saved plan" do
    date = ~D[2026-12-20]

    assert {:ok, first} =
             Progress.record(@body, date, %{
               "weight" => "78,11",
               "hunger" => "high",
               "date" => "2000-01-01",
               "targets" => %{}
             })

    assert {:ok, updated} = Progress.record(first, date, %{"energy" => "medium", "hunger" => ""})
    assert updated["progress"] == %{"2026-12-20" => %{"weight" => 78.11, "energy" => "medium"}}
    assert Map.delete(updated, "progress") == @body
    assert {:ok, feeling} = Progress.record(updated, Date.add(date, 1), %{"energy" => "low"})
    assert Progress.latest(feeling) == 78.11
    refute Progress.latest(put_in(feeling, ["profile", "saved_on"], "2026-12-21"))
    assert {:ok, erased_weight} = Progress.record(updated, date, %{"weight" => ""})
    refute Progress.latest(erased_weight)
  end

  test "empty or malformed check-ins and missing profiles are rejected" do
    today = ~D[2026-12-20]

    for params <- [
          %{},
          %{"weight" => ""},
          %{"weight" => "0"},
          %{"weight" => "7,81"},
          %{"weight" => "-72"},
          %{"weight" => "1.1.1"},
          %{"weight" => "67.111"},
          %{"weight" => []},
          %{"weight" => "73", "hunger" => "other"},
          %{"energy" => "too-high"}
        ] do
      assert {:error, _} = Progress.record(@body, today, params)
    end

    assert {:error, _} = Progress.record(%{}, today, %{"weight" => "80"})
  end

  test "check-in prompts reflect recurring hunger or energy reports in the last fortnight only" do
    day = ~D[2027-01-05]

    history =
      Enum.reduce([0, -6, -13], @body, fn offset, body ->
        {:ok, body} = Progress.record(body, Date.add(day, offset), %{"energy" => "low"})
        body
      end)

    assert Progress.prompt(history, day) =~ "poca energia"
    refute Progress.prompt(history, Date.add(day, 1)) =~ "poca energia"
  end
end
