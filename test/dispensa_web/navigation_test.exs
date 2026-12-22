defmodule DispensaWeb.NavigationTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Dispensa.{Kitchen, Repo}
  alias DispensaWeb.Display
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)

    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    %{conn: recycle(conn)}
  end

  test "every page outside the main view links to the four sections", %{conn: conn} do
    # Corrections need a planned week.
    {:ok, _, _} = live(conn, "/")

    for {path, active} <- [
          {"/importa", "/?tab=pantry"},
          {"/preparazioni", "/?tab=pantry"},
          {"/correzioni", "/"},
          {"/profilo", nil}
        ] do
      {:ok, view, _} = live(conn, path)

      for href <- ["/", "/?tab=catalog", "/?tab=pantry", "/?tab=shopping"] do
        assert has_element?(view, ~s(header nav a[href="#{href}"]))
        assert has_element?(view, ~s(header nav a.active[href="#{href}"])) == (href == active)
      end

      refute has_element?(view, "header a[data-confirm]")
    end
  end

  test "leaving asks for confirmation only while a draft is open", %{conn: conn} do
    {:ok, view, _} = live(conn, "/importa")
    view |> form("#transcription", %{"text" => "Riso 2,00"}) |> render_change()
    assert has_element?(view, "header nav a[data-confirm]")
    assert has_element?(view, ~s(header a.text-btn[data-confirm]))

    view |> form("#transcription", %{"text" => ""}) |> render_change()
    refute has_element?(view, "header a[data-confirm]")

    {:ok, view, _} = live(conn, "/profilo")
    render_click(view, "manual", %{})
    assert has_element?(view, "header nav a[data-confirm]")
  end

  test "the shopping list links to each shop and repeats no amount", %{conn: conn} do
    today = Display.today_in_rome()
    week = Kitchen.week_id(today)
    kitchen = Kitchen.load(:home)

    foods =
      for {id, store, pack} <- [{"my-a", "Lidl", 250}, {"my-b", "Coop", nil}], into: %{} do
        {id,
         %{
           "id" => id,
           "name" => "Prova " <> id,
           "brand" => store,
           "store" => store,
           "unit" => "g",
           "pack" => pack,
           "kcal" => 100,
           "protein" => 5,
           "carbs" => 10,
           "fat" => 1
         }}
      end

    recipe = %{
      "id" => "my-dish",
      "name" => "Piatto di prova",
      "items" => %{"my-a" => 100, "my-b" => 80},
      "mode" => "manual",
      "slots" => [],
      "pizza" => false,
      "steps" => []
    }

    # Every slot is recorded except one, so only its two foods are missing.
    meals =
      for day <- 0..6, slot <- Kitchen.slots(), into: %{} do
        meal = %{"id" => "my-dish", "pin" => true}
        key = Kitchen.key({day, slot})
        {key, if(key == "6-dinner", do: meal, else: Map.put(meal, "done", true))}
      end

    body =
      kitchen.body
      |> Map.put("foods", foods)
      |> Map.put("recipes", %{"my-dish" => recipe})
      |> Map.put("weeks", %{week => %{"seed" => 1, "meals" => meals}})

    {:ok, _} = Kitchen.save(kitchen, body)
    {:ok, view, _} = live(conn, "/?tab=shopping")

    jumps = view |> render() |> LazyHTML.from_document() |> LazyHTML.query(".shop-jump a")
    assert Enum.count(jumps) == 2
    for "#" <> id <- LazyHTML.attribute(jumps, "href"), do: assert(has_element?(view, "#" <> id))

    # A pack larger than the need shows both amounts, a loose item only one.
    assert has_element?(view, ".item", "1 × 250")
    assert has_element?(view, ".item small", "servono 100\u00A0g")
    refute has_element?(view, ".item small", "servono 80")
    refute render(view) =~ "Prezzo ignoto"
  end

  test "corrections show whole amounts without a decimal", %{conn: conn} do
    {:ok, _, _} = live(conn, "/")
    {:ok, view, _} = live(conn, "/correzioni?day=6")

    [value] =
      view
      |> render()
      |> LazyHTML.from_document()
      |> LazyHTML.query("#food-change [name=qty]")
      |> LazyHTML.attribute("value")

    refute value =~ ~r/\.0$/
  end
end
