defmodule DispensaWeb.WeekLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Kitchen, Kitchens}
  @endpoint DispensaWeb.Endpoint

  setup context do
    browser = Kitchens.isolated_live()
    if context[:curated_catalog], do: Kitchens.curated_catalog()
    Map.put(browser, :monday, Date.add(Date.beginning_of_week(browser.today), 7))
  end

  defp body(scope), do: Kitchen.load(scope).body
  defp meal(scope, date, slot), do: Kitchens.meal(body(scope), date, slot)

  defp ready(scope, change \\ & &1),
    do: Kitchens.ready(scope, &(&1 |> Kitchens.with_menu() |> change.()))

  defp open(conn, date, extra \\ "") do
    {:ok, view, _} = live(conn, "/settimana?giorno=#{date}#{extra}")
    view
  end

  defp click(view, event, date, slot),
    do: render_click(view, event, %{"date" => Date.to_iso8601(date), "slot" => slot})

  defp choose_time(view, time),
    do: view |> element("#tempo button[phx-value-time='#{time}']") |> render_click()

  @tag :curated_catalog
  test "every meal of the week has its dish, its time and what it adds to the shopping", %{
    scope: scope,
    conn: conn,
    today: today,
    monday: monday
  } do
    ready(scope)
    view = open(conn, monday)
    html = render(view)
    assert has_element?(view, "h1", "Prossima settimana")
    assert html |> LazyHTML.from_document() |> LazyHTML.query(".week-meal") |> Enum.count() == 28
    assert html |> LazyHTML.from_document() |> LazyHTML.query(".time-chip") |> Enum.count() == 28
    assert has_element?(view, ".week-packs", "confezioni da comprare")
    refute has_element?(view, "button[phx-click=done]")

    # Weeks follow each other, up to four from now.
    assert has_element?(view, "a[aria-label='Settimana successiva']")
    far = open(conn, Date.add(today, 28))
    refute has_element?(far, "a[aria-label='Settimana successiva']")
    assert open(conn, Date.add(today, 60)) |> has_element?("h1", "Questa settimana")
  end

  @tag :curated_catalog
  test "the packs of this week are the ones of the shopping until Sunday", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    # Loose fruit and vegetables are in the list too.
    ready(scope, fn body ->
      foods = Dispensa.Discovery.current().foods
      recipes = Map.merge(Kitchen.catalog("recipes"), body["recipes"])
      items = %{"tofu-affumicato" => 125, "carote" => 200, "pane" => 70}
      Dispensa.Dishes.put(body, today, "dinner", items, foods, recipes, pin: false)
    end)

    number = fn view, place ->
      view |> element(place) |> render() |> LazyHTML.from_fragment() |> LazyHTML.text()
    end

    view = open(conn, today)
    days = 8 - Date.day_of_week(today)
    assert has_element?(view, "a.week-packs[href='/spesa?giorni=#{days}']")
    {:ok, shop, _} = live(conn, "/spesa?giorni=#{days}")
    render_async(shop, 30_000)
    assert number.(view, ".week-packs .big") == number.(shop, ".shop-total .big")
  end

  @tag :curated_catalog
  test "a time changes one day, a column every day, and dishes quick enough stay", %{
    scope: scope,
    conn: conn,
    monday: monday
  } do
    ready(scope)
    view = open(conn, monday)
    tuesday = Date.add(monday, 1)
    before = Kitchen.meals(body(scope), Date.to_iso8601(monday))
    click(view, "timing", tuesday, "lunch")
    assert has_element?(view, "#tempo, [role=dialog]", "Pranzo di martedì")
    choose_time(view, "out")
    refute meal(scope, tuesday, "lunch")
    assert Kitchen.meals(body(scope), Date.to_iso8601(monday)) == Map.delete(before, "1-lunch")

    view |> element("button[phx-click=undo]") |> render_click()
    assert Kitchen.meals(body(scope), Date.to_iso8601(monday)) == before

    view = open(conn, monday, "&vista=tempi")
    assert has_element?(view, ".times-grid button[data-time='15']")
    render_click(view, "timing-column", %{"slot" => "dinner"})
    choose_time(view, "free")
    assert Enum.all?(0..6, &(Kitchen.weekly_modes(body(scope))[{&1, "dinner"}] == "free"))
    # More time is not a reason to change dishes that were fine.
    assert Kitchen.meals(body(scope), Date.to_iso8601(monday)) == before

    click(view, "timing", tuesday, "dinner")
    render_click(view, "time-scope", %{"scope" => "once"})
    choose_time(view, "skip")
    assert has_element?(view, "button.only-here", "Salto")
    assert Kitchen.exceptions(body(scope), Date.to_iso8601(monday)) == %{{1, "dinner"} => "skip"}
    # A value nobody offers is ignored.
    saved = Kitchen.load(scope)
    click(view, "timing", tuesday, "lunch")
    render_click(view, "time", %{"time" => "mai"})
    assert Kitchen.load(scope) == saved
  end

  @tag :curated_catalog
  test "two meals change places, what is already eaten does not move", %{
    scope: scope,
    conn: conn,
    monday: monday
  } do
    ready(scope)
    foods = Dispensa.Discovery.current().foods
    doc = Kitchen.load(scope)
    other = %{"tg-primia-misto-funghi-trifolati" => 300, "tofu-affumicato" => 180, "riso" => 60}
    thursday = Date.add(monday, 3)
    known = Map.merge(Kitchen.catalog("recipes"), doc.body["recipes"])
    put = Dispensa.Dishes.put(doc.body, thursday, "lunch", other, foods, known, pin: false)
    {:ok, _} = Kitchen.save(doc, put)

    view = open(conn, monday)
    first = meal(scope, monday, "lunch")
    view |> element("button[phx-click=move]") |> render_click()
    assert has_element?(view, ".moving", "Tocca il pasto da spostare")
    click(view, "pick", monday, "lunch")
    assert has_element?(view, ".moving", "con cui scambiarlo")
    click(view, "pick", thursday, "lunch")
    refute has_element?(view, ".moving")
    assert meal(scope, monday, "lunch")["items"] == other
    assert meal(scope, thursday, "lunch")["id"] == first["id"]
    view |> element("button[phx-click=undo]") |> render_click()
    assert meal(scope, monday, "lunch") == first
  end

  @tag :curated_catalog
  test "days before the first plan are not days without food", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    Kitchens.ready(scope)
    view = open(conn, Date.add(today, -7))

    folded =
      view |> render() |> LazyHTML.from_document() |> LazyHTML.query(".folded .day-head small")

    assert Enum.count(folded) == 7
    for day <- folded, do: assert(LazyHTML.text(day) =~ "Nessun pasto")
  end

  @tag :curated_catalog
  test "the meals of the days gone by are logged from here and never move", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope)
    monday = Date.add(Date.beginning_of_week(today), -7)
    view = open(conn, monday)
    assert has_element?(view, "h1", "Settimana scorsa")
    assert has_element?(view, ".day.folded", "4 pasti da segnare")
    view |> element(".day-head[phx-value-date='#{monday}']") |> render_click()
    refute has_element?(view, ".day.folded .day-head[phx-value-date='#{monday}']")
    click(view, "done", monday, "lunch")
    assert meal(scope, monday, "lunch")["done"]
    assert render(view) =~ "3 pasti da segnare"

    # Neither the time nor the dish of a past meal can change.
    saved = Kitchen.load(scope)
    click(view, "timing", monday, "dinner")
    refute has_element?(view, "[role=dialog]")
    click(view, "move", monday, "dinner")
    click(view, "pick", monday, "dinner")
    assert render(view) =~ "non si può spostare"
    assert Kitchen.load(scope) == saved
    refute has_element?(view, "button", "Rifai la settimana")
  end

  test "a week done again keeps what is pinned and gives new dishes to the rest", %{
    scope: scope,
    conn: conn,
    monday: monday
  } do
    week = Date.to_iso8601(monday)
    ready(scope, &put_in(&1, ["weeks", week, "meals", "0-lunch", "pin"], true))
    before = Kitchen.meals(body(scope), week)
    view = open(conn, monday)
    view |> element("button", "Rifai la settimana") |> render_click()
    assert has_element?(view, "#rifai", "quelli fissati")
    view |> element("#rifai button[phx-click=restart]") |> render_click()
    html = render_async(view, 30_000)
    refute html =~ "In arrivo"
    meals = Kitchen.meals(body(scope), week)
    assert meals["0-lunch"] == before["0-lunch"]
    assert map_size(meals) == 28
    assert length(Enum.uniq(for {_, m} <- meals, do: m["id"])) > 10

    # One gesture takes back the new menu too, not only the empty week.
    view |> element("button[phx-click=undo]") |> render_click()
    assert Kitchen.meals(body(scope), week) == before
  end

  test "after a new plan the page explains itself and composes the week", %{
    scope: scope,
    conn: conn
  } do
    Kitchens.ready(scope)
    {:ok, view, _} = live(conn, "/settimana?piano=nuovo")
    assert has_element?(view, ".fresh", "Compongo la tua settimana")
    render_async(view, 40_000)
    assert has_element?(view, ".fresh", "La tua settimana è pronta")
    assert has_element?(view, "a", "Vai alla spesa")
  end
end
