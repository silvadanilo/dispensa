defmodule DispensaWeb.ProductsArchiveTest do
  @moduledoc "Read-only archive searches and shop evidence."
  use ExUnit.Case, async: true
  alias Dispensa.{Discovery, Repo, Stores}
  alias Dispensa.Discovery.Archive

  setup do: Ecto.Adapters.SQL.Sandbox.checkout(Repo)

  test "the archive holds every reviewed code, keeps the blocks and pages without overlap" do
    assert %{total: 12_563} = Archive.search("", "", [])
    assert %{total: 386} = Archive.search("", "Esselunga", [])
    assert %{total: 135} = Archive.search("", "Tigros", [])

    for code <-
          ~w(5411188115496 4255582817003 4260718291510 8001200024133 4099200206837 8000047101236 8002996348847 8016225276887 8003896012890 8030582509570 4056489466581 8017331079256 5060751080114) do
      assert %{items: [%{"code" => ^code, "reason" => reason}]} = Archive.search(code, "", [])
      assert is_binary(reason)
    end

    for code <- ~w(8002670006919 8006862008781 8052745702079 5059977009184 8023788006752) do
      assert %{total: 0} = Archive.search(code, "", [])
    end

    pages = for i <- 0..3, do: Archive.search("SEITÀN", "", [], i)
    assert [%{total: 84, more: true} | _] = pages
    refute List.last(pages).more
    products = Enum.flat_map(pages, & &1.items)
    assert length(Enum.uniq_by(products, & &1["code"])) == 84
    assert Enum.all?(products, & &1["gluten"])
    assert %{total: 0} = Archive.search("%_", "", [])
  end

  test "the archive finds a plural from its singular" do
    # No card says «polpetta»: the ones that match say «polpette».
    assert Archive.search("polpetta", "", []).total > 0
  end

  test "shop evidence is distinct from brand hints, including when a card has multiple shops" do
    items = for page <- 0..3, item <- Archive.search("", "MD", [], page).items, do: item
    assert length(Enum.uniq_by(items, & &1["code"])) == 85
    assert Enum.count(items, &("MD" in &1["shops"])) == 84
    assert Enum.count(items, &(&1["brand_shops"] == ["MD"])) == 1
    # Netto MD in the original data refers to another chain.
    assert %{total: 0} = Archive.search("8000500426494", "MD", [])

    assert %{items: [hummus], total: 1} =
             Archive.search("4058094300502", "mine", ["MD", "Coop"])

    assert hummus["shops"] == ["Coop", "MD"]
    assert Archive.draft(hummus, "", [])["store"] == "Coop"
    assert Archive.draft(hummus, "MD", [])["store"] == "MD"
    assert %{items: [gnocchi]} = Archive.search("8009915008707", "Iperal", [])
    assert gnocchi["shops"] == ~w(Esselunga Pam Iper Coop Crai Famila Iperal)

    foods = Discovery.current().foods

    {supplement, earlier} =
      Map.split_with(foods, fn {_, food} -> food["evidence"] == "spesaveg" end)

    ids = File.read!("priv/products/off_italia.json") |> Jason.decode!() |> Enum.map(& &1["id"])
    {italy, rest} = Map.split(earlier, ids)

    staples =
      File.read!("priv/products/off_staples.json") |> Jason.decode!() |> Enum.map(& &1["id"])

    {batch, earlier} = Map.split(rest, staples)

    {new_off, previous} =
      Map.split_with(earlier, fn {_, f} -> f["retail_hold"] && f["off_revision"] != nil end)

    md_added = Stores.counts(new_off)["MD"]
    assert md_added > 0
    assert Stores.counts(batch)["MD"] == 5
    assert Stores.counts(previous)["MD"] == 135
    assert Stores.counts(italy)["MD"] == 38
    assert Stores.counts(supplement)["MD"] == 21
    assert Stores.counts(foods)["MD"] == 199 + md_added
    assert Stores.shop(foods["off-8019730009506"], ["MD"]) == "MD"

    assert [%{"barcode" => "4058094300502"} = food] =
             Enum.filter(Map.values(foods), &(&1["barcode"] == "4058094300502"))

    assert Stores.shop(food, ["MD"]) == "MD"
    assert Stores.shop(food, ["Coop"]) == "Coop"
  end
end
