defmodule Dispensa.MenuPanel do
  @moduledoc """
  Identify an otherwise unrecognised culinary form from a complete ingredient
  panel and, when available, the retailer's specific product category. A brand
  or a marketing name does not establish a preparation.
  """

  alias Dispensa.Discovery.ArchiveRecovery

  @leaves ~w(indivia valerianella songino valeriana lattuga lattughe lattughino lattughini rucola radicchio radicchi cicoria cicorino scarola iceberg spinacino spinaci misticanza mesclun lettuce rocket arugula chicory endive lambs)
  @salad_extras ~w(carota carote cavolo cappuccio cappucio porro porri zucchero pan cetriolo cetrioli ravanello ravanelli finocchio finocchi pomodoro pomodorini pomodori)
  @pulses ~w(ceci cece fagioli fagiolo lenticchie lenticchia piselli pisello borlotti cannellini corona rossi red kidney fave fava lupini lupino soia edamame legumi cicerchie azuki adzuki chickpeas beans lentils soja pois haricots lentilles)
  @nuts ~w(arachidi arachide mandorle mandorla noci noce nocciole nocciola anacardi anacardo pistacchi pistacchio pecan macadamia pinoli brasile cashew cashews peanuts almonds hazelnuts walnuts pistachios)
  @dried_fruits ~w(uvetta uva sultanina thompson datteri dattero fichi fico albicocche albicocca prugne prugna mirtilli cranberries cranberry goji cocco raisins dates)
  @fruit ~r/\b(?:frutta|mele?|pere?|pesche?|albicocch\w*|prugn\w*|ciliegi\w*|amarin\w*|fragol\w*|fragolin\w*|lampon\w*|mirtill\w*|ribes|more|aranc\w*|anguria|melone|ananas|mang[oa]|kiwi|frutti di bosco|raspberr\w*|strawberr\w*|blueberr\w*|pomme\w*|apricot\w*|fraise\w*)\b/u
  @grain ~r/\b(?:farina (?:integrale )?di (?:grano|frumento|riso|mais|avena|segale|farro)|semola|semoule|wheat flour|fiocchi di|cereal\w*|riso|frumento|avena|mais)\b/u
  @qualifiers ~w(ingredienti ingrediente ingredient ingredienten ingredients bio biologic biologico biologica biologici biologiche agricoltura biologico biologicamente coltivazione da di del della dei delle degli de du d e ed in con al a la il le i gli and et of the mix misto mista miste misti ortaggi verdure insalata insalate proporzione proporzioni variabile variabili variabili rosso rossa rossi rosse verde verdi bianco bianca bianche bianchi giallo gialla tondo tonda riccia riccio gentile baby romana romano da taglio piccole piccolo grandi grande fresca fresche freschi fresco foglie pan di zucchero italiana italiano italiane italia piana sele i g p igp dop netto prodotto per cento g gr kg)
  @legume_qualifiers ~w(cotti cotte cotto cotta reidratati reidratate reidratato reidratata secchi secche secco secca acqua water eau sale salt sel iodato zucchero antiossidante antiossidanti acidificante acidificanti acido citrico ascorbico correttore acidità e cloruro calcio rassodante agente e naturale vapore lessati lessate sgocciolati sgocciolate conservante)
  @nut_qualifiers ~w(frutta guscio secca secco secchi essiccata essiccati disidratata disidratati tostate tostati tostato tostatura pelate pelati pelato sgusciate sgusciati sgusciato denocciolati denocciolate interi intere crudi crude sale salato salati salate marino iodato olio oli vegetale vegetali semi girasole palma cotone di girasole dosi vari)
  @salted ~r/\b(?:sale|salt|sel|salat\w*|salted)\b/u
  @ready_liquid ~r/\b(?:bevanda|bibita|aranciata|limonata|gassosa|succo|spremut\w*|nettare|smoothie|drink|juice|jus|té|tè|thé|analcolic\w*)\b/u
  @excluded ~r/\b(?:chewing|gomma da masticare|bubble gum|integrator\w*|energy drink|lassativ\w*|steroidi|omogeneizzat\w*|prima infanzia|surgelat\w*|congelat\w*|frozen|alcool|alcolico|alcolica|birra|beer|lager|whisky|vodka|vino|liquore|sake|sakè|da diluire|concentrato per|sciroppo per)\b/u
  @excluded_tags ~w(en:alcoholic-beverages en:beers en:energy-drinks en:dietary-supplements en:baby-foods en:chewing-gums en:frozen-foods)

  def classify(%{"archive" => true} = f, name, tags) do
    text =
      (f["ingredients"] || "")
      |> ArchiveRecovery.without_traces()
      |> ArchiveRecovery.tidy()
      |> String.downcase()
      |> String.replace(~r/[_*]+/u, " ")
      |> String.replace(~r/^\s*(?:ingredienti|ingredients|zutaten)\s*[:;]?\s*/u, "")
      |> String.replace(~r/^\s*100\s*%\s*/u, "")
      |> String.trim()

    category = String.downcase(f["retail_category"] || "")

    if text == "" or name =~ @excluded or
         (category =~ ~r/prima infanzia|integrator|cura persona|birra, vino|chewing gum$/u and
            not (category =~ ~r/caramelle e chewing gum/ and
                   text =~ ~r/^(?:zucchero|sciroppo di glucosio)/)) or
         Enum.any?(@excluded_tags, &MapSet.member?(tags, &1)) do
      []
    else
      if f["unit"] == "ml",
        do: liquid(f, name, text, category),
        else: solid(f, name, text, category, tags)
    end
  end

  def classify(_, _, _), do: []

  defp solid(%{"unit" => "g"} = f, n, t, category, tags) do
    words = String.split(t, ~r/[^\p{L}]+/u, trim: true)
    e = f["kcal"]

    ready =
      f["weight_basis"] == "drained" or
        t =~ ~r/\b(?:acqua|water|eau|reidratat\w*|cott\w*|lessat\w*)\b/u or
        n =~ ~r/\b(?:al vapore|lessat\w*|cott\w*|in scatola|in vetro)\b/u or
        "en:canned-foods" in tags

    cond do
      e >= 380 and f["fat"] >= 15 and
        t =~ ~r/^patate[, ]/u and t =~ ~r/ol(?:io|i) (?:vegetal|di semi|di girasole)/u and
          only?(words, @qualifiers ++ ~w(patate olio oli vegetale vegetali di semi girasole
            alto oleico palma mais arachide arachidi colza sale marino iodato)) ->
        [chips: "patatine"]

      e >= 70 and e <= 260 and t =~ ~r/^olive\b/u and
          only?(words, @qualifiers ++ ~w(olive nere denocciolate snocciolate intere acqua
            sale marino correttore correttori corettori acidità acidificante acido lattico
            citrico ascorbico antiossidante antiossidanti gluconato ferroso senza glutine)) ->
        [olives: "olive"]

      e >= 30 and e <= 300 and n =~ ~r/\brag[uù]\s+(?:vegetal\w*|vegan\w*)\b/u and
        t =~ ~r/pomodor|polpa di pomodor/u and
          not (n =~ ~r/lasagn|pasta|gnocchi|tortell|raviol|pizza|surgel/) ->
        if(f["fat"] >= 15,
          do: [rich_sauce: "ragù vegetale"],
          else: [ready_sauce: "ragù vegetale"]
        )

      e >= 260 and e <= 400 and f["protein"] <= 2 and f["fat"] <= 2 and
        n =~ ~r/\b(?:fecola|amido|frumina|maizena|starch)\b/u and
        t =~
          ~r/^(?:fecola di patate|amido di (?:mais|frumento|riso|tapioca)|corn starch|potato starch)\b/u and
          only?(
            words,
            @qualifiers ++
                ~w(fecola patate amido mais frumento grano riso tapioca corn potato starch)
          ) ->
        [starch: "amido"]

      e >= 350 and e <= 410 and f["fat"] <= 1 and f["protein"] <= 1 and
        n =~ ~r/\bzucchero (?:a|al) velo\b/u and t =~ ~r/^zucchero\b/u and
          only?(words, @qualifiers ++ ~w(zucchero amido mais riso vanillina aroma aromi)) ->
        [syrup: "zucchero a velo"]

      e >= 170 and e <= 370 and f["fat"] <= 5 and
        t =~ ~r/^(?:fichi?|datteri?|papaya|albicocch\w*|prugn\w*|uva|raisins|dates|figs)\b/u and
        (t =~ ~r/\b(?:secch\w*|essiccat\w*|disidratat\w*|medjoul|medjool|raisins|dates)\b/u or
           n =~ ~r/\b(?:secch\w*|essiccat\w*|disidratat\w*|medjoul|medjool)\b/u) and
          only?(words, @qualifiers ++ @dried_fruits ++ ~w(papaya medjoul medjool dates figs
            secchi secche zucchero canna conservante conservanti anidride solforosa
            solfiti senza nocciolo denocciolati denocciolate)) ->
        [dried_fruit: "frutta essiccata"]

      e < 65 and any?(words, @leaves) and only?(words, @leaves ++ @salad_extras ++ @qualifiers) ->
        [salad: "insalata"]

      e < 160 and ready and t =~ ~r/^mais(?: dolce)?(?: in grani| a chicchi)?\b/u and
          only?(words, ~w(mais dolce in grani chicchi a) ++ @qualifiers ++ @legume_qualifiers) ->
        [corn: "mais"]

      e < 190 and ready and any?(words, @pulses) and
          only?(words, @pulses ++ @qualifiers ++ @legume_qualifiers) ->
        cond do
          t =~ ~r/\blupin\w*\b/u -> [lupini: "lupini"]
          t =~ ~r/\bedamame\b/u -> [edamame: "edamame"]
          true -> [legume: "legumi cotti"]
        end

      e >= 260 and not ready and f["protein"] >= 12 and any?(words, @pulses) and
          only?(
            words,
            @pulses ++ @qualifiers ++ ~w(secchi secche secco secca spezzate decorticate)
          ) ->
        if(t =~ ~r/\blenticchi\w*\b/u,
          do: [dry_lentils: "lenticchie"],
          else: [dry_beans: "legumi secchi"]
        )

      e > 300 and any?(words, @nuts) and any?(words, @dried_fruits) and
        n =~ ~r/\b(?:mix|mist[oa]|mélange|trail)\b/u and
          only?(words, @nuts ++ @dried_fruits ++ @qualifiers ++ @nut_qualifiers) ->
        [trail_mix: "mix di frutta secca"]

      e > 400 and f["fat"] >= 25 and any?(words, @nuts) and
        n =~ ~r/\b(?:burro|butter|pasta di|crema di|purea di)\b/u and
          only?(words, @nuts ++ @qualifiers ++ @nut_qualifiers) ->
        if(t =~ ~r/arachid|peanut/u,
          do: [peanut: "crema di arachidi"],
          else: [nut_spread: "crema di frutta a guscio"]
        )

      e > 400 and f["fat"] >= 25 and any?(words, @nuts) and
        not (n =~
                 ~r/\b(?:burro|butter|crema|pasta|purea|spread|farina|granella|barrett[ae]|bar)\b/u) and
          only?(words, @nuts ++ @qualifiers ++ @nut_qualifiers) ->
        if(t =~ @salted,
          do: [savory_nuts: "frutta secca salata"],
          else: [nuts: "frutta a guscio"]
        )

      e >= 20 and e <= 300 and f["fat"] <= 4 and
        (category =~ ~r/marmellate e confetture/ or
           (Regex.match?(@fruit, String.split(t, ~r/[,;(]/u, parts: 2) |> hd()) and
              t =~ ~r/\bpectin\w*\b/u)) and
        t =~ @fruit and
          not (n =~ ~r/caramell|biscott|barretta|wafer|yogurt|succo|bevanda|gelato|salsa/ or
                   t =~ ~r/aceto|pomodor|peperon|cipoll|olio|farina|fermenti/) ->
        [jam: "confettura"]

      e < 120 and f["fat"] < 3 and
        t =~
          ~r/^(?:pomodor\w*|polpa di pomodor\w*|passata di pomodor\w*|tomate\w*|pulpe de tomate\w*)\b/u and
        (t =~ ~r/succo di pomodor|jus de tomate|passata|polpa|pelat/u or
           category =~ ~r/polpa e pelati/) and
          not (t =~ ~r/proteine|farina|legum|pasta di|essiccat|secchi|basilico.*pesto/ or
                   n =~ ~r/succo|zupp|vellutata|concentrat|pesto|ketchup/) ->
        [sauce: "sugo di pomodoro"]

      e > 260 and e < 470 and t =~ @grain and
        n =~
          ~r/\b(?:caserecce|casareccia|casarecce|gramigna|rotelle|puntalette|fricelli|lasagnette|penn\w*|fusill\w*|spaghett\w*|rigaton\w*|conchigl\w*|linguine|tagliatelle|orecchiett\w*|paccheri|sedani\w*|bucatini|fettuccin\w*|dital\w*|maccheron\w*|tortiglion\w*|vermicell\w*)\b/u and
          not (t =~ ~r/zucchero|sciroppo|olio|ripieno|preparat/ or
                   n =~ ~r/\blasagne\b|cannelloni|fresca|precott|ripien|ramen/) ->
        [pasta: "pasta"]

      e >= 180 and e < 365 and t =~ @grain and t =~ ~r/\b(?:acqua|water|eau)\b/u and
        t =~ ~r/lievito|yeast|levure/u and
        (n =~
           ~r/\b(?:pane bauletto|pan bauletto|pancarrè|pan morbidi|pane a fette|pan carré|sandwich bread)\b/u or
           category =~ ~r/pane a fette e pancarr/) and
          not (n =~ ~r/farcit|preparato|impasto|biscott|ripien/) ->
        [bread: "pane a fette"]

      e <= 110 and t =~ @fruit and
        n =~ ~r/\b(?:squeez\w*|purea|frullat\w*|polpa)\b/u and
        t =~ ~r/^(?:mel[ae]|pere?|frutta|purea|polpa|banana|fragol\w*)\b/u and
          not (t =~ ~r/pomodor|carot|olio|verdure|ortaggi|amido|farina|zucchero|sciroppo/) ->
        [puree: "frutta frullata"]

      e >= 250 and e < 525 and t =~ @grain and
          (category =~ ~r/\| cereali\s*\| cereali classic/ or
             (n =~
                ~r/\b(?:flakes|pops|crunchy|all bran|frutta (?:&|e) fibre|cereali da colazione)\b/u and
                t =~ ~r/^(?:riso|frumento|avena|mais|cereal|farina|fiocchi|wheat|rice|oat)/ and
                not (n =~ ~r/cracker|barrett|bar |chips|sciroppo|farina/))) ->
        [cereal: "cereali da colazione"]

      e >= 240 and e < 650 and
        (category =~ ~r/barrette ai cereali e snack proteici/ or
           n =~ ~r/\b(?:barrett[ae]|fruit bar|protein bar|energy bar)\b/u) and
          t =~ ~r/datter|frutt|avena|mandorl|arachid|cereal|proteine|cioccol|nocciol/ ->
        [bar: "barretta"]

      e >= 120 and
        (category =~ ~r/caramelle e chewing gum/ or
           n =~ ~r/\b(?:lollipop|lecca lecca|caramell[ae]|caramellin[ae]|bonbon\w*)\b/u) and
        not (n =~ ~r/topping|guarnizione|decorazione/) and
          t =~ ~r/^(?:zucchero|sciroppo di glucosio|sugar|glucose syrup)/u ->
        [candy: "caramelle"]

      true ->
        []
    end
  end

  defp solid(_, _, _, _, _), do: []

  defp liquid(f, n, t, category) do
    cond do
      f["kcal"] <= 120 and f["fat"] < 4 and t =~ @fruit and
        t =~ ~r/^(?:frutta|succo|purea|polpa|acqua|water|eau)\b/u and
        (n =~ @ready_liquid or category =~ ~r/succhi di frutta|spremute/) and
          not (t =~
                 ~r/aceto|salsa di soia|sale|peperon|luppolo|malto d.orzo|alcool|alcol etilico|etanolo/ or
                   n =~ ~r/sciroppo|diluire|aromatizzante|gocce|condimento/) ->
        if(
          t =~ ~r/^(?:frutta|succo|purea|polpa)/u or
            n =~ ~r/succo|spremut|nettare|smoothie|juice|jus/u,
          do: [fruit_juice: "succo di frutta"],
          else: [beverage: "bibita alla frutta"]
        )

      f["kcal"] < 100 and t =~ ~r/^(?:acqua|water|eau|infuso)\b/u and
        t =~ ~r/infuso|estratto di tè|foglie di (?:tè|thé)|anidride carbonica|carbonated/u and
        (n =~ @ready_liquid or category =~ ~r/bibite/) and
          not (t =~ ~r/luppolo|malto d.orzo|alcool|alcol etilico|aceto/ or
                   n =~ ~r/sciropp|estratto da|diluire/) ->
        [beverage: "bibita"]

      true ->
        []
    end
  end

  defp only?(words, allowed), do: words != [] and Enum.all?(words, &(&1 in allowed))
  defp any?(words, choices), do: Enum.any?(words, &(&1 in choices))
end
