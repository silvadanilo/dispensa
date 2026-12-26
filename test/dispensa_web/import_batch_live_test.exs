defmodule DispensaWeb.ImportBatchLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  alias Dispensa.{Discovery, Imports, Kitchen, Kitchens}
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
  @can %{
    "id" => "can-lumeria",
    "name" => "Borlotti in lattina, sgocciolati",
    "brand" => "Lumeria",
    "ingredients" => "Fagioli, acqua, sale",
    "store" => "Lidl",
    "unit" => "g",
    "pack" => 210
  }
  @first "#record #quick-stock input[name='keys[]'][value='p1']"
  @second "#record #quick-stock input[name='keys[]'][value='p2']"

  setup do
    %{conn: conn, scope: scope} = Kitchens.isolated_live()

    plain =
      Map.merge(@cereal, %{
        "id" => "plain",
        "name" => "Spirali di farro",
        "manual_only" => true,
        "requires_cooking" => true,
        "label_instructions" => "Cuocere prima di consumare."
      })

    pepper = %{plain | "id" => "pepper", "name" => "Spirali di farro al pepe"}

    foods = Map.new([@cereal, @juice, plain, pepper, @can], &{&1["id"], &1})
    Mimic.verify_on_exit!()

    Mimic.stub(Discovery, :snapshot, fn ->
      %{foods: foods, candidates: %{}, status: %{}, enrichment: %{}, amazon: []}
    end)

    initial = Kitchen.load(scope)
    {:ok, before} = Kitchen.save(initial, put_in(initial.body, ["stock", "cereal"], 45))
    %{view: open(conn), conn: conn, before: before, scope: scope}
  end

  defp open(conn) do
    {:ok, view, _} = live(conn, "/importa")
    # Both the static and the connected mount must see this test's catalogue.
    assert length(Mimic.calls(Discovery, :snapshot, 0)) >= 2
    Mimic.allow(Discovery, self(), view.pid)
    view
  end

  defp review_receipt(view) do
    render_submit(view, "analyze", %{"text" => @receipt})
    render_change(view, "receipt", @details)
  end

  defp body(scope), do: Kitchen.load(scope).body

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

  defp recorded(scope, view) do
    render_submit(view, "record", @details)
    [{ref, item}] = Map.to_list(Imports.history(body(scope)))
    {ref, item}
  end

  defp review_variants(view) do
    render_submit(view, "analyze", %{
      "text" => "2x SPIRALI FARRO LUMERIA 3,30\nSUCCO MELA LUMERIA 2,10\nTOTALE 5,40"
    })

    render_change(view, "receipt", @details)
  end

  defp link_pepper(view) do
    view |> element("#row-p1 .imp-summary") |> render_click()
    view |> element("#row-p1 [phx-click=choose][phx-value-id=pepper]") |> render_click()
    view |> form("#link-p1-pepper") |> render_submit()
  end

  @beans "FAGIOLI BORLOTTI BIO 2,35\nTOTALE 2,35"
  @digital "Lidl Italia S.r.l.\n" <> @beans

  test "the recognised store is editable and an ingredient suggestion must be chosen", %{
    scope: scope,
    view: view
  } do
    render_change(view, "text", %{"text" => @digital})
    assert has_element?(view, "#detected-store", "Lidl")
    render_submit(view, "analyze", %{"text" => @digital})
    assert has_element?(view, "#receipt-details option[value=Lidl][selected]")
    assert has_element?(view, "#variant-p1", "210 g")
    refute has_element?(view, "#pack-p1")
    refute has_element?(view, "#record button[value=batch]")
    assert Imports.history(body(scope)) == %{}
    view |> element("#variant-p1 [phx-value-id=can-lumeria]") |> render_click()
    assert has_element?(view, "#pack-p1", "210 g")
    view |> form("#record") |> put_submitter("#record button[value=batch]") |> render_submit()
    assert body(scope)["stock"]["can-lumeria"] == 210
    assert [{_, %{"receipt" => %{"store" => "Lidl"}}}] = Map.to_list(Imports.history(body(scope)))
    render_click(view, "reset")
    render_submit(view, "analyze", %{"text" => @beans})
    assert has_element?(view, "#receipt", "Spesa già registrata")
    refute has_element?(view, "#variant-p1")
    refute has_element?(view, "#pack-p1")
  end

  test "remembering a chosen can is optional and proposes it only on a later receipt", %{
    scope: scope,
    view: view
  } do
    render_submit(view, "analyze", %{"text" => @digital})
    refute has_element?(view, "#variant-p1 input[type=checkbox]")
    view |> element("#variant-p1 [phx-value-id=can-lumeria]") |> render_click()
    assert has_element?(view, "#variant-p1 label", "prossimi scontrini Lidl")
    refute has_element?(view, "#remember-p1-can-lumeria[checked]")
    view |> form("#record", remember: %{p1: "can-lumeria"}) |> render_change()
    assert has_element?(view, "#remember-p1-can-lumeria[checked]")
    assert Imports.aliases(body(scope)) == %{}
    view |> form("#record") |> put_submitter("#record button[value=batch]") |> render_submit()
    assert Imports.aliases(body(scope)) == %{"lidl:fagioli borlotti bio" => "can-lumeria"}
    render_click(view, "reset")
    render_submit(view, "analyze", %{"text" => String.replace(@digital, "2,35", "2,05")})
    refute has_element?(view, "#variant-p1")
    assert has_element?(view, "#pack-p1", "210 g")
    assert body(scope)["stock"]["can-lumeria"] == 210
  end

  test "changing or skipping a variant clears the batch opt-in", %{scope: scope, view: view} do
    review_variants(view)
    view |> element("#variant-p1 [phx-value-id=plain]") |> render_click()
    view |> form("#record", remember: %{p1: "plain"}) |> render_change()
    assert has_element?(view, "#remember-p1-plain[checked]")
    view |> element("#variant-p1 [phx-value-id=pepper]") |> render_click()
    refute has_element?(view, "#remember-p1-pepper[checked]")
    view |> form("#record", remember: %{p1: "pepper"}) |> render_change()
    render_change(view, "receipt", Map.put(batch(view, ["p2"]), "remember", %{"p1" => "pepper"}))
    refute has_element?(view, "#remember-p1-pepper")
    view |> form("#record") |> put_submitter("#record button[value=batch]") |> render_submit()
    assert body(scope)["stock"] == %{"cereal" => 45, "juice" => 200}
    assert Imports.aliases(body(scope)) == %{}
  end

  test "a manual store choice survives correcting a detected receipt", %{scope: scope, view: view} do
    render_submit(view, "analyze", %{"text" => @digital})
    view |> form("#receipt-details", store: "Coop") |> render_change()
    assert has_element?(view, "#receipt-details option[value=Coop][selected]")
    refute has_element?(view, "#variant-p1 [phx-value-id=can-lumeria]")
    render_click(view, "correct")
    render_submit(view, "analyze", %{"text" => @digital})
    assert has_element?(view, "#receipt-details option[value=Coop][selected]")
    view |> form("#record") |> put_submitter("#record button[value=history]") |> render_submit()
    assert [{_, %{"receipt" => %{"store" => "Coop"}}}] = Map.to_list(Imports.history(body(scope)))
  end

  test "changing retailer removes other stores' packs and search expands only on request", %{
    scope: scope,
    view: view
  } do
    review_receipt(view)
    assert has_element?(view, "#pack-p1", "Fiocchi di farro")
    view |> form("#receipt-details", store: "Lidl") |> render_change()
    refute has_element?(view, "#pack-p1")
    refute has_element?(view, "#row-p1", "Lumeria")
    view |> element("#show-link-p1") |> render_click()
    view |> form("#find-p1", q: "lumeria farro") |> render_change()
    refute has_element?(view, "#row-p1 [phx-value-id=cereal]")
    view |> form("#find-p1", q: "lumeria farro", all_stores: "yes") |> render_change()
    assert has_element?(view, "#row-p1 [phx-value-id=cereal]", "Coop")
    view |> element("#show-link-p2") |> render_click()
    refute has_element?(view, "#find-p2 input[name=all_stores][checked]")
    view |> form("#receipt-details", store: "Coop") |> render_change()
    assert has_element?(view, "#pack-p1", "Fiocchi di farro")
    assert Imports.history(body(scope)) == %{}
  end

  test "fill in a missing store on a saved receipt, find the can and remember it privately", %{
    scope: scope,
    view: view
  } do
    render_submit(view, "analyze", %{"text" => @beans})
    view |> form("#record") |> put_submitter("#record button[value=history]") |> render_submit()
    [{ref, original}] = Map.to_list(Imports.history(body(scope)))
    render_click(view, "reset")
    render_click(view, "resume", %{"ref" => ref})
    render_submit(view, "set-store", %{"ref" => "wrong", "store" => "Lidl"})
    assert Imports.entry(body(scope), ref) == original
    view |> form("#save-store", store: "Lidl") |> render_submit()
    refute has_element?(view, "#save-store")
    assert Imports.entry(body(scope), ref) == put_in(original, ["receipt", "store"], "Lidl")
    view |> element("#show-link-p1") |> render_click()
    assert has_element?(view, "#link-p1-can-lumeria", "solo per Lidl")
    view |> form("#find-p1", q: "fagioli in scatola") |> render_change()
    view |> element("#row-p1 [phx-value-id=can-lumeria]") |> render_click()
    view |> form("#link-p1-can-lumeria", remember: "yes") |> render_submit()
    assert has_element?(view, "#pack-p1", "210 g")
    assert Imports.aliases(body(scope)) == %{"lidl:fagioli borlotti bio" => "can-lumeria"}
    assert body(scope)["stock"] == %{"cereal" => 45}
    view |> form("#record") |> put_submitter("#record button[value=batch]") |> render_submit()
    assert body(scope)["stock"]["can-lumeria"] == 210
    assert Map.keys(Imports.history(body(scope))) == [ref]
  end

  test "a digital multi-pack adds the purchased count, keeping non-food only in the bill", %{
    scope: scope,
    view: view
  } do
    render_submit(view, "analyze", %{
      "text" => """
      FIOCCHI FARRO LUMERIA 4% 6,36
      Cad 2,12 Pz. 3
      Coupon Lidl Points 4% -0,60
      ARTICOLI DA CUCINA-9876543
      22% 1,70
      Coupon Lidl Points 22% -0,30
      TOTALE COMPLESSIVO 7,16
      """
    })

    render_change(view, "receipt", @details)
    assert has_element?(view, "#receipt .imp-expense", "1,40 €")
    assert has_element?(view, "#mine-p1", "3 pezzi")
    refute has_element?(view, "#mine-p2")
    assert has_element?(view, "#pack-p1", "3 × 350 g")
    render_submit(view, "record", batch(view, ["p1"]))
    assert body(scope)["stock"]["cereal"] == 1095
    assert [{_, item}] = Map.to_list(Imports.history(body(scope)))
    assert item["receipt"]["total_cents"] == 716
  end

  test "linking a single pack resolves the variant without an extra format confirmation", %{
    scope: scope,
    view: view,
    before: before
  } do
    render_submit(view, "analyze", %{"text" => "SPIRALI FARRO LUMERIA 1,65\nTOTALE 1,65"})
    assert has_element?(view, "#variant-p1")
    link_pepper(view)
    refute has_element?(view, "#variant-p1")
    assert has_element?(view, "#pack-p1 input[checked]")
    assert has_element?(view, "#pack-p1", "al pepe")
    assert has_element?(view, "#pack-p1", "350 g")
    assert body(scope)["stock"] == before.body["stock"]
    view |> form("#record") |> put_submitter("#record button[value=batch]") |> render_submit()
    assert body(scope)["stock"] == %{"cereal" => 45, "pepper" => 350}
  end

  test "the saved link on a partial receipt supplies the variant and count after reopening", %{
    scope: scope,
    view: view,
    conn: conn
  } do
    review_variants(view)
    render_submit(view, "record", batch(view, ["p2"]))
    link_pepper(view)
    [{ref, original}] = Map.to_list(Imports.history(body(scope)))
    assert original["links"]["p1"] == "pepper"
    assert Imports.aliases(body(scope)) == %{}
    assert body(scope)["stock"] == %{"cereal" => 45, "juice" => 200}

    restored = open(recycle(conn))
    render_click(restored, "resume", %{"ref" => ref})
    refute has_element?(restored, "#variant-p1")
    refute has_element?(restored, @second)
    assert has_element?(restored, "#pack-p1 input[checked]")
    assert has_element?(restored, "#pack-p1", "al pepe")
    assert has_element?(restored, "#pack-p1", "700 g")
    params = batch(restored, ["p1"])
    restored |> form("#record") |> put_submitter("#record button[value=batch]") |> render_submit()
    saved = Kitchen.load(scope)
    assert saved.body["stock"] == %{"cereal" => 45, "juice" => 200, "pepper" => 700}
    assert [{^ref, result}] = Map.to_list(Imports.history(saved.body))
    assert result["receipt"] == original["receipt"]
    render_submit(restored, "record", params)
    assert Kitchen.load(scope) == saved
    refute has_element?(restored, "#record")
  end

  test "an unresolved variant stays visible when it is the only item left to add", %{
    scope: scope,
    view: view
  } do
    review_variants(view)
    assert has_element?(view, "#variant-p1", "Spirali di farro al pepe")
    refute has_element?(view, "#variant-p1 [aria-pressed=true]")
    refute has_element?(view, @first)
    render_submit(view, "record", batch(view, ["p2"]))
    [{ref, original}] = Map.to_list(Imports.history(body(scope)))
    render_click(view, "reset")
    render_click(view, "resume", %{"ref" => ref})
    refute has_element?(view, "#record button[value=batch]")
    saved = Kitchen.load(scope)
    view |> element("#variant-p1 [phx-value-id=plain]") |> render_click()
    assert has_element?(view, "#pack-p1", "700 g")
    assert has_element?(view, "#pack-p1", "Cuocere prima di consumare.")
    stale = batch(view, ["p1"])
    view |> element("#variant-p1 [phx-value-id=pepper]") |> render_click()
    assert has_element?(view, "#pack-p1", "al pepe")
    render_submit(view, "record", stale)
    assert Kitchen.load(scope) == saved
    view |> form("#record") |> put_submitter("#record button[value=batch]") |> render_submit()
    assert body(scope)["stock"] == %{"cereal" => 45, "juice" => 200, "pepper" => 700}
    assert [{^ref, result}] = Map.to_list(Imports.history(body(scope)))
    assert result["receipt"] == original["receipt"]
    assert Imports.aliases(body(scope)) == %{}
    refute has_element?(view, "#variant-p1")
    refute has_element?(view, "#record")
  end

  test "every variant needs a current choice and can be skipped or excluded", %{
    scope: scope,
    view: view,
    before: before
  } do
    review_variants(view)

    [token] =
      render(view)
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#record input[name=batch_token]")
      |> LazyHTML.attribute("value")

    render_click(view, "variant", %{"key" => "p1", "id" => "juice", "token" => token})
    refute has_element?(view, @first)
    choose = fn -> view |> element("#variant-p1 [phx-value-id=plain]") |> render_click() end
    choose.()
    assert has_element?(view, @first <> "[checked]")
    choose.()
    refute has_element?(view, @first)
    choose.()
    view |> element("#mine-p1") |> render_click()
    refute has_element?(view, "#variant-p1")
    view |> element("#mine-p1") |> render_click()
    assert has_element?(view, "#variant-p1")
    refute has_element?(view, @first)
    choose.()
    render_click(view, "expense", %{"key" => "p1"})
    refute has_element?(view, "#variant-p1")
    refute has_element?(view, @first)
    assert Kitchen.load(scope) == before
  end

  test "one confirmation adds precomputed counts to existing stock and rejects a double submit",
       %{scope: scope, view: view, before: before} do
    review_receipt(view)
    assert has_element?(view, @first <> "[checked]")
    assert has_element?(view, @second <> "[checked]")
    assert has_element?(view, "#record button[name=action][value=batch]")
    assert Kitchen.load(scope) == before
    params = batch(view, ["p1", "p2"])
    render_submit(view, "record", params)
    saved = Kitchen.load(scope)
    assert saved.version == before.version + 1
    assert saved.body["stock"] == %{"cereal" => 745, "juice" => 400}
    [{_, item}] = Map.to_list(Imports.history(saved.body))
    assert item["links"] == %{"p1" => "cereal", "p2" => "juice"}
    assert item["receipt"]["total_cents"] == 879
    assert length(item["receipt"]["lines"]) == 4
    assert item["changes"]["cereal"]["delta"] == 700
    assert has_element?(view, "#stock-result a[href='/casa']")
    refute has_element?(view, "#quick-stock")
    render_submit(view, "record", params)
    assert Kitchen.load(scope) == saved
  end

  test "the form submits only the checked products and retains the others for later",
       %{scope: scope, view: view} do
    review_receipt(view)
    render_change(view, "receipt", batch(view, ["p2"]))
    refute has_element?(view, @first <> "[checked]")
    assert has_element?(view, @second <> "[checked]")

    view
    |> form("#record")
    |> put_submitter("#record button[name=action][value=batch]")
    |> render_submit()

    assert body(scope)["stock"] == %{"cereal" => 45, "juice" => 400}
    assert has_element?(view, @first)
    refute has_element?(view, @second)
  end

  test "an old history-only purchase can be completed in stages under the same reference",
       %{scope: scope, view: view, conn: conn, before: before} do
    review_receipt(view)
    {ref, original} = recorded(scope, view)
    assert body(scope)["stock"] == before.body["stock"]
    # Simulate the original release, which saved no scan marker.
    saved = Kitchen.load(scope)

    {:ok, _} =
      Kitchen.save(
        saved,
        update_in(saved.body, ["imports", ref], &Map.delete(&1, "receipt_scan"))
      )

    restored = open(recycle(conn))
    assert has_element?(restored, "#history [phx-click=resume]")
    restored |> element("#latest-receipt [phx-click=resume]") |> render_click()
    assert has_element?(restored, @first)
    params = batch(restored, ["p1"])
    render_submit(restored, "record", params)
    assert body(scope)["stock"] == %{"cereal" => 745}
    render_click(restored, "reset")
    render_click(restored, "resume", %{"ref" => ref})
    refute has_element?(restored, @first)
    assert has_element?(restored, @second)
    render_submit(restored, "record", batch(restored, ["p2"]))
    assert body(scope)["stock"] == %{"cereal" => 745, "juice" => 400}
    assert [{^ref, item}] = Map.to_list(Imports.history(body(scope)))
    assert item["receipt"] == original["receipt"]
    render_click(restored, "undo", %{"ref" => ref})
    assert body(scope)["stock"]["cereal"] == 45
    assert body(scope)["stock"]["juice"] == 0
    assert Imports.entry(body(scope), ref)["receipt"] == original["receipt"]
  end

  test "expense-only persists across reopening and cannot be bypassed with a submitted key",
       %{scope: scope, view: view, before: before} do
    review_receipt(view)
    render_click(view, "expense", %{"key" => "p1"})
    refute has_element?(view, @first)
    assert Kitchen.load(scope) == before
    {ref, original} = recorded(scope, view)
    assert original["expense_only"]["p1"]
    render_click(view, "reset")
    render_click(view, "resume", %{"ref" => ref})
    refute has_element?(view, @first)
    saved = Kitchen.load(scope)
    render_submit(view, "record", batch(view, ["p1", "p2"]))
    assert Kitchen.load(scope) == saved
    render_click(view, "expense", %{"key" => "p1"})
    assert has_element?(view, @first)
    refute Imports.entry(body(scope), ref)["expense_only"]["p1"]
    assert Imports.entry(body(scope), ref)["receipt"] == original["receipt"]
    assert body(scope)["stock"] == before.body["stock"]
  end

  test "unchecking a product excludes every occurrence and its discounts from personal spending",
       %{scope: scope, view: view, before: before} do
    review_receipt(view)
    old = batch(view, ["p1", "p2"])
    assert has_element?(view, "#mine-p1[aria-checked=true]")
    view |> element("#mine-p1") |> render_click()
    assert has_element?(view, "#mine-p1[aria-checked=false]", "Per altri")
    assert has_element?(view, "#my-total", "4,75 €")
    assert has_element?(view, "#my-total", "4,04 €")
    refute has_element?(view, "#row-p1")
    refute has_element?(view, @first)
    render_submit(view, "record", old)
    assert Kitchen.load(scope) == before
    render_submit(view, "record", batch(view, ["p2"]))
    [{ref, item}] = Map.to_list(Imports.history(body(scope)))
    assert item["for_others"] == %{"p1" => true}
    assert item["receipt"]["total_cents"] == 879
    assert body(scope)["stock"] == %{"cereal" => 45, "juice" => 400}
    assert has_element?(view, "#history .imp-split", "4,75 €")
    render_click(view, "reset")
    render_click(view, "resume", %{"ref" => ref})
    assert has_element?(view, "#mine-p2[disabled]")
    assert has_element?(view, "#mine-p1[aria-checked=false]")
    refute has_element?(view, @first)
    saved = Kitchen.load(scope)

    for key <- ["p2", "absent"] do
      render_click(view, "ownership", %{"ref" => ref, "key" => key, "mine" => "no"})
      assert Kitchen.load(scope) == saved
    end

    view |> element("#mine-p1") |> render_click()
    assert has_element?(view, @first)
    assert Imports.entry(body(scope), ref)["for_others"] == %{}
    assert Imports.entry(body(scope), ref)["receipt"] == item["receipt"]
    assert body(scope)["stock"] == saved.body["stock"]
  end

  test "items without a catalog match can be assigned to someone else on this receipt only",
       %{scope: scope, view: view} do
    render_submit(view, "analyze", %{"text" => "REGALO XQZ 1,70\nSCONTO -0,20\nTOTALE 1,50"})
    refute has_element?(view, "#quick-stock")
    assert has_element?(view, "#row-p1")
    view |> element("#mine-p1") |> render_click()
    refute has_element?(view, "#row-p1")
    assert has_element?(view, "#my-total strong", "0,00 €")
    {ref, item} = recorded(scope, view)
    assert item["for_others"] == %{"p1" => true}
    assert item["receipt"]["total_cents"] == 150
    render_click(view, "reset")
    render_submit(view, "analyze", %{"text" => "REGALO XQZ 2,10\nTOTALE 2,10"})
    assert has_element?(view, "#mine-p1[aria-checked=true]")
    assert has_element?(view, "#row-p1")
    render_click(view, "ownership", %{"ref" => ref, "key" => "p1", "mine" => "no"})
    assert has_element?(view, "#mine-p1[aria-checked=true]")
    assert Imports.aliases(body(scope)) == %{}
  end

  test "a stale confirmation cannot overwrite a change from another device", %{
    scope: scope,
    view: view,
    before: before
  } do
    review_receipt(view)
    params = batch(view, ["p1"])
    {:ok, other} = Kitchen.save(before, put_in(before.body, ["stock", "cereal"], 80))
    assert render_submit(view, "record", params) =~ "altro dispositivo"
    assert Kitchen.load(scope) == other
    render_submit(view, "record", params)
    assert Kitchen.load(scope) == other
    assert Imports.history(body(scope)) == %{}
  end

  test "another account cannot reopen the receipt or reuse its confirmation", %{
    scope: scope,
    view: view
  } do
    review_receipt(view)
    params = batch(view, ["p1"])
    {ref, _} = recorded(scope, view)
    owner = Kitchen.load(scope)
    %{conn: conn, scope: other_scope} = Kitchens.member()
    refute scope == other_scope
    other = open(conn)
    initial = Kitchen.load(other_scope)
    render_click(other, "resume", %{"ref" => ref, "scope" => owner.key})
    refute has_element?(other, "#preview")
    refute render(other) =~ "LUMERIA"
    render_submit(other, "record", params)
    assert Kitchen.load(other_scope) == initial
    assert Kitchen.load(scope) == owner
  end
end
