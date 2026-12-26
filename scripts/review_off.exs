defmodule ReviewOff do
  alias Dispensa.{Barcode, Catalog}
  alias Dispensa.Discovery.{ArchivePhotos, ArchiveRecovery, PublicProduct}
  alias Dispensa.Culinary.Label

  def run(input, output) do
    known =
      MapSet.new(
        for {path, f} <- Catalog.source_cards(),
            Path.basename(path) != "off_italia.json",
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
            p = Jason.decode!(line)
            code = p["code"]

            result =
              cond do
                !is_binary(code) or Barcode.normalize(code) != code -> %{status: :invalid}
                key(code) in known -> %{status: :known}
                true -> assess(p)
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

  def assess(p) do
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

      panel == "" and not Regex.match?(~r/\b(?:vegan[oaie]?|100\s*%\s*vegetal[ei])\b/iu, name) and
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
        evaluate(p)
    end
  end

  defp evaluate(p) do
    {p, photo} = ArchivePhotos.with_table(p, p["code"])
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

    d = PublicProduct.assess(row)

    if d.stage == :classified do
      food =
        d.food
        |> Map.drop(~w(retail_category))
        |> Map.merge(%{
          "id" => "off-" <> p["code"],
          "also_at" => Map.new(Enum.drop(p["shops"], 1), &{&1, f["source"]}),
          "gluten" => f["gluten"],
          "added_at" => 1_798_243_200
        })

      food = if photo, do: Map.put(food, "nutrition_revision", p["last_modified_t"]), else: food
      food = if food["ingredients"] != "", do: Map.delete(food, "vegan_claim"), else: food
      %{status: :classified, food: food, categories: p["categories_tags"] || []}
    else
      %{status: d.stage, reasons: d.reasons, issue: issue}
    end
  end
end

ReviewOff.run(hd(System.argv()), List.last(System.argv()))
