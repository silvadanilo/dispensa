defmodule Dispensa.Discovery.PublicProduct do
  @moduledoc """
  Common boundary for normalized public observations. Adapters only decode
  source fields. A listing is neither a declaration of suitability nor a meal.
  No writes, fuzzy identity matches, or access to personal kitchens.
  """
  alias Dispensa.{Barcode, MenuForms}
  alias Dispensa.Culinary.Label
  alias Dispensa.Discovery.{ArchiveRecovery, ArchiveRefusals, Observation, Screen}

  @fields ~w(staple_type name brand source ingredients allergens unit kcal protein carbs fat store pack requires_cooking unit_inferred estimated nutrition_note)
  @claim ~r/\b(?:vegan[oaie]?|100\s*%\s*vegetal[ei])\b/iu
  @negative ~r/\b(?:non|no|not)\s+(?:adatt\w*\s+(?:ai\s+)?)?vegan\w*\b/iu
  @not_food ~r/\b(?:integrator\w*|supplement\w*|per (?:cani|gatti)|cosmetic\w*|mangim\w*|energy drink|bevanda energetica|prima infanzia|omogeneizzat\w*)\b/iu

  def assess(row) do
    row |> decide() |> Map.put(:observation, Observation.from(row))
  end

  @doc "Evaluate a retailer observation, including any verified package transcription."
  def assess_retail(row) do
    proof = if Dispensa.Discovery.RetailLabels.verified_panel?(row), do: :panel
    row |> decide(proof, true) |> Map.put(:observation, Observation.from(row))
  end

  # Only the offline adapter supplies the original OFF record. Never take
  # proof fields from a personal draft or an arbitrary normalized row.
  def assess_off(row, raw) do
    proof = Dispensa.Discovery.OffProof.label(raw)

    match = row["barcode"] == raw["code"] and row["name"] == raw["product_name"]

    cond do
      match and row["ingredients"] == "" and proof != nil ->
        decide(row, proof)

      match and Dispensa.Discovery.OffProof.verified_panel?(raw, row["ingredients"]) ->
        decide(row, :panel)

      true ->
        assess(row)
    end
  end

  defp decide(row), do: decide(row, nil)

  defp decide(row, proof, retail? \\ false) do
    code = Barcode.normalize(row["barcode"])
    id = identity(row, code)

    refusal =
      if retail?, do: ArchiveRefusals.retail_reason(code, row), else: ArchiveRefusals.reason(code)

    name = text(row["name"])
    ingredients = text(row["ingredients"])
    category = text(row["category"])
    claim = name =~ @claim and not Regex.match?(@negative, name)
    source = text(row["source"])

    item =
      row
      |> Map.take(@fields)
      |> then(fn item ->
        cond do
          retail? and proof == :panel ->
            Map.merge(item, Map.take(row, ~w(piece_count storage)))

          retail? and row["retail_declared"] == true ->
            Map.merge(
              item,
              Map.take(
                row,
                ~w(retail_declared storage weight_basis sale_pack oil_basis_inferred nutrition_basis quantity description nutrition_source)
              )
            )

          retail? and is_binary(row["retail_reference"]) ->
            Map.merge(
              item,
              Map.take(
                row,
                ~w(retail_reference nutrition_source weight_basis storage sale_pack as_sold_nutrition prepared_brew generic_nutrition_fields generic_nutrition_source)
              )
            )

          retail? and row["estimated"] == true and row["weight_basis"] == "edible" ->
            Map.merge(item, Map.take(row, ~w(nutrition_source weight_basis storage sale_pack)))

          retail? and row["weight_basis"] == "drained" ->
            Map.put(item, "weight_basis", "drained")

          true ->
            item
        end
      end)
      |> Label.put_sales_name(row["sales_name"])
      |> Map.merge(Dispensa.Nutrients.personal(row))
      |> Map.merge(%{
        "id" => id,
        "name" => name,
        "ingredients" => ingredients,
        "brand" => text(row["brand"]),
        "source" => source,
        "barcode" => code,
        "retail_category" => category,
        "archive" => true,
        "manual_only" => true,
        "public_label" => true,
        "evidence" => if(claim and ingredients == "", do: "label", else: "ingredients")
      })

    item = if claim, do: Map.put(item, "vegan_claim", "nome"), else: item

    item =
      case {item["unit"], row["nutrition_basis"]} do
        {nil, "100" <> unit} when unit in ["g", "ml"] -> Map.put(item, "unit", unit)
        _ -> item
      end

    item =
      if item["unit"] in [nil, ""] and is_nil(row["nutrition_issue"]) do
        Map.merge(item, %{
          "unit" => "g",
          "unit_inferred" => true,
          "estimated" => true,
          "pack" => nil,
          "nutrition_note" => "Unità della tabella assente, base di 100 g presunta."
        })
      else
        item
      end

    item =
      if is_map(proof) do
        note =
          Enum.join(
            Enum.reject(
              [
                item["nutrition_note"],
                proof["note"],
                "Lista ingredienti assente. Controlla gli allergeni in etichetta."
              ],
              &is_nil/1
            ),
            " "
          )

        item
        |> Map.merge(Map.delete(proof, "note"))
        |> Map.put("evidence", "label")
        |> Map.put("nutrition_note", note)
      else
        item
      end

    simple = Label.denomination(item) != nil
    single = simple and Label.staple(item) != []
    item = if simple, do: Map.put(item, "evidence", "single"), else: item

    item =
      if simple and item["staple_type"] in ~w(dry_durum_pasta dry_couscous wheat_flour) do
        wheat = if item["staple_type"] == "wheat_flour", do: "grano", else: "grano duro"
        Map.merge(item, %{"gluten" => true, "allergens" => wheat <> ", frumento, glutine"})
      else
        item
      end

    exclusion = if retail?, do: Dispensa.Discovery.RetailFacts.excluded(row)

    # A name, aisle, merchant or matching GTIN never overrides a contrary panel.
    issues =
      for {reason, true} <- [
            protected:
              row["receipt_confirmation"] == true or row["manual_only"] == true or
                row["personal"] == true or
                String.starts_with?(text(row["id"]), "my-") or row["duplicate_of"] != nil,
            identity: id == nil or source == "" or name == "" or not is_nil(refusal),
            destination: exclusion == :destination or name =~ @not_food or category =~ @not_food,
            alcohol: exclusion == :alcohol,
            animal:
              exclusion == :animal or row["vegan"] == false or
                row["verdict"] in ["review", "blocked"] or
                name =~ @negative or ArchiveRecovery.animal?(ingredients) or
                Barcode.blocked_name?(item) or
                conflicting_allergens?(row, ingredients, retail?),
            ingredients:
              (row["sales_name"] != nil and not is_binary(row["sales_name"])) or
                (simple and not Label.single_count?(row)) or
                (not is_nil(row["ingredients"]) and not is_binary(row["ingredients"])) or
                (not is_nil(row["allergens"]) and not is_binary(row["allergens"])) or
                row["ingredients_checked"] == false or Screen.incomplete_ingredients?(ingredients) or
                (not simple and not claim and is_nil(proof) and not compatible?(ingredients) and
                   not (retail? and MenuForms.pure_erythritol?(item))),
            nutrition:
              (simple and not single) or row["nutrition_issue"] != nil or
                row["nutrition_checked"] == false or
                row["nutrition_basis"] not in [nil, "100g", "100ml"] or
                (row["nutrition_basis"] != nil and
                   {row["nutrition_basis"], item["unit"]} not in [{"100g", "g"}, {"100ml", "ml"}]) or
                not (Screen.valid_macros?(item) or MenuForms.resolved_macros?(item)),
            unit: item["unit"] not in ["g", "ml"],
            pack: not (is_nil(item["pack"]) or (is_number(item["pack"]) and item["pack"] > 0))
          ],
          do: reason

    issues =
      case Label.issue(item) do
        nil -> issues
        reason -> Enum.uniq([reason | issues])
      end

    if issues == [] do
      MenuForms.decision(item)
    else
      # Keep failed observations outside the automatic archive path, even if
      # the caller subsequently asks for a second classification.
      %{
        food: Map.drop(item, ~w(archive public_label)),
        stage: :review,
        reasons: issues,
        route: nil,
        attempted: []
      }
    end
  end

  # Supplier IDs belong to one dataset. Only an absent GTIN may use this
  # local reference. A supplied but invalid barcode needs review.
  defp identity(_row, code) when is_binary(code), do: "public-" <> code

  defp identity(row, nil) do
    dataset = text(row["dataset"])
    ref = row["external_id"]

    if row["barcode"] in [nil, ""] and dataset != "" and
         (is_integer(ref) or text(ref) != "") do
      "public-ref-" <> Base.url_encode64(Jason.encode!([dataset, to_string(ref)]), padding: false)
    end
  end

  defp text(v) when is_binary(v), do: String.trim(v)
  defp text(_), do: ""

  # Retailer allergen tables sometimes put the status after the allergen.
  # Match the entire cell, never a trailing absence after a different allergen.
  @absent_cell ~r/^\s*(latte|uova|pesce|crostacei|molluschi|lattosio)(?: e prodotti a base di \1)?(?: \(incluso lattosio\))?\s*:?\s*assent[ei]\.?\s*$/iu

  # Some exports label a repeated precaution as "Contiene". Reconcile
  # only an exact echo of the same list and warning from the panel; keep
  # the retailer's original fields. Any additional allergen still counts.
  defp conflicting_allergens?(row, ingredients, retail?) do
    allergens = text(row["allergens"])

    if retail? and animal_allergen?(allergens) and ingredients != "" do
      case Regex.run(
             ~r/^contiene\s*:\s*([\p{L} ,]+?)\s+(può contenere (?:tracce di )?([\p{L} ,]+))\.?$/iu,
             allergens
           ) do
        [_, listed, notice, possible] ->
          tokens = fn words ->
            String.split(String.downcase(words), ~r/\s*(?:,| e )\s*/u, trim: true)
          end

          tokens.(listed) != tokens.(possible) or
            not String.ends_with?(
              String.downcase(String.trim_trailing(ingredients, ".")),
              String.downcase(notice)
            )

        _ ->
          not (row["vegan_statement"] == "Adatto ai vegani" and
                 allergens =~
                   ~r/^contiene\s*:\s*lattosio(?:,\s*(?:avena|soia|mandorle|frumento|glutine))*\s+senza lattosio$/iu and
                 ingredients =~ ~r/\b(?:avena|soia|mandorle|frumento)\b/iu)
      end
    else
      animal_allergen?(allergens)
    end
  end

  def animal_allergen?(text) do
    text
    |> String.replace(
      ~r/\b(contiene|potrebbe contenere|può contenere|puo contenere|possono contenere|non contiene|senza|tracce di)\b\s*:?/iu,
      ";\\1 "
    )
    |> String.split(~r/[;\n]/u, trim: true)
    |> Enum.any?(fn clause ->
      not Regex.match?(
        ~r/^\s*(?:potrebbe|può|puo|possono|non contiene|senza|tracce di)\b/iu,
        clause
      ) and
        not (clause =~ @absent_cell) and ArchiveRecovery.animal?(clause)
    end)
  end

  def compatible?(text) do
    not ArchiveRecovery.animal?(text) and compatible_words?(Label.panel(text))
  end

  # Only remove established neutral ingredients when testing vocabulary.
  # The entire original panel has already been checked for animal content.
  # Translate a closed vocabulary only for classification. Keep the original
  # panel on the product, including any trace notice.
  defp french_bakery(text) do
    text
    |> String.replace(~r/\bfarine de blé(?: malté)?\b/iu, "farina di frumento")
    |> String.replace(~r/\bhuile d['’ ]olive\b/iu, "olio di oliva")
    |> String.replace(~r/\bhuile de palme\b/iu, "olio")
    |> String.replace(~r/\bl[eé]vure de bière\b/iu, "lievito")
    |> String.replace(~r/\bciboulette\b/iu, "erbe")
    |> String.replace(~r/\bsel\b/iu, "sale")
    |> String.replace(~r/\bpeut contenir (?:des )?graines de s[ée]same,? soja\.?$/iu, "")
  end

  defp compatible_words?(text) do
    reviewed =
      french_bakery(text)
      |> String.replace(
        ~r/\b(?:senza glutine|sale marino|acid[oi] (?:ascorbico|citrico)|ascorbato di sodio|cloruro di (?:calcio|magnesio)|solfato di calcio|nigari|coagulant[ei]|lecitin[ae] di (?:soia|girasole)|carbonato di calcio|fosfato tricalcico|gomma di (?:guar|xantano)|stabilizzant[ei]|correttor[ei] di acidità|antiossidant[ei]|agenti lievitanti|emulsionanti|agente coagulante|agente di coagulazione)\b/iu,
        " "
      )
      |> String.replace(
        ~r/\b(?:italian[oaie]|biologic[oaie]|rimacinat[oa]|semolino|macinat[ao]|tipo|manitoba|decorticata|integrali|fermenti vegetali|fiocchi|fiocco|granella|purea|succo|polpa|fibre? (?:di )?(?:pisello|avena|agrumi)|crusca|glutine di frumento)\b/iu,
        " "
      )
      |> String.replace(
        ~r/\b(?:arom[ai](?: natural[ei])?|emulsionant[ei]\s*:\s*mono e digliceridi degli acidi grassi)\b/iu,
        ""
      )
      |> String.replace(
        ~r/\b(?:e[\s-]?(?:300|330|296|202|211|471|472[a-f]?|500|501)|acidificante|correttore di acidità|agente lievitante|antiossidante|emulsionante|stabilizzante)\b/iu,
        ""
      )
      |> String.replace(~r/\b(?:da agricoltura biologica|da coltivazione biologica)\b/iu, "")

    match?({"compatible", _}, Barcode.classify(reviewed)) or
      Dispensa.Culinary.PanelVocabulary.compatible?(reviewed)
  end
end
