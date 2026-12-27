defmodule ReviewOff do
  alias Dispensa.{Barcode, Catalog}
  alias Dispensa.Discovery.{ArchivePhotos, ArchiveRecovery, OffProof, PublicProduct}
  alias Dispensa.Culinary.Label

  def run(input, output, labels, staples, panels) do
    known =
      MapSet.new(
        for {path, f} <- Catalog.source_cards(),
            not panels or Path.basename(path) != "off_composti.json",
            panels or Path.basename(path) != "off_staples.json",
            panels or staples or Path.basename(path) != "off_etichette.json",
            panels or labels or staples or Path.basename(path) != "off_italia.json",
            code <- [f["barcode"], String.replace_prefix(f["id"], "off-", "")],
            code,
            do: key(code)
      )

    File.open!(output, [:write, :exclusive], fn file ->
      File.stream!(input, :line)
      |> Stream.chunk_every(256)
      |> Task.async_stream(
        fn lines ->
          Enum.map_join(lines, fn line ->
            p = Jason.decode!(line) |> Map.delete("staple_type")
            code = p["code"]

            result =
              cond do
                !is_binary(code) or Barcode.normalize(code) != code -> %{status: :invalid}
                key(code) in known -> %{status: :known}
                panels -> assess_panel(p)
                staples -> assess_staple(p)
                true -> assess(p, labels)
              end

            Jason.encode!(
              Map.merge(result, %{code: code, name: p["product_name"], shops: p["shops"]})
            ) <> "\n"
          end)
        end,
        timeout: :infinity
      )
      |> Enum.each(fn {:ok, block} -> IO.binwrite(file, block) end)
    end)
  end

  defp key(c), do: String.trim_leading(c, "0")

  @allergens %{
    "en:gluten" => "glutine",
    "en:soybeans" => "soia",
    "en:peanuts" => "arachidi",
    "en:sesame-seeds" => "sesamo",
    "en:mustard" => "senape",
    "en:celery" => "sedano",
    "en:lupin" => "lupino",
    "en:nuts" => "frutta a guscio",
    "en:sulphur-dioxide-and-sulphites" => "anidride solforosa e solfiti"
  }

  defp assess_panel(p) do
    if p["ingredients_text"] != "" and is_integer(p["last_modified_t"]) do
      allergens =
        p["allergens_tags"] |> List.wrap() |> Enum.map_join(", ", &Map.get(@allergens, &1, &1))

      case assess(Map.put(p, "panel_allergens", allergens), false) do
        %{food: %{"evidence" => "ingredients"} = f} = result ->
          %{
            result
            | food:
                Map.merge(f, %{
                  "off_revision" => p["last_modified_t"],
                  "added_at" => 1_798_329_600
                })
          }

        %{food: _} ->
          %{status: :no_evidence}

        result ->
          result
      end
    else
      %{status: :no_evidence}
    end
  end

  defp assess_staple(p) do
    case OffProof.staple_type(p) do
      nil ->
        %{status: :no_evidence}

      type ->
        case assess(Map.put(p, "staple_type", type), false) do
          %{food: %{"evidence" => "single"} = f} = result ->
            %{
              result
              | food:
                  Map.merge(f, %{
                    "added_at" => 1_798_329_600,
                    "off_categories" => p["categories_tags"],
                    "off_revision" => p["last_modified_t"],
                    "gluten" =>
                      if(type in ~w(dry_durum_pasta dry_couscous wheat_flour),
                        do: true,
                        else: f["gluten"]
                      ),
                    "nutrition_note" =>
                      Enum.join(
                        Enum.reject(
                          [
                            f["nutrition_note"],
                            "Identificazione da nome e categorie OFF. Lista ingredienti assente, controlla la confezione."
                          ],
                          &is_nil/1
                        ),
                        " "
                      )
                  })
            }

          %{food: _} ->
            %{status: :no_evidence}

          result ->
            result
        end
    end
  end

  def assess(p, labels) do
    p = if labels, do: OffProof.correct_panel(p), else: p
    name = p["product_name"]
    panel = p["ingredients_text"]
    cats = p["categories_tags"] || []

    cond do
      name == "" ->
        %{status: :name}

      Enum.any?(
        cats,
        &(&1 in ~w(en:pet-food en:dog-food en:cat-food en:bee-products en:dietary-supplements en:alcoholic-beverages en:baby-foods en:energy-drinks))
      ) ->
        %{status: :destination}

      Enum.any?(
        List.wrap(p["ingredients_analysis_tags"]) ++ List.wrap(p["labels_tags"]),
        &(&1 in ~w(en:non-vegan en:non-vegetarian))
      ) or
          Enum.any?(
            List.wrap(p["allergens_tags"]),
            &(&1 in ~w(en:milk en:eggs en:fish en:crustaceans en:molluscs))
          ) ->
        %{status: :conflict}

      panel == "" and
          Enum.any?(
            cats,
            &(&1 in ~w(en:egg-pastas en:dry-egg-pastas en:butter-croissants en:fermented-milk-products en:meats en:fishes en:cheeses en:seafood en:eggs))
          ) ->
        %{status: :category_conflict}

      panel == "" and not labels and is_nil(p["staple_type"]) and
        not Regex.match?(~r/\b(?:vegan[oaie]?|100\s*%\s*vegetal[ei])\b/iu, name) and
          is_nil(
            Label.denomination(%{
              "name" => name,
              "brand" => p["brands"],
              "sales_name" => p["generic_name"],
              "unit" => Barcode.unit(p) || "g"
            })
          ) ->
        %{status: :no_evidence}

      Enum.any?(
        p["ingredients_text_all"] ++ p["generic_name_all"] ++ p["product_name_all"],
        &(ArchiveRecovery.animal?(&1) or Barcode.blocked?(&1))
      ) ->
        %{status: :animal}

      true ->
        evaluate(p, labels)
    end
  end

  defp evaluate(%{"retail" => [seller | _] = sellers} = p, true) do
    # Keep one whole retailer table, never fill individual OFF cells.
    original = p["nutriments"]

    compatible =
      Enum.all?(sellers, fn s ->
        s["unit"] == seller["unit"] and
          not PublicProduct.animal_allergen?(s["allergens"]) and
          not ArchiveRecovery.animal?(s["ingredients"]) and not Barcode.blocked?(s["name"]) and
          Enum.all?(~w(energy-kcal_100g proteins_100g fat_100g carbohydrates_100g), fn k ->
            s["nutriments"][k] == seller["nutriments"][k] and
              (is_nil(original[k]) or abs(original[k] - s["nutriments"][k]) <= 0.1)
          end)
      end)

    if compatible and not Map.has_key?(ArchivePhotos.tables(), p["code"]) and
         (p["ingredients_text"] == "" or PublicProduct.compatible?(p["ingredients_text"])) and
         Enum.all?(sellers, &PublicProduct.compatible?(&1["ingredients"])) do
      shops = Enum.uniq(Enum.map(sellers, & &1["shop"]) ++ p["shops"])

      observed =
        Map.merge(p, %{
          "shops" => shops,
          "ingredients_text" => seller["ingredients"],
          "nutriments" => seller["nutriments"],
          "data_quality_errors_tags" => [],
          "product_quantity_unit" => seller["unit"]
        })

      case evaluate(Map.delete(observed, "retail"), true) do
        %{food: f} = result ->
          links = Map.new(sellers, &{&1["shop"], &1["url"]})
          also = Map.merge(f["also_at"], Map.delete(links, seller["shop"]))

          food =
            Map.merge(f, %{
              "source" => seller["url"],
              "also_at" => also,
              "off_source" => f["source"],
              "nutrition_note" =>
                "Tabella e ingredienti da " <>
                  seller["shop"] <> " per 100 " <> seller["unit"] <> "."
            })

          food =
            case String.downcase(seller["storage"]) do
              "conservare in frigorifero" <> _ ->
                Map.merge(food, %{
                  "storage" => "fridge",
                  "storage_source" => seller["url"],
                  "storage_estimated" => false
                })

              _ ->
                food
            end

          %{result | food: food}

        result ->
          result
      end
    else
      %{status: :retail_review}
    end
  end

  defp evaluate(p, labels) do
    reading = if labels, do: OffProof.reading(p)
    tables = if reading, do: OffProof.tables(), else: ArchivePhotos.tables()
    {p, photo} = ArchivePhotos.with_table(p, p["code"], tables)
    f = Barcode.draft(p, p["code"])

    f =
      if photo,
        do:
          Map.merge(f, %{
            "unit" => photo,
            "nutrition_revision" => p["last_modified_t"],
            "nutrition_note" => "Valori per 100 #{photo} letti sulla foto OFF."
          }),
        else: f

    issue =
      cond do
        (f["sugars"] || 0) > (f["carbs"] || 0) + 1 or
          (f["saturated"] || 0) > (f["fat"] || 0) + 1 or
            Enum.sum(for k <- ~w(protein carbs fat fiber salt), do: f[k] || 0) > 104 ->
          "components"

        p["conflict"] == true or
            Enum.any?(List.wrap(p["data_quality_errors_tags"]), &String.contains?(&1, "100g")) ->
          "table"

        (photo != nil or not Barcode.missing_unit?(p)) and
            (is_nil(f["unit"]) or not Barcode.serving_matches?(p, f["unit"])) ->
          "unit"

        true ->
          nil
      end

    row =
      f
      |> Map.take(
        ~w(barcode source name ingredients brand unit pack sales_name nutrition_note kcal protein carbs fat) ++
          Dispensa.Nutrients.keys()
      )
      |> Map.merge(%{
        "store" => List.first(p["shops"]) || "Altro",
        "nutrition_issue" => issue,
        "ingredients_n" => p["ingredients_n"],
        "unknown_ingredients_n" => p["unknown_ingredients_n"],
        "category" => Enum.join(p["categories_tags"] || [], " ")
      })

    row = if p["staple_type"], do: Map.put(row, "staple_type", p["staple_type"]), else: row

    row =
      if p["panel_allergens"] not in [nil, ""],
        do: Map.put(row, "allergens", p["panel_allergens"]),
        else: row

    d = if labels, do: PublicProduct.assess_off(row, p), else: PublicProduct.assess(row)

    if d.stage == :classified do
      food =
        d.food
        |> Map.drop(~w(retail_category))
        |> Map.merge(%{
          "id" => "off-" <> p["code"],
          "also_at" => Map.new(Enum.drop(p["shops"], 1), &{&1, f["source"]}),
          "gluten" => f["gluten"],
          "added_at" => if(labels, do: 1_798_329_600, else: 1_798_243_200)
        })

      food =
        if labels && (photo || reading) do
          url = ArchivePhotos.url(p["code"], tables)

          food =
            if photo,
              do:
                Map.merge(food, %{
                  "nutrition_revision" => p["last_modified_t"],
                  "nutrition_photo" => url
                }),
              else: food

          url =
            if reading && reading["ingredient_image"],
              do:
                ArchivePhotos.url(p["code"], %{
                  p["code"] => %{"image" => reading["ingredient_image"]}
                }),
              else: url

          food =
            if reading && reading["ingredients"] == food["ingredients"] &&
                 food["ingredients"] != "" do
              Map.merge(food, %{
                "ingredients_photo" => url,
                "ingredients_revision" => p["last_modified_t"],
                "pack" => reading["pack"] || food["pack"]
              })
            else
              food
            end

          if reading && reading["storage"],
            do:
              Map.merge(food, %{
                "storage" => reading["storage"],
                "storage_source" => url,
                "storage_estimated" => false
              }),
            else: food
        else
          if photo, do: Map.put(food, "nutrition_revision", p["last_modified_t"]), else: food
        end

      food = if food["ingredients"] != "", do: Map.delete(food, "vegan_claim"), else: food
      %{status: :classified, food: food, categories: p["categories_tags"] || []}
    else
      %{status: d.stage, reasons: d.reasons, issue: issue}
    end
  end
end

{options, [input, output]} =
  OptionParser.parse!(System.argv(),
    strict: [labels: :boolean, staples: :boolean, panels: :boolean]
  )

ReviewOff.run(
  input,
  output,
  options[:labels] == true,
  options[:staples] == true,
  options[:panels] == true
)
