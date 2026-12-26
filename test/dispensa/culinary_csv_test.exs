Code.require_file("../../scripts/culinary_csv.exs", __DIR__)

defmodule Dispensa.CulinaryCSVTest do
  use ExUnit.Case, async: true

  test "priorities point to the compatible neighbour's meal and preserve conflicts" do
    good = %{id: "ref", role: :bread, score: 0.6, conflicts: [], evidence: ["farina"]}
    bad = %{good | id: "other", score: 0.9, conflicts: ["stato diverso"]}

    base = %{
      id: "a",
      code: "001",
      name: "=falso",
      group: "pane",
      stage: :format,
      stores: [],
      neighbors: [good]
    }

    review = [
      base,
      %{base | id: "b", stores: ["Market"], neighbors: [bad]},
      %{base | id: "c", stores: ["Market"], neighbors: [bad, good]},
      %{base | id: "d", neighbors: []}
    ]

    foods = %{"ref" => %{"name" => "pane"}, "other" => %{"name" => "impasto"}}
    meals = %{"ref" => %{"dish" => %{"name" => "Pane e pomodoro"}}}

    [_, compatible, conflict, no_store] =
      CulinaryCSV.priorities(review, foods, meals)
      |> IO.iodata_to_binary()
      |> String.split("\n", trim: true)

    assert String.starts_with?(compatible, ~s("c";"001";"'=falso"))
    assert compatible =~ ~s("ref";"pane";"bread";"1")
    assert compatible =~ "Pane e pomodoro"
    assert conflict =~ "stato diverso"
    refute conflict =~ "Pane e pomodoro"
    assert String.starts_with?(no_store, ~s("a";))
  end
end
