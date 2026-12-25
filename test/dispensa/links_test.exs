defmodule Dispensa.LinksTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Barcode, Links}
  alias Dispensa.Links.Page

  @url "https://www.negozio.example/prodotti/crema-di-prova"
  @page """
  <html><head><title>Crema di prova | Negozio</title>
  <script type="application/ld+json">
  {"@graph":[{"@type":"Product","name":"Crema di prova | 500 g","brand":{"name":"Marca &amp; prova"},"gtin13":"4006381333931"}]}
  </script></head><body>
  <a href="/x">Ingredienti per ricette</a><a href="/y">Tutte le offerte</a>
  <h1>Crema di prova | 500 g</h1>
  <p>Fonte di proteine (22 g/100 g)</p>
  <table>
  <tr><td>Ingredienti</td><td><span>Mandorle, sale</span></td></tr>
  <tr><td>Conservazione</td><td>Luogo fresco</td></tr></table>
  <h3>Valori nutrizionali medi</h3><table>
  <tr><th></th><th>per 100 g</th></tr>
  <tr><td>Valore energetico (in kj/kcal)</td><td>2822 / 682</td></tr>
  <tr><td>Grassi</td><td>57 g</td></tr>
  <tr><td>di cui acidi grassi saturi</td><td>4,7 g</td></tr>
  <tr><td>Carboidrati</td><td>16 g</td></tr>
  <tr><td>di cui zuccheri</td><td>5,2 g</td></tr>
  <tr><td>Fibra alimentare</td><td>8,4 g</td></tr>
  <tr><td>Proteine</td><td>22 g</td></tr>
  <tr><td>Sale</td><td>0,5 g</td></tr></table>
  </body></html>
  """

  @row "<tr><td>Ingredienti</td><td><span>Mandorle, sale</span></td></tr>"

  defp nothing(_), do: {:error, "assente"}
  defp page(html), do: fn url -> {:ok, html, url} end

  test "finds the address in a shared text and drops the tracking" do
    assert Links.find("Guarda qui: https://negozio.example/p/1?utm_source=x&id=2, bello") ==
             "https://negozio.example/p/1?id=2"

    assert Links.find("http://negozio.example/p") == "https://negozio.example/p"

    for text <- ["tofu", "", nil, "ftp://negozio.example", "https://localhost/x"],
        do: refute(Links.find(text))
  end

  test "reads name, pack, ingredients and the values for 100 g" do
    assert {:ok, draft} = Links.lookup(@url, page(@page), &nothing/1)

    assert %{
             "name" => "Crema di prova",
             "brand" => "Marca & prova",
             "barcode" => "4006381333931",
             "pack" => 500,
             "ingredients" => "Mandorle, sale",
             "kcal" => 682,
             "protein" => 22,
             "carbs" => 16,
             "fat" => 57,
             "saturated" => 4.7,
             "salt" => 0.5,
             "unit" => "g",
             "source" => @url,
             "verdict" => "review",
             "missing" => []
           } = draft

    refute draft["off_source"]
  end

  test "a list of separate elements is read whole, or left uncertain" do
    read = fn html ->
      {:ok, draft} = Links.lookup(@url, page(String.replace(@page, @row, html)), &nothing/1)
      draft
    end

    items = "<ul><li>Farina di frumento</li><li>Latte</li><li>Zucchero</li></ul>"
    draft = read.("</table><h2>Ingredienti</h2>#{items}<table>")
    assert draft["ingredients"] == "Farina di frumento, Latte, Zucchero"
    assert draft["verdict"] == "blocked"

    items = "<ul><li>Farina di frumento</li><li>Preparazione a base di latte</li></ul>"
    draft = read.("</table><h2>Ingredienti</h2>#{items}<table>")
    assert draft["verdict"] == "blocked"

    for tag <- ~w(p div) do
      items = for name <- ~w(Mandorle Latte Zucchero), do: "<#{tag}>#{name}</#{tag}>"
      draft = read.("</table><h2>Ingredienti</h2>#{items}<table>")
      assert draft["ingredients"] == "Mandorle"
      assert draft["verdict"] == "review"
    end

    # A menu is not a list, whatever it holds.
    assert nil ==
             Links.ingredients(
               Links.text("<ul><li><a>Ingredienti</a></li><li><a>Semi, farine</a></li></ul>")
             )
  end

  test "a suggested product never lends its label" do
    page = String.replace(@page, "Mandorle, sale", "Latte, zucchero")
    other = "<h2>Consigliato</h2><p>Ingredienti: Ceci, acqua, sesamo, sale</p>"
    {:ok, draft} = Links.lookup(@url, page(page <> other), &nothing/1)
    assert %{"ingredients" => "Latte, zucchero", "verdict" => "blocked"} = draft

    {:ok, draft} = Links.lookup(@url, page(@page <> other), &nothing/1)
    assert %{"ingredients" => "Mandorle, sale", "verdict" => "review"} = draft

    table =
      "<p>Per 100 g</p><p>120 kcal</p><p>Grassi 4 g</p><p>Carboidrati 11 g</p><p>Proteine 10 g</p>"

    {:ok, draft} = Links.lookup(@url, page(@page <> table), &nothing/1)
    refute draft["kcal"]
  end

  test "a barcode found elsewhere in the page is only a hint" do
    page = @page |> String.replace(~s(,"gtin13":"4006381333931"), "") |> String.replace(@row, "")
    page = page <> "<h2>Consigliato</h2><p>EAN: 4006381333931</p>"
    off = fn name -> fn _ -> {:ok, %{"name" => name, "ingredients" => "Ceci, sale"}} end end

    {:ok, draft} = Links.lookup(@url, page(page), off.("Hummus classico"))
    refute draft["barcode"]
    assert %{"ingredients" => "", "verdict" => "review"} = draft

    {:ok, draft} = Links.lookup(@url, page(page), off.("La crema di prova"))
    assert %{"barcode" => "4006381333931", "ingredients" => "Ceci, sale"} = draft
    assert %{"verdict" => "review"} = draft
  end

  test "among several declared products the page names its own" do
    other = ~s({"@type":"Product","name":"Hummus classico","gtin13":"8002114990026"},)
    html = String.replace(@page, ~s({"@graph":[), ~s({"@graph":[) <> other)
    {:ok, draft} = Links.lookup(@url, page(html), &nothing/1)
    assert %{"name" => "Crema di prova", "barcode" => "4006381333931"} = draft
  end

  test "a later barcode never mixes two products" do
    draft = %{
      "link" => @url,
      "source" => @url,
      "barcode" => "1",
      "name" => "A",
      "pack" => 500,
      "ingredients" => "Ceci",
      "store" => "Lidl"
    }

    found = %{"barcode" => "2", "name" => "B", "kcal" => 100, "pack" => nil, "ingredients" => ""}
    merged = draft |> Links.searching("2") |> Links.merge(found)
    assert %{"name" => "B", "store" => "Lidl", "barcode" => "2"} = merged
    refute merged["pack"] || merged["ingredients"]
    assert %{"pack" => 500} = Links.searching(draft, "1")
  end

  test "the macros stay together when the second source is incomplete" do
    page = %{"link" => @url, "barcode" => "1", "name" => "A", "unit" => "g", "fiber" => 3}
    page = Map.merge(page, %{"kcal" => 220, "protein" => 7, "carbs" => 15, "fat" => 14})
    half = %{"barcode" => "1", "name" => "A", "protein" => 0, "carbs" => 0, "fat" => 24}
    assert %{"kcal" => 220, "protein" => 7, "fat" => 14, "fiber" => 3} = Links.merge(page, half)

    whole = Map.put(half, "kcal", 216)
    assert %{"kcal" => 216, "protein" => 0, "fat" => 24} = merged = Links.merge(page, whole)
    refute merged["fiber"]
  end

  test "a unit other than grams is converted or left unknown" do
    read = fn salt ->
      html = String.replace(@page, "<td>Sale</td><td>0,5 g</td>", salt)
      {:ok, draft} = Links.lookup(@url, page(html), &nothing/1)
      assert draft["kcal"] == 682
      draft["salt"]
    end

    assert read.("<td>Sale</td><td>50 mg</td>") == 0.05
    assert read.("<td>Sale 50 mg</td>") == 0.05
    assert read.("<td>Sale</td><td>50</td><td>mg</td>") == 0.05
    assert read.("<td>Sale</td><td>1200mg</td>") == 1.2
    assert read.("<td>Sale (mg)</td><td>50</td>") == nil
    assert read.("<td>Sale</td><td>50 µg</td>") == nil
    assert read.("<td>Sale</td><td>0,5</td>") == 0.5
  end

  test "two halves of different tables never make one label" do
    first = "Per 100 g\nEnergia\n220 kcal\nGrassi\n14 g\ndi cui polioli\n0 g\n"
    second = "Carboidrati\n15 g\nProteine\n7 g"
    assert %{"kcal" => 220} = Links.nutrition(first <> second)
    assert Links.nutrition(first <> "Consigliato\n" <> second) == %{}
    assert Links.nutrition(first <> "Hummus\n250 g\n" <> second) == %{}
    assert Links.nutrition(first <> "Consigliato\nHummus\nPer 100 g\n" <> second) == %{}
  end

  test "a serving column is never read as 100 g" do
    values =
      "Energia\n205 kcal\n682 kcal\nGrassi\n17,1 g\n57 g\nCarboidrati\n4,8 g\n16 g\nProteine\n6,6 g\n22 g"

    for head <- [
          "Fonte di proteine (22 g per 100 g)\nPer porzione (30 g)\nPer 100 g\n",
          "Fonte di proteine (22 g per 100 g)\nPer porzione\n",
          "Proteine 22 g per 100 g\n30 g\n100 g\n",
          "Valori\n30 g\n100 g\n"
        ],
        do: assert(Links.nutrition(head <> values) == %{}, head)

    values =
      "Energia\n682 kcal\n205 kcal\nGrassi\n57 g\n17,1 g\nCarboidrati\n16 g\n4,8 g\nProteine\n22 g\n6,6 g"

    assert %{"kcal" => 682, "fat" => 57} =
             Links.nutrition("Valori\nPer 100 g\nPer porzione (30 g)\n" <> values)
  end

  test "two tables that disagree only on the salt leave it unknown" do
    table = fn salt ->
      "Per 100 g\nEnergia\n220 kcal\nGrassi\n14 g\nCarboidrati\n15 g\nProteine\n7 g\nSale\n#{salt} g\n"
    end

    assert %{"salt" => 0.1} = Links.nutrition(table.("0,1") <> "Consigliato\n" <> table.("0,1"))
    read = Links.nutrition(table.("0,1") <> "Consigliato\n" <> table.("3"))
    assert %{"kcal" => 220, "fat" => 14} = read
    refute read["salt"]
  end

  test "values that do not agree with the energy are not read" do
    html = String.replace(@page, "2822 / 682", "900 / 215")
    assert {:ok, draft} = Links.lookup(@url, page(html), &nothing/1)
    refute draft["kcal"] || draft["fat"]
    assert "calorie" in draft["missing"]
  end

  test "a serving column before the one for 100 g is refused" do
    text = "Per porzione\nper 100 g\n682 kcal\nGrassi\n57 g\nCarboidrati\n16 g\nProteine\n22 g"
    assert Links.nutrition(text) == %{}
    assert %{"kcal" => 682} = Links.nutrition(String.replace(text, "Per porzione\n", ""))
  end

  test "Open Food Facts completes a page without mixing the four macros" do
    html = String.replace(@page, "2822 / 682", "non indicato")

    off = fn "4006381333931" ->
      {:ok,
       %{
         "name" => "Altro nome",
         "ingredients" => "Mandorle",
         "kcal" => 600,
         "protein" => 20,
         "carbs" => 10,
         "fat" => 53,
         "unit" => "g",
         "source" => "https://it.openfoodfacts.org/product/4006381333931",
         "verdict" => "compatible"
       }}
    end

    assert {:ok, draft} = Links.lookup(@url, page(html), off)
    assert %{"name" => "Crema di prova", "kcal" => 600, "protein" => 20, "fat" => 53} = draft
    assert draft["off_source"] =~ "openfoodfacts"
    assert draft["source"] == @url
  end

  test "a closed shop leaves its barcode or the name in the address" do
    closed = fn _ -> {:error, :closed} end
    url = "https://www.carrefour.it/p/crema-di-prova-4006381333931.html"

    off = fn "4006381333931" ->
      {:ok, %{"name" => "Crema", "verdict" => "review", "source" => "https://off.example"}}
    end

    assert {:ok, %{"name" => "Crema", "closed" => true, "store" => "Carrefour"}} =
             Links.lookup(url, closed, off)

    assert {:ok, %{"name" => "Crema di prova", "partial" => reason, "verdict" => "review"}} =
             Links.lookup(url, closed, &nothing/1)

    assert reason =~ "non permette"
    assert {:error, _} = Links.lookup(@url, closed, &nothing/1)
    assert {:error, message} = Links.lookup(url, fn _ -> {:error, :missing} end, &nothing/1)
    assert message =~ "non esiste più"
  end

  test "the empty shell of a shop never becomes a product" do
    shell = page("<html><title>Negozio spesa online</title><body></body></html>")
    assert {:error, message} = Links.lookup(@url, shell, &nothing/1)
    assert message =~ "non ho trovato un prodotto"

    url =
      "https://spesaonline.esselunga.it/commerce/nav/supermercato/store/prodotto/123/tofu-prova"

    assert {:ok, %{"name" => "Tofu prova", "store" => "Esselunga"}} = Links.lookup(url, shell)
  end

  test "an Open Food Facts address is read by its barcode" do
    url = "https://world.openfoodfacts.org/product/4006381333931/crema"
    off = fn "4006381333931" -> {:ok, %{"name" => "Crema", "ingredients" => ""}} end
    never = fn _ -> flunk("The page is not needed") end
    assert {:ok, %{"missing" => missing}} = Links.lookup(url, never, off)
    assert "ingredienti" in missing
    assert {:error, _} = Links.lookup("https://it.openfoodfacts.org/cos-e", never, off)
  end

  test "recognises a product already known by code, page or shop number" do
    foods = %{
      "a" => %{"barcode" => Barcode.normalize("4006381333931")},
      "b" => %{"source" => "https://spesaonline.esselunga.it/nav/store/prodotto/55/vecchio-nome"},
      "c" => %{"source" => "https://negozio.example/c", "duplicate_of" => "a"}
    }

    assert Links.known(foods, "https://it.openfoodfacts.org/product/4006381333931/x") == "a"

    assert Links.known(foods, "https://spesaonline.esselunga.it/nav/store/prodotto/55/nuovo") ==
             "b"

    refute Links.known(foods, "https://negozio.example/c")
  end

  test "the server never opens its own network" do
    for url <- [
          "https://localhost/x",
          "https://127.0.0.1/x",
          "https://[::1]/x",
          "https://negozio.example:8443/x",
          "https://a:b@negozio.example/x",
          "file:///etc/passwd"
        ],
        do: assert({:error, :refused} = Page.get(url, fn _ -> flunk("resolved") end))

    for address <- [{127, 0, 0, 1}, {10, 1, 2, 3}, {169, 254, 169, 254}, {192, 168, 1, 1}] do
      # One private address among public ones is enough to refuse.
      assert {:error, :refused} = Page.get(@url, fn _ -> [{151, 115, 132, 10}, address] end)
    end

    assert Page.public?({151, 115, 132, 10})
  end
end
