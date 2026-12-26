defmodule DispensaWeb.NavigationTest do
  use ExUnit.Case, async: true
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Dispensa.Kitchens
  @endpoint DispensaWeb.Endpoint
  @tabs ~w(/ /spesa /registra /casa /andamento)

  setup do: Kitchens.isolated_live()

  test "every page has the same five tabs and says where it is", %{scope: scope, conn: conn} do
    Kitchens.ready(scope, &Kitchens.with_menu/1)

    for {path, active} <- [
          {"/", "/"},
          {"/settimana", "/"},
          {"/spesa", "/spesa"},
          {"/registra", "/registra"},
          {"/casa", "/casa"},
          {"/prodotti", "/casa"},
          {"/importa", "/casa"},
          {"/preparazioni", "/casa"},
          {"/andamento", "/andamento"},
          {"/piano", "/andamento"},
          {"/impostazioni", "/andamento"}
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
