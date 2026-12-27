defmodule DispensaWeb.ProductsBrowseLiveTest do
  @moduledoc "Catalogue browsing and private kitchen interactions."
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  import DispensaWeb.ProductsLiveFixtures
  alias Dispensa.{Discovery, Kitchen, Kitchens, Repo}

  setup context do
    browser = Kitchens.isolated_live()
    if context[:curated_catalog], do: Kitchens.curated_catalog()
    browser
  end

  test "the reviewed retail pack opens the portion comparison without changing stock", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    before = body(scope)
    view = conn |> open() |> search("focaccelle")
    view |> element(".row[phx-value-id=off-80417927]") |> render_click()
    assert has_element?(view, "#profilo-alimento", "33 g")
    assert has_element?(view, "#profilo-alimento", "20 g di proteine")
    assert body(scope)["stock"] == before["stock"]
  end

  # -------------------------------------------------------------- catalogue

  test "one product is found by name, label or retailer code, with its traces", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    view = open(conn)

    for query <- ["pane pita", "9000454", "6020682"],
        do:
          assert("ld-pane-pita" in ids(search(view, query), "section[aria-label=Risultati] .row"))

    view |> element(".row[phx-value-id=ld-pane-pita]") |> render_click()
    assert has_element?(view, "#prodotto", "polvere di acerola")
    assert has_element?(view, "#prodotto", "Possibili tracce: Uova, arachidi, soia, latte")

    assert has_element?(
             view,
             "#prodotto a[href*='front_it.14.full.jpg']",
             "Foto degli ingredienti"
           )

    assert has_element?(view, "#prodotto", "circa 160 g")
  end

  test "foods avoided in the plan remain searchable but never recommended", %{
    scope: scope,
    conn: conn
  } do
    ready(
      scope,
      &(&1
        |> Map.put("stores", %{"preferred" => ["MD"], "strict" => true})
        |> put_in(["plan", "avoid"], ["legumi", "lenticchie", "borlotti", "fave"]))
    )

    view = open(conn)
    shown = ids(view, "section[aria-label^='Mai provati'] .row")
    excluded = Dispensa.Plan.containing(Discovery.current().foods, body(scope)["plan"]["avoid"])
    assert shown != []
    assert Enum.all?(shown, &(&1 not in excluded))
    id = "off-8019730056692"
    assert id in excluded
    assert id in ids(search(view, "8019730056692"), "section[aria-label=Risultati] .row")
  end

  test "browsing by kind and paging never change the kitchen", %{scope: scope, conn: conn} do
    ready(scope)
    before = Kitchen.load(scope)
    view = open(conn)
    view |> element(".band-links a[data-band=V]") |> render_click()
    assert length(ids(view, "section[aria-label=Risultati] .row")) == 30
    view |> element("button[phx-click=more]") |> render_click()
    assert length(ids(view, "section[aria-label=Risultati] .row")) == 60
    foods = Map.merge(Dispensa.Catalog.pending(), Discovery.current().foods)

    for id <- ids(view, "section[aria-label=Risultati] .row"),
        do: assert(Dispensa.Bands.info(foods[id]).band == "V")

    assert Kitchen.load(scope) == before
    assert has_element?(search(view, "zzzz"), ".block", "Nel catalogo non c’è")
  end

  @tag :curated_catalog
  test "votes make the lists of favourites and of what is excluded", %{scope: scope, conn: conn} do
    ready(scope)
    view = open(conn, "?cerca=tempeh")
    view |> element(".row[phx-value-id=tempeh]") |> render_click()
    view |> element("#prodotto button[phx-click=rate][phx-value-vote='5']") |> render_click()
    assert body(scope)["ratings"] == %{"tempeh" => 5}
    assert ids(open(conn, "?vista=preferiti"), "section[aria-label=Risultati] .row") == ["tempeh"]
    # The same vote again takes it back.
    view |> element("#prodotto .votes button[aria-pressed=true]") |> render_click()
    assert body(scope)["ratings"] == %{}
    view |> element("#prodotto button[phx-click=rate][phx-value-vote='1']") |> render_click()
    render_async(view, 40_000)
    assert ids(open(conn, "?vista=esclusi"), "section[aria-label=Risultati] .row") == ["tempeh"]
    assert has_element?(open(conn, "?vista=preferiti"), ".block", "Quando voti")
  end

  test "a bottle of soy sauce cannot be marked for use in one meal", %{scope: scope, conn: conn} do
    ready(scope)

    for {query, id} <- [
          {"tamari", "es-405002"},
          {"salsa di soia", "tg-kikkoman-salsa-di-soia-con-il-43-di-sale-in-meno"}
        ] do
      view = open(conn, "?cerca=#{query}")
      view |> element(".row[phx-value-id='#{id}']", "150 ml") |> render_click()
      assert has_element?(view, "#prodotto", Discovery.current().foods[id]["name"])
      refute has_element?(view, "#prodotto input[phx-click=whole]")
      before = Kitchen.load(scope)
      render_click(view, "whole", %{"id" => id})
      assert Kitchen.load(scope) == before
    end
  end

  @tag :curated_catalog
  test "a product goes to the list or to the pantry from its sheet", %{scope: scope, conn: conn} do
    ready(scope)
    view = open(conn, "?cerca=lievito alimentare")
    view |> element(".row[phx-value-id=lievito]") |> render_click()
    view |> element("#prodotto button", "Metti in lista") |> render_click()
    view |> element("#prodotto button", "Metti in lista") |> render_click()
    assert [%{"food" => "lievito"}] = body(scope)["list"]
    view |> element("#prodotto button", "Ce l’ho in casa") |> render_click()
    assert body(scope)["stock"]["lievito"] == Discovery.current().foods["lievito"]["pack"]
    view |> element("button[phx-click=undo]") |> render_click()
    assert body(scope)["stock"] == %{}
  end

  # ------------------------------------------------------ personal products

  @tag :curated_catalog
  test "a personal product is checked, private and never proposed", %{scope: scope, conn: conn} do
    ready(scope)
    view = open(conn, "?vista=miei")
    assert render(view) =~ "Non hai ancora aggiunto prodotti tuoi"
    view |> element("header button", "Aggiungi un prodotto") |> render_click()

    view |> form("#nuovo form.stack", %{entry() | "kcal" => "2000"}) |> render_submit()
    assert has_element?(view, "#errore, [role=alert]", ~r/kcal|energia|valori/i)
    assert body(scope)["foods"] == %{}

    view |> form("#nuovo form.stack", entry()) |> render_submit()

    assert [%{"id" => id, "name" => "Hummus di prova", "manual_only" => true}] =
             Map.values(body(scope)["foods"])

    assert has_element?(view, "#prodotto", "È un prodotto tuo")
    refute is_map_key(Discovery.current().foods, id)
    refute Dispensa.Planner.suggestible_food?(id, body(scope)["foods"][id])
    assert ids(open(conn, "?vista=miei"), "section[aria-label=Risultati] .row") == [id]

    view |> element("#prodotto button", "Correggi la scheda") |> render_click()
    view |> form("#nuovo form.stack", %{"name" => "Hummus corretto"}) |> render_submit()
    assert [%{"id" => ^id, "name" => "Hummus corretto"}] = Map.values(body(scope)["foods"])
  end

  test "archive filter survives paging and search without changing the kitchen", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    before = Kitchen.load(scope)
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
    assert Kitchen.load(scope) == before
  end

  test "the Carrefour archive filter opens a dated official source without changing the kitchen",
       %{scope: scope, conn: conn} do
    ready(scope)
    before = Kitchen.load(scope)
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
    assert Kitchen.load(scope) == before
  end

  test "verified private labels identify a retailer while unverified hints still need confirmation",
       %{
         scope: scope,
         conn: conn
       } do
    ready(scope)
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

  test "promoted cards disclose the evidence and usable quantities without saving", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    before = Kitchen.load(scope)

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
    assert Kitchen.load(scope) == before
  end

  test "the archive is only read until a card is completed by hand", %{scope: scope, conn: conn} do
    ready(scope)
    before = Kitchen.load(scope)
    view = open(conn, "?vista=archivio&cerca=seitan")
    assert has_element?(view, "section[aria-label=Archivio] .how-many", "84")
    assert has_element?(view, "button[phx-value-dir=prev][disabled]")
    view |> element("button[phx-value-dir=next]") |> render_click()
    refute has_element?(view, "button[phx-value-dir=prev][disabled]")
    # A code that is not on this page opens nothing.
    render_click(view, "archive-open", %{"code" => "8030582509570"})
    refute has_element?(view, "#nuovo")

    view = card(conn, "8001310005435")
    # The unit is not on the card: it is asked, not guessed.
    assert has_element?(view, "#nuovo select[name=unit] option[value=''][selected]")
    assert has_element?(view, "#nuovo input[name=pack][value='']")
    refute has_element?(view, "#codice-form")
    assert Kitchen.load(scope) == before
    assert Repo.aggregate(Oban.Job, :count) == 0
  end

  test "a personal product is not saved over a change made elsewhere", %{scope: scope, conn: conn} do
    ready(scope)
    view = card(conn, "3270190022510")
    doc = Kitchen.load(scope)
    {:ok, saved} = Kitchen.save(doc, put_in(doc.body, ["stock", "riso"], 100))
    view |> form("#nuovo form.stack") |> render_submit()
    assert render(view) =~ "altro dispositivo"
    assert Kitchen.load(scope) == saved
  end

  test "products list and sheet show the product's own name instead of the generic kind", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    view = open(conn, "?cerca=ceci+vapore")
    assert has_element?(view, ".row[phx-value-id=ceci] b", "Ceci al vapore, sgocciolati")
    view |> element(".row[phx-value-id=ceci]") |> render_click()
    assert has_element?(view, "#prodotto h1", "Ceci al vapore, sgocciolati")
    refute has_element?(view, "#prodotto .product-id p:not(.muted)")
    assert has_element?(view, "#prodotto .kind", "ceci")
  end

  test "search retains only the visible page and resets on a new query", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    view = open(conn, "?cerca=tofu")
    first = :sys.get_state(view.pid).socket.assigns
    assert first.total > 60
    assert length(first.found) == 30
    view |> element("button[phx-click=more]") |> render_click()
    next = :sys.get_state(view.pid).socket.assigns
    assert next.total == first.total
    assert Enum.take(next.found, 30) == first.found
    assert length(next.found) == 60
    search(view, "zzzzzzzzzzzz")
    assert %{found: [], limit: 30, total: 0} = :sys.get_state(view.pid).socket.assigns
  end
end
