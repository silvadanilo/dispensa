defmodule DispensaWeb.ArchiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Discovery, Kitchen, Repo}
  alias Dispensa.Discovery.Archive
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)

    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    {:ok, view, _} = live(recycle(conn), "/?tab=catalog")
    %{view: view}
  end

  defp search(view, query, store \\ "") do
    render_change(view, "search", %{"filter" => "archive", "query" => query, "store" => store})
  end

  defp open(view, code) do
    search(view, code)
    view |> element("#archive-results [phx-value-code='#{code}']") |> render_click()
  end

  test "the release contains every reviewed code, keeps the blocks and pages without overlap" do
    assert %{total: 12_563} = Archive.search("", "", [])
    assert %{total: 383} = Archive.search("", "Esselunga", [])
    assert %{total: 135} = Archive.search("", "Tigros", [])

    for code <-
          ~w(5411188115496 4255582817003 4260718291510 8001200024133 4099200206837 8000047101236 8002996348847 8016225276887 8003896012890 8030582509570 4056489466581 8017331079256 5060751080114) do
      assert %{items: [%{"code" => ^code, "reason" => reason}]} = Archive.search(code, "", [])
      assert is_binary(reason)
    end

    for code <- ~w(8002670006919 8006862008781 8052745702079 5059977009184 8023788006752) do
      assert %{total: 0} = Archive.search(code, "", [])
    end

    pages = for i <- 0..3, do: Archive.search("SEITÀN", "", [], i)
    assert [%{total: 84, more: true} | _] = pages
    refute List.last(pages).more
    products = Enum.flat_map(pages, & &1.items)
    assert length(Enum.uniq_by(products, & &1["code"])) == 84
    assert Enum.all?(products, & &1["gluten"])
    assert %{total: 0} = Archive.search("%_", "", [])
  end

  test "search respects store and preferences, never changes the kitchen or enqueues a lookup", %{
    view: view
  } do
    before = Kitchen.load(:home)
    rerun = Discovery.snapshot()
    view |> element("#catalog-archive") |> render_click()
    assert has_element?(view, "#archive-results")
    search(view, "Vemondo seitan", "mine")
    assert has_element?(view, "#archive-results .food", "Seitan gusto BBQ")
    search(view, "Vemondo seitan", "Tigros")
    assert has_element?(view, "#archive-results .empty")
    search(view, "seitan")
    view |> element("[phx-value-dir=next]") |> render_click()
    refute has_element?(view, "[phx-value-dir=prev][disabled]")
    render_click(view, "archive-open", %{"code" => "8030582509570"})
    assert has_element?(view, ".notice.error", "Ripeti la ricerca")
    refute has_element?(view, "#pop-new")
    open(view, "8000047101236")
    assert has_element?(view, "#pop-new select[name=unit] option[value=''][selected]")
    refute has_element?(view, "#pop-new input[name=pack][value]")
    refute has_element?(view, "#pop-new form[phx-submit=lookup]")
    assert Kitchen.load(:home) == before
    assert Discovery.snapshot() == rerun
    assert Repo.aggregate(Oban.Job, :count) == 0
  end

  test "private completion keeps warnings, reopens the existing EAN and never creates a second food",
       %{view: view} do
    before = Kitchen.load(:home)
    code = "8030582509570"
    open(view, code)
    assert has_element?(view, "#pop-new", "sia vegan sia non vegano")
    assert has_element?(view, "#pop-new", "Possibili tracce: latte")

    view
    |> form("#product-#{code}-ready", %{"pack" => "", "name" => "Zuppa di prova"})
    |> render_submit()

    assert has_element?(view, "#pop-product", "Possibili tracce")
    assert has_element?(view, "#pop-product", "Allergeni OFF")
    saved = Kitchen.load(:home)

    assert [%{"barcode" => ^code, "manual_only" => true, "pack" => nil}] =
             Map.values(saved.body["foods"])

    assert Map.delete(before.body, "foods") == Map.delete(saved.body, "foods")
    render_click(view, "close")
    open(view, code)
    assert has_element?(view, "#pop-product", "Zuppa di prova")
    assert Kitchen.load(:home) == saved
    render_click(view, "close")
    open(view, "4260718291510")
    assert has_element?(view, "#pop-product", "Cornetti di lenticchie")
    assert Kitchen.load(:home) == saved
  end

  test "an OFF reference with invalid EAN stays searchable without supplying a barcode", %{
    view: view
  } do
    code = "1080010910019479350"
    open(view, code)
    assert has_element?(view, "#pop-new", "senza codice a barre")

    render_submit(view, "add", %{
      "name" => "Prova",
      "unit" => "g",
      "store" => "Altro",
      "kcal" => "400",
      "protein" => "10",
      "carbs" => "63",
      "fat" => "12"
    })

    assert [%{"barcode" => nil}] = Map.values(Kitchen.load(:home).body["foods"])
    render_click(view, "close")
    open(view, code)
    assert has_element?(view, "#pop-product", "Prova")
  end

  test "concurrent changes are preserved when saving the personal draft", %{view: view} do
    open(view, "5411188115496")
    other = Kitchen.load(:home)
    {:ok, saved} = Kitchen.save(other, put_in(other.body, ["stock", "test"], 100))
    view |> form("#product-5411188115496-ready") |> render_submit()
    assert has_element?(view, ".notice.error", "altro dispositivo")
    assert Kitchen.load(:home) == saved
  end
end
