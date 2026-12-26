defmodule DispensaWeb.InspireLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Kitchen, Kitchens}
  alias DispensaWeb.ProductParts
  @endpoint DispensaWeb.Endpoint

  setup do: Kitchens.isolated_live()

  defp body(scope), do: Kitchen.load(scope).body

  defp open(conn) do
    {:ok, view, _} = live(conn, "/ispira")
    view
  end

  defp cards(view) do
    view
    |> render()
    |> LazyHTML.from_document()
    |> LazyHTML.query(".card")
    |> LazyHTML.attribute("id")
    |> Enum.map(&String.replace_prefix(&1, "carta-", ""))
  end

  defp swipe(view, id, dir) do
    view |> element("#carte") |> render_hook("swipe", %{"id" => id, "dir" => dir})
    view
  end

  test "each direction is a vote, and the next card comes up", %{scope: scope, conn: conn} do
    Kitchens.ready(scope, &Kitchens.with_menu/1)
    view = open(conn)

    for {dir, vote} <- [{"right", 4}, {"left", 2}, {"up", 5}] do
      [id, next | _] = cards(view)
      swipe(view, id, dir)
      assert body(scope)["ratings"][id] == vote
      assert hd(cards(view)) == next
    end

    assert render(view) =~ "Prodotti votati: 3"
  end

  test "a late or unknown swipe votes nothing", %{scope: scope, conn: conn} do
    Kitchens.ready(scope)
    view = open(conn)
    [id, next | _] = cards(view)
    swipe(view, id, "right")
    before = body(scope)

    swipe(view, id, "left")
    swipe(view, "inesistente", "up")
    swipe(view, next, "down")
    assert body(scope) == before
    assert hd(cards(view)) == next
  end

  test "skip leaves no vote; undo brings the last card back", %{scope: scope, conn: conn} do
    Kitchens.ready(scope)
    view = open(conn)
    [id, next | _] = cards(view)

    swipe(view, id, "skip")
    refute is_map_key(body(scope)["ratings"], id)
    assert is_map_key(body(scope)["skipped"], id)
    assert hd(cards(view)) == next

    view |> element("button", "Annulla") |> render_click()
    assert body(scope)["skipped"] in [nil, %{}]
    assert hd(cards(view)) == id

    swipe(view, id, "left")
    view |> element("button", "Annulla") |> render_click()
    refute is_map_key(body(scope)["ratings"], id)
    assert hd(cards(view)) == id
    assert has_element?(view, "button[disabled]", "Annulla")
  end

  test "a disliked product stays in the meals already planned", %{scope: scope, conn: conn} do
    Kitchens.ready(scope, &Kitchens.with_menu/1)
    weeks = body(scope)["weeks"]
    view = open(conn)
    swipe(view, hd(cards(view)), "left")
    assert body(scope)["weeks"] == weeks
  end

  test "the sheet of the card opens and its vote moves on", %{scope: scope, conn: conn} do
    Kitchens.ready(scope)
    view = open(conn)
    [id, next | _] = cards(view)
    view |> element("#carta-#{id} button", "Vedi la scheda") |> render_click()
    assert has_element?(view, ".sheet")

    view
    |> element(".sheet [phx-click=rate][phx-value-vote='1']")
    |> render_click()

    assert body(scope)["ratings"][id] == 1
    assert hd(cards(view)) == next
  end

  test "undo brings back a card voted from its sheet, not the one before", %{
    scope: scope,
    conn: conn
  } do
    Kitchens.ready(scope)
    view = open(conn)
    [first, second | _] = cards(view)
    swipe(view, first, "right")

    view |> element("#carta-#{second} button", "Vedi la scheda") |> render_click()
    view |> element(".sheet [phx-click=rate][phx-value-vote='5']") |> render_click()
    assert body(scope)["ratings"] == %{first => 4, second => 5}

    view |> element("button[phx-click=back]") |> render_click()
    assert body(scope)["ratings"] == %{first => 4}
    assert hd(cards(view)) == second
  end

  test "the card says when the values are estimated", %{scope: scope, conn: conn} do
    # Only this product is left to vote.
    id = "tofu-affumicato"
    catalog = Kitchen.catalog("catalog")
    assert catalog[id]["estimated"]

    Kitchens.ready(scope, fn body ->
      ratings = for {other, _} <- catalog, other != id, into: %{}, do: {other, 3}
      %{body | "ratings" => ratings, "stock" => %{id => 100}}
    end)

    view = open(conn)
    assert cards(view) == [id]
    assert has_element?(view, ".card", "Valori stimati o da verificare")
  end

  test "the card links to the pages with the photos", %{scope: scope, conn: conn} do
    Kitchens.ready(scope)
    view = open(conn)
    foods = Kitchen.catalog("catalog")

    for id <- cards(view), {_, url} <- foods[id] |> ProductParts.pages() |> Enum.take(2) do
      assert has_element?(view, "#carta-#{id} a[href='#{url}'][target=_blank]")
    end

    off = "https://it.openfoodfacts.org/product/123"
    shop = "https://www.tigros.it/product/prova"
    food = %{"store" => "Tigros", "source" => shop, "barcode" => "123"}
    assert ProductParts.pages(food) == [{"Tigros", shop}, {"Open Food Facts", off}]
    assert ProductParts.pages(%{food | "source" => off}) == [{"Open Food Facts", off}]
    assert ProductParts.pages(%{"store" => "Base", "source" => "Tabelle CREA"}) == []
  end

  test "with nothing left it says so", %{scope: scope, conn: conn} do
    Kitchens.ready(scope, fn body ->
      ratings = Map.new(Kitchen.catalog("catalog"), fn {id, _} -> {id, 3} end)
      %{body | "ratings" => ratings}
    end)

    view = open(conn)
    assert cards(view) == []
    assert render(view) =~ "Hai visto tutto"
  end

  test "the products page links here", %{scope: scope, conn: conn} do
    Kitchens.ready(scope)
    {:ok, view, _} = live(conn, "/prodotti")
    assert has_element?(view, "a[href='/ispira']", "Ti ispira?")
  end
end
