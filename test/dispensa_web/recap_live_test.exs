defmodule DispensaWeb.RecapLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Kitchen, Kitchens}
  alias DispensaWeb.RecapParts
  @endpoint DispensaWeb.Endpoint

  setup do: Kitchens.isolated_live()

  defp monday(today), do: Date.beginning_of_week(today)

  defp ready(scope, change \\ & &1),
    do: Kitchens.ready(scope, &(&1 |> Kitchens.with_menu() |> change.()))

  defp log(body, date, slots \\ Kitchen.slots()) do
    for slot <- slots, reduce: body do
      body ->
        key = Kitchen.key({Date.day_of_week(date) - 1, slot})
        put_in(body, ["weeks", Kitchen.week_id(date), "meals", key, "done"], true)
    end
  end

  defp last_week(body, today) do
    first = Date.add(monday(today), -7)
    body = Enum.reduce(0..4, body, &log(&2, Date.add(first, &1)))
    log(body, Date.add(first, 5), ["lunch"])
  end

  defp open(conn, path) do
    {:ok, view, html} = live(conn, path)
    {view, html}
  end

  test "a week with its days, numbers and meals to complete", c do
    ready(c.scope, &last_week(&1, c.today))
    first = Date.add(monday(c.today), -7)
    {view, html} = open(c.conn, "/riepilogo?settimana=#{Date.add(first, 3)}")

    assert html =~ "La tua settimana"
    assert html =~ "5 giorni segnati per intero"
    assert html =~ ~r/\d giorn[oi] su 5 vicin[oi] al piano/
    assert has_element?(view, "a.back[href='/tu']", "Tu")
    assert has_element?(view, "a.recap-day[href='/?giorno=#{first}']")
    assert has_element?(view, "a.recap-day.partial[aria-label*='giorno incompleto']")
    assert has_element?(view, "a[href='/?giorno=#{Date.add(first, 5)}&pasto=cena']", "Cena")
    assert has_element?(view, ".stat span", "di proteine al giorno")

    view |> element("a[aria-label='Settimana successiva']") |> render_click()
    assert_patch(view, "/riepilogo?settimana=#{monday(c.today)}")
    assert render(view) =~ "La settimana è ancora in corso."
    refute has_element?(view, "a[aria-label='Settimana successiva']")
  end

  test "the averages are those of Andamento", c do
    body =
      ready(c.scope, fn body -> Enum.reduce(0..6, body, &log(&2, Date.add(c.today, -&1))) end)

    # Seen on the Sunday of a past week, Andamento's seven days are that week.
    foods = Dispensa.Discovery.current().foods
    recipes = Map.merge(Kitchen.catalog("recipes"), body.body["recipes"])

    {_, andamento} = open(c.conn, "/andamento")
    seven = Dispensa.Balance.intake(body.body, foods, recipes, c.today, 7)
    assert andamento =~ "#{DispensaWeb.Display.n(seven.protein)} g"

    # Every day logged has the same meals, so this week's average is the same.
    {view, _} = open(c.conn, "/riepilogo?settimana=#{monday(c.today)}")
    assert has_element?(view, ".stat b", "#{DispensaWeb.Display.n(seven.protein)} g")
    assert has_element?(view, ".stat b", "#{DispensaWeb.Display.n(seven.kcal)} kcal")
  end

  test "without a week in the address it shows the latest one", c do
    ready(c.scope, &last_week(&1, c.today))
    first = Date.add(monday(c.today), -7)

    for path <- ["/riepilogo", "/riepilogo?settimana=boh", "/riepilogo?settimana=1999-01-01"] do
      {view, _} = open(c.conn, path)
      assert has_element?(view, "a.recap-day[href='/?giorno=#{first}']"), path
    end

    {view, _} = open(c.conn, "/riepilogo?settimana=#{Date.add(c.today, 30)}")

    assert render(view) =~ "La settimana è ancora in corso."
  end

  test "a week with nothing says so", c do
    ready(c.scope)
    {view, html} = open(c.conn, "/riepilogo?settimana=#{Date.add(c.today, -70)}")
    assert html =~ "Qui non c’è ancora niente"
    refute has_element?(view, ".recap-chart")
  end

  test "the box for Tu", c do
    body = ready(c.scope, &last_week(&1, c.today)).body
    foods = Dispensa.Discovery.current().foods
    recipes = Map.merge(Kitchen.catalog("recipes"), body["recipes"])
    recap = Dispensa.Recap.latest(body, foods, recipes, c.today)

    html = render_component(&RecapParts.card/1, recap: recap)
    assert html =~ "Apri il riepilogo"
    assert html =~ "vicin"
    assert html =~ "g di proteine in media."
    assert html =~ RecapParts.path(recap.monday)

    assert render_component(&RecapParts.card/1, recap: nil) =~
             "quando avrai tre giorni segnati per intero"
  end
end
