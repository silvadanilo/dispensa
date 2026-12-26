defmodule Dispensa.Culinary.Forms do
  @moduledoc """
  Recognise additional culinary forms from concordant names, ingredient
  panels and declared quantities. MenuForms checks the common eligibility
  barriers and validates the resulting form.
  """

  alias Dispensa.Discovery.{ArchiveRecovery, Screen}

  @dried_fruit ~r/\b(?:abricots? secs?|dattes? sèches?|figues? sèches?|poires? séchées?|pruneaux|prugne secche|frutta essiccata)\b/u
  @rehydrated ~r/\b(?:réhydrat\w*|reidrat\w*)\b/u
  @oil ~r/^(?:(?:olio di semi di (?:mais|girasole|arachidi|colza|cartamo)|(?:olio (?:extra vergine|extravergine) di oliva)|huile (?:de colza vierge|d.oliv[e] vierge extra|de tournesol vierge|de carthame vierge))(?:[., ]+|$))+/u
  @not_ready ~r/\b(?:surgelat\w*|congelat\w*|frozen|préparat\w*|preparat\w*|da cuocere|da diluire|polvere|essenza|concentrato|integrator\w*|supplement\w*|farmac\w*|medicinal\w*)\b/u

  def classify(
        %{
          "archive" => true,
          "unit" => unit,
          "kcal" => kcal,
          "carbs" => carbs,
          "protein" => protein,
          "fat" => fat
        } = food,
        name,
        text,
        tags
      )
      when unit in ["g", "ml"] and is_number(kcal) and is_number(carbs) and
             is_number(protein) and is_number(fat) do
    panel = text |> ArchiveRecovery.without_traces() |> ArchiveRecovery.tidy() |> String.trim()

    cond do
      unit == "g" and kcal < 65 and
        panel =~ ~r/^(?:100\s*%\s*)?(?:fungh?i? prataioli|fungo prataiolo|champignons?)\.?$/u and
          name =~ ~r/\b(?:prataiolo|prataioli|champignon)\b/u ->
        [cook_veg: "funghi prataioli"]

      unit == "g" and name =~ ~r/^bris[èé]e rotonda/u and "en:shortcrust-pastry" in tags and
        panel =~ ~r/farina/u and panel =~ ~r/acqua/u and panel =~ ~r/oli[oi]|grassi/u ->
        [pastry_dough: "pasta brisée da cuocere"]

      name =~ @not_ready or "en:frozen-foods" in tags or Screen.requires_cooking?(food) ->
        []

      unit == "g" and kcal >= 340 and carbs >= 85 and
        panel =~ ~r/^zucchero (?:semolato|bianco|di cocco|di canna(?: grezzo)?)\.?$/u and
          name =~ ~r/\b(?:zucchero|sugar)\b/u ->
        [sugar: "zucchero"]

      unit == "g" and kcal < 135 and name =~ ~r/soja|soia/u and
        not (name =~ ~r/caff|kaffee/u) and
        Enum.any?(
          tags,
          &(&1 in ~w(en:non-dairy-yogurts en:soy-milk-yogurts en:plain-soy-yogurts))
        ) and
        panel =~ ~r/^wasser, geschälte sojabohnen/u and panel =~ ~r/kulturen|fermente/u ->
        [yogurt: "yogurt di soia"]

      unit == "g" and kcal < 120 and
        name =~ ~r/\barilli di melagrana\b/u and
          panel =~ ~r/^(?:arilli di )?melagrana(?: lavati e pronti.*)?\.?$/u ->
        [fruit: "arilli di melagrana"]

      unit == "g" and kcal < 110 and fat < 2 and protein < 2 and
        panel =~ ~r/^(?:frutta|mela|pera|mele|\(mele|fragole)/u and
        (name =~ ~r/\b(?:frull[àa]|fruttine|spremi e gusta)\b/u or
           "en:fruits-puree-without-sugar-added" in tags) and
        panel =~ ~r/purea|frutta|mela|mele|pera/u and
          not (panel =~ ~r/cereal|farin|biscott|sciropp|acqua|concentrato/u) ->
        [puree: "frutta frullata"]

      unit == "g" and kcal >= 120 and kcal < 260 and
        name =~ ~r/\bcastagn[ae]\b/u and
        panel =~ ~r/^(?:castagne|chestnuts)\b/u and
        ("en:boiled-chestnuts" in tags or panel =~ ~r/\bcotte\b/u) and
          not (panel =~ ~r/farin|zucchero|sciroppo|secche/u) ->
        [chestnuts: "castagne"]

      unit == "g" and kcal >= 160 and kcal < 340 and
        name =~ ~r/marroni|chestnut purée/u and
        panel =~ ~r/^(?:purea di marroni|zucchero, marroni)/u and
        panel =~ ~r/zucchero/u and panel =~ ~r/purea|gelificante/u ->
        [sweet_spread: "crema di marroni"]

      unit == "g" and panel =~ ~r/^pomodoro secco, sale\.?$/u and
          "en:dried-tomatoes" in tags ->
        [sundried_tomato: "pomodori secchi"]

      unit == "g" and kcal < 60 and panel =~ ~r/^pomodoro(?: 99%)?,? sale\.?$/u and
          name =~ ~r/pomodoro|pizza/u ->
        [sauce: "pomodoro"]

      unit == "g" and kcal >= 150 and kcal <= 350 and panel =~ @dried_fruit and
        panel =~ @rehydrated and
        name =~ ~r/\b(?:fruits? moelleux|frutta essiccata|pruneaux)\b/u and
          not (panel =~
                   ~r/\b(?:sucre|sirop|zucchero|sciroppo|jus|huile|farine|chocolat|compote)\b/u) ->
        [dried_fruit: "frutta essiccata reidratata"]

      unit == "g" and kcal > 850 and fat >= 95 and carbs == 0 and protein == 0 and
        complete_oil_panel?(panel) and name =~ ~r/\b(?:olio|huile)\b/u and
          not (name =~ ~r/\b(?:spray|condimento|aromatizz\w*)\b/u) ->
        [oil: "olio"]

      unit == "g" and kcal >= 270 and carbs >= 70 and fat <= 8 and protein <= 5 and
        candy_panel?(panel) and candy_identity?(food, name, panel) and
          not (panel =~ ~r/\b(?:alcool|alcol|etanolo|gomma base|chewing gum|gélatine)\b/u or
                   name =~ ~r/\b(?:sciroppo|confettura|marmellata|glassa|ripieno|preparato)\b/u) ->
        [candy: "caramelle"]

      unit == "g" and kcal >= 300 and kcal <= 550 and fat >= 12 and protein >= 10 and
        name =~ ~r/\b(?:protein cream|crema proteica|crema spalmabile)\b/u and
        panel =~ ~r/^miscela di farine di legumi|^farina di (?:ceci|piselli)/u and
        panel =~ ~r/\bcacao\b/u and panel =~ ~r/\bolio\b/u and
          not (name =~ ~r/\b(?:preparato|ripieno|polvere|da cuocere|istanta\w*)\b/u) ->
        [sweet_spread: "crema dolce al cacao e legumi"]

      kcal > 0 and kcal < 100 and carbs < 15 and fat < 8 and protein < 6 and
        name =~ ~r/\b(?:barista (?:alla|di) mandorla|bevanda (?:alla|di) mandorla)\b/u and
          almond_drink_panel?(food, panel, tags) ->
        [drink: "mandorla"]

      unit == "g" and kcal > 340 and kcal < 550 and
        name =~ ~r/\b(?:mais snack|minigallett\w* di mais|mini gallett\w* di mais)\b/u and
        panel =~ ~r/^(?:mais|maïs)(?:\*|\b)/u and panel =~ ~r/oli(?:o)? (?:vegetali|di)/u and
        panel =~ ~r/\bsale\b/u and
          not (panel =~ ~r/\b(?:lievito per|preparat\w*|gomma base)\b/u) ->
        [crackers: "snack di mais"]

      unit == "g" and kcal >= 200 and fat >= 22 and
        name =~ ~r/\b(?:legumi|fagioli|borlotti|ceci|lenticchie)\b.*(?:sott.olio|in olio)\b/u and
        panel =~ ~r/^(?:ortaggi e funghi|fagioli|ceci|legumi)/u and
        panel =~ ~r/\b(?:fagioli|borlotti|ceci|lenticchie)\b/u and
        panel =~ ~r/\b(?:olive|funghi|ortaggi)\b/u and panel =~ ~r/\bolio\b/u and
          whole_oily_preserve?(food, panel) ->
        [savory_spread: "legumi e ortaggi sott’olio"]

      unit == "g" and kcal < 90 and fat < 4 and
        panel =~ ~r/^(?:pulpe de tomates|purée de tomates|polpa di pomodor\w*)\b/u and
        panel =~ ~r/\b(?:sel|sale|acido citrico|acidité)\b/u and
          not (panel =~ ~r/\b(?:pasta|farina|riz|riso|lait|crème|crema|concentrato doppio)\b/u) ->
        [sauce: "pomodoro"]

      true ->
        single(food, name, panel, tags)
    end
  end

  def classify(_, _, _, _), do: []

  # Exact, whole-panel equivalents. Never search a compound food for a
  # single ingredient; retain form words (e.g. "flour" vs "hulled").
  @single %{
    "organic hulled millet" => {:dry_grain, "miglio decorticato", 280..420},
    "miglio decorticato" => {:dry_grain, "miglio decorticato", 280..420},
    "riso ribe integrale" => {:slow_grain, "riso integrale", 280..420},
    "lenticchie verdi secche" => {:dry_lentils, "lenticchie", 230..400},
    "haferkleie" => {:bran, "crusca di avena", 220..420},
    "crusca di avena" => {:bran, "crusca di avena", 220..420},
    "leinsamen geschrotet" => {:seeds, "semi di lino macinati", 360..650},
    "semi di lino macinati" => {:seeds, "semi di lino macinati", 360..650},
    "fruttosio puro cristallino" => {:sugar, "fruttosio", 370..410},
    "ahornsiroop" => {:syrup, "sciroppo d’acero", 200..340},
    "cipolla macinata" => {:spice, "cipolla macinata", 220..410},
    "sojamehl (teilentfettet, texturiert)" => {:textured_protein, "bocconcini di soia", 270..440},
    "farina di soia testurizzata" => {:textured_protein, "bocconcini di soia", 270..440}
  }
  defp single(f, name, panel, tags) do
    key = panel |> String.replace(~r/^100\s*%\s*|\s*100\s*%$|\*|\.$/u, "") |> String.trim()
    kcal = f["kcal"]
    g = f["unit"] == "g"
    entry = @single[key]

    cond do
      name =~
          ~r/\b(?:farina|pasta|farine|flour|flakes|fiocchi|soffiato|instant|pur[eè]a|aroma|estratto|granulare|integratore)\b/u ->
        []

      g and not is_nil(entry) ->
        {role, label, range} = entry
        if kcal >= range.first and kcal <= range.last, do: [{role, label}], else: []

      g and name =~ ~r/\bbocconcini di soia\b/u and key == "farlna di soia testurizzata" and
        f["protein"] > 30 and kcal >= 270 ->
        [textured_protein: "bocconcini di soia"]

      g and key == "leinsamen" and name =~ ~r/\bgeschrotet\b/u and kcal > 360 ->
        [seeds: "semi di lino macinati"]

      g and key == "feigen" and name =~ ~r/getrocknet/u and kcal > 180 ->
        [dried_fruit: "fichi secchi"]

      g and key in ["dattes deglet nour", "dattes naturelles"] and
        name =~ ~r/\bdattes\b/u and kcal > 190 ->
        [dried_fruit: "datteri"]

      g and key == "patate" and "en:potatoes" in tags and kcal >= 50 and kcal <= 110 and
          not (name =~ ~r/cotte|precotte|fritte|vapore|lesse/u) ->
        [potatoes: "patate"]

      g and kcal < 50 and name =~ ~r/\biceberg\b/u and
          key in [
            "lattuga iceberg. ortaggio a foglia tagliato e lavato",
            "iceberg salata",
            "lattuga iceberg"
          ] ->
        [salad: "lattuga iceberg"]

      kcal > 0 and kcal <= 35 and
          (key in ["coconut water", "eau de coco", "acqua di cocco"] or
             (key == "" and f["evidence"] == "spesaveg" and "en:coconut-waters" in tags and
                name == "acqua di cocco")) ->
        [beverage: "acqua di cocco"]

      true ->
        []
    end
  end

  # A list of only oils and a vitamin fortification describes edible,
  # unflavoured oil. A volume on the pack never changes a per-gram table.
  defp complete_oil_panel?(panel) do
    remainder = String.replace(panel, @oil, "")

    remainder == "" or
      remainder =~ ~r/^vitamin[ae]\s+e(?:\s*[,e]\s*b6)?\.?$/u
  end

  defp candy_panel?(panel) do
    panel =~ ~r/^(?:zucchero|sciroppo di glucosio)\b/u and
      not (panel =~ ~r/\b(?:gomma base|lievito|cacao in polvere|farina di ceci)\b/u)
  end

  defp candy_identity?(food, name, panel) do
    declared_piece?(food) or
      "en:candies" in (food["off_categories"] || []) or
      name =~ ~r/\bcaramell[ae]\b/u or
      (name =~ ~r/\bfruit mix\b/u and panel =~ ~r/succo di frutta/u and
         panel =~ ~r/olio di cocco|burro di cacao/u and
         panel =~ ~r/gelificante|gomma arabica|gomma di gellano/u) or
      (panel =~ ~r/\bmentolo\b/u and panel =~ ~r/eucalipto|eucalyptus/u and
         not (name =~ ~r/\b(?:sciroppo|integratore|compresse)\b/u))
  end

  defp declared_piece?(food) do
    size = food["serving_g"]

    with true <- is_number(size) and size > 0 and size <= 20,
         [_, printed] <-
           Regex.run(
             ~r/(\d+(?:[.,]\d+)?)\s*g\s+per caramell[ae]\b/iu,
             food["nutrition_note"] || ""
           ),
         {grams, ""} <- Float.parse(String.replace(printed, ",", ".")) do
      grams == size
    else
      _ -> false
    end
  end

  # A high fat content close to the fraction of oil declared in the recipe
  # distinguishes a table for the whole preserve from a drained serving.
  defp whole_oily_preserve?(%{"weight_basis" => "as_sold"}, _), do: true
  defp whole_oily_preserve?(%{"weight_basis" => "drained"}, _), do: false

  defp whole_oily_preserve?(food, panel) do
    with [_, printed] <-
           Regex.run(
             ~r/^ortaggi e funghi in proporzione variabile (\d+(?:[, .]\d+)?)\s*%/u,
             panel
           ),
         {solids, ""} <- Float.parse(String.replace(printed, ",", ".")) do
      abs(food["fat"] - (100 - solids)) <= 5
    else
      _ -> false
    end
  end

  defp almond_drink_panel?(food, panel, tags) do
    MapSet.member?(tags, "en:milk-substitutes") and
      ((panel =~ ~r/^(?:acqua|water|eau)\b/u and panel =~ ~r/mandorle|almonds|amandes/u) or
         (panel == "" and Screen.unlisted?(food) and food["off_vegan_tag"] == true))
  end

  def prepare(food, :candy) do
    if declared_piece?(food), do: Map.put(food, "whole_pieces", true), else: food
  end

  def prepare(food, :savory_spread) do
    if food["roles"] == [["savory_spread", "legumi e ortaggi sott’olio"]] do
      Map.put(food, "weight_basis", "as_sold")
    else
      food
    end
  end

  def prepare(food, _), do: food
end
