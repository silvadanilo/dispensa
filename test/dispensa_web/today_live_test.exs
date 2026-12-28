defmodule DispensaWeb.TodayLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Bands, Dishes, Extras, Ideas, Kitchen, Kitchens, Offers}
  alias DispensaWeb.{Display, TodayLive}
  alias DispensaWeb.ProductsLiveFixtures
  @endpoint DispensaWeb.Endpoint

  setup context do
    browser = Kitchens.isolated_live()
    if context[:curated_catalog], do: Kitchens.curated_catalog()
    browser
  end

  defp body(scope), do: Kitchen.load(scope).body
  defp meal(scope, date, slot), do: Kitchens.meal(body(scope), date, slot)

  defp ready(scope, change \\ & &1),
    do: Kitchens.ready(scope, &(&1 |> Kitchens.with_menu() |> change.()))

  defp altro(view), do: view |> element(".tools button", "Altro") |> render_click()

  defp amounts(view) do
    altro(view)
    view |> element("#altro button[phx-value-name=amounts]") |> render_click()
  end

  defp double(view) do
    altro(view)
    view |> element("#altro button[phx-click=double]") |> render_click()
  end

  defp open(conn, slot) do
    names = %{"breakfast" => "colazione", "lunch" => "pranzo", "dinner" => "cena"}
    {:ok, view, _} = live(conn, "/?pasto=#{names[slot]}")
    view
  end

  @tag :curated_catalog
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
    # A favourite already in stock ranks among the visible choices. Liking
    # the food does not prove it has been tried in this particular dish.
    herbs = "off-8022822201863"

    ready(scope, fn body ->
      recipes = Kitchen.catalog("recipes")
      key = Kitchen.key({Date.day_of_week(today) - 1, "lunch"})

      body
      |> put_in(["weekly_modes", key], "free")
      |> put_in(["stock", herbs], 250)
      |> put_in(["ratings", herbs], 5)
      |> Kitchen.put_meal(today, "lunch", %{"id" => "tofu-forno"}, recipes)
    end)

    view = open(conn, "lunch")
    assert has_element?(view, ".band[data-band=P] .track[data-from=tofu-affumicato]")

    assert has_element?(
             view,
             ".band[data-band=P] .stop[data-id=#{herbs}] em",
             "abbinamento da verificare"
           )

    refute has_element?(
             view,
             ".band[data-band=P] .stop[data-id=tofu-affumicato] em",
             "abbinamento"
           )
  end

  @tag :curated_catalog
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

  @tag :curated_catalog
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

  @tag :curated_catalog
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

  @tag :curated_catalog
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

  @tag :curated_catalog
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

  @tag :curated_catalog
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

  @tag :curated_catalog
  test "a return reuses this day's initial lists only until the kitchen changes", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    view = open(conn, "lunch")
    lunch = alternatives(view, "P")
    assert lunch != []
    cached = fn -> elem(:sys.get_state(view.pid).socket.private.meal_tracks, 1) end
    render_patch(view, "/?pasto=cena")
    assert Map.has_key?(cached.(), "lunch")
    assert Map.has_key?(cached.(), "dinner")
    render_patch(view, "/?pasto=pranzo")
    assert alternatives(view, "P") == lunch
    render_click(view, "home-only", %{})
    refute Map.has_key?(cached.(), "dinner")
    assert alternatives(view, "P") == []
    render_patch(view, "/?pasto=cena")
    render_patch(view, "/?pasto=pranzo")
    assert alternatives(view, "P") == []
  end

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

  @tag :curated_catalog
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
      # Once out, the time stays on the page; a planned meal keeps it in «Altro».
      if has_element?(view, ".tools") do
        altro(view)
        view |> element("#altro button[phx-value-name=time]") |> render_click()
      else
        view |> element(".block button[phx-value-name=time]") |> render_click()
      end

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

  @tag :curated_catalog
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

  @tag :curated_catalog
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

  @tag :curated_catalog
  test "a second condiment joins the first from its button", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")

    plate = %{"tofu-affumicato" => 180, "broccoli" => 200, "riso" => 80, "tamari" => 10}
    ready(scope, &Dishes.put(&1, today, "lunch", plate, foods, recipes))
    view = open(conn, "lunch")
    items = fn -> meal(scope, today, "lunch")["items"] end
    one = items.()

    view
    |> element("button[phx-click=add-band][phx-value-band=S]", "Un altro condimento")
    |> render_click()

    assert has_element?(view, "[data-toast]", "Aggiunto: ")
    assert [_] = Map.keys(items.()) -- Map.keys(one)
    refute has_element?(view, "button[phx-value-band=S]")
  end

  @tag :curated_catalog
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

  @tag :curated_catalog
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

  defp ids(html, selector, name \\ "phx-value-id") do
    html
    |> LazyHTML.from_document()
    |> LazyHTML.query(selector)
    |> LazyHTML.attribute(name)
  end

  @tag :curated_catalog
  test "quantities can be corrected and a product added or removed", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    view = open(conn, "lunch")
    amounts(view)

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
    amounts(view)
    for {id, _} <- items, do: render_click(view, "draft-remove", %{"id" => id})
    render_submit(view, "draft-save", %{})
    assert render(view) =~ "Il piatto è vuoto"
    assert meal(scope, today, "lunch")["items"] == items
  end

  test "meal search finds the displayed name and lets you revisit a portion without adding it twice",
       %{scope: scope, conn: conn, today: today} do
    ready(scope)
    view = open(conn, "lunch")
    amounts(view)
    before = body(scope)
    search = fn q -> view |> form("#quantita-form", query: q) |> render_change() end
    buttons = "#quantita [phx-click=draft-add]"
    add = buttons <> "[phx-value-id=alpro-cacao]"
    more = "#quantita [phx-click=more-products]"

    search.("alpro")
    refute has_element?(view, add)
    first = ProductsLiveFixtures.expand_products(view, buttons, more)
    assert length(first) == 8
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
    assert ids(render(view), buttons) == first
    search.("alpro cacao")
    view |> element(add) |> render_click()
    assert has_element?(view, "#q-alpro-cacao")

    view
    |> form("#quantita-form", qty: %{"alpro-cacao" => "237"})
    |> render_change(%{"_target" => ["qty", "alpro-cacao"]})

    search.("alpro")
    assert has_element?(view, "#quantita .in-meal", "Già nel pasto")
    assert has_element?(view, "#quantita .in-meal", "237 ml")
    ProductsLiveFixtures.expand_products(view, buttons, more)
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

  @tag :curated_catalog
  test "clearing a failed search resets results and removing a portion makes it available again",
       %{scope: scope, conn: conn} do
    ready(scope, &put_in(&1, ["stock", "alpro-cacao"], 1000))
    view = open(conn, "lunch")
    amounts(view)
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

  @tag :curated_catalog
  test "a full draft keeps its portions editable and explains how to add another product", %{
    scope: scope,
    conn: conn
  } do
    ready(scope, fn body ->
      personal = Map.new(1..17, fn i -> {"sample-#{i}", Kitchens.food("sample-#{i}")} end)
      Map.put(body, "foods", personal)
    end)

    view = open(conn, "lunch")
    amounts(view)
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
    amounts(view)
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
    amounts(view)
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
    amounts(view)
    render_click(view, "draft-add", %{"id" => "off-4335619023314"})
    assert has_element?(view, "#q-off-4335619023314 input[value='75']")
    view |> form("#quantita-form") |> render_submit()
    view |> element(".why button") |> render_click()
    assert has_element?(view, "#ricetta p.note", "10 minuti in padella")
  end

  @tag :curated_catalog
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
      amounts(view)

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

  @tag :curated_catalog
  test "a dish proposed for a meal does not go to the next one", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    owner = self()

    recipe = %{
      "id" => "prova-colazione",
      "name" => "Colazione di prova",
      "items" => %{"banana" => 100},
      "slots" => ["breakfast"],
      "mode" => "instant",
      "total" => 5
    }

    empty = %{saved: [], home: [], longer: [], book: [], shop: []}

    Mimic.stub(Offers, :find, fn
      _, ^today, "breakfast", _, _, ^today, _ ->
        send(owner, :breakfast_offers)
        %{empty | shop: [%{meal: %{"id" => recipe["id"]}, recipe: recipe}]}

      _, _, _, _, _, _, _ ->
        empty
    end)

    {:ok, view, _} = live(conn, "/")
    Mimic.allow(Offers, self(), view.pid)
    assert has_element?(view, "h1", "Colazione")
    view |> element(".tools button[phx-value-name=ideas]") |> render_click()
    [choice] = ids(render_async(view, 20_000), "#idee .idea")
    assert_receive :breakfast_offers, 5_000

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

  @tag :curated_catalog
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

  @tag :curated_catalog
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

  @tag :curated_catalog
  test "cooking twice as much leaves tomorrow's lunch ready", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    tomorrow = Date.add(today, 1)
    view = open(conn, "dinner")
    double(view)
    %{"id" => id} = meal(scope, today, "dinner")
    assert %{"id" => ^id, "ready" => from} = meal(scope, tomorrow, "lunch")
    assert from == "#{Kitchen.week_id(today)}/#{key(today, "dinner")}"
    altro(view)
    assert has_element?(view, "#altro button[phx-click=double][aria-pressed=true]")
    render_click(view, "close", %{})
    double(view)
    refute meal(scope, tomorrow, "lunch")["ready"]
  end

  @tag :curated_catalog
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
    double(view)
    assert meal(scope, tomorrow, "lunch")["was"]["id"] == id

    # Any later change of the menu tidies up the dishes nobody uses.
    doc = Kitchen.load(scope)
    {:ok, _} = Kitchen.save(doc, Kitchen.prune_dynamic_recipes(doc.body))
    view = open(conn, "dinner")
    double(view)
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

  @tag :curated_catalog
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

  @tag :curated_catalog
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

  @tag :curated_catalog
  test "the meal has three buttons, the rest is in «Altro»", %{scope: scope, conn: conn} do
    ready(scope)
    view = open(conn, "dinner")

    for text <- ["Cambia piatto", "Come si fa", "Altro"],
        do: assert(has_element?(view, ".tools button", text))

    # They stay on screen together with «Mangiato».
    assert has_element?(view, ".act .tools")
    assert has_element?(view, ".act button[phx-click=done]", "Mangiato")

    for event <- ~w(double after-dinner trial-doses),
        do: refute(has_element?(view, "main button[phx-click=#{event}]"))

    for name <- ~w(time amounts dislike),
        do: refute(has_element?(view, "main button[phx-value-name=#{name}]"))

    refute has_element?(view, "main [role=switch]")
    refute has_element?(view, ".home-only")

    altro(view)
    assert has_element?(view, "#altro .row", "Tempo per questo pasto")
    assert has_element?(view, "#altro .row", "Ho ")
    assert has_element?(view, "#altro .row", "Quantità")
    assert has_element?(view, "#altro .row[aria-pressed=false]", "Cucino doppio")
    refute has_element?(view, "#altro .row", "dopo cena")
    refute has_element?(view, "#altro .row", "Come l’altra volta")
    render_click(view, "close", %{})
    refute has_element?(view, "#altro")

    # Cooking for two closes the sheet, which then says that it is on.
    double(view)
    refute has_element?(view, "#altro")
    altro(view)
    assert has_element?(view, "#altro .row[aria-pressed=true]", "domani a pranzo")

    view = open(conn, "breakfast")
    altro(view)
    refute has_element?(view, "#altro .row", "Cucino doppio")
  end

  @tag :curated_catalog
  test "the dishes to choose hold the switch, what is made up and «Non mi va così»", %{
    scope: scope,
    conn: conn
  } do
    Dispensa.TestOptions.put(Dispensa.AiClient, api_key: "test")
    ready(scope)
    view = open(conn, "lunch")
    view |> element(".tools button", "Cambia piatto") |> render_click()
    assert has_element?(view, "#idee .now", "Adesso:")
    assert has_element?(view, "#idee a[href='/inventa?pasto=pranzo']")

    # What counts at home only is still said on the page, in one line.
    view |> element("#idee [role=switch]") |> render_click()
    assert has_element?(view, ".home-only", "Uso solo quello che hai in casa.")

    view |> element("#idee button", "Non mi va così") |> render_click()
    refute has_element?(view, "#idee")
    assert has_element?(view, "#non-va form.dislike")
  end

  @tag :curated_catalog
  test "a meal that is not eaten here keeps its time in sight", %{scope: scope, conn: conn} do
    ready(scope)
    view = open(conn, "dinner")
    altro(view)
    view |> element("#altro button[phx-value-name=time]") |> render_click()
    view |> element("#tempo button[phx-value-time=out]") |> render_click()
    refute has_element?(view, ".tools")
    refute has_element?(view, ".act")
    assert has_element?(view, ".block button[phx-value-name=time]", "Mangio fuori")
    assert has_element?(view, "a", "Ho mangiato altro")
    view |> element(".block button[phx-value-name=time]") |> render_click()
    assert has_element?(view, "#tempo")
  end

  test "addresses are read with care", %{today: today} do
    assert TodayLive.parse("2020-01-01", today) == today
    assert TodayLive.parse("no", today) == today
    assert TodayLive.parse(Date.to_iso8601(Date.add(today, 3)), today) == Date.add(today, 3)
    assert TodayLive.path(today, nil, today) == "/"
    assert TodayLive.path(today, "dinner", today) == "/?pasto=cena"
  end

  @tag :curated_catalog
  test "the static page serves the meal and the connected page adds alternatives", %{
    scope: scope,
    conn: conn
  } do
    ready(scope)
    response = get(conn, "/?pasto=pranzo")
    html = html_response(response, 200) |> LazyHTML.from_document()

    assert ["tofu-affumicato"] ==
             html |> LazyHTML.query(".band[data-band=P] .stop") |> LazyHTML.attribute("data-id")

    {:ok, view, _} = live(response)
    assert has_element?(view, ".band[data-band=P] .stop:not([data-id=tofu-affumicato])")
  end
end
