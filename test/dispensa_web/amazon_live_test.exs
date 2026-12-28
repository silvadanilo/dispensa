defmodule DispensaWeb.AmazonLiveTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Discovery, Kitchen, Kitchens, Planner, Repo}
  alias Ecto.Adapters.SQL.Sandbox
  @endpoint DispensaWeb.Endpoint

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)

    before =
      Kitchens.ready(:home, fn body ->
        body |> Kitchens.with_menu() |> put_in(["targets", "protein"], 100)
      end)

    %{conn: Kitchens.sign_in(), before: before}
  end

  test "separate outlets, local comparisons and a reversible dismissal", %{
    conn: conn,
    before: before
  } do
    {:ok, view, _} = live(conn, "/prodotti")
    refute has_element?(view, "#amazon-discoveries")
    view |> element("nav[aria-label=Elenchi] a", "Amazon") |> render_click()
    assert has_element?(view, "#pick-B0CH37DV16", "Bistecche")
    assert has_element?(view, "#pick-B0CH37DV16", "15% del tuo obiettivo")
    assert has_element?(view, "#pick-B0CH37DV16", "Valori stimati")
    assert has_element?(view, "#pick-B0CH37DV16", "16,7 g di fibre per 100 g")
    assert has_element?(view, "#pick-B0CH37DV16", "Può contenere: glutine")
    assert has_element?(view, "#pick-B0F4DYTV3S", "Granulare")
    refute has_element?(view, ".amazon-pick:nth-of-type(4)")
    refute has_element?(view, ".amazon-pick", "Lievito")

    view |> form("#negozio-amazon", shop: "Amazon Fresh") |> render_change()
    assert has_element?(view, "#amazon-discoveries", "Nessuna scheda trovata")
    refute has_element?(view, ".amazon-pick")
    view |> form("#negozio-amazon", shop: "Amazon") |> render_change()
    assert Kitchen.load(:home) == before

    view |> element("#pick-B0CH37DV16 [phx-click=amazon-rate]") |> render_click()
    refute has_element?(view, ".amazon-pick", "Bistecche")
    voted = Kitchen.load(:home)
    assert voted.body == put_in(before.body, ["ratings", "amazon-B0CH37DV16"], 1)
    render_click(view, "amazon-rate", %{"asin" => "B0CH37DV16", "vote" => "1"})
    assert Kitchen.load(:home) == voted
    view |> element("nav[aria-label=Elenchi] a", "Esclusi") |> render_click()
    refute has_element?(view, "#negozio-amazon")
    view |> element("[phx-click=amazon-rate]", "Rimuovi il voto") |> render_click()
    assert Kitchen.load(:home).body == before.body
    view |> element("nav[aria-label=Elenchi] a", "Amazon") |> render_click()
    assert has_element?(view, ".amazon-pick", "Bistecche")
  end

  test "an ASIN opens a private draft without estimates, tracking or a guessed barcode", %{
    conn: conn,
    before: before
  } do
    {:ok, view, _} = live(conn, "/prodotti?vista=amazon")

    url =
      "https://www.amazon.it/Energy-Feelings-Lievito-Nutrizionale-in-scaglie/dp/B09NMLP5J2/ref=123?tag=tracking"

    view |> form("#cerca-prodotti", query: url) |> render_change()
    assert_patch(view, "/prodotti?cerca=B09NMLP5J2&vista=amazon")
    refute render(view) =~ "tag=tracking"
    view |> element("[phx-click=amazon-draft]") |> render_click()
    assert has_element?(view, "#nuovo a[href='https://www.amazon.it/dp/B09NMLP5J2']")
    assert has_element?(view, "#nuovo", "46,4")
    refute has_element?(view, "#codice-form")
    assert has_element?(view, "#nuovo input[name=pack][value='1000']")
    assert has_element?(view, "#nuovo input[name=kcal][value='']")
    refute has_element?(view, "#nuovo input[name=barcode][value]")
    render_click(view, "lookup", %{"code" => "12345670"})
    assert Repo.aggregate(Oban.Job, :count) == 0
    assert Kitchen.load(:home) == before

    view
    |> form("#nuovo form.stack", %{
      "name" => "Lievito di prova",
      "kcal" => "310",
      "protein" => "45",
      "carbs" => "20",
      "fat" => "5"
    })
    |> render_submit()

    saved = Kitchen.load(:home)

    assert [
             %{
               "barcode" => nil,
               "manual_only" => true,
               "store" => "Amazon",
               "asin" => "B09NMLP5J2"
             } = food
           ] =
             Map.values(saved.body["foods"])

    assert Map.drop(saved.body, ["foods"]) == Map.drop(before.body, ["foods"])
    refute Planner.suggestible_food?(food["id"], food)
    refute Map.has_key?(Discovery.current().foods, food["id"])
    render_click(view, "close")
    view |> element("[phx-click=amazon-draft]", "Apri la tua scheda") |> render_click()
    assert has_element?(view, "#prodotto", "Lievito di prova")
    assert Kitchen.load(:home) == saved
    view |> element("[phx-click=edit]") |> render_click()
    assert has_element?(view, "#nuovo a", "Scheda del produttore")
    view |> form("#nuovo form.stack", barcode: "4058094300502") |> render_submit()
    assert render(view) =~ "C’è già"
    assert Kitchen.load(:home) == saved
    {:ok, catalog, _} = live(conn, "/prodotti?cerca=B09NMLP5J2")
    assert has_element?(catalog, "section[aria-label=Risultati]", "Lievito di prova")
    refute has_element?(catalog, "#amazon-discoveries")
  end

  test "a conflicting kitchen version keeps the other device's vote", %{
    conn: conn,
    before: before
  } do
    {:ok, view, _} = live(conn, "/prodotti?vista=amazon")
    {:ok, saved} = Kitchen.save(before, put_in(before.body, ["ratings", "chia"], 5))
    view |> element("#pick-B0CH37DV16 [phx-click=amazon-rate]") |> render_click()
    assert render(view) =~ "Dati aggiornati su un altro dispositivo"
    assert Kitchen.load(:home) == saved
  end

  test "settings keep Amazon.it and Fresh separate without replacing meals", %{
    conn: conn,
    before: before
  } do
    {:ok, view, _} = live(conn, "/impostazioni?apri=negozi")

    if has_element?(view, "[phx-click=all-shops]") do
      view |> element("[phx-click=all-shops]") |> render_click()
    end

    view |> element("button[phx-value-name='Amazon Fresh']") |> render_click()
    view |> element("[phx-click=only-shops]") |> render_click()
    saved = Kitchen.load(:home)
    assert "Amazon Fresh" in saved.body["plan"]["stores"]
    refute "Amazon" in saved.body["plan"]["stores"]
    assert saved.body["weeks"] == before.body["weeks"]
    {:ok, products, _} = live(conn, "/prodotti?vista=amazon")
    assert has_element?(products, "#amazon-discoveries", "Granulare")
    refute has_element?(products, ".amazon-pick")
    view |> element("button[phx-value-name=Amazon]", "Amazon.it") |> render_click()
    {:ok, updated, _} = live(conn, "/prodotti?vista=amazon")
    assert has_element?(updated, "#pick-B0F4DYTV3S")
    assert Kitchen.load(:home).body["weeks"] == before.body["weeks"]
  end

  test "a Fresh offer survives an interrupted scan and its comparison stays out of the form", %{
    conn: conn,
    before: before
  } do
    item = %{
      "name" => "Tofu al naturale",
      "ingredients" => "Acqua, soia (41%), cloruro di magnesio",
      "store" => "Amazon Fresh",
      "type" => "tofu",
      "date" => "2026-12-23"
    }

    Repo.insert!(%Kitchen{
      key: "catalog.v1.amazon",
      body: %{"items" => %{"B000000001" => item}, "error" => true}
    })

    {:ok, view, _} = live(conn, "/prodotti?vista=amazon&negozio=Amazon+Fresh")
    assert has_element?(view, "#amazon-discoveries [role=status]", "interrotta")
    assert has_element?(view, ".amazon-pick", "Amazon Fresh")
    assert has_element?(view, ".amazon-pick", "14 g di proteine")
    view |> element(".amazon-pick [phx-click=amazon-draft]") |> render_click()
    assert has_element?(view, "#nuovo [name=store] option[selected]", "Amazon Fresh")

    for field <- ~w(protein fat carbs kcal pack),
        do: assert(has_element?(view, "#nuovo input[name=#{field}][value='']"))

    assert Kitchen.load(:home) == before
  end

  test "a blocked suggestion remains available for manual search only", %{
    conn: conn,
    before: before
  } do
    {:ok, saved} = Kitchen.save(before, put_in(before.body, ["plan", "avoid"], ["soia"]))
    {:ok, view, _} = live(conn, "/prodotti?cerca=bongiovanni")
    assert has_element?(view, "#amazon-discoveries", "Bistecche")
    refute has_element?(view, ".amazon-pick")
    render_click(view, "amazon-draft", %{"asin" => "B09NMLP5J2"})
    refute has_element?(view, "#nuovo")
    render_click(view, "amazon-rate", %{"asin" => "B09NMLP5J2", "vote" => "1"})
    assert Kitchen.load(:home) == saved
  end
end
