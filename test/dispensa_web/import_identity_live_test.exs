defmodule DispensaWeb.ImportIdentityLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Imports, Kitchen, Repo}
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint
  @juice "Lidl Italia S.r.l.\nARANCIATA ZERO ZUCCH 0,75\nCoupon Lidl Points -0,30\nTOTALE 0,45"
  @sample "Lidl Italia S.r.l.\nCREMA FANTASIA PROVA 1,70\nTOTALE 1,70"
  @ean "4006381333931"
  @raw "raw-" <> @ean

  setup context do
    holder = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(holder) end)

    # Use a synthetic candidate: real index entries can move into the catalogue.
    if context[:index_only] do
      candidate = %{
        "barcode" => @ean,
        "name" => context[:candidate_name] || "Crema Fantasia Prova",
        "brand" => "Prova",
        "store" => "Lidl",
        "source" => "https://example.test/crema"
      }

      Repo.insert!(%Kitchen{key: "catalog.v1.index", body: %{"entries" => %{@ean => candidate}}})
    end

    conn =
      post(build_conn(), "/login", %{"password" => Application.fetch_env!(:dispensa, :password)})

    {:ok, view, _} = live(recycle(conn), "/importa")
    %{view: view, conn: conn}
  end

  defp body, do: Kitchen.load(:home).body
  defp analyze(view, text), do: render_submit(view, "analyze", %{"text" => text})
  defp pick(view), do: view |> element("#row-p1 .imp-summary") |> render_click()

  defp link(view),
    do: view |> form("#row-p1 form[phx-submit=link-identity]", remember: "yes") |> render_submit()

  test "a bakery product with possible traces is ready only on stock confirmation", %{view: v} do
    analyze(v, "Lidl Italia S.r.l.\nPANE PITA 1,00\nTOTALE 1,00")
    assert has_element?(v, "#row-p1 .imp-summary", "Lidl Pane pita")
    refute has_element?(v, "#row-p1", "Solo scontrino")
    assert has_element?(v, "#pack-p1 input[checked]")
    assert has_element?(v, "#pack-p1", "1 × 160 g")
    assert has_element?(v, "#pack-p1", "Peso indicativo")
    assert Imports.history(body()) == %{}
    assert body()["stock"] == %{}

    [token] =
      render(v)
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#record input[name=batch_token]")
      |> LazyHTML.attribute("value")

    render_submit(v, "record", %{
      "action" => "batch",
      "store" => "Lidl",
      "keys" => ["p1"],
      "batch_token" => token,
      "date" => ""
    })

    assert [{_, item}] = Map.to_list(Imports.history(body()))
    assert item["links"]["p1"] == "ld-pane-pita"
    assert body()["stock"]["ld-pane-pita"] == 160
    assert body()["foods"] == %{}
    refute has_element?(v, "#pack-p1")
  end

  test "a source without an EAN can be linked before the label and completed privately later", %{
    view: v,
    conn: c
  } do
    analyze(v, @juice)
    assert has_element?(v, "#row-p1", "Freeway")
    assert has_element?(v, "#row-p1", "Scheda da completare")
    pick(v)
    assert Imports.history(body()) == %{}
    link(v)
    assert has_element?(v, "#row-p1", "Collegato a Aranciata")
    assert [{ref, entry}] = Map.to_list(Imports.history(body()))
    assert entry["receipt"]["total_cents"] == 45
    assert entry["receipt"]["store"] == "Lidl"
    assert "raw-local-" <> _ = entry["links"]["p1"]
    assert entry["price_basis"]["p1"] == nil
    assert body()["foods"] == %{}
    assert body()["stock"] == %{}
    refute has_element?(v, "#inventory")
    refute has_element?(v, "#quick-stock")

    {:ok, next, _} = live(recycle(c), "/importa")
    render_click(next, "resume", %{"ref" => ref})
    pick(next)
    next |> element("#row-p1 [phx-click=draft]") |> render_click()
    refute has_element?(next, "#personal input[name=kcal][value]")

    next
    |> form("#personal", confirmed: "yes", kcal: "5", carbs: "1", protein: "0", fat: "0")
    |> render_submit()

    assert [{id, food}] = Map.to_list(body()["foods"])
    assert food["kcal"] == 5
    assert food["pack"] == 1500
    assert Imports.aliases(body())["lidl:aranciata zero zucch"] == id
    assert Imports.entry(body(), ref)["links"]["p1"] == id
    assert map_size(Imports.history(body())) == 1
    assert body()["stock"] == %{}
    assert has_element?(next, "#inventory")
    refute has_element?(next, "#row-p1", "Scheda da completare")
  end

  test "a recovered product can be linked to the catalogue without writing to stock", %{view: v} do
    analyze(v, "Lidl Italia S.r.l.\nVEGAN SALAD CREAM 1,70\nTOTALE 1,70")
    pick(v)
    assert has_element?(v, "#link-p1-off-4056489456285")
    refute has_element?(v, "#identity-p1-raw-4056489456285")
    assert Imports.history(body()) == %{}
    v |> form("#link-p1-off-4056489456285") |> render_submit()
    assert [{_, item}] = Map.to_list(Imports.history(body()))
    assert item["links"]["p1"] == "off-4056489456285"
    assert body()["stock"] == %{}
  end

  test "a can without a yield requires the actual drained weight", %{view: v} do
    analyze(v, "CECI IN LATTINA 1,70\nTOTALE 1,70")
    pick(v)
    v |> form("#pack-code-p1", ean: "8019730009469") |> render_submit()
    v |> form("#link-p1-off-8019730009469") |> render_submit()
    assert has_element?(v, "#inventory", "grammi sgocciolati")
    refute has_element?(v, "#inventory option[value=pack]")
    refute has_element?(v, "#quick-stock")
    assert body()["stock"] == %{}
  end

  @tag :index_only
  test "a store alias survives a second purchase and an exact EAN upgrade without stock or repricing",
       %{view: v, conn: c} do
    analyze(v, @sample)
    pick(v)
    link(v)
    assert [{ref, entry}] = Map.to_list(Imports.history(body()))
    assert entry["links"]["p1"] == @raw
    assert Imports.aliases(body())["lidl:crema fantasia prova"] == @raw
    render_click(v, "reset")
    second = String.replace(@sample, "1,70", "1,80")
    analyze(v, second)
    assert has_element?(v, "#row-p1", "Abbreviazione nota")
    refute has_element?(v, "#quick-stock")
    render_change(v, "receipt", %{"store" => "Tigros", "date" => ""})
    refute has_element?(v, "#row-p1", "Abbreviazione nota")
    render_change(v, "receipt", %{"store" => "Lidl", "date" => ""})
    render_submit(v, "record", %{"distinct" => "yes"})
    assert map_size(Imports.history(body())) == 2
    assert Enum.all?(Imports.history(body()), fn {_, item} -> item["links"]["p1"] == @raw end)

    # A subsequent public discovery supplies only the exact matching barcode.
    food = %{
      "id" => "off-" <> @ean,
      "name" => "Crema Fantasia Prova",
      "brand" => "Prova",
      "store" => "Lidl",
      "unit" => "g",
      "pack" => 150,
      "barcode" => @ean,
      "kcal" => 200,
      "carbs" => 20,
      "protein" => 5,
      "fat" => 11
    }

    Repo.insert!(%Kitchen{key: "catalog.v1.barcode", body: %{"added" => %{food["id"] => food}}})
    {:ok, next, _} = live(recycle(c), "/importa")
    render_click(next, "resume", %{"ref" => ref})
    assert has_element?(next, "#row-p1", "Collegato a Crema Fantasia Prova")
    assert has_element?(next, "#inventory")
    refute has_element?(next, "#row-p1", "Scheda da completare")
    assert Imports.entry(body(), ref) == entry
    assert body()["stock"] == %{}
    assert body()["foods"] == %{}
    render_click(next, "reset")
    analyze(next, String.replace(@sample, "1,70", "1,90"))
    assert has_element?(next, "#row-p1", "Abbreviazione nota")
  end

  @tag :index_only
  test "manual search works on unknown names and rejects a stale or foreign selection", %{view: v} do
    analyze(v, String.replace(@sample, "CREMA FANTASIA PROVA", "SIGLA XYZ"))
    pick(v)
    v |> form("#find-p1", q: @ean) |> render_change()
    v |> element("[phx-click=choose-identity][phx-value-id='#{@raw}']") |> render_click()
    assert has_element?(v, "#identity-p1-#{@raw}")
    render_change(v, "receipt", %{"store" => "Tigros", "date" => ""})
    render_submit(v, "link-identity", %{"identity" => @raw, "key" => "p1", "token" => "old"})
    pick(v)
    v |> form("#find-p1", q: @ean) |> render_change()
    refute has_element?(v, "[phx-click=choose-identity][phx-value-id='#{@raw}']")
    assert Imports.history(body()) == %{}
    assert Imports.aliases(body()) == %{}
  end

  @tag :index_only
  test "a known barcode works locally even when the receipt description does not match", %{
    view: v
  } do
    analyze(v, String.replace(@sample, "CREMA FANTASIA PROVA", "SIGLA XYZ"))
    pick(v)
    v |> form("#pack-code-p1", ean: @ean) |> render_submit()
    assert has_element?(v, "#identity-p1-#{@raw}")

    assert has_element?(
             v,
             "#row-p1 [phx-click=choose-identity][aria-pressed=true]",
             "Crema Fantasia Prova"
           )

    assert Imports.history(body()) == %{}
    v |> form("#identity-p1-#{@raw}") |> render_submit()
    assert [{_, item}] = Map.to_list(Imports.history(body()))
    assert item["links"]["p1"] == @raw
    assert Imports.aliases(body()) == %{}
    assert body()["stock"] == %{}
  end

  @tag index_only: true, candidate_name: "Tofu Bio Naturale"
  test "raw alternatives require an explicit choice before selecting a nutritional variant", %{
    view: v
  } do
    analyze(v, String.replace(@sample, "CREMA FANTASIA PROVA", "TOFU BIO NATURALE"))
    assert has_element?(v, "#variant-p1", "Confronta anche le schede da completare")
    refute has_element?(v, "#pack-p1")
    pick(v)
    assert has_element?(v, "#row-p1 [phx-click=choose-identity]")
    refute has_element?(v, "#row-p1 form[phx-submit=link-identity]")
    assert Imports.history(body()) == %{}
  end
end
