defmodule Dispensa.CookbookStoreTest do
  use ExUnit.Case, async: true
  alias Dispensa.Cookbook.Store
  alias Ecto.Adapters.SQL.Sandbox

  setup do
    owner = Sandbox.start_owner!(Dispensa.Repo)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
  end

  defp record(id, more \\ %{}) do
    Map.merge(
      %{
        "id" => id,
        "title" => "Pasta e ceci",
        "url" => "https://ricette.example/#{id}",
        "site" => "ricette.example",
        "language" => "it",
        "kind" => "piatto",
        "taste" => "savoury",
        "forms" => ["pasta", "ceci"],
        "more" => 0
      },
      more
    )
  end

  test "a new file replaces the list, and only the known fields are stored" do
    assert Store.records() == []

    assert Store.replace(Jason.encode!([record("a", %{"text" => "Cuocere"}), record("b")])) ==
             {:ok, 2}

    assert Store.records() == [record("a"), record("b")]
    assert Store.replace(Jason.encode!([record("c")])) == {:ok, 1}
    assert Store.records() == [record("c")]
  end

  test "a file that is not a list of recipes changes nothing" do
    assert {:ok, 1} = Store.replace(Jason.encode!([record("a")]))

    for wrong <- [
          "",
          "niente",
          "[]",
          "{}",
          <<255>>,
          Jason.encode!([record("b"), %{}]),
          Jason.encode!([record("b", %{"url" => "javascript:alert(1)"})]),
          Jason.encode!([record("b", %{"title" => "a\\0b" |> String.replace("\\0", <<0>>)})]),
          Jason.encode!([record("b", %{"more" => ["cipolla"]})])
        ] do
      assert {:error, "Il file non è" <> _} = Store.replace(wrong)
    end

    assert Store.records() == [record("a")]
  end

  test "amounts are grams of the forms of the recipe" do
    with_amounts = record("a", %{"amounts" => %{"pasta" => 320, "ceci" => 2.5}})
    assert Store.replace(Jason.encode!([with_amounts])) == {:ok, 1}
    assert Store.records() == [with_amounts]

    for wrong <- [
          %{"riso" => 100},
          %{"pasta" => 0},
          %{"pasta" => -1},
          %{"pasta" => 20_001},
          %{"pasta" => "320"},
          [320]
        ] do
      file = Jason.encode!([record("b", %{"amounts" => wrong})])
      assert {:error, "Il file non è" <> _} = Store.replace(file)
    end

    assert Store.records() == [with_amounts]
  end

  test "a recipe may say that it is partial and which course it is" do
    records = [record("a", %{"partial" => true, "course" => "primo"}), record("b")]
    assert Store.replace(Jason.encode!(records)) == {:ok, 2}
    assert Store.records() == records

    for wrong <- [%{"partial" => "si"}, %{"course" => "brunch"}] do
      assert {:error, _} = Store.replace(Jason.encode!([record("c", wrong)]))
    end
  end

  test "minutes, servings, tools and keeping are checked one by one" do
    practical = %{
      "minutes" => %{"active" => 10, "total" => 40},
      "serves" => 4,
      "tools" => ["frullatore", "forno"],
      "keeps" => %{"fridge" => 3, "freezer" => true}
    }

    assert Store.replace(Jason.encode!([record("a", practical)])) == {:ok, 1}
    assert Store.records() == [record("a", practical)]

    for {field, wrong} <- [
          {"minutes", %{"total" => 0}},
          {"minutes", %{"active" => 50, "total" => 40}},
          {"minutes", %{"total" => 40, "text" => "Cuocete"}},
          {"minutes", 40},
          {"serves", 0},
          {"serves", "4"},
          {"tools", []},
          {"tools", ["padella"]},
          {"tools", ["forno", "forno"]},
          {"keeps", %{}},
          {"keeps", %{"fridge" => 0}},
          {"keeps", %{"freezer" => false}},
          {"keeps", %{"note" => "Si conserva"}}
        ] do
      file = Jason.encode!([record("b", %{field => wrong})])
      assert {:error, _} = Store.replace(file), "#{field}: #{inspect(wrong)}"
    end

    assert Store.records() == [record("a", practical)]
  end
end
