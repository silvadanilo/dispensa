defmodule DispensaWeb.ShoppingBudgetTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Dispensa.{Costs, Kitchen, Repo}
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)

    :ok
  end

  test "private comparison lists only priced and linked foods, separate from undated spending" do
    kitchen = Kitchen.load(:home)

    food = %{
      "id" => "my-test",
      "name" => "Fagioli di prova",
      "brand" => "Marchio di prova",
      "unit" => "g",
      "pack" => 250,
      "protein" => 8,
      "store" => "Base"
    }

    receipt = %{
      "currency" => "EUR",
      "total_cents" => 120,
      "lines" => [%{"key" => "test", "paid_cents" => 120, "packages" => 1}]
    }

    entry = %{
      "links" => %{"test" => food["id"]},
      "price_basis" => %{"test" => Map.take(food, ~w(pack unit))},
      "receipt" => receipt
    }

    body =
      kitchen.body
      |> put_in(["foods", food["id"]], food)
      |> Map.put("imports", %{"sample" => entry})

    {:ok, _} = Kitchen.save(kitchen, body)

    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    {:ok, view, _} = live(recycle(conn), "/")
    render_click(view, "nav", %{"tab" => "shopping"})
    assert has_element?(view, "details", "Fagioli di prova")
    assert has_element?(view, "details", "4,80 €/kg")
    assert has_element?(view, "details", "1,80 € per 30 g di proteine")

    assert has_element?(
             view,
             "details",
             "Scontrini senza data esclusi dal totale settimanale · 1"
           )

    refute has_element?(view, "details", "1,20 €")
  end

  test "saving and removing a weekly shopping budget leaves menus intact and stays private" do
    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    {:ok, view, _} = live(recycle(conn), "/")
    render_click(view, "nav", %{"tab" => "shopping"})
    before = Kitchen.load(:home).body
    assert has_element?(view, "section[aria-label='Stime di spesa']", "Da comprare")
    view |> form("form[phx-submit=shopping-budget]", %{"amount" => "47,60"}) |> render_submit()
    assert has_element?(view, "summary", "Budget settimanale · 47,60 €")
    assert Costs.budget(Kitchen.load(:home).body) == 4760
    refute Costs.budget(Kitchen.load({:user, 455}).body)
    render_submit(view, "shopping-budget", %{"amount" => "-99"})
    assert Costs.budget(Kitchen.load(:home).body) == 4760
    render_submit(view, "shopping-budget", %{"amount" => ""})
    assert Kitchen.load(:home).body == before
  end
end
