defmodule Dispensa.Discovery.NameSearchTest do
  use ExUnit.Case, async: true

  alias Dispensa.Discovery.NameSearch

  @product %{
    "code" => "4335619451780",
    "stores_tags" => ["coop", "lidl"],
    "product_name_it" => "Tofu affumicato",
    "brands" => "Vemondo",
    "ingredients_text_it" => "Soia, acqua e sale",
    "quantity" => "180 g",
    "nutriments" => %{"proteins_100g" => 15}
  }

  setup do
    %{gate: start_supervised!(NameSearch)}
  end

  defp request(gate, items) do
    NameSearch.search(
      "Lidl",
      ~w(tofu affumicato),
      fn url ->
        send(self(), {:url, URI.parse(url)})
        {:ok, Jason.encode!(%{products: items})}
      end,
      gate
    )
  end

  test "keyword search is fixed to OFF, the Italian market and one store", %{gate: gate} do
    assert {:ok, [draft]} = request(gate, [@product, @product])

    assert_received {:url,
                     %URI{
                       scheme: "https",
                       host: "world.openfoodfacts.org",
                       path: "/cgi/search.pl",
                       query: query
                     }}

    params = URI.decode_query(query)

    assert %{
             "cc" => "it",
             "lc" => "it",
             "tagtype_0" => "stores",
             "tag_0" => "Lidl",
             "search_terms" => "tofu affumicato",
             "json" => "1",
             "action" => "process"
           } = params

    assert params["fields"] =~ "stores_tags"

    assert %{
             "store" => "Lidl",
             "name" => "Tofu affumicato",
             "brand" => "Vemondo",
             "protein" => 15,
             "kcal" => nil,
             "pack" => 180.0,
             "source" => "https://it.openfoodfacts.org/product/4335619451780"
           } = draft
  end

  test "never rely on retailer in brand or fuzzy store text and skip unsafe products", %{
    gate: gate
  } do
    rejected = [
      nil,
      [],
      "bad",
      %{},
      Map.put(@product, "code", "4335619451781"),
      Map.put(@product, "product_name_it", %{}),
      Map.put(@product, "product_name", "Fette di pollo"),
      Map.put(@product, "ingredients_text", "Milk"),
      Map.put(@product, "ingredients_analysis_tags", ["en:non-vegan"]),
      Map.put(@product, "labels_tags", ["en:non-vegan"]),
      Map.put(@product, "stores_tags", ["lidl-usa", "alidl", "koro", 1, nil]),
      Map.merge(@product, %{"brands" => "Lidl", "stores_tags" => [], "stores" => "Esselunga"})
    ]

    match =
      Map.merge(@product, %{
        "code" => "4056489068211",
        "product_name_it" => "Fette di seitan",
        "ingredients_text_it" => "Seitan e sale",
        "stores_tags" => nil,
        "stores" => "Coop, LIDL"
      })

    assert {:ok, [draft]} = request(gate, rejected ++ [match])
    assert draft["store"] == "Lidl"
    assert draft["barcode"] == "4056489068211"
    assert draft["name"] == "Fette di seitan"
  end

  test "malformed queries are rejected before reserving a request", %{gate: gate} do
    for {shop, words} <- [
          {"Altro", ["tofu"]},
          {"Lidl", []},
          {"Lidl", ["tofu 4,75"]},
          {"Lidl", ["Tofu"]},
          {"Lidl", ["tofu", "bio", "extra", "too", "long"]},
          {"Lidl", ["12345"]},
          {"Lidl", [nil]},
          {"Lidl", ["x", "tofu"]}
        ] do
      assert {:error, :invalid} =
               NameSearch.search(shop, words, fn _ -> flunk("network") end, gate)
    end

    assert {:ok, []} = request(gate, [])
  end

  test "long OFF page numbers survive as distinct private sources, never as GTINs", %{gate: gate} do
    a = %{@product | "code" => "1234567890123456789012"}
    b = %{@product | "code" => "2234567890123456789012"}

    invalid =
      for code <- ["000000000000000000", "123456789012345/e", "4335619451781", nil],
          do: %{@product | "code" => code}

    assert {:ok, [one, two]} =
             request(gate, [
               %{a | "stores_tags" => ["tigros"]},
               %{b | "ingredients_text_it" => "latte"},
               a,
               a,
               b | invalid
             ])

    assert one["source"] == "https://it.openfoodfacts.org/product/" <> a["code"]
    assert two["source"] == "https://it.openfoodfacts.org/product/" <> b["code"]

    for draft <- [one, two] do
      assert NameSearch.page_reference?(draft)
      assert draft["barcode"] == nil
      assert draft["protein"] == 15
    end
  end

  test "unreadable responses and contention leave no product data in the limiter", %{gate: gate} do
    start = System.monotonic_time(:millisecond)

    assert {:error, :format} =
             NameSearch.search("Lidl", ["tofu"], fn _ -> {:ok, "no json"} end, gate)

    assert {:error, :busy} =
             NameSearch.search("Tigros", ["piselli"], fn _ -> flunk("network") end, gate)

    assert {deadline, :busy} = Agent.get(gate, & &1)
    assert deadline >= start + 6500
  end

  test "a 429 pauses searches across users and stores", %{gate: gate} do
    assert {:error, :rate_limit} =
             NameSearch.search("Lidl", ["tofu"], fn _ -> {:error, :rate_limit} end, gate)

    assert {:error, :rate_limit} =
             NameSearch.search("Tigros", ["piselli"], fn _ -> flunk("network") end, gate)
  end
end
