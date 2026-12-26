defmodule DispensaWeb.TodayOffersLiveTest do
  @moduledoc "Dish lists and the ways of opening, searching and choosing them."
  use ExUnit.Case, async: true
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Discovery, Kitchen, Kitchens}
  @endpoint DispensaWeb.Endpoint

  setup do
    browser = Kitchens.isolated_live()
    Kitchens.curated_catalog()
    browser
  end

  defp body(scope), do: Kitchen.load(scope).body
  defp meal(scope, date, slot), do: Kitchens.meal(body(scope), date, slot)

  defp ready(scope, change),
    do: Kitchens.ready(scope, &(&1 |> Kitchens.with_menu() |> change.()))

  defp open(conn, slot) do
    names = %{"lunch" => "pranzo", "dinner" => "cena"}
    live_catalog(conn, "/?pasto=#{names[slot]}")
  end

  defp live_catalog(conn, path) do
    {:ok, view, _} = live(conn, path)
    pid = view.pid
    assert_receive {:curated_catalog, ^pid}, 5_000
    Mimic.allow(Discovery, self(), pid)
    view
  end

  defp alternatives(view, band) do
    view
    |> render()
    |> LazyHTML.from_document()
    |> LazyHTML.query(".band[data-band=#{band}] .stop[aria-hidden=true]")
    |> LazyHTML.attribute("data-id")
  end

  defp ids(html, selector) do
    html
    |> LazyHTML.from_document()
    |> LazyHTML.query(selector)
    |> LazyHTML.attribute("phx-value-id")
  end

  defp texts(view, selector) do
    view
    |> render()
    |> LazyHTML.from_document()
    |> LazyHTML.query(selector)
    |> Enum.map(&String.trim(LazyHTML.text(&1)))
  end

  # Enough for several dishes, among them the two of the plan.
  @stock %{
    "tofu-affumicato" => 360,
    "tg-bonduelle-ratatouille" => 750,
    "tempeh" => 150,
    "funghi" => 400,
    "sedanini" => 250,
    "riso" => 500,
    "lievito" => 100
  }

  defp dishes(view, list), do: view |> render() |> ids("#piatti-#{list} .idea")

  defp search(view, words) do
    view |> form("#cerca-piatto", query: words) |> render_change()
    render_async(view, 20_000)
  end

  test "other dishes are proposed, searched and chosen", %{scope: scope, conn: conn, today: today} do
    ready(scope, &Map.put(&1, "stock", @stock))
    view = open(conn, "lunch")
    previous = meal(scope, today, "lunch")["id"]
    view |> element(".tools button", "Cambia piatto") |> render_click()
    assert has_element?(view, "#idee", "Guardo cosa si può fare")
    render_async(view, 20_000)

    # First what can be done now, then what needs some shopping, which says what.
    assert [_, _ | _] = home = dishes(view, "home")
    assert [_ | _] = shop = dishes(view, "shop")
    assert home ++ shop == Enum.uniq(home ++ shop)
    refute previous in home
    refute has_element?(view, "#piatti-home .buy")
    for id <- shop, do: assert(has_element?(view, "#piatti-shop [phx-value-id='#{id}'] .buy"))

    # More of them, when asked.
    view |> element("#piatti-shop button[phx-click=more]") |> render_click()
    assert length(dishes(view, "shop")) > length(shop)

    [choice | _] = shop
    view |> element("#idee [phx-value-id='#{choice}']") |> render_click()
    assert %{"id" => ^choice, "pin" => true} = meal(scope, today, "lunch")
    assert body(scope)["recipes"][choice] || Kitchen.catalog("recipes")[choice]
    assert has_element?(view, "[data-toast]", "Nella spesa")
    refute has_element?(view, "#idee")

    # Any dish can be found by its words, and nothing is forced in.
    view |> element(".tools button[phx-value-name=ideas]") |> render_click()
    render_async(view, 20_000)
    search(view, "inesistente")
    assert has_element?(view, "#idee", "Nessun piatto con «inesistente»")
    search(view, " CECI ")
    assert [found | _] = view |> render() |> ids("#idee .idea")
    render_click(view, "choose", %{"id" => found})
    assert meal(scope, today, "lunch")["id"] == found

    saved = Kitchen.load(scope)
    render_click(view, "choose", %{"id" => "non-esiste"})
    assert Kitchen.load(scope) == saved
  end

  test "a search finds the dish of now, and says when a choice of the person hides one", %{
    scope: scope,
    conn: conn
  } do
    shops = %{"preferred" => ["Tigros"], "strict" => true}
    stock = Map.delete(@stock, "sedanini")
    ready(scope, &Map.merge(&1, %{"stock" => stock, "stores" => shops}))
    view = open(conn, "dinner")
    [now] = texts(view, ".why button")
    view |> element(".tools button[phx-value-name=ideas]") |> render_click()
    render_async(view, 20_000)
    refute has_element?(view, "#idee .idea", "già in programma")
    search(view, "tempeh funghi")
    assert has_element?(view, "#piatti-home .idea", ~r/#{now}\s+già in programma/)

    search(view, "sedanini di lenticchie")
    assert has_element?(view, "#idee", "Nessun piatto con «sedanini di lenticchie»: si trova da")
    assert has_element?(view, "#idee a[href='/impostazioni?apri=negozi']", "Cambia i tuoi negozi")
    search(view, "seitan inesistente")
    assert has_element?(view, "#idee", "Nessun piatto con «seitan inesistente».")
    refute has_element?(view, "#idee a[href='/impostazioni?apri=negozi']")
  end

  test "with only what is at home, the dish says what is missing and the list has the rest", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    stock = Map.drop(@stock, ["tofu-affumicato", "tg-bonduelle-ratatouille"])
    ready(scope, &Map.put(&1, "stock", stock))
    view = open(conn, "lunch")

    assert has_element?(
             view,
             ".why",
             "Ti mancano: tofu affumicato bio e ratatouille con melanzane, zucchine e peperoni (olio evo 1,5%)."
           )

    refute has_element?(view, ".home-only")
    view |> element(".tools button[phx-value-name=ideas]") |> render_click()
    view |> element("#idee [role=switch][aria-checked=false]") |> render_click()
    render_click(view, "close", %{})
    assert body(scope)["home_only"]
    assert has_element?(view, ".home-only", "Uso solo quello che hai in casa.")
    assert meal(scope, today, "lunch")["items"] == Kitchens.plate("lunch")

    missing =
      "Per questo piatto ti mancano tofu affumicato bio e ratatouille con melanzane, zucchine e peperoni (olio evo 1,5%)."

    assert has_element?(view, ".home-only", missing)
    refute has_element?(view, ".why", "manca")

    # Sliding a band stays in the pantry too.
    for band <- ~w(P V B), id <- alternatives(view, band), do: assert(stock[id])
    assert "tempeh" in alternatives(view, "P")

    view |> element(".home-only button", "Cosa posso fare con quello che ho") |> render_click()
    render_async(view, 20_000)
    assert has_element?(view, "#idee [role=switch][aria-checked=true]")
    refute has_element?(view, "#piatti-shop")
    [first | _] = dishes(view, "home") ++ dishes(view, "longer")
    view |> element("#idee [phx-value-id='#{first}']") |> render_click()
    items = meal(scope, today, "lunch")["items"]
    for {id, qty} <- items, id != "olio", do: assert(qty <= stock[id])
    refute has_element?(view, ".home-only", "manca")
    assert has_element?(view, ".why", "Hai già tutto in casa.")

    # It is a setting of the person, for every meal, until it is switched off.
    view = open(conn, "dinner")
    assert has_element?(view, ".home-only", "Uso solo quello che hai in casa.")
    view |> element(".tools button[phx-value-name=ideas]") |> render_click()
    view |> element("#idee [role=switch][aria-checked=true]") |> render_click()
    refute body(scope)["home_only"]
    assert has_element?(view, "#idee [role=switch][aria-checked=false]")
    refute has_element?(view, ".home-only")
  end

  test "what expires before a meal is not at home for it, wherever the page says so", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    change = %{"after" => 300, "unit" => "g", "expiry" => Date.to_iso8601(today)}
    dated = %{"sample" => %{"changes" => %{"tempeh" => change}}}
    stock = Map.put(@stock, "tempeh", 300)
    ready(scope, &Map.merge(&1, %{"stock" => stock, "imports" => dated, "home_only" => true}))

    view = open(conn, "dinner")
    assert has_element?(view, ".band[data-band=P] .stop:not([aria-hidden]) em", "in casa")
    assert has_element?(view, ".why", "Tempeh di soia bio: scade oggi.")
    refute has_element?(view, ".home-only", "manca")
    assert "tempeh" in alternatives(open(conn, "lunch"), "P")

    # Tomorrow the same dish needs another pack, and nothing else offers this one.
    day = "/?giorno=#{Date.add(today, 1)}"
    view = live_catalog(conn, day <> "&pasto=cena")
    assert has_element?(view, ".band[data-band=P] .stop:not([aria-hidden]) em", "non in casa")
    assert has_element?(view, ".home-only", "Per questo piatto ti manca tempeh di soia bio.")
    refute has_element?(view, ".why", "scade")
    lunch = live_catalog(conn, day <> "&pasto=pranzo")
    refute "tempeh" in alternatives(lunch, "P")
    assert "tofu-affumicato" in alternatives(view, "P")

    view |> element(".home-only button", "Cosa posso fare") |> render_click()
    render_async(view, 20_000)
    refute has_element?(view, "#idee button[phx-click=with][phx-value-id=tempeh]")
    refute has_element?(view, "#piatti-home .idea", ~r/tempeh/i)
  end

  test "the open list follows the kitchen and what is asked", %{scope: scope, conn: conn} do
    # With the blender told, a creamy pasta is chosen without a question first.
    ready(
      scope,
      &Map.merge(&1, %{
        "stock" => @stock,
        "home_only" => true,
        "tools" => %{"frullatore" => true}
      })
    )

    view = open(conn, "dinner")
    view |> element(".tools button[phx-value-name=ideas]") |> render_click()
    render_async(view, 20_000)
    names = fn -> texts(view, "#idee .idea b") end
    all = names.()

    # One product at a time, by touching it.
    view |> element("#idee button[phx-click=with][phx-value-id=tempeh]") |> render_click()
    render_async(view, 20_000)
    assert [_ | _] = with_tempeh = names.()
    assert Enum.all?(with_tempeh, &(&1 =~ ~r/tempeh/i))
    assert has_element?(view, "#piatti-home", "con tempeh")
    view |> element("#idee button[phx-click=with][aria-pressed=true]") |> render_click()
    render_async(view, 20_000)
    assert names.() == all

    search(view, "pizza")

    assert has_element?(
             view,
             "#idee",
             "Con quello che hai in casa non esce un piatto con «pizza»."
           )

    view |> element("#idee button", "Guarda anche con qualcosa da comprare") |> render_click()
    render_async(view, 20_000)
    assert has_element?(view, "#piatti-shop .idea", "Da comprare")
    # A burger «alla pizzaiola» says it too, on its label.
    assert Enum.any?(names.(), &(&1 =~ ~r/pizz|piadipizza/i))
    assert Enum.count(names.(), &(&1 =~ ~r/pizz|piadipizza/i)) >= 2

    # What another device finished is not offered any more.
    search(view, "tofu affumicato")
    [id | _] = dishes(view, "home")
    doc = Kitchen.load(scope)
    {:ok, other} = Kitchen.save(doc, put_in(doc.body, ["stock", "tofu-affumicato"], 0))
    render_click(view, "choose", %{"id" => id})
    assert has_element?(view, "[data-toast=error]", "altro dispositivo")
    assert Kitchen.load(scope) == other
    view |> element(".tools button[phx-value-name=ideas]") |> render_click()
    render_async(view, 20_000)
    refute has_element?(view, "#idee button[phx-value-id=tofu-affumicato]")
    refute has_element?(view, "#piatti-home .idea", "ofu affumicato")
  end

  test "an empty pantry says so instead of an empty list", %{scope: scope, conn: conn} do
    ready(scope, &(&1 |> Map.put("stock", %{}) |> Map.put("home_only", true)))
    view = open(conn, "dinner")
    view |> element(".home-only button", "Cosa posso fare") |> render_click()
    render_async(view, 20_000)
    assert has_element?(view, "#idee", "In casa non risulta ancora niente.")
    assert has_element?(view, "#idee a[href='/casa']")
  end

  test "the pantry leads to the dishes for a meal, for this visit alone", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope, &Map.put(&1, "stock", @stock))
    address = "/?giorno=#{today}&pasto=cena&piatti=casa"
    view = live_catalog(conn, address <> "&con=tempeh")
    render_async(view, 20_000)
    assert has_element?(view, "#idee [role=switch][aria-checked=true]")
    assert has_element?(view, "#idee button[phx-value-id=tempeh][aria-pressed=true]")
    # What the person came with opens the row, where it can be taken away.
    assert ["tempeh" | _] = view |> render() |> ids("#idee button[phx-click=with]")
    assert [_ | _] = texts(view, "#piatti-home .idea b")
    refute body(scope)["home_only"]
    view |> element(".rest .meal-row a", "Colazione") |> render_click()
    refute has_element?(view, ".home-only")
    refute has_element?(view, "#idee")

    # Something that is not at home cannot be asked for, and a meal already
    # eaten has nothing to choose.
    view = live_catalog(conn, address <> "&con=broccoli")
    render_async(view, 20_000)
    assert has_element?(view, "#piatti-home")
    refute has_element?(view, "#idee button[aria-pressed=true]")
    view |> element(".act button", "Mangiato") |> render_click()
    view = live_catalog(conn, address)
    refute has_element?(view, "#idee")
  end
end
