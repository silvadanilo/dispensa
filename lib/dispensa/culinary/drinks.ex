defmodule Dispensa.Culinary.Drinks do
  @moduledoc """
  Culinary forms for liquids whose commercial name or language did not identify
  their use. Quantities remain expressed in the unit of the source label.
  """

  @water ~r/^\s*(?:acqua|water|wasser|eau|agua|apa|apă|vatten|voda|filtered water|purified water|sparkling spring water|carbonated water|kolsyrat vatten|agua carbonatada|eau gazeuse|pitná voda|šaltinio vanduo|вода)\b/iu
  @carbonation ~r/anidride carbonica|carbon dioxide|carbonated|dioxyde de carbone|gaz carbonique|kohlensäure|dioxid de carbon|kolsyrat|eau gazeuse|agua carbonatada|sparkling/u
  @juice ~r/\b(?:succo|succhi|juice|jus|zumo|suc|fruchtsaft|[a-z]+saft|[a-z]+juice|purea|purée|puré|polpa)\b/u
  @fruit ~r/mel[ae]\b|aranc|limon|pompelm|guava|mango|ananas|passion|pesca|banana|pera|cilieg|fragol|ribes|mirtill|frutt|fruit|apple|orange|citron|fraise|apfel|orangensaft|apfelsaft|fruchtsaft|litschi|johannis|appelsin|portocal|apelsin|melocotón/u
  @sweet ~r/zucchero|sugar|sucre|azúcar|zahar|zahăr|socker|zucker|fructose|fruttosio|sucros|edulcorant|sweetener|sucralos|stevi|indulcitor|acesulfam/u
  @tea ~r/\b(?:infuso|infusion)\b.*(?:t[eèé]|th[eèé]|mate|maté|tea)|\b(?:green tea|black tea|estratto di tè)\b/u
  @unsafe_name ~r/\b(?:birra|beer|lager|pils|stout|ale|vino|wine|spirits?|vodka|gin|whisk\w*|liquore|sake|sakè|cider|sidro|cocktail|aperitiv\w*|aperitif|brucia grassi|integrator\w*|supplement\w*|energy|energizz\w*|taurina|gel|amino\w*|detox|depurativ\w*)\b|\b(?:alcohol|alcool|alcolico|alcolica)\b/u
  @not_ready ~r/sciropp|syrup|sirop|diluire|aromatizzante|gocce|concentrato\s+per|polvere|preparat|in\s+cialde|in\s+filtri|solubil|da\s+congelare|frozen|shot\b|sorbet|gelat|ice.pop/u
  @not_beverage ~r/aceto|vinaigre|vinegar|essig|shrub|distillats|ethanol|etanolo|alcool|alcol etilico|hops|luppolo|malto d.orzo|barley malt|malto di orzo|malz|brodo|succo di pomodoro|salsa di soia|peperonc|taurina|taurine|guaran[àa]|caffeina|caffeine|elettrolit|electrolyte|maltodextrin|maltodestrin|aminoacid|amminoacid/u
  @excluded_tags ~w(en:alcoholic-beverages en:beers en:energy-drinks en:dietary-supplements en:baby-foods en:frozen-foods)
  @milk_tags ~w(en:plant-based-milk-alternatives en:milk-substitutes en:plant-milks en:cereal-based-drinks en:rice-based-drinks en:oat-based-drinks en:soy-based-drinks en:coconut-based-drinks en:nut-based-drinks en:mixed-plant-milks)
  @ready_tags ~w(en:beverages en:non-alcoholic-beverages en:fruit-based-beverages en:soft-drinks en:carbonated-drinks en:sodas en:iced-teas)

  def classify(%{"unit" => "ml", "kcal" => kcal, "fat" => fat} = food, name, text, tags)
      when is_number(kcal) and is_number(fat) do
    text = String.trim(text)

    cond do
      food["archive"] != true or food["unit_inferred"] == true or name =~ @unsafe_name or
          tagged?(tags, @excluded_tags) ->
        []

      mineral_drink?(food, name, text) ->
        [beverage: "bevanda con sali minerali"]

      kcal >= 800 and fat >= 88 and pure_corn_oil?(text) ->
        [oil: "olio di mais"]

      kcal >= 800 and fat >= 88 and olive_oil?(text) and
          not (name =~ ~r/spray|aromatizz|piccante/u) ->
        [oil: "olio di oliva"]

      kcal < 250 and fat >= 10 and fat < 25 and "en:plant-based-creams-for-cooking" in tags and
        text =~ ~r/^(?:\d+[,.]?\d*\s*%\s*)?latte di cocco\b/u and not Regex.match?(@sweet, text) ->
        [cooking_cream: "latte di cocco da cucina"]

      kcal < 240 and fat >= 10 and fat <= 25 and
        name =~ ~r/\b(?:soy cream|crème de soja|sojacreme)\b/u and
        text =~ ~r/soia|soybean|soja/u and text =~ ~r/olio|oil|huile/u ->
        [cooking_cream: "crema vegetale da cucina"]

      kcal < 650 and fat >= 15 and fat <= 65 and name =~ ~r/salad cream|salad dressing/u and
        text =~ ~r/rapsolja|rapeseed oil|canola oil|olio di colza/u and
        text =~ ~r/vinegar|ättik|aceto/u and text =~ ~r/mustard|senap|senape/u ->
        [mayo: "salsa cremosa vegetale"]

      kcal <= 180 and fat <= 2 and
        name =~ ~r/seasoning for sushi rice|condimento per riso (?:da|per) sushi/u and
        text =~ @water and text =~ ~r/aceto di riso|rice vinegar/u and text =~ @sweet ->
        [vinegar: "condimento agrodolce"]

      kcal < 100 and fat < 4 and name =~ ~r/\btabasco\b/u and
        text =~ ~r/peperoncin\w*|chili peppers/u and text =~ ~r/aceto|vinegar/u ->
        [spice: "peperoncino piccante"]

      kcal < 160 and fat < 6 and name =~ ~r/salsa messicana|\btaco salsa\b/u and
        text =~ ~r/pomodor|tomato|tomaten/u and text =~ ~r/aceto|vinegar|essig/u ->
        [dip: "salsa da accompagnamento"]

      kcal >= 230 and fat < 2 and
        name =~ ~r/\bsciroppo\b.*(?:limone|arancia|mango|passion fruit|anice|sambuco|menta)/u and
        text =~ ~r/^\s*(?:zucchero|sucre|sugar|suiker)\b/u and text =~ ~r/acqua|water|eau/u and
          not (text =~ @not_beverage) ->
        [soluble: "concentrato per bibita"]

      name =~ @not_ready or text =~ @not_beverage or kcal > 120 or fat > 6 ->
        []

      plant_drink?(name, text, tags) ->
        plant_role(text <> " " <> name, tags)

      fat < 4 and serving?(food, tags) and juice_first?(text) and text =~ @fruit and
          not lemon_juice?(text) ->
        [fruit_juice: "succo di frutta"]

      fat < 2 and serving?(food, tags) and ready_tea?(text) ->
        [beverage: "tè freddo"]

      fat < 2 and serving?(food, tags) and text =~ @water and
        name =~ ~r/\b(?:acqua|aqua)[ -]?(?:vitamin\w*)\b/u and text =~ @sweet and
          text =~ ~r/\bvitamin[ae]\b/u ->
        [beverage: "acqua aromatizzata"]

      fat < 2 and serving?(food, tags) and text =~ @water and
        MapSet.member?(tags, "it:Bevanda di aloe") and text =~ ~r/aloe vera/u and text =~ @sweet ->
        [beverage: "bibita di aloe"]

      fat < 2 and serving?(food, tags) and text =~ @water and
        (text =~ @carbonation or (text =~ @juice and text =~ @fruit and text =~ @sweet)) and
        (text =~ @sweet or text =~ @juice) and
          not (text =~ ~r/sale|salt|sel marin|spezi|starch|amido|stärke|tomato|pomodor/u) ->
        if text =~ @fruit and text =~ @juice,
          do: [beverage: "bibita alla frutta"],
          else: [beverage: "bibita"]

      true ->
        []
    end
  end

  def classify(%{"unit" => "g", "kcal" => kcal, "fat" => fat} = food, _name, text, tags)
      when is_number(kcal) and kcal >= 800 and is_number(fat) and fat >= 88 do
    if food["archive"] == true and food["unit_inferred"] != true and
         not tagged?(tags, @excluded_tags) and
         pure_corn_oil?(String.trim(text)),
       do: [oil: "olio di mais"],
       else: []
  end

  # Some archives retain the table per 100 g, including the fallback when
  # no volume was recorded. Do not convert a bottle into a weight or vice versa.
  def classify(%{"archive" => true, "unit" => "g", "kcal" => e, "fat" => fat} = f, n, t, tags)
      when is_number(e) and e <= 100 and is_number(fat) and fat < 5 do
    cond do
      n =~ @unsafe_name or n =~ @not_ready or tagged?(tags, @excluded_tags) or
        n =~ ~r/mousse|crema|polpa|yogurt|budino|gelatina|dessert|cucina|bustine/u or
        t =~ ~r/fermenti|cultures|gelificante|carragenina|brodo|spezi|pomodoro/u or
          (is_number(f["pack"]) and (f["pack"] < 150 or f["unit_inferred"] == true)) ->
        []

      mineral_drink?(f, n, t) ->
        [beverage: "bevanda con sali minerali"]

      t =~ @not_beverage ->
        []

      (tagged?(tags, @milk_tags) and (t == "" or t =~ @water)) or
          (t =~ @water and n =~ ~r/\b(?:soja|soia|avena|mandorla|almond|boisson de riz)\b/u and
             t =~
               ~r/^(?:acqua|eau|water), (?:semi (?:di )?)?[* ]*(?:soia|avena|mandorl[ae]|almonds|riz)\b/u) ->
        plant_role(n <> " " <> t, tags)

      fat < 2 and n =~ ~r/\b(?:th?[eèé]|tea)\b/u and
          t =~
            ~r/(?:infus\w* (?:di |de )?(?:th?[eèé]|tea)|tea infusion|estratto di th?[eèé]|black tea|extrait de th[eé])/u ->
        [beverage: "tè freddo"]

      fat < 2 and tagged?(tags, ~w(en:pear-nectars en:fruit-juices en:fruit-nectars)) and
        (t =~ ~r/^(?:\d+% pera|succo|succhi|estratto di carota)/u or
           (t == "" and n =~ @fruit)) and not lemon_juice?(t) ->
        [fruit_juice: "succo di frutta"]

      fat < 2 and t =~ @water and t =~ @juice and t =~ @fruit and n =~ @fruit and
          not Regex.match?(~r/sale|salt|olio|amido|sciroppo di menta/u, t) ->
        [beverage: "bibita alla frutta"]

      true ->
        []
    end
  end

  def classify(_, _, _, _), do: []

  # A ready soft drink may include maltodextrins among the sugars. Keep
  # sports supplements, caffeinated drinks and concentrates out of this role.
  defp mineral_drink?(f, name, text) do
    name =~ ~r/\bbevanda (?:isotonica|reintegratore di sali minerali)\b/u and
      not (name =~ @not_ready) and
      f["kcal"] <= 100 and f["fat"] < 2 and text =~ @water and text =~ ~r/\bsali minerali\b/u and
      not Regex.match?(@not_beverage, String.replace(text, ~r/\bmaltodestrine\b/u, "")) and
      not Regex.match?(
        ~r/for sport|per sportiv|per atleti|caffeina|integratore alimentare|polvere|diluire|concentrato|energy/iu,
        name <> " " <> (f["sales_name"] || "")
      )
  end

  defp tagged?(tags, names), do: Enum.any?(names, &MapSet.member?(tags, &1))

  defp serving?(food, tags) do
    (is_number(food["pack"]) and food["pack"] >= 150 and food["pack"] <= 3000) or
      (is_nil(food["pack"]) and tagged?(tags, @ready_tags))
  end

  defp pure_corn_oil?(text),
    do:
      text =~
        ~r/^(?:100\s*%\s*)?olio di (?:semi di )?mais(?:[,;.]\s*vitamin[ae]\s*e(?:\s*[,;]\s*b6)?)?[.\s]*$/u

  defp olive_oil?(text),
    do:
      text =~
        ~r/^(?:olio nliva di categoria superiore|ulei de măsline de categorie superioar[ăa]).*(?:procediment\w* meccanic|procedee mecanice)/u

  defp juice_first?(text),
    do: text =~ ~r/^(?:\d+\s*%\s*)?(?:succo|succhi|pure[ea]\w* e succhi|[a-z]+juice)\b/u

  defp lemon_juice?(text),
    do: text =~ ~r/^(?:succo|juice|jus) (?:di |de |of )?(?:limone|lime|lemon|citron)\b/u

  defp ready_tea?(text),
    do:
      (text =~ @water or text =~ ~r/^infus\w*\b/u) and text =~ @tea and
        (text =~ @sweet or text =~ @juice)

  defp plant_drink?(name, text, tags) do
    text =~ @water and
      (tagged?(tags, @milk_tags) or
         name =~ ~r/\b(?:bebida de arroz|ovesné mléko|coconut milk for drinking)\b/u) and
      not tagged?(tags, ~w(en:plant-based-creams-for-cooking en:dietary-supplements)) and
      not (name =~ ~r/cream|crema|cooking|cucina|cuisine|panna/u or text =~ ~r/fermenti|cultures/u)
  end

  defp plant_role(text, tags) do
    cond do
      text =~ ~r/cocco|coconut|coco|kokos/u ->
        [drink: "cocco"]

      text =~ ~r/soia|soya|soy|soja/u ->
        [drink: "soia"]

      text =~ ~r/mandorl|amand|almond/u and text =~ ~r/riso|rice|riz|arroz/u ->
        [drink: "riso e mandorla"]

      text =~ ~r/mandorl|amand|almond/u ->
        [drink: "mandorla"]

      text =~ ~r/riso|rice|riz|arroz/u ->
        [drink: "riso"]

      text =~ ~r/avena|oat|oves/u ->
        [drink: "avena"]

      text =~ ~r/\borzo\b/u ->
        [drink: "orzo"]

      tagged?(tags, ~w(en:rice-based-drinks)) ->
        [drink: "riso"]

      tagged?(tags, ~w(en:oat-based-drinks)) ->
        [drink: "avena"]

      true ->
        []
    end
  end
end
