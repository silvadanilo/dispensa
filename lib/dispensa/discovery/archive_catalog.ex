defmodule Dispensa.Discovery.ArchiveCatalog do
  @moduledoc """
  Offline selection for a release. Join the compact, sanitised OFF cards with
  the original evidence by exact barcode. Only the compact card is exported.
  No connection to a kitchen, the network or an AI model.
  """
  alias Dispensa.{Bands, Barcode, Breakfasts, Plates, Stores}
  alias Dispensa.Discovery.{Archive, Screen}

  @fields ~w(name brand ingredients allergens traces gluten unit pack kcal protein fat carbs salt saturated sugars fiber)

  def build(items, links, reviews, catalog) do
    stores =
      for {shop, %{"store" => codes}} <- links, code <- codes, reduce: %{} do
        acc -> Map.update(acc, code, [shop], &[shop | &1])
      end

    {rows, _, counts} =
      items
      |> Enum.sort_by(& &1["code"])
      |> Enum.reduce({[], Screen.known(catalog), %{}}, fn item, {rows, seen, counts} ->
        code = item["code"]
        raw = Map.fetch!(reviews, code)
        shops = Enum.uniq(List.wrap(item["shops"]) ++ Enum.sort(Map.get(stores, code, [])))
        shops = if length(shops) > 1, do: shops -- ["Altro"], else: shops

        result =
          if MapSet.member?(seen, code) or Map.has_key?(catalog, "off-" <> code),
            do: :existing,
            else: select(Map.put(item, "shops", shops), raw)

        case result do
          {:ok, food} ->
            if Screen.known?(seen, food) do
              {rows, seen, count(counts, :duplicate)}
            else
              seen = Enum.reduce(Screen.tokens(food), seen, &MapSet.put(&2, &1))
              {[food | rows], seen, count(counts, :accepted)}
            end

          why ->
            {rows, seen, count(counts, why)}
        end
      end)

    {Enum.reverse(rows), counts}
  end

  defp count(counts, key), do: Map.update(counts, key, 1, &(&1 + 1))

  def select(item, raw) when is_map(item) and is_map(raw) do
    code = item["code"]

    cond do
      item["reason"] != nil or item["manual_only"] == true or item["vegan"] == false or
        item["requires_cooking"] == true or item["verdict"] in ["review", "blocked"] ->
        :review

      not is_binary(code) or raw["code"] != code or Barcode.normalize(code) != code ->
        :identity

      not is_binary(item["name"]) or not is_binary(item["brand"]) or
        String.trim(item["brand"]) == "" or not is_list(item["shops"]) or item["shops"] == [] or
          not Enum.all?(item["shops"], &(&1 in Stores.retailers() or &1 == "Altro")) ->
        :identity

      not nutrition?(item) or
          List.wrap(raw["data_quality_errors_tags"]) != [] ->
        :nutrition

      Screen.conflicting?(raw) or Barcode.blocked?(item["allergens"]) or
          "en:vegan" not in List.wrap(raw["ingredients_analysis_tags"]) ->
        :ingredients

      not matches?(item, raw) ->
        :source

      true ->
        screen(item, raw)
    end
  end

  def select(_, _), do: :source

  # The archive rounds values to two decimals and removes OFF's allergen
  # markup. Never attach evidence from a different revision of a recipe.
  defp matches?(item, raw) do
    label = Barcode.draft(raw, item["code"])

    clean(label["name"]) == item["name"] and clean(label["brand"]) == item["brand"] and
      clean(label["ingredients"]) == (item["ingredients"] || "") and
      (is_nil(raw["quantity"]) or is_binary(raw["quantity"])) and
      label["unit"] == item["unit"] and
      (is_nil(item["pack"]) or label["pack"] == item["pack"]) and
      Enum.all?(~w(kcal protein carbs fat fiber salt sugars saturated), fn key ->
        is_nil(item[key]) or (is_number(label[key]) and abs(label[key] - item[key]) <= 0.0051)
      end)
  end

  defp clean(text) do
    text |> String.replace(~r/<[^>]+>/u, " ") |> String.split() |> Enum.join(" ")
  end

  defp nutrition?(f) do
    Screen.valid_macros?(f) and f["unit"] in ["g", "ml"] and
      (is_nil(f["pack"]) or (is_number(f["pack"]) and f["pack"] >= 1 and f["pack"] <= 50_000)) and
      Enum.all?(~w(fiber sugars saturated salt), fn key ->
        is_nil(f[key]) or (is_number(f[key]) and f[key] >= 0 and f[key] <= 100)
      end) and
      (f["sugars"] || 0) <= f["carbs"] + 0.01 and
      (f["saturated"] || 0) <= f["fat"] + 0.01 and
      f["protein"] + f["carbs"] + f["fat"] + (f["fiber"] || 0) + (f["salt"] || 0) <= 102 and
      consistent_energy?(f)
  end

  # Include declared fibre (2 kcal/g). If missing, allow for its contribution
  # without recording a made-up value on the card.
  defp consistent_energy?(f) do
    energy = 4 * (f["protein"] + f["carbs"]) + 9 * f["fat"] + 2 * (f["fiber"] || 0)
    tolerance = max(10, f["kcal"] * 0.1)

    abs(f["kcal"] - energy) <= tolerance or
      (is_nil(f["fiber"]) and f["kcal"] > energy and f["kcal"] - energy <= 40)
  end

  defp screen(item, raw) do
    draft = Archive.draft(item, "", [])
    ingredients = item["ingredients"] || ""

    single =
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
        "also_at" => Map.new(tl(item["shops"]), &{&1, draft["source"]}),
        "ingredients" => ingredients,
        "pack" => item["pack"],
        "evidence" => if(single, do: "single", else: "ingredients"),
        "vegan_label" => single,
        "archive" => true,
        "estimated" => false,
        "added_at" => DateTime.to_unix(~U[2026-12-23 00:00:00Z])
      })

    analysed =
      Screen.analysed?(raw, ingredients) and
        not Regex.match?(
          ~r/^(?:pu[oò] contenere|potrebbe contenere|tracce di|may contain|gluten$|glutine$)/iu,
          ingredients
        ) and
        not Regex.match?(
          ~r/\b(aroma|vitamin[ae]|lanolina|enzimi|caglio|coadiuvante|e[\s-]?\d{3,4}[a-z])\b/iu,
          ingredients
        )

    with true <- Screen.single?(food) or analysed,
         {:ok, checked} <- Screen.admit(Map.put(food, "analysed", analysed)) do
      assign_role(checked, raw["quantity"] || "")
    else
      _ -> :ingredients
    end
  end

  # Never give cooked portions to dry pulses. For tins the package we
  # consume is the drained weight, never a guess based on a typical tin.
  @drained ~r/\A(?:peso netto )?(\d+)\s*gr?(?: netto)?[, (]+(?:peso )?(?:sgocciolato (\d+)\s*gr?|(\d+)\s*gr? sgocciolato)\)?\z/iu
  @pulses ~r/\A(ceci|fagioli borlotti|fagioli cannellini|cannellini|lenticchie)(?: lessat[ie]| bio| biologici)?\z/u
  @lentils ~r/\Alenticchie(?: rosse| gialle| verdi| nere| marroni| secche| decorticate| bio)*\z/u
  @seitan ~r/\Aseitan (?:al naturale|alla piastra|a fette)(?: biologico)?\z/u

  defp assign_role(f, quantity) do
    name = String.downcase(f["name"])
    text = String.downcase(f["ingredients"])
    spaced = String.downcase(quantity) |> String.replace(~r/\s+/u, " ") |> String.trim()

    cond do
      name =~ @pulses and f["kcal"] < 200 ->
        drained(f, name, text, spaced)

      spaced =~ ~r/sgocciolat|drained/ or
        name =~ ~r/\b(preparato|da preparare|in salamoia|in guscio|soffritto)\b/u or
          text =~ ~r/\b(in guscio|da reidratare|da ricostituire|previo ammollo)\b/u ->
        :form

      name =~ ~r/^riso soffiato\b/u and text =~ ~r/\briso\b/u ->
        role(f, :puffed, "riso soffiato")

      name =~ ~r/^riso\b.*\bintegrale\b/u and text =~ ~r/\briso\b/u ->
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
        :form

      name == "pesto di pistacchio" and text =~ ~r/^pistacchi[oi]\b/u ->
        role(f, :pesto, name)

      name =~ ~r/^salsa pronta di pomodoro(?: datterino| ciliegino)?$/u and
          text =~ ~r/^pomodor[oi]\b/u ->
        role(f, :ready_sauce, "sugo al pomodoro")

      name in [
        "gnocco sardo",
        "malloreddus sardi",
        "pipe rigate",
        "elicoidali",
        "cellentani",
        "rigatini",
        "ruote",
        "gramigna"
      ] and
          text =~ ~r/^semola (?:integrale )?di grano duro\b/u ->
        role(f, :pasta, name)

      Screen.single?(f) ->
        single(f, name)

      true ->
        info = Bands.info(f)
        label = recipe_label(info.role, info.label, name, text)
        role(f, info.role, label)
    end
  end

  # A generic family name can hide a different nut or legume in the recipe.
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

  defp single(f, name) do
    cond do
      name =~ ~r/^(mandorle|noci|nocciole) / -> role(f, :nuts, hd(String.split(name)))
      String.starts_with?(name, "semi di ") -> role(f, :seeds, name)
      String.starts_with?(name, "farina di ceci") -> role(f, :chickpea_flour, "farina di ceci")
      String.starts_with?(name, "fiocchi di avena") -> role(f, :oats, "fiocchi di avena")
      String.starts_with?(name, "riso basmati") -> role(f, :rice, "basmati")
      name =~ ~r/^(farro|orzo) / -> role(Map.put(f, "gluten", true), :dry_grain, name)
      name =~ ~r/^grano saraceno\b/u -> role(f, :dry_grain, name)
      true -> :form
    end
  end

  defp drained(f, name, text, quantity) do
    with [_, pulse] <- Regex.run(@pulses, name),
         true <- String.contains?(text, hd(String.split(pulse))),
         true <- text =~ ~r/\b(acqua|reidratat[ie])\b/u or name =~ "lessat",
         [_, net, a | rest] <- Regex.run(@drained, quantity),
         grams = String.to_integer(if(a == "", do: hd(rest), else: a)),
         net = String.to_integer(net),
         true <- grams > 0 and grams < net and net <= 50_000 do
      role(Map.merge(f, %{"pack" => grams, "net_g" => net, "drained_g" => grams}), :legume, pulse)
    else
      _ -> :drained
    end
  end

  # Only roles with an existing method and serving. Conservative bounds
  # distinguish the state in which the label was measured.
  defp role(f, role, label) do
    if fits?(role, f) and (Plates.role?(role) or role in Breakfasts.roles()) do
      food = Map.put(f, "roles", [[Atom.to_string(role), label]])
      info = Bands.info(food)
      if info.eligible and info.role == role, do: {:ok, food}, else: :form
    else
      :form
    end
  end

  defp fits?(:drink, %{"unit" => "ml", "kcal" => k}), do: k >= 10 and k <= 90
  defp fits?(_, %{"unit" => "ml"}), do: false

  defp fits?(role, f) do
    k = f["kcal"]
    p = f["protein"]
    fat = f["fat"]
    carbs = f["carbs"]

    case role do
      :pasta ->
        k >= 320 and k <= 400 and carbs >= 30

      r when r in [:rice, :dry_grain, :slow_grain, :buckwheat, :couscous] ->
        k >= 300 and k <= 410 and carbs >= 50

      r when r in [:warm_rice, :warm_grain, :grain] ->
        k >= 90 and k <= 230 and carbs >= 15

      r when r in [:dry_lentils, :split_lentils] ->
        k >= 290 and k <= 410 and p >= 18 and
          f["ingredients"] =~ ~r/\b(lenticchi[ae]|lentejas)\b/iu and
          not Regex.match?(~r/\b(acqua|cott\w*|reidratat\w*)\b/iu, f["ingredients"])

      :chickpea_flour ->
        k >= 290 and k <= 410 and p >= 18 and
          (Screen.single?(f) or f["ingredients"] =~ ~r/\bceci\b/iu)

      :legume ->
        f["drained_g"] != nil and k >= 60 and k <= 180 and p >= 4

      :strips ->
        f["gluten"] == true and String.downcase(f["name"]) =~ @seitan and
          p >= 15 and k >= 100 and k <= 270

      r when r in [:tofu, :smoked_tofu, :tempeh] ->
        k >= 70 and k <= 270 and p >= 8

      :hummus ->
        k >= 100 and k <= 400 and fat >= 5

      :pesto ->
        fat >= 15 and k <= 760

      :oil ->
        fat >= 90

      :seeds ->
        fat >= 25 and not String.contains?(String.downcase(f["name"]), "lino") and
          (Screen.single?(f) or
             f["ingredients"] =~ ~r/(zucca|girasole|tournesol|s[eé]sam|chia|canapa)/iu)

      r when r in [:nuts, :pistachios, :cashews, :nut_spread, :peanut, :tahini] ->
        fat >= 35

      r when r in [:oats, :cereal, :puffed, :cakes, :crackers, :rusks] ->
        k >= 300 and k <= 500 and carbs >= 40

      r when r in [:bread, :sweet_bread] ->
        k >= 180 and k <= 350 and carbs >= 25

      r when r in [:sauce, :ready_sauce] ->
        k <= 180

      r when r in [:dried_fruit, :dates] ->
        k >= 180 and carbs >= 45

      r when r in [:frozen_vegetable, :frozen_spinach, :salad, :carrot] ->
        k <= 90

      _ ->
        false
    end
  end
end
