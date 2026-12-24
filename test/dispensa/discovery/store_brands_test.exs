defmodule Dispensa.Discovery.StoreBrandsTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Discovery, Stores}
  alias Dispensa.Discovery.StoreBrands

  test "only whole private labels identify a single retailer" do
    for {brand, shop} <- [
          {"Vemondo", "Lidl"},
          {"AMO ESSERE Veg", "Eurospin"},
          {"Coop, Vivi Verde", "Coop"},
          {"Verso Natura", "Conad"},
          {"Esselunga Bio", "Esselunga"},
          {"My Vay", "Aldi"},
          {" Despar, Spar", "Despar"},
          {"Md", "MD"}
        ] do
      assert {^shop, "https://" <> _} = StoreBrands.verified(brand)
      assert shop in Stores.retailers()
    end

    for name <- [nil, "", "Netto MD", "Biocoop", "Vemondo Extra", "Coop, Conad", "Bio", "MaxiDì"] do
      refute StoreBrands.verified(name)
    end
  end

  test "a verified brand preserves other sources and never changes personal or nutritional status" do
    f = %{
      "brand" => "Vemondo",
      "store" => "Coop",
      "manual_only" => true,
      "also_at" => %{"Lidl" => "https://example.org/product"}
    }

    base = StoreBrands.apply_to(%{"a" => f, "b" => %{f | "store" => "Altro", "also_at" => %{}}})
    assert base["a"] == f
    assert Stores.outlets(base["b"]) == ["Lidl"]
    assert StoreBrands.apply_to(base) == base
    mine = %{"foods" => %{"my-item" => %{f | "store" => "Altro", "also_at" => %{}}}}
    assert Discovery.for_kitchen(base, mine)["my-item"] == mine["foods"]["my-item"]
  end
end
