defmodule DispensaWeb.PantryLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Discovery, Kitchen, Kitchens, Planner}
  alias DispensaWeb.ProductsLiveFixtures
  @endpoint DispensaWeb.Endpoint

  @stock %{
    "tofu-affumicato" => 360,
    "tg-bonduelle-ratatouille" => 750,
    "tempeh" => 150,
    "funghi" => 400,
    "sedanini" => 250,
    "riso" => 500,
    "olio" => 400
  }

  setup context do
    browser = Kitchens.isolated_live()
    if context[:curated_catalog], do: Kitchens.curated_catalog()
    browser
  end

  defp body(scope), do: Kitchen.load(scope).body

  defp ready(scope, change \\ & &1) do
    Kitchens.ready(
      scope,
      &(&1 |> Kitchens.with_menu() |> Map.put("stock", @stock) |> change.())
    )
  end

  defp open(conn, path \\ "/casa") do
    {:ok, view, _} = live(conn, path)
    view
  end

  @tag :curated_catalog
  test "an empty pantry explains how it fills up", %{scope: scope, conn: conn} do
    ready(scope, &Map.put(&1, "stock", %{}))
    view = open(conn)
    assert render(view) =~ "Qui trovi quello che hai"
    refute has_element?(view, "a", "Cosa posso cucinare adesso")
    assert has_element?(view, "a", "Scontrino, foto o codice a barre")
  end

  @tag :curated_catalog
  test "products are counted in packs, by kind, with the dishes that need them", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    view = open(conn)
    assert has_element?(view, "#casa-tofu-affumicato .count", "2")
    assert has_element?(view, "#casa-tofu-affumicato", "in 7 piatti")
    assert has_element?(view, "h1", "In casa")

    # Half a pack at a time, and back.
    view |> element("#casa-tofu-affumicato button[phx-value-dir=down]") |> render_click()
    assert body(scope)["stock"]["tofu-affumicato"] == 270
    view |> element("#casa-tofu-affumicato button[phx-value-dir=up]") |> render_click()
    assert body(scope)["stock"] == @stock

    # The last half finishes the product, with a way back.
    for _ <- 1..2,
        do: view |> element("#casa-tempeh button[phx-value-dir=down]") |> render_click()

    refute has_element?(view, "#casa-tempeh")
    assert body(scope)["stock"]["tempeh"] == 0
    view |> element("button[phx-click=undo]") |> render_click()
    assert body(scope)["stock"]["tempeh"] == 75
  end

  test "searching finds what is at home and what could be added", %{scope: scope, conn: conn} do
    ready(scope)
    view = open(conn)
    view |> form("#cerca-casa", query: "TÈMPEH") |> render_change()
    assert has_element?(view, "#casa-tempeh")
    refute has_element?(view, "#casa-riso")

    view |> form("#cerca-casa", query: "lievito koro") |> render_change()
    view |> element("button[phx-click=add][phx-value-id=lievito]") |> render_click()
    assert body(scope)["stock"]["lievito"] == Discovery.current().foods["lievito"]["pack"]
    assert has_element?(view, "#casa-lievito")

    view |> form("#cerca-casa", query: "zzzz") |> render_change()
    assert render(view) =~ "Nessun prodotto con questo nome"
    assert has_element?(view, "a[href='/prodotti?cerca=zzzz']")
  end

  test "more pantry results keep the stock unchanged and reset with the search", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    view = open(conn)
    search = fn q -> view |> form("#cerca-casa", query: q) |> render_change() end
    buttons = "button[phx-click=add]"
    add = buttons <> "[phx-value-id=alpro-cacao]"
    more = "button[phx-click=more-products]"
    search.("alpro")
    refute has_element?(view, add)
    first = ProductsLiveFixtures.expand_products(view, buttons, more)
    assert length(first) == 8
    assert has_element?(view, add, "Soia Protein al cioccolato")
    search.("alpro plant protein chocolate")
    assert has_element?(view, add, "Soia Protein al cioccolato")
    refute has_element?(view, more)
    search.("alpro")
    assert ProductsLiveFixtures.ids(view, buttons) == first
    refute has_element?(view, add)
    assert body(scope)["stock"] == @stock
  end

  test "a product without a yield opens the weight form without changing stock", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    view = open(conn)
    id = "off-8019730009469"
    view |> form("#cerca-casa", query: "8019730009469") |> render_change()
    view |> element("button[phx-click=add][phx-value-id=#{id}]") |> render_click()
    assert has_element?(view, "details[open] #scorta-form", "grammi sgocciolati")
    assert body(scope)["stock"] == @stock
    view |> form("#scorta-form", qty: "182,5", unit: "base") |> render_submit()
    assert body(scope)["stock"] == Map.put(@stock, id, 182.5)
    assert has_element?(view, "#casa-#{id}", "182,5 g sgocciolati")
  end

  # The page of the day, where a link of the pantry leads.
  defp follow(view, conn, selector, text) do
    {:error, {:live_redirect, %{to: path}}} =
      view |> element(selector, text) |> render_click()

    {:ok, view, _} = live(conn, path)
    render_async(view, 20_000)
    view
  end

  defp offered(view) do
    view
    |> render()
    |> LazyHTML.from_document()
    |> LazyHTML.query("#piatti-home .idea")
    |> LazyHTML.attribute("phx-value-id")
  end

  @tag :curated_catalog
  test "the pantry alone makes a dish, which is saved only when chosen", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    # With the blender told, a creamy pasta is chosen without a question first.
    ready(scope, &Map.put(&1, "tools", %{"frullatore" => true}))
    saved = Kitchen.load(scope)
    view = follow(open(conn, "/ricette"), conn, "nav.menu a", "Cosa posso cucinare adesso")
    assert has_element?(view, "#idee h1, #idee h2", "Scegli")
    assert [_, second | _] = offered(view)
    assert Kitchen.load(scope) == saved

    view |> element("#idee [phx-value-id='#{second}']") |> render_click()
    refute has_element?(view, "#idee")

    # The next open meal took the dish, and only the pantry is used.
    assert [items] =
             for(
               i <- 0..2,
               slot <- ~w(lunch dinner),
               meal = Kitchens.meal(body(scope), Date.add(today, i), slot),
               meal["id"] == second,
               do: meal["items"]
             )

    for {id, qty} <- items, do: assert(qty <= @stock[id])

    # Nothing is eaten yet.
    assert body(scope)["stock"] == @stock
    view |> element("button[phx-click=undo]") |> render_click()
    assert body(scope)["weeks"] == saved.body["weeks"]
  end

  @tag :curated_catalog
  test "what should be finished comes first and can be cooked", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope, &Map.put(&1, "use_soon", %{"tempeh" => true}))
    soon = "section[aria-label='Da finire presto']"
    assert has_element?(open(conn), soon <> " .row", "Tempeh")
    view = follow(open(conn), conn, soon <> " a", "Cosa ci faccio?")
    assert has_element?(view, "#idee button[phx-value-id=tempeh][aria-pressed=true]")
    assert [_ | _] = offered(view)

    # The same from the sheet of any product that can start a dish.
    sheet = open(conn, "/casa?prodotto=funghi")
    view = follow(sheet, conn, "[role=dialog] a", "Cosa ci faccio?")
    assert has_element?(view, "#idee button[phx-value-id=funghi][aria-pressed=true]")
    refute has_element?(open(conn, "/casa?prodotto=olio"), "[role=dialog] a", "Cosa ci faccio?")

    # Nothing to look for with a product that is never offered, or that expired.
    doc = Kitchen.load(scope)
    {:ok, _} = Kitchen.save(doc, put_in(doc.body, ["ratings", "tempeh"], 1))
    view = open(conn)
    assert has_element?(view, soon <> " .row", "Tempeh")
    refute has_element?(view, soon <> " a", "Cosa ci faccio?")

    past = %{"after" => 400, "unit" => "g", "expiry" => Date.to_iso8601(Date.add(today, -1))}
    doc = Kitchen.load(scope)
    dated = %{"sample" => %{"changes" => %{"funghi" => past}}}
    {:ok, _} = Kitchen.save(doc, Map.put(doc.body, "imports", dated))
    view = open(conn, "/casa?prodotto=funghi")
    assert has_element?(view, soon <> " .row", "scaduto")
    refute has_element?(view, "a", "Cosa ci faccio?")
  end

  @tag :curated_catalog
  test "a pantry that makes no dish says what is missing", %{scope: scope, conn: conn} do
    ready(scope, &Map.put(&1, "stock", %{"riso" => 500}))
    view = follow(open(conn, "/ricette"), conn, "nav.menu a", "Cosa posso cucinare adesso")
    assert offered(view) == []
    assert has_element?(view, "#idee", "In casa manca una proteina")
    view |> element("#idee button", "Guarda anche con qualcosa da comprare") |> render_click()
    render_async(view, 20_000)
    assert has_element?(view, "#piatti-shop .idea", "Da comprare")
  end

  @tag :curated_catalog
  test "a product has its own sheet, votes included, and a veto changes the dishes", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    view = open(conn, "/casa?prodotto=tofu-affumicato")
    assert has_element?(view, "[role=dialog]", "Tofu affumicato")
    refute has_element?(open(conn, "/casa?prodotto=non-esiste"), "[role=dialog]")

    view |> element("button[phx-click=rate][phx-value-vote='1']") |> render_click()
    assert body(scope)["ratings"]["tofu-affumicato"] == 1
    render_async(view, 40_000)

    foods = Discovery.current().foods

    for i <- 1..6, slot <- ~w(lunch dinner) do
      meal = Kitchens.meal(body(scope), Date.add(today, i), slot)
      recipes = Map.merge(Kitchen.catalog("recipes"), body(scope)["recipes"])
      refute is_map_key(Kitchen.items(meal, recipes), "tofu-affumicato")
      assert Planner.totals(foods, Kitchen.items(meal, recipes)).kcal > 0
    end

    # What was eaten before is history.
    assert Kitchens.meal(body(scope), Date.add(today, -7), "lunch")["items"]["tofu-affumicato"]
  end

  @tag :curated_catalog
  test "quick band filters and search clear button work in In casa", %{scope: scope, conn: conn} do
    ready(scope, &Map.put(&1, "stock", %{"tofu-affumicato" => 200, "riso" => 500}))
    view = open(conn)
    assert has_element?(view, "#casa-tofu-affumicato")
    assert has_element?(view, "#casa-riso")

    view |> element("button[phx-click=filter][phx-value-band=P]") |> render_click()
    assert has_element?(view, "#casa-tofu-affumicato")
    refute has_element?(view, "#casa-riso")

    view |> element("button[phx-click=filter][phx-value-band='']") |> render_click()
    assert has_element?(view, "#casa-riso")

    view |> form("#cerca-casa", query: "tofu") |> render_change()
    assert has_element?(view, "#cerca-casa .search-clear")
    view |> element("#cerca-casa .search-clear") |> render_click()
    refute has_element?(view, "#cerca-casa .search-clear")
    assert has_element?(view, "#casa-riso")
  end
end
