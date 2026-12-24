defmodule Dispensa.Discovery.ArchiveCatalog do
  @moduledoc """
  Offline selection for a release. Join the compact, sanitised OFF cards with
  the original evidence by exact barcode. Only the compact card is exported.
  No connection to a kitchen, the network or an AI model.
  """
  alias Dispensa.{Bands, Barcode, Breakfasts, Plates, Stores}
  alias Dispensa.Discovery.{Archive, ArchiveForms, ArchiveLabels, Screen}

  @fields ~w(name brand ingredients allergens traces gluten unit pack kcal protein fat carbs salt saturated sugars fiber)

  def build(items, links, reviews, catalog) do
    {rows, results} = audit(items, links, reviews, catalog)
    {rows, Enum.frequencies_by(Map.values(results), & &1.status)}
  end

  # Already released under these IDs. Their newly recognised twins sort
  # first by barcode but must not take over stock, history or votes.
  @keep ~w(3560070444359 8002330244996 8005121216158 8023016023629)

  @doc "One outcome per barcode, including duplicates found earlier in this run."
  def audit(items, links, reviews, catalog) do
    stores =
      for {shop, %{"store" => codes}} <- links, code <- codes, reduce: %{} do
        acc -> Map.update(acc, code, [shop], &[shop | &1])
      end

    {rows, _, results} =
      items
      |> Enum.sort_by(&{&1["code"] not in @keep, &1["code"]})
      |> Enum.reduce({[], Screen.known(catalog), %{}}, fn item, {rows, seen, results} ->
        code = item["code"]
        raw = Map.fetch!(reviews, code)
        shops = Enum.uniq(List.wrap(item["shops"]) ++ Enum.sort(Map.get(stores, code, [])))
        shops = if length(shops) > 1, do: shops -- ["Altro"], else: shops

        result =
          if MapSet.member?(seen, code) or Map.has_key?(catalog, "off-" <> code),
            do: {:existing, nil},
            else: evaluate(Map.put(item, "shops", shops), raw)

        {rows, seen, status, detail} =
          case result do
            {:ok, food} ->
              if Screen.known?(seen, food) do
                {rows, seen, :duplicate, :same_product}
              else
                seen = Enum.reduce(Screen.tokens(food), seen, &MapSet.put(&2, &1))
                {[food | rows], seen, :accepted, food["evidence"]}
              end

            {why, detail} ->
              {rows, seen, why, detail}
          end

        entry = %{status: status, detail: detail, shops: shops}
        {rows, seen, Map.put(results, code, entry)}
      end)

    {Enum.sort_by(rows, & &1["barcode"]), results}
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
    code = item["code"]

    missing_unit =
      item["reason"] == @unit_warning and is_nil(item["unit"]) and is_nil(item["pack"]) and
        Enum.all?(@dimensions, &(raw[&1] in [nil, ""]))

    cond do
      (item["reason"] != nil and not missing_unit) or item["manual_only"] == true or
        item["vegan"] == false or
        item["requires_cooking"] == true or item["verdict"] in ["review", "blocked"] ->
        {:review, item["reason"] || :restricted}

      not is_binary(code) or raw["code"] != code or Barcode.normalize(code) != code ->
        {:identity, :barcode}

      not is_binary(item["name"]) or not identifiable?(item, raw) or
        not is_list(item["shops"]) or item["shops"] == [] or
          not Enum.all?(item["shops"], &(&1 in Stores.retailers() or &1 == "Altro")) ->
        {:identity, if(is_nil(item["brand"]), do: :missing_brand, else: :name_or_store)}

      not missing_unit and item["unit"] not in ["g", "ml"] ->
        {:nutrition, :unit}

      issue = nutrition_issue(item, raw) ->
        {:nutrition, issue}

      Screen.conflicting?(raw) or Barcode.blocked?(item["allergens"]) or
          "en:vegan" not in List.wrap(raw["ingredients_analysis_tags"]) ->
        {:ingredients, :conflict_or_missing_vegan_analysis}

      not matches?(item, raw) ->
        {:source, :mismatch}

      true ->
        screen(item, raw, missing_unit)
    end
  end

  defp evaluate(_, _), do: {:source, :missing}

  # A valid EAN and a matching full recipe can identify an unbranded
  # product. Do not lose a brand supplied by either source.
  defp identifiable?(%{"brand" => brand}, _) when is_binary(brand), do: String.trim(brand) != ""

  defp identifiable?(item, raw) do
    is_nil(item["brand"]) and raw["brands"] in [nil, ""] and item["ingredients"] not in [nil, ""] and
      (is_number(item["pack"]) or item["shops"] != ["Altro"])
  end

  # The archive rounds values to two decimals and removes OFF's allergen
  # markup. Never attach evidence from a different revision of a recipe.
  defp matches?(item, raw) do
    label = Barcode.draft(raw, item["code"])

    clean(label["name"]) == item["name"] and clean(label["brand"]) == (item["brand"] || "") and
      clean(label["ingredients"]) == (item["ingredients"] || "") and
      (is_nil(raw["quantity"]) or is_binary(raw["quantity"])) and
      label["unit"] == item["unit"] and
      Barcode.serving_matches?(raw, item["unit"]) and
      (is_nil(item["pack"]) or label["pack"] == item["pack"]) and
      Enum.all?(~w(kcal protein carbs fat fiber salt sugars saturated), fn key ->
        is_nil(item[key]) or (is_number(label[key]) and abs(label[key] - item[key]) <= 0.0051)
      end)
  end

  defp clean(text) do
    text |> String.replace(~r/<[^>]+>/u, " ") |> String.split() |> Enum.join(" ")
  end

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

      (f["salt"] || 0) > 3 ->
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

  # Include declared fibre (2 kcal/g). If missing, allow for its contribution
  # without recording a made-up value on the card.
  defp consistent_energy?(f) do
    energy = 4 * (f["protein"] + f["carbs"]) + 9 * f["fat"] + 2 * (f["fiber"] || 0)
    tolerance = max(10, f["kcal"] * 0.1)

    abs(f["kcal"] - energy) <= tolerance or
      (is_nil(f["fiber"]) and f["kcal"] > energy and f["kcal"] - energy <= min(40, energy * 0.25))
  end

  defp screen(item, raw, missing_unit) do
    draft = Archive.draft(item, "", [])
    ingredients = item["ingredients"] || ""

    unlisted =
      ingredients == "" and raw["ingredients_n"] in [nil, 1] and
        raw["unknown_ingredients_n"] in [nil, 0] and
        raw["ingredients_text"] in [nil, ""] and
        raw["ingredients_text_it"] in [nil, ""] and "en:vegan" in List.wrap(raw["labels_tags"]) and
        Enum.all?([raw["product_name"], raw["product_name_it"]], &(&1 in [nil, "", item["name"]]))

    food =
      item
      |> Map.take(@fields)
      |> Map.merge(%{
        "id" => "off-" <> item["code"],
        "barcode" => item["code"],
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
      |> evidence(unlisted, raw)

    analysed =
      (Screen.analysed?(raw, ingredients) or reviewed_recipe?(raw, ingredients)) and
        not Regex.match?(
          ~r/^(?:pu[oò] contenere|potrebbe contenere|tracce di|may contain|gluten$|glutine$)/iu,
          ingredients
        ) and
        not Regex.match?(
          ~r/\b(aroma|vitamin[ae]|lanolina|enzimi|caglio|coadiuvante|e[\s-]?\d{3,4}[a-z])\b/iu,
          ingredients
        )

    reading = if unlisted or analysed, do: ArchiveLabels.review(food, raw)
    candidate = if reading, do: elem(reading, 0), else: food

    with true <- Screen.unlisted?(candidate) or analysed or not is_nil(reading),
         {:ok, checked} <- Screen.admit(Map.put(candidate, "analysed", analysed)) do
      case reading do
        nil ->
          assign_role(checked, raw["quantity"] || "")

        {_, kind, label} ->
          if issue = nutrition_issue(checked, raw),
            do: {:nutrition, issue},
            else: role(checked, kind, label)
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

  # OFF sometimes leaves a token unparsed even when the complete recipe
  # is readable. Compare the entire panel, including any trace statement.
  # This is deliberately separate from Screen's general ingestion policy.
  @recipes [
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
      ArchiveForms.single(f) != nil ->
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
  @pulses ~r/\A(ceci|fagioli borlotti|fagioli cannellini|cannellini|lenticchie)(?: lessat[ie]| bio| biologici)?\z/u
  @lentils ~r/\Alenticchie(?: rosse| gialle| verdi| nere| marroni| secche| decorticate| bio)*\z/u
  @seitan ~r/\Aseitan(?: al naturale| alla piastra| a fette| rustico)?(?: biologico)?\z/u

  defp assign_role(f, quantity) do
    name = String.downcase(f["name"])
    text = String.downcase(f["ingredients"])
    spaced = String.downcase(quantity) |> String.replace(~r/\s+/u, " ") |> String.trim()

    cond do
      name =~ @pulses and f["kcal"] < 200 ->
        drained(f, name, text, spaced)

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
        {role, label} = ArchiveForms.single(f) || ArchiveForms.certified(f)
        role(f, role, label)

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
            {kind, label} = extra || {info.role, info.label}
            role(f, kind, recipe_label(kind, label, name, text))
        end
    end
  end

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
         true <- String.contains?(text, hd(String.split(pulse))),
         true <- text =~ ~r/\b(acqua|reidratat[ie])\b/u or name =~ "lessat" do
      drained_weight(f, quantity, :legume, pulse)
    else
      _ -> {:drained, :missing_net_drained_pair}
    end
  end

  defp drained_weight(f, quantity, kind, label) do
    with [_, net, a | rest] <- Regex.run(@drained, quantity),
         grams = String.to_integer(if(a == "", do: hd(rest), else: a)),
         net = String.to_integer(net),
         true <- grams > 0 and grams < net and net <= 50_000 do
      role(Map.merge(f, %{"pack" => grams, "net_g" => net, "drained_g" => grams}), kind, label)
    else
      _ -> {:drained, :missing_net_drained_pair}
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

  @solid ~w(pasta fresh_pasta rice dry_grain slow_grain buckwheat couscous polenta dry_lentils
    split_lentils dry_split_pulses dry_beans chickpea_flour strips tofu smoked_tofu tempeh seeds nuts
    savory_nuts pistachios cashews oats cereal puffed cakes crackers rusks cookies bread pan_bread cocoa
    sweet_bread dried_fruit dates frozen_vegetable frozen_spinach fresh_vegetable salad carrot
    nut_spread peanut chestnuts frozen_mushrooms potatoes textured_protein yeast frisella
    hummus fresh_fruit tomato puree flatbread)a
  defp unit_supported?(role, %{"unit_inferred" => true} = f) do
    (role in @solid or role == :oil) and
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
        f["drained_g"] != nil and k >= 60 and k <= 180 and p >= 4

      :corn ->
        f["drained_g"] != nil and k >= 60 and k <= 120 and carbs >= 10

      :olives ->
        f["drained_g"] != nil and k >= 85 and k <= 250 and fat >= 8

      :strips ->
        f["gluten"] == true and String.downcase(f["name"]) =~ @seitan and
          p >= 15 and k >= 100 and k <= 270

      r when r in [:tofu, :smoked_tofu, :tempeh] ->
        k >= 70 and k <= 270 and p >= 8

      :hummus ->
        k >= 100 and k <= 400 and fat >= 5

      :sandwich ->
        f["pack"] == 150 and k >= 200 and k <= 300 and p >= 5 and carbs >= 20

      :mayo ->
        k >= 250 and k <= 770 and fat >= 25

      :textured_protein ->
        k >= 300 and k <= 420 and p >= 45 and f["ingredients"] =~ ~r/\bso[iy]a\b/iu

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
          f["name"] =~ ~r/^pat[èé] (?:di )?(?:olive|carciofi)\b/iu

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
        k >= 45 and k <= 150 and f["name"] =~ ~r/^dessert fermentato/iu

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
        k >= 25 and k <= 130 and f["ingredients"] =~ ~r/\bacqua\b/iu and
          (f["salt"] || 0) <= 1.2

      :patty ->
        k >= 130 and k <= 310 and p >= 7 and is_number(f["pack"]) and f["pack"] >= 150 and
          f["pack"] <= 300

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
        k <= 90 and f["name"] =~ ~r/\b(cott[ei]|al? vapore|lessat[ei])\b/iu and
          not Regex.match?(~r/\b(acqua|salamoia|olio|aceto)\b/iu, f["ingredients"])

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
