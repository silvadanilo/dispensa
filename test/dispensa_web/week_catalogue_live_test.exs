defmodule DispensaWeb.WeekCatalogueLiveTest do
  @moduledoc "A week retry triggered by a shared catalogue change."
  use ExUnit.Case, async: false
  import Phoenix.LiveViewTest
  import Phoenix.ConnTest
  alias Dispensa.{Kitchen, Kitchens, Repo}
  alias DispensaWeb.Display
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    today = Display.today_in_rome()
    %{conn: Kitchens.sign_in(), monday: Date.add(Date.beginning_of_week(today), 7)}
  end

  defp body, do: Kitchen.load(:home).body

  defp open(conn, date) do
    {:ok, view, _} = live(conn, "/settimana?giorno=#{date}")
    view
  end

  test "a week nobody could fill is tried again when a new product arrives", %{
    conn: conn,
    monday: monday
  } do
    foods = Dispensa.Discovery.current().foods
    none = Map.new(foods, fn {id, _} -> {id, 1} end)
    Kitchens.ready(:home, &Map.put(&1, "ratings", none))
    week = Date.to_iso8601(monday)

    visit = fn ->
      view = open(conn, monday)
      render_async(view, 30_000)
      body()["weeks"][week]
    end

    first = visit.()
    assert first["meals"] == %{}
    assert visit.() == first

    # The same product with another code, as a shop could sell from tomorrow.
    new = foods["tempeh"] |> Map.drop(["barcode"]) |> Map.put("id", "nuovo-tempeh")
    added = %{"nuovo-tempeh" => new}
    Repo.insert!(%Kitchen{key: "catalog.v1.barcode", body: %{"added" => added}})
    second = visit.()
    assert second["tried"] != first["tried"]
    assert visit.() == second

    # The minutes a dish took here change what fits a meal, a note does not.
    answer = fn change ->
      doc = Kitchen.load(:home)
      trial = Map.merge(%{"dish" => "x", "items" => %{"riso" => 70}, "steps" => []}, change)
      {:ok, _} = Kitchen.save(doc, Map.put(doc.body, "trials", [trial]))
    end

    answer.(%{"date" => "2026-01-05", "slot" => "lunch", "note" => "Buono"})
    assert visit.()["tried"] == second["tried"]
    answer.(%{"date" => "2026-01-05", "slot" => "lunch", "minutes" => 50})
    assert visit.()["tried"] != second["tried"]
  end
end
