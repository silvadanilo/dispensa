defmodule Dispensa.ProgressTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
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

  test "the latest profile or check-in date controls the fortnightly reminder" do
    refute Progress.due?(%{}, ~D[2027-01-03])
    refute Progress.due?(@body, ~D[2027-01-01])
    assert Progress.due?(@body, ~D[2027-01-02])
    {:ok, updated} = Progress.record(@body, ~D[2027-01-02], %{"hunger" => "high"})
    refute Progress.due?(updated, ~D[2027-01-15])
    assert Progress.due?(updated, ~D[2027-01-16])
    refute Progress.due?(put_in(updated, ["profile", "saved_on"], "2027-01-10"), ~D[2027-01-16])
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

  test "trend compares consecutive weeks across calendar boundaries and skips missing weights" do
    day = ~D[2027-01-05]

    history =
      Enum.reduce(
        [{0, 79.5}, {-6, 79.7}, {-7, 80}, {-13, 80.4}, {-14, 89}, {1, 68}],
        @body,
        fn {offset, weight}, body ->
          {:ok, body} = Progress.record(body, Date.add(day, offset), %{"weight" => weight})
          body
        end
      )

    {:ok, history} = Progress.record(history, ~D[2027-01-04], %{"energy" => "low"})
    result = Progress.trend(history, day)
    assert %{recent: %{count: 2}, previous: %{count: 2}, delta: -0.6} = result
    assert_in_delta result.recent.mean, 79.6, 0.001
    assert_in_delta result.previous.mean, 80.2, 0.001
    assert Progress.trend(history, Date.add(day, -7)).delta == nil
    html = render_component(&DispensaWeb.Progress.panel/1, body: history, today: day)
    assert html =~ "-0,6 kg"
    assert html =~ "record-progress"
    assert html =~ "review-progress"
  end
end
