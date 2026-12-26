defmodule DispensaWeb.MeLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Dispensa.{Kitchen, Kitchens}
  @endpoint DispensaWeb.Endpoint

  setup do: Kitchens.isolated_live()

  defp open(conn) do
    {:ok, view, _} = live(conn, "/tu")
    view
  end

  test "one row for each thing, with where it stands", %{scope: scope, conn: conn} do
    Kitchens.ready(scope, &put_in(&1, ["stores"], %{"preferred" => ["Lidl"], "strict" => false}))
    view = open(conn)

    assert has_element?(view, "h1", "Tu")

    for {href, title} <- [
          {"/andamento", "Peso e andamento"},
          {"/piano", "Il piano"},
          {"/consulenza", "Consulenza"},
          {"/gusti", "I tuoi gusti"},
          {"/impostazioni?apri=negozi", "I tuoi negozi"},
          {"/impostazioni?apri=cucina", "La tua cucina"},
          {"/impostazioni", "Impostazioni"}
        ],
        do: assert(has_element?(view, "a.row[href='#{href}'] b", title), title)

    assert has_element?(view, "a[href='/piano']", "g di proteine al giorno")
    assert has_element?(view, "a[href='/andamento']", "Segna il peso quando ti va")
    assert has_element?(view, "a[href='/impostazioni?apri=negozi']", "Lidl")
    # Invitations belong to who keeps Dispensa.
    refute has_element?(view, "a[href='/impostazioni']", "inviti")
  end

  test "the week’s summary is on top, once there is something to say", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    Kitchens.ready(scope, &Kitchens.with_menu/1)
    view = open(conn)
    assert has_element?(view, "p#riepilogo-card", "tre giorni segnati")
    refute has_element?(view, "a[href^='/riepilogo']")

    # A meal of this week: not enough for the summary, but the week can be opened.
    doc = Kitchen.load(scope)
    key = Kitchen.key({Date.day_of_week(today) - 1, "breakfast"})
    path = ["weeks", Kitchen.week_id(today), "meals", key, "done"]
    {:ok, doc} = Kitchen.save(doc, put_in(doc.body, path, true))
    assert has_element?(open(conn), "a.row[href='/riepilogo'] b", "La tua settimana")

    # A meal of last week: that week is summed up.
    monday = Date.add(Date.beginning_of_week(today), -7)
    body = Kitchens.with_menu(doc.body, monday)
    key = Kitchen.key({0, "breakfast"})
    body = put_in(body, ["weeks", Kitchen.week_id(monday), "meals", key, "done"], true)
    {:ok, _} = Kitchen.save(doc, body)

    view = open(conn)
    assert has_element?(view, "section#riepilogo-card h2", "La tua settimana")
    assert has_element?(view, "#riepilogo-card a[href='/riepilogo?settimana=#{monday}']")
    refute has_element?(view, "a.row[href='/riepilogo']")
  end

  test "the weight row says the trend", %{scope: scope, conn: conn, today: today} do
    Kitchens.ready(scope, fn body ->
      weights =
        Map.new(0..7, fn i ->
          {Date.to_iso8601(Date.add(today, -3 * i)), %{"weight" => 80.0}}
        end)

      Map.put(body, "progress", weights)
    end)

    assert has_element?(open(conn), "a[href='/andamento']", "80 kg, senza variazioni")
  end

  test "a correction waiting for an answer is said, until it gets one", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    # The person eats what the menus say and the weight does not move.
    Kitchens.ready(scope, fn body ->
      body = body |> Kitchens.with_menu(Date.add(today, -21)) |> Kitchens.with_menu(today)

      body =
        for i <- 1..27, date = Date.add(today, -i), slot <- Kitchen.slots(), reduce: body do
          body ->
            key = Kitchen.key({Date.day_of_week(date) - 1, slot})
            put_in(body, ["weeks", Kitchen.week_id(date), "meals", key, "done"], true)
        end

      weights =
        Map.new(0..13, fn i ->
          {Date.to_iso8601(Date.add(today, -2 * i)), %{"weight" => 79.6}}
        end)

      Map.put(body, "progress", weights)
    end)

    assert has_element?(open(conn), "a[href='/andamento']", "C’è una proposta sul piano")

    {:ok, trend, _} = live(conn, "/andamento")
    trend |> element("button[phx-click=proposal][phx-value-answer=no]") |> render_click()
    refute has_element?(open(conn), "a[href='/andamento']", "C’è una proposta")
  end
end
