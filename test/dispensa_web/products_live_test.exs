defmodule DispensaWeb.ProductsLiveTest do
  @moduledoc "Shared catalogue changes and owner barcode verification."
  use ExUnit.Case, async: false
  import Phoenix.LiveViewTest
  import DispensaWeb.ProductsLiveFixtures
  alias Dispensa.{Barcode, Discovery, Kitchen, Kitchens, LookupWorker, Repo}
  alias Dispensa.Discovery.Off
  alias Ecto.Adapters.SQL.Sandbox

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    %{conn: Kitchens.sign_in()}
  end

  test "search opens incomplete shared labels without an invented protein value", %{conn: conn} do
    ready(:home)
    # Pick an actual missing table. A fixed SKU can become usable on the next import.
    card =
      Dispensa.Catalog.pending()
      |> Map.values()
      |> Enum.filter(
        &(is_binary(&1["barcode"]) and &1["nutrition_issue"] == "missing_table" and
            is_nil(&1["protein"]) and is_list(&1["article_codes"]))
      )
      |> Enum.min_by(& &1["barcode"])

    view = open(conn, "?cerca=" <> card["barcode"])
    button = element(view, "[phx-click=retail-card][phx-value-id='#{card["id"]}']")
    render_click(button)
    assert has_element?(view, "#retail-card h2", card["name"])
    assert has_element?(view, "#retail-card", "—")
    refute has_element?(view, "#retail-card [phx-click=at-home]")
    view |> element("#retail-card .round.close") |> render_click()
    refute has_element?(view, "#retail-card")
  end

  test "a dry herb with a generic estimate now opens as a usable product", %{conn: conn} do
    ready(:home)
    view = open(conn, "?cerca=80655473")
    assert has_element?(view, "[phx-click=product]", "Rosmarino")
    refute has_element?(view, "[phx-click=retail-card]", "Rosmarino")
  end

  test "products never tried are ranked with their reasons, gaps included", %{conn: conn} do
    # Isolate the synthetic ranking from the changing Fresh assortment.
    base = %{
      "store" => "Amazon Fresh",
      "unit" => "g",
      "pack" => 200,
      "kcal" => 110,
      "protein" => 20,
      "carbs" => 2,
      "fat" => 2,
      "fiber" => 4,
      "salt" => 0.2,
      "ingredients" => "Soia, acqua",
      "estimated" => false,
      "source" => "https://example.org/prova",
      "added_at" => 1_797_840_000
    }

    added =
      for {id, changes} <- [
            {"off-completo", %{"name" => "Tofu affumicato"}},
            {"off-ignoto", %{"name" => "Tempeh", "fiber" => nil, "salt" => nil}},
            {"off-latte", %{"name" => "Fiocchi di latte", "ingredients" => "Latte, sale"}},
            {"off-crudo", %{"name" => "Tofu naturale", "requires_cooking" => true}},
            {"off-votato", %{"name" => "Ceci lessati"}}
          ],
          into: %{},
          do: {id, base |> Map.merge(%{"id" => id, "brand" => id}) |> Map.merge(changes)}

    Repo.insert!(%Kitchen{key: "catalog.v1.barcode", body: %{"added" => added}})
    # The catalogue is refreshed as it is when a product passes the checks.
    Discovery.notify()
    snapshot = Discovery.current()

    fixture =
      Map.reject(snapshot.foods, fn {id, food} ->
        not Map.has_key?(added, id) and "Amazon Fresh" in Dispensa.Stores.outlets(food)
      end)

    Mimic.verify_on_exit!()
    Mimic.stub(Discovery, :current, fn -> %{snapshot | foods: fixture} end)

    ready(
      :home,
      &(&1
        |> Map.put("stores", %{"preferred" => ["Amazon Fresh"], "strict" => false})
        |> put_in(["ratings", "off-votato"], 5))
    )

    view = open(conn)
    shown = ids(view, "section[aria-label^='Mai provati'] .row")
    assert "off-completo" in shown
    assert "off-ignoto" in shown
    for id <- ~w(off-latte off-votato), do: refute(id in shown)
    assert has_element?(view, "[phx-value-id=off-completo]", "g di proteine")
    assert has_element?(view, "[phx-value-id=off-ignoto]", "dato mancante: fibre e sale")
    view |> element("[phx-value-id=off-completo]") |> render_click()
    assert has_element?(view, "#prodotto", "Tofu")
    assert body(:home)["ratings"] == %{"off-votato" => 5}
  end

  test "a barcode is looked up beside the page, sending only the code", %{conn: conn} do
    ready(:home)
    view = open(conn)
    render_click(view, "new")
    view |> form("#codice-form", code: "12") |> render_submit()
    assert render(view) =~ "Controlla le cifre"
    assert Repo.aggregate(Oban.Job, :count) == 0

    view |> form("#codice-form", code: "1234 5670") |> render_submit()
    [job] = Repo.all(Oban.Job)
    assert %{"code" => "12345670", "topic" => topic, "candidate" => false} = job.args
    assert map_size(job.args) == 3
    assert has_element?(view, "#nuovo button[disabled]", "Cerco…")

    draft =
      Barcode.draft(
        %{
          "product_name_it" => "Latte",
          "ingredients_text_it" => "Latte",
          "quantity" => "500 ml",
          "nutriments" => %{
            "energy-kcal_100g" => 64,
            "proteins_100g" => 3,
            "carbohydrates_100g" => 5,
            "fat_100g" => 3.5
          }
        },
        "12345670"
      )

    assert draft["verdict"] == "blocked"
    Phoenix.PubSub.broadcast(Dispensa.PubSub, topic, {:preview, topic, {:ok, draft}})
    # Not vegan: said, never forced into the catalogue, free for personal use.
    assert has_element?(view, "#nuovo .note", "animale")
    view |> form("#nuovo form.stack", %{"store" => "Lidl"}) |> render_submit()

    assert [%{"barcode" => "12345670", "name" => "Latte", "manual_only" => true}] =
             Map.values(body(:home)["foods"])
  end

  test "a code nobody knows leaves the form open to write the values by hand", %{conn: conn} do
    ready(:home)
    view = open(conn)
    render_click(view, "new")
    view |> form("#codice-form", code: "11111111") |> render_submit()
    [job] = Repo.all(Oban.Job)
    assert :ok = LookupWorker.perform(job)
    assert has_element?(view, "#nuovo")
    refute has_element?(view, "#nuovo button[disabled]")
    assert body(:home)["foods"] == %{}
  end

  test "an indexed product whose label passes the checks joins the catalogue", %{conn: conn} do
    ready(:home)
    before = Kitchen.load(:home)
    {row, view, topic} = candidate(conn)
    finish(row, topic, "Ceci, aromi, E471")
    assert has_element?(view, "#prodotto", "Prova del catalogo")
    assert Kitchen.load(:home) == before
    assert Discovery.current().foods["off-" <> row["barcode"]]
  end

  test "an uncertain label waits for a person, with the values already read", %{conn: conn} do
    ready(:home)
    {row, view, topic} = candidate(conn)
    finish(row, topic, "Ceci, acqua e sale", ["en:milk"])
    assert has_element?(view, "#nuovo input[name=kcal][value='130']")
    render_click(view, "close")
    render_click(view, "candidate", %{"code" => row["barcode"]})
    assert has_element?(view, "#nuovo input[name=protein][value='8']")
    # Checked once: opening it again does not ask Open Food Facts twice.
    assert Repo.aggregate(Oban.Job, :count) == 1
    assert body(:home)["foods"] == %{}
  end

  test "a refused label can still be a personal product", %{conn: conn} do
    ready(:home)
    {row, view, topic} = candidate(conn)
    finish(row, topic, "Latte, zucchero")
    assert has_element?(view, "#nuovo .note", "Non entra nelle proposte automatiche")
    refute Discovery.current().foods["off-" <> row["barcode"]]
    view |> form("#nuovo form.stack", Map.delete(entry(), "store")) |> render_submit()
    assert [%{"manual_only" => true, "barcode" => barcode}] = Map.values(body(:home)["foods"])
    assert barcode == row["barcode"]
  end

  test "an answer that comes after the sheet is closed opens nothing", %{conn: conn} do
    ready(:home)
    {row, view, topic} = candidate(conn)
    render_click(view, "close")
    finish(row, topic, "Ceci, aromi, E471")
    render(view)
    refute has_element?(view, "[role=dialog] #nuovo, #nuovo")
  end

  # ---------------------------------------------------------------- archive

  test "a completed card keeps the warnings and is not added twice", %{conn: conn} do
    ready(:home)
    before = Kitchen.load(:home)
    code = "3270190022534"
    view = card(conn, code)
    assert has_element?(view, "#nuovo", "Origine vegetale incerta")
    assert has_element?(view, "#nuovo", "Possibili tracce: latte")

    view
    |> form("#nuovo form.stack", %{"pack" => "", "name" => "Zuppa di prova"})
    |> render_submit()

    assert has_element?(view, "#prodotto", "Possibili tracce")
    assert has_element?(view, "#prodotto", "Allergeni secondo Open Food Facts")
    saved = Kitchen.load(:home)

    assert [%{"barcode" => ^code, "manual_only" => true, "pack" => nil}] =
             Map.values(saved.body["foods"])

    assert Map.delete(before.body, "foods") == Map.delete(saved.body, "foods")
    assert has_element?(view, "button[phx-click=archive-open]", "Tra i tuoi prodotti")
    assert conn |> card(code) |> has_element?("#prodotto", "Zuppa di prova")
    # A card that is already in the catalogue opens the product, not a form.
    assert conn |> card("4260718291510") |> has_element?("#prodotto", "Cornetti di lenticchie")
    assert Kitchen.load(:home) == saved
  end

  test "a reference without a valid barcode stays findable and says so", %{conn: conn} do
    ready(:home)
    code = "05151811"
    view = card(conn, code)
    assert has_element?(view, "#nuovo .note", "resta senza codice a barre")

    view
    |> form("#nuovo form.stack", %{"name" => "Prova", "ingredients" => "Farina, zucchero"})
    |> render_submit()

    assert [%{"barcode" => nil}] = Map.values(body(:home)["foods"])
    assert conn |> card(code) |> has_element?("#prodotto", "Prova")
  end

  defp candidate(conn) do
    {code, row} =
      Discovery.current().candidates |> Enum.find(fn {_, f} -> f["store"] == "Lidl" end)

    view = conn |> open() |> search(code)
    view |> element("button[phx-click=candidate][phx-value-code='#{code}']") |> render_click()
    assert has_element?(view, "#nuovo [name=code][readonly]")
    [job] = Repo.all(Oban.Job)
    assert job.args["candidate"] and job.args["code"] == code
    {row, view, job.args["topic"]}
  end

  defp finish(row, topic, ingredients, allergens \\ []) do
    code = row["barcode"]

    product = %{
      "code" => code,
      "quantity" => "200 g",
      "ingredients_text_it" => ingredients,
      "allergens_tags" => allergens,
      "product_name_it" => "Prova del catalogo",
      "brands" => "Marca test",
      "nutriments" => %{
        "energy-kcal_100g" => 130,
        "proteins_100g" => 8,
        "fat_100g" => 2,
        "carbohydrates_100g" => 20
      }
    }

    result =
      Off.lookup(code, fn _ -> {:ok, Jason.encode!(%{"status" => 1, "product" => product})} end)

    Phoenix.PubSub.broadcast(Dispensa.PubSub, topic, {:preview, topic, result})
  end

  # ---------------------------------------------------------------- archive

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

    assert Stores.counts(earlier)["MD"] == 135
    assert Stores.counts(supplement)["MD"] == 21
    assert Stores.counts(foods)["MD"] == 156
    assert Stores.shop(foods["off-8019730009506"], ["MD"]) == "MD"

    assert [%{"barcode" => "4058094300502"} = food] =
             Enum.filter(Map.values(foods), &(&1["barcode"] == "4058094300502"))

    assert Stores.shop(food, ["MD"]) == "MD"
    assert Stores.shop(food, ["Coop"]) == "Coop"
  end

  test "archive filter survives paging and search without changing the kitchen", %{conn: conn} do
    ready()
    before = Kitchen.load(:home)
    view = open(conn, "?vista=archivio")
    view |> form("#negozio-archivio", shop: "MD") |> render_change()
    assert_patch(view, "/prodotti?vista=archivio&negozio=MD")
    assert has_element?(view, "section[aria-label=Archivio] .how-many", "85")
    view |> element("button[phx-value-dir=next]") |> render_click()
    assert has_element?(view, "section[aria-label=Archivio] .how-many", "85")
    search(view, "8000500426494")
    assert has_element?(view, "section[aria-label=Archivio]", "Nessuna scheda")
    search(view, "8019730069524")
    assert has_element?(view, "#negozio-archivio option[value=MD][selected]")
    assert has_element?(view, "button[phx-click=archive-open]", "In catalogo")
    view |> element("button[phx-click=archive-open]") |> render_click()
    assert has_element?(view, "#prodotto", "MD")
    refute has_element?(view, "#nuovo")
    view = open(conn, "?vista=archivio&negozio=MD&cerca=8019730052564")
    assert has_element?(view, "button[phx-click=archive-open]", "Da completare")
    view |> element("button[phx-click=archive-open]") |> render_click()
    assert has_element?(view, "#nuovo select[name=store] option[value=MD][selected]")
    assert Kitchen.load(:home) == before
  end

  test "the Carrefour archive filter opens a dated official source without changing the kitchen",
       %{conn: conn} do
    ready()
    before = Kitchen.load(:home)
    view = open(conn, "?vista=archivio&negozio=Carrefour&cerca=3083680978170")

    assert has_element?(
             view,
             "button[phx-click=archive-open]",
             "Negozio verificato dal catalogo · Carrefour"
           )

    view |> element("button[phx-click=archive-open]") |> render_click()
    assert has_element?(view, "#prodotto details", "24/12/2026")

    assert has_element?(
             view,
             "#prodotto details a[href^='https://www.carrefour.it/p/']",
             "Carrefour"
           )

    refute has_element?(view, "#prodotto details", "Segnalato da Open Food Facts · Carrefour")
    assert Kitchen.load(:home) == before
  end

  test "verified private labels identify a retailer while unverified hints still need confirmation",
       %{
         conn: conn
       } do
    ready()
    view = open(conn, "?vista=archivio&negozio=MD&cerca=8019730106243")

    assert has_element?(
             view,
             "button[phx-click=archive-open]",
             "Negozio verificato dal marchio · MD"
           )

    view |> element("button[phx-click=archive-open]") |> render_click()
    assert has_element?(view, "#prodotto", "Fagioli Red kidney")
    assert Discovery.current().foods["off-8019730106243"]["store"] == "MD"
    assert has_element?(view, "#prodotto details", "Negozio verificato dal marchio · MD")
    assert has_element?(view, "#prodotto a[href='https://www.mdspa.it/marchi-md/']")

    view = open(conn, "?vista=archivio&negozio=Aldi&cerca=4099200015323")
    assert has_element?(view, "button[phx-click=archive-open]", "solo marchio")
    view |> element("button[phx-click=archive-open]") |> render_click()
    assert has_element?(view, "#nuovo", "Verifica il negozio")
    assert has_element?(view, "#nuovo select[name=store] option[value=Altro][selected]")

    view = open(conn, "?vista=archivio&negozio=MD")
    view |> element("nav[aria-label=Elenchi] a", "Catalogo") |> render_click()
    assert_patch(view, "/prodotti")
    refute has_element?(view, "#negozio-archivio")
  end

  test "promoted cards disclose the evidence and usable quantities without saving", %{conn: conn} do
    ready()
    before = Kitchen.load(:home)

    for {code, text} <- [
          {"4056289451893", "V-Label Vegan"},
          {"4335619023314", "previa cottura"},
          {"4056489466581", "avviso di OFF sul latte"},
          {"8030582509570", "solo fra le possibili tracce"},
          {"8003440136744", "farina di frumento"},
          {"11994211", "Fiocchi di GRANO"},
          {"20968588", "11% tofu"},
          {"8017104008537", "Contorno surgelato, 5 minuti in padella"},
          {"4056489228561", "Peso netto 360 g, sgocciolato 230 g"},
          {"4056489545798", "Ingredienti da verificare"},
          {"8001440132087", "manca la lista"},
          {"17752275", "V-Label Vegan"},
          {"8017596122452", "Contiene o può contenere glutine"},
          {"8019730009865", "Peso netto 400 g, sgocciolato 240 g"}
        ] do
      view = open(conn, "?vista=archivio&cerca=#{code}")
      view |> element("button[phx-click=archive-open]") |> render_click()
      assert has_element?(view, "#prodotto details.label", text)

      if code == "4056289451893",
        do: assert(has_element?(view, "#prodotto p.note", "Cuoci i falafel prima del consumo"))
    end

    view = open(conn, "?vista=archivio&cerca=8007153006042")
    view |> element("button[phx-click=archive-open]") |> render_click()
    assert has_element?(view, "#prodotto", "Unità dedotta")
    assert has_element?(view, "#prodotto", "per 100 ml")
    assert has_element?(view, "#prodotto details.label", "manca la lista")

    view = open(conn, "?vista=archivio&cerca=8019730036366")
    view |> element("button[phx-click=archive-open]") |> render_click()
    assert has_element?(view, "#prodotto", "Formato della confezione sconosciuto")
    assert has_element?(view, "#prodotto button[phx-click=at-home]", "Aggiungi 100 g")
    assert has_element?(view, "#prodotto button[aria-label^='Aggiungi 50 g']")
    assert Kitchen.load(:home) == before
  end

  test "the archive is only read until a card is completed by hand", %{conn: conn} do
    ready()
    before = Kitchen.load(:home)
    view = open(conn, "?vista=archivio&cerca=seitan")
    assert has_element?(view, "section[aria-label=Archivio] .how-many", "84")
    assert has_element?(view, "button[phx-value-dir=prev][disabled]")
    view |> element("button[phx-value-dir=next]") |> render_click()
    refute has_element?(view, "button[phx-value-dir=prev][disabled]")
    # A code that is not on this page opens nothing.
    render_click(view, "archive-open", %{"code" => "8030582509570"})
    refute has_element?(view, "#nuovo")

    view = card(conn, "8000846002048")
    # The unit is not on the card: it is asked, not guessed.
    assert has_element?(view, "#nuovo select[name=unit] option[value=''][selected]")
    assert has_element?(view, "#nuovo input[name=pack][value='']")
    refute has_element?(view, "#codice-form")
    assert Kitchen.load(:home) == before
    assert Repo.aggregate(Oban.Job, :count) == 0
  end

  defp card(conn, code) do
    view = open(conn, "?cerca=#{code}")
    view |> element("button[phx-click=archive-open][phx-value-code='#{code}']") |> render_click()
    view
  end

  test "a completed card keeps the warnings and is not added twice", %{conn: conn} do
    ready()
    before = Kitchen.load(:home)
    code = "3270190022534"
    view = card(conn, code)
    assert has_element?(view, "#nuovo", "Origine vegetale incerta")
    assert has_element?(view, "#nuovo", "Possibili tracce: latte")

    view
    |> form("#nuovo form.stack", %{"pack" => "", "name" => "Zuppa di prova"})
    |> render_submit()

    assert has_element?(view, "#prodotto", "Possibili tracce")
    assert has_element?(view, "#prodotto", "Allergeni secondo Open Food Facts")
    saved = Kitchen.load(:home)

    assert [%{"barcode" => ^code, "manual_only" => true, "pack" => nil}] =
             Map.values(saved.body["foods"])

    assert Map.delete(before.body, "foods") == Map.delete(saved.body, "foods")
    assert has_element?(view, "button[phx-click=archive-open]", "Tra i tuoi prodotti")
    assert conn |> card(code) |> has_element?("#prodotto", "Zuppa di prova")
    # A card that is already in the catalogue opens the product, not a form.
    assert conn |> card("4260718291510") |> has_element?("#prodotto", "Cornetti di lenticchie")
    assert Kitchen.load(:home) == saved
  end

  test "a reference without a valid barcode stays findable and says so", %{conn: conn} do
    ready()
    code = "05151811"
    view = card(conn, code)
    assert has_element?(view, "#nuovo .note", "resta senza codice a barre")

    view
    |> form("#nuovo form.stack", %{"name" => "Prova", "ingredients" => "Farina, zucchero"})
    |> render_submit()

    assert [%{"barcode" => nil}] = Map.values(body()["foods"])
    assert conn |> card(code) |> has_element?("#prodotto", "Prova")
  end

  test "a personal product is not saved over a change made elsewhere", %{conn: conn} do
    ready()
    view = card(conn, "3270190022510")
    doc = Kitchen.load(:home)
    {:ok, saved} = Kitchen.save(doc, put_in(doc.body, ["stock", "riso"], 100))
    view |> form("#nuovo form.stack") |> render_submit()
    assert render(view) =~ "altro dispositivo"
    assert Kitchen.load(:home) == saved
  end

  test "products list and sheet show the product's own name instead of the generic kind", %{
    conn: conn
  } do
    ready()
    view = open(conn, "?cerca=ceci+vapore")
    assert has_element?(view, ".row[phx-value-id=ceci] b", "Ceci al vapore, sgocciolati")
    view |> element(".row[phx-value-id=ceci]") |> render_click()
    assert has_element?(view, "#prodotto h1", "Ceci al vapore, sgocciolati")
    refute has_element?(view, "#prodotto .product-id p:not(.muted)")
    assert has_element?(view, "#prodotto .kind", "ceci")
  end
end
