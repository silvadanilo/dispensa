defmodule DispensaWeb.SettingsLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Discovery, Kitchen, Kitchens, Stores}
  @endpoint DispensaWeb.Endpoint

  setup do: Kitchens.isolated_live()

  defp body(scope), do: Kitchen.load(scope).body

  defp open(conn) do
    {:ok, view, _} = live(conn, "/impostazioni")
    view
  end

  test "shops are saved at once, the menus follow only when asked", %{
    scope: scope,
    conn: conn,
    today: today
  } do
    Kitchens.ready(scope, &Kitchens.with_menu/1)
    before = body(scope)
    view = open(conn)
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
    view = open(conn)

    for shop <- ["Decò", "Dpiù", "Il Gigante", "Todis", "Tosano"] do
      view |> element(~s(button[phx-click=shop][phx-value-name="#{shop}"])) |> render_click()
      assert shop in body(scope)["stores"]["preferred"]
    end

    assert body(scope)["weeks"] == before["weeks"]
  end

  test "a shop that does not exist is refused", %{scope: scope, conn: conn} do
    Kitchens.ready(scope)
    view = open(conn)
    saved = Kitchen.load(scope)
    render_click(view, "shop", %{"name" => "Bottega inventata"})
    assert Kitchen.load(scope) == saved
  end

  test "habits and the dishes already judged", %{scope: scope, conn: conn} do
    Kitchens.ready(
      scope,
      &(&1 |> Kitchens.with_menu() |> put_in(["recipe_ratings", "avena-arachidi"], 1))
    )

    view = open(conn)

    for habit <- ~w(gluten pizza) do
      refute body(scope)["targets"][habit]
      view |> element("button[phx-value-name=#{habit}]") |> render_click()
      assert body(scope)["targets"][habit]
    end

    # A new plan does not forget them.
    assert %{"gluten" => true, "pizza" => true} = Kitchens.planned(body(scope))["targets"]

    # A dish refused by mistake can come back.
    view |> element("button[phx-value-name=dishes]") |> render_click()
    view |> element("[phx-click=dish][phx-value-id=avena-arachidi]") |> render_click()
    view |> element(".votes button[aria-pressed=true]") |> render_click()
    assert body(scope)["recipe_ratings"] == %{}
  end

  test "the owner loads the list of the real recipes from a file", %{conn: conn} do
    Kitchens.ready(:home, & &1)
    view = open(conn)
    view |> element("button[phx-value-name=cookbook]") |> render_click()

    load = fn content ->
      view
      |> file_input("#cookbook-upload", :cookbook, [
        %{name: "ricette.json", type: "application/json", content: content}
      ])
      |> render_upload("ricette.json")

      render(view)
    end

    assert load.("[]") =~ "Il file non è un elenco di ricette"

    recipes = File.read!("test/support/cookbook.json") |> Jason.decode!()
    safe = Enum.filter(recipes, &String.starts_with?(&1["url"], "https://"))
    assert load.(Jason.encode!(safe)) =~ "Elenco caricato: #{length(safe)} ricette."
    assert length(Dispensa.Cookbook.Store.records()) == length(safe)
  end
end
