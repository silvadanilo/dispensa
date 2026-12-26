defmodule DispensaWeb.SettingsCookbookLiveTest do
  @moduledoc "The owner loads the private list of the real recipes."
  use ExUnit.Case, async: true, group: :owner_ai
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Cookbook, Kitchens, Repo}
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: false)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    %{conn: Kitchens.sign_in()}
  end

  test "the owner loads the list of the real recipes from a file", %{conn: conn} do
    Kitchens.ready()
    {:ok, view, _} = live(conn, "/impostazioni")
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
    assert length(Cookbook.Store.records()) == length(safe)
  end
end
