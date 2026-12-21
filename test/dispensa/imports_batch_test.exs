defmodule Dispensa.Imports.BatchTest do
  use ExUnit.Case, async: true

  alias Dispensa.{Imports, Kitchen}
  alias Dispensa.Imports.{Batch, Resume, Review, Scan}

  @oats %{
    "id" => "oats",
    "name" => "Fiocchi di avena",
    "brand" => "Bosco",
    "store" => "Coop",
    "ingredients" => "Avena",
    "pack" => 350,
    "unit" => "g"
  }
  @juice %{
    "id" => "juice",
    "name" => "Succo di pera",
    "brand" => "Bosco",
    "store" => "Coop",
    "ingredients" => "Pera",
    "pack" => 125,
    "unit" => "ml"
  }
  @foods %{"oats" => @oats, "juice" => @juice}
  @can %{
    "id" => "can",
    "name" => "Ceci al naturale",
    "brand" => "Bosco",
    "store" => "Coop",
    "ingredients" => "Ceci, acqua e sale",
    "unit" => "g",
    "pack" => 210,
    "net_g" => 360,
    "drained_g" => 210
  }
  @receipt """
  FIOCCHI AVENA BOSCO 2,10
  SCONTO -0,20
  3x SUCCO PERA BOSCO 4,50
  FIOCCHI AVENA BOSCO 2,10
  SHOPPER BIO 0,07
  TOTALE 8,57
  """
  @opts %{store: "", date: "", distinct: false}

  defp sample(text \\ @receipt, foods \\ @foods) do
    {:ok, doc} = Scan.document(text, [], :receipt)
    body = Map.put(Kitchen.initial({:user, 9}), "stock", %{"oats" => 35, "reserve" => 50})

    %{
      body: body,
      ref: Review.fingerprint(doc),
      doc: doc,
      foods: foods,
      rows: Review.rows(doc, foods, %{}, "")
    }
  end

  defp options(c), do: Batch.options(c.body, c.ref, c.rows, c.foods)

  defp commit(c, keys, opts \\ @opts),
    do: Batch.commit(c.body, c.ref, c.doc, c.rows, c.foods, keys, opts)

  defp variants(c), do: Batch.variants(c.body, c.ref, c.rows, c.foods)

  defp variant_sample(text \\ @receipt) do
    plain = Map.merge(@oats, %{"manual_only" => true, "requires_cooking" => true})

    fruit = %{
      plain
      | "id" => "fruit",
        "name" => "Fiocchi di avena con mele",
        "ingredients" => "Avena, mele"
    }

    sample(text, %{"oats" => plain, "fruit" => fruit, "juice" => @juice})
  end

  test "equal pack sizes do not pick a variant until the owner chooses one" do
    c = variant_sample()
    [a, b] = c.rows
    assert [%{key: key, ids: ids, count: 2}] = variants(c)
    assert key == a.key
    assert Enum.sort(ids) == ["fruit", "oats"]
    assert [%{id: "juice"}] = options(c)
    assert {:error, _} = commit(c, [a.key])

    choices = %{a.key => "oats"}
    preview = Batch.options(c.body, c.ref, c.rows, c.foods, choices)
    assert %{count: 2, pack: 350, before: 35, after: 735} = Enum.find(preview, &(&1.id == "oats"))
    assert Imports.history(c.body) == %{}
    opts = Map.put(%{@opts | store: "Coop"}, :choices, choices)
    assert {:ok, saved} = commit(c, [a.key, b.key], opts)
    assert saved["stock"] == %{"oats" => 735, "juice" => 375, "reserve" => 50}
    assert Imports.entry(saved, c.ref)["links"] == %{a.key => "oats", b.key => "juice"}
    assert Imports.aliases(saved) == %{}
    assert variants(%{c | body: saved}) == []

    assert {:error, _} =
             commit(%{c | body: saved}, [a.key], %{opts | choices: %{a.key => "fruit"}})
  end

  test "one opt-in suggests the same Lidl can on a second receipt with a discount" do
    foods = Kitchen.catalog("catalog")
    c = sample("SOIA EDAMAME BIO 2,10\nTOTALE 2,10", foods)
    c = %{c | rows: Review.rows(c.doc, foods, %{}, "Lidl")}
    assert [%{key: key, ids: ["edamame"]}] = variants(c)
    choice = %{key => "edamame"}
    opts = Map.merge(@opts, %{store: "Lidl", choices: choice, remember: choice})
    assert {:ok, saved} = commit(c, [key], opts)
    assert Imports.aliases(saved) == %{"lidl:soia edamame bio" => "edamame"}

    next = sample("SOIA EDAMAME BIO 2,10\nSCONTO -0,20\nTOTALE 1,90", foods)
    rows = Review.rows(next.doc, foods, Imports.aliases(saved), "Lidl")
    assert [%{match: :alias, candidates: ["edamame"]}] = rows
    second = %{next | body: saved, rows: rows}
    assert variants(second) == []
    assert [%{id: "edamame", count: 1, before: 260, after: 520}] = options(second)
    assert saved["stock"]["edamame"] == 260

    refute match?(
             [%{match: :alias}],
             Review.rows(next.doc, foods, Imports.aliases(saved), "Coop")
           )

    assert Imports.aliases(next.body) == %{}
  end

  test "only a selected, explicitly chosen variant can be remembered with its store" do
    c = variant_sample()
    [a, b] = c.rows
    choice = %{a.key => "oats"}
    opts = Map.merge(@opts, %{store: "Coop", choices: choice, remember: choice})

    assert {:ok, saved} = commit(c, [a.key, b.key], opts)
    assert Imports.aliases(saved) == %{"coop:fiocchi avena bosco" => "oats"}
    assert {:error, _} = commit(c, [b.key], opts)

    for changes <- [
          %{store: ""},
          %{store: "Lidl"},
          %{remember: "yes"},
          %{remember: %{b.key => "juice"}},
          %{remember: %{a.key => "fruit"}}
        ] do
      assert {:error, _} = commit(c, [a.key, b.key], Map.merge(opts, changes))
    end

    {:ok, prior} = Imports.link(c.body, "prior", a, c.foods["fruit"], "Coop", true)
    assert {:error, message} = commit(%{c | body: prior}, [a.key, b.key], opts)
    assert message =~ "già collegata"
    assert Imports.aliases(prior) == %{"coop:fiocchi avena bosco" => "fruit"}
    assert Imports.entry(prior, c.ref) == %{}
  end

  test "reopening a partial receipt permits a fresh choice and preserves the earlier movement" do
    c = variant_sample("2x FIOCCHI AVENA BOSCO 4,20\nSUCCO PERA BOSCO 1,50\nTOTALE 5,70")
    [a, b] = c.rows
    assert {:ok, first} = commit(c, [b.key], Map.put(@opts, :choices, %{a.key => "oats"}))
    assert Imports.entry(first, c.ref)["links"] == %{b.key => "juice"}
    {:ok, doc} = Resume.open(first, c.ref)
    rows = Review.rows(doc, c.foods, Imports.aliases(first), "")
    reopened = %{c | body: first, doc: doc, rows: rows}
    assert [%{count: 2}] = variants(reopened)
    assert options(reopened) == []
    assert {:ok, saved} = commit(reopened, [a.key], Map.put(@opts, :choices, %{a.key => "fruit"}))
    assert saved["stock"] == %{"fruit" => 700, "oats" => 35, "juice" => 125, "reserve" => 50}
    assert map_size(Imports.history(saved)) == 1
    assert Imports.entry(saved, c.ref)["receipt"] == Imports.entry(first, c.ref)["receipt"]
  end

  test "a remembered store alias resolves a manual variant only at that store and a receipt link takes priority" do
    c = variant_sample()
    [a, _] = c.rows
    {:ok, body} = Imports.link(c.body, "earlier", a, c.foods["fruit"], "Coop", true)
    aliases = Imports.aliases(body)
    local = %{c | body: body, rows: Review.rows(c.doc, c.foods, aliases, "Coop")}
    assert variants(local) == []
    assert [%{id: "fruit", count: 2}, %{id: "juice"}] = options(local)
    elsewhere = %{local | rows: Review.rows(c.doc, c.foods, aliases, "Lidl")}
    assert [] == options(elsewhere)
    assert [] == variants(elsewhere)

    both =
      Map.new(c.foods, fn {id, food} -> {id, Map.put(food, "also_at", %{"Lidl" => "shop"})} end)

    shared = %{elsewhere | foods: both, rows: Review.rows(c.doc, both, aliases, "Lidl")}
    assert [%{id: "juice"}] = options(shared)
    assert [%{ids: [_, _]}] = variants(shared)

    {:ok, linked} = Imports.link(body, c.ref, hd(local.rows), c.foods["oats"], "Coop", false)
    assert [%{id: "oats", count: 2}, %{id: "juice"}] = options(%{local | body: linked})
    assert Imports.aliases(linked) == aliases
  end

  test "a saved variant never bypasses a changed pack or a later exclusion" do
    c = variant_sample()
    [a, _] = c.rows
    {:ok, linked} = Imports.link(c.body, c.ref, a, c.foods["fruit"], "", false, :one_per_line)
    assert variants(%{c | body: linked}) == []

    for fields <- [%{"pack" => 500}, %{"vegan" => false}, %{"verdict" => "review"}] do
      foods = Map.update!(c.foods, "fruit", &Map.merge(&1, fields))
      assert [%{id: "juice"}] = options(%{c | body: linked, foods: foods})
    end
  end

  test "an explicit choice cannot force unrelated, private, blocked or unmeasured variants" do
    c = variant_sample()
    [a, _] = c.rows

    for id <- ["unknown", "juice"] do
      assert {:error, _} = commit(c, [a.key], Map.put(@opts, :choices, %{a.key => id}))
    end

    private = %{c | body: put_in(c.body, ["foods", "oats"], c.foods["oats"])}

    unsafe =
      for fields <- [
            %{"verdict" => "blocked"},
            %{"vegan" => false},
            %{"ingredients" => "Avena, latte"},
            %{"pack" => nil}
          ] do
        %{c | foods: Map.update!(c.foods, "oats", &Map.merge(&1, fields))}
      end

    opts = Map.put(@opts, :choices, %{a.key => "oats"})

    for invalid <- [private | unsafe] do
      refute Enum.any?(variants(invalid), &("oats" in &1.ids))
      assert {:error, _} = commit(invalid, [a.key], opts)
    end
  end

  test "a stored exclusion prevents a previously offered variant from being selected" do
    c = variant_sample()
    [a, _] = c.rows

    for flags <- [%{others: %{a.key => true}}, %{expenses: [a.key]}] do
      assert {:ok, recorded} = Batch.record(c.body, c.ref, c.doc, c.rows, Map.merge(@opts, flags))
      saved = %{c | body: recorded}
      assert variants(saved) == []
      assert {:error, _} = commit(saved, [a.key], Map.put(@opts, :choices, %{a.key => "oats"}))
    end
  end

  test "one confirmation handles repeated and explicit counts, discounts and unrelated stock" do
    c = sample()
    [a, b] = c.rows
    proposals = Map.new(options(c), &{&1.key, &1})
    assert %{id: "oats", count: 2, pack: 350, before: 35, after: 735} = proposals[a.key]
    assert %{id: "juice", count: 3, pack: 125, before: 0, after: 375} = proposals[b.key]
    assert {:ok, saved} = commit(c, [a.key, b.key])
    assert saved["stock"] == %{"oats" => 735, "juice" => 375, "reserve" => 50}
    item = Imports.entry(saved, c.ref)
    assert item["receipt"]["lines"] == c.doc["receipt"]["lines"]
    assert item["receipt"]["total_cents"] == 857
    assert item["links"] == %{a.key => "oats", b.key => "juice"}
    assert item["price_basis"][a.key]["one_per_line"] == true
    refute item["price_basis"][b.key]["one_per_line"]
    assert item["changes"]["oats"]["delta"] == 700
    assert item["changes"]["juice"]["unit"] == "ml"
    assert Imports.aliases(saved) == %{}
    assert saved["weeks"] == c.body["weeks"]
    assert options(%{c | body: saved}) == []
    assert {:error, _} = commit(%{c | body: saved}, [a.key, b.key])

    edited = put_in(saved, ["stock", "oats"], 800)
    assert {:ok, undone} = Imports.undo(edited, c.ref)
    assert undone["stock"]["oats"] == 100
    assert undone["stock"]["juice"] == 0
    assert Imports.entry(undone, c.ref)["receipt"] == item["receipt"]
    assert {:error, _} = commit(%{c | body: undone}, [a.key])
  end

  test "reopening a saved purchase adds only selected rows and keeps its original reference" do
    c = sample()
    {:ok, body} = Imports.record(c.body, c.ref, c.doc, c.rows, "Coop", "2032-05-01", false)
    receipt = Imports.entry(body, c.ref)["receipt"]
    {:ok, doc} = Resume.open(body, c.ref)
    [a, b] = rows = Review.rows(doc, c.foods, %{}, "Coop")
    resumed = %{c | body: body, doc: doc, rows: rows}
    assert {:ok, first} = commit(resumed, [a.key])
    assert Imports.entry(first, c.ref)["links"] == %{a.key => "oats"}
    assert first["stock"] == %{"oats" => 735, "reserve" => 50}
    assert Enum.map(options(%{resumed | body: first}), & &1.key) == [b.key]
    assert {:ok, both} = commit(%{resumed | body: first}, [b.key])
    assert both["stock"] == %{"oats" => 735, "juice" => 375, "reserve" => 50}
    assert Map.keys(Imports.history(both)) == [c.ref]
    assert Imports.entry(both, c.ref)["receipt"] == receipt
  end

  test "empty, missing, repeated and invalid submissions cannot advance a batch" do
    c = sample()
    [a, _] = c.rows

    for keys <- [[], ["unknown"], [a.key, "unknown"], [a.key, a.key]] do
      assert {:error, _} = commit(c, keys)
    end

    for value <- [nil, 856] do
      doc = put_in(c.doc, ["receipt", "total_cents"], value)
      assert {:error, _} = commit(%{c | doc: doc, ref: Review.fingerprint(doc)}, [a.key])
    end
  end

  test "an explicit drained weight adds the displayed grams without inferring a price basis" do
    c =
      sample(
        "CECI GR.210 Bb 1,20\nCECI GR.210 Bb 1,20\n2x CECI 210 G B 2,40\nTOTALE 4,80",
        %{"can" => @can}
      )

    c = %{c | body: put_in(c.body, ["stock", "can"], 10)}
    [a, b] = c.rows
    assert is_nil(a.packages)
    assert b.packages == 2
    assert [%{count: 2}, %{count: 2}] = options(c)
    assert [%{count: 4, pack: 210, net_g: 360, after: 850}] = Batch.groups(options(c))
    assert {:error, _} = commit(c, [a.key])
    assert {:ok, saved} = commit(c, [a.key, b.key])
    assert saved["stock"]["can"] == 850
    item = Imports.entry(saved, c.ref)
    assert item["changes"]["can"]["delta"] == 840
    refute item["price_basis"][a.key]
    refute item["price_basis"][b.key]
    assert options(%{c | body: saved}) == []
  end

  test "a drained-only catalogue format requires a choice and adds grams without a net price" do
    can =
      @can
      |> Map.delete("net_g")
      |> Map.merge(%{"manual_only" => true, "receipt_confirmation" => true})

    c = sample("2x CECI BOSCO 3,60\nTOTALE 3,60", %{"can" => can})
    assert [] == options(c)
    assert [%{key: key, ids: ["can"], count: 2}] = variants(c)
    assert {:error, _} = commit(c, [key])
    opts = Map.put(@opts, :choices, %{key => "can"})
    assert {:ok, saved} = commit(c, [key], opts)
    assert saved["stock"]["can"] == 420
    assert is_nil(Imports.entry(saved, c.ref)["price_basis"][key])
    assert {:error, _} = commit(%{c | body: saved}, [key], opts)

    for fields <- [
          %{"receipt_confirmation" => false},
          %{"vegan" => false},
          %{"verdict" => "review"}
        ] do
      foods = %{"can" => Map.merge(can, fields)}
      assert [] == variants(%{c | foods: foods})
      assert {:error, _} = commit(%{c | foods: foods}, [key], opts)
    end
  end

  test "the two smoked tofu barcodes stay distinct and both yield the outer pack weight" do
    foods = Kitchen.catalog("catalog")
    c = sample("3x TOFU AFFUMICATO BIO 5,40\nTOTALE 5,40", foods)
    c = %{c | rows: Review.rows(c.doc, foods, %{}, "Lidl")}
    assert [] == options(c)
    assert [%{key: key, ids: ids, count: 3}] = variants(c)
    assert Enum.sort(ids) == ["off-4335619451780", "tofu-affumicato"]

    for id <- ids do
      opts = Map.put(%{@opts | store: "Lidl"}, :choices, %{key => id})
      assert {:ok, saved} = commit(c, [key], opts)
      assert saved["stock"][id] == 540
      assert Imports.entry(saved, c.ref)["links"][key] == id
      assert Map.take(saved["stock"], ids) == %{id => 540}
    end
  end

  test "a saved receipt can add a single drained can without a printed multiplier" do
    c = sample("CECI GR.210 B 1,20\nTOTALE 1,20", %{"can" => @can})
    {:ok, body} = Imports.record(c.body, c.ref, c.doc, c.rows, "Coop", "", false)
    {:ok, doc} = Resume.open(body, c.ref)
    [row] = rows = Review.rows(doc, c.foods, %{}, "Coop")
    assert {:ok, saved} = commit(%{c | body: body, doc: doc, rows: rows}, [row.key])
    assert saved["stock"]["can"] == 210
    assert map_size(Imports.history(saved)) == 1
  end

  test "a linked can still requires one matching drained weight and an unambiguous card" do
    for {raw, foods} <- [
          {"CECI BOSCO", %{"can" => @can}},
          {"CECI 360G", %{"can" => @can}},
          {"CECI 210ML", %{"can" => @can}},
          {"CECI 210G 360G", %{"can" => @can}},
          {"CECI 0,210 GR", %{"can" => @can}},
          {"CECI 210G", %{"can" => %{@can | "net_g" => 180}}},
          {"CECI 210G", %{"can" => %{@can | "drained_g" => 150}}},
          {"CECI 210G", %{"can" => @can, "other" => %{@can | "id" => "other"}}}
        ] do
      c = sample(raw <> " 1,20\nTOTALE 1,20", foods)
      [row] = c.rows
      {:ok, body} = Imports.link(c.body, c.ref, row, foods["can"], "", false)
      assert options(%{c | body: body}) == []
      assert {:error, _} = commit(%{c | body: body}, [row.key])
    end
  end

  test "unknown packs, incomplete drained weights and ambiguous matches require individual review" do
    for foods <- [
          put_in(@foods, ["oats", "pack"], nil),
          put_in(@foods, ["oats", "net_g"], 410),
          put_in(@foods, ["oats", "drained_g"], 300),
          Map.put(@foods, "other", %{@oats | "id" => "other", "pack" => 100})
        ] do
      c = sample(@receipt, foods)
      [a, b] = c.rows
      assert Enum.map(options(c), & &1.key) == [b.key]
      assert {:error, _} = commit(c, [a.key, b.key])
    end
  end

  test "two descriptions of one product are approved as a group and applied once" do
    c = sample("BOSCO FIOCCHI AVENA 2,10\n2x FIOCCHI AVENA BOSCO 4,20\nTOTALE 6,30")
    [a, b] = c.rows
    assert [%{keys: keys, count: 3, before: 35, after: 1085}] = Batch.groups(options(c))
    assert keys == [a.key, b.key]
    assert {:error, _} = commit(c, [a.key])
    assert {:ok, saved} = commit(c, [a.key, b.key])
    assert saved["stock"]["oats"] == 1085
    assert Imports.entry(saved, c.ref)["changes"]["oats"]["delta"] == 1050
  end

  test "a saved link is not permission to load loose goods or mixed counts as fixed packs" do
    for text <- [
          "AVENA SFUSA 2,10\nTOTALE 2,10",
          "FIOCCHI 0,325 KG 2,10\nTOTALE 2,10",
          "FIOCCHI 2,10\n2x FIOCCHI 4,20\nTOTALE 6,30"
        ] do
      c = sample(text)
      [row] = c.rows
      {:ok, body} = Imports.link(c.body, c.ref, row, @oats, "", false)
      assert options(%{c | body: body}) == []
      assert {:error, _} = commit(%{c | body: body}, [row.key])
    end
  end

  test "a later catalog pack cannot replace the original confirmed size" do
    c = sample()
    [a, b] = c.rows
    {:ok, body} = Imports.link(c.body, c.ref, a, @oats, "", false, :one_per_line)
    foods = put_in(c.foods, ["oats", "pack"], 125)
    assert [%{key: key}] = options(%{c | body: body, foods: foods})
    assert key == b.key
    assert [%{confirmed_pack: false}] = Imports.inventory(body, c.ref, c.rows, foods)
  end

  test "loose goods take a manual weight, never a guessed pack, and add to existing stock" do
    c = sample("AVENA SFUSA 2,10\nFIOCCHI AVENA BOSCO 2,10\nTOTALE 4,20")
    [a, _] = c.rows
    {:ok, body} = Imports.link(c.body, c.ref, a, @oats, "", false)
    assert options(%{c | body: body}) == []
    inv = Imports.inventory(body, c.ref, c.rows, c.foods)
    grams = %{"quantity" => "75", "unit" => "g", "mode" => "add"}
    assert {:ok, %{"oats" => %{"after" => 110}}} = Imports.changes(inv, %{"oats" => grams}, true)
    assert {:error, _} = Imports.changes(inv, %{"oats" => %{grams | "unit" => "pack"}}, true)
    assert {:error, _} = Imports.changes(inv, %{"oats" => grams}, false)
  end

  test "private, manual, blocked and superseded cards cannot be selected automatically" do
    c = sample()
    [a, b] = c.rows

    for fields <- [
          %{"manual_only" => true},
          %{"verdict" => "review"},
          %{"verdict" => "blocked"},
          %{"vegan" => false},
          %{"duplicate_of" => "new-card"}
        ] do
      invalid = %{c | foods: Map.put(@foods, "oats", Map.merge(@oats, fields))}
      assert Enum.map(options(invalid), & &1.key) == [b.key]
      assert {:error, _} = commit(invalid, [a.key])
    end

    private = %{c | body: put_in(c.body, ["foods", "oats"], @oats)}
    assert {:error, _} = commit(private, [a.key])
  end

  test "marking a row expense-only at checkout excludes it from later additions" do
    c = sample()
    [a, b] = c.rows
    opts = Map.put(@opts, :expenses, [b.key])
    assert {:ok, saved} = commit(c, [a.key], opts)
    assert Imports.entry(saved, c.ref)["expense_only"][b.key]
    assert Imports.entry(saved, c.ref)["receipt"]["total_cents"] == 857
    assert saved["stock"] == %{"oats" => 735, "reserve" => 50}
    assert options(%{c | body: saved}) == []
    assert {:error, _} = commit(c, [a.key, b.key], opts)
    assert {:error, _} = commit(c, [a.key], Map.put(@opts, :expenses, ["unknown"]))
  end

  test "a similar but distinct receipt still requires an explicit override" do
    c = sample()
    [a, _] = c.rows
    assert {:ok, first} = commit(c, [a.key])
    other = %{sample(@receipt <> "DATA 2032-05-02") | body: first}
    refute c.ref == other.ref
    assert {:error, _} = commit(other, [a.key])
    assert {:ok, both} = commit(other, [a.key], %{@opts | distinct: true})
    assert both["stock"]["oats"] == 1435
    assert map_size(Imports.history(both)) == 2
  end

  test "expense only removes the link and price basis, preserves totals and cannot erase a movement" do
    c = sample()
    [a, _] = c.rows
    {:ok, recorded} = Imports.record(c.body, c.ref, c.doc, c.rows, "", "", false)
    {:ok, linked} = Imports.link(recorded, c.ref, a, @oats, "", false, :one_per_line)
    assert Imports.entry(linked, c.ref)["price_basis"][a.key]["one_per_line"]
    assert {:ok, expense} = Batch.expense(linked, c.ref, a, true)
    item = Imports.entry(expense, c.ref)
    assert item["expense_only"][a.key] == true
    assert item["receipt"] == Imports.entry(recorded, c.ref)["receipt"]
    refute item["price_basis"][a.key]
    refute item["links"][a.key]
    assert expense["stock"] == c.body["stock"]
    assert {:error, _} = commit(%{c | body: expense}, [a.key])
    assert {:ok, restored} = Batch.expense(expense, c.ref, a, false)
    refute Imports.entry(restored, c.ref)["links"][a.key]
    refute Imports.entry(restored, c.ref)["expense_only"][a.key]
    assert {:ok, saved} = commit(%{c | body: restored}, [a.key])
    assert {:error, _} = Batch.expense(saved, c.ref, a, true)
  end

  test "a personal exclusion blocks both batch and manual entry even with a pre-existing link" do
    c = sample()
    [a, b] = c.rows
    {:ok, linked} = Imports.link(c.body, c.ref, a, @oats, "", false, :one_per_line)
    opts = Map.put(@opts, :others, %{a.key => true})
    assert {:error, _} = commit(%{c | body: linked}, [a.key], opts)
    assert {:ok, saved} = commit(%{c | body: linked}, [b.key], opts)
    assert Imports.inventory(saved, c.ref, c.rows, c.foods) == []
    assert options(%{c | body: saved}) == []
    assert {:error, _} = Imports.link(saved, c.ref, a, @oats, "", false)
    assert {:error, _} = Imports.set_others(saved, c.ref, %{b.key => true})
    assert {:ok, restored} = Imports.set_others(saved, c.ref, %{})
    assert [%{count: 2, id: "oats"}] = options(%{c | body: restored})
    assert restored["stock"] == saved["stock"]
  end
end
