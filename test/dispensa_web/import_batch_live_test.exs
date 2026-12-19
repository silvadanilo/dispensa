defmodule DispensaWeb.ImportBatchLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Accounts, Imports, Kitchen, Repo}
  alias DispensaWeb.Auth
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  @receipt """
  FIOCCHI FARRO LUMERIA 2,12
  SHOPPER BIO 0,07
  FIOCCHI FARRO LUMERIA 2,12
  SCONTO -0,20
  2x SUCCO MELA LUMERIA 4,68
  TOTALE 8,79
  """
  @cereal %{
    "id" => "cereal",
    "name" => "Fiocchi di farro",
    "ingredients" => "Farro",
    "brand" => "Lumeria",
    "store" => "Coop",
    "unit" => "g",
    "pack" => 350
  }
  @juice %{
    "id" => "juice",
    "name" => "Succo di mela",
    "ingredients" => "Mela",
    "brand" => "Lumeria",
    "store" => "Coop",
    "unit" => "ml",
    "pack" => 200
  }
  @details %{"store" => "Coop", "date" => "2030-10-15"}
  @first "#record #quick-stock input[name='keys[]'][value='p1']"
  @second "#record #quick-stock input[name='keys[]'][value='p2']"

  setup do
    holder = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(holder) end)

    Repo.insert!(%Kitchen{
      key: "catalog.v1.barcode",
      body: %{"added" => %{"cereal" => @cereal, "juice" => @juice}}
    })

    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    initial = Kitchen.load(:home)
    {:ok, before} = Kitchen.save(initial, put_in(initial.body, ["stock", "cereal"], 45))
    {:ok, view, _} = live(recycle(conn), "/importa")
    render_submit(view, "analyze", %{"text" => @receipt})
    render_change(view, "receipt", @details)
    %{view: view, conn: conn, before: before}
  end

  defp body, do: Kitchen.load(:home).body

  defp batch(view, keys) do
    [token] =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#record input[name=batch_token]")
      |> LazyHTML.attribute("value")

    assert token != ""
    Map.merge(@details, %{"action" => "batch", "batch_token" => token, "keys" => keys})
  end

  defp recorded(view) do
    render_submit(view, "record", @details)
    [{ref, item}] = Map.to_list(Imports.history(body()))
    {ref, item}
  end

  test "one confirmation adds precomputed counts to existing stock and rejects a double submit",
       %{view: view, before: before} do
    assert has_element?(view, @first <> "[checked]")
    assert has_element?(view, @second <> "[checked]")
    assert has_element?(view, "#record button[name=action][value=batch]")
    assert Kitchen.load(:home) == before
    params = batch(view, ["p1", "p2"])
    render_submit(view, "record", params)
    saved = Kitchen.load(:home)
    assert saved.version == before.version + 1
    assert saved.body["stock"] == %{"cereal" => 745, "juice" => 400}
    [{_, item}] = Map.to_list(Imports.history(saved.body))
    assert item["links"] == %{"p1" => "cereal", "p2" => "juice"}
    assert item["receipt"]["total_cents"] == 879
    assert length(item["receipt"]["lines"]) == 4
    assert item["changes"]["cereal"]["delta"] == 700
    assert has_element?(view, "#stock-result a[href='/?tab=pantry']")
    refute has_element?(view, "#quick-stock")
    render_submit(view, "record", params)
    assert Kitchen.load(:home) == saved
  end

  test "the form submits only the checked products and retains the others for later",
       %{view: view} do
    render_change(view, "receipt", batch(view, ["p2"]))
    refute has_element?(view, @first <> "[checked]")
    assert has_element?(view, @second <> "[checked]")

    view
    |> form("#record")
    |> put_submitter("#record button[name=action][value=batch]")
    |> render_submit()

    assert body()["stock"] == %{"cereal" => 45, "juice" => 400}
    assert has_element?(view, @first)
    refute has_element?(view, @second)
  end

  test "an old history-only purchase can be completed in stages under the same reference",
       %{view: view, conn: conn, before: before} do
    {ref, original} = recorded(view)
    assert body()["stock"] == before.body["stock"]
    # Simulate the original release, which saved no scan marker.
    saved = Kitchen.load(:home)

    {:ok, _} =
      Kitchen.save(
        saved,
        update_in(saved.body, ["imports", ref], &Map.delete(&1, "receipt_scan"))
      )

    {:ok, restored, _} = live(recycle(conn), "/importa")
    assert has_element?(restored, "#history [phx-click=resume]")
    restored |> element("#latest-receipt [phx-click=resume]") |> render_click()
    assert has_element?(restored, @first)
    params = batch(restored, ["p1"])
    render_submit(restored, "record", params)
    assert body()["stock"] == %{"cereal" => 745}
    render_click(restored, "reset")
    render_click(restored, "resume", %{"ref" => ref})
    refute has_element?(restored, @first)
    assert has_element?(restored, @second)
    render_submit(restored, "record", batch(restored, ["p2"]))
    assert body()["stock"] == %{"cereal" => 745, "juice" => 400}
    assert [{^ref, item}] = Map.to_list(Imports.history(body()))
    assert item["receipt"] == original["receipt"]
    render_click(restored, "undo", %{"ref" => ref})
    assert body()["stock"]["cereal"] == 45
    assert body()["stock"]["juice"] == 0
    assert Imports.entry(body(), ref)["receipt"] == original["receipt"]
  end

  test "expense-only persists across reopening and cannot be bypassed with a submitted key",
       %{view: view, before: before} do
    render_click(view, "expense", %{"key" => "p1"})
    refute has_element?(view, @first)
    assert Kitchen.load(:home) == before
    {ref, original} = recorded(view)
    assert original["expense_only"]["p1"]
    render_click(view, "reset")
    render_click(view, "resume", %{"ref" => ref})
    refute has_element?(view, @first)
    saved = Kitchen.load(:home)
    render_submit(view, "record", batch(view, ["p1", "p2"]))
    assert Kitchen.load(:home) == saved
    render_click(view, "expense", %{"key" => "p1"})
    assert has_element?(view, @first)
    refute Imports.entry(body(), ref)["expense_only"]["p1"]
    assert Imports.entry(body(), ref)["receipt"] == original["receipt"]
    assert body()["stock"] == before.body["stock"]
  end

  test "a stale confirmation cannot overwrite a change from another device", %{
    view: view,
    before: before
  } do
    params = batch(view, ["p1"])
    {:ok, other} = Kitchen.save(before, put_in(before.body, ["stock", "cereal"], 80))
    assert render_submit(view, "record", params) =~ "altro dispositivo"
    assert Kitchen.load(:home) == other
    render_submit(view, "record", params)
    assert Kitchen.load(:home) == other
    assert Imports.history(body()) == %{}
  end

  test "another account cannot reopen the receipt or reuse its confirmation", %{view: view} do
    params = batch(view, ["p1"])
    {ref, _} = recorded(view)
    owner = Kitchen.load(:home)
    {:ok, _, token} = Accounts.invite(:home)

    conn =
      post(build_conn(), "/registrati", %{
        "username" => "second.batch",
        "password" => "password di esempio 456",
        "invite_token" => token
      })

    assert {:ok, scope} = Auth.kitchen(Plug.Conn.get_session(conn))
    {:ok, other, _} = live(recycle(conn), "/importa")
    initial = Kitchen.load(scope)
    render_click(other, "resume", %{"ref" => ref, "scope" => "home"})
    refute has_element?(other, "#preview")
    refute render(other) =~ "LUMERIA"
    render_submit(other, "record", params)
    assert Kitchen.load(scope) == initial
    assert Kitchen.load(:home) == owner
  end
end
