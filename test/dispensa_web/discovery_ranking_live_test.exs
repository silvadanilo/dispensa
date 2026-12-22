defmodule DispensaWeb.DiscoveryRankingLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Dispensa.{Kitchen, Repo}
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)

    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    {:ok, view, _} = live(recycle(conn), "/")
    %{view: view}
  end

  defp body, do: Kitchen.load(:home).body

  test "suggested products explain the fit, disclose gaps and stay vegan and untried", %{
    view: view
  } do
    base = %{
      "store" => "Crai",
      "unit" => "g",
      "pack" => 200,
      "kcal" => 110,
      "protein" => 20,
      "carbs" => 2,
      "fat" => 2,
      "fiber" => 4,
      "salt" => 0.2,
      "ingredients" => "Soia, acqua",
      "estimated" => false,
      "source" => "https://example.org/prova",
      "added_at" => 1_797_840_000
    }

    added =
      for {id, changes} <- [
            {"off-completo", %{"name" => "Tofu di prova"}},
            {"off-ignoto", %{"name" => "Medaglioni", "fiber" => nil, "salt" => nil}},
            {"off-latte", %{"name" => "Fiocchi", "ingredients" => "Latte, sale"}},
            {"off-crudo", %{"name" => "Preparato", "requires_cooking" => true}},
            {"off-votato", %{"name" => "Lupini di prova"}}
          ],
          into: %{},
          do: {id, base |> Map.merge(%{"id" => id, "brand" => id}) |> Map.merge(changes)}

    Repo.insert!(%Kitchen{key: "catalog.v1.barcode", body: %{"added" => added}})
    send(view.pid, :catalog_changed)
    render_click(view, "nav", %{"tab" => "catalog"})
    render_change(view, "search", %{"query" => "", "store" => "Crai", "filter" => "recent"})
    render_click(view, "product", %{"id" => "off-votato"})
    view |> element(".votes button[title=Preferito]") |> render_click()
    render_click(view, "close")
    saved = body()

    shown =
      LazyHTML.from_fragment(render(view))
      |> LazyHTML.query(".discover .option")
      |> LazyHTML.attribute("phx-value-id")

    # No recipe uses these products yet.
    assert shown == ["off-completo", "off-ignoto"]
    complete = ".discover [phx-value-id=off-completo]"
    assert has_element?(view, complete <> " .fit-reasons", "18,2 g di proteine ogni 100 kcal")
    assert has_element?(view, complete <> " .fit-reasons", "poco sale")
    refute has_element?(view, complete <> " .fit-cautions")

    assert has_element?(
             view,
             ".discover [phx-value-id=off-ignoto] .fit-cautions",
             "Dato mancante: fibre e sale"
           )

    view |> element(complete) |> render_click()
    assert has_element?(view, "#pop-product", "Tofu di prova")
    assert body() == saved
  end
end
