defmodule DispensaWeb.InspireLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Kitchen, Kitchens, Repo}
  alias DispensaWeb.ProductParts
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    %{conn: Kitchens.sign_in()}
  end

  defp body, do: Kitchen.load(:home).body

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

  test "each direction is a vote, and the next card comes up", %{conn: conn} do
    Kitchens.ready(:home, &Kitchens.with_menu/1)
    view = open(conn)

    for {dir, vote} <- [{"right", 4}, {"left", 2}, {"up", 5}] do
      [id, next | _] = cards(view)
      swipe(view, id, dir)
      assert body()["ratings"][id] == vote
      assert hd(cards(view)) == next
    end

    assert render(view) =~ "Prodotti votati: 3"
  end

  test "a late or unknown swipe votes nothing", %{conn: conn} do
    Kitchens.ready()
    view = open(conn)
    [id, next | _] = cards(view)
    swipe(view, id, "right")
    before = body()

    swipe(view, id, "left")
    swipe(view, "inesistente", "up")
    swipe(view, next, "down")
    assert body() == before
    assert hd(cards(view)) == next
  end

  test "skip leaves no vote; undo brings the last card back", %{conn: conn} do
    Kitchens.ready()
    view = open(conn)
    [id, next | _] = cards(view)

    swipe(view, id, "skip")
    refute is_map_key(body()["ratings"], id)
    assert is_map_key(body()["skipped"], id)
    assert hd(cards(view)) == next

    view |> element("button", "Annulla") |> render_click()
    assert body()["skipped"] in [nil, %{}]
    assert hd(cards(view)) == id

    swipe(view, id, "left")
    view |> element("button", "Annulla") |> render_click()
    refute is_map_key(body()["ratings"], id)
    assert hd(cards(view)) == id
    assert has_element?(view, "button[disabled]", "Annulla")
  end

  test "a disliked product stays in the meals already planned", %{conn: conn} do
    Kitchens.ready(:home, &Kitchens.with_menu/1)
    weeks = body()["weeks"]
    view = open(conn)
    swipe(view, hd(cards(view)), "left")
    assert body()["weeks"] == weeks
  end

  test "the sheet of the card opens and its vote moves on", %{conn: conn} do
    Kitchens.ready()
    view = open(conn)
    [id, next | _] = cards(view)
    view |> element("#carta-#{id} button", "Vedi la scheda") |> render_click()
    assert has_element?(view, ".sheet")

    view
    |> element(".sheet [phx-click=rate][phx-value-vote='1']")
    |> render_click()

    assert body()["ratings"][id] == 1
    assert hd(cards(view)) == next
  end

  test "undo brings back a card voted from its sheet, not the one before", %{conn: conn} do
    Kitchens.ready()
    view = open(conn)
    [first, second | _] = cards(view)
    swipe(view, first, "right")

    view |> element("#carta-#{second} button", "Vedi la scheda") |> render_click()
    view |> element(".sheet [phx-click=rate][phx-value-vote='5']") |> render_click()
    assert body()["ratings"] == %{first => 4, second => 5}

    view |> element("button[phx-click=back]") |> render_click()
    assert body()["ratings"] == %{first => 4}
    assert hd(cards(view)) == second
  end

  test "the card says when the values are estimated", %{conn: conn} do
    # Only this product is left to vote.
    id = "tofu-affumicato"
    catalog = Kitchen.catalog("catalog")
    assert catalog[id]["estimated"]

    Kitchens.ready(:home, fn body ->
      ratings = for {other, _} <- catalog, other != id, into: %{}, do: {other, 3}
      %{body | "ratings" => ratings, "stock" => %{id => 100}}
    end)

    view = open(conn)
    assert cards(view) == [id]
    assert has_element?(view, ".card", "Valori stimati o da verificare")
  end

  test "the card links to the pages with the photos", %{conn: conn} do
    Kitchens.ready()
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

  test "with nothing left it says so", %{conn: conn} do
    Kitchens.ready(:home, fn body ->
      ratings = Map.new(Kitchen.catalog("catalog"), fn {id, _} -> {id, 3} end)
      %{body | "ratings" => ratings}
    end)

    view = open(conn)
    assert cards(view) == []
    assert render(view) =~ "Hai visto tutto"
  end

  test "the products page links here", %{conn: conn} do
    Kitchens.ready()
    {:ok, view, _} = live(conn, "/prodotti")
    assert has_element?(view, "a[href='/ispira']", "Ti ispira?")
  end
end
