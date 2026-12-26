defmodule DispensaWeb.ShopExtrasLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Alternatives, Kitchen, Kitchens}
  alias DispensaWeb.Display
  @endpoint DispensaWeb.Endpoint

  @usual "tg-bonduelle-ratatouille"

  setup do: Kitchens.isolated_live()

  defp body(scope), do: Kitchen.load(scope).body
  defp ready(scope, change), do: Kitchens.ready(scope, change)

  defp open(conn) do
    {:ok, view, _} = live(conn, "/spesa")
    view
  end

  # The ratatouille eaten on two days: a habit.
  defp habit(body) do
    today = Display.today_in_rome()

    extras =
      Map.new([today, Date.add(today, -1)], &{Date.to_iso8601(&1), [%{"food" => @usual}]})

    Map.put(body, "extras", extras)
  end

  defp offer(scope, conn) do
    ready(scope, &(&1 |> Kitchens.with_menu() |> habit()))
    view = open(conn)
    render_async(view, 20_000)
    view
  end

  test "a change now and then goes on the list, can be undone and is remembered", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    view = offer(scope, conn)
    assert has_element?(view, ".swap p", "Per cambiare, ogni tanto")
    assert has_element?(view, ".swap p", "per 100 g")

    view |> element(".swap button[phx-value-answer=yes]") |> render_click()
    assert [%{"food" => new}] = body(scope)["list"]
    assert body(scope)["swaps"][Kitchen.week_id(today)] == "yes"
    assert body(scope)["alternatives"][new]["answer"] == "yes"
    refute has_element?(view, ".swap")

    view |> element("#avviso button", "Annulla") |> render_click()
    assert body(scope)["list"] in [nil, []]
    refute body(scope)["swaps"][Kitchen.week_id(today)]
    refute body(scope)["alternatives"]
    assert has_element?(view, ".swap")
  end

  test "no thanks: nothing changes, and the product is not offered again", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    view = offer(scope, conn)
    view |> element(".swap button[phx-value-answer=no]") |> render_click()
    refute has_element?(view, ".swap")
    assert body(scope)["swaps"][Kitchen.week_id(today)] == "no"
    assert [{refused, %{"answer" => "no"}}] = Map.to_list(body(scope)["alternatives"])
    assert body(scope)["list"] in [nil, []]

    # The week after, the same product stays away.
    doc = Kitchen.load(scope)
    {:ok, _} = Kitchen.save(doc, Map.delete(doc.body, "swaps"))
    view = open(conn)
    render_async(view, 20_000)
    refute has_element?(view, ".swap h2", refused)
    assert Alternatives.offered?(body(scope), refused, today)
  end

  test "a better product that fits the dishes takes the place of the usual one", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    ready(scope, &Kitchens.with_menu/1)
    Mimic.verify_on_exit!()

    Mimic.expect(Alternatives, :weekly, fn _, _, ^today, 7, _ ->
      %{
        kind: :better,
        old: "tofu-affumicato",
        new: "ld-tofu-classico",
        gains: [{"salt", 1.2, 0.4}],
        losses: [{"protein", 16, 15}],
        dish: "Cena di prova",
        swap: true
      }
    end)

    view = open(conn)
    render_async(view, 20_000)
    assert has_element?(view, ".swap p", "Da provare al posto di")
    assert has_element?(view, ".swap p", "Sale da 1,2 a 0,4 g per 100 g.")
    assert has_element?(view, ".swap p", "In cambio: proteine da 16 a 15 g per 100 g.")
    assert has_element?(view, ".swap p", "Per esempio in: Cena di prova.")

    view |> element(".swap button[phx-value-answer=yes]") |> render_click()
    assert body(scope)["list"] in [nil, []]
    assert body(scope)["swaps"][Kitchen.week_id(today)] == "yes"
    assert has_element?(view, "#avviso", "al posto di")
  end

  test "one more food opens recipes, and leaves once it is on the list", %{
    scope: scope,
    conn: conn
  } do
    ready(scope, &Map.put(&1, "stock", %{"riso" => 500}))
    view = open(conn)
    assert has_element?(view, "#sblocca h2", "Ti manca una cosa sola")
    assert has_element?(view, "#sblocca small", "Sblocca una ricetta: Riso e ceci")

    assert has_element?(
             view,
             ~s(#sblocca a[href="https://ricette.example/riso-ceci"]),
             "Riso e ceci"
           )

    id = "tg-valfrutta-ceci-reidratati"
    view |> element("#sblocca-#{id} button[phx-click=list-add]") |> render_click()
    assert [%{"food" => ^id}] = body(scope)["list"]
    refute has_element?(view, "#sblocca-#{id}")
  end
end
