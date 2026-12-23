defmodule DispensaWeb.PantryLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Discovery, Kitchen, Kitchens, Planner, Repo}
  alias DispensaWeb.Display
  alias Ecto.Adapters.SQL.Sandbox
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

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    %{conn: Kitchens.sign_in(), today: Display.today_in_rome()}
  end

  defp body, do: Kitchen.load(:home).body

  defp ready(change \\ & &1) do
    Kitchens.ready(
      :home,
      &(&1 |> Kitchens.with_menu() |> Map.put("stock", @stock) |> change.())
    )
  end

  defp open(conn, path \\ "/casa") do
    {:ok, view, _} = live(conn, path)
    view
  end

  test "an empty pantry explains how it fills up", %{conn: conn} do
    ready(&Map.put(&1, "stock", %{}))
    view = open(conn)
    assert render(view) =~ "Qui trovi quello che hai"
    refute has_element?(view, "button[phx-click=cook]")
    assert has_element?(view, "a", "Scontrino, foto o codice a barre")
  end

  test "products are counted in packs, by kind, with the dishes that need them", %{conn: conn} do
    ready()
    view = open(conn)
    assert has_element?(view, "#casa-tofu-affumicato .count", "2")
    assert has_element?(view, "#casa-tofu-affumicato", "in 7 piatti")
    assert has_element?(view, "h1", "In casa")
    assert render(view) =~ "piatti diversi"

    # Half a pack at a time, and back.
    view |> element("#casa-tofu-affumicato button[phx-value-dir=down]") |> render_click()
    assert body()["stock"]["tofu-affumicato"] == 270
    view |> element("#casa-tofu-affumicato button[phx-value-dir=up]") |> render_click()
    assert body()["stock"] == @stock

    # The last half finishes the product, with a way back.
    for _ <- 1..2,
        do: view |> element("#casa-tempeh button[phx-value-dir=down]") |> render_click()

    refute has_element?(view, "#casa-tempeh")
    assert body()["stock"]["tempeh"] == 0
    view |> element("button[phx-click=undo]") |> render_click()
    assert body()["stock"]["tempeh"] == 75
  end

  test "searching finds what is at home and what could be added", %{conn: conn} do
    ready()
    view = open(conn)
    view |> form("#cerca-casa", query: "TÈMPEH") |> render_change()
    assert has_element?(view, "#casa-tempeh")
    refute has_element?(view, "#casa-riso")

    view |> form("#cerca-casa", query: "lievito alimentare") |> render_change()
    view |> element("button[phx-click=add][phx-value-id=lievito]") |> render_click()
    assert body()["stock"]["lievito"] == Discovery.current().foods["lievito"]["pack"]
    assert has_element?(view, "#casa-lievito")

    view |> form("#cerca-casa", query: "zzzz") |> render_change()
    assert render(view) =~ "Nessun prodotto con questo nome"
    assert has_element?(view, "a[href='/prodotti?cerca=zzzz']")
  end

  test "the pantry alone makes a dish, which is saved only when chosen", %{
    conn: conn,
    today: today
  } do
    ready()
    view = open(conn)
    saved = Kitchen.load(:home)
    view |> element("header button[phx-click=cook]") |> render_click()
    assert has_element?(view, "#cucina", "Guardo cosa c’è")
    render_async(view, 20_000)
    assert has_element?(view, "#cucina .offer h2")
    assert Kitchen.load(:home) == saved

    title = fn ->
      view
      |> render()
      |> LazyHTML.from_document()
      |> LazyHTML.query("#cucina .offer h2")
      |> LazyHTML.text()
    end

    first = title.()
    view |> element("#cucina button[phx-click=cook-next]") |> render_click()
    render_async(view, 20_000)
    assert title.() != first
    name = title.()

    view |> element("#cucina button[phx-click=cook-put]") |> render_click()
    refute has_element?(view, "#cucina")

    # The nearest open meal took the dish, and only the pantry is used.
    [{date, slot} | _] =
      for i <- 0..2,
          date = Date.add(today, i),
          slot <- ~w(lunch dinner),
          meal = Kitchens.meal(body(), date, slot),
          recipe = Kitchen.recipe(meal, Map.merge(Kitchen.catalog("recipes"), body()["recipes"])),
          recipe["name"] == name,
          do: {date, slot}

    for {id, qty} <- Kitchens.meal(body(), date, slot)["items"],
        do: assert(qty <= @stock[id])

    # Nothing is eaten yet.
    assert body()["stock"] == @stock
    view |> element("button[phx-click=undo]") |> render_click()
    assert body()["weeks"] == saved.body["weeks"]
  end

  test "an offer is not saved over a pantry that changed", %{conn: conn} do
    ready()
    view = open(conn)
    view |> element("header button[phx-click=cook]") |> render_click()
    render_async(view, 20_000)
    doc = Kitchen.load(:home)
    {:ok, other} = Kitchen.save(doc, put_in(doc.body, ["stock", "tempeh"], 0))
    render_click(view, "cook-put", %{})
    render_async(view, 20_000)
    assert Kitchen.load(:home) == other
    assert render(view) =~ "altro dispositivo" or render(view) =~ "Le scorte sono cambiate"
  end

  test "what should be finished comes first and can be cooked", %{conn: conn} do
    ready(&Map.put(&1, "use_soon", %{"tempeh" => true}))
    view = open(conn)
    assert has_element?(view, "section[aria-label='Da finire presto'] .row", "Tempeh")
    view |> element("button[phx-value-food=tempeh]", "Cosa ci faccio?") |> render_click()
    render_async(view, 20_000)
    assert has_element?(view, "#cucina .ingredients li", "Tempeh")
    assert has_element?(view, "#cucina option[value=tempeh][selected]")
  end

  test "time limits and an impossible request are explained", %{conn: conn} do
    ready(&Map.put(&1, "stock", %{"riso" => 500}))
    view = open(conn)
    view |> element("header button[phx-click=cook]") |> render_click()
    render_async(view, 20_000)
    assert has_element?(view, "#cucina .note", "non esce")
    refute has_element?(view, "#cucina button[phx-click=cook-put]")
  end

  test "a product has its own sheet, votes included, and a veto changes the dishes", %{
    conn: conn,
    today: today
  } do
    ready()
    view = open(conn, "/casa?prodotto=tofu-affumicato")
    assert has_element?(view, "[role=dialog]", "Tofu affumicato")
    refute has_element?(open(conn, "/casa?prodotto=non-esiste"), "[role=dialog]")

    view |> element("button[phx-click=rate][phx-value-vote='1']") |> render_click()
    assert body()["ratings"]["tofu-affumicato"] == 1
    render_async(view, 40_000)

    foods = Discovery.current().foods

    for i <- 1..6, slot <- ~w(lunch dinner) do
      meal = Kitchens.meal(body(), Date.add(today, i), slot)
      recipes = Map.merge(Kitchen.catalog("recipes"), body()["recipes"])
      refute is_map_key(Kitchen.items(meal, recipes), "tofu-affumicato")
      assert Planner.totals(foods, Kitchen.items(meal, recipes)).kcal > 0
    end

    # What was eaten before is history.
    assert Kitchens.meal(body(), Date.add(today, -7), "lunch")["items"]["tofu-affumicato"]
  end
end
