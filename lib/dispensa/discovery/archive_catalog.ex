defmodule Dispensa.Discovery.ArchiveCatalog do
  @moduledoc """
  Offline selection for a release. Join the compact, sanitised OFF cards with
  the original evidence by exact OFF code. Only the compact card is exported.
  No connection to a kitchen, the network or an AI model.
  """
  alias Dispensa.{Bands, Barcode, Breakfasts, Plates, Stores}

  alias Dispensa.Discovery.{
    Archive,
    ArchiveChoices,
    ArchiveForms,
    ArchiveLabels,
    ArchiveRecovery,
    Screen
  }

  @fields ~w(name sales_name sales_name_conflict brand ingredients allergens traces gluten unit pack kcal protein fat carbs salt saturated sugars fiber)

  def build(items, links, reviews, catalog) do
    {rows, results} = audit(items, links, reviews, catalog)
    {rows, Enum.frequencies_by(Map.values(results), & &1.status)}
  end

  @doc "One outcome per OFF identity. Similar products with different codes stay distinct."
  def audit(items, links, reviews, catalog) do
    stores =
      for {shop, %{"store" => codes}} <- links, code <- codes, reduce: %{} do
        acc -> Map.update(acc, code, [shop], &[shop | &1])
      end

    known = Screen.known(catalog)
    words = ArchiveRecovery.vocabulary(reviews)

    {rows, results} =
      Enum.reduce(items, {[], %{}}, fn item, {rows, results} ->
        code = item["code"]
        if Map.has_key?(results, code), do: raise(ArgumentError, "Codice OFF ripetuto: #{code}")
        raw = Map.fetch!(reviews, code)
        shops = Enum.uniq(List.wrap(item["shops"]) ++ Enum.sort(Map.get(stores, code, [])))

        shops =
          case Enum.reject(shops, &(&1 == "Altro")) do
            [] -> ["Altro"]
            found -> found
          end

        result =
          if code in known or ("https://it.openfoodfacts.org/product/" <> code) in known or
               Map.has_key?(catalog, "off-" <> code),
             do: {:existing, nil},
             else: evaluate(Map.put(item, "shops", shops), raw)

        # A refusal is only final after a second reading of the full record.
        {result, second} =
          case result do
            {:existing, _} -> {result, nil}
            {:ok, _} -> {result, nil}
            refused -> recover(Map.put(item, "shops", shops), raw, words, refused)
          end

        {rows, status, detail} =
          case result do
            {:ok, %{"manual_only" => true} = food} ->
              {[food | rows], :catalog, :no_recipe}

            {:ok, food} ->
              {[food | rows], :accepted, food["evidence"]}

            {why, detail} ->
              {rows, why, detail}
          end

        entry = %{status: status, detail: detail, shops: shops, second: second}
        {rows, Map.put(results, code, entry)}
      end)

    {Enum.sort_by(rows, & &1["id"]), results}
  end

  # The manual catalogue accepts any identified vegan food with a reliable
  # table. A role needs facts read as they are, with the ordinary limits.
  # The products chosen by the owner come first, and only by hand.
  defp recover(item, raw, words, {status, detail} = refused) do
    case ArchiveChoices.read(item, raw) do
      {:ok, read, rule} ->
        with {:ok, food} <- manual(net_of_liquid(recovered(item, read), raw)),
             do: {{:ok, food}, %{rules: [rule], before: [status, detail]}}

      choice ->
        reread(item, raw, words, refused, form: choice != :form)
    end
  end

  defp reread(item, raw, words, {status, detail} = refused, opts) do
    case ArchiveRecovery.read(item, raw, words, opts) do
      {:ok, read, %{rules: rules, strict: strict}} ->
        food = recovered(item, read)
        role = if strict and is_nil(nutrition_issue(food, raw)), do: menu_role(food, raw)

        case role || manual(net_of_liquid(food, raw)) do
          {:ok, food} -> {{:ok, food}, %{rules: rules, before: [status, detail]}}
          :error -> {refused, %{obstacles: ["screen"]}}
        end

      {:error, obstacles} ->
        {refused, %{obstacles: Enum.map(obstacles, &obstacle/1)}}
    end
  end

  defp obstacle({reason, details}), do: "#{reason}: #{Enum.join(details, ", ")}"
  defp obstacle(reason), do: Atom.to_string(reason)

  @doc "Offline review only. The caller has joined a vetted CSV and OFF by code and panel."
  def reviewed(%{"review" => "compatibile", "code" => code} = raw, shops, words, legible) do
    item = %{
      "code" => code,
      "shops" => shops,
      "name" => raw["product_name"],
      "brand" => raw["brands"],
      "allergens" => Enum.join(raw["allergens_tags"] || [], ", "),
      "traces" => Enum.join(raw["traces_tags"] || [], ", ")
    }

    with true <- Regex.match?(~r/^\d{8,24}$/, code),
         :ok <- quality(raw),
         false <- Enum.any?(raw["panels"] ++ raw["names"], &ArchiveRecovery.animal?/1),
         false <-
           Enum.any?(raw["labels_tags"] || [], &(&1 in ["en:non-vegan", "en:non-vegetarian"])),
         false <-
           Enum.any?(
             raw["alerts"] || [],
             &(&1 in ~w(en:pet-food en:dog-food en:cat-food en:bee-products en:dietary-supplements))
           ),
         {:ok, read, meta} <- reviewed_read(item, raw, words, legible),
         true <- read["ingredients"] not in [nil, ""] and read["evidence"] == "ingredients",
         false <-
           Enum.any?(
             [read["name"], read["ingredients"], read["brand"]],
             &String.contains?(&1, "[omesso]")
           ),
         false <- Screen.incomplete_ingredients?(read["ingredients"]) do
      micro = Dispensa.Nutrients.from_off(raw) |> Map.drop(~w(fiber sugars saturated salt))
      # Parquet also exports calculated values without the API's ~ modifier.
      # Do not let these silently contribute to dietary totals.
      food =
        recovered(item, read)
        |> then(fn f -> if micro == %{}, do: f, else: Map.put(f, "off_micro", micro) end)
        |> Map.merge(%{
          "reviewed_off" => true,
          "added_at" => DateTime.to_unix(~U[2026-12-25 00:00:00Z]),
          "off_categories" => raw["alerts"] || [],
          "review_notes" => raw["notes"],
          "nutrition_revision" => raw["last_modified_t"]
        })

      food =
        case raw["nutriments"]["nova-group_100g"] do
          n when n in [1.0, 2.0, 3.0, 4.0] -> Map.put(food, "nova", trunc(n))
          _ -> food
        end

      role = if meta.strict and is_nil(nutrition_issue(food, raw)), do: menu_role(food, raw)
      role || manual(net_of_liquid(food, raw))
    else
      {:error, reasons} ->
        {:error,
         Enum.map(reasons, fn
           {r, _} -> r
           r -> r
         end)}

      _ ->
        {:error, [:source_or_ingredients]}
    end
  end

  def reviewed(_, _, _, _), do: {:error, [:revision]}

  defp reviewed_read(item, raw, words, legible) do
    case ArchiveRecovery.read(item, raw, words, reviewed_panel: true, legible: legible) do
      {:error, [{:missing_nutrition, _}]} -> ArchiveChoices.estimate_reviewed(item, raw)
      result -> result
    end
  end

  defp quality(raw) do
    cond do
      Enum.any?(raw["data_quality_errors_tags"] || [], &String.starts_with?(&1, "en:nutrition")) ->
        {:error, [:nutrition_conflict]}

      Enum.any?(
        raw["ingredients_analysis_tags"] || [],
        &(&1 in ~w(en:non-vegan en:non-vegetarian))
      ) ->
        {:error, [:off_non_vegan]}

      true ->
        :ok
    end
  end

  defp recovered(item, read) do
    draft = Archive.draft(item, "", [])

    Map.merge(read, %{
      "id" => "off-" <> item["code"],
      "barcode" => draft["barcode"],
      "source" => draft["source"],
      "store" => draft["store"],
      "also_at" => Map.new(tl(item["shops"]), &{&1, draft["source"]}),
      "archive" => true,
      "added_at" => DateTime.to_unix(~U[2026-12-23 00:00:00Z])
    })
  end

  # The net weight of preserved vegetables counts the brine, the vinegar or the
  # oil. Take the drained grams from the label, or leave the pack unknown.
  @preserved ~r/^(?:(?:bio|biologic[ihe]+|i|le|bonduelle|d'amico|tris di|mix di|insalata di) )*(?:oliv[ae]\b|oliv\b|l'oliva|capper|mais\b|cec[ie]\b|fagiol|borlott|cannellin|lenticchi|pisell|lupin|cetriol|cipollin|funghi|champignon|carciof|cuori di carciof|pomodori secchi|peperon|melanzan|friariell|zucchin|barbabietol|crauti|giardiniera|asparag|weiße bohnen|grüne oliven|edamame|legumi)/iu
  @liquid ~r/(?<!con )\b(?:acqua|water|wasser|eau|salamoia|aceto|olio)\b/iu
  @spare ~r/\b(?:surgelat\w*|congelat\w*|snack|snak|chips|farin\w*|hummus|crema|pasta)\b/iu
  @drained_pair ~r/(\d+)\s*gr?\b\D*?(?:sgocciolat[oaie]\D*(\d+)\s*gr?|(\d+)\s*gr?\s*(?:sgocciolat|drained))/iu

  defp net_of_liquid(%{"unit" => "g"} = food, raw) do
    text = food["ingredients"]

    if food["name"] =~ @preserved and text =~ @liquid and food["kcal"] < 400 and
         not Regex.match?(@spare, food["name"]) and
         not Regex.match?(~r/\b(?:surgelat|congelat|farin)\w*/iu, text) do
      grams =
        with [_ | found] <- Regex.run(@drained_pair, raw["quantity"] || ""),
             [net, grams] <- found |> Enum.reject(&(&1 == "")) |> Enum.map(&String.to_integer/1),
             true <- grams > 0 and grams < net,
             do: {net, grams},
             else: (_ -> nil)

      case grams do
        {net, grams} -> Map.merge(food, %{"pack" => grams, "net_g" => net, "drained_g" => grams})
        nil -> Map.merge(food, %{"pack" => nil, "weight_basis" => "drained"})
      end
    else
      food
    end
  end

  defp net_of_liquid(food, _), do: food

  # The second reading has already checked the vegan evidence and the table.
  defp manual(food) do
    if String.length(food["brand"]) <= 100 and String.length(food["ingredients"]) <= 5000,
      do: {:ok, Map.merge(food, %{"manual_only" => true, "discovered" => true})},
      else: :error
  end

  defp menu_role(food, raw) do
    known = Map.merge(food, %{"analysed" => true, "vegan_label" => true})

    known =
      if food["ingredients"] == "",
        do: evidence(known, true, Map.update(raw, "labels_tags", [], &List.wrap/1)),
        else: known

    with {:ok, checked} <- Screen.admit_archive(known),
         {:ok, _} = found <- assign_role(checked, raw["quantity"] || "") do
      found
    else
      _ -> nil
    end
  end

  @unit_warning "Unità mancante o discordante. Verifica se i valori sono per 100 g o 100 ml."
  @dimensions ~w(quantity product_quantity product_quantity_unit serving_size serving_quantity serving_quantity_unit)

  def select(item, raw) do
    case evaluate(item, raw) do
      {:ok, _} = result -> result
      {status, _} -> status
    end
  end

  defp evaluate(item, raw) when is_map(item) and is_map(raw) do
    item = Dispensa.Culinary.Label.from_off(item, raw)
    code = item["code"]
    reviewed = item["reason"] != nil and ArchiveLabels.resolves?(item, raw)

    missing_unit =
      item["reason"] == @unit_warning and is_nil(item["unit"]) and is_nil(item["pack"]) and
        Enum.all?(@dimensions, &(raw[&1] in [nil, ""]))

    cond do
      (item["reason"] != nil and not missing_unit and not reviewed) or item["manual_only"] == true or
        item["vegan"] == false or
        item["requires_cooking"] == true or item["verdict"] in ["review", "blocked"] ->
        {:review, item["reason"] || :restricted}

      not is_binary(code) or raw["code"] != code or not Regex.match?(~r/\A\d{8,24}\z/, code) ->
        {:identity, :barcode}

      not identifiable?(item, raw) or
        not is_list(item["shops"]) or item["shops"] == [] or
          not Enum.all?(item["shops"], &(&1 in Stores.retailers() or &1 == "Altro")) ->
        {:identity, :name_or_store}

      not missing_unit and item["unit"] not in ["g", "ml"] ->
        {:nutrition, :unit}

      not reviewed and
          (Screen.conflicting?(raw) or Barcode.blocked?(item["allergens"]) or
             "en:vegan" not in List.wrap(raw["ingredients_analysis_tags"])) ->
        {:ingredients, :conflict_or_missing_vegan_analysis}

      not matches?(item, raw) ->
        {:source, :mismatch}

      true ->
        screen(item, raw, missing_unit)
    end
  end

  defp evaluate(_, _), do: {:source, :missing}

  # A page number is enough to identify an OFF source, even if it is not
  # scannable. Do not invent a brand or borrow a name from a similar product.
  defp identifiable?(item, raw) do
    not is_nil(product_name(item, raw)) and
      ((is_binary(item["brand"]) and String.trim(item["brand"]) != "") or
         (is_nil(item["brand"]) and raw["brands"] in [nil, ""]))
  end

  defp product_name(%{"name" => name}, _) when is_binary(name) and name != "", do: name

  defp product_name(%{"ingredients" => text}, %{"ingredients_n" => 1}) when is_binary(text) do
    if text =~
         ~r/^(?:(?:nocciole|mandorle|noci) (?:sgusciate|pelate)|anacardi|fiocchi di avena|farro perlato|riso basmati|spinaci|piselli)\.?$/iu,
       do: String.trim_trailing(text, ".")
  end

  defp product_name(_, _), do: nil

  # The archive rounds values to two decimals and removes OFF's allergen
  # markup. Never attach evidence from a different revision of a recipe.
  defp matches?(item, raw) do
    label = Barcode.draft(raw, item["code"])

    clean(label["name"]) == (item["name"] || "") and
      clean(label["brand"]) == (item["brand"] || "") and
      clean(label["ingredients"]) == (item["ingredients"] || "") and
      (is_nil(raw["quantity"]) or is_binary(raw["quantity"])) and
      label["unit"] == item["unit"] and
      (Barcode.serving_matches?(raw, item["unit"]) or secondary_serving?(item, raw)) and
      (is_nil(item["pack"]) or label["pack"] == item["pack"]) and
      Enum.all?(~w(kcal protein carbs fat fiber salt sugars saturated), fn key ->
        is_nil(item[key]) or
          (is_number(item[key]) and is_number(label[key]) and
             abs(label[key] - item[key]) <= 0.0051)
      end)
  end

  defp clean(text) do
    text
    |> String.replace(~r/<[^>]+>/u, " ")
    |> String.replace(["&quot;", "&#34;"], "\"")
    |> String.replace(["&apos;", "&#39;"], "'")
    |> String.replace("&amp;", "&")
    |> String.replace("&nbsp;", " ")
    |> String.replace("\u00A0", " ")
    |> String.replace("&lt;", "<")
    |> String.replace("&gt;", ">")
    |> String.split()
    |> Enum.join(" ")
  end

  # The serving is optional metadata. Never convert it to a pack or assume
  # 1 ml = 1 g. Both the package and the type of food must support the basis.
  defp secondary_serving?(%{"pack" => size, "unit" => unit, "name" => name}, raw)
       when is_number(size) and is_binary(name) and unit in ["g", "ml"] do
    other = if unit == "g", do: "ml", else: "g"

    Barcode.unit(Map.drop(raw, ~w(serving_size serving_quantity_unit))) == unit and
      Barcode.serving_matches?(raw, other) and
      case unit do
        "ml" ->
          name =~
            ~r/\b(drink|bevanda|succo|spremuta|barista|sojadrink|oat|mandel|soya|hafer|soia|mandorla|avena|cocco|multifrutti|pompelmo|ovesné mléko)\b/iu

        "g" ->
          name =~ ~r/\b(sauce|salsa|sugo|passata|pesto|ketchup)\b/iu
      end
  end

  defp secondary_serving?(_, _), do: false

  defp nutrition_issue(f, raw) do
    cond do
      not Screen.valid_macros?(f) ->
        :macros

      not is_nil(f["pack"]) and
          not (is_number(f["pack"]) and f["pack"] >= 1 and f["pack"] <= 50_000) ->
        :pack

      Enum.any?(~w(fiber sugars saturated salt), fn key ->
        not is_nil(f[key]) and not (is_number(f[key]) and f[key] >= 0 and f[key] <= 100)
      end) ->
        :nutrient_range

      (f["salt"] || 0) > 3 and not grated?(f) ->
        :salt

      (f["sugars"] || 0) > f["carbs"] + 0.01 or (f["saturated"] || 0) > f["fat"] + 0.01 ->
        :parts

      f["protein"] + f["carbs"] + f["fat"] + (f["fiber"] || 0) + (f["salt"] || 0) > 102 ->
        :mass

      not consistent_energy?(f) ->
        :energy

      List.wrap(raw["data_quality_errors_tags"]) != [] ->
        :quality_errors

      true ->
        nil
    end
  end

  defp grated?(f) do
    (f["barcode"] || f["code"]) == "4335619280786" and f["name"] == "Vegan grated topping" and
      f["unit"] == "g" and
      f["salt"] <= 5 and is_binary(f["ingredients"]) and f["ingredients"] =~ "olio di cocco"
  end

  # Include declared fibre (2 kcal/g). If missing, allow for its contribution
  # without recording a made-up value on the card.
  defp consistent_energy?(f) do
    # Declared maltitol is part of total carbohydrates, at 2.4 kcal/g.
    energy =
      4 * (f["protein"] + f["carbs"]) + 9 * f["fat"] + 2 * (f["fiber"] || 0) -
        1.6 * (f["polyols"] || 0)

    tolerance = max(10, f["kcal"] * 0.1)

    abs(f["kcal"] - energy) <= tolerance or
      (is_nil(f["fiber"]) and f["kcal"] > energy and f["kcal"] - energy <= min(40, energy * 0.25))
  end

  defp screen(item, raw, missing_unit) do
    draft = Archive.draft(item, "", [])
    ingredients = item["ingredients"] || ""

    unlisted =
      ingredients == "" and Dispensa.Culinary.Label.single_count?(raw) and
        raw["ingredients_text"] in [nil, ""] and
        raw["ingredients_text_it"] in [nil, ""] and
        ("en:vegan" in List.wrap(raw["labels_tags"]) or Dispensa.Culinary.Label.staple(item) != []) and
        Enum.all?([raw["product_name"], raw["product_name_it"]], &(&1 in [nil, "", item["name"]]))

    food =
      item
      |> Map.take(@fields)
      |> Map.merge(%{
        "id" => "off-" <> item["code"],
        "barcode" => draft["barcode"],
        "name" => product_name(item, raw),
        "source" => draft["source"],
        "store" => draft["store"],
        "brand" => item["brand"] || "",
        "also_at" => Map.new(tl(item["shops"]), &{&1, draft["source"]}),
        "ingredients" => ingredients,
        "pack" => item["pack"],
        "vegan_label" => unlisted,
        "archive" => true,
        "estimated" => false,
        "added_at" => DateTime.to_unix(~U[2026-12-23 00:00:00Z])
      })
      |> infer_unit(missing_unit)
      |> serving_basis(raw)
      |> evidence(unlisted, raw)

    # An explicit vegan declaration and a concordant analysis are independent
    # of OFF's ability to parse every token. Animal conflicts were checked above.
    declared = "en:vegan" in List.wrap(raw["labels_tags"])

    analysed =
      ingredients != "" and
        (Screen.analysed?(raw, ingredients) or reviewed_recipe?(raw, ingredients) or
           (declared and ingredients != "" and is_integer(raw["ingredients_n"]) and
              is_integer(raw["unknown_ingredients_n"]) and
              raw["unknown_ingredients_n"] >= 0 and
              raw["unknown_ingredients_n"] < raw["ingredients_n"])) and
        not Regex.match?(
          ~r/^(?:pu[oò] contenere|potrebbe contenere|tracce di|may contain|gluten$|glutine$)|\b(?:valori nutrizionali|nutritional values|dichiarazione nutrizionale|non adatto al consumo a freddo|deve essere (?:accuratamente )?cotto)\b/iu,
          ingredients
        ) and
        (declared or
           not Regex.match?(
             ~r/\b(aroma|vitamin[ae]|lanolina|enzimi|caglio|coadiuvante|e[\s-]?\d{3,4}[a-z])\b/iu,
             ingredients
           )) and not Regex.match?(~r/\b(lanolina|lanolin|cochineal|karmin)\b/iu, ingredients)

    reading = if unlisted or analysed, do: ArchiveLabels.review(food, raw)
    candidate = if reading, do: elem(reading, 0), else: food

    # Validate the values we will actually use, including readings which
    # fix a failed energy check or replace a missing table.
    if issue = nutrition_issue(candidate, raw) do
      {:nutrition, issue}
    else
      with true <- unlisted or analysed,
           {:ok, checked} <- Screen.admit_archive(Map.put(candidate, "analysed", analysed)) do
        case reading do
          nil ->
            classify(checked, raw["quantity"] || "")

          {_, :catalog, _} ->
            {:ok, Map.put(checked, "manual_only", true)}

          # Only these reviewed preparations have a mandatory cooking step
          # in every recipe. No cooking flag comes from the source record.
          {%{"label_instructions" => _}, kind, label}
          when kind in [:falafel, :mini_cake, :ready_soup] ->
            cooked = Map.merge(checked, %{"requires_cooking" => true, "cooked_in_recipe" => true})
            role(cooked, kind, label)

          {_, kind, label} ->
            role(checked, kind, label)
        end
      else
        _ ->
          detail =
            cond do
              ingredients == "" and not is_nil(food["vegan_mark"]) -> :missing_with_mark
              ingredients == "" -> :missing_list
              raw["unknown_ingredients_n"] not in [nil, 0] -> :unknown_ingredients
              true -> :unconfirmed_recipe
            end

          {:ingredients, detail}
      end
    end
  end

  defp serving_basis(food, raw) do
    if food["unit_inferred"] != true and not Barcode.serving_matches?(raw, food["unit"]) do
      Map.merge(food, %{
        "estimated" => true,
        "nutrition_note" =>
          "Base dedotta dal tipo di prodotto e dalla confezione (100 #{food["unit"]}). La porzione OFF usa un’altra unità e non è stata convertita."
      })
    else
      food
    end
  end

  # Being usable by the gram in a personal dish does not require the menu
  # engine to know how to prepare the product. Keep that boundary explicit.
  defp classify(food, quantity) do
    case assign_role(food, quantity) do
      {:form, :no_role} = failure ->
        if catalog_unit?(food) and catalog_food?(food) do
          {:ok, Map.put(food, "manual_only", true)}
        else
          failure
        end

      other ->
        other
    end
  end

  defp catalog_unit?(%{"unit_inferred" => true, "name" => name}) do
    name =~
      ~r/\b(biscotti|frollini|crackers?|grissini|taralli|wafer|gallette|patatine|tortillas|nachos|popcorn|focaccia|schiacciatine|corn flakes|bastoncini|polpett[ei]|burger|cotolette|falafel|involtini|affettato|tofu|fette|fusilli|orecchiette|farina|fiocchi|cioccolato fondente|tavolette|barrette|caramelle|confetti|cookies)\b/iu
  end

  defp catalog_unit?(_), do: true

  defp catalog_food?(f) do
    # Do not log grounds, tea leaves or a filter bag as a prepared drink.
    # Some pages have only a marketing name such as "Intenso".
    not (f["unit"] == "g" and
           (f["name"] =~
              ~r/(?:saft$|tee$|\b(?:succo|drink|bevanda|spremuta|moka|nespresso|arabica|matcha|sencha|té|brodo|dadi|dado)\b)/iu or
              (f["ingredients"] == "" and f["kcal"] < 5) or
              f["ingredients"] =~
                ~r/\b(?:caff[eèé]|caf[eé]|coffee|kaffe|kav[ae]|arabica|camomilla|tè (?:nero|verde))\b/iu)) and
      not (f["name"] =~ ~r/\bschokobons\b/iu and f["kcal"] < 200) and
      not (f["unit"] == "ml" and f["ingredients"] =~ ~r/^(?:zenzero|radice di zenzero)$/iu) and
      not Regex.match?(
        ~r/\b(capsul\w*|ciald[ae]|espresso|caff[eèé]|coffee|tea|tee|decaffeinat\w*|t[eè]|tisan[ae]|infusioni|infus[oi]|solubil\w*|orzo|integrator\w*|alcol\w*|birra|beer|vino|liquore|mangime|sapone|cosmetic\w*|omogeneizzat\w*|infanzia|baby|lino|da cuocere|previa cottura|bug|insett[oi]|grill[s]?pray|tramezzini)\b/iu,
        f["name"]
      ) and
      not Regex.match?(
        ~r/\b(?:da cuocere|previa cottura|non consumare|semi di lino)\b/iu,
        f["ingredients"]
      )
  end

  # OFF sometimes leaves a token unparsed even when the complete recipe
  # is readable. Compare the entire panel, including any trace statement.
  # This is deliberately separate from Screen's general ingestion policy.
  @recipes [
    "riso rosso integrale 49,8% riso venere integrale 49,8% sale",
    "farina di grano saraceno biologica. può contenere soia e senape.",
    "mais 99,5%, sale. da agricoltura biologica. può contenere tracce di soia e semi di sesamo.",
    "olive verdi (90%) aromatizzate all'aceto (solfiti), olio di semi di girasole, menta, prezzemolo, origano, aglio, sale, acidificante: acido citrico.",
    "zucchine verdi. può contenere sedano.",
    "zucchine verdi. può contenere tracce di sedano.",
    "zucchine verdi grigliate. può contenere sedano.",
    "peperoni rossi e gialli grigliati in proporzione variabile. può contenere sedano",
    "peperoni rossi e gialli grigliati in proporzione variabile. può contenere sedano.",
    "cavoli broccoli. può contenere sedano.",
    "semoule de blé dur, eau",
    "griz tvrde pšenice (durum).",
    "grano khorasan kamut",
    "riso ribe.",
    "acqua, soia biologica 6.5%.",
    "granatapfelsaft",
    "amandes (100%) (non épluchées).",
    "mele golden italiane essiccate.",
    "100% farina di lenticchie rosse bio",
    "100% farina di piselli bio",
    "100% farina di fagioli verdi mung bio.",
    "100% farina di grano saraceno bio",
    "100% farina di grano saraceno integrale bio",
    "100% farina di grano saraceno. ingrediente biologico",
    "farina di ceci bio, acqua",
    "farina di piselli verdi 50%, farina di riso integrale 50%",
    "mais 99%, olio di mais, sale marino",
    "fiocchi di avena",
    "lievito in fiocchi inattivato.",
    "semi di soia (56%), acqua,sale marino, cloruro di magnesio, fumo naturale",
    "acqua, soia 41%, cloruro di magnesio. può contenere tracce di cereali contenenti glutine, sedano, frutta a guscio, semi di sesamo, senape e lupini. da agricoltura biologica.",
    "soia italiana 54%, acqua, sale marino. prodotto biologico può contenere sedano, grano, avena, grano farro, orzo, senape."
  ]

  @translations %{
    "mais 99,5%, sale. da agricoltura biologica. può contenere tracce di soia e semi di sesamo." =>
      ["mais, sale"],
    "zucchine verdi. può contenere sedano." => [
      "courgettes vertes. peut contenir : celeri",
      "green zucchini. may contain : celery"
    ],
    "zucchine verdi. può contenere tracce di sedano." => ["green zucchini. may contain : celery"],
    "peperoni rossi e gialli grigliati in proporzione variabile. può contenere sedano" => [
      "poivrons rouges et jaunes grillés en proportion variable. peut contenir : céleri"
    ],
    "peperoni rossi e gialli grigliati in proporzione variabile. può contenere sedano." => [
      "poivrons rouges et jaunes grillés en proportion variable. peut contenir : celeri",
      "grilled red and yellow bell peppers in variable proportions. may contain : celery"
    ],
    "cavoli broccoli. può contenere sedano." => ["broccoli stems. may contain : celery"]
  }

  defp reviewed_recipe?(%{"unknown_ingredients_n" => count} = raw, text)
       when is_integer(count) and count > 0 do
    panel = normalize_panel(text)
    alternatives = [panel | Map.get(@translations, panel, [])]

    panel in @recipes and
      Enum.all?(~w(ingredients_text_it ingredients_text), fn key ->
        raw[key] in [nil, ""] or
          (is_binary(raw[key]) and normalize_panel(raw[key]) in alternatives)
      end)
  end

  defp reviewed_recipe?(_, _), do: false

  defp normalize_panel(text) do
    text
    |> String.downcase()
    |> String.replace(~r/<span class="allergen">|<\/span>/u, "")
    |> String.replace(~r/[_*]/u, "")
    |> String.replace(~r/\s+\./u, ".")
    |> String.split()
    |> Enum.join(" ")
  end

  # Only the unit-only warning on dimensionless source records reaches
  # this point. Require a solid culinary form below before accepting g.
  defp infer_unit(f, false), do: f

  defp infer_unit(f, true) do
    unit = if f["name"] =~ ~r/^olio\b/iu and f["fat"] < 95, do: "ml", else: "g"
    Map.merge(f, %{"unit" => unit, "unit_inferred" => true, "estimated" => true})
  end

  defp evidence(f, false, _), do: Map.put(f, "evidence", "ingredients")

  defp evidence(f, true, raw) do
    cond do
      ArchiveForms.single(f) != nil or Dispensa.Culinary.Label.staple(f) != [] ->
        Map.put(f, "evidence", "single")

      mark = ArchiveForms.mark(raw["labels_tags"]) ->
        Map.merge(f, %{"evidence" => "label", "vegan_mark" => mark})

      true ->
        f
    end
  end

  # Never give cooked portions to dry pulses. For tins the package we
  # consume is the drained weight, never a guess based on a typical tin.
  @drained ~r/\A(?:peso netto )?(\d+)\s*gr?(?: netto)?[, (]+(?:peso )?(?:sgocciolato (\d+)\s*gr?|(\d+)\s*gr? sgocciolato)\)?\z/iu
  @pulses ~r/\A(?:bio |cotti a[l]? vapore |i |happy dì )?(ceci|fagioli (?:borlotti|cannellini|bianchi(?: di spagna)?|neri|rossi|corona|tondini|spagna)|borlotti|cannellini|lenticchie)(?: lessat[ie]| bio| biologic(?:i|he)| italiani| in lattina| in latta| lattina| in acqua| al naturale| cotti al? vapore| \d\/\d(?: vapore)?| '\d\d| in doypack| grandi| giganti cotti| chick peas| via verde bio| gusto sano bio| granoro| val frutta 400gr)*\z/u
  @lentils ~r/\Alenticchie(?: rosse| gialle| verdi| nere| marroni| secche| decorticate| bio)*\z/u
  @seitan ~r/\As[ae]itan(?: bio)?(?: al naturale| alla piastra| a fette| rustico| tradizionale| naturale| fum[eé]| affumicato| grigliato)?(?: biologico)?\z/u

  defp assign_role(f, quantity) do
    name = String.downcase(f["name"])
    text = String.downcase(f["ingredients"])
    spaced = String.downcase(quantity) |> String.replace(~r/\s+/u, " ") |> String.trim()

    cond do
      f["reviewed_off"] == true and f["id"] == "off-80417927" and f["pack"] == 33 and
        f["unit"] == "g" and name == "focaccelle con olio extravergine di oliva" ->
        f
        |> Map.merge(%{
          "pack" => 198,
          "whole_pieces" => true,
          "barcode" => "8076809546478",
          "name" => f["name"] <> ", 6 × 33 g"
        })
        |> role(:bread, "focaccelle")

      f["reviewed_off"] == true and name =~ ~r/^(patatine|chips di patate)\b/u and
        text =~ ~r/^patate\b/u and text =~ ~r/\bolio\b/u and
          not Regex.match?(~r/surgel|congel|cottura|friggere/u, name <> text) ->
        role(f, :chips, "patatine")

      f["reviewed_off"] == true and name =~ ~r/\b(?:hamburger|burger|panini|pane|pan bauletto)\b/u and
        text =~ ~r/^(?:farina (?:integrale )?di (?:grano|frumento)|pane di tipo)/u and
        text =~ ~r/\bacqua\b/u and text =~ ~r/\blievito\b/u and
          not Regex.match?(
            ~r/\b(?:preparato|impasto|ripien\w*|surgel\w*|congel\w*|cuocere|farcit\w*|dolce|cacao|cioccolato|pizza|grattugiat\w*)\b/u,
            name <> " " <> text
          ) ->
        role(f, :bread, if(name =~ "integrale", do: "pane integrale", else: "pane"))

      f["reviewed_off"] == true and name =~ ~r/\b(?:hamburger|burger)\b/u and
          text =~ ~r/^(?:farina di grano|pane di tipo)/u ->
        {:form, :preparation}

      f["reviewed_off"] == true and name =~ ~r/\b(?:fiocchi|flakes)\b/u and
          text =~ ~r/\bmiglio\b/u ->
        {:form, :preparation}

      name =~ ~r/^(miscela di farine|fichi sciroppati)\b/u ->
        {:form, :no_role}

      name =~ ~r/^avocado(?: hass| conad)?$/u and text in ["avocado", "avocado hass"] ->
        role(Map.merge(f, %{"pack" => nil, "weight_basis" => "pulp"}), :avocado, "avocado")

      name == "gazpacho" and text =~ "pomodoro" and text =~ "cetrioli" ->
        role(f, :gazpacho, "gazpacho")

      grated?(f) ->
        role(f, :grated, "grattugiato vegetale")

      name == "sauce tomate arrabbiata" and text =~ "tomaten" and text =~ "chilischoten" ->
        role(f, :ready_sauce, "sugo all’arrabbiata")

      name == "fagioli red kidney" and text =~ ~r/^fagioli rossi, acqua, sale\b/u ->
        drained(f, "fagioli rossi", text, spaced)

      name =~ ~r/^(?:piselli|pis fini|cirio peas)\b/u and
        text =~ ~r/^piselli(?: freschi)?\**,\s*acqua,\s*(?:zucchero, )?(?:sale|aroma naturale)\b/u and
          not Regex.match?(
            ~r/\b(surgelat\w*|congelat\w*|da cuocere|cottura)\b/u,
            name <> " " <> text
          ) ->
        drained_weight(f, spaced, :legume, "piselli")

      name =~ ~r/^fagiolini\b/u and
        text =~
          ~r/^fagiolini(?: verdi| fini| finissimi| tagliati)*, acqua, sale(?:, antiossidante: e300)?\.?$/u and
          not Regex.match?(~r/\b(surgelat\w*|congelat\w*|da cuocere)\b/u, name) ->
        drained_weight(f, spaced, :ready_vegetable, "fagiolini")

      # Oil is part of the serving of a seasoned pouch. Do not prescribe
      # rinsing or use its weight as the yield of a tin.
      name =~ @pulses and text =~ ~r/\b(?:olio|oil|sugo|salsa)\b/u ->
        {:form, :no_role}

      name =~ @pulses and f["kcal"] < 200 ->
        drained(f, name, text, spaced)

      name in ["fagioli cannelini", "fagiolini cannellini"] and text =~ "fagioli cannellini" ->
        drained(f, "fagioli cannellini", text, spaced)

      name =~ ~r/^(?:mais|olive)\b/u and text =~ ~r/\b(?:acqua|salamoia)\b/u and
          not Regex.match?(@drained, spaced) ->
        {:form, :preparation}

      name in ["olive nere denocciolate in salamoia", "olive verdi senza nocciolo", "mais dolce"] and
          spaced =~ @drained ->
        cond do
          name == "mais dolce" and text == "mais dolce in grani, acqua, sale." ->
            drained_weight(f, spaced, :corn, "mais")

          name =~ "olive" and text =~ ~r/\bolive\b/u and text =~ ~r/\bacqua\b/u ->
            drained_weight(f, spaced, :olives, "olive")

          true ->
            {:form, :preparation}
        end

      spaced =~ ~r/sgocciolat|drained/ or
        name =~ ~r/\b(preparato|da preparare|in salamoia|in guscio|soffritto)\b/u or
          text =~ ~r/\b(in guscio|da reidratare|da ricostituire|previo ammollo)\b/u ->
        {:form, :preparation}

      Screen.unlisted?(f) ->
        case ArchiveForms.single(f) || ArchiveForms.certified(f) do
          {role, label} ->
            role(f, role, label)

          nil ->
            case ArchiveForms.labelled(f) do
              {role, label} ->
                or_by_hand(role(f, role, label))

              nil ->
                case Dispensa.MenuForms.decision(Map.put(f, "manual_only", true)) do
                  %{stage: :classified, food: food} -> {:ok, food}
                  _ -> {:form, :no_role}
                end
            end
        end

      text == "" ->
        {:form, :no_role}

      name =~ ~r/^riso soffiato\b/u and text =~ ~r/\briso\b/u ->
        role(f, :puffed, "riso soffiato")

      name =~ ~r/^riso\b.*\bintegrale\b/u and text =~ ~r/\briso\b/u and f["kcal"] >= 300 ->
        role(f, :slow_grain, "riso integrale")

      name =~ @lentils ->
        role =
          if String.contains?(name <> " " <> text, "decorticate"),
            do: :split_lentils,
            else: :dry_lentils

        role(f, role, "lenticchie")

      name =~ @seitan and text =~ ~r/\b(frumento|grano)\b/u and text =~ ~r/\bacqua\b/u ->
        role(Map.put(f, "gluten", true), :strips, "seitan")

      name =~ ~r/\bseitan\b/u ->
        {:form, :preparation}

      name == "pesto di pistacchio" and text =~ ~r/^pistacchi[oi]\b/u ->
        role(f, :pesto, name)

      label = ArchiveForms.produce(name, text) ->
        role(f, :fresh_fruit, label)

      name =~ ~r/^salsa pronta di pomodoro(?: datterino| ciliegino)?$/u and
          text =~ ~r/^pomodor[oi]\b/u ->
        role(f, :ready_sauce, "sugo al pomodoro")

      true ->
        case ArchiveForms.classify(f, name, text) do
          :review ->
            {:form, :preparation}

          {role, label} ->
            role(f, role, recipe_label(role, label, name, text))

          nil ->
            info = Bands.info(f)

            extra = if is_nil(info.role), do: ArchiveForms.additional(f, name, text)

            finished =
              if is_nil(info.role) and is_nil(extra), do: ArchiveForms.finished(f)

            if finished do
              {kind, label} = finished
              or_by_hand(role(f, kind, label))
            else
              {kind, label} = extra || {info.role, info.label}
              role(f, kind, recipe_label(kind, label, name, text))
            end
        end
    end
  end

  # Outside the bounds it is still a food to log by hand.
  defp or_by_hand({:form, _}), do: {:form, :no_role}
  defp or_by_hand(found), do: found

  # A generic family name can hide a different nut or legume in the recipe.
  defp recipe_label(:nut_spread, label, "all natural almond butter", _), do: label
  defp recipe_label(:nut_spread, _, name, _), do: String.replace_suffix(name, " bio", "")

  defp recipe_label(:pasta, label, _, text) do
    case Regex.run(~r/^(?:100% )?farina di (piselli|ceci|lenticchie|fagioli)\b/u, text) do
      [_, pulse] -> if label =~ pulse, do: label, else: "#{label} di #{pulse}"
      _ -> label
    end
  end

  defp recipe_label(:pesto, label, _, text) do
    if text =~ ~r/\b(basilico|basilikum)\b/u, do: "pesto al basilico", else: label
  end

  defp recipe_label(:frozen_vegetable, _, "fagiolini " <> _, "fagiolini" <> _), do: "fagiolini"
  defp recipe_label(_, label, _, _), do: label

  defp drained(f, name, text, quantity) do
    with [_, pulse] <- Regex.run(@pulses, name),
         true <- pulse_matches?(pulse, text),
         false <- text =~ ~r/\b(ammollo|surgelat\w*|da cuocere|cottura|da reidratare)\b/u,
         true <-
           text =~ ~r/\b(acqua|water|eau|voda|reidratat[ie]|rehydrated)\b/u or name =~ "lessat" do
      drained_weight(f, quantity, :legume, pulse)
    else
      _ -> {:drained, :unconfirmed_pulse}
    end
  end

  defp pulse_matches?("ceci", text), do: text =~ ~r/\b(ceci|chick ?peas|cizrna)\b/u
  defp pulse_matches?("lenticchie", text), do: text =~ ~r/\b(lenticchie|lentils)\b/u
  defp pulse_matches?("fagioli bianchi di spagna", "*haricots blancs, eau." <> _), do: true

  defp pulse_matches?(pulse, text) do
    type = String.replace_prefix(pulse, "fagioli ", "")

    text =~ ~r/\b(fagioli|borlotti|cannellini|beans)\b/u and
      Enum.all?(Regex.scan(~r/\b(?:cannellini|borlotti|rossi|neri|bianchi)\b/u, text), fn [kind] ->
        type == kind or
          (kind == "bianchi" and type in ["bianchi di spagna", "spagna", "cannellini"])
      end)
  end

  defp drained_weight(f, quantity, kind, label) do
    with [_, net, a | rest] <- Regex.run(@drained, quantity),
         grams = String.to_integer(if(a == "", do: hd(rest), else: a)),
         net = String.to_integer(net),
         true <- grams > 0 and grams < net and net <= 50_000 do
      role(Map.merge(f, %{"pack" => grams, "net_g" => net, "drained_g" => grams}), kind, label)
    else
      nil when kind in [:legume, :ready_vegetable] ->
        # A tin's net weight includes its liquid. With no verified yield,
        # shopping and pantry must both work in loose drained grams.
        role(Map.merge(f, %{"pack" => nil, "weight_basis" => "drained"}), kind, label)

      _ ->
        {:drained, :missing_net_drained_pair}
    end
  end

  # Only roles with an existing method and serving. Conservative bounds
  # distinguish the state in which the label was measured.
  defp role(f, role, label) do
    f =
      if role == :pan_bread or
           f["name"] =~
             ~r/\b(farro|orzo|kamut|seitan|bulgur|segale|grano (?:duro|tenero)|timilia|senatore cappelli)\b/iu or
           String.replace(f["ingredients"], "_", " ") =~
             ~r/\b(?:durum (?:whole )?wheat|blé|trigo|pšenice|hartweizen\w+|grano (?:duro|tenero)|frumento|segale|tarwegriesmeel)\b/iu,
         do: Map.put(f, "gluten", true),
         else: f

    cond do
      is_nil(role) ->
        {:form, :no_role}

      not fits?(role, f) ->
        {:form, "bounds:#{role}"}

      not unit_supported?(role, f) ->
        {:form, "unit:#{role}"}

      not simple_recipe?(role, f) ->
        {:form, "recipe:#{role}"}

      not (Plates.role?(role) or role in Breakfasts.roles() or
               Enum.any?(
                 Dispensa.DynamicRecipes.Templates.all(),
                 &Keyword.has_key?(&1.roles, role)
               )) ->
        {:form, "portion:#{role}"}

      true ->
        food = Map.put(f, "roles", [[Atom.to_string(role), label]])
        info = Bands.info(food)

        if info.eligible and info.role == role,
          do: {:ok, food},
          else: {:form, "ineligible:#{role}"}
    end
  end

  # A high salt or sugar content can indicate seasoning or a sweetened
  # cereal even when the name suggests a single plant.
  defp simple_recipe?(role, %{"evidence" => "single"} = f) do
    (f["salt"] || 0) <= 0.5 and (role != :puffed or (f["sugars"] || 0) <= 5)
  end

  defp simple_recipe?(_, _), do: true

  # With no unit on the page the table is read as grams, unless the name is
  # that of something to drink.
  defp unit_supported?(role, %{"unit_inferred" => true} = f) do
    f["unit"] == "ml" or role in [:oil, :shake] or
      not Regex.match?(
        ~r/\b(bevanda|drink|succo|solubile|liquido|da bere|ml|litri)\b/iu,
        f["name"]
      )
  end

  defp unit_supported?(_, _), do: true

  defp fits?(:oil, f) do
    f["carbs"] <= 0.5 and f["protein"] <= 0.5 and
      case f["unit"] do
        "ml" -> f["fat"] >= 90 and f["fat"] <= 93 and f["kcal"] >= 810 and f["kcal"] <= 840
        "g" -> f["fat"] >= 99 and f["kcal"] >= 890 and f["kcal"] <= 905
      end
  end

  defp fits?(:drink, %{"unit" => "ml", "kcal" => k} = f),
    do: k >= 10 and k <= 90 and (f["salt"] || 0) <= 0.5

  defp fits?(:fruit_juice, %{"unit" => "ml", "kcal" => k} = f),
    do: k >= 25 and k <= 70 and f["carbs"] >= 5 and f["fat"] <= 1 and (f["salt"] || 0) <= 0.2

  defp fits?(:cooking_cream, %{"unit" => "ml", "kcal" => k} = f),
    do: k >= 90 and k <= 300 and f["fat"] >= 5 and (f["salt"] || 0) <= 1

  defp fits?(_, %{"unit" => "ml"}), do: false

  defp fits?(role, f) do
    k = f["kcal"]
    p = f["protein"]
    fat = f["fat"]
    carbs = f["carbs"]

    case role do
      :small_pasta ->
        k >= 325 and k <= 385 and carbs >= 55 and fat <= 5 and
          not Regex.match?(~r/\b(fresc\w*|pront\w*|cott[aeio]|ripien\w*)\b/iu, f["name"])

      :pasta ->
        k >= 320 and k <= 400 and carbs >= 30 and
          not Regex.match?(
            ~r/\b(fresc\w*|ripien\w*|pront\w*|per pasta|cannelloni|lasagne|cott[aeio]|cacao|surgelat\w*)\b/iu,
            f["name"] <> " " <> f["ingredients"]
          )

      :fresh_pasta ->
        k >= 235 and k < 320 and carbs >= 40 and p >= 6 and fat <= 6

      :pan_bread ->
        k >= 300 and k <= 380 and carbs >= 55 and p >= 8 and fat <= 5

      r when r in [:rice, :dry_grain, :slow_grain, :buckwheat, :couscous, :polenta] ->
        k >= 300 and k <= 410 and carbs >= 50 and p >= 5 and fat <= 9 and
          not Regex.match?(
            ~r/\b(?:solubile|bevanda|tostat\w*|macinat\w*|caff[eè]|cott[oa]|surgelat\w*|soffiat\w*|fiocchi|capsule)\b/iu,
            f["name"] <> " " <> f["ingredients"]
          )

      r when r in [:warm_rice, :warm_grain, :grain] ->
        k >= 90 and k <= 230 and carbs >= 15 and
          Regex.match?(
            ~r/\b(cott[ao]|al? vapore|pront[oa])\b/iu,
            f["name"] <> " " <> f["ingredients"]
          )

      r when r in [:dry_lentils, :split_lentils] ->
        k >= 290 and k <= 410 and p >= 18 and
          (Screen.single?(f) or f["ingredients"] =~ ~r/\b(lenticchi[ae]|lentejas|lentils)\b/iu) and
          not Regex.match?(~r/\b(acqua|cott\w*|reidratat\w*)\b/iu, f["ingredients"])

      :dry_split_pulses ->
        k >= 290 and k <= 390 and p >= 18 and carbs >= 35 and fat <= 5

      :dry_beans ->
        k >= 290 and k <= 390 and p >= 17 and carbs >= 35 and fat <= 9 and (f["salt"] || 0) <= 0.3

      :chickpea_flour ->
        k >= 290 and k <= 410 and p >= 18 and
          (Screen.single?(f) or f["ingredients"] =~ ~r/\bceci\b/iu)

      :legume ->
        (f["drained_g"] != nil or f["weight_basis"] == "drained") and k >= 50 and k <= 180 and
          p >= 4

      :avocado ->
        k >= 100 and k <= 260 and fat >= 9

      :gazpacho ->
        k >= 15 and k <= 90 and (f["salt"] || 0) <= 1.8

      :grated ->
        grated?(f) and k >= 200 and k <= 450

      :falafel ->
        k >= 130 and k <= 330 and p >= 6

      :mini_cake ->
        f["pack"] == 150 and k >= 200 and k <= 450

      :slices ->
        k >= 60 and k <= 330 and p >= 6

      :yogurt ->
        k >= 25 and k <= 130 and p >= 1

      :corn ->
        f["drained_g"] != nil and k >= 60 and k <= 120 and carbs >= 10

      :olives ->
        f["drained_g"] != nil and k >= 85 and k <= 250 and fat >= 8

      :strips ->
        p >= 15 and k >= 100 and k <= 270 and
          ((f["gluten"] == true and String.downcase(f["name"]) =~ @seitan) or
             f["name"] =~ ~r/^(?:straccetti|scaglie|super muscolo)\b/iu)

      r when r in [:tofu, :smoked_tofu, :herb_tofu, :tempeh] ->
        k >= 70 and k <= 300 and p >= 8

      :hummus ->
        k >= 100 and k <= 400 and fat >= 5

      :sandwich ->
        f["pack"] == 150 and k >= 200 and k <= 300 and p >= 5 and carbs >= 20

      :mayo ->
        k >= 250 and k <= 770 and fat >= 25

      :textured_protein ->
        text = if f["ingredients"] == "", do: f["name"], else: f["ingredients"]
        k >= 300 and k <= 420 and p >= 45 and text =~ ~r/\bso[iy]a\b/iu

      :yeast ->
        k >= 250 and k <= 420 and p >= 30 and f["name"] =~ ~r/lievito (?:secco )?alimentare/iu

      :potatoes ->
        k >= 60 and k <= 110 and carbs >= 12 and fat <= 1

      :frisella ->
        k >= 300 and k <= 430 and carbs >= 45

      :flatbread ->
        k >= 300 and k <= 450 and carbs >= 50 and f["name"] =~ ~r/\bcarasat?u\b/iu

      :roasted_chickpeas ->
        k >= 300 and k <= 460 and p >= 15 and f["name"] =~ ~r/^ceci tostati/iu

      :savory_spread ->
        k >= 100 and k <= 450 and fat >= 8 and
          f["name"] =~ ~r/^(?:pat[èé]|crema) (?:di )?(?:olive|carciof[oi])\b/iu

      :soup_mix ->
        k >= 20 and k <= 90 and (f["salt"] || 0) <= 1.2 and
          f["name"] =~ ~r/^(?:verdure per )?minestrone\b/iu and
          not Regex.match?(
            ~r/\b(?:acqua|brodo|farina|secc\w*|disidratat\w*)\b/iu,
            f["ingredients"]
          )

      :fresh_fruit ->
        k >= 25 and k <= 95 and fat <= 1 and
          (ArchiveForms.produce(f["name"], f["ingredients"]) != nil or
             (f["name"] =~ ~r/^(?:fragole|mel[ae]|uva bianca|banane)\b/iu and
                f["ingredients"] =~
                  ~r/^(?:fragole|mel[ae]|uva bianca|banana)(?: 100%| golden delicious| red delicious| senza semi| biologiche| \. origine: ecuador)*[. ]*$/iu))

      :puree ->
        k >= 35 and k <= 95 and fat <= 1 and carbs >= 8 and (f["salt"] || 0) <= 0.1 and
          f["ingredients"] =~ ~r/\b(?:mel[ae]|per[ae])\b/iu and
          not Regex.match?(
            ~r/\b(?:zucchero|sciroppo|latte|surgelat\w*|bere)\b/iu,
            f["ingredients"]
          )

      :bar ->
        k >= 300 and k <= 520 and is_number(f["pack"]) and f["pack"] >= 25 and f["pack"] <= 60

      :plant_dessert ->
        k >= 45 and k <= 240 and carbs >= 5 and (f["salt"] || 0) <= 0.5 and
          f["name"] =~ ~r/\b(?:dessert|budino|tiramisù)\b/iu

      :ice_cream ->
        k >= 60 and k <= 330 and carbs >= 12 and (f["salt"] || 0) <= 0.6

      :pastry ->
        k >= 250 and k <= 480 and carbs >= 20 and (f["salt"] || 0) <= 1.3

      :candy ->
        k >= 200 and k <= 430 and carbs >= 70

      :shake ->
        k >= 290 and k <= 420 and p >= 20

      :wrap ->
        k >= 210 and k <= 390 and carbs >= 30 and fat <= 16

      :gnocchi ->
        k >= 110 and k <= 200 and carbs >= 20 and fat <= 4

      :tomato ->
        k >= 12 and k <= 35 and fat <= 1 and
          not Regex.match?(~r/\b(acqua|sale|olio|succo|aceto)\b/iu, f["ingredients"])

      :frozen_mushrooms ->
        k <= 60 and f["name"] =~ ~r/\b(?:surgelati|congelati)\b/iu

      :pesto ->
        fat >= 15 and k <= 760

      r when r in [:oven_potatoes, :warm_potatoes] ->
        k >= 65 and k <= 180 and carbs >= 12

      r when r in [:ready_soup, :soup] ->
        (k >= 25 or (k == 16 and f["barcode"] == "8030582509570")) and k <= 130 and
          (f["ingredients"] == "" or f["ingredients"] =~ ~r/\bacqua\b/iu) and
          (f["salt"] || 0) <= 1.2

      :patty ->
        # Without the weight of the pack the serving comes from the dose.
        k >= 120 and k <= 310 and p >= 7 and carbs <= 30 and
          (is_nil(f["pack"]) or (f["pack"] >= 75 and f["pack"] <= 400))

      :savory_nuts ->
        fat >= 35 and p >= 12

      :chestnuts ->
        k >= 140 and k <= 235 and carbs >= 28 and fat <= 5

      :cocoa ->
        k >= 230 and k <= 450 and p >= 14 and fat >= 8 and (f["sugars"] || 0) <= 5

      :compote ->
        k >= 50 and k <= 290 and carbs >= 12 and
          f["name"] =~ ~r/^(confettura|marmellata|composta)\b/iu

      :chocolate ->
        k >= 460 and k <= 650 and fat >= 25 and f["name"] =~ ~r/fondente/iu

      :chips ->
        f["reviewed_off"] == true and k >= 430 and k <= 610 and carbs >= 35 and fat >= 15

      :seeds ->
        fat >= 25 and not String.contains?(String.downcase(f["name"]), "lino") and
          (Screen.single?(f) or
             f["ingredients"] =~ ~r/(zucca|girasole|tournesol|s[eé]sam|chia|canapa)/iu)

      r when r in [:nuts, :pistachios, :cashews] ->
        fat >= 35 and (f["salt"] || 0) <= 0.5

      r when r in [:nut_spread, :peanut, :tahini] ->
        fat >= 35

      r when r in [:oats, :cereal, :puffed, :cakes, :crackers, :rusks, :cookies] ->
        k >= 300 and k <= 500 and carbs >= 40

      r when r in [:bread, :sweet_bread] ->
        k >= 180 and k <= 350 and carbs >= 25

      r when r in [:sauce, :ready_sauce] ->
        k <= 180

      r when r in [:dried_fruit, :dates] ->
        k >= 180 and carbs >= 45

      :ready_vegetable ->
        k <= 90 and
          (f["weight_basis"] == "drained" or is_number(f["drained_g"]) or
             (f["name"] =~ ~r/\b(cott[ei]|al? vapore|lessat[ei])\b/iu and
                not Regex.match?(~r/\b(acqua|salamoia|olio|aceto)\b/iu, f["ingredients"])))

      r
      when r in [
             :frozen_vegetable,
             :frozen_spinach,
             :fresh_vegetable,
             :salad,
             :carrot
           ] ->
        k <= 90

      _ ->
        false
    end
  end
end
