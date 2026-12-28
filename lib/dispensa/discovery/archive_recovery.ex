defmodule Dispensa.Discovery.ArchiveRecovery do
  @moduledoc """
  Second reading of the OFF cards refused by `ArchiveCatalog`. It ignores the
  warnings written when the archive was first compiled and checks the original
  record again: identity, vegan evidence, nutrition, unit and form.

  Three separate questions, three separate answers:

    * can a person log this product by weight or volume? It joins the shared
      catalogue, always `manual_only`. Salt, sugar and frying are irrelevant.
    * is every fact read from the source, with no deduction? Only then may
      `ArchiveCatalog` look for a role in the menus.
    * anything still unproven? `obstacles` names every missing proof, not
      just the first one.

  Nothing here stores a value that the source does not contain. A corrected
  unit of measure or a discarded value is always declared on the card.
  """
  alias Dispensa.Barcode
  alias Dispensa.Discovery.{ArchiveBrands, ArchiveForms, ArchivePhotos, ArchivePlants}
  alias Dispensa.Discovery.ArchiveRefusals

  @doc """
  Returns `{:ok, food, facts}` or `{:error, obstacles}`. `facts` lists the
  rules applied and says whether the card is `strict` enough for a role.

  With `form: false` a person has already established that the product is a food
  eaten as it is weighed. Every other proof is still required.
  """
  def read(item, raw, words, opts \\ []) do
    {raw, photo_unit} = ArchivePhotos.with_table(raw, item["code"])
    label = Barcode.draft(raw, item["code"])
    texts = raw |> panels() |> Enum.reject(&garbled?(&1, raw, Keyword.get(opts, :legible, words)))
    text = List.first(texts) || ""

    name = ArchivePhotos.name(item["code"], raw["last_modified_t"]) || name(item, raw, text)
    nutrition = nutrition(raw, name || "", text)
    measured = if match?({:ok, _, _}, nutrition), do: elem(nutrition, 1), else: %{}
    unit = photo_unit(photo_unit, label) || unit(raw, label, measured, name || "", text)
    photo = ArchivePhotos.claim(item["code"], raw["last_modified_t"])
    brand = item["brand"] || label["brand"]
    vegan = vegan(name || "", brand, texts, raw, words, photo, opts)
    description = label |> Map.merge(measured) |> Map.merge(%{"name" => name, "brand" => brand})
    vegan = single_food(vegan, name, brand, raw, description, unit)

    form =
      if Keyword.get(opts, :form, true),
        do: form(name || "", text, raw, measured, unit),
        else: {:ok, %{}, [:owner_food], []}

    obstacles =
      [
        if(is_nil(name), do: :name),
        if(ArchiveRefusals.reason(item["code"]), do: :read_and_refused),
        if(not match?([_ | _], item["shops"]), do: :store),
        error(nutrition),
        if(match?({:ok, _, _}, nutrition), do: error(unit)),
        error(vegan),
        Dispensa.Culinary.Label.issue(description),
        error(form)
      ]
      |> Enum.reject(&is_nil/1)

    if obstacles == [] do
      {:ok, measured, notes} = nutrition
      {:ok, unit, pack, unit_rules, unit_notes} = unit
      {:ok, evidence, vegan_rules, vegan_notes} = vegan
      {:ok, extra, form_rules, form_notes} = form

      rules = Enum.map(notes, &elem(&1, 0)) ++ unit_rules ++ vegan_rules ++ form_rules
      sentences = Enum.map(notes, &elem(&1, 1)) ++ unit_notes ++ vegan_notes ++ form_notes

      food =
        measured
        |> Dispensa.Culinary.Label.from_off(raw)
        |> Map.merge(%{"name" => name, "unit" => unit, "pack" => pack})
        |> Map.merge(%{"brand" => item["brand"] || label["brand"] || "", "ingredients" => text})
        |> Map.merge(evidence)
        |> Map.merge(extra)
        |> copy(item, ~w(allergens traces))
        |> put_gluten(label)
        |> put_gluten(if item["gluten"], do: item, else: %{})
        |> put_note(sentences)
        |> then(fn food ->
          if :unit_deduced in rules or :unit_family in rules,
            do: Map.put(food, "unit_inferred", true),
            else: food
        end)
        |> then(fn food ->
          # Values left out on purpose must not come back from OFF.
          if :photo_table in rules or :detail_dropped in rules,
            do: Map.put(food, "nutrition_revision", raw["last_modified_t"]),
            else: food
        end)
        |> Map.put("estimated", Enum.any?(rules, &(&1 in estimates())))

      {:ok, food, %{rules: rules, strict: Enum.all?(rules, &(&1 in plain()))}}
    else
      {:error, obstacles}
    end
  end

  # A missing panel may be resolved from the full denomination. Never
  # reinterpret an animal conflict, damaged panel or conflicting translation.
  defp single_food({:error, reason} = error, name, brand, raw, measured, {:ok, unit, _, _, _})
       when reason in [:no_ingredients, :only_vegan_tag] and is_binary(name) do
    card =
      Map.merge(measured, %{"name" => name, "brand" => brand, "unit" => unit, "ingredients" => ""})

    form = Dispensa.Culinary.Label.staple(card)
    names = Enum.reject([raw["product_name"], raw["product_name_it"]], &(&1 in [nil, ""]))

    if form != [] and Dispensa.Culinary.Label.single_count?(raw) and
         not Enum.any?(
           List.wrap(raw["alerts"]) ++ List.wrap(raw["categories_tags"]),
           &(&1 in ~w(en:pet-food en:dog-food en:cat-food en:bee-products en:dietary-supplements en:baby-foods en:energy-drinks))
         ) and
         not Enum.any?(List.wrap(raw["labels_tags"]), &(&1 in ~w(en:non-vegan en:non-vegetarian))) and
         Enum.all?(~w(ingredients_text_it ingredients_text), fn key ->
           Dispensa.Culinary.Label.panel(raw[key] || "") == ""
         end) and
         Enum.all?(names, fn n ->
           Dispensa.Culinary.Label.staple(%{card | "name" => n}) == form
         end) do
      {:ok, %{"evidence" => "single"}, [:named_plant],
       ["Alimento semplice riconosciuto dalla denominazione. " <> no_list()]}
    else
      error
    end
  end

  defp single_food(result, _, _, _, _, _), do: result

  # These rules read or tidy the source. Every other rule keeps the card out
  # of the menus, because part of it is a deduction or an unlisted recipe.
  # A missing unit is the exception: the owner reads those tables as grams.
  defp plain do
    ~w(unit_deduced unit_family panel_words reviewed_panel vegan_label vegan_mark vegan_name vegan_photo additives trace_only named_plant
       oil_basis name_from_panel photo_table)a
  end

  defp estimates,
    do:
      ~w(unit_deduced unit_family oil_basis serving_unit kilojoules fibre_in_carbs polyols rounding)a

  defp error({:error, reason}), do: reason
  defp error(_), do: nil

  defp copy(food, item, keys) do
    Enum.reduce(keys, food, fn key, acc ->
      if item[key] in [nil, ""], do: acc, else: Map.put(acc, key, item[key])
    end)
  end

  defp put_gluten(food, %{"gluten" => value}) when is_boolean(value),
    do: Map.put(food, "gluten", value)

  defp put_gluten(food, _), do: food

  defp put_note(food, []), do: food
  defp put_note(food, notes), do: Map.put(food, "nutrition_note", Enum.join(notes, " "))

  ## Identity

  # OFF often holds a legible name in just one of the two fields. A card with
  # no name at all can use a panel with one ingredient, never a composed one.
  defp name(item, raw, text) do
    [item["name"], raw["product_name_it"], raw["product_name"]]
    |> Enum.map(&tidy/1)
    |> Enum.find(&readable?/1)
    |> case do
      nil -> name_from_panel(text)
      name -> name
    end
  end

  defp readable?(name) do
    String.length(name) in 2..145 and Regex.match?(~r/\p{L}{2}/u, name) and
      not Regex.match?(~r/^(?:prodotto|product|test|prova|unknown|null|none)\b[\s\d]*$/iu, name)
  end

  defp name_from_panel(text) do
    name =
      text
      |> String.replace(~r/[*_]/u, " ")
      |> without_traces()
      |> String.replace(~r/\b100\s*%|[\s.]+$/u, "")
      |> tidy()
      |> String.trim_trailing(".")

    if name != "" and String.length(name) in 3..60 and ArchivePlants.named?(name),
      do: String.capitalize(name)
  end

  ## Nutrition

  @macros %{
    "kcal" => "energy-kcal_100g",
    "protein" => "proteins_100g",
    "carbs" => "carbohydrates_100g",
    "fat" => "fat_100g"
  }
  @details %{
    "fiber" => "fiber_100g",
    "salt" => "salt_100g",
    "sugars" => "sugars_100g",
    "saturated" => "saturated-fat_100g"
  }
  @polyols ~r/\b(?:maltitol\w*|eritritol\w*|erythritol\w*|xilitol\w*|xylitol\w*|sorbitol\w*|isomalt\w*|mannitol\w*|lactitol\w*|polioli|zuckeralkohole|e[\s-]?(?:420|421|953|965|967|968))\b/iu
  # Dry matter that can only exist if the table is per 100 g as sold.
  @dense ~r/\b(?:biscott\w*|frollin\w*|cracker\w*|grissin\w*|tarall\w*|farina|fiocchi|gallette|muesli|granola|nocciole|mandorle|noci|arachidi|anacardi|pistacchi|patatine|chips|tortillas?|nachos|cioccolato|semola|cous ?cous)\b/iu
  @wet ~r/\b(?:bevanda|drink|latte|yogurt|dessert|gelat[oi]|budino|zuppa|vellutata|insalata|surgelat\w*|cott[aeio]|pront[aeio]|crema|gnocchi|burger|succo|cremosa|al gusto|frullato|smoothie|shake)\b/iu

  defp nutrition(raw, name, text) do
    n = raw["nutriments"] || %{}

    food =
      for {key, off} <- Map.merge(@macros, @details),
          exact?(n, off),
          v = number(n[off]),
          into: %{},
          do: {key, v}

    missing = for key <- ~w(kcal protein carbs fat), is_nil(food[key]), do: key

    cond do
      missing != [] ->
        {:error, {:missing_nutrition, missing}}

      Enum.any?(~w(protein carbs fat fiber salt sugars saturated), &((food[&1] || 0) > 100)) ->
        {:error, :value_out_of_range}

      food["protein"] + food["carbs"] + food["fat"] < 0.05 and food["kcal"] < 5 ->
        {:error, :no_energy}

      true ->
        with {:ok, food, notes} <- kilojoules(food),
             {:ok, food, notes} <- balance(food, notes, name <> " " <> text),
             {:ok, food, notes} <- mass(food, notes),
             {:ok, food, notes} <- details(food, notes),
             :ok <- salt(food, name, text),
             :ok <- base(food, name, raw, text) do
          {:ok, food, notes}
        end
    end
  end

  # "< 0.1 g" is a limit, not a measurement: leave it unknown, as
  # `Dispensa.Nutrients.from_off/1` does. A photo table carries no modifier.
  defp exact?(n, "salt_100g"), do: exact?(n["salt_modifier"]) and exact?(n["sodium_modifier"])
  defp exact?(n, off), do: exact?(n[String.replace_suffix(off, "_100g", "_modifier")])
  defp exact?(modifier), do: modifier in [nil, "", "="]

  defp number(v) when is_number(v) and v >= 0, do: round2(v)

  defp number(v) when is_binary(v) do
    case Float.parse(String.replace(v, ",", ".")) do
      {n, ""} when n >= 0 -> round2(n)
      _ -> nil
    end
  end

  defp number(_), do: nil
  defp round2(v), do: Float.round(v * 1.0, 2)

  defp energy(f), do: 4 * (f["protein"] + f["carbs"]) + 9 * f["fat"] + 2 * (f["fiber"] || 0)
  defp near?(kcal, energy), do: abs(kcal - energy) <= max(10, kcal * 0.1)

  # The kcal box sometimes holds the kJ of the same label. The ratio between
  # the two is a constant, so the reading can be proven from the macros.
  defp kilojoules(f) do
    sum = energy(f)
    kcal = f["kcal"] / 4.184

    cond do
      sum >= 20 and f["kcal"] > sum * 3 and abs(kcal - sum) <= max(5, sum * 0.05) ->
        {:ok, %{f | "kcal" => round2(kcal)},
         [
           {:kilojoules,
            "Nel campo delle kcal Open Food Facts riporta i kJ (#{show(f["kcal"])}): le calorie sono la loro conversione."}
         ]}

      f["kcal"] > 950 ->
        {:error, :energy_out_of_range}

      f["kcal"] <= 0 ->
        {:error, :no_energy}

      true ->
        {:ok, f, []}
    end
  end

  defp balance(f, notes, words) do
    sum = energy(f)
    fibre = f["fiber"] || 0
    net = sum - 4 * min(fibre, f["carbs"])
    sugarless = 4 * f["protein"] + 9 * f["fat"]

    cond do
      near?(f["kcal"], sum) and total(f) <= 105 ->
        {:ok, f, notes}

      is_nil(f["fiber"]) and f["kcal"] > sum and f["kcal"] - sum <= min(40, sum * 0.25) and
          total(f) <= 105 ->
        {:ok, f, notes}

      # Tables taken from American databases count the fibre in the total
      # carbohydrates. Keep the figures as printed and declare the convention.
      # The energy has to side with this reading: when it needs both the fibre
      # and the full carbohydrates, over 105 g in 100 g, the table is wrong.
      fibre >= 1 and fibre <= f["carbs"] and total(f) - fibre <= 105 and
        near?(f["kcal"], net) and abs(f["kcal"] - net) < abs(f["kcal"] - sum) ->
        {:ok, f,
         notes ++
           [
             {:fibre_in_carbs,
              "I carboidrati della tabella comprendono probabilmente anche le fibre."}
           ]}

      # Between 0 (erythritol) and 2.4 kcal/g (the others) for the sweetener.
      words =~ @polyols and f["kcal"] < sum and f["kcal"] >= sugarless and total(f) <= 105 ->
        {:ok, f,
         notes ++
           [
             {:polyols,
              "Contiene polioli, che danno meno calorie degli altri carboidrati. Un consumo eccessivo può avere effetti lassativi."}
           ]}

      total(f) > 105 ->
        {:error, :mass}

      # Acetic acid gives 3 kcal/g and is not a carbohydrate.
      words =~ ~r/^acet[oi]\b/iu and f["kcal"] >= 10 and f["kcal"] <= 40 ->
        {:ok, f, notes}

      true ->
        {:error, :energy}
    end
  end

  defp total(f),
    do: f["protein"] + f["carbs"] + f["fat"] + (f["fiber"] || 0) + (f["salt"] || 0)

  # The tolerance OFF itself uses before reporting an impossible table.
  defp mass(f, notes) do
    if total(f) > 102 and not Enum.any?(notes, &(elem(&1, 0) == :fibre_in_carbs)),
      do:
        {:ok, f,
         notes ++
           [
             {:rounding,
              "La somma dei nutrienti supera di poco 100 g: valori arrotondati o medi dell’etichetta."}
           ]},
      else: {:ok, f, notes}
  end

  # "Of which" cannot exceed its total. The macros agree with the energy, so
  # discard the detail and leave it unknown.
  defp details(f, notes) do
    wrong =
      for {key, total, text} <- [
            {"sugars", "carbs", "zuccheri"},
            {"saturated", "fat", "grassi saturi"}
          ],
          (f[key] || 0) > f[total] + 0.05,
          do: {key, text}

    if wrong == [] do
      {:ok, f, notes}
    else
      text = Enum.map_join(wrong, " e ", &elem(&1, 1))

      {:ok, Map.drop(f, Enum.map(wrong, &elem(&1, 0))),
       notes ++
         [
           {:detail_dropped,
            "Valore di #{text} omesso: nella fonte supera il totale di cui fa parte."}
         ]}
    end
  end

  # Being salty is not an obstacle to the catalogue. A figure that such a food
  # cannot reach is a transcription error, not a salty food.
  @seasoning ~r/\b(?:dad[io]|brod[oi]|bouillon|brühe|insaporitor\w*|condiment\w*|salsa di soia|soy\w*|soja|shoyu|tamari|miso|capper\w*|oliv[ae]|secc\w*|salamoia|al sale|sale|gomasio|alg[ah]\w*|kombu|wakame|nori|spezi\w*|granulare|tamarindo|teriyaki|senape|estratto|noodle\w*|ramen|istantane\w*|preparato|peperoncin\w*|harissa|sambal)\b/iu
  @salt_first ~r/^\W*(?:ingredient\w*\W+)?(?:sale|sal|salt|salz|sel|meersalz)\b/iu
  defp salt(%{"salt" => salt}, name, text) when salt > 6 do
    if name =~ @seasoning or text =~ @salt_first, do: :ok, else: {:error, :salt_implausible}
  end

  defp salt(_, _, _), do: :ok

  @flour_mix ~r/\b(?:mix|preparato)\b.*\b(?:pancakes?|waffle|pane|pizza|tort[ae]|dolc[ei]|muffin)\b|\b(?:pancakes?|waffle)\b.*\b(?:mix|preparato)\b/iu
  @tomato ~r/^(?:passata|polpa di pomodoro|pomodori pelati|pelati)\b/iu

  # Figures that the named food cannot have, whatever the brand: values of the
  # cooked food or of a serving, or the table of another product.
  defp implausible(f) do
    [
      {~r/^(?:\w+\s+)?(?:spaghett\w*|penne|fusilli|rigatoni|vermicelli|linguine|sedani(?:ni)?|maccheroni|farfalle)\b/iu,
       f["kcal"] < 200 or f["kcal"] > 430},
      {~r/^(?:farro|orzo|riso)\s+(?:perlato|decorticato|integrale|carnaroli|arborio|basmati)\s*(?:bio\w*)?$/iu,
       f["kcal"] < 250},
      {~r/\b(?:chips|tortillas?)\b/iu, f["kcal"] < 200},
      {~r/\bprotein\w*\s+powder\b|\bproteine\s+in\s+polvere\b|^(?:\w+\s+)?vegan\s+protein$/iu,
       f["kcal"] < 250},
      {~r/^(?:noci|mandorle|nocciole|anacardi|pistacchi|arachidi)\b/iu, f["protein"] < 5},
      {~r/^(?:uva\s+sultanina|uvetta|uva\s+passa)\b/iu, f["fat"] > 5},
      {~r/^(?:fiocchi\s+(?:di\s+|d['’]\s*)?)?avena(?:\s+bio\w*)?$/iu, f["fat"] > 14},
      {~r/\bpop\s?corn\b|^mais\b/iu, f["protein"] > 18},
      {~r/^(?:barbabietol[ae]|ananas|mel[ae]|per[ae]|banan[ae]|fragole|carote|pomodori|zucchine)(?:\s+bio\w*)?$/iu,
       f["kcal"] > 200},
      {~r/^semi\b/iu, f["kcal"] < 100},
      {~r/\bsoffiat[oaie]\b/iu, f["kcal"] < 250},
      {~r/^quinoa(?:\s+\w+)?$/iu, f["kcal"] < 250},
      {~r/^(?:olio|huile|olive\s+oil)\b/iu,
       f["kcal"] < 700 or (f["fiber"] || 0) > 1 or (f["salt"] || 0) > 0.5}
    ]
  end

  # Values per serving or of the ready dish written in the per 100 g column.
  defp base(f, name, raw, text) do
    fluid = Barcode.unit(raw) == "ml"

    cond do
      not fluid and name =~ @dense and not Regex.match?(@wet, name) and f["kcal"] < 200 ->
        {:error, :base_implausible}

      fluid and name =~ ~r/\b(?:bevanda|drink|succo|spremuta|latte)\b/iu and
          (f["kcal"] > 160 or (f["salt"] || 0) > 1.5) ->
        {:error, :base_implausible}

      name =~ @flour_mix and not Regex.match?(@wet, name) and f["kcal"] < 300 ->
        {:error, :base_implausible}

      name =~ @tomato and f["kcal"] > 60 ->
        {:error, :base_implausible}

      Enum.any?(implausible(f), fn {pattern, wrong} -> wrong and name =~ pattern end) and
          not Regex.match?(@wet, name) ->
        {:error, :base_implausible}

      # A stock cube or dry noodles with the figures of the bowl once ready.
      text =~ @salt_first and (f["salt"] || 0) < 10 and name =~ ~r/\b(?:brod[oi]|dad[io])\b/iu ->
        {:error, :base_implausible}

      name =~ ~r/\b(?:ramen|noodles?|istantane\w*)\b/iu and f["kcal"] < 150 and
          (Barcode.draft(raw, "0")["pack"] || 1000) <= 130 ->
        {:error, :base_implausible}

      true ->
        :ok
    end
  end

  defp show(n), do: n |> round() |> Integer.to_string()

  ## Unit

  @fluid ~r/\b(?:bevand[ae]|drink\w*|succ[oh]\w*|spremut\w*|nettare|smoothie|frullat[oi]|shake|latte|barista|limonata|aranciata|cola|soda|tonica|tè|tea|the|sciropp[oi]|aceto|acet[oi]|vinegar|vinaigre|essig|glassa|olio|oil|huile|öl|salsa|salse|sauce|sugo|sughi|ragù|ragu|ketchup|maionese|mayo\w*|gelat[oi]|sorbett[oi]|ghiacciol\w*|panna|crema da cucina|cucina|brodo|estratto|birra|beer|vino|liquore|liquido|liquid|gocce|condimento|passata|agave|melassa|malto|kombucha|kefir|water|acqua|juice|cream|jus|saft)\b/iu
  @drink ~r/\b(?:bevand[ae]|drink\w*|succ[oh]\w*|spremut\w*|nettare|smoothie|barista|limonata|aranciata|cola|juice|jus|saft|sojadrink|milk|oat|avena da bere)\b/iu

  @by_weight ~r/^(?:la\s+)?(?:passata|polpa di pomodoro|pomodori pelati|pelati|zupp[ae]|vellutat[ae]|minestron[ei]|passato di verdure)\b/iu
  @by_volume ~r/\b(?:bevanda|drink|succo|spremuta)\b/iu

  defp unit(raw, label, f, name, text) do
    read = label["unit"]
    pack = label["pack"]
    oil = f != %{} and f["fat"] >= 90 and f["protein"] <= 0.5 and f["carbs"] <= 0.5

    cond do
      f == %{} ->
        {:error, :unit}

      # 100 ml of any vegetable oil weigh about 92 g. 100 g of fat therefore
      # prove a table per 100 g, 91-93 g with matching energy one per 100 ml.
      oil and f["fat"] >= 98.5 and f["kcal"] >= 880 ->
        oil_basis("g", read, pack)

      oil and f["fat"] <= 93 and f["kcal"] >= 810 and f["kcal"] <= 840 ->
        oil_basis("ml", read, pack)

      oil and name =~ ~r/\b(?:ol[io]o?|oil|huile|öl|olivenöl)\b/iu ->
        {:error, :oil_basis}

      read in ["g", "ml"] and Barcode.serving_matches?(raw, read) ->
        {:ok, read, pack, [], []}

      # The pack is explicit, only the serving disagrees.
      read == "g" and not Regex.match?(@drink, name) ->
        serving(read, pack)

      read == "ml" and name =~ @drink ->
        serving(read, pack)

      read in ["g", "ml"] ->
        {:error, :unit_conflict}

      ounces?(raw) ->
        {:error, :unit}

      # EU labels give solids per 100 g. No drink holds this much dry matter.
      dry(f) >= 30 and not Regex.match?(@fluid, name) ->
        deduced()

      not Regex.match?(@fluid, name) and solid?(name, text) ->
        deduced()

      # The other packs of the archive settle the convention: every soup and
      # 135 tomato purees out of 137 are sold by weight, 100 plant drinks out
      # of 101 by volume. Families without such a clear majority stay out.
      name =~ @by_weight and not Regex.match?(@drink, name) ->
        family("g")

      name =~ @by_volume and dry(f) <= 25 and f["kcal"] <= 120 ->
        family("ml")

      true ->
        {:error, :unit}
    end
  end

  # The heading of the table settles the unit. Keep the pack only if it uses
  # the same one: grams and millilitres are never converted.
  defp photo_unit(nil, _), do: nil

  defp photo_unit(unit, label) do
    pack = if label["unit"] == unit, do: label["pack"]
    {:ok, unit, pack, [:photo_table], ["Valori letti sulla foto dell’etichetta."]}
  end

  defp oil_basis(unit, unit, pack), do: {:ok, unit, pack, [], []}

  defp oil_basis(unit, _, _),
    do:
      {:ok, unit, nil, [:oil_basis],
       [
         "Per il peso specifico dell’olio questi valori possono riferirsi soltanto a 100 #{unit}. Il formato della confezione non è stato convertito."
       ]}

  defp serving(unit, pack),
    do:
      {:ok, unit, pack, [:serving_unit],
       [
         "Base di 100 #{unit} dalla confezione. La porzione di Open Food Facts usa un’altra unità e non è stata convertita."
       ]}

  defp family(unit),
    do:
      {:ok, unit, nil, [:unit_family],
       ["Base di 100 #{unit} dedotta dagli altri prodotti dello stesso tipo nell’archivio."]}

  defp deduced, do: {:ok, "g", nil, [:unit_deduced], []}

  defp dry(f), do: f["protein"] + f["carbs"] + f["fat"] + (f["fiber"] || 0)

  # A quantity in ounces or cups says nothing about the basis of the table.
  defp ounces?(raw),
    do: to_string(raw["quantity"]) =~ ~r/\b(?:fl\.? ?oz|floz|pint|gallon)\b/iu

  @solid ~r/\b(?:tofu|tempeh|seitan|burger|hamburger|polpett\w*|cotolett\w*|crocchett\w*|nuggets?|falafel|wurstel|würstel|affettat\w*|medaglion\w*|svizzer\w*|spezzatin\w*|bocconcin\w*|straccett\w*|hummus|insalat\w*|verdur\w*|spinaci|broccoli|zucchin\w*|carot\w*|peperon\w*|melanzan\w*|fagiol\w*|ceci|lenticchi\w*|piselli|edamame|mais|funghi|champignon\w*|cavol\w*|asparag\w*|carciof\w*|patat\w*|gnocch\w*|ravioli|tortell\w*|lasagn\w*|pizza|focacci\w*|pane|panin\w*|mel[ae]|per[ae]|banan\w*|fragol\w*|mirtill\w*|lampon\w*|ananas|mango|avocado|pomodor\w*|cetriol\w*|finocchi\w*|zucca|olive|arrosto|spiedin\w*|involtin\w*|yogurt|ragù di \w+|patè|paté|macedonia|castagn\w*|marron\w*|riso|cous ?cous|quinoa|farro|orzo)\b/iu
  defp solid?(name, text),
    do: name =~ @solid and not Regex.match?(~r/^(?:acqua|water|eau)\b/iu, text)

  ## Vegan evidence

  # Animal words that `Barcode` does not know, from the languages found on the
  # packs sold in Italy. Used on panels that OFF could not fully parse.
  @foreign ~r/\b(?:
    υδρόλυμα\sκολλαγόνου|αποβουτυρωμένο\sγάλα|γάλα\sσε\sσκόνη|lait\w*|crème|beurre|œuf\w*|oeuf\w*|blanc\sd['’]œuf|gélatine|poisson|poulet|porc|bœuf|boeuf|canard|crevette\w*|lactose|lactosérum|
    vollmilch\w*|magermilch\w*|milch(?!s[äa]ure)\w*|molke\w*|butter|butterfett|butterreinfett|sahne|quark|joghurt|laktose|vollei\w*|eigelb|eiweißpulver|hühnerei\w*|rind\w*|schwein\w*|huhn|hähnchen|fisch|lachs|bienenwachs|schellack|
    leche|nata|mantequilla|queso|suero|yema|clara\sde\shuevo|gelatina|pollo|cerdo|ternera|atún|lactosa|
    leite|manteiga|queijo|ovos?|soro|natas|
    melk\w*|wei(?=poeder)|boter|kaas|ei|eieren|eigeel|honing|vlees|varken\w*|kip|vis|
    mlék\w*|mlek\w*|mlijek\w*|mliek\w*|smetan\w*|másl\w*|masł\w*|maslac|syrovátk\w*|serwatk\w*|sirutk\w*|vejce|vajce|vaječn\w*|jaj[ae]\w*|sýr|ser|med|miód|želatin\w*|żelatyn\w*|
    tej|tejpor|vaj|tojás\w*|méz|sajt|lapte|unt|ouă|oua|miere|zer|brânz\w*|
    mjölk\w*|mælk\w*|melkepulver|smör|smør|ägg\w*|æg|egg\w*|honung|honning|vassle|ost|maito\w*|voi|kananmuna\w*|hunaja|juusto|
    casein\w*|kasein\w*|caseïne|lactose|whey|cream|yolk\w*|albumen|anchov\w*|squid|oyster\w*|crab|collagen\w*|tallow|bone\sphosphate|carmin\w*|cochineal|karmin|lanolin\w*|lanolina|propoli|propolis|honig\w*
  )\b/iux

  @traces ~r/\b(?:μπορεί\s+να\s+περιέχει|pu[oòó']?\s*(?:anche\s+)?contenere|potrebbe\s+contenere|possono\s+contenere|eventuali\s+tracce|possibili\s+tracce|tracce|contiene\s+tracce|may\s+(?:also\s+)?contain|traces?\s+of|peut\s+(?:également\s+|aussi\s+)?contenir|traces?\s+(?:éventuelles?\s+)?d[e'’]|puede\s+contener|pode\s+conter|kann\s+(?:auch\s+)?(?:spuren|enthalten)|kan\s+(?:sporen|bevatten|indeholde|innehålla)|může\s+obsahovat|môže\s+obsahovať|može\s+(?:sadrž\w*|zawierać)|lahko\s+vsebuje|może\s+zawierać|tartalmazhat|poate\s+con[țt]ine|(?:prodott[oa]|confezionat[oa]|realizzat[oa]|lavorat[oa]|fabbricat[oa])\s+in\s+(?:uno\s+|un\s+)?(?:stabiliment\w*|laboratori\w*|ambient\w*|line[ae])|nello\s+stabilimento|(?:made|produced|packed)\s+in\s+a\s+(?:factory|facility)|(?:fabriqué|élaboré)\s+dans\s+un\s+(?:atelier|établissement))(?:[^.;\n()]|\([^.;\n()]*\))*/iu

  # Plain absences and vegetable homonyms, in the languages of the archive.
  @absent ~r/\b(?:senza|privo\s+di|non\s+contiene|sans|without|ohne|sin|sem|zero|no|free\s+from)\s+(?:(?:aggiunta\s+di\s+)?(?:latte|uov[ao]|lattosio|burro|derivati\s+(?:del\s+latte|animali)|glutine|proteine\s+del\s+latte|panna|strutto|carne|formaggio|miele|pesce|milk|eggs?|lactose|dairy|gluten|lait|œufs?|oeufs?|beurre|milch|eier?|laktose|leche|huevos?|lactosa)(?:\s*(?:,|e|o|ed|et|ni|né|and|or|und|y)\s*)?)+|\b(?:lactose|dairy|milk|egg|latte|lattosio)[\s-]+free\b|\blaktosefrei\w*\b|\bper\s+(?:carni|carne|pesce|pesci|uova|arrosti)\b(?:\s+e\s+frittat[ae])?/iu
  @qualified_flavour ~r/\bpreparazione aromatica gusto (?:di )?(bacon|pollo|prosciutto)(?=\s*(?:\d+(?:[.,]\d+)?\s*%)?\s*\([^()]*\barom[ai]\b[^()]*\))/iu

  def qualified_flavour?(name, panel) do
    with [_, flavour] <- Regex.run(~r/\bgusto (?:di )?(bacon|pollo|prosciutto)$/iu, name),
         [_, ingredient] <- Regex.run(@qualified_flavour, without_traces(panel)) do
      String.downcase(flavour) == String.downcase(ingredient)
    else
      _ -> false
    end
  end

  @homonyms ~r/\b(?:beurre\s+de\s+(?:cacao|cacahu\w+|karité|coco|cajou|amandes?)|manteiga\s+de\s+(?:cacau|amendoim)|mantequilla\s+de\s+(?:cacao|cacahuete)|burro\s+(?:di\s+)?(?:cacao|karit\w+|arachidi|cocco)|cacao\s+burro|cocoa\s*,?\s*butter|(?:cacao|peanut|almond|cashew|shea|cocoa|pistachio|nut(?:\s+mix)?|hazelnut)\s+butter|burro\s+(?:di\s+|d['’]\s*)?(?:pistacch\w*|arachid\w*|mandorl\w*|nocciol\w*|anacard\w*|frutta\s+secca)|lait\s+d['’]\s*(?:avoine|amandes?)|kakao\s*butter|boter\s+van\s+cacao|cacao\s*boter|lait\s+de\s+(?:coco|soja|riz|amandes?|noix\s+de\s+coco|coton)|leche\s+de\s+(?:coco|soja|arroz|almendras?|avena)|leite\s+de\s+coco|latte\s+(?:di\s+|in\s+polvere\s+di\s+)?(?:noce\s+di\s+)?(?:cocco|soia|riso|mandorl[ae]|avena)|(?:coconut|soya?|rice|oat|almond|cashew)\s+(?:milk|cream|yogh?urt)|cr[eè]me?\s+de\s+(?:coco|tartre|riz|noix\s+de\s+coco)|cream\s+of\s+tartar|(?:crema|panna)\s+di\s+(?:cocco|soia|riso)|kokos\s*milch\w*|soja\s*milch|hafer\s*milch|soy\s+cream|creamed\s+coconut|vegan[eoai]?\s+(?:cheese|butter|cream)|fermenti\s+lattici|latt?ic\w*\s+(?:acid|ferment\w*)|milchsäure\w*|cera\s+(?:di\s+)?carnauba|butter\s*bean\w*|egg\s*plant\w*|gelatina\s+vegetale|melkzuur\w*|laitues?|kakaov[ée]\s+m[áa]slo|mas[łl]o\s+kakaowe|kakaowe\s+mas[łl]o|(?:rýžové|sójové|kokosové)\s+mléko|cr[eè]me\s+fra[iî]che\s+de\s+(?:noix|soja|coco|amandes?)[^,]*)\b/iu

  # Origin unknown without a vegan claim on the pack.
  @uncertain ~r/\b(?:arom[iae]|aromatizzant\w*|flavou?r\w*|arômes?|aroma's|e[\s-]?(?:422|470[ab]?|471|472[a-f]?|473|474|475|476|477|478|479b?|481|482|483|491|492|493|494|495|570|572|585|627|631|635|640|910|920|921|1518|153|161g|304|322a|430|431|432|433|434|435|436)|mono\s*-?\s*e?\s*(?:e|and|et|und)?\s*-?\s*di\s*-?\s*glicerid\w*|mono[\s-]*(?:and|et|und)[\s-]*di[\s-]*gly[cz]erid\w*|monoglicerid\w*|digliceridi|esteri|glicerol\w*|glicerina|glycerol|glycerin\w*|umettante|enzim\w*|enzymes?|vitamin[ae]?\s*d\d?|vitamin(?:e|s)?(?!\s*c\b)|omega[\s-]?3|stearat\w*|stearic\w*|acido\s+stearico|inosinat\w*|guanilat\w*|ribonucleotid\w*|cistein\w*|l-carnitin\w*|taurin\w*|creatin\w*|coadiuvant\w*|cera|wax|grassi\s+(?:alimentari|raffinati)|shortening|proteine\s+(?:idrolizzate|animali)|yogurt\s+cultures|colture\s+(?:di|dello)\s+yogurt|joghurtkulturen|glucosamin\w*|colorant[ei]|chewing|gomma\s+base)\b/iu
  @vegetable_source ~r/\b(?:mono\s*-?\s*e?\s*(?:e)?\s*-?\s*di\s*-?\s*glicerid\w*)\s+degli\s+acidi\s+grassi\s*\(?di\s+origine\s+vegetale\)?|(?:e[\s-]?47[12][a-f]?|glicerolo|glicerina|emulsionanti?)\s*\(?\s*(?:di\s+origine\s+)?vegetale\)?/iu
  # EU rule: "natural flavouring of X" comes at least 95% from X.
  @named_aroma ~r/\b(?:arom[iae]|estratt[oi])\s+natural[ei]\s+(?:di|d['’])\s*(?:limone|limoni|vaniglia|arancia|agrumi|menta|zenzero|rosmarino|basilico|origano|peperoncino|paprika|cannella|mandorla|nocciola|cocco|fragola|lampone|mirtillo|mela|pesca|albicocca|bergamotto|mandarino|frutta|pomodoro|aglio|cipolla|salvia|timo|anice|finocchio)\b|\b(?:arom[iae])\s+natural[ei]\s*\((?:contiene\s+)?(?:peperoncino|paprika|limone|vaniglia|sedano)[^)]*\)|\b(?:colorant[ei]\s*:?\s*(?:e[\s-]?(?:100|101|140|141|150[a-d]|160[a-e]|162|163|170|171|172)|curcum\w*|carot\w*|barbabietola|caramello|succo|estratto|concentrat\w*|spirulina|annatto|betanina|rosso\s+di\s+barbabietola|antociani|gluconato))\b/iu
  @junk ~r/^\W*(?:gluten\w*|glutine|soia|soja|gluten[\s-]free|senza glutine|potassio|e\d{3})\W*$|\b(?:valori nutrizionali|velori nut\w*|nutritional values|dichiarazione nutrizionale|informazioni nutrizionali)\b/iu
  @claim ~r/\b(?:vegan\w*|100\s*%\s*(?:vegetale|vegan\w*|plant\w*|veg)|végétalien\w*|pflanzlich\w*)\b/iu

  # Attached footnote digits break word boundaries on both plant and animal
  # ingredients, e.g. cocoa butter¹ and milk². Keep the source panel unchanged.
  def without_footnotes(text), do: String.replace(text, ~r/[⁰¹²³⁴⁵⁶⁷⁸⁹]+/u, " ")

  @doc "Text used to look for animal ingredients: no traces, absences or homonyms."
  def core(text) when is_binary(text) do
    # Keep line breaks until the trace clauses have been removed: an
    # ingredient list can follow a trace warning on a separate line.
    text
    |> String.split(~r/\r\n|\r|\n/u)
    |> Enum.map_join("\n", &tidy/1)
    |> without_footnotes()
    |> precaution()
    |> without_traces()
    |> String.replace(~r/[_*]/u, " ")
    # A qualifier on a flour or cereal ends at the ingredient separator.
    # "Farina di avena senza glutine, strutto" still contains lard.
    |> String.replace(
      ~r/\b(farin[ae]|amido|fecola|avena|riso|mais|frumento|grano|fiocchi|cereali|pangrattato|pasta|lievito|biscotti|cioccolato)\s+senza\s+(glutine|lattosio|latte|uova)\s*,/iu,
      fn qualifier -> String.replace_suffix(qualifier, ",", ";") end
    )
    |> String.replace(~r/\bsenza\s+gelatina\b(?!\s+(?:vegetale|di|animale)\b)/iu, " ")
    |> String.replace(
      ~r/\bsenza latte derivati del latte e glutine(?=[;,.]\s+naturalmente senza lattosio\b)/iu,
      " "
    )
    # Some transcriptions split the final absence statement at a full stop or
    # spell "derivati" as "derivanti". Consume only the specified words.
    |> String.replace(
      ~r/\bsenza latte(?:\s*(?:,|e)\s*derivanti del latte(?: e glutine)?|\.\s+derivati del latte e glutine(?=\.\s+naturalmente senza lattosio\b))\b/iu,
      " "
    )
    |> String.replace(
      ~r/\bnon contiene né (latte|uova|soia|glutine) né (latte|uova|soia|glutine)\b/iu,
      " "
    )
    |> String.replace(@absent, " ")
    # Named cultures are not yogurt as an ingredient. Keep the strains and
    # any dairy carrier in the panel for the ordinary animal checks.
    |> String.replace(
      ~r/\bfermenti vivi dello yogurt(?=\s*\((?:streptococcus|lactobacillus)\b)/iu,
      "fermenti vivi"
    )
    # A fully enumerated flavour preparation can be named after meat.
    # Only the flavour name is qualified. Screen every actual subingredient.
    |> String.replace(
      @qualified_flavour,
      "preparazione aromatica"
    )
    |> String.replace(@homonyms, " vegetale ")
  end

  def core(_), do: ""

  # Do not let the punctuation before a repeated warning turn a trace
  # into an ingredient. Keep anything outside that exact final sentence.
  defp precaution(text) do
    if text =~ ~r/\bpuò contenere\b[^;.\n]*\blatte\b[^;.\n]*\buov[oa]\b/iu do
      String.replace(
        text,
        ~r/\bavvertenza:\s*il prodotto non può essere consumato da chi è allergico a latte e uova\.?\s*$/iu,
        ""
      )
    else
      text
    end
  end

  @doc "Remove trace notices, preserving ingredients after a closing parenthesis or new line."
  def without_traces(text), do: String.replace(text, @traces, " ")

  @doc "An animal word outside of traces, absences and vegetable homonyms."
  def animal?(text) do
    text = core(text)
    Barcode.blocked?(text) or Regex.match?(@foreign, text)
  end

  # Names are short: words such as "voi", "med" or "crème" mean other things.
  defp animal_name?(name) do
    name = core(name)

    Barcode.blocked?(name) or
      name =~
        ~r/\b(?:leche|mantequilla|queso|joghurt|quark|sahne|chorizo|salami|collagen\w*|honig|melk|kaas|mjölk|egg)\b/iu
  end

  @doc "The legible lists of the record, the Italian one first."
  def panels(raw) do
    for key <- ~w(ingredients_text_it ingredients_text),
        text = tidy(raw[key]),
        text != "",
        not Regex.match?(@junk, text),
        core(text) =~ ~r/\p{L}{3}/u,
        uniq: true,
        do: text
  end

  # Neither OFF nor the rest of the archive can read most of the panel, or
  # stray letters were left by the reading: the recipe counts as absent. A
  # list in a rarer language is still a list, because OFF recognises it.
  defp garbled?(text, raw, words) do
    all = words(text)
    unknown = (raw["unknown_ingredients_n"] || 0) > (raw["ingredients_n"] || 0) / 2

    core(text) =~ ~r/\bd\s+\p{Ll}\s*,/u or
      (unknown and length(all) >= 3 and length(unread(text, words)) > length(all) / 2)
  end

  # "Cannellini" on a panel of apples and blueberries: one of the two belongs
  # to another product, and nobody can tell whose figures they are.
  @pulse ~r/\b(?:fagiol\w*|cannellin\w*|borlott\w*|ceci|lenticchi\w*)\b/iu
  @pulses ~r/fagiol|cannellin|borlott|\bcec|lenticch|bean|haricot|bohne|azuki|adzuki|chick|pois|kicher|kikker|lentil|lentej|linsen|garbanz|alubia|frijol|judía|legum|нут/iu
  defp other_recipe?(name, texts),
    do: name =~ @pulse and texts != [] and not Enum.any?(texts, &(&1 =~ @pulses))

  # Only the offline, revision-matched ingredient review allows generic flavourings
  # and variable-origin emulsifiers. A review is never itself a vegan label.
  @plant_basis ~r/\b(?:farin[ae]|frumento|grano|semol[ao]|mais|ris[oa]|orzo|avena|cereali|soia|soja|tofu|tempeh|legumi|ceci|lenticchie|fagioli|piselli|verdure|ortaggi|pomodor[oi]|patat[ae]|olio di (?:palma|girasole|semi|oliva)|olive|frutta|mela|mele|pera|pere|pesca|aranc[ie]\w*|limon[ei]|nocciole|mandorl[ae]|cacao|arachidi|sesamo|semi|uva|cocco|wheat|flour|oats|soy|rice|potatoes|farine|blé|maïs|riz|weizenmehl|reis|vegetale)\b/iu
  # Additional plants often found in ready salads, preserves and drinks.
  # Only for a second, positive ingredient review by SpesaVeg at the same GTIN.
  @produce_basis ~r/\b(?:cicoria|indivia|radicchio|zucca|carote|cipoll\w*|rape|rapa|peperon\w*|cetriol\w*|capperi|mirtill\w*|fagiolini|bergamotto|cedro|canna|marron[ie]|fichi|chinotto|mandarini|fragole|amarene|albicocc\w*|ananas|ciliegie|datteri|clementine|pannocchiette|menta|zenzero|sambuco|olio extra vergine di oliva)\b/iu
  @remaining_doubts ~r/\b(?:vitamin[ae]?\s*d3?|colecalciferolo|lanolin\w*|enzim\w*|mieli|polline|coadiuvant\w*|grassi animali|olio di pesce|collagen\w*|animal fat|milchzucker|kumelk|insett\w*|acheta|tenebrio)\b/iu
  defp vegan(name, brand, texts, raw, words, photo, opts) do
    labels = List.wrap(raw["labels_tags"])
    tags = List.wrap(raw["ingredients_analysis_tags"])
    claimed = "en:vegan" in labels
    mark = ArchiveForms.mark(labels)
    allergens = List.wrap(raw["allergens_tags"])
    all = [raw["ingredients_text"], raw["ingredients_text_it"]]

    flagged =
      Enum.any?(allergens, &(&1 in ~w(en:milk en:eggs en:fish en:crustaceans en:molluscs))) and
        not explained?(all)

    names =
      [name, raw["product_name"], raw["product_name_it"]]
      |> Enum.map(&tidy/1)
      |> Enum.uniq()

    cond do
      Enum.any?(all, &(is_binary(&1) and animal?(&1))) ->
        {:error, :animal_ingredient}

      other_recipe?(name, texts) ->
        {:error, :other_recipe}

      Enum.any?(names, &animal_name?/1) and not (claimed and imitation?(names, texts, brand)) ->
        {:error, :animal_name}

      Enum.any?(~w(en:non-vegan en:non-vegetarian), &(&1 in tags)) and not explained?(all) ->
        {:error, :off_non_vegan}

      flagged and texts != [] and (claimed or Enum.all?(texts, &ArchivePlants.named?(core(&1)))) ->
        with {:ok, evidence, rules, notes} <- listed(texts, claimed, raw, words) do
          {:ok, evidence, rules ++ [:allergen_notice],
           notes ++
             [
               "Open Food Facts segnala anche un allergene di origine animale che la lista degli ingredienti non riporta: controlla la confezione."
             ]}
        end

      flagged ->
        {:error, :animal_allergen}

      (Keyword.get(opts, :reviewed_panel) == true or Keyword.get(opts, :spesaveg) == true) and
        texts != [] and
        hd(texts) == tidy(raw["ingredients_text"]) and
        not Enum.any?(texts, &Regex.match?(@remaining_doubts, core(&1))) and
          (claimed or Enum.any?(texts, &Regex.match?(@plant_basis, core(&1))) or
             (Keyword.get(opts, :spesaveg) == true and
                Regex.match?(@produce_basis, core(hd(texts))))) ->
        {:ok, %{"evidence" => "ingredients"}, [:reviewed_panel], []}

      texts != [] ->
        listed(texts, claimed, raw, words)

      mark != nil and same_name?(raw) ->
        {:ok, %{"evidence" => "label", "vegan_mark" => mark}, [:vegan_mark], [no_list()]}

      (claimed or panels(raw) == []) and names != [""] and
        Dispensa.Culinary.Label.single_count?(raw) and
          Enum.all?(Enum.reject(names, &(&1 == "")), &ArchivePlants.alone?/1) ->
        {:ok, %{"evidence" => "label"}, [:named_plant],
         ["Alimento di un solo vegetale, riconosciuto dal nome. Lista degli ingredienti assente."]}

      claimed and Regex.match?(@claim, Enum.join([name, brand || ""], " ")) ->
        {:ok, %{"evidence" => "label", "vegan_claim" => "nome"}, [:vegan_name], [no_list()]}

      claimed && ArchiveBrands.source(brand, name) ->
        {:ok, %{"evidence" => "label"}, [:vegan_brand],
         ["Il produttore dichiara vegana tutta la linea. " <> no_list()]}

      claimed && photo ->
        {:ok, %{"evidence" => "label", "vegan_claim" => "confezione"}, [:vegan_photo],
         ["Dicitura vegana letta sulla foto della confezione. " <> no_list()]}

      mark != nil ->
        {:error, :name_variant}

      claimed ->
        {:error, :only_vegan_tag}

      true ->
        {:error, :no_ingredients}
    end
  end

  defp no_list,
    do: "Lista degli ingredienti assente: controlla sulla confezione allergeni e ingredienti."

  # A vegan cold cut or cheese says so next to the word it imitates.
  defp imitation?(names, texts, brand) do
    texts != [] or ArchiveBrands.source(brand) != nil or Enum.any?(names, &imitation?/1)
  end

  defp imitation?(name) do
    name =~ @claim or
      name =~
        ~r/\b(?:vegetal[ei]|veg|veggie|alternativa|come|tipo|al gusto|gusto|senza|no|non|style|stile|plant|soia|tofu|seitan|cocco|riso|cacao|arachidi|avena|mandorl\w*|anacard\w*|karit\w*|mopur|vegburger|per|meat[\s-]?free|free|mozzarisella|fermaggio)\b/iu
  end

  # OFF counted a "may contain" or a denied ingredient as part of the recipe.
  defp explained?(texts) do
    Enum.any?(texts, fn text ->
      is_binary(text) and not animal?(text) and
        (Barcode.blocked?(plain_text(text)) or plain_text(text) =~ @foreign)
    end)
  end

  # Keep the words that `Barcode` would strip by itself.
  defp plain_text(text) do
    text
    |> tidy()
    |> String.replace(~r/[_*]/u, " ")
    |> String.replace(
      ~r/\b(?:pu[oò]|potrebbe|contenere|contain|tracce|senza|privo|spuren|may)\b/iu,
      " "
    )
  end

  # Same product once case, spaces and punctuation are ignored. A different
  # word is a different variant until someone reads the pack.
  defp same_name?(raw) do
    [raw["product_name"], raw["product_name_it"]]
    |> Enum.map(&(&1 |> tidy() |> String.downcase() |> String.replace(~r/[^\p{L}\d]+/u, "")))
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
    |> length() <= 1
  end

  defp listed(texts, claimed, raw, words) do
    unread = Enum.flat_map(texts, &unread(&1, words))
    parsed = raw["unknown_ingredients_n"] == 0 and (raw["ingredients_n"] || 0) > 0
    tags = List.wrap(raw["ingredients_analysis_tags"])
    source = %{"evidence" => "ingredients"}

    uncertain =
      Enum.any?(texts, fn text ->
        text = text |> core() |> String.replace(@vegetable_source, " ")
        String.replace(text, @named_aroma, " ") =~ @uncertain
      end)

    cond do
      claimed ->
        {:ok, source, [:vegan_label], []}

      uncertain ->
        {:error, :uncertain_additive}

      parsed and "en:vegan" in tags ->
        {:ok, source, [:additives], []}

      unread == [] ->
        {:ok, source, [:panel_words], []}

      # A few typos, Latin names or places in an otherwise readable recipe.
      "en:vegan" in tags and length(unread) <= 8 and Enum.any?(texts, &(&1 =~ ~r/[,(]/)) and
          length(unread) <= 0.4 * length(Enum.flat_map(texts, &words/1)) ->
        {:ok, source, [:panel_mostly_read], []}

      true ->
        {:error, {:unread_words, Enum.uniq(unread)}}
    end
  end

  defp unread(text, words), do: for(w <- words(text), not MapSet.member?(words, w), do: w)

  @doc """
  Vocabulary of the panels that OFF parsed in full on products declared vegan.
  A word needs two such products, so a typo cannot vouch for itself.
  """
  def vocabulary(reviews) do
    counts =
      for {_, raw} <- reviews,
          "en:vegan" in List.wrap(raw["ingredients_analysis_tags"]),
          raw["unknown_ingredients_n"] == 0,
          # Two panels of one product are still a single witness.
          word <-
            raw
            |> panels()
            |> Enum.reject(&animal?/1)
            |> Enum.flat_map(&words/1)
            |> Enum.uniq(),
          reduce: %{} do
        acc -> Map.update(acc, word, 1, &(&1 + 1))
      end

    for({word, n} <- counts, n >= 2, into: MapSet.new(), do: word)
  end

  defp words(text) do
    text
    |> core()
    |> String.downcase()
    |> then(&Regex.scan(~r/\p{L}{3,}/u, &1))
    |> List.flatten()
  end

  ## Form

  # Never eaten as they are weighed: the label gives the dry product or the
  # brew, and nobody can tell which one a person has logged.
  @brewed ~r/\b(?:capsul\w*|cialde?\s+(?:ese|caff\w*)|caff[eèé]|coffee|kaffee?|espresso|moka|arabica|robusta|nespresso|tisan[ae]|infus\w*|infusion\w*|camomilla|kamille|kr[äa]utertee|t[eèé]\s+(?:verde|nero|bianco|matcha|alla|al|ai|deteinato|earl)|tè|thé|tee|tea|teas|sencha|rooibos|karkad[eè]|mate|bancha|decaffeinat\w*|deca|filtri|bustine)\b/iu
  @soluble ~r/\b(?:solubil\w*|istantane\w*|instant|biscott\w*|cioccolat\w*|gelat[oi]|dessert|crema|bevanda|drink|crunchy|granola|barrett\w*|praline|muesli|yogurt|torta|wafer|budino|bar|fredda|freddo|latte|matcha in polvere|fagioli|porridge|limone|pesca)\b/iu
  @leaves ~r/^\W*(?:100\s*%\s*)?(?:miscela\s+di\s+)?(?:caff[eèé]|coffee|kaffee?|caf[eé]|arabica|t[eèé]\s|tè\b|thé|tea\b|green tea|organic green tea|grüner tee|schwarzer tee|camomilla|kamille|matricaria|fiori di camomilla|rooibos|mate\b|finocchio\s+\d+%,\s*liquirizia|foglie\s+di)/iu
  @pills ~r/\b(?:compress\w*|capsule|softgel|tavolett[ae] masticabil\w*|gocce|drops?|tinctur\w*|tablets?|perle|integratore|drenante|spray|cbd|collutorio|dentifric\w*|sapone|shampoo|cosmetic\w*|mangime|candel\w*|pre[\s-]?workout|bcaa\w*|creatin\w*|glutamin\w*|multivitamin\w*|omega\s*3|vitamin\w* [abcdek]\d*|magnesio|potassio|elettroliti|colla|colla\w* alimentare|colorant[ei]|coloranti? alimentar\w*|colore)\b/iu
  @cook ~r/\b(?:da\s+cuocere|previa\s+cottura|cuocere\s+(?:prima|completamente|bene)|deve\s+essere\s+(?:\w+\s+)?cotto|non\s+(?:consumare|adatto\s+al\s+consumo)\s+(?:a\s+)?crud\w*|consumare\s+(?:previa\s+cottura|cotto)|non\s+adatto\s+al\s+consumo\s+a\s+freddo)\b/iu
  @alcohol ~r/\b(?:birra|beer|bier|bière|vino|wine|wein|prosecco|spumante|grappa|liquore|liqueur|amaro|vodka|rum|gin|whisky|spritz|aperitivo alcolico|sidro|cider|limoncello|lager|ipa|pils\w*|weiss\w*)\b/iu

  defp form(name, text, raw, f, unit) do
    alerts = List.wrap(raw["alerts"])
    solid = match?({:ok, "g", _, _, _}, unit)
    kcal = f["kcal"] || 0
    all = name <> " " <> text

    cond do
      "en:alcoholic-beverages" in alerts or
          (name =~ @alcohol and
             not Regex.match?(
               ~r/\b(?:lievito di birra|aceto|analcolic\w*|cioccolat\w*|panettone|babà|gusto|salsa|biscott\w*|taralli\w*)\b/iu,
               name
             )) ->
        {:error, :alcohol}

      name =~ @pills or ("en:dietary-supplements" in alerts and not food_supplement?(f)) ->
        {:error, :supplement}

      text =~ @leaves and not Regex.match?(~r/,.*,/u, text) and
          not (solid and all =~ ~r/\bsolubil\w*|\bistantane\w*/iu and kcal >= 150) ->
        {:error, :infusion}

      name =~ @brewed and (not solid or not Regex.match?(@soluble, name) or kcal < 60) and
          not (not solid and name =~ @soluble) ->
        {:error, :infusion}

      # Beans or ground coffee: the table is the generic one of the plant.
      text =~
        ~r/\b(?:caff[eèé]|coffee|kaffee\w*|kave|kava|káva|kávé)\b|^t[eèé]\s+(?:nero|verde)/iu and
        not Regex.match?(~r/,.*,/u, text) and
          not Regex.match?(~r/\bsolubil\w*|\binstant|\blöslich/iu, all) ->
        {:error, :infusion}

      f != %{} and kcal < 5 and text == "" ->
        {:error, :no_energy}

      f != %{} and all =~ ~r/\b(?:in guscio|con guscio|con nocciolo|in baccello)\b/iu ->
        # The weight of the pack counts what is thrown away: its yield is unknown.
        {:ok, %{"pack" => nil}, [:edible_part],
         ["Pesa solo la parte che mangi, senza guscio o nocciolo."]}

      all =~ @cook or
          name =~ ~r/\b(?:crud[oaie]|preparat[oi]|mix|impasto|pasta sfoglia|base per)\b/iu ->
        note = "Valori del prodotto in vendita, prima della preparazione. Segui la confezione."

        if all =~ @cook,
          do: {:ok, %{"requires_cooking" => true}, [:as_sold], [note]},
          else: {:ok, %{}, [:as_sold], [note]}

      true ->
        {:ok, %{}, [], []}
    end
  end

  # Protein powders and bars are eaten by weight. Pills and shots are not.
  defp food_supplement?(f),
    do: f != %{} and f["kcal"] >= 150 and f["protein"] + f["carbs"] + f["fat"] >= 30

  @doc "Decoded entities, no markup, single spaces."
  def tidy(text) when is_binary(text) do
    text
    |> String.replace(~r/<[^>]{0,80}>/u, " ")
    |> String.replace(["&quot;", "&#34;", ",quot,"], "\"")
    |> String.replace(["&apos;", "&#39;"], "'")
    |> String.replace("&amp;", "&")
    |> String.replace(["&nbsp;", "\u00A0"], " ")
    |> String.replace(["&lt;", "&gt;", "<", ">"], " ")
    |> String.split()
    |> Enum.join(" ")
  end

  def tidy(_), do: ""
end
