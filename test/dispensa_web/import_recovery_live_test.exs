defmodule DispensaWeb.ImportRecoveryLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Imports, Kitchen, Repo}
  alias Dispensa.Imports.Recovery
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint
  @sample "Lidl Italia S.r.l.\nLIMONATA ZERO 1,70\nTOTALE 1,70"
  @code "4006381333931"

  defmodule Provider do
    def search(shop, words) do
      send(Application.fetch_env!(:dispensa, :recovery_test), {:lookup, self(), shop, words})

      receive do
        {:reply, resp} -> resp
      after
        2000 -> {:error, :unavailable}
      end
    end
  end

  setup do
    holder = Sandbox.start_owner!(Repo, shared: true)
    Application.put_env(:dispensa, Recovery, Provider)
    Application.put_env(:dispensa, :recovery_test, self())

    on_exit(fn ->
      Application.delete_env(:dispensa, Recovery)
      Application.delete_env(:dispensa, :recovery_test)
      Sandbox.stop_owner(holder)
    end)

    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    {:ok, view, _} = live(recycle(conn), "/importa")
    %{view: view, conn: conn}
  end

  defp analyze(view, text \\ @sample), do: render_submit(view, "analyze", %{"text" => text})
  defp toggle(view), do: view |> element("#receipt-online") |> render_click()

  defp draft do
    %{
      "barcode" => @code,
      "name" => "Limonata zero",
      "brand" => "Esempio",
      "store" => "Lidl",
      "kcal" => 10,
      "fat" => 0,
      "carbs" => 2,
      "protein" => 0,
      "unit" => "ml",
      "pack" => 500,
      "ingredients" => "Acqua, limone",
      "source" => "https://it.openfoodfacts.org/product/" <> @code
    }
  end

  test "online search needs opt-in once, can be switched off and does not change stock", %{
    view: v,
    conn: c
  } do
    analyze(v)
    assert has_element?(v, "#recovery-summary", "1 prodotto da identificare")
    refute_received {:lookup, _, _, _}
    toggle(v)
    assert_receive {:lookup, pid, "Lidl", ["limonata", "zero"]}, 1500
    send(pid, {:reply, {:ok, [draft()]}})
    assert render_async(v) =~ "1 bozza da controllare"
    assert Kitchen.load(:home).body["stock"] == %{}
    assert Imports.history(Kitchen.load(:home).body) == %{}
    assert Kitchen.load(:home).body["foods"] == %{}
    {:ok, next, _} = live(recycle(c), "/importa")
    assert has_element?(next, "#receipt-online[aria-checked=true]")
    analyze(next)
    assert_receive {:lookup, worker, "Lidl", ["limonata", "zero"]}, 1500
    toggle(next)
    send(worker, {:reply, {:ok, [draft()]}})
    refute render_async(next) =~ "1 bozza da controllare"
    assert Kitchen.load(:home).body["receipt_search"] == false
  end

  test "a draft is private, editable and can remember the store label without affecting quantities",
       %{view: v} do
    toggle(v)
    analyze(v)
    assert_receive {:lookup, pid, "Lidl", ["limonata", "zero"]}, 1500
    send(pid, {:reply, {:ok, [draft()]}})
    render_async(v)
    v |> element("[phx-click=show-missing]") |> render_click()
    v |> element("#row-p1 [phx-click=draft]") |> render_click()
    assert has_element?(v, "#personal input[name=pack][value='500']")
    assert has_element?(v, "#personal", @code)
    v |> form("#personal", confirmed: "yes", remember: "yes") |> render_submit()
    assert has_element?(v, "[data-toast=info]", "Scheda privata collegata")
    body = Kitchen.load(:home).body
    assert %{"lidl:limonata zero" => id} = Imports.aliases(body)
    assert body["foods"][id]["barcode"] == @code
    assert body["foods"][id]["manual_only"]
    assert body["stock"] == %{}
    render_click(v, "reset")
    analyze(v, String.replace(@sample, "1,70", "1,80"))
    assert has_element?(v, "#row-p1", "Abbreviazione nota")
    refute_received {:lookup, _, _, _}
  end

  test "a renamed private draft without GTIN cannot be recreated from the same OFF page", %{
    view: v
  } do
    toggle(v)

    sample = %{
      draft()
      | "barcode" => nil,
        "source" => "https://it.openfoodfacts.org/product/1234567890123456789012"
    }

    analyze(v)
    assert_receive {:lookup, pid, "Lidl", _}, 1500
    send(pid, {:reply, {:ok, [sample]}})
    render_async(v)
    v |> element("#row-p1 .imp-summary") |> render_click()
    v |> element("#row-p1 [phx-click=draft]") |> render_click()
    v |> form("#personal", name: "Bibita al limone", confirmed: "yes") |> render_submit()
    assert map_size(Kitchen.load(:home).body["foods"]) == 1
    render_click(v, "reset")
    analyze(v, String.replace(@sample, "1,70", "1,90"))
    assert_receive {:lookup, pid, "Lidl", _}, 1500
    send(pid, {:reply, {:ok, [sample]}})
    refute render_async(v) =~ "1 bozza da controllare"
    assert Kitchen.load(:home).body["stock"] == %{}
  end

  test "shop changes discard old results, wrong shop can't supply a draft", %{view: v} do
    toggle(v)
    analyze(v)
    assert_receive {:lookup, pid, "Lidl", _}, 1500
    render_change(v, "receipt", %{"date" => "", "store" => "Tigros"})
    send(pid, {:reply, {:ok, [draft()]}})
    assert_receive {:lookup, worker, "Tigros", _}, 1500
    send(worker, {:reply, {:ok, [draft()]}})
    refute render_async(v) =~ "1 bozza da controllare"
    v |> element("#row-p1 .imp-summary") |> render_click()
    assert has_element?(v, "#row-p1", "Nessuna corrispondenza sicura per Tigros")
  end

  test "a bad total, blank store or known SKU never starts a search", %{view: v} do
    toggle(v)
    analyze(v, String.replace(@sample, "TOTALE 1,70", "TOTALE 2,50"))
    refute has_element?(v, "#recovery-summary")
    render_click(v, "reset")
    analyze(v, "LIMONATA ZERO 1,70\nTOTALE 1,70")
    refute has_element?(v, "#recovery-summary")
    render_click(v, "reset")
    analyze(v, String.replace(@sample, "LIMONATA ZERO", "TOFU BIO AFFUMICATO"))
    refute has_element?(v, "#recovery-summary")
    refute_received {:lookup, _, _, _}
  end

  test "known package barcode selects the exact existing product and never silently links it", %{
    view: v
  } do
    analyze(v)
    v |> element("#row-p1 .imp-summary") |> render_click()
    v |> form("#pack-code-p1", ean: "123") |> render_submit()
    assert render(v) =~ "Controlla le cifre"
    v |> form("#pack-code-p1", ean: "4056489068211") |> render_submit()
    assert has_element?(v, "#link-p1-tofu-affumicato")
    assert has_element?(v, "#row-p1 .imp-option.active", "Tofu affumicato")
    assert Imports.history(Kitchen.load(:home).body) == %{}
  end

  test "missing data stay empty and editable even if the search service is paused", %{view: v} do
    toggle(v)
    analyze(v, String.replace(@sample, "LIMONATA ZERO", "ARANCIATA ZERO ZUCCH"))
    assert_receive {:lookup, pid, "Lidl", ["aranciata", "zero"]}, 1500
    send(pid, {:reply, {:error, :rate_limit}})
    assert render_async(v) =~ "in pausa"
    v |> element("#row-p1 .imp-summary") |> render_click()
    v |> element("#row-p1 [phx-click=draft]") |> render_click()
    assert has_element?(v, "#personal input[name=pack][value='1500']")
    refute has_element?(v, "#personal input[name=kcal][value]")
  end

  test "unknown words stay local until the shopper submits a new name", %{view: v} do
    toggle(v)
    analyze(v, String.replace(@sample, "LIMONATA ZERO", "ZZZ XYZ XX"))
    refute_received {:lookup, _, _, _}
    v |> element("#row-p1 .imp-summary") |> render_click()
    v |> form("#find-p1", q: "Limonata") |> render_change()
    refute_received {:lookup, _, _, _}
    v |> element("#row-p1 [phx-click=search-name]") |> render_click()
    assert_receive {:lookup, pid, "Lidl", ["limonata"]}, 1500
    send(pid, {:reply, {:ok, [draft()]}})
    assert render_async(v) =~ "1 bozza da controllare"
  end

  test "a second device can revoke search before a new analysis", %{view: v, conn: c} do
    toggle(v)
    {:ok, other, _} = live(recycle(c), "/importa")
    toggle(other)
    analyze(v)
    render_async(v)
    refute_received {:lookup, _, _, _}
  end
end
