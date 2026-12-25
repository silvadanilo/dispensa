Code.require_file("../../../scripts/carrefour_sitemap.exs", __DIR__)

defmodule Dispensa.Discovery.CarrefourTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Discovery, Kitchen, Stores}
  alias Dispensa.Discovery.{Carrefour, StoreReports}

  @code "8002670504019"
  @url "https://www.carrefour.it/p/prova-crema-di-riso-250-g/#{@code}.html"
  @food %{
    "name" => "Crema di riso",
    "brand" => "Pròva",
    "barcode" => @code,
    "store" => "Altro",
    "pack" => 250,
    "unit" => "g"
  }

  test "only product loc elements of an intact sitemap are read" do
    xml = """
    <s:urlset xmlns:s="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:i="urn:image">
      <s:url><s:loc>#{@url}</s:loc><i:image><i:loc>other</i:loc></i:image></s:url>
    </s:urlset>
    """

    assert {:ok, [@url]} = CarrefourSitemap.parse(xml)

    for invalid <- [
          "",
          "<html/>",
          xml <> "<broken>",
          "<!DOCTYPE s:urlset>" <> xml,
          String.replace(xml, "</s:urlset>", ""),
          String.replace(xml, "urlset", "sitemapindex")
        ] do
      assert {:error, :format} = CarrefourSitemap.parse(invalid)
    end

    for invalid <- [
          @url <> "?promo=1",
          String.replace(@url, ".it/", ".it.example/"),
          String.replace(@url, @code, "8002670504018"),
          String.replace(@url, "https:", "http:")
        ] do
      refute Carrefour.listing(invalid)
    end
  end

  test "requires a matching brand, product and unambiguous sale unit" do
    assert :verified == Carrefour.check(@food, "prova-crema-di-riso-250g")
    assert :verified == Carrefour.check(%{@food | "unit" => "ml"}, "prova-crema-di-riso-25-cl")

    for slug <- ~w(prova-crema-di-soia-250g altra-crema-di-riso-250g prova-raccoglitore-250g) do
      assert :identity == Carrefour.check(@food, slug)
    end

    for suffix <- ~w(250-ml 2-x-250-g 500g 250-g-x2 formato) do
      assert :pack == Carrefour.check(@food, "prova-crema-di-riso-" <> suffix)
    end

    for change <- [%{"net_g" => 250}, %{"pack" => nil}, %{"pack_estimated" => true}] do
      assert :pack == Carrefour.check(Map.merge(@food, change), "prova-crema-di-riso-250g")
    end

    assert :skip == Carrefour.check(%{@food | "store" => "Base"}, "prova-crema-di-riso-250g")
  end

  test "padding is limited to GTIN-8 and ambiguous codes or links go to review" do
    url = String.replace(@url, @code, "0000080042525")
    short = %{@food | "barcode" => "80042525"}

    assert {1, [%{status: :verified, code: "80042525"}]} =
             CarrefourSitemap.compare([url, url], [short])

    assert {1, [%{status: :ambiguous}, %{status: :ambiguous}]} =
             CarrefourSitemap.compare([url], [short, %{@food | "barcode" => "0000080042525"}])

    assert {1, [%{status: :ambiguous}]} =
             CarrefourSitemap.compare([@url, String.replace(@url, "riso", "soia")], [@food])

    assert {1, []} = CarrefourSitemap.compare([url], [%{@food | "barcode" => "000080042525"}])
  end

  test "an absent page retains its date, contradictions are quarantined, replay is idempotent" do
    {_, results} = CarrefourSitemap.compare([@url], [@food])
    previous = [["80042525", "2026-01-01", "old"]]
    next = CarrefourSitemap.merge(previous, results, "2026-12-24")
    assert hd(previous) in next
    assert [@code, "2026-12-24", @url] in next
    assert next == CarrefourSitemap.merge(next, results, "2026-12-24")

    assert previous ==
             CarrefourSitemap.merge(next, [%{code: @code, status: :identity}], "2026-12-25")
  end

  test "release evidence changes only store data for existing public cards" do
    raw = Kitchen.catalog("catalog")
    foods = Discovery.base_snapshot_data().foods
    codes = for {id, f} <- raw, f["barcode"], into: %{}, do: {f["barcode"], id}

    assert map_size(Carrefour.snapshot()) ==
             length(Jason.decode!(File.read!("priv/discovery/carrefour.json")))

    for {code, evidence} <- Carrefour.snapshot() do
      original = raw[codes[code]]
      food = foods[codes[code]]
      assert food["official_stores"]["Carrefour"] == evidence
      assert "Carrefour" in Stores.outlets(food)
      assert Stores.outlets(original) -- ["Altro" | Stores.outlets(food)] == []

      assert Map.drop(food, ~w(store also_at official_stores index_source index_stores)) ==
               Map.drop(original, ~w(store also_at official_stores index_source index_stores))
    end

    assert Carrefour.apply_to(foods, codes) == foods

    for code <- ~w(8006779000809 8050043993960) do
      refute Carrefour.snapshot()[code]
      refute "Carrefour" in Stores.outlets(foods[codes[code]])
    end

    assert %{role: :tomato_paste, eligible: true} = Dispensa.Bands.info(foods["off-80042525"])
    assert Stores.preferred?(foods["off-80042525"], ["Carrefour"])
    personal = %{"mine" => %{@food | "barcode" => "80042525"}}
    assert Discovery.for_kitchen(foods, %{"foods" => personal})["mine"] == personal["mine"]
  end

  test "the strongest evidence wins for each chain, historic prices are informational" do
    f = %{
      "store" => "Tigros",
      "source" => "https://it.openfoodfacts.org/product/123",
      "barcode" => "8000070012233",
      "index_stores" => ["Coop", "Lidl", "MD"],
      "receipt_stores" => ["Coop"],
      "official_stores" => %{"Tigros" => %{}}
    }

    assert %{off: [], index: ["MD"], prices: [{"Carrefour", "2024-11-29"}]} =
             StoreReports.for_food(f, {"Lidl", "https://example.org"})

    refute Stores.preferred?(f, ["Carrefour"])
    assert StoreReports.for_food(Map.delete(f, "official_stores"), nil).off == ["Tigros"]
  end
end
