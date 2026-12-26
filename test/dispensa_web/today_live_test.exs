defmodule DispensaWeb.TodayLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Bands, Dishes, Extras, Ideas, Kitchen, Kitchens}
  alias DispensaWeb.{Display, TodayLive}
  @endpoint DispensaWeb.Endpoint

  setup do: Kitchens.isolated_live()

  defp body(scope), do: Kitchen.load(scope).body
  defp meal(scope, date, slot), do: Kitchens.meal(body(scope), date, slot)

  defp ready(scope, change \\ & &1),
    do: Kitchens.ready(scope, &(&1 |> Kitchens.with_menu() |> change.()))

  defp open(conn, slot) do
    names = %{"breakfast" => "colazione", "lunch" => "pranzo", "dinner" => "cena"}
    {:ok, view, _} = live(conn, "/?pasto=#{names[slot]}")
    view
  end

  test "the next meal is shown as pieces with its values, and the day below", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    {:ok, view, _} = live(conn, "/")
    assert has_element?(view, "h1", "Colazione")
    assert has_element?(view, ".strip a", "")
    assert has_element?(view, ".rest .meal-row", "Pranzo")
    refute has_element?(view, ".shift")

    view = open(conn, "lunch")
    for band <- ~w(P V B), do: assert(has_element?(view, ".band[data-band=#{band}]"))
    assert has_element?(view, ".band[data-band=P] .stop[data-id=tofu-affumicato]")
    assert has_element?(view, ".figures", "kcal")
    assert has_element?(view, ".why button")
    assert has_element?(view, "button", "Mangiato")
  end

  test "another tofu in a written dish is marked as still to try", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope, fn body ->
      recipes = Kitchen.catalog("recipes")
      Kitchen.put_meal(body, today, "lunch", %{"id" => "riso-spinaci"}, recipes)
    end)

    view = open(conn, "lunch")
    assert has_element?(view, ".band[data-band=P] .stop em", "abbinamento da verificare")

    refute has_element?(
             view,
             ".band[data-band=P] .stop[data-id=tofu-affumicato] em",
             "abbinamento"
           )
  end

  test "a dish with a proven swap says on how many recipes", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope, fn body ->
      recipes = Kitchen.catalog("recipes")
      proof = [%{"id" => "tofu-affumicato", "sources" => ["recipes:a", "recipes:b"]}]
      meal = %{"id" => "tofu-forno", "proof" => proof}
      Kitchen.put_meal(body, today, "lunch", meal, recipes)
    end)

    view = open(conn, "lunch")
    view |> element(".why button") |> render_click()
    assert has_element?(view, "#ricetta p", "Scambio provato da 2 ricette approvate.")
  end

  test "a proof on a recipe of another site shows its link", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    [record | _] = Dispensa.Sources.approved()

    ready(scope, fn body ->
      recipes = Kitchen.catalog("recipes")
      proof = [%{"id" => "tofu-affumicato", "sources" => [record["id"]]}]
      meal = %{"id" => "tofu-forno", "proof" => proof}
      Kitchen.put_meal(body, today, "lunch", meal, recipes)
    end)

    view = open(conn, "lunch")
    view |> element(".why button") |> render_click()
    assert has_element?(view, "#ricetta p", "Scambio provato da 1 ricetta approvata.")
    assert has_element?(view, "#ricetta a[href='#{record["url"]}']")
  end

  test "a dish that almost cooks itself fits five minutes and says so", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    heated = %{"sedanini" => 80, "tg-bonduelle-ratatouille" => 250, "tofu-affumicato" => 90}

    ready(scope, fn body ->
      foods = Kitchen.catalog("catalog")
      Dishes.put(body, today, "lunch", heated, foods, Kitchen.catalog("recipes"))
    end)

    view = open(conn, "lunch")
    assert has_element?(view, ".figures div", "15")
    assert has_element?(view, ".hero-text p", "Poco lavoro")
  end

  test "a dish saved with the words of another food reads right", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    items = %{"edamame" => 130, "carote" => 150, "riso" => 60}

    ready(scope, fn body ->
      recipes = Kitchen.catalog("recipes")
      foods = Kitchen.catalog("catalog")
      body = Dishes.put(body, today, "lunch", items, foods, recipes)
      steps = ["recipes", Kitchens.meal(body, today, "lunch")["id"], "steps"]
      put_in(body, steps, ["Dividi i broccoli già cotti in cimette e scaldali con poca acqua."])
    end)

    view = open(conn, "lunch")
    view |> element(".why button") |> render_click()
    assert has_element?(view, "#ricetta", "Edamame con carote e basmati")
    assert has_element?(view, "#ricetta .steps li", "carote")
    refute has_element?(view, "#ricetta .steps li", "broccoli")
  end

  test "logging moves the stock once, goes on to the next meal and can be undone", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    stock = %{"tofu-affumicato" => 400, "sedanini" => 60}
    ready(scope, &Map.put(&1, "stock", stock))
    view = open(conn, "lunch")
    view |> element(".act button", "Mangiato") |> render_click()
    assert meal(scope, today, "lunch")["done"]
    assert body(scope)["stock"]["tofu-affumicato"] == 220
    assert body(scope)["stock"]["sedanini"] == 0
    assert has_element?(view, "[role=status], .toast, .notice", "In casa hai finito")
    assert has_element?(view, "h1", "Colazione")

    # A second tap from a page that did not notice takes it back, never twice.
    view |> element("button[phx-click=undo]") |> render_click()
    refute meal(scope, today, "lunch")["done"]
    assert body(scope)["stock"] == stock
  end

  test "a meal of any past day can be logged, one of the next days cannot", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    past = Date.add(today, -1)
    {:ok, view, _} = live(conn, "/?giorno=#{past}")

    for slot <- Kitchen.slots() do
      view |> element(".meal-row button[phx-value-slot=#{slot}]") |> render_click()
      assert meal(scope, past, slot)["done"]
    end

    assert has_element?(view, "h1", "Giornata chiusa")
    refute has_element?(view, ".shift")

    {:ok, view, _} = live(conn, "/?giorno=#{Date.add(today, 1)}")
    refute has_element?(view, ".meal-row button[phx-click=done]")
    refute has_element?(view, ".act")
    render_click(view, "done", %{"slot" => "lunch"})
    refute meal(scope, Date.add(today, 1), "lunch")["done"]
  end

  test "another brand keeps the name and the steps of an idea", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    foods = Kitchen.catalog("catalog")
    polenta = "off-8002330008833"

    ready(scope, fn body ->
      {ideas, _} = Ideas.candidates(body, foods, %{month: today.month})
      template = "idea-polenta-lenticchie-funghi-trifolati"
      {id, recipe} = Enum.find(ideas, fn {_, r} -> r["template"] == template end)

      # The brand of the book, whatever the shops of this kitchen are.
      items = Map.new(recipe["items"], fn {i, q} -> {polenta?(foods[i], i, polenta), q} end)
      recipe = Map.put(recipe, "items", items)
      day = "#{Date.day_of_week(today) - 1}-lunch"

      body
      |> put_in(["recipes", id], recipe)
      |> put_in(
        ["weeks", Kitchen.week_id(today), "meals", day],
        %{"id" => id, "items" => items}
      )
    end)

    view = open(conn, "lunch")
    [new | _] = "B" |> then(&alternatives(view, &1)) |> List.delete(polenta)
    assert Bands.info(foods[new]).family == "polenta"

    render_click(view, "piece", %{"from" => polenta, "to" => new})
    recipe = body(scope)["recipes"][meal(scope, today, "lunch")["id"]]
    assert is_map_key(recipe["items"], new)
    assert recipe["name"] == "Polenta con lenticchie e funghi trifolati"
    assert render(view) =~ "Polenta con lenticchie e funghi trifolati"
  end

  defp polenta?(food, id, wanted),
    do: if(Bands.info(food).family == "polenta", do: wanted, else: id)

  test "one piece changes, the others and the other days stay", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    view = open(conn, "lunch")
    before = meal(scope, today, "lunch")
    others = Map.delete(Kitchen.meals(body(scope), Kitchen.week_id(today)), key(today, "lunch"))

    [new | _] = alternatives(view, "P")
    render_click(view, "piece", %{"from" => "tofu-affumicato", "to" => new})
    after_ = meal(scope, today, "lunch")
    assert after_["items"][new] > 0
    refute after_["items"]["tofu-affumicato"]
    assert after_["items"]["sedanini"]
    assert after_["pin"]
    assert after_["id"] != before["id"]
    assert body(scope)["recipes"][after_["id"]]["items"] == after_["items"]

    assert Map.delete(Kitchen.meals(body(scope), Kitchen.week_id(today)), key(today, "lunch")) ==
             others

    # Going back is the same gesture: what was there stays among the choices.
    assert "tofu-affumicato" in alternatives(view, "P")
    render_click(view, "piece", %{"from" => new, "to" => "tofu-affumicato"})
    assert meal(scope, today, "lunch")["items"] |> Map.keys() == Map.keys(Kitchens.plate("lunch"))
    assert meal(scope, today, "lunch")["id"] == before["id"]

    # A product that was not among the choices is ignored.
    saved = Kitchen.load(scope)
    render_click(view, "piece", %{"from" => "tofu-affumicato", "to" => "latte-avena"})
    assert Kitchen.load(scope) == saved
  end

  defp key(date, slot), do: Kitchen.key({Date.day_of_week(date) - 1, slot})

  defp alternatives(view, band) do
    view
    |> render()
    |> LazyHTML.from_document()
    |> LazyHTML.query(".band[data-band=#{band}] .stop[aria-hidden=true]")
    |> LazyHTML.attribute("data-id")
  end

  test "a product refused on another device is not accepted at the second try", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    view = open(conn, "lunch")
    [new | _] = alternatives(view, "P")
    doc = Kitchen.load(scope)
    {:ok, _} = Kitchen.save(doc, put_in(doc.body, [Access.key("ratings", %{}), new], 1))
    before = meal(scope, today, "lunch")

    render_click(view, "piece", %{"from" => "tofu-affumicato", "to" => new})
    assert has_element?(view, "[data-toast=error]", "altro dispositivo")
    refute new in alternatives(view, "P")
    render_click(view, "piece", %{"from" => "tofu-affumicato", "to" => new})
    assert meal(scope, today, "lunch") == before
  end

  test "what clashes with the new protein is no longer offered beside it", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    view = open(conn, "lunch")
    foods = Dispensa.Discovery.current().foods
    table = Dispensa.Pairings.table()
    family = &Dispensa.Bands.info(foods[&1]).family

    {protein, base} =
      Enum.find_value(alternatives(view, "P"), fn protein ->
        base =
          Enum.find(alternatives(view, "B"), fn base ->
            Dispensa.Pairings.score(table, family.(protein), family.(base)) <= -2
          end)

        base && {protein, base}
      end)

    render_click(view, "piece", %{"from" => "tofu-affumicato", "to" => protein})
    changed = meal(scope, today, "lunch")
    assert changed["items"][protein]
    bases = alternatives(view, "B")
    assert bases != []
    refute base in bases
    render_click(view, "piece", %{"from" => "sedanini", "to" => base})
    assert meal(scope, today, "lunch") == changed
  end

  test "a band keeps its place on the page and shares it with no other", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    view = open(conn, "lunch")
    names = fn -> view |> render() |> ids(".track", "id") end
    before = names.()
    [protein] = view |> render() |> ids(".track[data-from=tofu-affumicato]", "id")
    [new | _] = alternatives(view, "P")
    render_click(view, "piece", %{"from" => "tofu-affumicato", "to" => new})
    assert Enum.sort(names.()) == Enum.sort(before)
    assert has_element?(view, "##{protein}[data-from='#{new}']")

    # The first product comes back from another device, beside the new one.
    doc = Kitchen.load(scope)
    path = ["weeks", Kitchen.week_id(today), "meals", key(today, "lunch"), "items"]
    {:ok, _} = Kitchen.save(doc, put_in(doc.body, path ++ ["tofu-affumicato"], 90))
    [base | _] = alternatives(view, "B")
    render_click(view, "piece", %{"from" => "sedanini", "to" => base})
    assert has_element?(view, "[data-toast=error]", "altro dispositivo")
    assert [_, _, _, _] = after_all = names.()
    assert after_all == Enum.uniq(after_all)
    assert has_element?(view, "##{protein}[data-from='#{new}']")
  end

  test "the alternatives respect votes and shops", %{scope: scope, conn: conn} do
    ready(scope)
    [first, second | _] = alternatives(open(conn, "lunch"), "P")
    doc = Kitchen.load(scope)
    {:ok, _} = Kitchen.save(doc, put_in(doc.body, ["ratings", first], 1))
    left = alternatives(open(conn, "lunch"), "P")
    refute first in left
    assert second in left

    doc = Kitchen.load(scope)

    {:ok, _} =
      Kitchen.save(doc, Map.put(doc.body, "stores", %{"preferred" => ["Lidl"], "strict" => true}))

    foods = Dispensa.Discovery.current().foods

    for id <- alternatives(open(conn, "lunch"), "P") do
      refute Dispensa.Stores.outside?(foods[id], ["Lidl"])
    end
  end

  test "a strict shop alternative disappears when another device uses the stock", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    id = "cotolette-vemondo"

    ready(scope, fn body ->
      body
      |> put_in(["stores", "strict"], true)
      |> put_in(["stock", id], 100)
      |> put_in(["ratings", id], 5)
    end)

    view = open(conn, "dinner")
    assert id in alternatives(view, "P")
    render_click(view, "double", %{})
    refute id in alternatives(view, "P")
    render_click(view, "double", %{})
    assert id in alternatives(view, "P")
    doc = Kitchen.load(scope)
    {:ok, other} = Kitchen.save(doc, put_in(doc.body, ["stock", id], 50))
    render_click(view, "piece", %{"from" => "tempeh", "to" => id})
    assert has_element?(view, "[data-toast=error]", "altro dispositivo")
    refute id in alternatives(view, "P")
    render_click(view, "piece", %{"from" => "tempeh", "to" => id})
    assert Kitchen.load(scope) == other
    assert meal(scope, today, "dinner")["items"] == Kitchens.plate("dinner")
  end

  test "a change made elsewhere is never overwritten", %{scope: scope, conn: conn, today: today} do
    ready(scope)
    view = open(conn, "lunch")
    [new | _] = alternatives(view, "P")
    doc = Kitchen.load(scope)
    {:ok, other} = Kitchen.save(doc, put_in(doc.body, ["stock", "riso"], 100))
    render_click(view, "piece", %{"from" => "tofu-affumicato", "to" => new})
    assert render(view) =~ "altro dispositivo"
    assert Kitchen.load(scope) == other
    # The page has caught up: the same gesture works now.
    render_click(view, "piece", %{"from" => "tofu-affumicato", "to" => new})
    assert meal(scope, today, "lunch")["items"][new]
    assert body(scope)["stock"]["riso"] == 100
  end

  test "the time belongs to this meal, to every such weekday or to every day", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    week = Kitchen.week_id(today)
    day = Date.day_of_week(today) - 1

    for {time_scope, exceptions, same_day, others} <- [
          {"once", 1, false, false},
          {"weekday", 0, true, false},
          # The days of this week already gone keep the time they had.
          {"always", day, true, true}
        ] do
      doc = Kitchen.load(scope)

      {:ok, _} =
        Kitchen.save(
          doc,
          doc.body |> Map.put("weekly_modes", %{}) |> put_in(["weeks", week, "modes"], %{})
        )

      view = open(conn, "dinner")
      view |> element("button[phx-value-name=time]") |> render_click()
      render_click(view, "time-scope", %{"scope" => time_scope})
      view |> element("#tempo button[phx-value-time=out]") |> render_click()

      assert map_size(Kitchen.exceptions(body(scope), week)) == exceptions
      assert Kitchen.meal_mode(body(scope), week, {day, "dinner"}) == "out"
      assert Kitchen.weekly_modes(body(scope))[{day, "dinner"}] == "out" == same_day

      assert Kitchen.weekly_modes(body(scope))[{rem(day + 1, 7), "dinner"}] == "out" == others
      refute meal(scope, today, "dinner")
      assert render(view) =~ "Mangi fuori"
      # Eating out keeps the plan of the other days.
      assert meal(scope, Date.add(today, 1), "lunch")
    end
  end

  test "a time changed while the menu is being composed wins", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    week = Kitchen.week_id(today)
    dinner = key(today, "dinner")

    ready(
      scope,
      &update_in(&1, ["weeks", week, "meals"], fn meals -> Map.delete(meals, dinner) end)
    )

    view = open(conn, "dinner")
    render_click(view, "sheet", %{"name" => "time"})
    render_click(view, "time", %{"time" => "out"})
    render_async(view, 30_000)
    refute meal(scope, today, "dinner")
    assert Kitchen.meal_mode(body(scope), week, {Date.day_of_week(today) - 1, "dinner"}) == "out"
  end

  test "a menu composed while another device saves is completed, without an error", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    week = Kitchen.week_id(today)
    dinner = key(today, "dinner")

    ready(
      scope,
      &update_in(&1, ["weeks", week, "meals"], fn meals -> Map.delete(meals, dinner) end)
    )

    view = open(conn, "dinner")
    doc = Kitchen.load(scope)
    {:ok, _} = Kitchen.save(doc, put_in(doc.body, ["stock", "riso"], 500))

    for _ <- 1..2, do: render_async(view, 30_000)
    refute has_element?(view, "[data-toast=error]")
    assert meal(scope, today, "dinner")["id"]
    assert body(scope)["stock"]["riso"] == 500
    assert has_element?(view, ".band")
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
    view |> element("button", "Scegli un altro piatto") |> render_click()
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
    view |> element("button[phx-value-name=ideas]") |> render_click()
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
    view |> element("button[phx-value-name=ideas]") |> render_click()
    render_async(view, 20_000)
    refute has_element?(view, "#idee .idea", "già in programma")
    search(view, "tempeh funghi")
    assert has_element?(view, "#piatti-home .idea", ~r/#{now}\s+già in programma/)

    search(view, "sedanini di lenticchie")
    assert has_element?(view, "#idee", "Nessun piatto con «sedanini di lenticchie»: si trova da")
    assert has_element?(view, "#idee a[href='/impostazioni']", "Cambia i tuoi negozi")
    search(view, "seitan inesistente")
    assert has_element?(view, "#idee", "Nessun piatto con «seitan inesistente».")
    refute has_element?(view, "#idee a[href='/impostazioni']")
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

    view |> element(".home-only [role=switch][aria-checked=false]") |> render_click()
    assert body(scope)["home_only"]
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
    view |> element(".home-only [role=switch][aria-checked=true]") |> render_click()
    refute body(scope)["home_only"]
    assert has_element?(view, ".home-only [role=switch][aria-checked=false]")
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
    {:ok, view, _} = live(conn, day <> "&pasto=cena")
    assert has_element?(view, ".band[data-band=P] .stop:not([aria-hidden]) em", "non in casa")
    assert has_element?(view, ".home-only", "Per questo piatto ti manca tempeh di soia bio.")
    refute has_element?(view, ".why", "scade")
    {:ok, lunch, _} = live(conn, day <> "&pasto=pranzo")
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
    view |> element("button[phx-value-name=ideas]") |> render_click()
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
    view |> element("button[phx-value-name=ideas]") |> render_click()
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
    {:ok, view, _} = live(conn, address <> "&con=tempeh")
    render_async(view, 20_000)
    assert has_element?(view, "#idee [role=switch][aria-checked=true]")
    assert has_element?(view, "#idee button[phx-value-id=tempeh][aria-pressed=true]")
    # What the person came with opens the row, where it can be taken away.
    assert ["tempeh" | _] = view |> render() |> ids("#idee button[phx-click=with]")
    assert [_ | _] = texts(view, "#piatti-home .idea b")
    refute body(scope)["home_only"]
    view |> element(".rest .meal-row a", "Colazione") |> render_click()
    assert has_element?(view, ".home-only [role=switch][aria-checked=false]")
    refute has_element?(view, "#idee")

    # Something that is not at home cannot be asked for, and a meal already
    # eaten has nothing to choose.
    {:ok, view, _} = live(conn, address <> "&con=broccoli")
    render_async(view, 20_000)
    assert has_element?(view, "#piatti-home")
    refute has_element?(view, "#idee button[aria-pressed=true]")
    view |> element(".act button", "Mangiato") |> render_click()
    {:ok, view, _} = live(conn, address)
    refute has_element?(view, "#idee")
  end

  test "«cosa posso cucinare» is about the next lunch or dinner still to eat", %{
    scope: scope,
    today: today
  } do
    doc = ready(scope)
    at = fn body -> TodayLive.cook_path(%{today: today, body: body}) end
    assert at.(doc.body) =~ ~r"giorno=#{today}&pasto=(pranzo|cena)&piatti=casa$"
    assert TodayLive.cook_path(%{today: today, body: doc.body}, "tempeh") =~ "&con=tempeh"

    recipes = Map.merge(Kitchen.catalog("recipes"), doc.body["recipes"])
    week = Kitchen.week_id(today)

    eaten =
      for slot <- ~w(lunch dinner), reduce: doc.body do
        body -> Kitchen.toggle_done(body, week, key(today, slot), recipes)
      end

    assert at.(eaten) =~ "giorno=#{Date.add(today, 1)}&pasto=pranzo"
  end

  test "a touch, or any other piece, can be taken off the plate and put back", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    view = open(conn, "lunch")
    items = fn -> meal(scope, today, "lunch")["items"] end
    before = items.()
    view |> element("button[phx-click=add-band][phx-value-band=T]") |> render_click()
    assert has_element?(view, "[data-toast]", "Aggiunto: ")
    more = items.()
    assert [touch] = Map.keys(more) -- Map.keys(before)

    view |> element(".band[data-band=T] button[aria-label^=Togli]") |> render_click()
    assert items.() == before
    assert has_element?(view, "[data-toast]", "Tolto: ")
    refute has_element?(view, ".band[data-band=T]")
    view |> element("button[phx-click=undo]") |> render_click()
    assert items.() == more

    # Down to one piece, which stays: a dish with nothing in it is not a dish.
    for id <- [touch | tl(Map.keys(before))],
        do: view |> element(".band button.remove[phx-value-id='#{id}']") |> render_click()

    assert [last] = Map.keys(items.())
    refute has_element?(view, "button[phx-click=piece-remove]")
    render_click(view, "piece-remove", %{"id" => last})
    render_click(view, "piece-remove", %{"id" => "non-esiste"})
    assert Map.keys(items.()) == [last]
  end

  test "the numbers of the meal and those of the day are apart, and bars match them", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    foods = Dispensa.Discovery.current().foods

    ready(scope, fn body ->
      recipes = Map.merge(Kitchen.catalog("recipes"), body["recipes"])
      Kitchen.toggle_done(body, Kitchen.week_id(today), key(today, "breakfast"), recipes)
    end)

    view = open(conn, "lunch")
    recipes = Map.merge(Kitchen.catalog("recipes"), body(scope)["recipes"])

    totals =
      Map.new(Kitchen.slots(), fn slot ->
        {slot, Dispensa.Planner.totals(foods, Kitchen.items(meal(scope, today, slot), recipes))}
      end)

    # Above, the meal; a sentence and the bars, the whole day.
    assert has_element?(view, ".hero .figures", Display.n(totals["lunch"].kcal))
    refute has_element?(view, ".hero .meter")

    for {row, unit, key} <- [{1, "kcal", :kcal}, {2, "g", :protein}] do
      total = Enum.sum(for {_, t} <- totals, do: t[key])
      goal = body(scope)["targets"][Atom.to_string(key)]
      bar = ".rest .meter:nth-of-type(#{row})"
      assert has_element?(view, bar, "#{Display.n(total)} su #{Display.n(goal)} #{unit}")
      [eaten, planned, line] = for part <- ~w(eaten planned goal), do: share(view, bar, part)
      assert_in_delta (eaten + planned) / line, total / goal, 0.01
      assert_in_delta eaten / line, totals["breakfast"][key] / goal, 0.01
      assert eaten + planned <= 100
    end

    day = Enum.sum(for {_, t} <- totals, do: t.kcal)
    assert has_element?(view, ".hero", "Tutta la giornata: #{Display.n(day)} kcal")
  end

  defp share(view, bar, part) do
    [style] = view |> render() |> ids("#{bar} .#{part}", "style")
    [_, value] = Regex.run(~r/(?:width|left):([\d.]+)%/, style)
    {value, _} = Float.parse(value)
    value
  end

  defp texts(view, selector) do
    view
    |> render()
    |> LazyHTML.from_document()
    |> LazyHTML.query(selector)
    |> Enum.map(&String.trim(LazyHTML.text(&1)))
  end

  defp ids(html, selector, name \\ "phx-value-id") do
    html
    |> LazyHTML.from_document()
    |> LazyHTML.query(selector)
    |> LazyHTML.attribute(name)
  end

  test "quantities can be corrected and a product added or removed", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    view = open(conn, "lunch")
    view |> element("button[phx-value-name=amounts]") |> render_click()

    view
    |> form("#quantita-form", %{"qty" => %{"sedanini" => "71"}})
    |> render_change(%{"_target" => ["qty", "sedanini"]})

    render_click(view, "draft-step", %{"id" => "tofu-affumicato", "dir" => "down"})
    render_change(view, "draft", %{"_target" => ["query"], "query" => "lievito koro"})
    view |> element("#quantita [phx-value-id=lievito][phx-click=draft-add]") |> render_click()
    assert meal(scope, today, "lunch")["items"] == Kitchens.plate("lunch")
    view |> form("#quantita-form") |> render_submit()

    items = meal(scope, today, "lunch")["items"]
    assert items["sedanini"] == 71
    assert items["tofu-affumicato"] < 180
    assert items["lievito"] > 0

    # An empty dish is not a dish.
    view |> element("button[phx-value-name=amounts]") |> render_click()
    for {id, _} <- items, do: render_click(view, "draft-remove", %{"id" => id})
    render_submit(view, "draft-save", %{})
    assert render(view) =~ "Il piatto è vuoto"
    assert meal(scope, today, "lunch")["items"] == items
  end

  test "meal search finds the displayed name and lets you revisit a portion without adding it twice",
       %{scope: scope, conn: conn, today: today} do
    ready(scope)
    view = open(conn, "lunch")
    view |> element("button[phx-value-name=amounts]") |> render_click()
    before = body(scope)
    search = fn q -> view |> form("#quantita-form", query: q) |> render_change() end
    add = "#quantita [phx-click=draft-add][phx-value-id=alpro-cacao]"
    more = "#quantita [phx-click=more-products]"

    search.("alpro")
    assert length(ids(render(view), "#quantita [phx-click=draft-add]")) == 8
    refute has_element?(view, add)
    view |> element(more) |> render_click()
    assert has_element?(view, add)

    for query <- [
          "bevanda di soia al ",
          "BEVANDA DI SOIA AL CACAO",
          "Alpro cacao",
          "alpro plant protein",
          "soia protein al cioccolato"
        ] do
      search.(query)
      assert has_element?(view, add, "Soia Protein al cioccolato")
    end

    search.("alpro")
    assert length(ids(render(view), "#quantita [phx-click=draft-add]")) == 8
    search.("alpro cacao")
    view |> element(add) |> render_click()
    assert has_element?(view, "#q-alpro-cacao")

    view
    |> form("#quantita-form", qty: %{"alpro-cacao" => "237"})
    |> render_change(%{"_target" => ["qty", "alpro-cacao"]})

    search.("alpro")
    assert has_element?(view, "#quantita .in-meal", "Già nel pasto")
    assert has_element?(view, "#quantita .in-meal", "237 ml")
    view |> element(more) |> render_click()
    refute has_element?(view, add)
    search.("alpro cacao")
    refute has_element?(view, add)
    refute has_element?(view, "#quantita", "Nessun prodotto")
    render_click(view, "draft-add", %{"id" => "alpro-cacao"})
    assert has_element?(view, "#q-alpro-cacao input[value='237']")
    assert body(scope) == before
    view |> form("#quantita-form") |> render_submit()
    assert meal(scope, today, "lunch")["items"]["alpro-cacao"] == 237
    assert body(scope)["stock"] == before["stock"]
  end

  test "clearing a failed search resets results and removing a portion makes it available again",
       %{scope: scope, conn: conn} do
    ready(scope, &put_in(&1, ["stock", "alpro-cacao"], 1000))
    view = open(conn, "lunch")
    view |> element("button[phx-value-name=amounts]") |> render_click()
    search = fn q -> view |> form("#quantita-form", query: q) |> render_change() end
    add = "#quantita [phx-click=draft-add][phx-value-id=alpro-cacao]"
    search.("nessunacorrispondenza")
    assert has_element?(view, "#quantita [role=status]", "Nessun prodotto")
    search.("  ")
    refute has_element?(view, "#quantita", "Nessun prodotto")
    refute has_element?(view, "#quantita [phx-click=draft-add]")
    search.("alpro")
    assert has_element?(view, add)
    view |> element(add) |> render_click()
    search.("alpro cacao")
    view |> element("#q-alpro-cacao [phx-click=draft-remove]") |> render_click()
    assert has_element?(view, add)
    refute has_element?(view, "#quantita .in-meal")
    assert body(scope)["stock"]["alpro-cacao"] == 1000
  end

  test "a full draft keeps its portions editable and explains how to add another product", %{
    scope: scope,
    conn: conn
  } do
    ready(scope, fn body ->
      personal = Map.new(1..17, fn i -> {"sample-#{i}", Kitchens.food("sample-#{i}")} end)
      Map.put(body, "foods", personal)
    end)

    view = open(conn, "lunch")
    view |> element("button[phx-value-name=amounts]") |> render_click()
    before = body(scope)
    for i <- 1..17, do: render_click(view, "draft-add", %{"id" => "sample-#{i}"})
    view |> form("#quantita-form", query: "alpro cacao") |> render_change()
    assert has_element?(view, "#quantita [role=status]", "limite di 20 prodotti")
    refute has_element?(view, "#quantita [phx-click=draft-add]")
    view |> form("#quantita-form", query: "sedanini") |> render_change()
    assert has_element?(view, "#quantita .in-meal", "Già nel pasto")
    view |> element("#q-sedanini [phx-click=draft-remove]") |> render_click()
    assert has_element?(view, "#quantita [phx-click=draft-add][phx-value-id=sedanini]")
    assert body(scope) == before
  end

  test "the manual search distinguishes equal packs and saves a snack without changing stock", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    view = open(conn, "lunch")
    view |> element("button[phx-value-name=amounts]") |> render_click()
    before = body(scope)
    search = fn q -> render_change(view, "draft", %{"_target" => ["query"], "query" => q}) end
    button = fn id -> "#quantita [phx-click=draft-add][phx-value-id=off-#{id}]" end

    search.("farro perlato Coop")

    for code <- ~w(8001120722461 8001120599520) do
      assert has_element?(view, button.(code), "500 g, #{code}")
    end

    view |> element(button.("8001120722461")) |> render_click()
    search.("farro perlato Coop")
    assert has_element?(view, "#quantita .in-meal", "500 g, 8001120722461")
    assert has_element?(view, button.("8001120599520"), "500 g, 8001120599520")
    view |> element("#q-off-8001120722461 [phx-click=draft-remove]") |> render_click()

    search.("11994211")
    assert has_element?(view, button.("11994211"), "Jordans")

    for {q, code} <- [
          {"patatine classiche Lidl", "4056489230892"},
          {"8003440136744", "8003440136744"}
        ] do
      search.(q)
      view |> element(button.(code)) |> render_click()
    end

    assert has_element?(view, "#q-off-8003440136744 input[value='4']")
    assert body(scope) == before
    view |> form("#quantita-form") |> render_submit()
    saved = meal(scope, today, "lunch")
    assert saved["items"]["off-8003440136744"] == 4
    assert saved["items"]["off-4056489230892"] > 0
    assert body(scope)["recipes"][saved["id"]]["mode"] == "manual"
    assert body(scope)["stock"] == before["stock"]
  end

  test "useful weights are visible both while editing a salad and in its recipe", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope, fn body ->
      items = %{"off-2017360001682" => 65, "off-8019730009469" => 155, "insalata" => 80}

      Dishes.put(
        body,
        today,
        "lunch",
        items,
        Kitchen.catalog("catalog"),
        Kitchen.catalog("recipes")
      )
    end)

    view = open(conn, "lunch")
    view |> element("button[phx-value-name=amounts]") |> render_click()
    assert has_element?(view, "#q-off-2017360001682 small", "grammi di polpa")
    assert has_element?(view, "#q-off-8019730009469 small", "grammi sgocciolati")
    render_click(view, "close")
    view |> element(".why button") |> render_click()
    assert has_element?(view, "#ricetta .ingredients b", "65 g di polpa")
    assert has_element?(view, "#ricetta .ingredients b", "155 g sgocciolati")
  end

  test "a hand-made breakfast still shows the mandatory cooking step", %{scope: scope, conn: conn} do
    ready(scope)
    view = open(conn, "breakfast")
    view |> element("button[phx-value-name=amounts]") |> render_click()
    render_click(view, "draft-add", %{"id" => "off-4335619023314"})
    assert has_element?(view, "#q-off-4335619023314 input[value='75']")
    view |> form("#quantita-form") |> render_submit()
    view |> element(".why button") |> render_click()
    assert has_element?(view, "#ricetta p.note", "10 minuti in padella")
  end

  test "quantities corrected here do not touch a meal logged elsewhere", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    week = Kitchen.week_id(today)
    stock = Map.new(Kitchens.plate("lunch"), fn {id, _} -> {id, 1000} end)

    # On the lunch itself, and on the page that shows the next meal.
    for {path, slot} <- [{"/?pasto=pranzo", "lunch"}, {"/", "breakfast"}] do
      ready(scope, &Map.put(&1, "stock", stock))
      {:ok, view, _} = live(conn, path)
      view |> element("button[phx-value-name=amounts]") |> render_click()

      [id | _] =
        Map.keys(Kitchen.items(meal(scope, today, slot), Kitchen.catalog("recipes")) || %{})

      render_click(view, "draft-step", %{"id" => id, "dir" => "up"})

      doc = Kitchen.load(scope)
      recipes = Map.merge(Kitchen.catalog("recipes"), doc.body["recipes"])
      eaten = Kitchen.toggle_done(doc.body, week, key(today, slot), recipes)
      {:ok, other} = Kitchen.save(doc, eaten)

      render_submit(view, "draft-save", %{})
      assert has_element?(view, "[data-toast=error]", "altro dispositivo")
      refute has_element?(view, "#quantita")
      render_click(view, "draft-remove", %{"id" => id})
      render_submit(view, "draft-save", %{})
      assert Kitchen.load(scope) == other
    end
  end

  test "a dish proposed for a meal does not go to the next one", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    {:ok, view, _} = live(conn, "/")
    assert has_element?(view, "h1", "Colazione")
    view |> element("button[phx-value-name=ideas]") |> render_click()
    [choice | _] = ids(render_async(view, 20_000), "#idee .idea")

    doc = Kitchen.load(scope)
    recipes = Map.merge(Kitchen.catalog("recipes"), doc.body["recipes"])
    week = Kitchen.week_id(today)
    eaten = Kitchen.toggle_done(doc.body, week, key(today, "breakfast"), recipes)
    {:ok, other} = Kitchen.save(doc, eaten)

    for _ <- 1..2, do: render_click(view, "choose", %{"id" => choice})
    assert has_element?(view, "h1", "Pranzo")
    refute has_element?(view, "#idee")
    assert Kitchen.load(scope) == other
  end

  test "a vote of Mai removes the dish and keeps it away", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    view = open(conn, "lunch")
    %{"id" => id} = meal(scope, today, "lunch")
    view |> element(".why button") |> render_click()
    assert has_element?(view, "#ricetta .steps li")
    view |> element("#ricetta button[phx-click=rate][phx-value-vote='1']") |> render_click()
    assert body(scope)["recipe_ratings"][id] == 1
    render_async(view, 30_000)
    week = Kitchen.week_id(today)

    refute Enum.any?(Kitchen.meals(body(scope), week), fn {key, m} ->
             m["id"] == id and String.to_integer(String.first(key)) >= Date.day_of_week(today) - 1
           end)
  end

  test "after a vote of Preferito the page says what happens to the menus", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    view = open(conn, "lunch")

    vote = fn ->
      view |> element(".why button") |> render_click()
      view |> element("#ricetta button[phx-click=rate][phx-value-vote='5']") |> render_click()
      assert body(scope)["recipe_ratings"][meal(scope, today, "lunch")["id"]] == 5
      view |> element("[data-toast]") |> render()
    end

    # The menu of the next week has this dish already, but not the one with a touch more.
    already = vote.()
    assert already =~ "Tornerà nei prossimi menù."
    refute already =~ "settimana prossima"
    view |> element("button[phx-click=add-band][phx-value-band=T]") |> render_click()
    assert vote.() =~ "Quello della settimana prossima c’è già"
  end

  test "cooking twice as much leaves tomorrow's lunch ready", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    tomorrow = Date.add(today, 1)
    view = open(conn, "dinner")
    view |> element("button[phx-click=double]") |> render_click()
    %{"id" => id} = meal(scope, today, "dinner")
    assert %{"id" => ^id, "ready" => from} = meal(scope, tomorrow, "lunch")
    assert from == "#{Kitchen.week_id(today)}/#{key(today, "dinner")}"
    assert has_element?(view, "button[phx-click=double][aria-pressed=true]")
    view |> element("button[phx-click=double]") |> render_click()
    refute meal(scope, tomorrow, "lunch")["ready"]
  end

  test "the lunch replaced by cooking twice comes back with its dish", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    tomorrow = Date.add(today, 1)
    foods = Dispensa.Discovery.current().foods
    items = %{"tofu-affumicato" => 125, "carote" => 200, "pane" => 70}

    # Nobody else in the calendar has this dish.
    ready(scope, fn body ->
      recipes = Map.merge(Kitchen.catalog("recipes"), body["recipes"])
      Dispensa.Dishes.put(body, tomorrow, "lunch", items, foods, recipes, pin: false)
    end)

    %{"id" => id} = lunch = meal(scope, tomorrow, "lunch")
    dish = body(scope)["recipes"][id]
    assert dish["name"]

    view = open(conn, "dinner")
    view |> element("button[phx-click=double]") |> render_click()
    assert meal(scope, tomorrow, "lunch")["was"]["id"] == id

    # Any later change of the menu tidies up the dishes nobody uses.
    doc = Kitchen.load(scope)
    {:ok, _} = Kitchen.save(doc, Kitchen.prune_dynamic_recipes(doc.body))
    view = open(conn, "dinner")
    view |> element("button[phx-click=double]") |> render_click()
    assert meal(scope, tomorrow, "lunch") == lunch
    assert body(scope)["recipes"][id] == dish
  end

  test "what was eaten outside the menu counts, and the rest of the day can make up for it", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    pizza = %{
      "name" => "Pizza",
      "amount" => "una",
      "kcal" => 1100,
      "protein" => 40,
      "carbs" => 140,
      "fat" => 40,
      "source" => "stima"
    }

    ready(scope, &Extras.add(&1, today, [pizza]))
    {:ok, view, _} = live(conn, "/")
    assert has_element?(view, ".shift", "fuori menù")
    assert has_element?(view, ".rest .row", "Pizza")
    before = Kitchen.meals(body(scope), Kitchen.week_id(today))

    view |> element("button[phx-click=settle]") |> render_click()
    refute has_element?(view, ".shift")
    assert Kitchen.meals(body(scope), Kitchen.week_id(today)) == before

    {:ok, view, _} = live(conn, "/")
    view |> element("button[phx-click=adjust]") |> render_click()
    assert has_element?(view, "button[phx-click=adjust][disabled]")
    render_async(view, 20_000)
    refute has_element?(view, ".shift button[phx-click=adjust]")
    assert Extras.on(body(scope), today) != []

    # Only the meals still to eat today moved.
    for {key, meal} <- before, not String.starts_with?(key, "#{Date.day_of_week(today) - 1}-") do
      assert Kitchen.meals(body(scope), Kitchen.week_id(today))[key] == meal
    end

    [%{"id" => id}] = Extras.on(body(scope), today)
    view |> element("button[phx-click=extra-remove][phx-value-id='#{id}']") |> render_click()
    assert Extras.on(body(scope), today) == []
  end

  test "a kitchen without a plan starts from the consultation", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/consulenza"}}} = live(conn, "/")
    assert {:error, {:redirect, %{to: "/consulenza"}}} = live(recycle(conn), "/spesa")
  end

  test "the first visit composes the week beside the page and saves it once", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    Kitchens.ready(scope)
    {:ok, view, html} = live(conn, "/")
    assert html =~ "Sto preparando la settimana" or html =~ "Preparo"
    render_async(view, 40_000)
    week = Kitchen.week_id(today)
    first = Date.day_of_week(today) - 1
    meals = Kitchen.meals(body(scope), week)
    assert map_size(meals) == 4 * (7 - first)
    assert has_element?(view, ".band")
    version = Kitchen.load(scope).version
    {:ok, view, _} = live(conn, "/")
    render_async(view, 1000)
    assert Kitchen.load(scope).version == version
  end

  test "dismissing an undo notice hides it without undoing the change", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    {:ok, view, _} = live(conn, "/")
    week = Kitchen.week_id(today)
    key = "#{Date.day_of_week(today) - 1}-breakfast"

    view |> element("button.primary[phx-click=done]") |> render_click()
    assert Kitchen.meals(body(scope), week)[key]["done"]
    assert has_element?(view, "[data-toast=info]")
    assert has_element?(view, "[data-toast=info] button[phx-click=undo]")

    render_hook(view, "dismiss", %{"kind" => "info"})
    refute has_element?(view, "[data-toast=info]")
    assert Kitchen.meals(body(scope), week)[key]["done"]
  end

  test "plate legend, product sheet from Oggi, and recipe timers work", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    view = open(conn, "lunch")

    # Tapping the plate opens the legend sheet.
    view |> element("button.hero-plate") |> render_click()
    assert has_element?(view, "#piatto", "Il tuo piatto")
    assert has_element?(view, "#piatto .plate-legend", "Tocchi (pallini blu)")
    render_hook(view, "close", %{})
    refute has_element?(view, "#piatto")

    # Tapping an ingredient band opens its full product sheet right inside Oggi.
    view |> element(".band[data-band=P] .stop:not([aria-hidden]) .stop-open") |> render_click()
    assert has_element?(view, "#prodotto", "Quanto spesso lo vuoi")
    render_hook(view, "close", %{})
    refute has_element?(view, "#prodotto")

    # Recipe sheet shows timer presets.
    view |> element(".why button") |> render_click()
    assert has_element?(view, "#ricetta .timers [data-timer-start]")

    # Duration extraction handles digits, ranges, Italian words, and defaults.
    extracted =
      TodayLive.recipe_timers(
        %{"steps" => ["Cuoci per 9–11 minuti e lascia riposare cinque minuti. Poi mezz’ora."]},
        []
      )

    assert Enum.map(extracted, & &1.seconds) == [300, 660, 1800]

    assert Enum.map(TodayLive.recipe_timers(%{"steps" => ["Mescola bene."]}, []), & &1.seconds) ==
             [300, 600, 900]
  end

  test "addresses are read with care", %{today: today} do
    assert TodayLive.parse("2020-01-01", today) == today
    assert TodayLive.parse("no", today) == today
    assert TodayLive.parse(Date.to_iso8601(Date.add(today, 3)), today) == Date.add(today, 3)
    assert TodayLive.path(today, nil, today) == "/"
    assert TodayLive.path(today, "dinner", today) == "/?pasto=cena"
  end
end
