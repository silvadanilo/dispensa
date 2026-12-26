defmodule DispensaWeb.NavigationTest do
  use ExUnit.Case, async: true
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Dispensa.Kitchens
  @endpoint DispensaWeb.Endpoint
  @tabs ~w(/ /ricette /registra /spesa /tu)
  @today [{"/", "Giorno"}, {"/settimana", "Settimana"}]
  @shopping [{"/spesa", "Lista"}, {"/casa", "In casa"}, {"/prodotti", "Prodotti"}]

  setup do: Kitchens.isolated_live()

  test "every page has the same five tabs and says where it is", %{scope: scope, conn: conn} do
    Kitchens.ready(scope, &Kitchens.with_menu/1)

    for {path, active} <- [
          {"/", "/"},
          {"/settimana", "/"},
          {"/ricette", "/ricette"},
          {"/registra", "/registra"},
          {"/spesa", "/spesa"},
          {"/compro", "/spesa"},
          {"/casa", "/spesa"},
          {"/prodotti", "/spesa"},
          {"/ispira", "/spesa"},
          {"/importa", "/spesa"},
          {"/preparazioni", "/spesa"},
          {"/tu", "/tu"},
          {"/andamento", "/tu"},
          {"/piano", "/tu"},
          {"/gusti", "/tu"},
          {"/impostazioni", "/tu"},
          {"/impostazioni?apri=negozi", "/tu"},
          {"/impostazioni?apri=cucina", "/tu"}
        ] do
      {:ok, view, _} = live(conn, path)

      for href <- @tabs do
        assert has_element?(view, ~s(nav.tabs a[href="#{href}"])),
               "#{path} has no link to #{href}"

        assert has_element?(view, ~s(nav.tabs a[aria-current=page][href="#{href}"])) ==
                 (href == active),
               "#{path} marks the wrong tab"
      end

      assert has_element?(view, "h1"), path
      refute has_element?(view, "nav.tabs a[data-confirm]")
    end
  end

  test "the pages of a section are chosen at the top", %{scope: scope, conn: conn} do
    Kitchens.ready(scope, &Kitchens.with_menu/1)

    for {group, label, pages} <- [
          {:oggi, "Pagine di Oggi", @today},
          {:spesa, "Pagine di Spesa", @shopping}
        ],
        {path, name} <- pages do
      {:ok, view, _} = live(conn, path)

      for {href, other} <- pages do
        link = ~s(.places nav[aria-label="#{label}"] a[href^="#{href}"])
        assert has_element?(view, link, other), "#{path} has no link to #{other}"

        assert has_element?(view, link <> "[aria-current=page]", other) == (other == name),
               "#{path} marks the wrong page"
      end

      assert has_element?(view, ".places a[href='/compro']", "Lo compro?") == (group == :spesa)
    end
  end

  test "the day being looked at goes along to the week", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    Kitchens.ready(scope, &Kitchens.with_menu/1)
    day = Date.add(today, 1)
    {:ok, view, _} = live(conn, "/?giorno=#{day}")
    assert has_element?(view, ".places a[href='/settimana?giorno=#{day}']", "Settimana")
  end

  test "the week leads to its summary, unless it has not begun", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    Kitchens.ready(scope, &Kitchens.with_menu/1)
    monday = Date.beginning_of_week(today)

    {:ok, view, _} = live(conn, "/settimana")
    assert has_element?(view, "a[href='/riepilogo?settimana=#{monday}']", "Riepilogo")

    {:ok, view, _} = live(conn, "/settimana?giorno=#{Date.add(monday, 7)}")
    refute has_element?(view, "a", "Riepilogo")
  end

  test "every page is reached by following links from «Oggi»", %{scope: scope, conn: conn} do
    Kitchens.ready(scope, &Kitchens.with_menu/1)
    Dispensa.FakeAi.simulate(Dispensa.FakeAi.answer(%{}))

    pages = ~w(/ /settimana /ricette /registra /spesa /compro /casa /prodotti /ispira /importa
               /preparazioni /tu /andamento /piano /consulenza /gusti /impostazioni /inventa)

    reached = crawl(conn, ["/"], MapSet.new(["/"]))
    assert pages -- Enum.map(reached, &URI.parse(&1).path) == []

    for view <- ~w(negozi cucina),
        do: assert("/impostazioni?apri=#{view}" in reached)
  end

  # One visit for each page, two for those that differ by what they open.
  defp crawl(_conn, [], seen), do: seen

  defp crawl(conn, [address | rest], seen) do
    {:ok, _, html} = live(conn, address)

    found =
      html
      |> LazyHTML.from_document()
      |> LazyHTML.query("a[data-phx-link]")
      |> LazyHTML.attribute("href")
      # «La tua settimana» is a page of its own, with its own tests.
      |> Enum.reject(&(URI.parse(&1).path == "/riepilogo"))
      |> Enum.uniq_by(&key/1)
      |> Enum.reject(fn href -> Enum.any?(seen, &(key(&1) == key(href))) end)

    crawl(conn, rest ++ found, Enum.reduce(found, seen, &MapSet.put(&2, &1)))
  end

  defp key(address) do
    uri = URI.parse(address)
    {uri.path, URI.decode_query(uri.query || "")["apri"]}
  end

  test "the first consultation has no tabs: there is nothing behind them yet", %{conn: conn} do
    {:ok, view, _} = live(conn, "/consulenza")
    refute has_element?(view, "nav.tabs")
  end

  test "leaving asks for confirmation only while a draft is open", %{scope: scope, conn: conn} do
    Kitchens.ready(scope)
    {:ok, view, _} = live(conn, "/importa")
    view |> form("#transcription", %{"text" => "Riso 2,00"}) |> render_change()
    assert has_element?(view, "nav.tabs a[data-confirm]")

    view |> form("#transcription", %{"text" => ""}) |> render_change()
    refute has_element?(view, "nav.tabs a[data-confirm]")
  end
end
