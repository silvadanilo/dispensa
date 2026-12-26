defmodule Dispensa.Culinary.Pantry do
  @moduledoc """
  Additional uses for staples with an explicit state and preparation.
  Only called after the archive, ingredient and nutrient checks.
  """

  alias Dispensa.Discovery.ArchiveRecovery

  def classify(%{"archive" => true, "unit" => "g", "kcal" => e} = f, n, t, tags) do
    panel = t |> ArchiveRecovery.without_traces() |> String.trim()

    cond do
      "en:powdered-saffron" in tags and n =~ ~r/^zafferano\b/u and
        (panel == "" or panel =~ ~r/^zafferano(?: in polvere| macinato)?\.?$/u) and e > 200 ->
        [saffron: "zafferano in polvere"]

      n =~
        ~r/^(?:salvia foglie|maggiorana|erbe aromatiche|erbe biologiche|spezie biologiche|peper[oi]ncino|zenzero)\b/u and
        ("en:spices" in tags or "en:herbes-de-provence" in tags) and
        panel =~
          ~r/^(?:foglie di (?:salvia|maggiorana) essiccate|rosmarino|maggiorana|cipolla, paprica|peperoncino secco|zenzero)/u and
          not Regex.match?(~r/olio|aceto|acqua|zucchero|sciroppo/u, panel) ->
        [spice: "spezie ed erbe aromatiche"]

      panel =~ ~r/^sale\b.*paprika.*pepe/u and n =~ ~r/barbecue/u and e < 300 ->
        [spice: "spezie affumicate"]

      n =~ ~r/^pasta madre essiccata con lievito$/u and f["evidence"] == "spesaveg" and
        panel == "" and e > 270 ->
        [baking_starter: "pasta madre con lievito secco"]

      "en:lasagna-sheets" in tags and n =~ ~r/лазан/u and panel =~ ~r/^грис от твърда пшеница\b/u and
          e > 290 ->
        [lasagne: "lasagne secche"]

      e > 270 and f["fat"] < 6 and f["carbs"] > 45 and
        n =~ ~r/^(?:soba(?: bio)?|mie nudeln natur|glasnudeln)$/u and
        (("en:noodles" in tags and panel =~ ~r/^(?:farina di grano|amido di pisello)/u) or
           (n =~ ~r/^soba\b/u and panel == "" and "en:cereals-and-their-products" in tags)) and
          not Regex.match?(~r/condiment|aromi|olio|seasoning/u, panel) ->
        [dry_noodles: "noodles secchi"]

      e > 90 and e < 190 and f["fat"] < 4 and n =~ ~r/\b(?:nudeln|ramen noodles)\b/u and
        panel =~ ~r/^(?:wasser, weizenmehl|acqua, farina di frumento)/u and
          not Regex.match?(~r/condiment|aromi|olio|seasoning/u, panel) ->
        [udon: "noodles freschi"]

      e < 260 and "en:vegetable-gyoza" in tags and panel =~ ~r/verdure/ and panel =~ ~r/farina/ ->
        [steamed_dumplings: "gyoza di verdure"]

      n =~ ~r/\b(?:puntine|tubetti)\b/u and e > 280 and panel =~ ~r/semol[ao]|farina di/u ->
        [small_pasta: "pastina"]

      e > 280 and n =~ ~r/^(?:lumache|vesuvio|pipe rigate)$/u and
          panel =~ ~r/durum wheat semolina|grani duri|semola di grano duro/u ->
        [pasta: "pasta secca"]

      "en:gnocchi" in tags and panel =~ ~r/purea di broccolo.*fiocchi di patate/u and e < 220 ->
        [gnocchi: "gnocchi di verdure"]

      panel =~
        ~r/^riso (?:ribe parboiled|nero integrale parboiled).*(?:grano saraceno|riso parboiled)/u and
        e > 300 and f["fat"] < 4 and not Regex.match?(~r/cott[oi]|condiment|sale|olio/u, panel) ->
        [dry_grain: "misto di cereali"]

      e > 300 and "en:corn-semolinas-for-polenta" in tags and panel =~ ~r/^farina di mais/u ->
        [cornmeal: "farina per polenta"]

      e > 290 and "en:chickpea-flours" in tags and panel =~ ~r/^pois chiches\.?$/u ->
        [chickpea_flour: "farina di ceci"]

      e > 290 and n =~ ~r/^farinata\b/u and panel =~ ~r/^95% farina di ceci/u ->
        [frittata_mix: "preparato a base di ceci"]

      e > 280 and f["carbs"] > 50 and
          (panel =~
             ~r/^(?:(?:weich)?weizenmehl|roggenmehl|pšenično bijelo brašno|farine de blé(?: tendre)?|sfarinato di farro)(?: glatt)?(?: type \d+)?(?: 100%)?\.?$/u or
             (panel == "farina" and n =~ ~r/\bfarina integrale\b.*grano tenero/u)) ->
        [flour: "farina di cereali"]

      "en:dried-mushrooms" in tags and e >= 160 and panel =~ ~r/^lentinus edodes/u ->
        [dried_mushrooms: "shiitake secchi"]

      n =~ ~r/^fave\b/u and panel =~ ~r/^fave 100%$/u and e < 130 ->
        [cook_veg: "fave da cuocere"]

      n =~ ~r/\bedamame\b/u and e < 180 and f["protein"] >= 7 and
          (panel =~ ~r/^soia edamame, sale[., ]*$/u or
             (n =~ ~r/^edamame \(?\d+ gr\)?$/u and panel == "")) ->
        [cooked_edamame: "edamame da cuocere e sgusciare"]

      "en:prepared-vegan-salads" in tags and n =~ ~r/^insalata di patate\b/u and e < 220 ->
        [dressed_salad: "insalata di patate"]

      "en:plant-based-spreads" in tags and panel =~ ~r/^acqua, proteine di pisello.*olio/u and
          f["protein"] > 10 ->
        [savory_spread: "crema salata di piselli"]

      "en:cheese-substitutes" in tags and n =~ ~r/gratt|gran spicchio/u and
          panel =~ ~r/^acqua, amidi modificati.*olio di cocco/u ->
        [grated: "grattugiato vegetale"]

      "en:sliced-cheese-substitutes" in tags and n =~ ~r/\bfette\b/u and e < 400 ->
        [melting_slice: "fette vegetali"]

      "en:dips" in tags and panel =~ ~r/^anacardi.*acqua.*fermenti/u ->
        [soft_cheese: "crema di anacardi fermentati"]

      "en:prepared-meat-cuts-substitutes" in tags and n =~ ~r/\bfette\b/u and
          panel =~ ~r/wheat gluten/u ->
        [sandwich_slice: "affettato vegetale"]

      n =~ ~r/^cremoso di soia$/u and panel == "" and f["evidence"] == "label" and e < 145 ->
        [plant_dessert: "dessert di soia"]

      "en:cheese-spreads-substitutes" in tags and n =~ ~r/\bspread\b/u and e > 120 ->
        [soft_cheese: "crema vegetale spalmabile"]

      "en:cheese-substitutes" in tags and n =~ ~r/^spreadable\b/u and e > 120 ->
        [soft_cheese: "crema vegetale spalmabile"]

      "en:ricotta" in tags and panel =~ ~r/mandorla.*crema di mandorla/u ->
        [soft_cheese: "crema di mandorla"]

      "en:oilseed-purees" in tags and panel =~ ~r/^sesamo (?:integrale )?biologico\.?$/u and
          f["fat"] > 40 ->
        [tahini: "tahina"]

      e < 180 and panel =~ ~r/^(?:bevanda di mandorl|estratto di soia)/u and
        panel =~ ~r/pectin/u and panel =~ ~r/fermenti vivi|lactobacillus bulgaricus/u ->
        [yogurt: "yogurt vegetale"]

      "en:non-dairy-yogurts" in tags and e < 180 and panel =~ ~r/vegane joghurtkulturen/u ->
        [yogurt: "yogurt vegetale"]

      n =~ ~r/^soy protein isolate$/u and f["protein"] > 70 and
          panel =~
            ~r/^proteine isolate di soia, aromi, edulcorante \(sucralosio\), colorante \(curcumina\)\.?$/u ->
        [protein_powder: "proteine di soia"]

      panel =~ ~r/^orzo solub[i]?le$/u and e > 300 ->
        [soluble: "orzo solubile"]

      n =~ ~r/^orzo|orzoro/u and panel =~ ~r/^solubile \(100%\) orzo/u and e > 300 ->
        [soluble: "orzo solubile"]

      true ->
        []
    end
  end

  def classify(_, _, _, _), do: []
end
