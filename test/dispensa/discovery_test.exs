defmodule Dispensa.DiscoveryTest do
  use ExUnit.Case, async: false
  alias Dispensa.{Barcode, Discovery, Kitchen, Repo}
  alias Dispensa.Discovery.{ArchiveRecovery, Client, Screen, Worker}
  alias Ecto.Adapters.SQL.Sandbox

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    :ok
  end

  @ean "4006381333931"
  @item %{"barcode" => @ean, "name" => "Ceci", "brand" => "Test", "store" => "Lidl"}
  @facts %{
    "energy-kcal_100g" => 120,
    "proteins_100g" => 6,
    "carbohydrates_100g" => 17,
    "fat_100g" => 2
  }

  defp sample(overrides \\ %{}) do
    p = %{
      "code" => @ean,
      "ingredients_text_it" => "Ceci, acqua e sale",
      "quantity" => "250 g",
      "nutriments" => @facts
    }

    Jason.encode!(%{"status" => 1, "product" => Map.merge(p, overrides)})
  end

  defp one_candidate do
    Repo.insert!(%Kitchen{key: "catalog.v1.index", body: %{"entries" => %{@ean => @item}}})
  end

  test "the expanded release has unique ids, checked barcodes and sources, and intact recipe references" do
    files = Path.wildcard(Application.app_dir(:dispensa, "priv/products/*.json"))
    rows = Enum.flat_map(files, &Jason.decode!(File.read!(&1)))
    foods = Kitchen.catalog("catalog")
    original = Jason.decode!(File.read!(Application.app_dir(:dispensa, "priv/catalog.json")))
    assert length(rows) >= 490
    assert map_size(foods) == length(rows) + length(original)
    codes = for {_, f} <- foods, f["barcode"], do: f["barcode"]
    assert codes == Enum.uniq(codes)
    assert Enum.all?(codes, &(Barcode.normalize(&1) == &1))

    # A recovered card can be a vegan ham or a nut butter, or carry a list with
    # traces in other languages: its list is read by the archive's own rules.
    {recovered, others} =
      Map.split_with(foods, fn {_, f} -> f["archive"] == true and f["manual_only"] == true end)

    for {id, food} <- recovered do
      refute ArchiveRecovery.animal?(food["ingredients"]), "Animal ingredient in #{id}"
    end

    for {id, food} <- others do
      refute Barcode.blocked?(food["ingredients"]), "Conflicting ingredients for #{id}"
      refute Barcode.blocked_name?(food), "Conflicting sales name for #{id}"

      if Barcode.blocked?(food["name"]) do
        assert food["archive"]

        assert food["off_vegan_tag"] == true or Dispensa.MenuForms.confirmed?(food) or
                 Screen.unlisted?(food) or
                 (food["evidence"] == "ingredients" and String.trim(food["ingredients"]) != "")

        refute ArchiveRecovery.animal?(food["ingredients"])
      end
    end

    for f <- rows do
      # Loose fruit and vegetables have no label: their source is a table.
      assert f["source"] =~
               if(f["brand"] == "Generico", do: ~r/tabelle (?:CREA|USDA)/, else: "https://")

      if f["manual_only"] && f["ingredients"] == "" do
        assert f["archive"] == true
        assert f["evidence"] == "label" or (f["evidence"] == "spesaveg" and Screen.unlisted?(f))

        # Without a certified mark the card says that the list is missing.
        assert (f["nutrition_note"] || "") =~ "ingredienti assente" or
                 f["vegan_mark"] in [
                   "V-Label Vegan",
                   "The Vegan Society",
                   "ICEA Bio Vegan",
                   "VEGANOK"
                 ]

        refute Dispensa.Planner.suggestible_food?(f["id"], f)
        assert Dispensa.Bands.info(f).roles == []
      else
        assert String.trim(f["ingredients"]) != "" or Screen.unlisted?(f)
      end

      assert f["unit"] in ~w(g ml)
      assert f["store"] in Dispensa.Stores.labels()
      assert f["pack"] == nil or (is_number(f["pack"]) and f["pack"] > 0)
      for key <- ~w(kcal protein carbs fat), do: assert(is_number(f[key]) and f[key] >= 0)
    end

    for {_, r} <- Kitchen.catalog("recipes"), {id, _} <- r["items"], do: assert(foods[id])
  end

  test "cached discoveries restore bundled cards and refresh added ones on notification" do
    original = Application.fetch_env!(:dispensa, Discovery)

    on_exit(fn ->
      Application.put_env(:dispensa, Discovery, original)
      Discovery.notify()
    end)

    Discovery.notify()
    Application.put_env(:dispensa, Discovery, cache: true)
    bundled = Kitchen.catalog("catalog")
    initial = Discovery.current()
    assert initial === Discovery.base_snapshot_data()
    assert Discovery.current() === initial
    assert map_size(initial.foods) == map_size(bundled)

    id = "test-discovered"
    card = %{"id" => id, "name" => "Ceci di prova", "store" => "Lidl"}
    Repo.insert!(%Kitchen{key: "catalog.v1.barcode", body: %{"added" => %{id => card}}})
    assert Discovery.current() === initial
    Discovery.notify()
    expected = Discovery.snapshot()
    assert expected.foods[id] == card
    assert Discovery.current() === expected
    assert Discovery.current() === expected
    {cached, _} = :persistent_term.get(Discovery)
    assert cached.foods[id] == card
    assert map_size(cached.foods) < map_size(bundled)
    refute Map.has_key?(Kitchen.catalog("catalog"), id)
  end

  test "an uncached snapshot does not publish the transaction's catalogue globally" do
    id = "test-uncached"
    card = %{"id" => id, "name" => "Ceci di prova", "store" => "Lidl"}
    Discovery.notify()

    Repo.insert!(%Kitchen{key: "catalog.v1.barcode", body: %{"added" => %{id => card}}})
    assert Discovery.current().foods[id] == card
    assert :persistent_term.get(Discovery, nil) == nil
  end

  test "an unlabelled plant product is promoted just once and never writes a personal kitchen" do
    one_candidate()
    before = Kitchen.load(:home)
    other = Kitchen.load({:user, 123})
    snapshot = Discovery.snapshot()
    assert snapshot.candidates[@ean]
    Discovery.subscribe()

    assert :ok =
             Discovery.run("barcode", fn url ->
               assert url == Client.product_url(@ean)
               {:ok, sample()}
             end)

    assert_receive :catalog_changed
    data = Discovery.snapshot()
    assert map_size(data.foods) == map_size(snapshot.foods) + 1

    assert %{
             "sale_pack" => 250.0,
             "pack" => nil,
             "weight_basis" => "drained",
             "name" => "Ceci",
             "discovered" => true,
             "estimated" => false,
             "store" => "Lidl",
             "protein" => 6
           } = data.foods["off-" <> @ean]

    assert data.candidates == %{}
    assert data.status["barcode"]["count"] == 1
    assert :ok = Discovery.run("barcode", fn _ -> flunk("unused lookup") end)
    assert data == Discovery.snapshot()
    assert before == Kitchen.load(:home)
    assert other == Kitchen.load({:user, 123})
  end

  test "a new shared brand survives a database round trip, without revising stock or history" do
    row =
      Map.merge(@item, %{
        "name" => "Finocchi",
        "verdict" => "ingredients",
        "source" => Client.page_url(@ean)
      })

    Repo.insert!(%Kitchen{key: "catalog.v1.index", body: %{"entries" => %{@ean => row}}})
    home = Kitchen.load(:home)
    member = Kitchen.load({:user, 123})

    payload =
      sample(%{"ingredients_text_it" => "Finocchi", "nutriments" => %{"proteins_100g" => 1.1}})

    assert :ok = Discovery.run("barcode", fn _ -> {:ok, payload} end)
    id = "off-" <> @ean
    first = Discovery.snapshot().foods[id]
    assert first["estimated"] and first["protein"] == 1.1 and first["kcal"] == 15
    assert first["generic_nutrition_fields"] == ~w(kcal carbs fat fiber)
    assert first["nutrition_source"] =~ "/005320"
    assert %{eligible: true, role: :raw_vegetable} = Dispensa.Bands.info(first)

    assert :ok =
             Discovery.run("barcode", fn _ ->
               flunk("a repeated import should not fetch this card")
             end)

    assert Discovery.snapshot().foods[id] == first
    assert home == Kitchen.load(:home)
    assert member == Kitchen.load({:user, 123})
  end

  test "animal ingredients and contradictions cannot be overridden by a badge or inferred tag" do
    assert :blocked =
             Screen.from_off(
               @item,
               sample(%{"ingredients_text_it" => "Ceci, latte", "labels_tags" => ["en:vegan"]})
             )

    for fields <- [
          %{
            "ingredients_text_it" => "Ceci e aromi E471",
            "ingredients_analysis_tags" => ["en:vegan"]
          },
          %{"ingredients_text_it" => "N/A", "labels_tags" => ["en:vegan"]},
          %{"ingredients_text_it" => "100%", "labels_tags" => ["en:vegan"]},
          %{"ingredients_analysis_tags" => ["en:maybe-vegan"]},
          %{"product_name" => "Tonno"},
          %{"product_name_it" => "Ceci e bresaola", "labels_tags" => ["en:vegan"]},
          %{"labels_tags" => ["en:vegan", "en:non-vegan"]},
          %{"ingredients_analysis_tags" => ["en:vegan", "en:non-vegetarian"]},
          %{"ingredients_text" => "Tuna, water"},
          %{"allergens_tags" => ["en:eggs"]},
          %{"product_quantity_unit" => "ml"},
          %{"nutriments" => Map.delete(@facts, "fat_100g")},
          %{"nutriments" => Map.put(@facts, "proteins_100g", 99)}
        ] do
      assert {:review, _} = Screen.from_off(@item, sample(fields))
    end

    assert {:error, :format} = Screen.from_off(@item, sample(%{"code" => "8002670504019"}))
    assert {:error, :format} = Screen.from_off(@item, "<html>unavailable</html>")
  end

  test "a positive SpesaVeg verdict supplies vegan evidence only for the matching public code" do
    for verdict <- ~w(ingredients label) do
      row = Map.merge(@item, %{"source" => Client.page_url(@ean), "verdict" => verdict})

      for text <- [nil, "Ceci, aromi, E471. Può contenere latte.", "Ceci..."] do
        body =
          sample(%{
            "ingredients_text_it" => text,
            "ingredients_analysis_tags" => ["en:maybe-vegan"],
            "traces_tags" => ["en:milk"]
          })

        assert {:ok, %{"evidence" => "spesaveg"} = f} = Screen.from_off(row, body)
        assert Screen.unlisted?(f)

        if text == nil do
          assert f["ingredients"] == "" and is_nil(f["gluten"])
          refute Screen.unlisted?(Map.put(f, "id", "my-1"))

          assert {:review, _} =
                   Screen.from_off(Map.put(row, "source", Client.page_url("12345678")), body)

          assert {:review, _} = Screen.from_off(Map.put(row, "verdict", "unknown"), body)
        end
      end

      assert :blocked =
               Screen.from_off(row, sample(%{"ingredients_text_it" => "Latte, zucchero..."}))

      for changes <- [
            %{"ingredients_text" => "Milk, water"},
            %{"allergens_tags" => ["en:eggs"]},
            %{"labels_tags" => ["en:non-vegan"]},
            %{"categories_tags" => ["en:dog-food"]},
            %{"nutriments" => Map.delete(@facts, "fat_100g")}
          ] do
        assert {:review, _} = Screen.from_off(row, sample(changes))
      end
    end
  end

  test "trusted traces can explain duplicated OFF allergens only with a complete panel" do
    row = Map.merge(@item, %{"source" => Client.page_url(@ean), "verdict" => "label"})
    tags = %{"allergens_tags" => ["en:milk"], "traces_tags" => ["en:milk"]}
    assert {:ok, _} = Screen.from_off(row, sample(tags))

    assert {:review, _} =
             Screen.from_off(row, sample(Map.put(tags, "ingredients_text_it", "Ceci...")))

    assert :blocked =
             Screen.from_off(row, sample(Map.put(tags, "ingredients_text_it", "Ceci, latte")))

    refute Screen.incomplete_ingredients?("Acqua di cocco; Fruttosio (<1%); Vitamina C")
    assert Screen.incomplete_ingredients?("Acqua <ingredienti mancanti>")
  end

  test "a missing basis defaults to grams, a conflicting basis remains unknown" do
    assert {:ok, %{"unit" => "g", "unit_inferred" => true, "estimated" => true, "pack" => nil}} =
             Screen.from_off(@item, sample(%{"quantity" => nil, "product_quantity" => 500}))

    for changes <- [
          %{"quantity" => "100 g / 95 ml"},
          %{"quantity" => "500 ml", "serving_size" => "100 g"},
          %{"quantity" => "4 oz"}
        ] do
      assert {:review, %{"nutrition_checked" => false}} = Screen.from_off(@item, sample(changes))
    end
  end

  test "no false success, polling loop or data loss during a network failure" do
    one_candidate()
    initial = Discovery.snapshot()
    assert {:error, :rate_limit} = Discovery.run("barcode", fn _ -> {:error, :rate_limit} end)
    assert :ok = Discovery.run("barcode", fn _ -> flunk("respect backoff") end)
    data = Discovery.snapshot()
    assert data.status["barcode"]["error"]
    refute data.status["barcode"]["success"]
    assert data.candidates[@ean]["check"] == "retry"
    assert Map.take(data.candidates[@ean], Map.keys(@item)) == initial.candidates[@ean]
    assert data.foods == initial.foods
    assert {:error, :format} = Discovery.run("index", fn _ -> {:ok, "missing"} end)
    assert Discovery.snapshot().candidates == data.candidates
  end

  test "the public index is refreshed only on a complete download" do
    codes = Map.keys(Dispensa.Discovery.Index.snapshot())
    before = Kitchen.load(:home)
    one_candidate()
    assert :ok = Discovery.run("barcode", fn _ -> {:ok, sample()} end)

    csv =
      "code,name,brand,chain,verdict\n#{@ean},Ceci,Test,todis,ingredients\n" <>
        Enum.map_join(codes, "\n", fn code ->
          "#{code},Ceci,Test,lidl,ingredients"
        end)

    assert :ok = Discovery.run("index", fn _ -> {:ok, csv} end)
    data = Discovery.snapshot()
    assert data.status["index"]["count"] == length(codes) + 1
    assert data.foods["off-" <> @ean]["store"] == "Lidl"

    assert data.foods["off-" <> @ean]["also_at"]["Todis"] ==
             "https://spesaveg.com/prodotto/" <> @ean

    refute data.candidates[@ean]
    assert before == Kitchen.load(:home)

    assert {:error, :incomplete} =
             Discovery.run("index", fn _ ->
               {:ok, "code,name,brand,chain,verdict\n#{@ean},Ceci,Test,lidl,ingredients"}
             end)

    actual = Discovery.snapshot()
    assert actual.foods == data.foods
    assert actual.candidates == data.candidates
    assert actual.status["index"]["error"]
    assert actual.status["index"]["success"] == data.status["index"]["success"]
  end

  test "start enqueues a single job per missing source, separate from manual previews" do
    job = %Oban.Job{args: %{"task" => "start"}}
    assert :ok = Worker.perform(job)
    assert :ok = Worker.perform(job)
    jobs = Repo.all(Oban.Job)
    assert Enum.all?(jobs, &(&1.queue == "discovery"))
    assert Enum.sort(Enum.map(jobs, & &1.args["task"])) == ~w(barcode index koro)
    assert {:error, :unknown_source} = Client.get("https://example.org/products.csv")
  end

  test "a second source cannot duplicate a pack because one weight is a float" do
    original = %{"name" => "Ceci", "brand" => "Test", "unit" => "g", "pack" => 250}
    seen = Screen.known(%{"original" => original})
    assert Screen.known?(seen, %{original | "pack" => 250.0})
    refute Screen.known?(seen, %{original | "pack" => 125})
  end

  test "incomplete and unsuitable candidates do not enter the menu" do
    one_candidate()
    original = Discovery.snapshot()

    assert :ok =
             Discovery.run("barcode", fn _ ->
               {:ok, sample(%{"ingredients_text_it" => "Ceci e miele"})}
             end)

    after_check = Discovery.snapshot()
    assert after_check.foods == original.foods
    assert after_check.candidates == %{}
    assert after_check.status["barcode"]["count"] == 0
  end

  test "uses verified per-100 values with a serving unit, without using the serving as the pack" do
    assert {:ok, %{"pack" => nil, "unit" => "ml", "off_checked" => true}} =
             Screen.from_off(
               @item,
               sample(%{
                 "quantity" => nil,
                 "serving_quantity_unit" => "ml",
                 "serving_quantity" => 125
               })
             )

    assert {:review, %{"nutrition_checked" => false, "kcal" => 120, "unit" => nil}} =
             Screen.from_off(
               @item,
               sample(%{"quantity" => "500 g", "product_quantity_unit" => "ml"})
             )

    assert {:review, %{"nutrition_checked" => false}} =
             Screen.from_off(
               @item,
               sample(%{
                 "data_quality_errors_tags" => [
                   "en:nutrition-packaging-as-sold-100g-energy-value-in-kcal-does-not-match-value-computed-from-other-nutrients"
                 ]
               })
             )
  end

  test "requires a specific vegan label when ingredient text is missing, never overrides a conflict" do
    item = Map.put(@item, "verdict", "label")

    p = %{
      "ingredients_text_it" => "",
      "labels_tags" => ["en:vegan", "en:european-vegetarian-union-vegan"],
      "ingredients_analysis_tags" => ["en:vegan"]
    }

    assert {:ok, %{"evidence" => "label", "ingredients" => ""}} = Screen.from_off(item, sample(p))
    assert {:review, %{"nutrition_checked" => true}} = Screen.from_off(@item, sample(p))
    assert {:review, _} = Screen.from_off(item, sample(Map.put(p, "allergens_tags", ["en:milk"])))

    assert :blocked =
             Screen.from_off(item, sample(Map.put(p, "ingredients_text_it", "Ceci, panna")))

    assert {:review, _} = Screen.from_off(item, sample(Map.put(p, "labels_tags", ["en:vegan"])))
  end

  test "accepts a fully parsed plant list without a vegan badge, and quarantines unknown ingredients" do
    item = Map.put(@item, "verdict", "ingredients")

    p = %{
      "ingredients_text_it" => "Mela (99,9%), vitamina C, succo di limone concentrato.",
      "ingredients_analysis_tags" => ["en:vegan"],
      "ingredients_n" => 3,
      "unknown_ingredients_n" => 0
    }

    assert {:ok, %{"evidence" => "ingredients"}} = Screen.from_off(item, sample(p))
    assert {:review, _} = Screen.from_off(item, sample(Map.put(p, "unknown_ingredients_n", 1)))

    assert {:review, _} =
             Screen.from_off(item, sample(Map.put(p, "ingredients_text_it", "Ceci, E471")))
  end

  test "checks at most eight distinct codes, spaces requests, caches useful fields and resumes" do
    alias Dispensa.Discovery.Off
    entries = Discovery.snapshot().candidates |> Enum.take(9) |> Map.new()
    Repo.insert!(%Kitchen{key: "catalog.v1.index", body: %{"entries" => entries}})

    get = fn url ->
      [_, code] = Regex.run(~r{/product/(\d+)\.json}, url)
      send(self(), {:requested, code})
      {:ok, sample(%{"code" => code, "nutriments" => Map.delete(@facts, "fat_100g")})}
    end

    pause = fn millis -> send(self(), {:paused, millis}) end
    assert :ok = Off.batch(get, pause)
    assert_received {:requested, first}

    rest =
      for _ <- 1..7 do
        assert_received {:paused, 6000}
        assert_received {:requested, code}
        code
      end

    assert length(Enum.uniq([first | rest])) == 8
    refute_received {:requested, _}
    cached = Discovery.snapshot().candidates[first]
    assert cached["preview"]["kcal"] == 120
    assert cached["preview"]["reason"] =~ "grassi"
    refute cached["preview"]["nutrition_checked"]
    assert cached["source"] == entries[first]["source"]
    assert :ok = Off.batch(get, pause)
    assert_received {:requested, ninth}
    refute ninth in [first | rest]
    refute_received {:requested, _}
    assert :ok = Off.batch(fn _ -> flunk("already checked") end, pause)
  end

  test "a previous month's discarded review is retried and an outage stops further requests" do
    alias Dispensa.Discovery.Off
    one_candidate()

    Repo.insert!(%Kitchen{
      key: "catalog.v1.barcode",
      body: %{
        "checks" => %{
          @ean => %{"due" => System.system_time(:second) + 10_000, "result" => "review"}
        }
      }
    })

    assert :ok =
             Off.batch(fn _ ->
               {:ok, sample(%{"ingredients_analysis_tags" => ["en:maybe-vegan"]})}
             end)

    assert %{"nutrition_checked" => true, "kcal" => 120} =
             Discovery.snapshot().candidates[@ean]["preview"]

    assert {:error, _} = Off.lookup(@ean, fn _ -> {:error, :rate_limit} end)
    assert {:error, _} = Off.lookup(@ean, fn _ -> flunk("should respect API pause") end)
    assert Discovery.snapshot().candidates[@ean]["preview"]["kcal"] == 120
  end

  test "an overlapping manual check is saved even if the late background response is incomplete" do
    alias Dispensa.Discovery.Off
    one_candidate()

    assert :ok =
             Off.batch(fn _ ->
               assert {:catalog, "off-" <> @ean} = Off.lookup(@ean, fn _ -> {:ok, sample()} end)
               {:ok, sample(%{"nutriments" => %{}})}
             end)

    assert {:catalog, "off-" <> @ean} = Off.lookup(@ean, fn _ -> flunk("already known") end)
    refute Discovery.snapshot().candidates[@ean]
    assert Discovery.snapshot().foods["off-" <> @ean]["kcal"] == 120

    assert {:error, _} =
             Off.lookup("8002670504019" |> String.reverse(), fn _ ->
               flunk("never send private codes through catalogue")
             end)
  end

  test "quarantines Italian mono- e digliceridi and isolates format errors without stalling batch or wiping 429 cooldown" do
    alias Dispensa.Discovery.Off

    item = Map.put(@item, "verdict", "ingredients")

    mono = %{
      "ingredients_text_it" => "Farina di frumento, mono- e digliceridi degli acidi grassi",
      "ingredients_analysis_tags" => ["en:vegan"],
      "ingredients_n" => 2,
      "unknown_ingredients_n" => 0
    }

    assert {:review, _} = Screen.from_off(item, sample(mono))

    # Format error on code #1 must not halt code #2 or set global error.
    entries = Discovery.snapshot().candidates |> Enum.take(2) |> Map.new()

    [first, second] =
      entries
      |> Enum.sort_by(fn {c, r} -> {String.downcase(r["name"]), c} end)
      |> Enum.map(&elem(&1, 0))

    Repo.insert!(%Kitchen{key: "catalog.v1.index", body: %{"entries" => entries}})

    get = fn url ->
      [_, code] = Regex.run(~r{/product/(\d+)\.json}, url)
      if code == first, do: {:ok, "not-json"}, else: {:ok, sample(%{"code" => code})}
    end

    assert :ok = Off.batch(get, fn _ -> :ok end)
    snap = Discovery.snapshot()
    assert snap.foods["off-" <> second]
    refute snap.status["barcode"]["error"]
    assert snap.candidates[first]["check"] == "format"
  end
end
