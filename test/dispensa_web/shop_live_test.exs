defmodule DispensaWeb.ShopLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Discovery, Kitchen, Kitchens, Stores, Swaps}
  alias DispensaWeb.Display
  alias DispensaWeb.ProductsLiveFixtures
  @endpoint DispensaWeb.Endpoint

  setup do: Kitchens.isolated_live()

  defp body(scope), do: Kitchen.load(scope).body

  defp ready(scope, change \\ & &1),
    do: Kitchens.ready(scope, &(&1 |> Kitchens.with_menu() |> change.()))

  # The suggestion of the week is decided, so that nothing runs beside the page.
  defp quiet(body),
    do: Map.put(body, "swaps", %{Kitchen.week_id(Display.today_in_rome()) => "no"})

  defp open(conn, days \\ 7) do
    {:ok, view, _} = live(conn, "/spesa?giorni=#{days}")
    view
  end

  defp basket(scope, days, body \\ nil) do
    body = body || body(scope)
    recipes = Map.merge(Kitchen.catalog("recipes"), body["recipes"])
    foods = Discovery.for_kitchen(Discovery.current().foods, body)
    Kitchen.basket(body, foods, recipes, Display.today_in_rome(), days)
  end

  test "a product that is no longer known does not close the page", %{scope: scope, conn: conn} do
    ready(scope, fn body ->
      update_in(body["recipes"], fn recipes ->
        Map.new(recipes, fn {id, recipe} ->
          {id, put_in(recipe, ["items", "non-esiste-più"], 100)}
        end)
      end)
      |> quiet()
    end)

    for path <- ~w(/spesa / /settimana /casa /andamento /registra) do
      assert {:ok, _, html} = live(conn, path)
      refute html =~ "non-esiste-più"
    end
  end

  test "expanding search results never adds a shopping item", %{scope: scope, conn: conn} do
    ready(scope, &quiet/1)
    view = open(conn)
    before = body(scope)
    search = fn q -> view |> form("#altro-form", name: q) |> render_change() end
    buttons = ".found button[phx-click=list-add]"
    add = buttons <> "[phx-value-id=alpro-cacao]"
    more = "button[phx-click=more-products]"
    search.("alpro")
    refute has_element?(view, add)
    first = ProductsLiveFixtures.expand_products(view, buttons, more)
    assert length(first) == 5
    assert has_element?(view, add, "Soia Protein al cioccolato")
    search.("alpro cacao")
    refute has_element?(view, more)
    assert has_element?(view, add, "Soia Protein al cioccolato")
    search.("alpro")
    assert ProductsLiveFixtures.ids(view, buttons) == first
    refute has_element?(view, add)
    assert body(scope) == before
  end

  test "the list is made of whole packs, minus what is at home", %{scope: scope, conn: conn} do
    ready(scope, &quiet/1)
    view = open(conn)
    rows = Map.new(basket(scope, 7).rows, &{&1.id, &1})
    # 180 g of tofu a day for a week: seven packs of 180 g.
    tofu = rows["tofu-affumicato"]
    assert tofu.need == 1260
    assert tofu.buy == tofu.packs * tofu.food["pack"]
    assert tofu.buy >= tofu.need and tofu.buy - tofu.need < tofu.food["pack"]
    assert has_element?(view, "#riga-tofu-affumicato .qty", "#{tofu.packs} ×")
    for {id, _} <- rows, do: assert(has_element?(view, "#riga-#{id}"))

    assert has_element?(
             view,
             ".shop-total .big",
             "#{rows |> Map.values() |> Enum.map(&(&1.packs || 0)) |> Enum.sum()}"
           )

    doc = Kitchen.load(scope)
    {:ok, _} = Kitchen.save(doc, Map.put(doc.body, "stock", %{"tofu-affumicato" => 1200}))
    view = open(conn)
    assert has_element?(view, "#riga-tofu-affumicato .qty")
    refute has_element?(view, "#riga-tofu-affumicato .qty", "×")
    # What is enough for the period is taken for granted, and says so.
    view = open(conn, 4)
    refute has_element?(view, "#riga-tofu-affumicato")
    assert has_element?(view, ".covered .row", "Tofu affumicato")
    view |> element(".covered button[phx-value-id=tofu-affumicato]") |> render_click()
    assert body(scope)["stock"]["tofu-affumicato"] == 0
    assert has_element?(view, "#riga-tofu-affumicato")
  end

  test "the list shows just the missing usable grams without rounding to a pack", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    avocado = "off-2017360001682"
    chickpeas = "off-8019730009469"

    ready(scope, fn body ->
      items = %{avocado => 50, chickpeas => 155, "pane" => 60}
      known = Map.merge(Kitchen.catalog("recipes"), body["recipes"])

      body
      |> quiet()
      |> Map.put("stock", %{chickpeas => 32})
      |> Dispensa.Dishes.put(today, "dinner", items, Discovery.current().foods, known, pin: false)
    end)

    view = open(conn, 1)
    rows = basket(scope, 1).rows
    assert has_element?(view, ".shop-total", "+ #{Enum.count(rows, &is_nil(&1.packs))} a peso")

    [shared] =
      render(view)
      |> LazyHTML.from_document()
      |> LazyHTML.query("button[data-share]")
      |> LazyHTML.attribute("data-share")

    assert shared =~ "123 g sgocciolati"
    assert shared =~ "50 g di polpa"
    refute shared =~ "()"

    for {id, weight, text} <- [
          {chickpeas, 123, "peso sgocciolato"},
          {avocado, 50, "peso della polpa"}
        ] do
      assert %{packs: nil, buy: ^weight} = Enum.find(rows, &(&1.id == id))
      assert has_element?(view, "#riga-#{id} small", text)
      assert has_element?(view, "#riga-#{id} .qty", "#{weight} g")
      view |> element("#riga-#{id} .shop-tick") |> render_click()
    end

    assert body(scope)["stock"] == %{chickpeas => 32}
    view |> element("button[phx-click=finish]") |> render_click()
    assert body(scope)["stock"] == %{chickpeas => 155, avocado => 50}
  end

  test "handwritten extras without a known pack need a quantity before the trolley is saved", %{
    scope: scope,
    conn: conn
  } do
    ready(scope, &quiet/1)
    view = open(conn)
    id = "off-8019730009469"
    render_click(view, "list-add", %{"id" => id})
    [%{"id" => key}] = body(scope)["list"]
    render_click(view, "list-tick", %{"id" => key})
    view |> element("#riga-riso .shop-tick") |> render_click()
    before = body(scope)
    view |> element("button[phx-click=finish]") |> render_click()
    assert has_element?(view, "#pesi-form", "grammi sgocciolati")
    assert body(scope) == before
    view |> form("#pesi-form", qty: %{id => "0"}) |> render_submit()
    assert has_element?(view, "#pesi-form [role=alert]")
    assert body(scope) == before
    view |> form("#pesi-form", qty: %{id => "215,5"}) |> render_submit()
    assert body(scope)["stock"] == %{id => 215.5, "riso" => before["cart"]["riso"]}
    assert body(scope)["list"] == []
    view |> element("button[phx-click=undo]") |> render_click()
    assert body(scope)["stock"] == %{}
    assert body(scope)["list"] == before["list"]
    refute has_element?(view, ".stored")
    assert has_element?(view, "#riga-riso .shop-tick[aria-pressed=true]")

    view |> element("button[phx-click=finish]") |> render_click()
    view |> form("#pesi-form", qty: %{id => "215,5"}) |> render_submit()
    render_click(view, "finish", %{"qty" => %{id => "215,5"}})
    assert body(scope)["stock"][id] == 215.5
  end

  test "a remaining loose extra is still on the list after buying the menu", %{
    scope: scope,
    conn: conn
  } do
    ready(scope, &quiet/1)
    view = open(conn, 1)
    id = "off-2017360001682"
    render_click(view, "list-add", %{"id" => id})

    for row <- basket(scope, 1).rows, do: render_click(view, "tick", %{"id" => row.id})
    view |> element("button[phx-click=finish]") |> render_click()
    assert has_element?(view, ".stored", "resta una voce")
    view |> element("button[phx-click=continue]") |> render_click()
    refute has_element?(view, ".empty", "Non ti serve niente")
    view |> element("button", "Ho già comprato tutto") |> render_click()
    view |> element("#tutto button[phx-value-all=yes]") |> render_click()
    assert has_element?(view, "#pesi-form", "grammi di polpa")
    view |> form("#pesi-form", qty: %{id => "135"}) |> render_submit()
    assert body(scope)["stock"][id] == 135
    assert body(scope)["list"] == []
  end

  test "the period comes from the address and other values are ignored", %{
    scope: scope,
    conn: conn
  } do
    ready(scope, &quiet/1)
    assert open(conn, 4) |> has_element?("a[aria-current=page]", "4 giorni")

    for bad <- ["0", "22", "x", "7.5"],
        do: assert(has_element?(open(conn, bad), "a[aria-current=page]", "7 giorni"))
  end

  test "ticks survive the page, and only what was ticked enters the pantry, once", %{
    scope: scope,
    conn: conn
  } do
    ready(scope, &quiet/1)
    view = open(conn)
    rows = Map.new(basket(scope, 7).rows, &{&1.id, &1})
    refute has_element?(view, "button[phx-click=finish]")

    for id <- ~w(tofu-affumicato riso),
        do: view |> element("#riga-#{id} .shop-tick") |> render_click()

    assert Map.keys(body(scope)["cart"]) == ~w(riso tofu-affumicato)
    assert body(scope)["stock"] == %{}

    # Another phone of the same kitchen sees the same trolley.
    view = open(conn)
    assert has_element?(view, "#riga-riso .shop-tick[aria-pressed=true]")
    view |> element("#riga-riso .shop-tick") |> render_click()
    assert Map.keys(body(scope)["cart"]) == ~w(tofu-affumicato)
    view |> element("#riga-riso .shop-tick") |> render_click()

    view |> element("button[phx-click=finish]", "Metti in casa 2 di") |> render_click()

    assert body(scope)["stock"] == %{
             "riso" => rows["riso"].buy,
             "tofu-affumicato" => rows["tofu-affumicato"].buy
           }

    refute body(scope)["cart"]
    assert has_element?(view, "h1", "Tutto in casa")
    render_click(view, "finish", %{})
    assert body(scope)["stock"]["riso"] == rows["riso"].buy

    view |> element("button[phx-click=continue]") |> render_click()
    refute has_element?(view, "#riga-tofu-affumicato")
    assert has_element?(view, "#riga-tempeh")
  end

  test "everything bought in one gesture can be taken back", %{scope: scope, conn: conn} do
    ready(scope, &quiet/1)
    view = open(conn)
    rows = basket(scope, 7).rows
    view |> element("button", "Ho già comprato tutto") |> render_click()
    view |> element("#tutto button[phx-value-all=yes]") |> render_click()
    assert body(scope)["stock"] == Map.new(rows, &{&1.id, &1.buy})
    assert has_element?(view, "h1", "Sei a posto fino a")
    view |> element("button[phx-click=undo]") |> render_click()
    assert body(scope)["stock"] == %{}
    refute has_element?(view, ".stored")
    assert has_element?(view, "#riga-riso")
  end

  test "quantities can differ from the list and a product can already be at home", %{
    scope: scope,
    conn: conn
  } do
    ready(scope, &quiet/1)
    view = open(conn)
    view |> element("#riga-tempeh button[phx-click=product]") |> render_click()
    pack = Discovery.current().foods["tempeh"]["pack"]
    before = Enum.find(basket(scope, 7).rows, &(&1.id == "tempeh")).buy
    view |> element("#prodotto button[phx-value-dir=up]") |> render_click()
    assert body(scope)["cart"]["tempeh"] == before + pack
    render_async(view, 10_000)
    # What the sheet shows is what enters the pantry.
    view |> element("#prodotto button", "Ce l’ho già in casa") |> render_click()
    assert body(scope)["stock"] == %{"tempeh" => before + pack}
    refute body(scope)["cart"]["tempeh"]
    refute has_element?(view, "#riga-tempeh")
  end

  test "a missing product is replaced in every dish that used it", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(
      scope,
      &(&1
        |> quiet()
        |> Map.put("stores", %{"preferred" => ["Esselunga"], "strict" => true}))
    )

    view = open(conn)
    view |> element("#riga-tofu-affumicato button[phx-click=product]") |> render_click()
    assert has_element?(view, "#prodotto", "Non lo trovi?")
    assert [new | _] = options = offered(render_async(view, 15_000))
    foods = Discovery.current().foods
    for id <- options, do: refute(Stores.outside?(foods[id], ["Esselunga"]))

    # What was not offered is not accepted.
    saved = Kitchen.load(scope)
    render_click(view, "replace", %{"id" => "latte-avena"})
    assert Kitchen.load(scope) == saved

    view |> element("#prodotto .option[phx-value-id='#{new}']") |> render_click()
    ids = Enum.map(basket(scope, 7).rows, & &1.id)
    refute "tofu-affumicato" in ids
    assert new in ids
    # Days gone by keep what was eaten.
    assert Kitchens.meal(body(scope), Date.add(today, -7), "lunch")["items"]["tofu-affumicato"]
  end

  test "an outside substitute must cover all portions, including a double dinner", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    id = "cotolette-vemondo"

    ready(scope, fn body ->
      body
      |> quiet()
      |> put_in(["stores", "strict"], true)
      |> put_in(["stock", id], 100)
      |> put_in(["ratings", id], 5)
    end)

    choices = fn days ->
      view = open(conn, days)
      view |> element("#riga-tempeh button[phx-click=product]") |> render_click()
      offered(render_async(view, 15_000))
    end

    assert id in choices.(1)
    refute id in choices.(2)

    doc = Kitchen.load(scope)
    {:ok, doubled} = Kitchen.double(doc.body, today, "dinner", doc.body["recipes"], true)
    {:ok, doc} = Kitchen.save(doc, doubled)
    refute id in choices.(1)
    {:ok, doc} = Kitchen.save(doc, put_in(doc.body, ["stock", id], 200))
    assert id in choices.(1)
    change = %{"after" => 200, "unit" => "g", "expiry" => Date.to_iso8601(today)}
    dated = %{"sample" => %{"changes" => %{id => change}}}
    {:ok, doc} = Kitchen.save(doc, Map.put(doc.body, "imports", dated))
    refute id in choices.(1)
    assert doc == Kitchen.load(scope)
  end

  test "a substitute refused on another device is not offered again", %{scope: scope, conn: conn} do
    ready(scope, &quiet/1)
    view = open(conn)
    view |> element("#riga-tofu-affumicato button[phx-click=product]") |> render_click()
    [new | _] = offered(render_async(view, 15_000))
    doc = Kitchen.load(scope)
    {:ok, other} = Kitchen.save(doc, put_in(doc.body, [Access.key("ratings", %{}), new], 1))

    render_click(view, "replace", %{"id" => new})
    assert has_element?(view, "[data-toast=error]", "altro dispositivo")
    render_click(view, "replace", %{"id" => new})
    assert Kitchen.load(scope) == other

    view |> element("#riga-tofu-affumicato button[phx-click=product]") |> render_click()
    options = offered(render_async(view, 15_000))
    assert options != []
    refute new in options
  end

  defp swap(new),
    do: %{old: "tofu-affumicato", new: new, kind: :protein, before: 90, after: 120}

  test "the change of the week is looked for again when another device refuses it", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    test = self()
    refused = "tofu-rosso"
    next = "ld-tofu-classico"
    Mimic.verify_on_exit!()

    Mimic.expect(Swaps, :suggestion, fn kitchen, _, ^today, 7, ids ->
      assert "tofu-affumicato" in ids
      refute kitchen.body["ratings"][refused]
      swap(refused)
    end)

    Mimic.expect(Swaps, :suggestion, fn kitchen, _, ^today, 7, _ ->
      assert kitchen.body["ratings"][refused] == 1
      send(test, {:new_suggestion, self()})

      receive do
        :finish -> swap(next)
      end
    end)

    view = open(conn)
    render_async(view, 20_000)
    assert has_element?(view, ".swap h2", "al posto di")
    doc = Kitchen.load(scope)
    {:ok, other} = Kitchen.save(doc, put_in(doc.body, [Access.key("ratings", %{}), refused], 1))

    view |> element(".swap button[phx-value-answer=yes]") |> render_click()
    assert_receive {:new_suggestion, task}, 5_000
    render_click(view, "swap", %{"answer" => "yes"})
    assert Kitchen.load(scope) == other
    refute body(scope)["swaps"][Kitchen.week_id(today)]
    refute refused in Enum.map(basket(scope, 7).rows, & &1.id)

    send(task, :finish)
    render_async(view, 20_000)
    view |> element(".swap button[phx-value-answer=yes]") |> render_click()
    assert body(scope)["swaps"][Kitchen.week_id(today)] == "yes"
    now = Enum.map(basket(scope, 7).rows, & &1.id)
    refute refused in now
    assert next in now
  end

  defp offered(html) do
    html
    |> LazyHTML.from_document()
    |> LazyHTML.query("#prodotto .option")
    |> LazyHTML.attribute("phx-value-id")
  end

  test "things that are not food have their place on the same list", %{scope: scope, conn: conn} do
    ready(scope, &quiet/1)
    view = open(conn)
    view |> form("#altro-form", name: "  carta forno ") |> render_submit()
    assert [%{"name" => "carta forno", "done" => false, "id" => id}] = body(scope)["list"]
    view |> form("#altro-form", name: "   ") |> render_submit()
    assert length(body(scope)["list"]) == 1

    view |> form("#altro-form", name: "lievito koro") |> render_change()
    view |> element(".found button[phx-value-id=lievito]") |> render_click()
    assert Enum.map(body(scope)["list"], & &1["food"]) == [nil, "lievito"]

    for %{"id" => id} <- body(scope)["list"], do: render_click(view, "list-tick", %{"id" => id})
    view |> element("button[phx-click=finish]") |> render_click()
    assert body(scope)["list"] == []
    assert body(scope)["stock"] == %{"lievito" => Discovery.current().foods["lievito"]["pack"]}
    render_click(view, "list-remove", %{"id" => id})
    assert body(scope)["list"] == []

    doc = Kitchen.load(scope)
    full = for i <- 1..60, do: %{"id" => "x#{i}", "name" => "Voce #{i}", "done" => false}
    {:ok, _} = Kitchen.save(doc, Map.put(doc.body, "list", full))
    view = open(conn)
    view |> form("#altro-form", name: "una di troppo") |> render_submit()
    assert render(view) =~ "La lista è piena"
    assert length(body(scope)["list"]) == 60
  end

  test "one change a week is proposed, with its reason, and the answer is remembered", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    view = open(conn)
    render_async(view, 20_000)
    assert has_element?(view, ".swap h2", "al posto di")
    assert has_element?(view, ".swap p")
    before = Enum.map(basket(scope, 7).rows, & &1.id)
    view |> element(".swap button[phx-value-answer=yes]") |> render_click()
    assert body(scope)["swaps"][Kitchen.week_id(today)] == "yes"
    refute has_element?(view, ".swap")
    now = Enum.map(basket(scope, 7).rows, & &1.id)
    assert now != before
    assert length(now) <= length(before)
    view = open(conn)
    render_async(view, 5_000)
    refute has_element?(view, ".swap")
  end

  test "no answers leave the list as it is", %{scope: scope, conn: conn, today: today} do
    ready(scope)
    Mimic.verify_on_exit!()
    Mimic.expect(Swaps, :suggestion, fn _, _, ^today, 7, _ -> swap("tofu-rosso") end)
    view = open(conn)
    render_async(view, 20_000)
    before = body(scope)["weeks"]
    view |> element(".swap button[phx-value-answer=no]") |> render_click()
    assert body(scope)["swaps"][Kitchen.week_id(today)] == "no"
    assert body(scope)["weeks"] == before
  end

  test "a list of another moment is not saved over the new one", %{scope: scope, conn: conn} do
    ready(scope, &quiet/1)
    view = open(conn)
    doc = Kitchen.load(scope)
    {:ok, other} = Kitchen.save(doc, Map.put(doc.body, "stock", %{"riso" => 5000}))
    view |> element("#riga-tempeh .shop-tick") |> render_click()
    assert render(view) =~ "altro dispositivo"
    assert Kitchen.load(scope) == other
    refute has_element?(view, "#riga-riso")
  end

  test "the budget is optional, checked, and tells what is left", %{scope: scope, conn: conn} do
    ready(scope, &quiet/1)
    view = open(conn)

    for bad <- ["abc", "-4", "1000000"] do
      view |> form("#budget-form", amount: bad) |> render_submit()
      assert render(view) =~ "Scrivi un importo in euro"
    end

    refute body(scope)["targets"]["budget"]
    view |> form("#budget-form", amount: "70,50") |> render_submit()
    assert has_element?(view, ".money", "70,50 €")
    view |> form("#budget-form", amount: "") |> render_submit()
    refute has_element?(view, ".money", "70,50 €")
  end

  test "prices come from the receipts of this kitchen, and say what they leave out", %{
    scope: scope,
    conn: conn
  } do
    food =
      Kitchens.food("my-test", %{"name" => "Fagioli di prova", "protein" => 8, "store" => "Base"})

    entry = %{
      "links" => %{"test" => "my-test"},
      "price_basis" => %{"test" => Map.take(food, ~w(pack unit))},
      "receipt" => %{
        "currency" => "EUR",
        "total_cents" => 120,
        "lines" => [%{"key" => "test", "paid_cents" => 120, "packages" => 1}]
      }
    }

    ready(scope, fn body ->
      body
      |> quiet()
      |> put_in(["foods", "my-test"], food)
      |> Map.put("imports", %{"sample" => entry})
    end)

    view = open(conn)
    assert has_element?(view, ".money .stat", "1,80 €")
    assert has_element?(view, ".money .stat", "fagioli di prova, 4,80 € al kg")
    # Without a date a receipt does not count in the week.
    assert has_element?(view, ".money .stat", "1 senza data non contano")
    refute has_element?(view, ".money .stat b", "1,20 €")
    %{scope: other_scope} = Kitchens.member()
    refute Dispensa.Costs.budget(Kitchen.load(other_scope).body)
  end

  test "what is ticked stays in the trolley when the menu no longer needs it", %{
    scope: scope,
    conn: conn
  } do
    ready(scope, &(&1 |> quiet() |> Map.put("cart", %{"lievito" => 125})))
    view = open(conn)
    assert has_element?(view, "#nel-carrello #riga-lievito .shop-tick[aria-pressed=true]")
    view |> element("button[phx-click=finish]") |> render_click()
    assert body(scope)["stock"] == %{"lievito" => 125}
  end

  test "ticked items move to Nel carrello and product sheet lets you adjust home stock", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    view = open(conn)
    refute has_element?(view, "#nel-carrello")

    view |> element("#riga-riso .shop-tick") |> render_click()
    assert has_element?(view, "#nel-carrello", "Nel carrello (1)")
    assert has_element?(view, "#nel-carrello #riga-riso .shop-tick[aria-pressed=true]")

    view |> element("#nel-carrello #riga-riso .shop-tick") |> render_click()
    refute has_element?(view, "#nel-carrello")

    view |> element("#riga-riso button[phx-click=product]") |> render_click()
    assert has_element?(view, "#prodotto .shop-home", "In casa")
    before = body(scope)["stock"]["riso"] || 0
    view |> element("#prodotto button[phx-click=home-stock][phx-value-step=up]") |> render_click()
    assert (body(scope)["stock"]["riso"] || 0) > before
  end
end
