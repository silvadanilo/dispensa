defmodule DispensaWeb.CatalogCoverageTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Dispensa.{Kitchen, Repo}
  alias Dispensa.Discovery.Off
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint
  @checked "4006381333931"
  @incomplete "8000000000002"

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)

    entries =
      for {code, store} <- [
            {@checked, "Lidl"},
            {@incomplete, "Lidl"},
            {"7000000000003", "Tigros"}
          ],
          into: %{} do
        {code,
         %{
           "barcode" => code,
           "name" => "Zuppa contadina di prova",
           "brand" => "Campione",
           "store" => store
         }}
      end

    Repo.insert!(%Kitchen{key: "catalog.v1.index", body: %{"entries" => entries}})

    for code <- [@checked, @incomplete] do
      product = %{
        "code" => code,
        "quantity" => "250 g",
        "ingredients_text_it" => "Ceci, aromi, E471",
        "nutriments" => %{
          "energy-kcal_100g" => 120,
          "proteins_100g" => 6,
          "carbohydrates_100g" => 17,
          "fat_100g" => if(code == @checked, do: 2)
        }
      }

      assert {:ok, _} =
               Off.lookup(code, fn _ ->
                 {:ok, Jason.encode!(%{"status" => 1, "product" => product})}
               end)
    end

    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    {:ok, view, _} = live(recycle(conn), "/")
    render_click(view, "nav", %{"tab" => "catalog"})
    %{view: view}
  end

  test "one pita card by name or retailer code shows traces separately", %{view: view} do
    for query <- ["pita", "9000454", "6020682"] do
      render_change(view, "search", %{"query" => query, "store" => "Lidl"})
      assert has_element?(view, ".food[phx-value-id=ld-pane-pita]", "Pane pita")
      refute has_element?(view, ".receipt-only", "Pane pita")
    end

    render_change(view, "search", %{"query" => "pita", "store" => "Tigros"})
    refute has_element?(view, ".food[phx-value-id=ld-pane-pita]")
    render_change(view, "search", %{"query" => "pita", "store" => "Lidl"})
    view |> element(".food[phx-value-id=ld-pane-pita]") |> render_click()
    assert has_element?(view, "p", "polvere di acerola")
    assert has_element?(view, "p", "Possibili tracce · Uova, arachidi, soia, latte")
    assert has_element?(view, "a[href*='front_it.14.full.jpg']", "Foto degli ingredienti")
    assert has_element?(view, "small", "circa 160 g")
    refute render(view) =~ "latte nell’impasto"
  end

  test "switching lists preserves the search and store and keeps the pantry untouched", %{
    view: view
  } do
    before = Kitchen.load(:home)
    render_change(view, "search", %{"query" => "zuppa contadina", "store" => "Lidl"})
    assert has_element?(view, "#catalog-ready", "Con valori · 1")
    assert has_element?(view, "#catalog-ready", "di cui 1 stima")
    assert has_element?(view, "#catalog-pending", "In verifica · 2")
    assert has_element?(view, ".food[phx-value-id=ld-zuppa-contadina]")
    refute has_element?(view, ".candidate")

    view |> element("#catalog-pending") |> render_click()
    assert has_element?(view, "#filters option[value=Lidl][selected]")
    assert has_element?(view, "#filters option[value=pending][selected]")
    assert has_element?(view, "#filters input[value='zuppa contadina']")
    assert has_element?(view, "#catalog-pending[aria-pressed=true]", "In verifica · 2")
    assert has_element?(view, ".candidate[phx-value-code='#{@checked}'] .checked", "verificati")
    assert has_element?(view, ".candidate[phx-value-code='#{@checked}']", "Ingredienti")
    assert has_element?(view, ".candidate[phx-value-code='#{@incomplete}']", "da completare")
    refute has_element?(view, ".candidate[phx-value-code='#{@incomplete}'] .checked")
    refute has_element?(view, ".food[phx-click=product]")

    view |> element("#catalog-ready") |> render_click()
    assert has_element?(view, "#catalog-ready[aria-pressed=true]", "Con valori · 1")
    assert has_element?(view, ".food[phx-value-id=ld-zuppa-contadina]")
    render_click(view, "nav", %{"tab" => "pantry"})
    refute has_element?(view, "#catalog-coverage")
    assert Kitchen.load(:home) == before
  end

  test "a pending-only search stays discoverable, including saved ingredient text", %{view: view} do
    render_change(view, "search", %{"query" => "Campione", "filter" => "personal"})
    assert has_element?(view, "#filters option[value=personal][selected]")
    assert has_element?(view, "#catalog-ready", "Con valori · 0")
    assert has_element?(view, "#catalog-pending", "In verifica · 3")
    assert has_element?(view, ".empty", "In verifica")
    view |> element("#catalog-pending") |> render_click()

    assert has_element?(
             view,
             ".candidate[phx-value-code='7000000000003']",
             "in attesa di controllo"
           )

    render_change(view, "search", %{"query" => "E471", "store" => "Lidl", "filter" => "pending"})
    assert has_element?(view, "#catalog-pending", "In verifica · 2")
    refute has_element?(view, ".candidate[phx-value-code='7000000000003']")
  end

  test "a receipt lead without an EAN is separate from nutritional cards and OFF checks", %{
    view: view
  } do
    render_change(view, "search", %{"query" => "Aranciata zero", "store" => "Lidl"})
    assert has_element?(view, ".receipt-only", "Freeway")
    assert has_element?(view, ".receipt-only a[href='/importa']")
    assert has_element?(view, "#catalog-ready", "Con valori · 0")
    assert has_element?(view, "#catalog-pending", "In verifica · 0")
    refute has_element?(view, ".food")
    render_change(view, "search", %{"query" => "Aranciata zero", "store" => "Tigros"})
    refute has_element?(view, ".receipt-only")
  end
end
