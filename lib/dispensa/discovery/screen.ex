defmodule Dispensa.Discovery.Screen do
  @moduledoc """
  Only nutritionally complete products with positive vegan evidence reach
  the catalogue. An index entry alone is never sufficient.
  """
  alias Dispensa.{Barcode, GenericNutrition}
  alias Dispensa.Culinary.Label
  alias Dispensa.Discovery.{ArchiveForms, ArchiveRecovery, ArchiveRefusals, Client}
  @animals ~w(en:milk en:eggs en:crustaceans en:molluscs en:fish)
  @conflicts ~w(en:non-vegan en:maybe-vegan en:vegan-status-unknown en:non-vegetarian en:maybe-vegetarian en:vegetarian-status-unknown)
  @missing ~r/\b(inserire|unknown|none|null|ingredients|incomplet\w*|non disponibile|da compilare|non indicat\w*)\b/iu

  # Keep the draft and the reason for rejected/incomplete matches. The
  # public catalogue may only use an exact EAN from the trusted index.
  def from_off(record, body) do
    code = record["barcode"]

    case Jason.decode(body) do
      {:ok, %{"status" => 1, "product" => %{"code" => ^code} = p}} ->
        evaluate(record, p, code)

      {:ok, %{"status" => 0}} ->
        :missing

      _ ->
        {:error, :format}
    end
  end

  defp evaluate(record, p, code) do
    tags = List.wrap(p["ingredients_analysis_tags"])
    labels = List.wrap(p["labels_tags"])
    draft = Barcode.draft(p, code)
    label = "en:vegan" in labels

    trusted =
      record["verdict"] in ~w(ingredients label) and
        record["source"] == Client.page_url(code) and Barcode.normalize(code) == code

    food =
      Map.merge(draft, %{
        "name" => nonempty(draft["name"], record["name"]),
        "brand" => nonempty(draft["brand"], record["brand"]),
        "store" => record["store"],
        "also_at" => record["also_at"] || %{},
        "index_source" => record["source"],
        "estimated" => false,
        "vegan_label" => label,
        "id" => "off-" <> code
      })

    food =
      if Barcode.missing_unit?(p) do
        Map.merge(food, %{
          "estimated" => true,
          "unit_inferred" => true,
          "unit" => "g",
          "pack" => nil,
          "nutrition_note" => "Unità assente, base di 100 g presunta."
        })
      else
        food
      end

    # Do not require a separate vegan badge for an unambiguous parsed
    # list (e.g. apple puree with vitamin C). Never infer this from an
    # analysis tag alone or from an unknown/ambiguous additive.
    analysed = record["verdict"] in ["ingredients", "label"] and analysed?(p, food["ingredients"])

    food = estimate_missing(food, p)
    issue = nutrition_issue(food, p)

    cond do
      draft["verdict"] == "blocked" ->
        :blocked

      ArchiveRefusals.reason(code) != nil ->
        review(food, ArchiveRefusals.reason(code), issue)

      Enum.any?(
        List.wrap(p["categories_tags"]),
        &(&1 in ~w(en:pet-food en:dog-food en:cat-food en:bee-products en:dietary-supplements en:alcoholic-beverages en:baby-foods en:energy-drinks))
      ) ->
        review(food, "Verificare la destinazione d’uso.", issue)

      Label.issue(food) in [:description, :destination] ->
        review(food, "Verifica la denominazione e la destinazione d’uso.", issue)

      Label.issue(food) == :animal or conflicting?(p, trusted) or Barcode.blocked?(record["name"]) ->
        review(food, "Origine vegetale incerta. Controlla ingredienti e allergeni.", issue)

      issue != nil ->
        review(food, nil, issue)

      trusted ->
        admit_spesaveg(food, record["verdict"])

      Label.staple(food) != [] ->
        if Label.single_count?(p) and
             Enum.all?(~w(ingredients_text_it ingredients_text), fn key ->
               Label.staple(Map.put(food, "ingredients", p[key] || "")) != []
             end) do
          admit_off(food, "single")
        else
          review(food, "La composizione dichiarata richiede una verifica.", nil)
        end

      # A vegan analysis tag alone is never a label. If the ingredient
      # text is absent, require a matching explicit label in both sources.
      food["ingredients"] == "" and label and record["verdict"] == "label" and
        "en:vegan" in tags and "en:european-vegetarian-union-vegan" in labels ->
        admit_off(food, "label")

      food["ingredients"] == "" ->
        review(food, "Manca la lista degli ingredienti.", nil)

      true ->
        admit_off(Map.put(food, "analysed", analysed), "ingredients")
    end
  end

  # A positive index verdict supplies vegan evidence, never a transcribed
  # ingredient list. Check all original texts before discarding fragments.
  defp admit_spesaveg(food, verdict) do
    text = food["ingredients"]
    incomplete = incomplete_ingredients?(text) or not String.match?(text, ~r/\p{L}{3}/u)

    note =
      [
        food["nutrition_note"],
        "Idoneità vegana da SpesaVeg.",
        if(incomplete,
          do: "Lista ingredienti assente o incompleta. Verifica gli allergeni in etichetta."
        )
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.join(" ")

    food
    |> Map.merge(%{
      "spesaveg_verdict" => verdict,
      "evidence" => "spesaveg",
      "nutrition_note" => note,
      "ingredients" => if(incomplete, do: "", else: text),
      "gluten" => if(incomplete and food["gluten"] != true, do: nil, else: food["gluten"])
    })
    |> admit_off("spesaveg")
  end

  def conflicting?(p), do: conflicting?(p, false)

  defp conflicting?(p, trusted) do
    tags = List.wrap(p["ingredients_analysis_tags"]) ++ List.wrap(p["labels_tags"])

    Enum.any?(
      ~w(product_name product_name_it ingredients_text ingredients_text_it),
      &Barcode.blocked?(p[&1])
    ) or
      (trusted and
         Enum.any?(
           [p["ingredients_text"], p["ingredients_text_it"] | List.wrap(p["panels"])],
           &(is_binary(&1) and ArchiveRecovery.animal?(&1))
         )) or
      Enum.any?(
        tags,
        &(&1 in ~w(en:non-vegan en:non-vegetarian) or (not trusted and &1 in @conflicts))
      ) or
      animal_allergen_conflict?(p, trusted)
  end

  # OFF sometimes lists the same allergen both as an ingredient allergen and
  # as a trace. A positive SpesaVeg verdict and a legible, animal-free panel
  # permit the latter. An unexplained allergen still requires review.
  defp animal_allergen_conflict?(p, trusted) do
    traces = List.wrap(p["traces_tags"])

    panels =
      Enum.filter(
        [p["ingredients_text_it"], p["ingredients_text"]],
        &(is_binary(&1) and String.trim(&1) != "")
      )

    explained =
      trusted and panels != [] and
        Enum.all?(panels, &(not incomplete_ingredients?(&1) and not ArchiveRecovery.animal?(&1)))

    Enum.any?(List.wrap(p["allergens_tags"]), fn tag ->
      tag in @animals and not (explained and tag in traces)
    end)
  end

  def analysed?(p, ingredients) do
    "en:vegan" in List.wrap(p["ingredients_analysis_tags"]) and p["unknown_ingredients_n"] == 0 and
      is_integer(p["ingredients_n"]) and p["ingredients_n"] > 0 and
      not Regex.match?(
        ~r/\b(?:e[\s-]?\d{3,4}|aromi?|mono[-\s]+(?:e|and)[-\s]+diglicerid\w*|monoglicerid\w*|diglicerid\w*|flavour\w*|flavor\w*)\b/iu,
        ingredients
      )
  end

  # Barcode.draft also returns nil for malformed and out-of-range values.
  # A rejected measurement must never be replaced by a plausible average.
  defp estimate_missing(food, p) do
    panel = p["nutriments"] || %{}
    fields = ~w(energy-kcal_100g proteins_100g carbohydrates_100g fat_100g fiber_100g)

    valid =
      is_map(panel) and
        Enum.all?(
          Enum.zip(~w(kcal protein carbs fat fiber), fields),
          fn {key, raw} -> is_number(food[key]) or is_nil(panel[raw]) end
        )

    if valid and p["nutrition_data_per"] != "prepared" and p["nutrition_data_prepared"] != "on" do
      context = Map.put(food, "off_categories", List.wrap(p["categories_tags"]))

      case GenericNutrition.for_recipes(context) do
        %{"generic_nutrition_fields" => _} = estimated -> estimated
        _ -> food
      end
    else
      food
    end
  end

  defp nutrition_issue(food, p) do
    names = [
      {"kcal", "calorie"},
      {"protein", "proteine"},
      {"carbs", "carboidrati"},
      {"fat", "grassi"}
    ]

    missing = for {key, name} <- names, is_nil(food[key]), do: name

    flagged =
      Enum.any?(List.wrap(p["data_quality_errors_tags"]), fn tag ->
        is_binary(tag) and String.contains?(tag, "100g") and
          String.contains?(tag, ~w(energy proteins carbohydrates fat total-nutriments)) and
          not String.contains?(tag, "prepared")
      end)

    cond do
      missing != [] ->
        "Per 100 g/ml mancano i dati su " <> Enum.join(missing, ", ") <> "."

      is_nil(food["unit"]) ->
        "Unità mancante o discordante. Verifica se i valori sono per 100 g o 100 ml."

      not Barcode.serving_matches?(p, food["unit"]) ->
        "Unità discordanti fra confezione e porzione."

      flagged or not valid_macros?(food) ->
        "Valori nutrizionali incoerenti. Confrontali con l’etichetta."

      true ->
        nil
    end
  end

  defp admit_off(food, evidence) do
    # In the label-only case keep the ingredients field empty. Never invent
    # ingredients or use a label to override a conflicting ingredient list.
    case admit(food, evidence) do
      {:ok, item} -> {:ok, item |> Map.put("off_checked", true) |> Map.put("evidence", evidence)}
      :review -> review(food, "Ingredienti da confermare sulla confezione.", nil)
      :blocked -> :blocked
    end
  end

  defp review(food, reason, issue) do
    # Only retain the useful public fields, even if OFF sent a long page.
    fields =
      food
      |> Map.take(
        ~w(kcal protein carbs fat unit pack gluten source sales_name unit_inferred estimated nutrition_note nutrition_source generic_nutrition_fields generic_nutrition_source weight_basis sale_pack) ++
          Dispensa.Nutrients.keys()
      )
      |> Map.put("ingredients", String.slice(food["ingredients"], 0, 3000))
      |> Map.put("nutrition_checked", is_nil(issue))
      |> Map.put("reason", Enum.join(Enum.reject([issue, reason], &is_nil/1), " "))

    {:review, fields}
  end

  defp nonempty("", default), do: default
  defp nonempty(value, _), do: value

  # This ground flax label explicitly excludes raw use. Keep the restriction
  # even on older runtime discoveries and on future OFF refreshes.
  def requires_cooking?(food),
    do: food["requires_cooking"] == true or food["barcode"] == "4056489449980"

  # Older catalogue entries can predate validation at ingestion.
  def incomplete_ingredients?(text) do
    # A quantitative inequality on a label (for example "<1%") is complete.
    checked = String.replace(text, ~r/[<>]\s*\d+(?:[.,]\d+)?\s*%/u, "")
    # An English organic certification after the list is not a placeholder.
    listed = String.replace(text, ~r/\ball ingredients are (?:biodynamic|organic)\b/iu, "")
    String.match?(listed, @missing) or String.contains?(checked, ["…", "...", "<", ">"])
  end

  # A precise plant name plus an explicit OFF label. Do not copy the name
  # into the ingredients field: there is no transcribed list to display.
  def single?(%{"archive" => true, "evidence" => "single"} = food),
    do: Label.staple(food) != [] or ArchiveForms.single(food) != nil

  def single?(%{"evidence" => "single"} = f), do: Label.staple(f) != []
  def single?(_), do: false

  def unlisted?(%{"menu_form" => true} = f),
    do: Dispensa.MenuForms.confirmed?(f) or unlisted?(Map.delete(f, "menu_form"))

  def unlisted?(%{
        "evidence" => "spesaveg",
        "id" => id,
        "barcode" => code,
        "spesaveg_verdict" => verdict,
        "index_source" => source
      }) do
    is_binary(code) and id in ["off-" <> code, "cf-" <> code] and verdict in ~w(label ingredients) and
      source == Client.page_url(code) and Barcode.normalize(code) == code
  end

  def unlisted?(food) do
    single?(food) or (food["evidence"] == "label" and ArchiveForms.labelled(food) != nil)
  end

  def admit(f),
    do:
      admit(
        GenericNutrition.for_recipes(f),
        if(unlisted?(f), do: f["evidence"], else: "ingredients")
      )

  # Only the offline join can verify a page without a valid GTIN. That page
  # remains addressable by URL and ID, never by scanning or receipt matching.
  def admit_archive(%{"archive" => true, "id" => "off-" <> code} = f) do
    reference =
      is_nil(f["barcode"]) and f["source"] == "https://it.openfoodfacts.org/product/" <> code

    evidence =
      if f["vegan_label"] == true and f["ingredients"] == "" and
           (is_binary(f["vegan_mark"]) or is_binary(f["vegan_claim"])),
         do: "label",
         else: if(unlisted?(f), do: f["evidence"], else: "ingredients")

    admit(GenericNutrition.for_recipes(f), evidence, reference)
  end

  @doc """
  A product added from its page. The page can lack the barcode, and a claim
  printed on the pack or in the name counts as the vegan label.
  """
  def admit_link(f, evidence) do
    f
    |> GenericNutrition.for_recipes()
    |> Map.put("vegan_label", is_binary(f["vegan_claim"]))
    |> admit(evidence, true)
  end

  defp admit(f, evidence, reference \\ false) do
    f = if is_nil(f["ingredients"]), do: Map.put(f, "ingredients", ""), else: f
    ingredients = f["ingredients"]
    {verdict, _} = Barcode.classify(ingredients)
    issue = Label.issue(f)
    single = evidence in ["ingredients", "single"] and Label.staple(f) != []
    evidence = if single, do: "single", else: evidence

    cond do
      issue == :animal ->
        :blocked

      issue != nil ->
        :review

      requires_cooking?(f) ->
        :review

      single and
          (f["vegan"] == false or f["verdict"] == "blocked" or
             (is_binary(f["allergens"]) and
                Dispensa.Discovery.PublicProduct.animal_allergen?(f["allergens"]))) ->
        :blocked

      verdict == "blocked" or Barcode.blocked?(f["name"]) or
          ArchiveRecovery.animal?(ingredients || "") ->
        :blocked

      not is_binary(f["name"]) or not is_binary(ingredients) or not is_binary(f["brand"]) ->
        :review

      (evidence == "ingredients" and String.length(String.trim(ingredients)) not in 2..2500) or
        String.length(f["name"]) not in 2..145 or String.length(f["brand"]) > 100 ->
        :review

      (evidence == "ingredients" and not String.match?(ingredients, ~r/\p{L}{3}/u)) or
          incomplete_ingredients?(ingredients) ->
        :review

      not valid_macros?(f) or f["unit"] not in ["g", "ml"] ->
        :review

      not reference and not is_binary(Barcode.normalize(f["barcode"])) ->
        :review

      evidence == "spesaveg" and (not unlisted?(f) or ArchiveRecovery.animal?(ingredients)) ->
        :review

      not single and evidence != "spesaveg" and verdict != "compatible" and
        f["vegan_label"] != true and
        f["analysed"] != true and
          not (evidence == "ingredients" and Dispensa.FoodIdentity.Simple.single_ingredient?(f)) ->
        :review

      true ->
        food =
          f
          |> Map.drop(["reason", "verdict", "vegan_label", "analysed"])
          |> Map.put("discovered", true)

        {:ok, if(single, do: Map.put(food, "evidence", "single"), else: food)}
    end
  end

  def valid_macros?(f) do
    p = f["protein"]
    c = f["carbs"]
    fat = f["fat"]
    k = f["kcal"]

    Enum.all?([p, c, fat], &(is_number(&1) and &1 >= 0 and &1 <= 100)) and
      is_number(k) and k > 0 and k <= 950 and p + c + fat <= 102 and
      coherent_energy?(f, k, 4 * p + 4 * c + 9 * fat)
  end

  # Some generic foods (e.g. bran) get significant energy from fibre.
  # Only use this correction with a numeric fibre value on a sourced estimate.
  defp coherent_energy?(f, kcal, macros) do
    tolerance = max(40, kcal * 0.25)

    abs(kcal - macros) <= tolerance or
      (is_list(f["generic_nutrition_fields"]) and is_number(f["fiber"]) and
         f["fiber"] >= 0 and f["fiber"] <= 100 and
         abs(kcal - macros - 2 * f["fiber"]) <= tolerance)
  end

  # Keep the original id for voting, recipes, diary and stock.
  def tokens(f) do
    name = String.downcase("#{f["brand"]} #{f["name"]}") |> String.replace(~r/[^\p{L}\d]+/u, "")

    # Draining affects recipe quantities, not the identity of the jar sold.
    pack = f["pack"] || if(f["weight_basis"] == "drained", do: f["sale_pack"])
    size = if is_number(pack) and pack == round(pack), do: round(pack), else: pack

    [f["barcode"], f["source"], "#{name}/#{size}#{f["unit"]}"]
    |> Enum.reject(&(&1 in [nil, ""]))
  end

  def known(foods), do: foods |> Map.values() |> Enum.flat_map(&tokens/1) |> MapSet.new()
  def known?(seen, food), do: Enum.any?(tokens(food), &MapSet.member?(seen, &1))
end
