defmodule Dispensa.DiscoveryTest do
  use ExUnit.Case, async: false
  alias Dispensa.{Barcode, Discovery, Kitchen, Repo}
  alias Dispensa.Discovery.{Client, Screen, Worker}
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

    for f <- rows do
      assert f["source"] =~ "https://"
      assert String.trim(f["ingredients"]) != ""
      assert f["unit"] in ~w(g ml)
      assert f["store"] in ~w(KoRo Lidl Esselunga Tigros)
      assert f["pack"] == nil or (is_number(f["pack"]) and f["pack"] > 0)
      for key <- ~w(kcal protein carbs fat), do: assert(is_number(f[key]) and f[key] >= 0)
    end

    for {_, r} <- Kitchen.catalog("recipes"), {id, _} <- r["items"], do: assert(foods[id])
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
             "pack" => 250.0,
             "name" => "Ceci",
             "discovered" => true,
             "estimated" => true,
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
          %{"ingredients_text" => "Tuna, water"},
          %{"allergens_tags" => ["en:eggs"]},
          %{"product_quantity_unit" => "ml"},
          %{"quantity" => nil},
          %{"nutriments" => Map.delete(@facts, "fat_100g")},
          %{"nutriments" => Map.put(@facts, "proteins_100g", 99)}
        ] do
      assert :review = Screen.from_off(@item, sample(fields))
    end

    assert {:error, :format} = Screen.from_off(@item, sample(%{"code" => "8002670504019"}))
    assert {:error, :format} = Screen.from_off(@item, "<html>unavailable</html>")
  end

  test "no false success, polling loop or data loss during a network failure" do
    one_candidate()
    initial = Discovery.snapshot()
    assert {:error, :rate_limit} = Discovery.run("barcode", fn _ -> {:error, :rate_limit} end)
    assert :ok = Discovery.run("barcode", fn _ -> flunk("respect backoff") end)
    data = Discovery.snapshot()
    assert data.status["barcode"]["error"]
    refute data.status["barcode"]["success"]
    assert data.candidates == initial.candidates
    assert data.foods == initial.foods
    assert {:error, :format} = Discovery.run("index", fn _ -> {:ok, "missing"} end)
    assert Discovery.snapshot().candidates == initial.candidates
  end

  test "the public index is refreshed only on a complete download" do
    codes = Dispensa.Discovery.Index.snapshot() |> Map.keys() |> Enum.sort() |> Enum.take(550)

    csv =
      "code,name,brand,chain,verdict\n" <>
        Enum.map_join(codes, "\n", fn code ->
          "#{code},Ceci,Test,lidl,ingredients"
        end)

    assert :ok = Discovery.run("index", fn _ -> {:ok, csv} end)
    data = Discovery.snapshot()
    assert data.status["index"]["count"] == 550

    assert {:error, :incomplete} =
             Discovery.run("index", fn _ ->
               {:ok, "code,name,brand,chain,verdict\n#{@ean},Ceci,Test,lidl,ingredients"}
             end)

    actual = Discovery.snapshot()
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
end
