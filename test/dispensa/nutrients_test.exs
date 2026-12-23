defmodule Dispensa.NutrientsTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Barcode, Kitchen, Nutrients, Product}
  alias Dispensa.Discovery.Enrichment

  test "OFF uses standard gram amounts per 100 even for minerals entered as mg or µg" do
    draft =
      Barcode.draft(
        %{
          "nutriments" => %{
            "calcium_unit" => "mg",
            "calcium_value" => 80,
            "calcium_100g" => 0.12,
            "vitamin-b12_100g" => 0.00000038,
            "iodine_100g" => 0.0000225,
            "vitamin-d_100g" => 12,
            "fiber_serving" => 30,
            "salt_100g" => 0,
            "sugars_100g" => 20,
            "carbohydrates_100g" => 3
          }
        },
        "20757809"
      )

    assert draft["salt"] == 0
    assert draft["calcium"] == 120
    assert_in_delta draft["b12"], 0.38, 0.0001
    assert_in_delta draft["iodine"], 22.5, 0.0001
    for k <- ~w(fiber vitamin_d sugars), do: refute(Map.has_key?(draft, k))

    assert %{} ==
             Nutrients.from_off(%{
               "nutriments" => %{"fiber_100g" => 4.5, "salt_modifier" => "<", "salt_100g" => 0.01},
               "data_quality_errors_tags" => ["en:nutrition-fiber-100g-error"]
             })

    assert Nutrients.format(0) == "0"
    assert Nutrients.format(0.0002) == "<0,001"
    assert Nutrients.format(nil) == "—"
  end

  test "personal values are optional, preserve precision and reject inconsistent entries" do
    params = %{
      "name" => "Ceci",
      "store" => "Lidl",
      "ingredients" => "Ceci",
      "unit" => "g",
      "protein" => "6",
      "kcal" => "120",
      "fat" => "2",
      "carbs" => "17",
      "salt" => "0,005",
      "fiber" => "",
      "b12" => "0.38"
    }

    assert {:ok, food} = Product.from_form(params, %{})
    assert food["salt"] == 0.005
    refute Map.has_key?(food, "fiber")
    assert food["b12"] == 0.38

    for {k, v} <- [
          {"salt", "-1"},
          {"fiber", "abc"},
          {"fiber", "101"},
          {"saturated", "2.2"},
          {"sugars", "18"}
        ] do
      assert {:error, _} = Product.from_form(Map.put(params, k, v), %{})
    end
  end

  test "manual data stays personal regardless of ingredients, preview or forged flags" do
    params = %{
      "name" => "Prodotto personale",
      "store" => "Lidl",
      "unit" => "g",
      "protein" => "6",
      "kcal" => "120",
      "fat" => "2",
      "carbs" => "17",
      "manual_only" => false,
      "confirmed" => "yes",
      "off_checked" => true
    }

    for ingredients <- [nil, "Uova", "Aromi", "Seitan", "Ceci, acqua, sale"] do
      payload = if ingredients, do: Map.put(params, "ingredients", ingredients), else: params
      assert {:ok, food} = Product.from_form(payload, %{"verdict" => "blocked"})
      assert food["manual_only"] == true
      assert food["ingredients"] == (ingredients || "")
      refute food["off_checked"]
    end

    for {field, invalid} <- [{"unit", "kg"}, {"protein", "101"}, {"pack", "-1"}, {"kcal", ""}] do
      assert {:error, _} = Product.from_form(Map.put(params, field, invalid), %{})
    end
  end

  test "supplements cannot alter an existing label or follow a changed recipe" do
    base = %{
      "barcode" => "20757809",
      "unit" => "g",
      "kcal" => 120,
      "protein" => 6,
      "carbs" => 17,
      "fat" => 2,
      "salt" => 0.1
    }

    extra = Map.merge(base, %{"salt" => 1.2, "fiber" => 8})
    saved = Enrichment.save(%{}, base, {:enrich, extra}, 60)["enrichment"]
    food = Enrichment.merge(%{1 => base}, saved)[1]
    assert food["salt"] == 0.1
    assert food["fiber"] == 8
    assert food["off_nutrients"] == ["fiber"]

    for {key, value} <- [{"unit", "ml"}, {"kcal", 125}, {"barcode", "20757800"}, {"fat", 2.5}] do
      changed = Map.put(base, key, value)
      assert Enrichment.merge(%{1 => changed}, saved) == %{1 => changed}
      failed = Enrichment.save(%{}, changed, {:enrich, extra}, 60)["enrichment"]
      assert Enrichment.merge(%{1 => changed}, failed) == %{1 => changed}
    end
  end

  test "base catalogue carries real label values and keeps gaps explicit" do
    foods = Map.values(Kitchen.catalog("catalog"))

    for key <- ~w(salt fiber) do
      # Loose fruit and vegetables have no label: their values are averages.
      rows = Enum.filter(foods, &(is_number(&1[key]) and &1["estimated"] != true))
      assert length(rows) >= 370
      assert length(rows) < length(foods)

      assert Enum.all?(
               rows,
               &(&1[key] >= 0 and &1[key] <= 100 and String.starts_with?(&1["source"], "https://"))
             )
    end

    assert %{"salt" => 0.16, "fiber" => 1.3, "calcium" => 120} =
             Enum.find(foods, &(&1["id"] == "alpro-cacao"))
  end
end

defmodule Dispensa.EnrichmentTest do
  use ExUnit.Case, async: false
  alias Dispensa.{Discovery, Repo, Kitchen}
  alias Dispensa.Discovery.{Off, Enrichment}
  alias Ecto.Adapters.SQL.Sandbox

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    :ok
  end

  test "scheduled checks reserve one of eight requests for older products and never touch personal data" do
    prior = Kitchen.load(:home)
    data = Discovery.snapshot()
    [{code, _} | _] = Enrichment.due(data, System.system_time(:second))
    {id, f} = Enum.find(data.foods, fn {_, f} -> f["barcode"] == code end)

    get = fn url ->
      [_, ean] = Regex.run(~r{/product/(\d+)\.json}, url)
      send(self(), {:requested, ean})

      if ean == code do
        {:ok,
         Jason.encode!(%{
           "status" => 1,
           "product" => %{
             "code" => code,
             "quantity" => "100 " <> f["unit"],
             "nutriments" => %{
               "energy-kcal_100g" => f["kcal"],
               "proteins_100g" => f["protein"],
               "carbohydrates_100g" => f["carbs"],
               "fat_100g" => f["fat"],
               "salt_100g" => 0.025,
               "fiber_100g" => 2.5
             }
           }
         })}
      else
        {:error, :missing}
      end
    end

    assert :ok = Off.scheduled(get, fn wait -> assert wait == 6_000 end)

    for _ <- 1..7 do
      assert_received {:requested, ean}
      assert data.candidates[ean]
    end

    assert_received {:requested, ^code}
    refute_received {:requested, _}
    updated = Discovery.snapshot()
    assert updated.foods[id]["salt"] == (f["salt"] || 0.025)
    assert updated.foods[id]["fiber"] == (f["fiber"] || 2.5)
    assert updated.enrichment[code]["due"] > System.system_time(:second)
    assert prior == Kitchen.load(:home)
  end
end
