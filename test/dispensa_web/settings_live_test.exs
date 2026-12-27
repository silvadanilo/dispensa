defmodule DispensaWeb.SettingsLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Discovery, Kitchen, Kitchens, Stores}
  @endpoint DispensaWeb.Endpoint

  setup do: Kitchens.isolated_live()

  defp body(scope), do: Kitchen.load(scope).body

  defp open(conn, path \\ "/impostazioni") do
    {:ok, view, _} = live(conn, path)
    view
  end

  test "shops are saved at once, the menus follow only when asked", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    Kitchens.ready(scope, &Kitchens.with_menu/1)
    before = body(scope)
    view = open(conn, "/impostazioni?apri=negozi")
    refute has_element?(view, "button[phx-click=compose]")
    view |> element("button[phx-click=shop][phx-value-name=Esselunga]") |> render_click()
    view |> element("button[phx-click=shop][phx-value-name=Tigros]") |> render_click()
    assert body(scope)["stores"] == %{"preferred" => [], "strict" => false}
    view |> element("button[phx-click=shop][phx-value-name=Lidl]") |> render_click()
    view |> element("button[phx-click=only-shops]") |> render_click()
    assert body(scope)["stores"] == %{"preferred" => ["Lidl"], "strict" => true}
    # The card of the plan says the same thing.
    assert body(scope)["plan"]["stores"] == ["Lidl"] and body(scope)["plan"]["only_stores"]
    assert body(scope)["weeks"] == before["weeks"]

    view |> element("button[phx-click=compose]") |> render_click()
    render_async(view, 40_000)
    foods = Discovery.current().foods
    recipes = Map.merge(Kitchen.catalog("recipes"), body(scope)["recipes"])
    tomorrow = Date.add(today, 1)

    for slot <- Kitchen.slots(),
        meal = Kitchens.meal(body(scope), tomorrow, slot),
        {id, _} <- Kitchen.items(meal, recipes),
        do: refute(Stores.outside?(foods[id], ["Lidl"]))

    past = Kitchen.week_id(Date.add(today, -7))
    assert Kitchen.meals(body(scope), past) == Kitchen.meals(before, past)
  end

  test "the five new SpesaVeg supermarkets are selectable without changing meals", %{
    scope: scope,
    conn: conn
  } do
    Kitchens.ready(scope)
    before = body(scope)
    view = open(conn, "/impostazioni?apri=negozi")

    for shop <- ["Decò", "Dpiù", "Il Gigante", "Todis", "Tosano"] do
      view |> element(~s(button[phx-click=shop][phx-value-name="#{shop}"])) |> render_click()
      assert shop in body(scope)["stores"]["preferred"]
    end

    assert body(scope)["weeks"] == before["weeks"]
  end

  test "a shop that does not exist is refused", %{scope: scope, conn: conn} do
    Kitchens.ready(scope)
    view = open(conn, "/impostazioni?apri=negozi")
    saved = Kitchen.load(scope)
    render_click(view, "shop", %{"name" => "Bottega inventata"})
    assert Kitchen.load(scope) == saved
  end

  test "habits and the dishes already judged", %{scope: scope, conn: conn} do
    Kitchens.ready(
      scope,
      &(&1 |> Kitchens.with_menu() |> put_in(["recipe_ratings", "avena-arachidi"], 1))
    )

    view = open(conn, "/impostazioni?apri=cucina")

    refute render(view) =~ "Mercoledì sera, pizza"
    refute has_element?(view, "button[phx-value-name=pizza]")
    render_click(view, "habit", %{"name" => "pizza"})
    refute body(scope)["targets"]["pizza"]
    refute body(scope)["targets"]["gluten"]
    view |> element("button[phx-value-name=gluten]") |> render_click()
    assert Kitchens.planned(body(scope))["targets"]["gluten"]

    # A dish refused by mistake can come back, from «I tuoi gusti».
    view = open(conn, "/impostazioni?apri=piatti")
    view |> element("[phx-click=dish][phx-value-id=avena-arachidi]") |> render_click()
    view |> element(".votes button[aria-pressed=true]") |> render_click()
    assert body(scope)["recipe_ratings"] == %{}
  end

  test "each view shows its own part and leads back to «Tu»", %{scope: scope, conn: conn} do
    Kitchens.ready(scope)

    views = %{
      "/impostazioni?apri=negozi" => {"I tuoi negozi", ~w(#negozi)},
      "/impostazioni?apri=cucina" => {"La tua cucina", ~w(#abitudini #attrezzatura)},
      "/impostazioni" => {"Impostazioni", ~w(#tema-scelta button[phx-value-name=key])}
    }

    all = views |> Map.values() |> Enum.flat_map(&elem(&1, 1))

    for {path, {title, shown}} <- views do
      view = open(conn, path)
      assert has_element?(view, "h1", title)
      assert page_title(view) =~ title
      assert has_element?(view, "a.back[href='/tu']", "Tu")
      for selector <- shown, do: assert(has_element?(view, selector), "#{path} #{selector}")

      for selector <- all -- shown,
          do: refute(has_element?(view, selector), "#{path} #{selector}")

      assert has_element?(view, "form[action='/logout']") == (path == "/impostazioni")
    end
  end

  test "the chosen shops come first", %{scope: scope, conn: conn} do
    Kitchens.ready(scope, &put_in(&1, ["stores"], %{"preferred" => ["Lidl"], "strict" => false}))
    view = open(conn, "/impostazioni?apri=negozi")
    assert has_element?(view, "#negozi ~ .chips button:first-child[phx-value-name=Lidl]")
  end

  test "who is invited does not see the list of the real recipes", %{conn: conn} do
    view = open(conn)
    refute has_element?(view, "button[phx-value-name=cookbook]")
    render_click(view, "sheet", %{"name" => "cookbook"})
    refute has_element?(view, "#cookbook-upload")
  end
end
