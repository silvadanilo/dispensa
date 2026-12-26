defmodule Dispensa.CulinarySemanticTest do
  use ExUnit.Case, async: true

  alias Dispensa.Culinary.Semantic

  @food %{
    "id" => "test-rice",
    "name" => "Riso integrale",
    "ingredients" => "riso integrale",
    "unit" => "g",
    "owner" => "private",
    "votes" => [5]
  }
  @neighbors [
    %{id: "rice-other", role: :rice, score: 0.9, evidence: ["ingredienti"], conflicts: []}
  ]

  defp response(request) do
    Map.merge(Map.take(request, ~w(id fingerprint)), %{
      "roles" => ["rice"],
      "state" => "secco",
      "technique" => nil,
      "missing" => ["preparation"],
      "evidence" => ["food.ingredients", "neighbor:rice-other"],
      "confidence" => "medium"
    })
  end

  test "request preserves unknown fields and excludes private data" do
    request = Semantic.request(@food, @neighbors)
    assert request["food"] == Map.take(@food, ~w(name ingredients unit))
    assert request == Semantic.request(@food, @neighbors)

    assert request["fingerprint"] !=
             Semantic.request(Map.put(@food, "unit", "ml"), @neighbors)["fingerprint"]

    assert_raise ArgumentError, fn -> Semantic.request(Map.put(@food, "id", "my-private"), []) end
    assert Semantic.prompt() =~ "rice"
  end

  test "validate accepts only known roles and public evidence tied to the request" do
    request = Semantic.request(@food, @neighbors)
    reply = response(request)
    assert Semantic.validate(request, reply) == {:ok, reply}
    assert Semantic.validate(request, Map.put(reply, "fingerprint", "old")) == {:error, :identity}

    assert Semantic.validate(request, Map.put(reply, "roles", ["invented_role"])) ==
             {:error, :roles}

    assert Semantic.validate(request, Map.put(reply, "evidence", ["food.owner"])) ==
             {:error, :evidence}

    assert Semantic.validate(request, Map.put(reply, "evidence", ["neighbor:unknown"])) ==
             {:error, :evidence}

    assert Semantic.validate(request, Map.put(reply, "evidence", ["food.kcal"])) ==
             {:error, :evidence}

    assert Semantic.validate(request, Map.put(reply, "vegan", true)) == {:error, :schema}

    assert Semantic.validate(request, Map.put(reply, "roles", [])) ==
             {:ok, Map.put(reply, "roles", [])}
  end
end
