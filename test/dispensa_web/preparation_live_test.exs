defmodule DispensaWeb.PreparationLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Dispensa.{Kitchen, Kitchens}
  @endpoint DispensaWeb.Endpoint

  setup do
    %{conn: conn, scope: scope} = Kitchens.isolated_live()
    doc = Kitchen.load(scope)
    {:ok, doc} = Kitchen.save(doc, put_in(doc.body, ["stock", "piselli"], 500))
    {:ok, view, _} = live(conn, "/preparazioni")
    %{view: view, doc: doc, scope: scope}
  end

  defp preview(view) do
    render_change(view, "edit", %{"extra" => "piselli"})

    view
    |> form("#prepare", %{"name" => "Vellutata", "yield" => "350", "qty" => %{"piselli" => "270"}})
    |> render_submit()

    assert has_element?(view, "#preview", "Vellutata")
  end

  test "review before saving, session isolation and reversible portion", %{
    scope: scope,
    view: view,
    doc: doc
  } do
    assert redirected_to(get(build_conn(), "/preparazioni")) == "/login"
    preview(view)
    assert Kitchen.load(scope).version == doc.version
    render_click(view, "save")
    render_click(view, "save")
    saved = Kitchen.load(scope)
    [{id, food}] = Map.to_list(saved.body["foods"])
    assert food["manual_only"]
    assert saved.body["stock"] == %{"piselli" => 230, id => 350}
    assert saved.body["weeks"] == doc.body["weeks"]
    %{scope: other_scope} = Kitchens.member()
    refute Kitchen.load(other_scope).body["foods"][id]
    view |> form("#portion-#{id}", %{"grams" => "130"}) |> render_submit()
    assert has_element?(view, "#batch-#{id}", "Ne resterebbero 220")
    assert Kitchen.load(scope).version == saved.version
    render_click(view, "withdraw", %{"id" => id})
    render_click(view, "withdraw", %{"id" => id})
    assert Kitchen.load(scope).body["stock"][id] == 220
    view |> element("button[phx-click=restore]") |> render_click()
    assert Kitchen.load(scope).body == saved.body
    view |> element("button[phx-click=undo]") |> render_click()
    assert Kitchen.load(scope).body == doc.body
  end

  test "a stale preview requires rechecking, and cannot overwrite a concurrent stock edit", %{
    scope: scope,
    view: view,
    doc: doc
  } do
    preview(view)
    {:ok, newer} = Kitchen.save(doc, put_in(doc.body, ["stock", "piselli"], 401))
    render_click(view, "save")
    refute has_element?(view, "#preview")
    assert has_element?(view, "[role=alert]", "Scorte cambiate")
    assert Kitchen.load(scope).body == newer.body
  end
end
