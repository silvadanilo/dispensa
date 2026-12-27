defmodule Dispensa.Discovery.RetailLabels do
  @moduledoc """
  Resolve a variant of a mixed retailer listing or an incomplete public
  card from an independently read package and matching retailer listing.
  Only the versioned transcription is trusted, never a review or its score.
  """
  alias Dispensa.Barcode
  alias Dispensa.Discovery.{ArchiveRecovery, PublicProduct, Retail, Screen}

  @path Path.expand("../../../priv/discovery/retail-labels.json", __DIR__)
  @external_resource @path
  @labels File.read!(@path)
          |> Jason.decode!()
          |> Map.new(fn item ->
            {item["listing"]["source"], item}
          end)
  @archive for {_, %{"archive_match" => _} = entry} <- @labels,
               into: %{},
               do: {entry["product"]["barcode"], entry}
  @nutrients ~w(kcal protein carbs fat) ++ Dispensa.Nutrients.keys()
  @fields ~w(name barcode piece_count ingredients allergens storage nutrition_basis) ++ @nutrients

  def expand(rows) do
    sources = Enum.frequencies_by(rows, & &1["source"])
    observed = MapSet.new(rows, fn row -> code(row["barcode"]) end)

    Enum.flat_map(rows, fn row ->
      with %{"product" => product, "unresolved" => _} = proof <- @labels[row["source"]],
           true <- sources[row["source"]] == 1 and code(product["barcode"]) not in observed,
           true <- matches?(row, proof["listing"]),
           true <- sound?(product) do
        common = Map.put(row, "source_title", row["name"])
        remaining = Map.put(common, "name", proof["unresolved"])
        [remaining, variant(common, proof)]
      else
        _ -> [row]
      end
    end)
  end

  # Only an empty, shared SpesaVeg placeholder can use this fallback.
  # In both import paths the current retailer decisions have already taken
  # precedence. A photo links the GTIN to the official retailer table.
  def complete(
        {:pending,
         %{
           "archive" => true,
           "retail_hold" => true,
           "evidence" => "spesaveg",
           "ingredients" => "",
           "barcode" => barcode,
           "nutrition_issue" => "missing_table",
           "manual_only" => true
         } = f} = old
      ) do
    with %{"archive_match" => match, "listing" => listing} = proof <- @archive[barcode],
         true <- f["id"] == "public-" <> barcode and f["unit"] == "g",
         true <- Enum.all?(match, fn {k, value} -> f[k] == value end),
         true <-
           Enum.all?(
             @nutrients ++
               ~w(allergens pack piece_count personal receipt_confirmation duplicate_of vegan verdict nutrition_checked ingredients_checked),
             &is_nil(f[&1])
           ),
         true <- f["storage"] in [nil, "unknown"],
         row =
           listing
           |> Map.put("source_title", listing["name"])
           |> variant(proof)
           |> Retail.normalize(),
         true <- verified_panel?(row),
         decision = PublicProduct.assess_retail(row),
         reason when reason in [:approved, :panel, :claim] <- Retail.evidence(row, decision),
         %{stage: :classified, food: food} <- Retail.classify(row, decision),
         true <- food["id"] == f["id"] do
      card =
        food
        |> Map.merge(Map.take(f, ~w(added_at also_at spesaveg_verdict)))
        |> Map.merge(
          Map.take(
            row,
            ~w(source_title sales_name vegan_statement label_photo panel_source review_source review_published review_checked ingredients_source nutrition_source storage_source storage_estimated)
          )
        )
        |> Map.merge(%{
          "article_codes" => [listing["external_id"]],
          "index_source" => f["source"]
        })

      {:retail, card}
    else
      _ -> old
    end
  end

  def complete(card), do: card

  # Never treat a URL or an arbitrary import flag as a verified panel.
  # A changed ingredient, identity, weight or table invalidates the review.
  def verified_panel?(%{"review_source" => review, "source" => source} = row) do
    with %{"review" => ^review, "listing" => listing, "product" => product, "photo" => photo} =
           proof <-
           @labels[source] do
      row["source_title"] == listing["name"] and row["label_photo"] == photo and
        row["panel_source"] == data_source(proof) and
        row["nutrition_source"] == data_source(proof) and
        Enum.all?(Map.delete(listing, "name"), fn {key, value} -> row[key] == value end) and
        Enum.all?(@fields, &(row[&1] == product[&1])) and sound?(product)
    else
      _ -> false
    end
  end

  def verified_panel?(_), do: false

  defp code(code) when is_binary(code) or is_integer(code) do
    if valid = Barcode.normalize(String.trim(to_string(code))),
      do: String.trim_leading(valid, "0")
  end

  defp code(_), do: nil

  # A more recent retailer panel, even a partial or conflicting one, must
  # never be overwritten or accidentally applied to the other flavour.
  defp matches?(row, listing) do
    Enum.all?(listing, fn {k, v} -> row[k] == v end) and
      row["nutrition_issue"] == "missing_table" and
      Enum.all?(
        @nutrients ++ ~w(nutrition_basis weight_basis drained_g piece_count duplicate_of),
        &is_nil(row[&1])
      ) and
      Enum.all?(
        ~w(barcode source_code ingredients allergens sales_name category vegan_statement panel_source review_source),
        &(row[&1] in [nil, ""])
      ) and
      row["storage"] in [nil, "unknown"] and row["storage_text"] in [nil, ""] and
      row["personal"] != true and row["receipt_confirmation"] != true and
      not match?("my-" <> _, row["id"]) and row["manual_only"] != true and
      row["ingredients_checked"] != false and row["nutrition_checked"] != false and
      row["vegan"] != false and row["verdict"] not in ["blocked", "review"]
  end

  defp sound?(product) do
    not is_nil(code(product["barcode"])) and product["nutrition_basis"] == "100g" and
      Screen.valid_macros?(product) and is_binary(product["ingredients"]) and
      String.trim(product["ingredients"]) != "" and
      not Screen.incomplete_ingredients?(product["ingredients"]) and
      not ArchiveRecovery.animal?(product["ingredients"]) and
      not PublicProduct.animal_allergen?(product["allergens"] || "")
  end

  defp data_source(%{"archive_match" => _, "listing" => listing}), do: listing["source"]
  defp data_source(proof), do: proof["photo"]

  defp variant(row, proof) do
    source = data_source(proof)

    note =
      if proof["archive_match"] do
        "Valori per 100 g e allergeni dalla scheda #{row["store"]} (#{proof["checked"]}). Codice verificato sulla foto della confezione."
      else
        "Valori per 100 g dalla confezione fotografata da No Meat Reviews (#{proof["published"]}). Verifica eventuali cambi di ricetta."
      end

    row
    |> Map.drop(~w(estimated unit_inferred nutrition_issue source_code))
    |> Map.merge(Map.take(proof["product"], @fields))
    |> Map.merge(%{
      "review_source" => proof["review"],
      "review_published" => proof["published"],
      "review_checked" => proof["checked"],
      "label_photo" => proof["photo"],
      "ingredients_source" => source,
      "panel_source" => source,
      "nutrition_source" => source,
      "storage_source" => source,
      "storage_estimated" => false,
      "nutrition_note" => note
    })
  end
end
