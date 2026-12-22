defmodule DispensaWeb.OffMenuLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Dispensa.{Discovery, Kitchen, Planner, Repo}
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  # A personal, non-vegan food: free to log, never suggested.
  @feast %{
    "id" => "my-feast",
    "name" => "Lasagne al forno",
    "brand" => "Trattoria",
    "store" => "Base",
    "unit" => "g",
    "kcal" => 250,
    "protein" => 8,
    "carbs" => 25,
    "fat" => 13,
    "manual_only" => true
  }

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)

    today = DispensaWeb.Display.today_in_rome()
    doc = Kitchen.load(:home)
    body = put_in(doc.body, ["foods", "my-feast"], @feast)
    foods = Discovery.for_kitchen(Discovery.snapshot().foods, body)
    week = Kitchen.week_id(today)
    {:ok, body} = Kitchen.generate(body, week, foods, Kitchen.catalog("recipes"))
    {:ok, _} = Kitchen.save(doc, body)

    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    %{conn: conn, today: today, week: week, day: Date.day_of_week(today) - 1}
  end

  defp body, do: Kitchen.load(:home).body
  defp meals(week), do: Kitchen.meals(body(), week)
  defp recipes, do: Map.merge(Kitchen.catalog("recipes"), body()["recipes"])

  defp open(conn, query) do
    {:ok, view, _} = live(recycle(conn), "/fuori-menu?" <> query)
    view
  end

  defp eat(view, grams) do
    view |> form("#eaten") |> render_change(%{"extra" => "my-feast"})
    view |> form("#eaten", %{"qty" => %{"my-feast" => grams}}) |> render_submit()
  end

  test "the menu links here for the open day and meal", %{conn: conn, today: today} do
    {:ok, view, _} = live(recycle(conn), "/")
    assert has_element?(view, "a[href='/fuori-menu?date=#{today}']")
    render_click(view, "panel", %{"panel" => "swap", "slot" => "lunch"})
    assert has_element?(view, "#pop-swap a[href='/fuori-menu?date=#{today}&slot=lunch']")
  end

  test "any food is logged first, and the rest changes only on confirmation", %{
    conn: conn,
    week: week,
    day: day
  } do
    old = meals(week)
    view = open(conn, "slot=lunch")
    eat(view, "700")

    logged = body()
    lunch = meals(week)["#{day}-lunch"]
    assert lunch["done"]
    assert recipes()[lunch["id"]]["name"] == "Lasagne al forno"
    assert Map.delete(meals(week), "#{day}-lunch") == Map.delete(old, "#{day}-lunch")

    assert has_element?(view, "#rebalance", "Conferma i nuovi pasti")
    # Reopening the page recomputes the same suggestion without saving it.
    view = open(conn, "")
    assert has_element?(view, "#rebalance")
    assert body() == logged

    view |> element("#rebalance button", "Conferma") |> render_click()
    assert has_element?(view, "#rebalance-status", "aggiornati")

    next = meals(week)
    changed = for {k, m} <- next, m != logged["weeks"][week]["meals"][k], do: k
    assert changed != []
    assert changed -- ["#{day}-snack", "#{day}-dinner"] == []
    foods = Discovery.for_kitchen(Discovery.snapshot().foods, body())
    for k <- changed, do: assert(Planner.suggestible?(recipes()[next[k]["id"]], foods))
    assert body()["stock"] == logged["stock"]
  end

  test "a suggestion is discarded when the menu changed elsewhere", %{conn: conn, today: today} do
    view = open(conn, "slot=lunch")
    eat(view, "700")
    doc = Kitchen.load(:home)
    {:ok, _} = Kitchen.save(doc, put_in(doc.body, ["stock", "my-feast"], 1))
    saved = body()

    view |> element("#rebalance button", "Conferma") |> render_click()
    assert_redirect(view, "/fuori-menu?date=#{today}")
    assert body() == saved
  end

  test "a pantry-only dinner remains reachable when the shop cannot fill it", %{
    conn: conn,
    week: week,
    day: day
  } do
    doc = Kitchen.load(:home)
    # A personal copy is never suggested: the shop is left without a dinner.
    staples = Map.take(Kitchen.catalog("catalog"), ~w(pasta toscana))
    stock = %{"sedanini" => 85, "ld-pesto-basilico" => 28}

    next =
      doc.body
      |> Map.put("stock", stock)
      |> Map.put("stores", %{"preferred" => ["Crai"], "strict" => true})
      |> update_in(["foods"], &Map.merge(&1, staples))
      |> put_in(["weeks", week, "meals"], %{})

    {:ok, _} = Kitchen.save(doc, next)
    view = open(conn, "slot=snack")
    eat(view, "500")
    logged = body()
    assert has_element?(view, "#rebalance-status", "Solo con quello che ho in casa")
    view |> element("#rebalance-status button") |> render_click()
    assert has_element?(view, "#rebalance", "Solo scorte")
    assert has_element?(view, "#rebalance-dinner", "Pasto da scegliere")
    assert has_element?(view, "#rebalance-dinner", "70 g")
    refute has_element?(view, "#rebalance-dinner", "Non risultano in casa")
    assert body() == logged

    [ref] =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#rebalance [phx-click=confirm]")
      |> LazyHTML.attribute("phx-value-ref")

    # A click from an older proposal cannot confirm a replacement unseen.
    send(view.pid, :catalog_changed)
    assert has_element?(view, "#rebalance", "Solo scorte")
    render_click(view, "confirm", %{"ref" => ref})
    assert body() == logged
    view |> element("#rebalance button", "Conferma") |> render_click()
    assert has_element?(view, "#rebalance-status", "aggiornati")
    assert body()["stock"] == stock
    assert meals(week)["#{day}-snack"]["done"]
    dinner = meals(week)["#{day}-dinner"]
    assert dinner["items"] == %{"sedanini" => 70, "ld-pesto-basilico" => 28}
    assert recipes()[dinner["id"]]["template"] == "pasta-pesto"
    saved = body()
    render_click(view, "confirm", %{"ref" => ref})
    assert body() == saved
  end

  test "a missing food can be added without losing the meal", %{conn: conn, week: week, day: day} do
    view = open(conn, "slot=dinner")
    view |> form("#eaten") |> render_change(%{"extra" => "my-feast"})

    view
    |> form("#new-food", %{
      "name" => "Tiramisù",
      "amount" => "120",
      "kcal" => "300",
      "protein" => "5",
      "carbs" => "30",
      "fat" => "17"
    })
    |> render_submit()

    assert has_element?(view, "#eaten .ingredient", "Lasagne al forno")
    assert has_element?(view, "#eaten .ingredient", "Tiramisù")
    view |> form("#eaten") |> render_submit()

    dinner = meals(week)["#{day}-dinner"]
    assert dinner["done"]
    assert Enum.sort(Map.values(recipes()[dinner["id"]]["items"])) == [100, 120]
    # Dinner is the last meal, so there is nothing left to adjust.
    assert has_element?(view, "#rebalance-status", "Non ci sono altri pasti")
  end

  test "the planned dish is a starting point and uses the pantry once", %{
    conn: conn,
    week: week,
    day: day
  } do
    items = Kitchen.items(meals(week)["#{day}-dinner"], recipes())
    [{id, qty} | _] = Enum.sort(items)
    doc = Kitchen.load(:home)
    {:ok, _} = Kitchen.save(doc, put_in(doc.body, ["stock", id], qty + 5))

    view = open(conn, "slot=dinner")
    view |> element("button", "Parti dal piatto previsto") |> render_click()
    view |> form("#eaten") |> render_submit()

    assert recipes()[meals(week)["#{day}-dinner"]["id"]]["items"] == items
    assert body()["stock"][id] == 5
    # A stale second submit cannot log or deduct it again.
    render_click(view, "log", %{"qty" => %{}})
    assert body()["stock"][id] == 5
  end

  test "a past day can be logged but its other meals never change", %{
    conn: conn,
    today: today
  } do
    past = Date.add(today, -7)
    week = Kitchen.week_id(past)
    doc = Kitchen.load(:home)
    {:ok, next} = Kitchen.generate(doc.body, week, Discovery.snapshot().foods, recipes())
    {:ok, _} = Kitchen.save(doc, next)
    old = meals(week)

    view = open(conn, "date=#{past}&slot=lunch")
    eat(view, "700")
    key = "#{Date.day_of_week(past) - 1}-lunch"
    assert meals(week)[key]["done"]
    assert Map.delete(meals(week), key) == Map.delete(old, key)
    refute has_element?(view, "#rebalance")
  end

  test "empty meals and invalid quantities are not saved", %{conn: conn} do
    view = open(conn, "slot=lunch")
    old = body()
    render_submit(view, "log", %{"qty" => %{}})
    view |> form("#eaten") |> render_change(%{"extra" => "my-feast"})
    render_submit(view, "log", %{"qty" => %{"my-feast" => "0"}})
    assert has_element?(view, ".error", "Controlla le quantità")
    assert body() == old
  end
end
