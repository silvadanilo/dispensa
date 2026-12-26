defmodule DispensaWeb.ProductsLiveFixtures do
  @moduledoc "Shared browser helpers and a synthetic personal product."
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Kitchen, Kitchens}
  @endpoint DispensaWeb.Endpoint

  def body(scope), do: Kitchen.load(scope).body

  def ready(scope, change \\ & &1),
    do: Kitchens.ready(scope, &(&1 |> Kitchens.with_menu() |> change.()))

  def open(conn, query \\ "") do
    {:ok, view, _} = live(conn, "/prodotti" <> query)
    view
  end

  def search(view, text) do
    view |> form("#cerca-prodotti", query: text) |> render_change()
    view
  end

  def ids(view, selector) do
    view
    |> render()
    |> LazyHTML.from_document()
    |> LazyHTML.query(selector)
    |> LazyHTML.attribute("phx-value-id")
  end

  def entry do
    %{
      "name" => "Hummus di prova",
      "brand" => "Casa",
      "store" => "Lidl",
      "unit" => "g",
      "pack" => "200",
      "kcal" => "220",
      "protein" => "7",
      "carbs" => "15",
      "fat" => "14"
    }
  end

  def card(conn, code) do
    view = open(conn, "?cerca=#{code}")
    view |> element("button[phx-click=archive-open][phx-value-code='#{code}']") |> render_click()
    view
  end
end
