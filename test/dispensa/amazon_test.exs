defmodule Dispensa.Discovery.AmazonTest do
  use ExUnit.Case, async: false
  alias Dispensa.{Discovery, Kitchen, Repo}
  alias Dispensa.Discovery.{Amazon, Client, Worker}
  alias Ecto.Adapters.SQL.Sandbox

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    :ok
  end

  defp response(markdown) do
    {:ok, Jason.encode!(%{status: "completed", statusCode: 200, markdown: markdown})}
  end

  defp link(id),
    do: "[**Semi di chia bio**](https://www.amazon.it/Chia/dp/#{id}/ref=sr_1_6?ignored=1)"

  defp product(id, label \\ "100% semi di chia biologici") do
    """
    # Semi di chia bio 200 g

    ### Ingredienti

    #{label}

    * * *
    - **ASIN**: #{id}
    """
  end

  test "only allowlisted sources, exact product identifiers and unambiguous plant ingredients" do
    id = "B000000001"
    assert %{"type" => "chia"} = Amazon.parse(id, product(id))

    assert %{"ingredients" => "Semi di chia\nPuò contenere: latte"} =
             Amazon.parse(id, product(id, "Semi di chia\nPuò contenere: latte"))

    refute Amazon.parse("B000000002", product(id))
    refute Amazon.parse(id, product(id, "Semi di chia\nUova"))
    refute Amazon.parse(id, product(id, "Semi di chia, aromi"))
    refute Amazon.parse(id, product(id) <> product(id, "Miele"))
    refute Amazon.parse(id, String.replace(product(id), "bio 200", "con miele 200"))
    assert {:error, :unknown_source} = Client.amazon("dp/#{id}?language=it_IT&x=1")
    assert {:error, :unknown_source} = Client.amazon("https://example.org")
    assert {:error, :layout} = Amazon.scan(%{}, 0, fn _ -> response("Nessuna pagina") end)
  end

  test "the ASIN in a flattened details table must agree with all other product identifiers" do
    id = "B000000001"
    page = String.replace(product(id), "- **ASIN**: #{id}", "ASIN  #{id} Media recensioni")
    assert %{"type" => "chia"} = Amazon.parse(id, page)
    assert Amazon.parse(id, page <> "\n- ASIN\n\n#{id}\n")
    refute Amazon.parse(id, page <> "\n- **ASIN**: B000000002\n")
    refute Amazon.parse(id, page <> "\n- ASIN\n\nB000000002\n")
    refute Amazon.parse(id, page <> "\n| ASIN | B000000002 |\n")
    refute Amazon.parse(id, page <> "\n#### Ingredienti:\nMiele\n")
    refute Amazon.parse(id, page <> "\n## Ingredienti: latte\n")
    refute Amazon.parse(id, String.replace(page, "ASIN  #{id}", "https://www.amazon.it/dp/#{id}"))
  end

  test "the initial listings match the supported declarations without admitting mixtures or oils" do
    for {id, seed} <- Amazon.items(%{}) do
      title = seed["title"]
      text = String.replace(product(id, seed["ingredients"]), "Semi di chia bio 200 g", title)
      assert Amazon.parse(id, text)["type"] == seed["type"]
      refute Amazon.parse(id, String.replace(text, title, title <> " con miele"))
      refute Amazon.parse(id, String.replace(text, seed["ingredients"], "Soia e uova"))
    end

    id = "B000000001"
    label = "\\*semi di chia (Salvia hispanica). \\*biologico"
    assert %{"type" => "chia"} = Amazon.parse(id, product(id, label))
    refute Amazon.parse(id, String.replace(product(id), "# Semi", "# Olio di semi"))
    refute Amazon.parse(id, String.replace(product(id), "# Semi", "# Fiocchi di soia e semi"))

    title = "Granulare di soia bio \\| Alternativa vegetale alla carne"
    page = String.replace(product(id, "Farina di soia"), "Semi di chia bio 200 g", title)
    assert %{"type" => "granulare"} = Amazon.parse(id, page)
    refute Amazon.parse(id, String.replace(page, "alla carne", "alla carne con pollo"))
  end

  test "each weekly batch rotates, skips duplicate links, ignores unrelated products and stops at four details" do
    ids = ~w(B000000001 B000000002 B000000003 B000000004 B000000005 B000000006)

    listing =
      [
        link(hd(ids)),
        String.replace(link("B000000007"), "www.amazon.it", "example.org"),
        String.replace(link("B000000008"), "Semi di chia", "Ciotole")
      ] ++ Enum.map(ids, &link/1)

    get = fn
      "s?k=semi+di+chia&language=it_IT" -> response(Enum.join(listing, "\n"))
      "dp/" <> <<id::binary-size(10), "?language=it_IT">> -> response(product(id))
    end

    assert {:ok, first, checks} = Amazon.scan(%{"items" => %{}}, 3, get)
    assert Enum.sort(Map.keys(first)) == Enum.take(ids, 4)
    assert length(checks) == 4
    assert {:ok, second, _} = Amazon.scan(%{"items" => first, "checked" => checks}, 12, get)
    assert Enum.sort(Map.keys(second)) == ids
    refute Jason.encode!(second) =~ "ignored"
  end

  test "redirects and an incomplete detail page cannot replace a known product" do
    id = "B000000001"
    original = %{id => Amazon.parse(id, product(id))}

    for detail <- ["Riprovare più tardi", product("B000000002")] do
      assert {:partial, :layout, ^original, []} =
               Amazon.scan(%{"items" => original}, 0, fn
                 "s?" <> _ -> response(link(id))
                 "dp/" <> _ -> response(detail)
               end)
    end
  end

  test "the latest ASIN of a kind is compared locally, with weights from the user's targets" do
    foods = Kitchen.catalog("catalog")
    chia = Amazon.parse("B000000001", product("B000000001"))
    rows = %{"B000000001" => Map.put(chia, "date", "2020-01-01"), "B000000002" => chia}
    body = Kitchen.initial()
    fiber = put_in(body, ["targets", "fiber"], 50)
    protein = put_in(body, ["targets", "protein"], 200)
    assert [first] = Amazon.rank(rows, foods, fiber)
    assert [second] = Amazon.rank(rows, foods, protein)
    assert first.food["asin"] == "B000000002"
    assert first.score > second.score
  end

  test "a real Fresh empty state ignores links suggested from other departments" do
    first = Amazon.items(%{})

    get = fn "s?" <> _ ->
      response(
        "## Nessun risultato per la ricerca in Amazon Fresh.\n\nCerca invece in Tutti i dipartimenti\n" <>
          link("B000000001")
      )
    end

    assert {:ok, ^first, []} = Amazon.scan(%{}, 2, get)
  end

  test "comparison honours exclusions, preferences and the distinction between stores" do
    foods = Kitchen.catalog("catalog")
    body = Kitchen.initial()
    rows = Amazon.items(%{})
    picks = fn b -> Enum.map(Amazon.rank(rows, foods, b), & &1.food["asin"]) end
    assert Enum.sort(picks.(body)) == Enum.sort(~w(B0CH37DV16 B01N36XUC7 B0HFX8XCWD B0F4DYTV3S))

    for word <- ["soia", "glutine", "lupini"] do
      excluded = Map.put(body, "plan", %{"avoid" => [word]})
      refute "B0CH37DV16" in picks.(excluded)
      assert "B01N36XUC7" in picks.(excluded)
      if word == "soia", do: refute("B0F4DYTV3S" in picks.(excluded))
    end

    fresh = Map.put(body, "stores", %{"strict" => true, "preferred" => ["Amazon Fresh"]})
    assert picks.(fresh) == []
    assert picks.(put_in(fresh, ["stores", "preferred"], ["Amazon"])) == picks.(body)

    fresh_item =
      Map.merge(rows["B01N36XUC7"], %{"store" => "Amazon Fresh", "date" => "2026-01-01"})

    both = %{"B000000001" => fresh_item, "B01N36XUC7" => rows["B01N36XUC7"]}
    preferred = put_in(fresh, ["stores", "strict"], false)
    assert [%{food: %{"store" => "Amazon Fresh"}}] = Amazon.rank(both, foods, preferred)
    assert [%{food: %{"store" => "Amazon"}}] = Amazon.rank(both, foods, body)
  end

  test "Fresh requires the actual seller on the same ASIN, never the search scope alone" do
    id = "B000000001"

    for seller <- ["Amazon Fresh", "Altro", nil] do
      get = fn
        "s?k=tofu+al+naturale&i=amazonfresh&almBrandId=QW1hem9uIEZyZXNo&language=it_IT" ->
          response(String.replace(link(id), "Semi di chia bio", "Tofu al naturale"))

        "dp/B000000001?almBrandId=QW1hem9uIEZyZXNo&language=it_IT" ->
          heading =
            String.replace(
              product(id, "Acqua, soia (41%), cloruro di magnesio"),
              "Semi di chia bio",
              "Tofu al naturale"
            )

          response(
            heading <> if(seller, do: "Venduto da: #{seller}\n", else: "Scopri Amazon Fresh\n")
          )
      end

      assert {:ok, rows, [^id]} = Amazon.scan(%{"items" => %{}}, 2, get)

      if seller == "Amazon Fresh" do
        assert Amazon.draft(id, rows[id])["store"] == "Amazon Fresh"

        assert [%{food: %{"grams" => 100}}] =
                 Amazon.rank(rows, Kitchen.catalog("catalog"), Kitchen.initial())
      else
        assert rows == %{}
      end
    end
  end

  test "single ingredient leads without a declaration and natural seitan are available as drafts" do
    id = "B000000001"
    row = Amazon.parse(id, "# Semi di chia bio\n- **ASIN**: #{id}\n")
    assert row["reason"] =~ "Ingredienti non riportati"
    refute row["ingredients"]
    assert Amazon.rank(%{id => row}, Kitchen.catalog("catalog"), Kitchen.initial()) == []

    seitan =
      String.replace(
        product(id, "Acqua, glutine di frumento, sale"),
        "Semi di chia bio",
        "Seitan al naturale"
      )

    assert Amazon.draft(id, Amazon.parse(id, seitan))["gluten"]
    refute Amazon.parse(id, String.replace(seitan, "sale", "uova"))
  end

  test "a second job cannot spend another batch or affect the kitchen, even after an error" do
    before = Kitchen.load(:home)
    foods = Discovery.snapshot().foods
    id = "B000000001"

    assert :ok =
             Discovery.run("amazon", fn
               "s?k=bistecche+di+soia&language=it_IT" -> response(link(id))
               "dp/B000000001?language=it_IT" -> response(product(id))
             end)

    assert :ok = Discovery.run("amazon", fn _ -> flunk("duplicate request") end)
    snapshot = Discovery.snapshot()
    assert snapshot.amazon[id]["name"] == "Semi di chia bio 200 g"
    assert snapshot.foods == foods
    doc = Repo.get!(Kitchen, "catalog.v1.amazon")
    {:ok, _} = Kitchen.save(doc, Map.delete(doc.body, "week"))

    assert {:error, :rate_limit} =
             Discovery.run("amazon", fn
               "s?k=semi+di+canapa+decorticati&language=it_IT" -> {:error, :rate_limit}
             end)

    assert :ok = Worker.perform(%Oban.Job{args: %{"task" => "amazon"}})
    after_error = Discovery.snapshot()
    assert after_error.status["amazon"]["error"]
    assert after_error.amazon == snapshot.amazon
    assert after_error.status["amazon"]["success"] == snapshot.status["amazon"]["success"]
    assert Kitchen.load(:home) == before
  end

  test "the comparison stays out of the draft and respects ratings and stock" do
    foods = Kitchen.catalog("catalog")
    id = "B000000001"
    chia = Amazon.parse(id, product(id))
    body = Kitchen.initial()
    assert [%{food: %{"estimated" => true} = estimate}] = Amazon.rank(%{id => chia}, foods, body)

    for key <- ["ratings", "stock"] do
      changed = put_in(body, [key, "kr-semi-di-chia-bio-1-kg"], 1)
      assert [] == Amazon.rank(%{id => chia}, foods, changed)
    end

    draft = Amazon.draft(id, chia)
    assert Amazon.draft(id, estimate) == draft
    assert draft["source"] == "https://www.amazon.it/dp/B000000001"
    assert Map.take(draft, ~w(barcode kcal carbs protein fat fiber salt pack)) == %{}
  end

  test "a partial outage keeps earlier checks and a later incompatible formula removes the suggestion" do
    id = "B000000001"

    assert {:error, :rate_limit} =
             Discovery.run("amazon", fn
               "s?" <> _ -> response(link(id) <> "\n" <> link("B000000002"))
               "dp/B000000001?" <> _ -> response(product(id))
               "dp/B000000002?" <> _ -> {:error, :rate_limit}
             end)

    snapshot = Discovery.snapshot()
    assert snapshot.status["amazon"]["error"]
    refute snapshot.status["amazon"]["success"]
    assert snapshot.amazon[id]["ingredients"]
    assert :ok = Discovery.run("amazon", fn _ -> flunk("budget already reserved") end)
    doc = Repo.get!(Kitchen, "catalog.v1.amazon")
    {:ok, _} = Kitchen.save(doc, Map.delete(doc.body, "week"))

    assert :ok =
             Discovery.run("amazon", fn
               "s?" <> _ -> response(link(id))
               "dp/B000000001?" <> _ -> response(product(id, "Semi di chia, miele"))
             end)

    refute Discovery.snapshot().amazon[id]
  end

  test "a concurrent job sees the reservation while network I/O is still in progress" do
    assert :ok =
             Discovery.run("amazon", fn
               "s?" <> _ ->
                 other =
                   Task.async(fn ->
                     Discovery.run("amazon", fn _ -> flunk("double claim") end)
                   end)

                 assert Task.await(other) == :ok
                 response(link("B000000001"))

               "dp/B000000001?" <> _ ->
                 response(product("B000000001"))
             end)

    assert Discovery.snapshot().amazon["B000000001"]
  end
end
