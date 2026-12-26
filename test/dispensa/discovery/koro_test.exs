defmodule Dispensa.Discovery.KoroTest do
  use ExUnit.Case, async: true
  alias Dispensa.Discovery.{Koro, Screen}

  @site "https://www.koro-shop.it"
  @index @site <> "/sitemap.xml"
  @gz @site <> "/sitemap-proxy/salesChannel-34/italia-1.xml.gz"
  @product @site <> "/avena-bio-1-kg"

  defp sample(url) do
    """
    <link rel="canonical" href="#{url}">
    <h1 class="sample"><!--[-->Avena bio | 1 kg<!--]--></h1>
    <a>Idee per chi è vegan</a>
    <table>
      <tr><th>Valori nutrizionali medi</th><th>per 100 g</th></tr>
      <tr><td>Valore energetico (in kj/kcal)</td><td>1700 / 400</td></tr>
      <tr><td>Grassi</td><td>7 g</td></tr>
      <tr><td>Sale</td><td>0,015 g</td></tr>
      <tr><td>Fibra alimentare</td><td>12 g</td></tr>
      <tr><td>di cui zuccheri</td><td>0 g</td></tr>
      <tr><td>Carboidrati</td><td>61.5 g</td></tr>
      <tr><td>Proteine</td><td>13,2&nbsp;g</td></tr>
    </table>
    <table>
      <tr><td>Produttore</td><td>KoRo</td></tr>
      <tr><td>EAN/GTIN</td><td>4006381333931</td></tr>
      <tr><td>Contenuto</td><td>1 kg</td></tr>
      <tr><td>Ingredienti <span></span></td><td><span>100% <b>AVENA</b> bio</span></td></tr>
      <tr><td>Contaminazione crociata</td><td>Può contenere latte</td></tr>
    </table>
    """
  end

  defp xml(urls), do: Enum.map_join(urls, &"<loc>#{&1}</loc>")

  defp scan(body, urls \\ [@product], cursor \\ 0) do
    get = fn
      @index ->
        {:ok, xml([@gz])}

      @gz ->
        {:ok, :zlib.gzip(xml(urls))}

      url ->
        send(self(), {:fetch, url})
        body.(url)
    end

    Koro.scan(cursor, get, fn ms -> send(self(), {:wait, ms}) end)
  end

  test "decodes sitemap and labelled values, preserving the ingredient list" do
    assert {:ok, [f], 0} = scan(&{:ok, sample(&1)})

    assert %{
             "id" => "kr-4006381333931",
             "barcode" => "4006381333931",
             "store" => "KoRo",
             "brand" => "KoRo",
             "source" => @product,
             "pack" => 1000,
             "unit" => "g",
             "name" => "Avena bio",
             "kcal" => 400,
             "carbs" => 61.5,
             "fat" => 7,
             "salt" => 0.015,
             "fiber" => 12,
             "sugars" => 0,
             "protein" => 13.2,
             "ingredients" => "100% AVENA bio",
             "vegan_label" => false,
             "gluten" => true,
             "estimated" => false
           } = f
  end

  test "a named staple can use the sales description in the absence of a panel" do
    html =
      sample(@product)
      |> String.replace("Avena bio", "I Piccoli")
      |> String.replace("Ingredienti <span></span>", "Denominazione di vendita")
      |> String.replace("100% <b>AVENA</b> bio", "Fiocchi di avena")

    assert {:ok, [food], 0} = scan(fn _ -> {:ok, html} end)
    assert food["name"] == "I Piccoli"
    assert food["sales_name"] == "Fiocchi di avena"
    assert {:ok, %{"ingredients" => "", "evidence" => "single"}} = Screen.admit(food)
  end

  test "seitan is scanned and retains the gluten signal" do
    url = @site <> "/seitan-bio-1-kg"
    html = sample(url) |> String.replace("Avena", "Seitan") |> String.replace("AVENA", "SEITAN")
    assert {:ok, [food], 0} = scan(fn ^url -> {:ok, html} end, [url])
    assert {:ok, %{"gluten" => true}} = Screen.admit(food)
  end

  test "only an explicit product claim, never a menu link, counts as a vegan label" do
    assert {:ok, [%{"vegan_label" => true}], 0} =
             scan(fn url ->
               {:ok,
                ~s(<meta name="description" content="Buono ✓ Vegan ✓ Croccante">) <> sample(url)}
             end)

    assert {:ok, [%{"vegan_label" => false}], 0} =
             scan(fn url ->
               {:ok, String.replace(sample(url), "Avena bio", "Prodotto non vegano")}
             end)
  end

  test "positive badges or simple ingredients cannot override a conflicting name or designation" do
    for name <- ["Prodotto non vegano", "Avena al miele", "Avena con yogurt greco"] do
      assert {:ok, [food], 0} =
               scan(fn url ->
                 {:ok,
                  ~s(<meta name="description" content="✓ Vegan">) <>
                    String.replace(sample(url), "Avena bio", name)}
               end)

      assert :blocked = Screen.admit(food)
    end

    assert {:ok, [], 0} =
             scan(fn url ->
               row = "<tr><td>Denominazione di vendita</td><td>Fiocchi al latte</td></tr>"
               {:ok, String.replace(sample(url), "<table>", "<table>" <> row, global: false)}
             end)

    assert {:ok, [food], 0} =
             scan(fn url ->
               {:ok, String.replace(sample(url), "Avena bio", "Yogurt di avena")}
             end)

    assert {:ok, _} = Screen.admit(food)
  end

  test "skips nutrition per serving, unknowns, invalid quantities and missing ingredients" do
    for {old, new} <- [
          {"per 100 g", "per 25 g"},
          {"7 g", "?"},
          {"61.5 g", "101 g"},
          {"Ingredienti", "Testo"},
          {"4006381333931", "?"}
        ] do
      assert {:ok, [], 0} = scan(fn url -> {:ok, String.replace(sample(url), old, new)} end)
    end

    assert {:ok, [%{"pack" => nil}], 0} =
             scan(fn url -> {:ok, String.replace(sample(url), "1 kg", "2 x 500 g")} end)
  end

  test "ignores external URLs, nonproducts, query strings, restricted paths and duplicates" do
    urls = [
      "https://other.invalid/example-1-kg",
      @site <> "/example/avena-1-kg",
      @site <> "/account-1-kg",
      @site <> "/avena-2-x-1-kg",
      @product <> "?example=1",
      @product,
      @product
    ]

    assert {:ok, [_], 0} = scan(&{:ok, sample(&1)}, urls)
    assert_received {:fetch, @product}
    refute_received {:fetch, _}
  end

  test "bounds the number of page requests and rotates across the sitemap" do
    urls = for i <- 1..10, do: @site <> "/avena-#{i}-g"
    assert {:ok, foods, 8} = scan(&{:ok, sample(&1)}, urls)
    assert Enum.map(foods, & &1["source"]) == Enum.take(urls, 8)
    for _ <- 1..7, do: assert_received({:wait, 2000})
    refute_received {:wait, _}
    assert {:ok, last, 0} = scan(&{:ok, sample(&1)}, urls, 8)
    assert Enum.map(last, & &1["source"]) == Enum.drop(urls, 8)
  end

  test "handles network failures and changed HTML without inventing products" do
    assert {:ok, [], 0} = scan(fn _ -> {:error, :missing} end)
    assert {:error, :koro_products} = scan(fn _ -> {:error, :timeout} end)
    assert {:error, :koro_layout} = scan(fn _ -> {:ok, "<h1>Server error</h1>"} end)
    assert {:error, :koro_layout} = scan(fn _ -> {:ok, sample(@site <> "/other-1-g")} end)

    assert {:error, :koro_sitemap} =
             Koro.scan(0, fn @index -> {:ok, xml(["https://other.invalid/xx.xml.gz"])} end)
  end

  test "invalid or oversized compressed sitemap is rejected" do
    for blob <- [<<31, 139, 1>>, :zlib.gzip(xml([@product]) <> String.duplicate("x", 2_000_001))] do
      assert {:error, :koro_sitemap} =
               Koro.scan(0, fn
                 @index -> {:ok, xml([@gz])}
                 @gz -> {:ok, blob}
               end)
    end
  end

  test "stops immediately on a rate limit, avoiding subsequent downloads" do
    assert {:error, :rate_limit} =
             scan(fn _ -> {:error, :rate_limit} end, [@product, @site <> "/second-1-kg"])

    assert_received {:fetch, @product}
    refute_received {:fetch, _}
    assert {:error, :rate_limit} = Koro.scan(0, fn @index -> {:error, :rate_limit} end)
  end

  test "skips mismatched mass/volume labels and explicitly unavailable products" do
    out =
      ~s|<script type="application/ld+json" data-hid="product-jsonld">{"availability":"https://schema.org/OutOfStock"}</script>|

    assert {:ok, [], 0} = scan(fn url -> {:ok, out <> sample(url)} end)
    assert {:ok, [], 0} = scan(fn url -> {:ok, String.replace(sample(url), "1 kg", "1 l")} end)
  end
end
