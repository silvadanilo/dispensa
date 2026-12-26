defmodule DispensaWeb.SettingsConsentLiveTest do
  @moduledoc "Owner-only pairing consent and fake AI transport."
  use ExUnit.Case, async: true, group: :owner_ai
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Kitchens, Repo}
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: false)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    %{conn: Kitchens.sign_in()}
  end

  defp open(conn) do
    {:ok, view, _} = live(conn, "/impostazioni")
    view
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
end
