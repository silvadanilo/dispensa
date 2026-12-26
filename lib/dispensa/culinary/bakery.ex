defmodule Dispensa.Culinary.Bakery do
  @moduledoc """
  Additional ready-made bakery products and snacks. A specific product
  category, denomination or description must agree with the ingredients
  and nutrition panel.
  """
  alias Dispensa.Discovery.{ArchiveRecovery, Screen}

  @not_ready ~r/\b(?:surgelat\w*|congelat\w*|frozen|impast\w*|pasta sfoglia|preparat\w*|da cuocere|da lievitare|raw dough|baking mix)\b/u
  @unready_tags ~w(en:raw-doughs en:pie-dough en:pizza-dough en:baking-mixes en:cake-mixes en:dessert-mixes en:frozen-foods en:frozen-desserts en:dietary-supplements en:bodybuilding-supplements en:chewing-gums)
  @dough ~r/\b(?:farina di (?:frumento|grano|farro)|farine de blé|weizenmehl|wheat flour|harina de trigo)\b/u
  @grain ~r/\b(?:riso|riz|rice|mais|maïs|corn|farro|avena|espelta|miglio|segale|grano saraceno|lent[ei]cchi\w*|lentils|pisell\w*|peas|ceci)\b/u
  @oil ~r/\b(?:olio|oli|oils?|huile|öl|aceite)\b/u
  @salt ~r/\b(?:sale|sel|salt|salz)\b/u
  @sweet ~r/\b(?:zucchero|sugar|sucre|azúcar|sciroppo|glucose|glucosio|dates|datteri|dattes)\b/u
  @cocoa ~r/\b(?:cacao|cocoa|cioccolat\w*|chocolate|chocolat)\b/u

  def classify(
        %{
          "archive" => true,
          "unit" => "g",
          "kcal" => kcal,
          "protein" => protein,
          "carbs" => carbs,
          "fat" => fat
        } = food,
        name,
        text,
        tags
      )
      when is_number(kcal) and is_number(protein) and is_number(carbs) and is_number(fat) do
    panel =
      text
      |> ArchiveRecovery.without_traces()
      |> ArchiveRecovery.tidy()
      |> String.downcase()

    cond do
      String.trim(panel) == "" or name =~ @not_ready or
        Enum.any?(@unready_tags, &MapSet.member?(tags, &1)) or
        Screen.requires_cooking?(food) or
          panel =~ ~r/\b(?:liquore|liqueur|shochu|alcool|etanolo|gomma base|chewing gum)\b/u ->
        []

      kcal >= 300 and kcal <= 480 and fat < 20 and
        has?(tags, ~w(en:rusks en:multigrain-rusks en:wholemeal-rusks)) and
        panel =~ @dough and panel =~ ~r/lievit|levure|hefe|yeast/u ->
        [rusks: "fette biscottate"]

      kcal >= 350 and kcal <= 550 and
        has?(tags, ~w(en:breadsticks en:breadsticks-with-sesame)) and panel =~ @dough and
        panel =~ @salt and panel =~ ~r/lievit|levure|hefe|yeast/u ->
        [crackers: "grissini"]

      kcal >= 300 and kcal <= 480 and carbs >= 55 and
        (has?(tags, ~w(en:extruded-crispbreads en:crispbreads en:wholegrain-crispbreads)) or
           name =~ ~r/\bcrispbread\b/u) and
          (panel =~ @grain or panel =~ ~r/\bwheat\s+\d+\s*%/u) ->
        [crackers: "sfoglie croccanti"]

      kcal >= 300 and kcal <= 450 and fat <= 15 and carbs >= 65 and
        (has?(tags, ~w(it:gallette-multicereali en:rice-cakes en:maize-cakes)) or
           panel =~ ~r/\bgallette di (?:riso|mais)/u) and panel =~ @grain ->
        [cakes: "gallette di cereali"]

      kcal >= 350 and kcal <= 450 and fat <= 10 and
        has?(tags, ~w(en:unleavened-breads en:matzos)) and name =~ ~r/\bazzimo\b/u and
        panel =~ ~r/^farina di (?:farro|grano|frumento)\b/u and panel =~ ~r/\bacqua\b/u ->
        [crackers: "pane azzimo croccante"]

      kcal >= 380 and kcal <= 500 and carbs >= 55 and
        has?(tags, ~w(en:snacks en:salty-snacks)) and
        name =~ ~r/\b(?:хрупанки|puff[s]?|paff)\b/u and
        panel =~ ~r/^farina di (?:mais|riso)/u and panel =~ @oil and
          panel =~ ~r/pomodor|carot|zucca|pisell|lenticch/u ->
        [crackers: "snack soffiato"]

      kcal >= 350 and kcal <= 550 and
        has?(tags, ~w(en:pane-carasau)) and name =~ ~r/\bguttiau\b.*croccante/u and
        panel =~ ~r/^pane di semolat\w* di grano duro/u and panel =~ @oil and panel =~ @salt ->
        [crackers: "sfoglie di pane"]

      kcal >= 300 and kcal <= 480 and has?(tags, ["it:Snack di mais e legumi"]) and
        panel =~ ~r/^mais\b/u and panel =~ ~r/legumi/u and panel =~ @oil and panel =~ @salt ->
        [crackers: "snack di cereali e legumi"]

      kcal >= 300 and kcal <= 450 and fat <= 15 and carbs >= 65 and
        has?(tags, ["it:cereali-senza-glutine"]) and name =~ ~r/\bcrispy\b/u and
        panel =~ ~r/^riso[, ]/u and panel =~ @sweet and panel =~ @cocoa ->
        [cereal: "cereali al cacao"]

      kcal >= 350 and kcal <= 550 and
        panel =~ ~r/^copertura di cioccolat\w*/u and
        panel =~ ~r/\bgalletta di (?:mais|riso)\b/u and panel =~ @sweet and panel =~ @cocoa ->
        [choc_cakes: "gallette al cioccolato"]

      kcal >= 350 and kcal <= 550 and
        name =~ ~r/\bcannolo di riso\b/u and has?(tags, ~w(en:snacks en:sweet-snacks)) and
        panel =~ ~r/^cialda\b/u and panel =~ ~r/\bripieno\b/u and
        panel =~ ~r/\bfarina di riso\b/u and panel =~ @cocoa and panel =~ @sweet ->
        [pastry: "cialda dolce ripiena"]

      kcal >= 280 and kcal <= 570 and is_number(food["sugars"]) and food["sugars"] >= 6 and
        has?(
          tags,
          ~w(en:bars en:fruit-bars en:cereal-bars it:barretta-di-cereali-e-frutta-secca de:Obstriegel)
        ) and
        panel =~
          ~r/\b(?:datteri|dattes|uvetta|frutta secca|semi di|arachidi|mandorle|cereale croccante|cereali)\b/u and
          (panel =~ @sweet or panel =~ ~r/\b(?:purea|purée|pate|pâte|concentrato di mela)\b/u) ->
        [bar: "barretta di cereali e frutta"]

      kcal >= 420 and kcal <= 650 and fat >= 20 and
        (has?(tags, ~w(en:chocolates en:dark-chocolates en:chocolate-bars it:cioccolata)) or
           panel =~ ~r/\bbarra di cioccolat\w*\b/u or
           (has?(tags, ~w(en:bars)) and panel =~ ~r/\bcocoa mass\b/u)) and
        panel =~ @cocoa and panel =~ ~r/burro di cacao|cocoa butter|beurre de cacao/u and
          panel =~ @sweet ->
        [chocolate: "cioccolato"]

      kcal >= 300 and kcal <= 560 and name =~ ~r/\bpalmine\b/u and
        has?(tags, ~w(en:confectioneries en:palmiers en:sweet-pastries-and-pies)) and
        panel =~ @dough and panel =~ @sweet and panel =~ @oil ->
        [cookies: "ventagli di sfoglia"]

      kcal >= 300 and kcal <= 600 and
        has?(tags, ~w(en:biscuits-and-cakes en:pastries en:cream-puff)) and
        name =~ ~r/\b(?:petit rolls|cream puffs?|bign[èe])\b/u and
        panel =~ @dough and panel =~ @sweet ->
        [pastry: "dolce da forno"]

      kcal >= 70 and kcal <= 200 and fat < 12 and carbs < 35 and
        has?(tags, ~w(en:non-dairy-desserts en:vegan-chocolate-puddings en:cocoa-rice-desserts)) and
        (name =~ ~r/\b(?:postre|dessert|budino)\b/u or
           (name =~ ~r/\bcrema base vegetale\b/u and is_number(food["pack"]) and
              food["pack"] >= 100 and food["pack"] <= 150)) and
        panel =~ ~r/^(?:acqua|water|agua|eau)\b/u and
        panel =~ ~r/\b(?:riso|arroz|soia|mandorle|cocco)\b/u and
          panel =~ ~r/gelificant|carragen|addensant/u ->
        [plant_dessert: "dessert vegetale"]

      kcal >= 350 and kcal <= 440 and carbs >= 85 and fat < 3 and
        name =~ ~r/\bcarbone dolce\b/u and panel =~ ~r/^zucchero/u and
          panel =~ ~r/carbone vegetale/u ->
        [candy: "caramelle"]

      true ->
        []
    end
  end

  def classify(_, _, _, _), do: []

  defp has?(tags, choices), do: Enum.any?(choices, &MapSet.member?(tags, &1))
end
