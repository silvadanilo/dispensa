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

  test "a recipe may say that it is partial and which course it is" do
    records = [record("a", %{"partial" => true, "course" => "primo"}), record("b")]
    assert Store.replace(Jason.encode!(records)) == {:ok, 2}
    assert Store.records() == records

    for wrong <- [%{"partial" => "si"}, %{"course" => "brunch"}] do
      assert {:error, _} = Store.replace(Jason.encode!([record("c", wrong)]))
    end
  end
end
