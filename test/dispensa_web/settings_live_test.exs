defmodule DispensaWeb.SettingsLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Discovery, Kitchen, Kitchens, Repo, Stores}
  alias DispensaWeb.Display
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    %{conn: Kitchens.sign_in(), today: Display.today_in_rome()}
  end

  defp body, do: Kitchen.load(:home).body

  defp open(conn) do
    {:ok, view, _} = live(conn, "/impostazioni")
    view
  end

  test "shops are saved at once, the menus follow only when asked", %{conn: conn, today: today} do
    Kitchens.ready(:home, &Kitchens.with_menu/1)
    before = body()
    view = open(conn)
    refute has_element?(view, "button[phx-click=compose]")
    view |> element("button[phx-click=shop][phx-value-name=Esselunga]") |> render_click()
    view |> element("button[phx-click=shop][phx-value-name=Tigros]") |> render_click()
    assert body()["stores"] == %{"preferred" => [], "strict" => false}
    view |> element("button[phx-click=shop][phx-value-name=Lidl]") |> render_click()
    view |> element("button[phx-click=only-shops]") |> render_click()
    assert body()["stores"] == %{"preferred" => ["Lidl"], "strict" => true}
    # The card of the plan says the same thing.
    assert body()["plan"]["stores"] == ["Lidl"] and body()["plan"]["only_stores"]
    assert body()["weeks"] == before["weeks"]

    view |> element("button[phx-click=compose]") |> render_click()
    render_async(view, 40_000)
    foods = Discovery.current().foods
    recipes = Map.merge(Kitchen.catalog("recipes"), body()["recipes"])
    tomorrow = Date.add(today, 1)

    for slot <- Kitchen.slots(),
        meal = Kitchens.meal(body(), tomorrow, slot),
        {id, _} <- Kitchen.items(meal, recipes),
        do: refute(Stores.outside?(foods[id], ["Lidl"]))

    past = Kitchen.week_id(Date.add(today, -7))
    assert Kitchen.meals(body(), past) == Kitchen.meals(before, past)
  end

  test "the five new SpesaVeg supermarkets are selectable without changing meals", %{conn: conn} do
    Kitchens.ready()
    before = body()
    view = open(conn)

    for shop <- ["Decò", "Dpiù", "Il Gigante", "Todis", "Tosano"] do
      view |> element(~s(button[phx-click=shop][phx-value-name="#{shop}"])) |> render_click()
      assert shop in body()["stores"]["preferred"]
    end

    assert body()["weeks"] == before["weeks"]
  end

  test "a shop that does not exist is refused", %{conn: conn} do
    Kitchens.ready()
    view = open(conn)
    saved = Kitchen.load(:home)
    render_click(view, "shop", %{"name" => "Bottega inventata"})
    assert Kitchen.load(:home) == saved
  end

  test "habits and the dishes already judged", %{conn: conn} do
    Kitchens.ready(
      :home,
      &(&1 |> Kitchens.with_menu() |> put_in(["recipe_ratings", "avena-arachidi"], 1))
    )

    view = open(conn)

    for habit <- ~w(gluten pizza) do
      refute body()["targets"][habit]
      view |> element("button[phx-value-name=#{habit}]") |> render_click()
      assert body()["targets"][habit]
    end

    # A new plan does not forget them.
    assert %{"gluten" => true, "pizza" => true} = Kitchens.planned(body())["targets"]

    # A dish refused by mistake can come back.
    view |> element("button[phx-value-name=dishes]") |> render_click()
    view |> element("[phx-click=dish][phx-value-id=avena-arachidi]") |> render_click()
    view |> element(".votes button[aria-pressed=true]") |> render_click()
    assert body()["recipe_ratings"] == %{}
  end

  test "pairings are judged on request only with the consent", %{conn: conn} do
    Kitchens.ready()
    Dispensa.FakeAi.simulate(Dispensa.FakeAi.answer(%{"judgements" => []}))
    view = open(conn)
    view |> element("button[phx-value-name=key]") |> render_click()

    if has_element?(view, "button[phx-click=judge]") do
      view |> element("button[phx-click=judge]") |> render_click()
      render_async(view, 5_000)
    end

    refute_received {:request, _, _, _, _}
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
