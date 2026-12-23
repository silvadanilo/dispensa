defmodule DispensaWeb.PreparationLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Dispensa.{Kitchen, Repo}
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    doc = Kitchen.load(:home)
    {:ok, doc} = Kitchen.save(doc, put_in(doc.body, ["stock", "piselli"], 500))

    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    {:ok, view, _} = live(recycle(conn), "/preparazioni")
    %{view: view, doc: doc}
  end

  defp preview(view) do
    render_change(view, "edit", %{"extra" => "piselli"})

    view
    |> form("#prepare", %{"name" => "Vellutata", "yield" => "350", "qty" => %{"piselli" => "270"}})
    |> render_submit()

    assert has_element?(view, "#preview", "Vellutata")
  end

  test "review before saving, session isolation and reversible portion", %{view: view, doc: doc} do
    assert redirected_to(get(build_conn(), "/preparazioni")) == "/login"
    preview(view)
    assert Kitchen.load(:home).version == doc.version
    render_click(view, "save")
    render_click(view, "save")
    saved = Kitchen.load(:home)
    [{id, food}] = Map.to_list(saved.body["foods"])
    assert food["manual_only"]
    assert saved.body["stock"] == %{"piselli" => 230, id => 350}
    assert saved.body["weeks"] == doc.body["weeks"]
    refute Kitchen.load({:user, 99}).body["foods"][id]
    view |> form("#portion-#{id}", %{"grams" => "130"}) |> render_submit()
    assert has_element?(view, "#batch-#{id}", "Ne resterebbero 220")
    assert Kitchen.load(:home).version == saved.version
    render_click(view, "withdraw", %{"id" => id})
    render_click(view, "withdraw", %{"id" => id})
    assert Kitchen.load(:home).body["stock"][id] == 220
    view |> element("button[phx-click=restore]") |> render_click()
    assert Kitchen.load(:home).body == saved.body
    view |> element("button[phx-click=undo]") |> render_click()
    assert Kitchen.load(:home).body == doc.body
  end

  test "a stale preview requires rechecking, and cannot overwrite a concurrent stock edit", %{
    view: view,
    doc: doc
  } do
    preview(view)
    {:ok, newer} = Kitchen.save(doc, put_in(doc.body, ["stock", "piselli"], 401))
    render_click(view, "save")
    refute has_element?(view, "#preview")
    assert has_element?(view, "[role=alert]", "Scorte cambiate")
    assert Kitchen.load(:home).body == newer.body
  end
end
