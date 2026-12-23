defmodule DispensaWeb.TodayLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Dishes, Extras, Kitchen, Kitchens, Repo}
  alias DispensaWeb.{Display, TodayLive}
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    %{conn: Kitchens.sign_in(), today: Display.today_in_rome()}
  end

  defp body, do: Kitchen.load(:home).body
  defp meal(date, slot), do: Kitchens.meal(body(), date, slot)

  defp ready(change \\ & &1),
    do: Kitchens.ready(:home, &(&1 |> Kitchens.with_menu() |> change.()))

  defp open(conn, slot) do
    names = %{"breakfast" => "colazione", "lunch" => "pranzo", "dinner" => "cena"}
    {:ok, view, _} = live(conn, "/?pasto=#{names[slot]}")
    view
  end

  test "the next meal is shown as pieces with its values, and the day below", %{conn: conn} do
    ready()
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

  test "a dish saved with the words of another food reads right", %{conn: conn, today: today} do
    items = %{"edamame" => 130, "carote" => 150, "riso" => 60}

    ready(fn body ->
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
    conn: conn,
    today: today
  } do
    stock = %{"tofu-affumicato" => 400, "sedanini" => 60}
    ready(&Map.put(&1, "stock", stock))
    view = open(conn, "lunch")
    view |> element(".act button", "Mangiato") |> render_click()
    assert meal(today, "lunch")["done"]
    assert body()["stock"]["tofu-affumicato"] == 220
    assert body()["stock"]["sedanini"] == 0
    assert has_element?(view, "[role=status], .toast, .notice", "In casa hai finito")
    assert has_element?(view, "h1", "Colazione")

    # A second tap from a page that did not notice takes it back, never twice.
    view |> element("button[phx-click=undo]") |> render_click()
    refute meal(today, "lunch")["done"]
    assert body()["stock"] == stock
  end

  test "a meal of any past day can be logged, one of the next days cannot", %{
    conn: conn,
    today: today
  } do
    ready()
    past = Date.add(today, -1)
    {:ok, view, _} = live(conn, "/?giorno=#{past}")

    for slot <- Kitchen.slots() do
      view |> element(".meal-row button[phx-value-slot=#{slot}]") |> render_click()
      assert meal(past, slot)["done"]
    end

    assert has_element?(view, "h1", "Giornata chiusa")
    refute has_element?(view, ".shift")

    {:ok, view, _} = live(conn, "/?giorno=#{Date.add(today, 1)}")
    refute has_element?(view, ".meal-row button[phx-click=done]")
    refute has_element?(view, ".act")
    render_click(view, "done", %{"slot" => "lunch"})
    refute meal(Date.add(today, 1), "lunch")["done"]
  end

  test "one piece changes, the others and the other days stay", %{conn: conn, today: today} do
    ready()
    view = open(conn, "lunch")
    before = meal(today, "lunch")
    others = Map.delete(Kitchen.meals(body(), Kitchen.week_id(today)), key(today, "lunch"))

    [new | _] = alternatives(view, "P")
    render_click(view, "piece", %{"from" => "tofu-affumicato", "to" => new})
    after_ = meal(today, "lunch")
    assert after_["items"][new] > 0
    refute after_["items"]["tofu-affumicato"]
    assert after_["items"]["sedanini"]
    assert after_["pin"]
    assert after_["id"] != before["id"]
    assert body()["recipes"][after_["id"]]["items"] == after_["items"]

    assert Map.delete(Kitchen.meals(body(), Kitchen.week_id(today)), key(today, "lunch")) ==
             others

    # Going back is the same gesture: what was there stays among the choices.
    assert "tofu-affumicato" in alternatives(view, "P")
    render_click(view, "piece", %{"from" => new, "to" => "tofu-affumicato"})
    assert meal(today, "lunch")["items"] |> Map.keys() == Map.keys(Kitchens.plate("lunch"))
    assert meal(today, "lunch")["id"] == before["id"]

    # A product that was not among the choices is ignored.
    saved = Kitchen.load(:home)
    render_click(view, "piece", %{"from" => "tofu-affumicato", "to" => "latte-avena"})
    assert Kitchen.load(:home) == saved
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
    conn: conn,
    today: today
  } do
    ready()
    view = open(conn, "lunch")
    [new | _] = alternatives(view, "P")
    doc = Kitchen.load(:home)
    {:ok, _} = Kitchen.save(doc, put_in(doc.body, [Access.key("ratings", %{}), new], 1))
    before = meal(today, "lunch")

    render_click(view, "piece", %{"from" => "tofu-affumicato", "to" => new})
    assert has_element?(view, "[data-toast=error]", "altro dispositivo")
    refute new in alternatives(view, "P")
    render_click(view, "piece", %{"from" => "tofu-affumicato", "to" => new})
    assert meal(today, "lunch") == before
  end

  test "what clashes with the new protein is no longer offered beside it", %{
    conn: conn,
    today: today
  } do
    ready()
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
    changed = meal(today, "lunch")
    assert changed["items"][protein]
    bases = alternatives(view, "B")
    assert bases != []
    refute base in bases
    render_click(view, "piece", %{"from" => "sedanini", "to" => base})
    assert meal(today, "lunch") == changed
  end

  test "a band keeps its place on the page and shares it with no other", %{
    conn: conn,
    today: today
  } do
    ready()
    view = open(conn, "lunch")
    names = fn -> view |> render() |> ids(".track", "id") end
    before = names.()
    [protein] = view |> render() |> ids(".track[data-from=tofu-affumicato]", "id")
    [new | _] = alternatives(view, "P")
    render_click(view, "piece", %{"from" => "tofu-affumicato", "to" => new})
    assert Enum.sort(names.()) == Enum.sort(before)
    assert has_element?(view, "##{protein}[data-from='#{new}']")

    # The first product comes back from another device, beside the new one.
    doc = Kitchen.load(:home)
    path = ["weeks", Kitchen.week_id(today), "meals", key(today, "lunch"), "items"]
    {:ok, _} = Kitchen.save(doc, put_in(doc.body, path ++ ["tofu-affumicato"], 90))
    [base | _] = alternatives(view, "B")
    render_click(view, "piece", %{"from" => "sedanini", "to" => base})
    assert has_element?(view, "[data-toast=error]", "altro dispositivo")
    assert [_, _, _, _] = after_all = names.()
    assert after_all == Enum.uniq(after_all)
    assert has_element?(view, "##{protein}[data-from='#{new}']")
  end

  test "the alternatives respect votes and shops", %{conn: conn} do
    ready()
    [first, second | _] = alternatives(open(conn, "lunch"), "P")
    doc = Kitchen.load(:home)
    {:ok, _} = Kitchen.save(doc, put_in(doc.body, ["ratings", first], 1))
    left = alternatives(open(conn, "lunch"), "P")
    refute first in left
    assert second in left

    doc = Kitchen.load(:home)

    {:ok, _} =
      Kitchen.save(doc, Map.put(doc.body, "stores", %{"preferred" => ["Lidl"], "strict" => true}))

    foods = Dispensa.Discovery.current().foods

    for id <- alternatives(open(conn, "lunch"), "P") do
      refute Dispensa.Stores.outside?(foods[id], ["Lidl"])
    end
  end

  test "a change made elsewhere is never overwritten", %{conn: conn, today: today} do
    ready()
    view = open(conn, "lunch")
    [new | _] = alternatives(view, "P")
    doc = Kitchen.load(:home)
    {:ok, other} = Kitchen.save(doc, put_in(doc.body, ["stock", "riso"], 100))
    render_click(view, "piece", %{"from" => "tofu-affumicato", "to" => new})
    assert render(view) =~ "altro dispositivo"
    assert Kitchen.load(:home) == other
    # The page has caught up: the same gesture works now.
    render_click(view, "piece", %{"from" => "tofu-affumicato", "to" => new})
    assert meal(today, "lunch")["items"][new]
    assert body()["stock"]["riso"] == 100
  end

  test "the time belongs to this meal, to every such weekday or to every day", %{
    conn: conn,
    today: today
  } do
    ready()
    week = Kitchen.week_id(today)
    day = Date.day_of_week(today) - 1

    for {scope, exceptions, same_day, others} <- [
          {"once", 1, false, false},
          {"weekday", 0, true, false},
          {"always", 0, true, true}
        ] do
      doc = Kitchen.load(:home)

      {:ok, _} =
        Kitchen.save(
          doc,
          doc.body |> Map.put("weekly_modes", %{}) |> put_in(["weeks", week, "modes"], %{})
        )

      view = open(conn, "dinner")
      view |> element("button[phx-value-name=time]") |> render_click()
      render_click(view, "time-scope", %{"scope" => scope})
      view |> element("#tempo button[phx-value-time=out]") |> render_click()

      assert map_size(Kitchen.exceptions(body(), week)) == exceptions
      assert Kitchen.meal_mode(body(), week, {day, "dinner"}) == "out"
      assert Kitchen.weekly_modes(body())[{day, "dinner"}] == "out" == same_day

      assert Kitchen.weekly_modes(body())[{rem(day + 1, 7), "dinner"}] == "out" == others
      refute meal(today, "dinner")
      assert render(view) =~ "Mangi fuori"
      # Eating out keeps the plan of the other days.
      assert meal(Date.add(today, 1), "lunch")
    end
  end

  test "a time changed while the menu is being composed wins", %{conn: conn, today: today} do
    week = Kitchen.week_id(today)
    dinner = key(today, "dinner")
    ready(&update_in(&1, ["weeks", week, "meals"], fn meals -> Map.delete(meals, dinner) end))
    view = open(conn, "dinner")
    render_click(view, "sheet", %{"name" => "time"})
    render_click(view, "time", %{"time" => "out"})
    render_async(view, 30_000)
    refute meal(today, "dinner")
    assert Kitchen.meal_mode(body(), week, {Date.day_of_week(today) - 1, "dinner"}) == "out"
  end

  test "a menu composed while another device saves is completed, without an error", %{
    conn: conn,
    today: today
  } do
    week = Kitchen.week_id(today)
    dinner = key(today, "dinner")
    ready(&update_in(&1, ["weeks", week, "meals"], fn meals -> Map.delete(meals, dinner) end))
    view = open(conn, "dinner")
    doc = Kitchen.load(:home)
    {:ok, _} = Kitchen.save(doc, put_in(doc.body, ["stock", "riso"], 500))

    for _ <- 1..2, do: render_async(view, 30_000)
    refute has_element?(view, "[data-toast=error]")
    assert meal(today, "dinner")["id"]
    assert body()["stock"]["riso"] == 500
    assert has_element?(view, ".band")
  end

  test "other dishes are proposed, searched and chosen", %{conn: conn, today: today} do
    ready()
    view = open(conn, "lunch")
    previous = meal(today, "lunch")["id"]
    view |> element("button[phx-value-name=ideas]") |> render_click()
    assert has_element?(view, "#idee", "Cerco")
    html = render_async(view, 20_000)
    ids = ids(html, "#idee .idea")
    assert length(ids) in 2..5
    refute previous in ids
    assert ids == Enum.uniq(ids)
    [choice | _] = ids
    view |> element("#idee [phx-value-id='#{choice}']") |> render_click()
    assert %{"id" => ^choice, "pin" => true} = meal(today, "lunch")
    assert body()["recipes"][choice] || Kitchen.catalog("recipes")[choice]
    refute has_element?(view, "#idee")

    view |> element("button[phx-value-name=ideas]") |> render_click()
    view |> form("#cerca-piatto", query: "inesistente") |> render_change()
    assert has_element?(view, "#idee", "Nessun piatto con questo nome")
    html = view |> form("#cerca-piatto", query: " CECI ") |> render_change()
    assert [_ | _] = found = ids(html, "#idee .idea")
    render_click(view, "choose", %{"id" => hd(found)})
    assert meal(today, "lunch")["id"] == hd(found)

    # A dish of another meal, or one that left the catalogue, cannot be forced in.
    saved = Kitchen.load(:home)
    render_click(view, "choose", %{"id" => "non-esiste"})
    assert Kitchen.load(:home) == saved
  end

  defp ids(html, selector, name \\ "phx-value-id") do
    html
    |> LazyHTML.from_document()
    |> LazyHTML.query(selector)
    |> LazyHTML.attribute(name)
  end

  test "quantities can be corrected and a product added or removed", %{conn: conn, today: today} do
    ready()
    view = open(conn, "lunch")
    view |> element("button[phx-value-name=amounts]") |> render_click()

    view
    |> form("#quantita-form", %{"qty" => %{"sedanini" => "71"}})
    |> render_change(%{"_target" => ["qty", "sedanini"]})

    render_click(view, "draft-step", %{"id" => "tofu-affumicato", "dir" => "down"})
    render_change(view, "draft", %{"_target" => ["query"], "query" => "lievito"})
    view |> element("#quantita [phx-value-id=lievito][phx-click=draft-add]") |> render_click()
    assert meal(today, "lunch")["items"] == Kitchens.plate("lunch")
    view |> form("#quantita-form") |> render_submit()

    items = meal(today, "lunch")["items"]
    assert items["sedanini"] == 71
    assert items["tofu-affumicato"] < 180
    assert items["lievito"] > 0

    # An empty dish is not a dish.
    view |> element("button[phx-value-name=amounts]") |> render_click()
    for {id, _} <- items, do: render_click(view, "draft-remove", %{"id" => id})
    render_submit(view, "draft-save", %{})
    assert render(view) =~ "Il piatto è vuoto"
    assert meal(today, "lunch")["items"] == items
  end

  test "quantities corrected here do not touch a meal logged elsewhere", %{
    conn: conn,
    today: today
  } do
    week = Kitchen.week_id(today)
    stock = Map.new(Kitchens.plate("lunch"), fn {id, _} -> {id, 1000} end)

    # On the lunch itself, and on the page that shows the next meal.
    for {path, slot} <- [{"/?pasto=pranzo", "lunch"}, {"/", "breakfast"}] do
      ready(&Map.put(&1, "stock", stock))
      {:ok, view, _} = live(conn, path)
      view |> element("button[phx-value-name=amounts]") |> render_click()
      [id | _] = Map.keys(Kitchen.items(meal(today, slot), Kitchen.catalog("recipes")) || %{})
      render_click(view, "draft-step", %{"id" => id, "dir" => "up"})

      doc = Kitchen.load(:home)
      recipes = Map.merge(Kitchen.catalog("recipes"), doc.body["recipes"])
      eaten = Kitchen.toggle_done(doc.body, week, key(today, slot), recipes)
      {:ok, other} = Kitchen.save(doc, eaten)

      render_submit(view, "draft-save", %{})
      assert has_element?(view, "[data-toast=error]", "altro dispositivo")
      refute has_element?(view, "#quantita")
      render_click(view, "draft-remove", %{"id" => id})
      render_submit(view, "draft-save", %{})
      assert Kitchen.load(:home) == other
    end
  end

  test "a dish proposed for a meal does not go to the next one", %{conn: conn, today: today} do
    ready()
    {:ok, view, _} = live(conn, "/")
    assert has_element?(view, "h1", "Colazione")
    view |> element("button[phx-value-name=ideas]") |> render_click()
    [choice | _] = ids(render_async(view, 20_000), "#idee .idea")

    doc = Kitchen.load(:home)
    recipes = Map.merge(Kitchen.catalog("recipes"), doc.body["recipes"])
    week = Kitchen.week_id(today)
    eaten = Kitchen.toggle_done(doc.body, week, key(today, "breakfast"), recipes)
    {:ok, other} = Kitchen.save(doc, eaten)

    for _ <- 1..2, do: render_click(view, "choose", %{"id" => choice})
    assert has_element?(view, "h1", "Pranzo")
    refute has_element?(view, "#idee")
    assert Kitchen.load(:home) == other
  end

  test "a vote of Mai removes the dish and keeps it away", %{conn: conn, today: today} do
    ready()
    view = open(conn, "lunch")
    %{"id" => id} = meal(today, "lunch")
    view |> element(".why button") |> render_click()
    assert has_element?(view, "#ricetta .steps li")
    view |> element("#ricetta button[phx-click=rate][phx-value-vote='1']") |> render_click()
    assert body()["recipe_ratings"][id] == 1
    render_async(view, 30_000)
    week = Kitchen.week_id(today)

    refute Enum.any?(Kitchen.meals(body(), week), fn {key, m} ->
             m["id"] == id and String.to_integer(String.first(key)) >= Date.day_of_week(today) - 1
           end)
  end

  test "cooking twice as much leaves tomorrow's lunch ready", %{conn: conn, today: today} do
    ready()
    tomorrow = Date.add(today, 1)
    view = open(conn, "dinner")
    view |> element("button[phx-click=double]") |> render_click()
    %{"id" => id} = meal(today, "dinner")
    assert %{"id" => ^id, "ready" => from} = meal(tomorrow, "lunch")
    assert from == "#{Kitchen.week_id(today)}/#{key(today, "dinner")}"
    assert has_element?(view, "button[phx-click=double][aria-pressed=true]")
    view |> element("button[phx-click=double]") |> render_click()
    refute meal(tomorrow, "lunch")["ready"]
  end

  test "the lunch replaced by cooking twice comes back with its dish", %{conn: conn, today: today} do
    tomorrow = Date.add(today, 1)
    foods = Dispensa.Discovery.current().foods
    items = %{"tofu-affumicato" => 125, "carote" => 200, "pane" => 70}

    # Nobody else in the calendar has this dish.
    ready(fn body ->
      recipes = Map.merge(Kitchen.catalog("recipes"), body["recipes"])
      Dispensa.Dishes.put(body, tomorrow, "lunch", items, foods, recipes, pin: false)
    end)

    %{"id" => id} = lunch = meal(tomorrow, "lunch")
    dish = body()["recipes"][id]
    assert dish["name"]

    view = open(conn, "dinner")
    view |> element("button[phx-click=double]") |> render_click()
    assert meal(tomorrow, "lunch")["was"]["id"] == id

    # Any later change of the menu tidies up the dishes nobody uses.
    doc = Kitchen.load(:home)
    {:ok, _} = Kitchen.save(doc, Kitchen.prune_dynamic_recipes(doc.body))
    view = open(conn, "dinner")
    view |> element("button[phx-click=double]") |> render_click()
    assert meal(tomorrow, "lunch") == lunch
    assert body()["recipes"][id] == dish
  end

  test "what was eaten outside the menu counts, and the rest of the day can make up for it", %{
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

    ready(&Extras.add(&1, today, [pizza]))
    {:ok, view, _} = live(conn, "/")
    assert has_element?(view, ".shift", "fuori menù")
    assert has_element?(view, ".rest .row", "Pizza")
    before = Kitchen.meals(body(), Kitchen.week_id(today))

    view |> element("button[phx-click=settle]") |> render_click()
    refute has_element?(view, ".shift")
    assert Kitchen.meals(body(), Kitchen.week_id(today)) == before

    {:ok, view, _} = live(conn, "/")
    view |> element("button[phx-click=adjust]") |> render_click()
    assert has_element?(view, "button[phx-click=adjust][disabled]")
    render_async(view, 20_000)
    refute has_element?(view, ".shift button[phx-click=adjust]")
    assert Extras.on(body(), today) != []

    # Only the meals still to eat today moved.
    for {key, meal} <- before, not String.starts_with?(key, "#{Date.day_of_week(today) - 1}-") do
      assert Kitchen.meals(body(), Kitchen.week_id(today))[key] == meal
    end

    [%{"id" => id}] = Extras.on(body(), today)
    view |> element("button[phx-click=extra-remove][phx-value-id='#{id}']") |> render_click()
    assert Extras.on(body(), today) == []
  end

  test "a kitchen without a plan starts from the consultation", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/consulenza"}}} = live(conn, "/")
    assert {:error, {:redirect, %{to: "/consulenza"}}} = live(recycle(conn), "/spesa")
  end

  test "the first visit composes the week beside the page and saves it once", %{
    conn: conn,
    today: today
  } do
    Kitchens.ready()
    {:ok, view, html} = live(conn, "/")
    assert html =~ "Sto preparando la settimana" or html =~ "Preparo"
    render_async(view, 40_000)
    week = Kitchen.week_id(today)
    first = Date.day_of_week(today) - 1
    meals = Kitchen.meals(body(), week)
    assert map_size(meals) == 4 * (7 - first)
    assert has_element?(view, ".band")
    version = Kitchen.load(:home).version
    {:ok, view, _} = live(conn, "/")
    render_async(view, 1000)
    assert Kitchen.load(:home).version == version
  end

  test "addresses are read with care", %{today: today} do
    assert TodayLive.parse("2020-01-01", today) == today
    assert TodayLive.parse("no", today) == today
    assert TodayLive.parse(Date.to_iso8601(Date.add(today, 3)), today) == Date.add(today, 3)
    assert TodayLive.path(today, nil, today) == "/"
    assert TodayLive.path(today, "dinner", today) == "/?pasto=cena"
  end
end
