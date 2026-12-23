defmodule DispensaWeb.ImportLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Accounts, Discovery, Imports, Kitchen, Repo}
  alias DispensaWeb.Auth
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    holder = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(holder) end)
    pw = Application.fetch_env!(:dispensa, :password)
    conn = post(build_conn(), "/login", %{"password" => pw})

    food =
      Kitchen.catalog("catalog")
      |> Map.values()
      |> Enum.find(&(&1["barcode"] && &1["pack"] && !&1["drained_g"] && &1["unit"] == "g"))

    {:ok, view, _} = live(recycle(conn), "/importa")
    %{conn: conn, view: view, food: food}
  end

  defp sample(food) do
    %{
      "format" => "dispensa.review.v1",
      "sources" => %{"x" => "fake-private-reference"},
      "products" => [
        %{
          "key" => "p",
          "name" => food["name"],
          "brand" => food["brand"],
          "barcode" => food["barcode"],
          "sources" => ["x"]
        }
      ],
      "observations" => [%{"key" => "p", "source" => "x", "visible" => 2, "unit" => "busta"}],
      "receipt" => %{
        "currency" => "EUR",
        "source" => "x",
        "store_hint" => "Aldi",
        "total_cents" => 390,
        "lines" => [
          %{
            "position" => 1,
            "raw" => "TEST ABBR",
            "key" => "p",
            "paid_cents" => 390,
            "packages" => 2,
            "gross_cents" => 425,
            "discount_cents" => 35
          }
        ]
      }
    }
  end

  defp upload(view, doc) do
    file_input(view, "#json-upload", :review, [
      %{name: "review.json", type: "application/json", content: Jason.encode!(doc)}
    ])
    |> render_upload("review.json")
  end

  defp link(view) do
    view |> element("#row-p .imp-summary") |> render_click()
    view |> element("#row-p form[phx-submit=link]") |> render_submit()
  end

  defp body, do: Kitchen.load(:home).body

  test "catalog filters change only the visible rows, even with an empty button value", %{
    view: view,
    food: food
  } do
    original = Kitchen.load(:home)
    missing = %{"key" => "q", "name" => "Zzzqx", "sources" => ["x"]}
    expense = %{"key" => "s", "name" => "Sacchetto", "sources" => ["x"], "expense_only" => true}
    upload(view, update_in(sample(food), ["products"], &(&1 ++ [missing, expense])))

    for {label, expected} <- [
          {"Casi dubbi", ~w(row-q)},
          {"Da identificare", ~w(row-q)},
          {"Da collegare", ~w(row-p row-q)},
          {"Collegati", []},
          {"Solo spesa", ~w(row-s)},
          {"Tutti", ~w(row-p row-q row-s)}
        ] do
      # The browser includes button.value even when the value attribute is absent.
      rows =
        view
        |> element("#links .imp-tabs button", label)
        |> render_click(%{"value" => ""})
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#links .imp-row")
        |> LazyHTML.attribute("id")

      assert rows == expected
      assert has_element?(view, "#links button[aria-pressed=true]", label)
      assert has_element?(view, "#links [role=status]", "Nessun prodotto") == (expected == [])
      refute has_element?(view, "[data-toast=error]")
    end

    assert Kitchen.load(:home) == original
    link(view)
    view |> element("#links .imp-tabs button", "Collegati") |> render_click()
    assert has_element?(view, "#row-p", "Collegato")
    refute has_element?(view, "#row-q")
    refute has_element?(view, "#row-s")
  end

  test "private preview, store confirmation, stock, undo and replay are independent", %{
    view: view,
    food: f
  } do
    original = Kitchen.load(:home)
    doc = sample(f)
    upload(view, doc)
    assert has_element?(view, "#receipt", "3,90")
    assert has_element?(view, "#row-p", "Stesso codice")
    refute render(view) =~ "fake-private-reference"
    assert Kitchen.load(:home) == original
    render_submit(view, "record", %{"store" => "", "date" => ""})
    assert body()["stock"] == %{}

    assert [{_, %{"receipt" => %{"store" => nil, "date" => nil}}}] =
             Map.to_list(Imports.history(body()))

    link(view)
    assert body()["stock"] == %{}
    refute has_element?(view, "#stage option[value=add]")

    render_submit(view, "stage", %{
      "stock" => %{f["id"] => %{"quantity" => "2", "unit" => "pack", "mode" => "count"}}
    })

    assert has_element?(view, "#apply")
    assert body()["stock"] == %{}
    render_submit(view, "apply", %{"confirm" => "yes"})
    assert body()["stock"][f["id"]] == f["pack"] * 2
    assert Map.drop(body(), ["imports", "stock"]) == Map.drop(original.body, ["stock"])
    refute Jason.encode!(body()) =~ "fake-private-reference"
    saved = Kitchen.load(:home)
    render_submit(view, "apply", %{"confirm" => "yes"})
    render_click(view, "reset")
    upload(view, doc)
    refute has_element?(view, "#stage")
    refute has_element?(view, "#record")
    assert Kitchen.load(:home) == saved
    render_click(view, "undo", %{"ref" => hd(Map.keys(Imports.history(body())))})
    assert body()["stock"][f["id"]] == 0
    assert has_element?(view, "#history", "annullato")
  end

  test "invalid references and conflicts never overwrite a newer kitchen", %{view: view, food: f} do
    original = Kitchen.load(:home)
    doc = sample(f)
    upload(view, put_in(doc, ["receipt", "lines", Access.at(0), "key"], "missing"))
    assert has_element?(view, "[data-toast=error]")
    assert Kitchen.load(:home) == original
    upload(view, doc)
    link(view)

    render_submit(view, "stage", %{
      "stock" => %{f["id"] => %{"quantity" => "120", "unit" => "g", "mode" => "count"}}
    })

    before = Kitchen.load(:home)
    {:ok, changed} = Kitchen.save(before, put_in(before.body, ["stock", f["id"]], 300))
    render_submit(view, "apply", %{"confirm" => "yes"})
    assert has_element?(view, "[data-toast=error]", "altro dispositivo")
    refute has_element?(view, "#apply")
    assert has_element?(view, "#stage", "300 g")
    assert changed == Kitchen.load(:home)
  end

  test "untrusted scope and store hints do not authorize a different account", %{
    view: view,
    food: f
  } do
    upload(view, sample(f))

    render_submit(view, "record", %{
      "store" => "Aldi",
      "scope" => "user:1",
      "date" => "2030-01-02"
    })

    view |> element("#row-p .imp-summary") |> render_click()
    render_submit(view, "link", %{"key" => "p", "remember" => "yes", "pack_confirmed" => "yes"})
    assert map_size(Imports.aliases(body())) == 1
    assert redirected_to(get(build_conn(), "/importa")) == "/login"
    {:ok, _, token} = Accounts.invite(:home)

    conn =
      post(build_conn(), "/registrati", %{
        "username" => "separate.user",
        "password" => "password di esempio 321",
        "invite_token" => token
      })

    assert {:ok, scope} = Auth.kitchen(Plug.Conn.get_session(conn))
    {:ok, other, html} = live(recycle(conn), "/importa")
    refute html =~ "TEST ABBR"
    refute has_element?(other, "#history")
    render_click(other, "undo", %{"ref" => hd(Map.keys(Imports.history(body())))})
    assert Imports.history(Kitchen.load(scope).body) == %{}
    assert Imports.aliases(Kitchen.load(scope).body) == %{}
    assert Kitchen.load(scope).body["stock"] == %{}
    assert Discovery.snapshot().foods[f["id"]] == f
  end

  test "editable OCR checks totals, then permits a distinct new delivery", %{view: view} do
    render_submit(view, "analyze", %{"text" => "2x Pasta 4,25\nSCONTO -0,25\nTOTALE 4,05"})
    assert has_element?(view, "#record button[disabled]")
    assert has_element?(view, "#receipt", "differenza è di 0,05 €")
    refute has_element?(view, "#links")
    refute has_element?(view, "#inventory")
    refute has_element?(view, ".imp-totals")
    render_submit(view, "record", %{"store" => "", "date" => ""})
    assert Imports.history(body()) == %{}
    render_click(view, "correct")
    render_submit(view, "analyze", %{"text" => "2x Pasta 4,25\nSCONTO -0,25\nTOTALE 4,00"})
    render_change(view, "receipt", %{"store" => "Lidl", "date" => "", "new" => "yes"})
    render_submit(view, "record", %{"store" => "Lidl", "date" => ""})
    assert has_element?(view, "#history", "4,00")
    assert body()["stock"] == %{}
    assert body()["weeks"] == %{}
  end

  test "receipt checks update as the user edits, with grouped counts and original rows", %{
    view: view
  } do
    text = "PANE INTEGRALE 2,10\nPANE INTEGRALE 2,10"
    render_change(view, "text", %{"text" => text})
    assert has_element?(view, "#receipt-check.imp-alert", "Manca il totale")
    render_change(view, "text", %{"text" => text <> "\nTOTALE 4,12"})
    assert has_element?(view, "#receipt-check.imp-alert", "0,08 €")
    text = text <> "\nTOTALE 4,20"
    render_change(view, "text", %{"text" => text})
    assert has_element?(view, "#receipt-check.imp-check", "Il totale coincide")
    render_submit(view, "analyze", %{"text" => text})
    assert has_element?(view, "#row-p1", "2 × 2,10 € = 4,20 €")
    refute has_element?(view, "#row-p2")
    render_click(view, "pick", %{"key" => "p1"})
    assert has_element?(view, "#row-p1 details", "2 righe raggruppate")
    assert Imports.history(body()) == %{}
    assert body()["stock"] == %{}
  end

  test "purchase date goes to the editable preview and history, without duplicating a scan", %{
    view: view
  } do
    text = "Lidl Italia S.r.l.\nAVENA 4% 1,30\nTOTALE 1,30\nLidl Pay 1,30\n06-03-2031 10:25"
    render_change(view, "text", %{"text" => text})
    assert has_element?(view, "#detected-date", "06/03/2031")
    render_submit(view, "analyze", %{"text" => text})
    assert has_element?(view, "#receipt-details input[name=date][value='2031-03-06']")
    assert has_element?(view, "#record input[name=date][value='2031-03-06']")
    assert Imports.history(body()) == %{}

    view |> form("#receipt-details", %{"date" => "2031-03-07"}) |> render_change()
    assert has_element?(view, "#record input[name=date][value='2031-03-07']")
    view |> form("#record") |> render_submit()
    assert [{_, %{"receipt" => %{"date" => "2031-03-07"}}}] = Map.to_list(Imports.history(body()))

    render_click(view, "reset")
    render_submit(view, "analyze", %{"text" => text})
    assert has_element?(view, "#receipt", "Spesa già registrata")
    assert map_size(Imports.history(body())) == 1
  end

  test "same GTIN stays addressable for old diary entries, but appears only once for linking", %{
    food: f
  } do
    other = f |> Map.put("id", "old-runtime") |> Map.put("discovered", true)

    Repo.insert!(%Kitchen{
      key: "catalog.v1.barcode",
      body: %{"added" => %{"old-runtime" => other}}
    })

    foods = Discovery.snapshot().foods
    assert foods["old-runtime"]["duplicate_of"] == f["id"]
    personal = Map.put(f, "id", "my-local")
    merged = Discovery.for_kitchen(foods, %{"foods" => %{"my-local" => personal}})

    assert Enum.count(merged, fn {_, food} ->
             food["barcode"] == f["barcode"] and is_nil(food["duplicate_of"])
           end) == 1

    assert merged["my-local"] == personal
  end

  test "undated recorded receipts accept a later date and saved aliases can be forgotten", %{
    view: view,
    food: f
  } do
    render_submit(view, "analyze", %{"text" => "Lidl Italia S.r.l.\nAVENA 4% 1,30\nTOTALE 1,30"})
    view |> form("#record") |> render_submit()
    assert has_element?(view, "#save-date")
    view |> form("#save-date", %{"date" => "2026-12-20"}) |> render_submit()
    refute has_element?(view, "#save-date")
    assert [{_, %{"receipt" => %{"date" => "2026-12-20"}}}] = Map.to_list(Imports.history(body()))

    view |> element("#row-p1 .imp-summary") |> render_click()
    render_click(view, "choose", %{"id" => f["id"]})
    render_submit(view, "link", %{"key" => "p1", "remember" => "yes"})
    assert map_size(Imports.aliases(body())) == 1
    assert has_element?(view, "#saved-aliases")
    view |> element("#saved-aliases button[phx-click=forget-alias]") |> render_click()
    assert Imports.aliases(body()) == %{}
    refute has_element?(view, "#saved-aliases")
  end
end
