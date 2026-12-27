defmodule Dispensa.MenuPanel do
  @moduledoc """
  Identify an otherwise unrecognised culinary form from a complete ingredient
  panel and, when available, the retailer's specific product category. A brand
  or a marketing name does not establish a preparation.
  """

  alias Dispensa.Discovery.ArchiveRecovery

  @leaves ~w(indivia valerianella songino valeriana lattuga lattughe lattughino lattughini rucola radicchio radicchi cicoria cicorino scarola iceberg spinacino spinaci misticanza mesclun mizuna tatsoi mustard lettuce rocket arugula chicory endive lambs komatsuna trocadero insalatina)
  @salad_extras ~w(carota carote cavolo cappuccio cappucio porro porri zucchero pan cetriolo cetrioli ravanello ravanelli finocchio finocchi pomodoro pomodorini pomodori peperone peperoni mais)
  @pulses ~w(ceci cece fagioli fagiolo lenticchie lenticchia piselli pisello borlotti cannellini corona rossi red kidney fave fava lupini lupino soia edamame legumi cicerchie azuki adzuki chickpeas beans lentils soja pois haricots lentilles)
  @nuts ~w(arachidi arachide mandorle mandorla noci noce nocciole nocciola anacardi anacardo pistacchi pistacchio pecan macadamia pinoli brasile cashew cashews peanuts almonds hazelnuts walnuts pistachios)
  @dried_fruits ~w(uvetta uva sultanina thompson datteri dattero fichi fico albicocche albicocca prugne prugna mirtilli cranberries cranberry goji cocco raisins dates papaya mango thompson cranberries goldberries physalis zenzero)
  @fruit ~r/\b(?:frutta|limon[ei]|clementin\w*|mandarin\w*|bergamott\w*|uv[ae]|melogran\w*|mel[ae]|per[ae]|pesc(?:a|he)|albicocc\w*|prugn\w*|ciliegi\w*|amarin\w*|fragol\w*|fragolin\w*|lampon\w*|mirtill\w*|ribes|more|aranc\w*|anguria|melone|ananas|mang[oa]|kiwi|frutti di bosco|raspberr\w*|strawberr\w*|blueberr\w*|pomme\w*|apricot\w*|fraise\w*)\b/u
  @grain ~r/\b(?:farina (?:integrale )?di (?:grano|frumento|riso|mais|avena|segale|farro)|semola|semoule|wheat flour|fiocchi di|cereal\w*|riso|frumento|avena|mais)\b/u
  @qualifiers ~w(ingredienti ingrediente ingredient ingredienten ingredients bio biologic biologico biologica biologici biologiche agricoltura biologico biologicamente coltivazione da di del della dei delle degli de du d e ed in con al a la il le i gli and et of the mix misto mista miste misti ortaggi verdure vegetali composizione alla julienne fondo insalata insalate proporzione proporzioni variabile variabili variabili red green rosso rossa rossi rosse verde verdi bianco bianca bianche bianchi giallo gialla tondo tonda riccia riccio gentile baby romana romano da taglio piccole piccolo grandi grande fresca fresche freschi fresco foglie pan di zucchero italiana italiano italiane italia piana sele i g p igp dop netto prodotto per cento g gr kg)
  @legume_qualifiers ~w(cotti cotte cotto cotta reidratati reidratate reidratato reidratata secchi secche secco secca acqua water eau sale salt sel iodato marino zucchero antiossidante antiossidanti acidificante acidificanti acido citrico ascorbico correttore acidità e cloruro calcio rassodante agente e naturale vapore lessati lessate sgocciolati sgocciolate conservante)
  @nut_qualifiers ~w(frutta guscio secca secco secchi essiccata essiccati disidratata disidratati tostate tostati tostato tostatura pelate pelati pelato sgusciate sgusciati sgusciato denocciolati denocciolate interi intere crudi crude sale salato salati salate marino iodato olio oli vegetale vegetali semi girasole palma cotone di girasole dosi vari)
  @salted ~r/\b(?:sale|salt|sel|salat\w*|salted)\b/u
  @ready_liquid ~r/\b(?:bevanda|bibita|aranciata|limonata|gassosa|succo|spremut\w*|nettare|smoothie|drink|juice|jus|té|tè|thé|analcolic\w*)\b/u
  @excluded ~r/\b(?:chewing|gomma da masticare|bubble gum|integrator\w*|multivitamin\w*|supplement\w*|energy drink|sparkling aminos|lassativ\w*|steroidi|omogeneizzat\w*|prima infanzia|surgelat\w*|congelat\w*|frozen|alcool|alcolico|alcolica|lager|whisky|vodka|liquore|sake|sakè|da diluire|concentrato per|sciroppo per)\b/u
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

    if name =~ @excluded or
         (name =~ ~r/\b(?:vino|birra|beer)\b/u and not (name =~ ~r/\b(?:aceto|lievito)\b/u)) or
         (category =~ ~r/prima infanzia|integrator|cura persona|birra, vino|chewing gum$/u and
            not (category =~ ~r/caramelle e chewing gum/ and
                   text =~ ~r/^(?:zucchero|sciroppo di glucosio)/)) or
         Enum.any?(@excluded_tags, fn tag ->
           MapSet.member?(tags, tag) and
             (tag != "en:dietary-supplements" or not plant_milk?(f, tags))
         end) do
      []
    else
      cond do
        text == "" and
            (Dispensa.MenuForms.confirmed?(f) or Dispensa.Discovery.Screen.unlisted?(f)) ->
          label_form(f, name, tags)

        text == "" ->
          []

        f["unit"] == "ml" ->
          liquid(f, name, text, category, tags)

        true ->
          solid(f, name, text, category, tags)
      end
    end
  end

  def classify(_, _, _), do: []

  # Protein-enriched plant milk is still an ordinary drink, even if OFF
  # also attaches the sports-supplement category.
  def plant_milk?(%{"unit" => "ml", "kcal" => e} = f, tags) when e < 120 do
    MapSet.member?(tags, "en:plant-based-milk-alternatives") and
      Enum.any?(
        ~w(en:soy-based-drinks en:legume-based-drinks en:nut-based-drinks en:oat-milks),
        &MapSet.member?(tags, &1)
      ) and
      (f["ingredients"] || "") =~ ~r/^\s*(?:acqua|water|wasser|eau)\b/iu and
      not (f["name"] =~
             ~r/solubil|polvere|concentrat|diluire|integratore|supplement|energy drink/iu)
  end

  def plant_milk?(_, _), do: false

  # Fruit purées in jars can be used as ordinary food irrespective of the
  # age of the intended customer. Require the actual composition and keep
  # infant formulas, mixed meals and supplements in their own categories.
  def plain_fruit_puree?(%{"unit" => "g", "kcal" => e, "fat" => fat} = f, n, t, tags)
      when e < 120 and fat <= 2 do
    (n =~ ~r/omogen(?:e)?izzat|purea|mousse di frutta/u or
       Enum.any?(
         ["en:baby-fruit-desserts", "it:Mousse di frutta", "it:frutta-omogeneizzata"],
         &MapSet.member?(tags, &1)
       )) and
      t =~ @fruit and
      t =~ ~r/^(?:mel[ae]|pere?|frutta|purea|polpa|banana|prugn\w*)\b/u and
      only?(
        String.split(t, ~r/[^\p{L}]+/u, trim: true),
        ~w(mela mele pera pere banana banane prugna prugne pesca pesche albicocca albicocche frutta purea polpa succo a bassa acidità da di del della concentrato amido riso antiossidante correttore dí acido citrico ascorbico biologico biologica agricoltura naturalmente senza glutine)
      ) and is_number(f["protein"])
  end

  def plain_fruit_puree?(_, _, _, _), do: false

  # Positive vegan evidence is already checked by MenuForms. A precise
  # sales denomination can establish the culinary form even without a panel.
  # Generic fantasy names, raw preparations and supplements need more evidence.
  defp label_form(%{"unit" => "g"} = f, n, tags) do
    e = f["kcal"]
    fat = f["fat"]

    cond do
      n =~ ~r/\b(?:preparato (?:per )?brodo vegetale|brodo vegetale granulare|dado vegetale)\b/u and
        is_number(f["salt"]) and f["salt"] >= 10 and
          (f["nutrition_note"] || "") =~ ~r/prodotto in vendita|prima della preparazione/iu ->
        [stock_cube: "brodo vegetale concentrato"]

      n =~ ~r/\b(?:preparat\w*|impasto|mix per|da cuocere|polvere|concentrat\w*)\b/u ->
        []

      e <= 300 and n =~ ~r/\bvegan dip with (?:chickpeas|beans|vegetables)\b/u ->
        [dip: "crema vegetale da accompagnamento"]

      e >= 60 and e <= 300 and n =~ ~r/\bvegan cold (?:cuts?|cute)\b/u ->
        [sandwich_slice: "affettato vegetale"]

      n =~ ~r/\b(?:marmellat\w*|confettur\w*|marmalade|fruit spread|jam)\b/u and
        fat <= 6 and e <= 400 ->
        [jam: "confettura"]

      n =~ ~r/\btartufata\b/u and e <= 400 ->
        [savory_spread: "crema tartufata"]

      n =~ ~r/\bcrem[ae] spalmabil\w*\b/u and
        n =~ ~r/cacao|cioccol|chocol|nocciol|latte senza latte|dolce/u and e > 300 and fat > 15 ->
        [sweet_spread: "crema dolce"]

      n =~ ~r/\b(?:piadin\w*|piadell\w*|piad[ae]|tortilla di grano|wrap)\b/u and e >= 150 and
          e <= 400 ->
        [wrap: "piadina"]

      n =~
        ~r/\b(?:amido di (?:mais|riso|frumento|tapioca)|fecola di patate|corn starch|potato starch)\b/u and
        e > 250 and fat <= 2 and f["protein"] <= 3 ->
        [starch: "amido"]

      e >= 250 and e <= 410 and fat <= 8 and
          n =~ ~r/^(?:bio )?farina integrale(?: bio(?:logica)?)?$/u ->
        [flour: "farina integrale"]

      e >= 250 and e <= 410 and fat <= 8 and
          n =~
            ~r/\b(?:farina (?:di |integrale di )?(?:grano|frumento|farro|avena|riso|segale|mais|grano saraceno|ceci)|semola (?:integrale |rimacinata |per pizza )?di grano)\b/u ->
        flour_role(n)

      e > 260 and e < 420 and
        n =~
          ~r/\b(?:pasta di semola|caserecce|penn\w*|fusill\w*|fusil\w*|spaghett\w*|rigaton\w*|conchigl\w*|linguine|tagliatelle|orecchiett\w*|paccheri|sedani\w*|bucatini|fettuccin\w*|maccheron\w*|tortiglion\w*|vermicell\w*)\b/u and
          not (n =~ ~r/fresca|precott|ripien|lasagn|cannelloni|sughetto|salsa/) ->
        [pasta: "pasta"]

      e >= 180 and e < 370 and
        n =~
          ~r/\b(?:pane (?:a fette|bauletto)|panfette|pancarrè|pan carré|sandwich (?:bread|integrale))\b/u and
          not (n =~ ~r/farcit|ripien/) ->
        [bread: "pane a fette"]

      e > 350 and n =~ ~r/\b(?:patatine|potato crisps|potato chips|tortilla chips)\b/u ->
        [chips: "patatine"]

      e >= 240 and e < 520 and n =~ ~r/\b(?:cracker[s]?|grissin\w*|crispbread)\b/u ->
        [crackers: "salatini"]

      e >= 280 and e < 460 and
          n =~ ~r/\b(?:galettes? (?:de riz|de maïs)|gallette di (?:riso|mais))\b/u ->
        [cakes: "gallette"]

      e > 120 and fat <= 8 and
          n =~ ~r/\b(?:caramell[ae]|lollipop|jelly beans|gummy|bonbon|[żz]elk[yi]\w*)\b/u ->
        [candy: "caramelle"]

      e >= 240 and e < 550 and
        n =~
          ~r/\b(?:galletas?\s+(?:de )?(?:espelta|avena|cacao|integral)|biscuit[s]?|cookies|biscott[io]|lebkuchen|galettes? de sarrasin)\b/u and
          not (n =~ ~r/salad[oa]s?|salat[ei]|cracker|aperitivo/) ->
        [cookies: "biscotti e gallette dolci"]

      e >= 300 and e <= 620 and n =~ ~r/\b(?:hot chip|chilli strips|chili strips|crisps)\b/u ->
        [chips: "snack croccante"]

      e >= 180 and e < 550 and n =~ ~r/\bbastoncini di (?:frumento|mais|riso)\b/u and
          n =~ ~r/pomodoro|origano|salat|rosmarino|olive/u ->
        [crackers: "bastoncini salati"]

      e >= 250 and e < 440 and n =~ ~r/\b(?:green banana flour|farina di banana verde)\b/u ->
        [meal: "farina per dolci"]

      e >= 250 and e <= 500 and f["protein"] >= 35 and
          n =~ ~r/\b(?:proteinpulver|protein powder|proteine in polvere)\b/u ->
        [protein_powder: "proteine vegetali in polvere"]

      e >= 90 and e < 300 and n =~ ~r/\b(?:vegan meatballs|polpette vegetali)\b/u and
          n =~ ~r/and marinara|in tomato sauce|in umido|al sugo/ ->
        [ready_meal: "polpette vegetali al sugo"]

      e >= 90 and e < 350 and
          n =~ ~r/\b(?:plant[ -]*bas(?:e|ed) balls|vegan meatballs|polpette vegetali)\b/u ->
        [patty: "polpette vegetali"]

      e <= 180 and n =~ ~r/\bkefir\b/u and n =~ ~r/mandorl|amande|almond|cocco|soia|soy/u ->
        [yogurt: "kefir vegetale"]

      e > 130 and e < 400 and fat <= 12 and
        not (n =~ ~r/galett|gallett|barrett|bar\b|biscott|biscuit|pain|cake/) and
          n =~
            ~r/\b(?:datteri|fichi secchi|prugne secche|uvetta|raisins|dried fruit|mango essiccato|mango unsulfured)\b/u ->
        [dried_fruit: "frutta essiccata"]

      e <= 160 and n =~ ~r/\b(?:zuppa|soupe|soup|minestra|vellutata)\b/u and
        ((is_number(f["pack"]) and f["pack"] >= 180) or n =~ ~r/pronta|ready to eat/) and
        not (n =~ ~r/istantane|instant|secc|disidrat|liofilizz|mix|surgel|frozen/) and
          "en:frozen-foods" not in tags ->
        [ready_soup: "zuppa pronta"]

      e >= 50 and e < 350 and
          n =~ ~r/\b(?:panna vegetale da cucina|crema vegetale da cucina|cooking cream)\b/u ->
        [cooking_cream: "crema vegetale"]

      true ->
        []
    end
  end

  defp label_form(%{"unit" => "ml", "kcal" => e}, n, _) when e < 120 do
    if n =~ ~r/\b(?:bevanda|bebida|boisson|drink|latte)\b/u and
         n =~
           ~r/soia|soy|avena|oat|riso|rice|mandorl|almond|nocciol|hazelnut|noce|walnut|cocco|coco|coconut|riz|arroz|quinoa/u and
         not (n =~ ~r/solubil|diluire|sciropp|concentrat|isotonic|protein shake|estratto/) do
      plant_drink_role(n)
    else
      []
    end
  end

  defp label_form(_, _, _), do: []

  # Recipe labels for :drink name the base, because templates prepend
  # "bevanda di". Read the first plant base in the actual panel.
  defp plant_drink_role(text) do
    if text =~ ~r/\b(?:cacao|cocoa|chocolate|cioccolato|kakao|schoko)\b/u do
      [choc_drink: "bevanda vegetale al cacao"]
    else
      base =
        case Regex.run(
               ~r/\b(soia|soy|soja|sojabohnen|sojamilch|avena|oat|riso|rice|riz|arroz|mandorl[ae]|almond|nocciol[ae]|hazelnut|noce|noci|walnut|cocco|coco|coconut|miglio|quinoa)\b/u,
               text
             ) do
          [_, word] when word in ~w(soia soy soja sojabohnen sojamilch) -> "soia"
          [_, word] when word in ~w(avena oat) -> "avena"
          [_, word] when word in ~w(riso rice riz arroz) -> "riso"
          [_, word] when word in ~w(mandorla mandorle almond) -> "mandorle"
          [_, word] when word in ~w(nocciola nocciole hazelnut) -> "nocciole"
          [_, word] when word in ~w(noce noci walnut) -> "noci"
          [_, word] when word in ~w(cocco coco coconut) -> "cocco"
          [_, word] when word in ~w(miglio quinoa) -> word
          _ -> "origine vegetale"
        end

      [drink: base]
    end
  end

  defp flour_role(text) do
    cond do
      text =~ ~r/ceci|chickpea/ -> [chickpea_flour: "farina di ceci"]
      text =~ ~r/mais|maïs|granoturco|corn/ -> [cornmeal: "farina di mais"]
      text =~ ~r/cocco|mandorl|nocciol|castagn|pistacch|arachid/ -> [meal: "farina per dolci"]
      true -> [flour: "farina"]
    end
  end

  defp flour_panel?(t, words) do
    t =~
      ~r/^(?:(?:fumetto[^,]*?[-:]\s*)?farin[ae] (?:integrale )?(?:di |de |d[e']|du )?(?:grano|frumento|mais|maïs|farro|avena|riso|segale|ceci|cocco|mandorl|castagn|noce)|semola(?: integrale| rimacinata)? di grano|wheat flour|corn flour)\b/u and
      only?(
        words,
        @qualifiers ++
          ~w(farina farine fumetto grano tenero duro frumento mais maïs jaune farro spelta dicoccum avena riso segale ceci cocco mandorle castagne noce saraceno semola rimacinata integrale macinata macinato pietra tipo tiρο finissima fine fini très trèsfine giallo farina flour wheat corn contient contient gluten contiene glutine può contenere tracce anidride solforosa conservante senza)
      )
  end

  defp solid(%{"unit" => "g"} = f, n, t, category, tags) do
    words = String.split(t, ~r/[^\p{L}]+/u, trim: true)
    e = f["kcal"]

    ready =
      f["weight_basis"] == "drained" or
        t =~ ~r/\b(?:acqua|water|eau|reidratat\w*|cott\w*|lessat\w*)\b/u or
        n =~ ~r/\b(?:al vapore|lessat\w*|cott\w*|in scatola|in vetro)\b/u or
        "en:canned-foods" in tags

    cond do
      e < 120 and n =~ ~r/\bkiwi\b/u and t =~ ~r/^kiwi verde[. ]*$/u ->
        [fruit: "kiwi"]

      e < 120 and n =~ ~r/\bmango a (?:listarelle|fette)\b/u and
          t =~ ~r/^(?:mango(?:[, ]+lime)?|frutta in proporzione variabile \(mango, lime\))[. ]*$/u ->
        [fruit: "mango pronto"]

      e >= 90 and e <= 300 and n =~ ~r/\bcocco e mango\b/u and
          t =~ ~r/^cocco \d+%[, ]+mango \d+%[. ]*$/u ->
        [fruit: "cocco e mango"]

      e >= 220 and e <= 390 and n =~ ~r/\bbanan\w*\b.*essiccat/u and
          t =~ ~r/^banane essiccate[. ]*$/u ->
        [dried_fruit: "banane essiccate"]

      e >= 330 and e <= 510 and n =~ ~r/\btostarelli\b/u and
        t =~ ~r/^farina di grano khorasan/u and t =~ ~r/olio di girasole/u and t =~ ~r/lievito/u ->
        [crackers: "salatini"]

      e >= 350 and e <= 560 and n =~ ~r/\bedamame\b/u and
        (n =~ ~r/roasted|tostat/u or t =~ ~r/^soia edamame tostata/u) and
        t =~ ~r/fagioli di soia edamame|soia edamame/u and t =~ @salted ->
        [roasted_soy: "soia edamame tostata"]

      e >= 420 and e <= 620 and n =~ ~r/\boriental mix\b/u and
        t =~ ~r/^arachidi\s*\d/u and t =~ ~r/sale/u and t =~ ~r/amido|farina di riso/u ->
        [savory_nuts: "arachidi croccanti"]

      e >= 350 and e <= 650 and "en:bars" in tags and
        t =~ ~r/^(?:semi di sesamo|arachidi)\s*\d/u and
        t =~ ~r/zucchero/u and t =~ ~r/sciroppo di gluc[ao]sio/u ->
        [bar: "croccante di semi o arachidi"]

      e >= 350 and e <= 600 and n =~ ~r/\bcialde di riso\b/u and
        t =~ ~r/cioccolato fondente/u and t =~ ~r/(?:farina di riso|cialda di riso)/u ->
        [choc_cakes: "cialde di riso al cioccolato"]

      e >= 400 and e <= 650 and n =~ ~r/\bcoffee snack\b/u and
        t =~ ~r/^cioccolato extra fondente/u and t =~ ~r/caff[eè]/u ->
        [chocolate: "cioccolato al caffè"]

      e >= 300 and e <= 520 and "en:cereal snacks" in tags and
        n =~ ~r/\bbocconcini croccanti\b/u and t =~ ~r/^farina di grano/u and
        t =~ ~r/olio/u and t =~ ~r/lievito/u ->
        [crackers: "salatini"]

      e >= 300 and e <= 520 and "it:grissini-di-kamut" in tags and
        t =~ ~r/farina di grano khorasan/u and t =~ ~r/olio/u ->
        [crackers: "grissini"]

      e >= 320 and e <= 460 and
        Enum.any?(
          ["en:extruded-crispbreads", "en:puffed-multigrain-cakes"],
          &MapSet.member?(tags, &1)
        ) and
        t =~ ~r/riso/u and t =~ ~r/mais|saraceno|quinoa/u and
          not (t =~ ~r/cioccolat|zucchero|ripieno/u) ->
        [cakes: "gallette di cereali"]

      e >= 250 and e <= 420 and n =~ ~r/\borzo solubile\b/u and t =~ ~r/^orzo[. ]*$/u ->
        [soluble: "orzo solubile"]

      e >= 280 and e <= 450 and n =~ ~r/\bpasta madre\b/u and
        t =~ ~r/pasta acida naturale.*grano tenero.*75%/u and
          t =~ ~r/lievito naturale essiccato.*24%/u ->
        [baking_starter: "pasta madre con lievito secco"]

      e >= 40 and e <= 120 and n =~ ~r/\bgrano cotto\b/u and
          t =~ ~r/^acqua[, ]+grano \d+%[, ]+sale[. ]*$/u ->
        [warm_grain: "grano cotto"]

      e >= 280 and e <= 410 and n =~ ~r/\bbulgur\b.*carciof/u and
        t =~ ~r/^bul[gq]ur/u and t =~ ~r/carciof/u and t =~ ~r/brodo vegetale/u ->
        [dry_grain: "bulgur ai carciofi"]

      e >= 280 and e <= 420 and n =~ ~r/\bquinoa alle verdure\b/u and
        t =~ ~r/^quinoa \d+%[, ]+ortaggi/u and t =~ ~r/patate|carote/u ->
        [dry_grain: "quinoa alle verdure"]

      e < 120 and "en:prepared-salads" in tags and
        n =~ ~r/\binsalata\b/u and t =~ ~r/radicchio|indivia/u and
        t =~ ~r/pomodorini/u and t =~ ~r/olive.*denocciolat/u ->
        [salad: "insalata mista con olive"]

      e < 120 and n =~ ~r/\bkef vegetale\b/u and
        t =~ ~r/^bevanda di soia/u and t =~ ~r/fermenti vivi/u and t =~ ~r/lieviti/u ->
        [beverage: "kefir vegetale"]

      e >= 150 and e <= 300 and "en:stuffed-pastas" in tags and
        n =~ ~r/\bgirasoli\b/u and t =~ ~r/friarielli/u and
          t =~ ~r/(?:pasta|sfoglia).*farina di grano tenero/u ->
        [filled_pasta: "pasta ripiena di verdure"]

      e >= 200 and e <= 420 and
        n =~
          ~r/\b(?:miscela per torte|miscela per pane e pizza|miscela professionale per frittura)\b/u and
        t =~ ~r/^farina di grano tenero/u and
        t =~ ~r/amido di frumento|pasta acida di frumento|fecola di patate/u and
          not (t =~ ~r/agenti lievitanti|lievito di birra|lievito secco|zucchero|olio/u) ->
        [flour: "miscela di farine"]

      n =~ ~r/\b(?:miscela di spezie per|fajita mix di spezie|insaporitore per carni)\b/u and
        t =~ ~r/cipolla in polvere|rosmarino/u and t =~ ~r/sale/u and
        t =~ ~r/aglio|cumino|peperoncino/u and not (t =~ ~r/acqua come primo ingrediente/u) ->
        [spice: "miscela di spezie"]

      e >= 180 and e <= 420 and
        (n =~ ~r/\b(?:confetti teneri|confetti jelly)\b/u or "it:carbone-di-zucchero" in tags or
           (category =~ ~r/caramelle/u and t =~ ~r/gelificante: pectine/u)) and
        t =~ ~r/^zucchero/u and t =~ ~r/sciroppo di glucosio/u ->
        [candy: "caramelle"]

      e >= 100 and e <= 300 and n =~ ~r/\bveggarella\b/u and
        t =~ ~r/^bevanda di soia/u and t =~ ~r/purea di mandorle/u and
          t =~ ~r/colture batteriche/u ->
        [soft_cheese: "alternativa vegetale al formaggio"]

      e >= 250 and e <= 450 and n =~ ~r/\bprotein snack\b/u and
        t =~ ~r/^cioccolato fondente/u and t =~ ~r/proteine vegetali/u and
        is_number(f["pack"]) and f["pack"] <= 60 ->
        [bar: "barretta proteica vegetale"]

      e >= 250 and e <= 410 and n =~ ~r/\bfalafel\b/u and n =~ ~r/preparato|miscela|mix/u and
        t =~ ~r/^farina di ceci/u and t =~ ~r/aglio|cipoll|spezie/u ->
        [patty_mix: "preparato per falafel"]

      e >= 250 and e <= 410 and
        n =~ ~r/\b(?:miscela di farina e lievito|farina autolievitante)\b/u and
        t =~ ~r/^farina di grano tenero/u and t =~ ~r/agenti lievitanti/u ->
        [batter: "farina autolievitante"]

      e >= 260 and e <= 410 and n =~ ~r/\bpreparato per pane,? pasta e pizza\b/u and
        t =~ ~r/^amido di mais/u and t =~ ~r/farina di riso/u and t =~ ~r/fibra|addensanti/u ->
        [flour: "miscela senza glutine"]

      e >= 120 and e <= 440 and n =~ ~r/\b(?:melody pops|magic lollies)\b/u and
        t =~ ~r/^(?:zucchero|sciroppo di glucosio)/u and
          not (t =~ ~r/gomma base|chewing gum|alcool|alcol etilico/u) ->
        [candy: "lecca lecca"]

      e <= 100 and f["fat"] < 2 and n =~ ~r/estat[eèé]h?|estath[eèé]/u and
        t =~ ~r/^infuso di (?:foglie di )?th?[eèé]/u and
          not (t =~ ~r/sciroppo|diluire|melatonina/u) ->
        [beverage: "tè freddo"]

      e <= 100 and f["fat"] < 2 and n =~ ~r/\b(?:pepsi|cola|soda)\b/u and
        t =~ ~r/^carbonated water/u and t =~ ~r/sugar|sweetener/u and
          not (t =~ ~r/taurine|guarana|alcohol/u or n =~ ~r/energy|concentrat|syrup/u) ->
        [beverage: "bibita"]

      e <= 120 and f["fat"] < 4 and
        "en:fruit-juices" in tags and t =~ ~r/^succo di\b/u and t =~ @fruit and
          not (n =~ ~r/sciroppo|diluire|preparato/u or
                   t =~ ~r/sale|alcool|taurina|caffeina|aceto/u) ->
        [fruit_juice: "succo di frutta"]

      e >= 300 and e <= 410 and n =~ ~r/\bmais per pop ?corn\b/u and t =~ ~r/^mais[. ]*$/u ->
        [popping: "mais da popcorn"]

      e >= 420 and e <= 740 and f["fat"] >= 20 and
          t =~
            ~r/^(?:semi di zucca(?: sgusciati)?|semi di girasole sgusciati|sesamo bianco|semi di sesamo)[,.; ]*$/u ->
        [seeds: "semi"]

      e >= 200 and e <= 380 and n =~ ~r/\bcrema di marroni\b/u and
        t =~ ~r/^(?:purea di )?marroni\b/u and t =~ ~r/zucchero/u ->
        [jam: "crema di marroni"]

      e >= 280 and e <= 470 and category =~ ~r/fette biscottate/u and
        t =~ ~r/farin|semol/u and t =~ ~r/lievito/u and
          not (t =~ ~r/ripieno|cacao|cioccol|farcitur/u) ->
        [rusks: "fette biscottate"]

      e >= 250 and e <= 450 and
        (n =~ ~r/\b(?:miscela integrale multicereale|farina di grano tenero|altograno)\b/u or
           t =~ ~r/^miscela di farina.*farina di frumento/u) and
        t =~ ~r/farina (?:integrale )?di (?:grano|frumento)/u and
          not (t =~
                   ~r/lievito (?:di birra|secco attivo)|agenti lievitanti|carbonato acido|difosfato|zucchero|olio|amido di mais/u) ->
        [flour: "farina"]

      e >= 250 and e <= 720 and n =~ ~r/\bfarina di (?:cocco|chufa)\b/u and
          t =~ ~r/(?:farina di cocco|farina di zigolo dolce)/u ->
        [meal: "farina per dolci"]

      e >= 260 and e <= 410 and "it:pasta-di-farro" in tags and
          t =~ ~r/^farina integrale di farro(?:[, ]+acqua)?[. ]*$/u ->
        [pasta: "pasta di farro"]

      e >= 250 and e <= 520 and
        (n =~ ~r/\b(?:m[üu]esli|fitness.*cereali integrali)\b/u or
           t =~ ~r/^muesli biologico ingredienti/u) and
        t =~ ~r/avena|frumento|orzo|riso/u and
          not (n =~ ~r/preparato|farina di|barrett|snack salat/u) ->
        [cereal: "cereali da colazione"]

      e >= 150 and e <= 400 and n =~ ~r/\b(?:zenzero disidratato|viva lo zenzero)\b/u and
        t =~ ~r/^zenzero/u and t =~ ~r/zucchero/u ->
        [dried_fruit: "zenzero candito"]

      e <= 450 and n =~ ~r/\bsugo\b.*carciof/u and
        t =~ ~r/^(?:cuore di carciofo|carciof\w*)/u and t =~ ~r/olio|crema vegetale/u ->
        [rich_sauce: "sugo ai carciofi"]

      e < 120 and n =~ ~r/\bodori da brodo\b/u and
          t =~ ~r/^carote[, ]+prezzemolo[, ]+cipolla[, ]+sedano[. ]*$/u ->
        [soffritto: "odori da brodo"]

      e < 120 and n =~ ~r/\bscalogno\b/u and t =~ ~r/^scalogno[. ]*$/u ->
        [soffritto: "scalogno"]

      e < 120 and "en:blueberries" in tags and t =~ ~r/^mirtilli[. ]*$/u ->
        [stew_fruit: "mirtilli"]

      e < 120 and n =~ ~r/\b(?:macedonia|ananas|pesche) .*sciroppo|\bmacedonia di frutta\b/u and
        (f["weight_basis"] == "as_sold" or "en:canned-fruit-cocktail-in-syrup-not-drained" in tags) and
        t =~ @fruit and t =~ ~r/acqua|water/u and t =~ ~r/zucchero|sciroppo/u ->
        [fruit: "frutta allo sciroppo"]

      e >= 200 and e <= 410 and n =~ ~r/\bpreparato per bevanda\b.*cioccolato/u and
        t =~ ~r/^(?:zucchero|destrosio)/u and t =~ ~r/cacao/u and
          not (t =~ ~r/amido|proteine|latte in polvere/u) ->
        [soluble: "cacao solubile"]

      e >= 230 and e <= 410 and
          t =~ ~r/^(?:100\s*%\s*)?caff[eè] solubile[. ]*(?:senza glutine[. ]*)?$/u ->
        [soluble: "caffè solubile"]

      e >= 300 and e <= 420 and n =~ ~r/\borzo\b.*(?:sol\.|solubile).*cacao/u and
        t =~ ~r/^orzo/u and t =~ ~r/cacao/u and t =~ ~r/zucchero/u ->
        [soluble: "orzo solubile al cacao"]

      e >= 340 and e <= 410 and f["carbs"] >= 85 and f["fat"] < 1 and
          (t =~
             ~r/^(?:100\s*%\s*)?zucchero(?: (?:integrale|grezzo|bruno|di pura canna|di canna|di barbabietola))*[. ]*$/u or
             t =~
               ~r/^succo disidratato della canna da zucchero(?: \(saccharum officinarum l\.\))?(?: biologico)?[. ]*$/u or
             t =~ ~r/^fruttosio[. ]*$/u) ->
        if(t =~ ~r/^fruttosio/, do: [sugar: "fruttosio"], else: [sugar: "zucchero"])

      e >= 250 and e <= 430 and n =~ ~r/\b(?:carta di riso|reispapier|rice paper)\b/u and
        t =~ ~r/^(?:farina di riso|rice flour)\b/u and t =~ ~r/acqua|water/u and
          is_integer(f["piece_count"]) ->
        [rice_paper: "carta di riso"]

      e >= 90 and e <= 230 and n =~ ~r/\b(?:udon|ramen|noodles)\b/u and
        t =~ ~r/^noodles precotti a base di frumento/u and
        t =~ ~r/acqua/u and t =~ ~r/farina di frumento/u ->
        if(t =~ ~r/salsa di soia in polvere|spezie|aroma naturale/u,
          do: [ready_meal: "noodles precotti con salsa"],
          else: [udon: "noodles precotti"]
        )

      e >= 120 and e <= 320 and n =~ ~r/\binvoltin\w* veggie\b/u and
        t =~ ~r/^ripieno/u and t =~ ~r/ortaggi|cavolo/u and t =~ ~r/pasta.*farina/u and
          f["requires_cooking"] == true ->
        [spring_rolls: "involtini freschi da scaldare"]

      e >= 250 and e <= 500 and
        n =~ ~r/\b(?:pasta madre|lievito madre|lievito con pasta madre)\b/u and
        t =~ ~r/pasta madre di grano tenero disidratata 67%/u and
          t =~ ~r/lievito disidratato 16%/u ->
        [baking_starter: "pasta madre con lievito secco"]

      e >= 250 and e <= 500 and n =~ ~r/\blievito di birra\b/u and
        t =~ ~r/lievito secco attivo|lievito naturale essiccato/u and
          t =~ ~r/saccharomyces cerevisiae/u ->
        [baking_yeast: "lievito secco attivo"]

      f["weight_basis"] == "drained" and n =~ ~r/\bolive\b/u and
        t =~ ~r/^(?:acqua[, ]+)?olive\b/u and e <= 250 and
          not (t =~ ~r/olio|pasta di olive|ripien|formaggio/u) ->
        [olives: "olive"]

      f["weight_basis"] == "drained" and t =~ ~r/^pomodor\w* (?:secch\w*|essiccat\w*)/u and
        e < 400 and t =~ ~r/olio|aceto|salsa/u ->
        [sundried_tomato: "pomodori secchi sgocciolati"]

      f["weight_basis"] == "drained" and e <= 180 and
        n =~ ~r/carciof|carcioghiotto|lampascion|misto per toast|gran riso/u and
        t =~ ~r/^(?:carciof\w*|lampascion\w*|ortaggi misti|ortaggi in proporzione)/u and
          t =~ ~r/aceto|olio/u ->
        [pickled: "verdure in conserva"]

      f["weight_basis"] == "drained" and e < 400 and
        n =~ ~r/funghi|carciof|condimento per pasta/u and
        t =~ ~r/^(?:funghi|furghi|carciof\w*|ortaggi in proporzione)\b/u and t =~ ~r/olio/u ->
        [rich_sauce: "verdure conservate sgocciolate"]

      e < 170 and n =~ ~r/\bcaponatin\w*\b/u and
        t =~ ~r/^melanzan/u and t =~ ~r/pomodor/u and t =~ ~r/olio|aceto/u ->
        [rich_sauce: "caponata"]

      e < 160 and n =~ ~r/\b(?:purè|purea) (?:con|di) patate\b/u and
        t =~ ~r/^verdure \d+%.*patate/u and t =~ ~r/acqua/u ->
        [warm_potatoes: "purè di patate e verdure"]

      e < 225 and n =~ ~r/\bmix al vapore\b/u and
        t =~ ~r/^acqua/u and t =~ ~r/riso|farro|orzo/u and t =~ ~r/grano|quinoa|miglio/u ->
        [warm_grain: "cereali cotti"]

      e < 120 and n =~ ~r/\b(?:rape rosse|barbabietol\w*)\b/u and
          t =~ ~r/^barbabietol\w* ross\w*[,.; ]*$/u ->
        if(n =~ ~r/presto pronti|cott\w*|al vapore|pelat\w*/u,
          do: [ready_vegetable: "barbabietole"],
          else: [fresh_vegetable: "barbabietole"]
        )

      e < 120 and n =~ ~r/\berbette\b/u and t =~ ~r/^bietola da foglia\.?$/u ->
        [fresh_vegetable: "bietole"]

      e < 120 and n =~ ~r/\bfinocchi\b/u and n =~ ~r/grigli\w*/u and
          t =~ ~r/^finocchi\.?$/u ->
        [ready_vegetable: "finocchi grigliati"]

      e < 55 and n =~ ~r/\bgermogli di bamb[uo]\w*\b/u and
        t =~ ~r/bamboo shoot|germogli di bamb/u and t =~ ~r/acqua|water|eau/u ->
        [pickled: "germogli di bambù conservati"]

      e < 190 and n =~ ~r/\b(?:fiselli|piselli) fini\b/u and
          t =~ ~r/^piselli fini, acqua, zucchero, sale\.?$/u ->
        [legume: "piselli"]

      e < 80 and n =~ ~r/\bkonjak|konnyaku\b/u and
        t =~ ~r/konjakmehl|farina di konjac|konjac flour/u and t =~ ~r/acqua|wasser|water/u ->
        [konjac: "konjac"]

      e < 240 and n =~ ~r/\bstracciatella vegetale\b/u and
        t =~ ~r/mandorle|anacardi|soia/u and t =~ ~r/acqua/u ->
        [soft_cheese: "stracciatella vegetale"]

      e < 200 and n =~ ~r/\bvegan cold cuts\b/u and
        t =~ ~r/proteine|farina|fibre/u and t =~ ~r/acqua|water/u ->
        [sandwich_slice: "affettato vegetale"]

      e >= 160 and e <= 385 and
        n =~ ~r/\b(?:pan carr[eèé]|puccia|tigelle|pane biologico|saltimbocca)\b/u and
        t =~ ~r/farina|fanina|semola/u and t =~ ~r/acqua/u and t =~ ~r/lievito|levito/u and
          not (n =~ ~r/impasto|ripien|farcit|preparato|da cuocere/u) ->
        [bread: "pane da farcire"]

      e >= 280 and e <= 560 and
        (n =~ ~r/\b(?:cracker[s]?|grissin\w*|guttiau|trucioli|bocconcini croccanti)\b/u or
           category =~ ~r/grissini, cracker e crostini/u or
           "it:grissini-di-kamut" in tags) and
        t =~ ~r/farin|semol|pane \d/u and t =~ ~r/sale/u and
          not (t =~ ~r/ripien|cioccol|cacao|crema dolce|miele/u) ->
        [crackers: "salatini"]

      e >= 340 and e <= 580 and
        (n =~ ~r/\b(?:white crisp|tubini .*friabili|quadrotti|sfogliate)\b/u or
           category =~ ~r/patatine e snack salati/u) and
        t =~ ~r/^(?:fecola di patat\w*|farina di|lenticchi\w*|piselli|mais)/u and
        t =~ ~r/olio|oil/u and t =~ ~r/sale/u and
          not (n =~ ~r/mix per|preparato|farina di|da cuocere/u) ->
        [chips: "snack croccante"]

      e >= 350 and e <= 720 and n =~ ~r/\b(?:cocktail|oriental mix|mix dorato)\b/u and
        any?(words, @nuts) and t =~ ~r/^(?:arachidi|nocciole|noci|mandorle|anacardi)/u and
          not (t =~ ~r/cioccol|cacao|formaggio|miele|yogurt|pasta di/u) ->
        cond do
          t =~ @salted -> [savory_nuts: "frutta secca salata"]
          any?(words, @dried_fruits) -> [trail_mix: "mix di frutta secca"]
          only?(words, @nuts ++ @qualifiers ++ @nut_qualifiers) -> [nuts: "frutta a guscio"]
          true -> []
        end

      e >= 180 and e <= 440 and
        n =~ ~r/\b(?:papaya a fette|marrons glac[eé]s|scorze .*candit\w*|ciliegie candite)\b/u and
        t =~ ~r/^(?:papaya disidratat\w*|marroni|scorze di|ciliegie)/u and
          t =~ ~r/zucchero|sciroppo/u ->
        [dried_fruit: "frutta candita"]

      e >= 500 and e <= 820 and n =~ ~r/\bcocco\b/u and
          t =~ ~r/^cocco(?: essiccato in scaglie)?[,.; ]*$/u ->
        [coconut: "cocco essiccato"]

      e >= 50 and e <= 200 and n =~ ~r/\bcrema di cime di rape?\b/u and
        t =~ ~r/^cima di rapa/u and t =~ ~r/olio/u ->
        [savory_spread: "crema di cime di rapa"]

      e <= 250 and n =~ ~r/\bmoutarde\b/u and
        t =~ ~r/graines de moutarde/u and t =~ ~r/vinaigre/u ->
        [mustard: "senape"]

      e <= 220 and n =~ ~r/\b(?:chili dip|barbecue|salsa messicana)\b/u and
        t =~ ~r/pomodor|peperon|tomato/u and t =~ ~r/aceto|succo|acidificante|sale/u ->
        [dip: "salsa da accompagnamento"]

      e <= 500 and
        n =~ ~r/\b(?:wasabi|peperoncin\w*.*piccant\w*|fuoco d.amore|aglio.*olio.*peperoncino)\b/u and
        t =~ ~r/^(?:rafano|peperoncin\w*|aglio)/u and t =~ ~r/wasabi|peperoncin/u ->
        [spice: "condimento piccante"]

      n =~ ~r/\b(?:aromito|seasoning mix|bratengewürz|erbe e spezie)\b/u and
        t =~ ~r/rosmarino|paprika|pepe|peperoncin/u and t =~ ~r/salvia|origano|aglio|cumino/u and
          not (t =~ ~r/acqua|salsa pronta|farina di frumento/u) ->
        [spice: "spezie"]

      n =~ ~r/\b(?:foglie di alloro|chiodi di garofano|pepe)\b/u and
          t =~
            ~r/^(?:foglie di alloro|chiodi di garofano|pepe nero)(?: interi| essiccat\w*| in grani| macinato)*[. ]*$/u ->
        [spice: "spezie"]

      e >= 300 and e <= 425 and n =~ ~r/\b(?:ciobar|cioccolata calda)\b/u and
        t =~ ~r/zucchero/u and t =~ ~r/cacao/u and t =~ ~r/amido/u ->
        [hot_cocoa: "cioccolata calda"]

      e >= 250 and e <= 450 and n =~ ~r/\b(?:mochi|dolcetti di riso glutinoso)\b/u and
        t =~ ~r/riso glutinoso/u and t =~ ~r/zucchero|maltosio/u and
          not (n =~ ~r/gelato|surgel|preparato|da cuocere/u) ->
        [pastry: "mochi dolci"]

      e >= 300 and e <= 410 and n =~ ~r/\b(?:risi|riso)\b/u and
        t =~ ~r/^riso\b/u and t =~ ~r/\briso.*integrale/u and
          not (t =~ ~r/acqua|olio|zucchero|farina|riso cotto|arom[ai]/) ->
        [slow_grain: "riso integrale"]

      e >= 300 and e <= 410 and n =~ ~r/\b(?:mix di chicchi|legumi e miglio)\b/u and
        t =~ ~r/^(?:cereali|legumi)\s*\d/u and
        t =~ ~r/orzo|farro|miglio/u and t =~ ~r/lenticchi|piselli/u and
          not (t =~ ~r/acqua|olio|zucchero|arom[ai]/) ->
        if(n =~ ~r/legumi e miglio/u,
          do: [dry_soup: "zuppa di legumi e miglio"],
          else: [risotto: "cereali e legumi per risotto"]
        )

      e < 225 and f["weight_basis"] == "drained" and
        n =~ ~r/\bquinoa\b.*\b(?:lessata|cotta|al naturale)\b/u and
        t =~ ~r/\bquinoa\b/u and only?(words, ~w(acqua quinoa sale water salt eau sel)) ->
        [grain: "quinoa sgocciolata"]

      e < 100 and n =~ ~r/\bmacedonia\b/u and
        t =~ ~r/^frutta in proporzione variabile/u and t =~ @fruit and
          not (t =~ ~r/acqua|sciroppo|zucchero|olio|gelific|bevanda/) ->
        if n =~ ~r/\bsucco\b/u or t =~ ~r/\bsucco\b/u,
          do: [fruit: "frutta sgocciolata"],
          else: [fruit: "frutta fresca"]

      e < 90 and n =~ ~r/\b(?:polpa|passata|pelati|datterini)\b/u and
        t =~ ~r/^(?:pomodor\w*|polpa di pomodor\w*)\b/u and
          not (t =~ ~r/olio|zucchero|farina|amido|salsa|verdure|cipolla/) ->
        [sauce: "sugo di pomodoro"]

      e < 250 and n =~ ~r/\brag[uù]\b.*\bvegetale\b/u and
        t =~ ~r/pomodor/u and t =~ ~r/proteine di (?:pisell|soia)|lenticchi|tofu/u and
          not (n =~ ~r/lasagn|pasta pronta|pizza|raviol/) ->
        [ready_sauce: "ragù vegetale"]

      e < 340 and n =~ ~r/\blasagn\w*\b.*\brag[uù]\b.*\bvegetale\b/u and
        category =~ ~r/gastronomia|piatti pronti/u and
        t =~ ~r/besciamella/u and t =~ ~r/sfoglia di pasta|pasta cotta/u ->
        [ready_meal: "lasagne al ragù vegetale"]

      n =~ ~r/\b(?:spaghettata|condimento per pasta|insaporitore)\b/u and
        t =~ ~r/^(?:cipoll\w*|aglio|peperoncin\w*|prezzemolo)\s+essiccat/u and
        t =~ ~r/peperoncin|prezzemolo|basilico|origano/u and
          not (t =~ ~r/olio|zucchero|farina|amido|acqua/) ->
        [spice: "spezie"]

      e < 180 and
        Enum.any?(
          ~w(en:non-dairy-yogurts en:soy-milk-yogurts en:coconut-yogurts en:coconutmilk-yogurts),
          &MapSet.member?(tags, &1)
        ) and
        t =~ ~r/\b(?:soia|soy|soja|cocco|coconut|kokosmilch|avena|oat|mandorl\w*)\b/u and
          t =~ ~r/ferment\w*|kulturen|cultures/u ->
        if(n =~ ~r/caff[eè]|coffee/u,
          do: [coffee_yogurt: "yogurt vegetale al caffè"],
          else: [yogurt: "yogurt vegetale"]
        )

      e < 170 and "en:soups" in tags and t =~ ~r/acqua|water|eau/u and
        t =~ ~r/verdure|ortaggi|patate|porri|legumi/u and
          not (n =~ ~r/istantan|instant|secc|disidrat|liofilizz|mix|surgel|frozen/) ->
        [ready_soup: "zuppa pronta"]

      e >= 65 and e <= 260 and
        ("en:microwave-meals" in tags or
           n =~ ~r/\b(?:tabul[eèé]|spaghetti di soia con verdur\w*)\b/u) and
        t =~
          ~r/(?:cous ?cous reidratato|grano.*cotto|pasta.*cotta|spaghetti di soia|noodles precott|pasta [0-9]+%)/u and
        t =~ ~r/ortaggi|verdure|carote|peperon|fagiol|ceci/u and
          not (n =~ ~r/istantan|instant|secc|surgel|frozen/) ->
        cond do
          n =~ ~r/\btabul[eèé]\b/u -> [ready_meal: "tabulè mediterraneo"]
          n =~ ~r/\bspaghetti di soia\b/u -> [ready_meal: "spaghetti di soia con verdure"]
          true -> [ready_meal: "cereali e legumi pronti"]
        end

      e < 100 and n =~ ~r/\b(?:bevanda|drink)\b/u and
        t =~ ~r/^(?:bevanda vegetale.*ingredienti[: ]+)?(?:acqua|water|eau)\b/u and
        t =~
          ~r/avena|oat|soia|soy|riso|rice|mandorl|almond|nocciol|hazelnut|noce|walnut|cocco|coconut/u and
          not (n =~ ~r/diluire|concentrat|sciropp|polvere|isotonic|energy drink/) ->
        plant_drink_role(t <> " " <> n)

      e >= 250 and e <= 430 and
        (n =~ ~r/\b(?:farin\w*|semol\w*|fumetto|flour)\b/u or
           Enum.any?(~w(en:flours en:wheat-flours en:maize-flours), &MapSet.member?(tags, &1))) and
        not (n =~
                 ~r/past[ae]\b|pane|piad|biscott|cracker|miscela|preparato|impasto|ripien|con farina/) and
          flour_panel?(t, words) ->
        flour_role(t)

      e >= 170 and e <= 370 and f["fat"] <= 8 and
        t =~ ~r/^frutta (?:essiccata|disidratata)\b/u and
        t =~ ~r/uva|mirtill|goji|gelso|datter|fich|prugn|albicocch|frutt/u and
          not (t =~ ~r/cioccol|cacao|farina|amido|biscott/) ->
        [dried_fruit: "frutta essiccata"]

      e < 100 and "en:canned-fruits" in tags and
        n =~ ~r/\b(?:al naturale|in succo|a fette|a pezzi)\b/u and
          t =~
            ~r/^(?:ananas|pere?|pesche?|albicocche|mango)(?:\s*\.?|[, ]+(?:acqua|succo|zucchero).*)$/u ->
        [fruit: "frutta sgocciolata"]

      e >= 170 and e <= 420 and
        ("it:frutta-disidratata" in tags or "en:dried-fruits" in tags) and
        t =~ ~r/^(?:n?gredienti: ?)?(?:mela|pera|ananas|mango)\b/u and
        t =~ ~r/\b(?:erbe aromatiche|origano|rosmarino|paprika|aglio)\b/u and t =~ @salted ->
        [chips: "snack croccante"]

      e < 85 and ready and
          t =~
            ~r/^(?:acqua[, ]+)?(?:germogli di (?:soia|fagiolo mungo|bamb[uù]|bamboo)|bamboo shoot)/u ->
        [seasoned_vegetable: "germogli in conserva"]

      e < 160 and
        n =~ ~r/\b(?:soupe|soup|sopa|zuppa|minestra|minestrone|vellutata|past[ae] e fagioli)\b/u and
        t =~ ~r/acqua|water|eau/u and
        t =~ ~r/ortaggi|verdure|vegetal|legumi|carote|fagiol|pomodor/u and
          not (n =~ ~r/istantan|instant|secc|disidrat|liofilizz|mix|surgel|frozen/) ->
        [ready_soup: "zuppa pronta"]

      e >= 120 and e < 350 and n =~ ~r/\b(?:sour cream|vegcream|smetana)\b/u and
        ("en:sour-creams" in tags or "en:smetana" in tags) and
          t =~ ~r/cocco|coconut|soia|soy|кокосов|соев/u ->
        [cooking_cream: "crema vegetale"]

      e >= 180 and e < 400 and
        (n =~ ~r/\b(?:piadin\w*|piadell\w*|piad[ae]|tortilla di grano)\b/u or
           ("en:piadina" in tags and n =~ ~r/sfogliata/)) and
        t =~ ~r/farin|semol|amido/u and t =~ ~r/acqua|water|eau/u and
          not (n =~ ~r/farcit|ripien|surgel|preparato per/) ->
        [wrap: "piadina"]

      e >= 260 and e <= 400 and f["protein"] <= 2 and f["fat"] <= 2 and
        t =~
          ~r/^(?:fecola di patate|amido di (?:mais|frumento|riso|tapioca)|corn starch|potato starch)\b/u and
          only?(
            words,
            @qualifiers ++
                ~w(fecola patate amido mais frumento grano riso tapioca corn potato starch)
          ) ->
        [starch: "amido"]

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

      e >= 250 and e <= 450 and
        n =~
          ~r/\b(?:zucchero (?:in granella|granella)|zucchero (?:grezzo|integrale(?: di canna)?|di canna))\b/u and
        t =~ ~r/^zucchero\b/u and
          only?(words, @qualifiers ++ ~w(zucchero canna granella grezzo integrale)) ->
        [syrup: "zucchero"]

      e >= 350 and e <= 410 and f["fat"] <= 1 and f["protein"] <= 1 and
        n =~ ~r/\bzucchero (?:a|al) velo\b/u and t =~ ~r/^zucchero\b/u and
          only?(words, @qualifiers ++ ~w(zucchero amido mais riso vanillina aroma aromi)) ->
        [syrup: "zucchero a velo"]

      e >= 170 and e <= 370 and f["fat"] <= 5 and
        t =~ ~r/^(?:fichi?|datteri?|papaya|mango|albicocch\w*|prugn\w*|uva|raisins|dates|figs)\b/u and
        not (n =~ ~r/sciroppat|mostard|aromatizz|confettur/ or
                 t =~ ~r/senape|mostard|aceto|purea|salsa/u) and
          only?(
            words,
            @qualifiers ++
                @dried_fruits ++
                ~w(fichi prugne papaya mango acqua conservante conservanti sorbato potassio anidride solforosa metabisolfito sodio solfiti zucchero canna glicerolo umidificante correttore acidità acido citrico)
          ) ->
        [dried_fruit: "frutta essiccata"]

      e >= 170 and e <= 370 and f["fat"] <= 5 and
        t =~ ~r/^(?:fichi?|datteri?|papaya|albicocch\w*|prugn\w*|uva|raisins|dates|figs)\b/u and
        (t =~ ~r/\b(?:secch\w*|essiccat\w*|disidratat\w*|medjoul|medjool|raisins|dates)\b/u or
           n =~ ~r/\b(?:secch\w*|essiccat\w*|disidratat\w*|medjoul|medjool)\b/u) and
          only?(words, @qualifiers ++ @dried_fruits ++ ~w(papaya medjoul medjool dates figs
            secchi secche zucchero canna conservante conservanti anidride solforosa
            solfiti senza nocciolo denocciolati denocciolate)) ->
        [dried_fruit: "frutta essiccata"]

      e >= 150 and e < 400 and
        n =~ ~r/\b(?:funghi|porcini|mushrooms|shiitake)\b/u and
        t =~ ~r/\b(?:funghi (?:porcini )?secch\w*|misto funghi secco|dried mushrooms)\b/u and
          not (t =~ ~r/olio|zucchero|farina|impanat|pastell/) ->
        [dried_mushrooms: "funghi secchi"]

      e > 100 and e < 400 and
        n =~
          ~r/\b(?:brodo vegetale granulare|insaporitore granulare|preparato (?:per )?brodo vegetale)\b/u and
        is_number(f["salt"]) and f["salt"] >= 10 and t =~ ~r/sale|salt/ ->
        [stock_cube: "brodo vegetale concentrato"]

      e >= 320 and e <= 450 and f["fat"] < 10 and
        t =~ ~r/^(?:riso|mais|orzo|frumento|fiocchi di|cereal\w*)\b/u and
        t =~ ~r/zucchero|sugar/u and t =~ ~r/(?:estratto di malto|malt extract)/u and
        t =~ ~r/niacina|riboflavina|niacin/u and t =~ ~r/vitamin/u and
          not (n =~ ~r/farina|biscott|barrett|cracker|pane|preparat/) ->
        [cereal: "cereali da colazione"]

      e < 250 and n =~ ~r/\b(?:sugo|sughi|pesto di|salsa per pasta|rag[uù] vegetale)\b/u and
        not (e < 120 and f["fat"] < 3 and
               t =~ ~r/^(?:pomodor\w*|polpa di pomodor\w*|passata di pomodor\w*)\b/u and
                 t =~ ~r/succo di pomodor|passata|polpa|pelat/u) and
        t =~
          ~r/^(?:pomodor\w*|polpa di pomodor\w*|passata di pomodor\w*|ortaggi|verdure|carciof\w*|funghi|peperon\w*|melanzan\w*)\b/u and
          not (n =~ ~r/lasagn|gnocchi|ripien|zupp|vellutat|concentrat|pesto di semi/) ->
        if(f["fat"] >= 15, do: [rich_sauce: "sugo pronto"], else: [ready_sauce: "sugo pronto"])

      e <= 300 and n =~ ~r/\b(?:tartufata|porcini e tartufo|crema di funghi)\b/u and
          t =~ ~r/funghi|champignon|champiñon|porcini|tartufo|truff/u ->
        [savory_spread: "crema di funghi e tartufo"]

      e <= 180 and n =~ ~r/\b(?:peperonata|caponata|ratatouille)\b/u and
        t =~ ~r/peperon|melanzan|pomodor|zucchin/u and not (n =~ ~r/surgel|frozen/) ->
        if(n =~ ~r/peperonata/,
          do: [ready_vegetable: "peperoni"],
          else: [ready_vegetable: "verdure miste"]
        )

      e <= 300 and n =~ ~r/\b(?:funghi|melanzane|peperoni|carciofi)\b/u and
        n =~ ~r/sottolio|sott olio|in olio|trifolati/u and
        t =~ ~r/^(?:funghi|melanzan\w*|peperon\w*|carciof\w*)\b/u and
        t =~ ~r/olio|oil/u and oil_basis_ok?(f, t) ->
        [rich_sauce: "verdure conservate in olio"]

      e <= 200 and n =~ ~r/\b(?:olive|olivol[iì])\b/u and t =~ ~r/^olive/u and
          not (t =~ ~r/pasta di olive|olio|ripien|formaggio/) ->
        [olives: "olive"]

      e >= 180 and e < 380 and n =~ ~r/\b(?:pane azzimo|pane croccante|crispbread)\b/u and
          t =~ ~r/farin|semol|frumento/u ->
        [crackers: "pane croccante"]

      e >= 220 and e < 400 and
        n =~ ~r/\b(?:panfette|pane a fette|pangrande|panpiumino|pane bauletto|sandwich bread)\b/u and
        t =~ ~r/farin|semol|amido/u and t =~ ~r/acqua|water|eau/u and
        t =~ ~r/lievito|yeast|levure/u and
          not (n =~ ~r/impasto|preparato|ripien|farcit/) ->
        [bread: "pane a fette"]

      e < 380 and e >= 160 and
        n =~
          ~r/\b(?:pasta sfoglia|sfoglia rettangolare|sfoglia rotonda|pâte feuilletée|puff pastry|pasta bris[eè])\b/u and
        t =~ ~r/farin|flour|farine/u and t =~ ~r/acqua|water|eau/u and
        t =~ ~r/olio|grassi|margarina|fat|oil/u and
          not (n =~ ~r/farcit|ripien|croissant|biscott|dolce pronto/) ->
        [pastry_dough: "sfoglia da cuocere"]

      e >= 170 and e <= 360 and
        (n =~
           ~r/\b(?:impasto per pizza|pasta per pizza|base per pizza|pizza dough|pâte à pizza)\b/u or
           ("en:pizza-dough" in tags and "en:raw-doughs" in tags)) and
        t =~ ~r/farin|flour|semol/u and t =~ ~r/acqua|water|eau/u and
        t =~ ~r/lievito|yeast|levure/u and
          not (n =~ ~r/farcit|marinara|margherita|pronta con|con pomodoro|mix|farina per/) ->
        [pizza_dough: "impasto per pizza"]

      n =~ ~r/\b(?:crema|creme|cream|glaze|glaçage)\b/u and
        (n =~ ~r/balsam/u or "en:glazes-with-vinegar" in tags) and
        t =~ ~r/aceto|vinaigre|vinegar|wijnazijn/u and
          t =~ ~r/mosto|moût|mout|druivenmost|grape must/u ->
        [glaze: "crema di balsamico"]

      "it:formaggio-vegano" in tags and n =~ ~r/\bgratta\b|grattugiat|grattugiabil/u and
        t =~ ~r/lievito alimentare|nutritional yeast/u and t =~ ~r/lenticchi|fecola|anacard/u ->
        [grated: "grattugiato vegetale"]

      "en:cinnamon-powder" in tags and
          t =~ ~r/^(?:canela molida|cannella in polvere|ground cinnamon|cannelle moulue)\.?$/u ->
        [cinnamon: "cannella"]

      e >= 300 and e <= 600 and n =~ ~r/\b(?:palmiers?|palmine)\b/u and
        t =~ ~r/pasta sfoglia|pâte feuilletée|puff pastry/u and t =~ ~r/zucchero|sugar|sucre/u and
          t =~ ~r/farin|flour/u ->
        [cookies: "biscotti"]

      e >= 160 and e <= 390 and n =~ ~r/\bcrescia\b/u and
        t =~ ~r/farin/u and t =~ ~r/acqua/u and t =~ ~r/lievito/u and
          not (n =~ ~r/impasto|cruda|da cuocere|ripien|farcit/ or "en:raw-doughs" in tags) ->
        [flatbread: "focaccia"]

      n =~
        ~r/\b(?:curry|miscela di spezie|cumino|curcuma|paprika|coriandolo|pepe nero|zenzero in polvere)\b/u and
        t =~ ~r/^(?:curcuma|cumino|semi di coriandolo|coriandolo|paprika|pepe|zenzero|spezie)/u and
          not (t =~ ~r/olio|zucchero|farina|amido|salsa|acqua/) ->
        [spice: "spezie"]

      e >= 250 and e <= 420 and
        n =~ ~r/\b(?:camomilla|t[eèé]|th[eèé])\b/u and n =~ ~r/\b(?:solubile|istantane\w*)\b/u and
        t =~ ~r/^(?:zucchero|destrosio|maltodestrina)\b/u and
          t =~ ~r/estratto di (?:camomilla|t[eèé]|th[eèé])/u ->
        [soluble: "infuso solubile"]

      e >= 110 and e <= 300 and n =~ ~r/\b(?:rösti|rosti)\b/u and t =~ ~r/^patate/u ->
        [oven_potatoes: "rösti di patate"]

      e >= 350 and e <= 560 and n =~ ~r/\bsnack\b/u and
        t =~ ~r/^(?:semolat\w*|semola|farina)\b/u and t =~ ~r/olio|grassi/u and
        t =~ ~r/sale/u and not (t =~ ~r/cacao|cioccol|ripieno|preparato|zucchero/) ->
        [crackers: "snack da forno"]

      e >= 120 and e < 420 and n =~ ~r/\b(?:gel[eèé]es?|g[eé]l[eé]es?|gelatine di frutta)\b/u and
          t =~ ~r/^(?:zucchero|sciroppo di glucosio)/u ->
        [candy: "caramelle morbide"]

      e >= 350 and e <= 720 and
        n =~
          ~r/(?:cocco|coconut).*(?:essiccat|dried|rap[eè]|grattug|scagli)|(?:dried|desiccated) coconut/u and
        t =~ ~r/cocco|coconut/u and not (n =~ ~r/farina|flour|polvere|crema/) ->
        [coconut: "cocco essiccato"]

      e >= 190 and e <= 360 and n =~ ~r/\bsaltimbocca\b/u and
        t =~ ~r/^farina di (?:frumento|grano)/u and
        t =~ ~r/acqua/u and t =~ ~r/lievito/u and
          not (t =~ ~r/prosciutto|carne|formaggio|ripieno/) ->
        [bread: "pane da farcire"]

      e >= 10 and e < 110 and
        "en:verdure congelate" in tags and t =~ ~r/biet|erbette|cicoria|spinaci/u and
          not (t =~ ~r/olio|panna|crema|patate|impanat/) ->
        [frozen_vegetable: "verdure da cuocere"]

      e <= 100 and f["fat"] < 2 and n =~ @ready_liquid and
        t =~ ~r/^(?:acqua|water|eau)\b/u and t =~ @fruit and
        t =~ ~r/pure[ae]|succo|juice|jus/u and
          not (n =~ ~r/concentrat|diluire|sciropp|frullato|dessert|gelatin/ or
                   t =~ ~r/pectina|gelific|amido|aceto|malto|luppolo/) ->
        [beverage: "bibita"]

      e <= 110 and t =~ ~r/^(?:acqua|water|eau|infuso)\b/u and
        t =~ ~r/anidride carbonica|carbon dioxide|carbonated|acqua gassata/u and
          not (t =~ ~r/aceto|salsa|malto|luppolo|hops|alcool|alcol etilico|etanolo|brodo/ or
                   n =~
                     ~r/sciropp|diluire|concentrat|birra|beer|energy drink|energizz|integrator|isotonic/) ->
        [beverage: "bibita"]

      e <= 110 and ready and
          t =~ ~r/^(?:fagioli verdi piatti|taccole|haricots plats|flat green beans)\b/u ->
        [seasoned_vegetable: "taccole cotte"]

      e >= 30 and e <= 180 and
        t =~ ~r/^(?:acqua[, ]+)?(?:fagiol\w*|lenticchi\w*|ceci|lentils|beans)\b/u and
        t =~ ~r/\b(?:acqua|water|reidratat\w*|cott\w*)\b/u and
        t =~ ~r/\b(?:cipoll\w*|passata|ortaggi|pomodor\w*|carot\w*|funghi)\b/u and
          not (n =~ ~r/zupp|soup|sopa|minestr|vellutat|crema|burger|past[ae]|insalata|farina/) ->
        [stewed_legume: "legumi in umido"]

      e < 120 and n =~ ~r/\b(?:macedonia|frutta (?:mista )?allo sciroppo|fruit cocktail)\b/u and
        t =~ ~r/^(?:frutta|pera|pere|pesca|pesche|ananas|fruit)\b/u and
          t =~ ~r/acqua|water|sciropp|syrup/u ->
        [fruit: "frutta sgocciolata"]

      e >= 100 and e <= 360 and n =~ ~r/\b(?:pomodor\w*|ciliegin\w*)\b/u and
        n =~ ~r/secch\w*|essiccat\w*/u and
        t =~ ~r/^pomodor/u and not (t =~ ~r/olio|pesto|farina/) ->
        [sundried_tomato: "pomodori secchi"]

      e < 250 and n =~ ~r/senape|mustard|senf/u and
        t =~ ~r/\b(?:semi di senape|mustard seeds|senfkörner)\b/u and
          t =~ ~r/aceto|vinegar|essig/u ->
        [mustard: "senape"]

      e >= 250 and e <= 540 and t =~ ~r/prodotto da forno|baked snack|baked product/u and
        n =~ ~r/tostarell|crostin|grissin|cracker|tarall|snack/u and t =~ @grain and
          not (t =~ ~r/farcitur|ripieno|cacao|cioccol/) ->
        [crackers: "snack da forno"]

      e >= 200 and e <= 400 and n =~ ~r/\b(?:fresell\w*|fres[eè]dd|frisell\w*)\b/u and
        t =~ ~r/farin|amido|semol/u and t =~ ~r/lievito/u and
          not (n =~ ~r/impasto|ripien|da cuocere/) ->
        [frisella: "friselle"]

      e >= 280 and e <= 460 and n =~ ~r/\b(?:cialde|fior di fette|fette) (?:di )?(?:riso|mais)/u and
        t =~ ~r/^farina di (?:riso|mais)/u and t =~ ~r/sale/u and
          not (n =~ ~r/cioccol|ricoperte|caff[eè]|orzo|farcit/) ->
        [cakes: "gallette"]

      e >= 350 and e <= 560 and
        n =~
          ~r/\b(?:flips|brezel|pan crispy|pane carasau|doriano|fette .*segale|croccanti sfogliatine)\b/u and
        t =~ ~r/^(?:farina|semola|semolato)/u and t =~ ~r/sale/u and
          not (t =~ ~r/cacao|cioccol|ripien|miele|uova/) ->
        [crackers: "salatini"]

      e >= 185 and e <= 340 and n =~ ~r/\bspuntinell\w*\b/u and
        t =~ ~r/^farina di grano tenero/u and t =~ ~r/acqua/u and t =~ ~r/lievito/u ->
        [bread: "pane a fette"]

      e < 160 and n =~ ~r/\b(?:capperi|cappero)\b/u and
        t =~ ~r/^(?:capperi|frutti (?:di|del) cappero)\b/u and
          t =~ ~r/aceto|sale/u ->
        [capers: "capperi"]

      e < 160 and
        n =~
          ~r/\b(?:borettane|cipolle alla contadina|insalatina|verdurine per insalate|condiriso|risoinsieme)\b/u and
        t =~ ~r/^(?:cipoll\w*|ortaggi|verdure)\b/u and t =~ ~r/aceto|vinegar/u and
          not (t =~ ~r/riso cotto|pasta cotta/) ->
        [pickled: "verdure in conserva"]

      e >= 120 and e <= 250 and
        n =~ ~r/\b(?:castagne del bosco|caldarroste|castagne cotte|castagne al vapore)\b/u and
        t =~ ~r/^castagne\b/u and not (t =~ ~r/zucchero|sciropp|farina/) ->
        [chestnuts: "castagne"]

      e >= 150 and e <= 370 and
          t =~ ~r/^(?:zenzero macinato|ginger powder|pepe (?:nero|bianco)|pepe)\.?$/u ->
        [spice: "spezie"]

      e >= 300 and e < 530 and n =~ ~r/\blebkuchen\b/u ->
        [cookies: "biscotti speziati"]

      e >= 160 and e <= 390 and t =~ ~r/(?:farina|flour|farine|semola)/u and
        t =~ ~r/\bacqua\b|\bwater\b|\beau\b/u and t =~ ~r/lievito|yeast|levure/u and
        n =~ ~r/\b(?:quadrottin\w*|panin\w*|panfett\w*|panecell\w*)\b/u and
          not (n =~ ~r/impasto|ripien|farcit|snack|croccant|cioccol/) ->
        [bread: "pane"]

      e <= 95 and any?(words, @leaves) and
        n =~ ~r/insalat|misticanza|gran.?mix|mix rustico|cuori di lattuga/u and
        not (t =~ ~r/riso|cous ?cous|patate|pasta|legum|salsa|maionese|aceto/u) and
          only?(
            words,
            @leaves ++
                @salad_extras ++
                @qualifiers ++
                ~w(olive verde verdi nere denocciolate snocciolate acqua sale stabilizzante gluconato ferroso noccioli o loro frammenti può contenere mele mela noci)
          ) ->
        [salad: "insalata"]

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
            @pulses ++
                @qualifiers ++
                ~w(secchi secche secco secca spezzate spezzati decorticate decorticati)
          ) ->
        if(t =~ ~r/\blenticchi\w*\b/u,
          do: [dry_lentils: "lenticchie"],
          else: [dry_beans: "legumi secchi"]
        )

      e >= 300 and e <= 720 and any?(words, @nuts) and
        n =~ ~r/\b(?:aperitivo|salatini|salat\w*)\b/u and t =~ @salted and
          not (t =~ ~r/cacao|cioccolat|barretta|biscott|miele|yogurt|formaggio/u) ->
        [savory_nuts: "frutta secca salata"]

      e >= 300 and e <= 720 and any?(words, @nuts) and
        n =~ ~r/\b(?:mix|fruttamix|bbmix|misto|mélange|trail)\b/u and
        (any?(words, @dried_fruits) or t =~ ~r/semi di (?:zucca|girasole)/u) and
        not (t =~
                 ~r/cacao|cioccolat|barretta|biscott|formaggio|farina di (?:frumento|grano)|miele|yogurt|aroma di carne/u) and
          t =~
            ~r/^(?:frutt\w*|misto|arachid\w*|mandorl\w*|nocciol\w*|noci|anacard\w*|semi|datter\w*|uva|mirtill\w*|albicocc\w*)\b/u ->
        [trail_mix: "mix di frutta secca"]

      e > 300 and any?(words, @nuts) and any?(words, @dried_fruits) and
        n =~ ~r/\b(?:mix|mist[oa]|mélange|trail)\b/u and
          only?(
            words,
            @nuts ++
                @dried_fruits ++
                @qualifiers ++
                @nut_qualifiers ++
                ~w(zuccherati zuccherate zucchero canna solforosa anidride conservante)
          ) ->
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
        n =~
          ~r/\b(?:composto|preparazione) di (?:pesche|albicocche|fragole|mirtilli|frutta|mele|pere)\b/u and
        t =~ @fruit and t =~ ~r/zucchero|purea di mele|pectin|succo d.uva/u and
          not (t =~ ~r/aceto|senape|peperon|cipoll|olio|fermenti/) ->
        [jam: "confettura"]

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

      e > 260 and e < 420 and
        n =~ ~r/\b(?:puntalette|puntine|semi di melone|seme di melone|cubetto)\b/u and
          t =~ ~r/^semola (?:integrale )?di grano duro/u ->
        [small_pasta: "pastina"]

      e > 260 and e < 470 and (t =~ @grain or t =~ ~r/^sfarinato integrale di grano farro/u) and
        n =~
          ~r/\b(?:rigacuor[ei]|caserecce|casareccia|casarecce|gramigna|rotelle|puntalette|gemelli|scialatielli|pantacce|cubetto|fricelli|lasagnette|penn\w*|fusill\w*|fusil\w*|spaghett\w*|rigaton\w*|conchigl\w*|linguine|tagliatelle|orecchiett\w*|paccheri|sedani\w*|bucatini|fettuccin\w*|dital\w*|maccheron\w*|tortiglion\w*|vermicell\w*)\b/u and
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

  defp liquid(f, n, t, category, tags) do
    cond do
      f["kcal"] >= 160 and n =~ ~r/\bsciroppo\b.*mandorl/u and
        t =~ ~r/^zucchero,? acqua/u and t =~ ~r/mandorl/u ->
        [soluble: "concentrato per bibita"]

      f["kcal"] <= 100 and n =~ ~r/\bcamomilla\b/u and
        t =~ ~r/^acqua/u and t =~ ~r/infuso di camomilla/u and
          not (t =~ ~r/melatonina|taurina|caffeina|alcool/u or
                   n =~ ~r/polvere|solubil|diluire|concentrat/u) ->
        [beverage: "bibita alla camomilla"]

      f["kcal"] >= 160 and n =~ ~r/\bsciroppo\b.*(?:menta|sambuco|t[eèé]|pesca)/u and
        t =~ ~r/^zucchero,? acqua/u and t =~ ~r/menta|sambuco|pesca|estratto di t[eèé]/u and
          not (t =~ ~r/alcol etilico|alcool|etanolo|aceto|medicinale/u or
                   n =~ ~r/digestiv|integrator/u) ->
        [soluble: "concentrato per bibita"]

      f["kcal"] < 300 and
        n =~ ~r/\b(?:salsa alla tzatziki|avocado e lime|agro & dolce|agro e dolce)\b/u and
        t =~ ~r/^acqua/u and t =~ ~r/aceto/u and
          t =~ ~r/cetriol|avocado|albicocch/u ->
        [dip: "salsa da accompagnamento"]

      f["kcal"] < 120 and n =~ ~r/\bkefir\b/u and t =~ ~r/succo di soia|bevanda di soia/u and
          t =~ ~r/fermenti/u ->
        [beverage: "kefir vegetale"]

      f["kcal"] <= 65 and f["fat"] < 2 and is_number(f["pack"]) and
        f["pack"] >= 100 and n =~ ~r/\b(?:gatorade|powerade|energade|isotonic\w*|isotonica)\b/u and
        t =~ ~r/^(?:acqua|water|eau)\b/u and
        t =~
          ~r/sali minerali|cloruro di sodio|sodio cloruro|citrato (?:di sodio|trisodico)|sodio citrato/u and
          not (t =~ ~r/caffeina|taurina|guaran[àa]|alcool|alcol etilico|etanolo/ or
                   n =~ ~r/polvere|concentrat|diluire|gel\b/) ->
        [beverage: "bibita isotonica"]

      f["kcal"] <= 120 and f["fat"] < 4 and is_number(f["pack"]) and
        f["pack"] >= 100 and f["pack"] <= 3000 and
        t =~ ~r/^(?:acqua|water|eau|frutta|succo|purea|polpa)\b/u and
        t =~ @fruit and t =~ ~r/\b(?:succo|succhi|purea|puree|juice|jus)\b/u and
          not (t =~
                 ~r/aceto|vinaigre|vinegar|shrub|distillats|salsa|sale|peperon|luppolo|malto|alcool|alcol etilico|etanolo|caffeina|taurina|guaran[àa]/ or
                   n =~
                     ~r/sciroppo|diluire|concentrat|aromatizzante|gocce|condimento|integrator|energy|baby|preparato|estratto da/) ->
        if(t =~ ~r/^(?:frutta|succo|purea|polpa)/u,
          do: [fruit_juice: "succo di frutta"],
          else: [beverage: "bibita alla frutta"]
        )

      f["kcal"] <= 180 and f["fat"] < 2 and
        t =~ ~r/^(?:aceto|vinaigre|vinegar)\b/u and
        t =~ ~r/mosto|succo|zucchero|mostarda/u and
          not (t =~ ~r/olio|maionese|amido|gelific/) ->
        [vinegar: "condimento agrodolce"]

      f["kcal"] < 250 and n =~ ~r/\b(?:senape|mustard|senf)\b/u and
        t =~ ~r/semi di senape|mustard seeds|senfkörner/u and
          t =~ ~r/aceto|vinegar|essig/u ->
        [mustard: "senape"]

      f["kcal"] < 120 and n =~ ~r/\b(?:piri piri|piri-piri|tabasco)\b/u and
        t =~ ~r/peperoncino|chili/u and t =~ ~r/aceto|acido acetico|vinegar/u ->
        [spice: "peperoncino piccante"]

      f["kcal"] < 120 and
        Enum.any?(
          ~w(en:milk-substitutes en:plant-based-milk-alternatives en:plant-based-beverages en:nut-based-drinks en:walnut-based-drinks en:soy-based-drinks),
          &MapSet.member?(tags, &1)
        ) and
        t =~ ~r/^(?:acqua|water|wasser|eau)\b/u and
        t =~
          ~r/soia|soy|soja|avena|oat|riso|rice|mandorl|almond|nocciol|hazelnut|noci|noce|walnut|cocco|coconut|miglio|quinoa/u and
          not (n =~ ~r/diluire|concentrat|sciropp|polvere|isotonic|energy drink/) ->
        plant_drink_role(t <> " " <> n)

      f["kcal"] < 30 and n =~ ~r/\bbrodo\b/u and
        t =~ ~r/^acqua\b/u and t =~ ~r/verdure|carot|sedano|cipoll/u and
          not (n =~ ~r/preparat|granular|concentrat|dado|polvere/) ->
        [broth: "brodo vegetale"]

      f["kcal"] >= 700 and f["fat"] >= 85 and
        n =~ ~r/\b(?:condimento|olio aromatizzato)\b/u and
        t =~ ~r/olio (?:extra vergine|extravergine|d.oliva)|huile d.olive/u and
          t =~ ~r/tartufo|truffe|peperoncino|aroma|arôme|infuso/u ->
        [cold_oil: "olio aromatizzato"]

      f["kcal"] < 100 and f["fat"] < 4 and
        n =~ ~r/\b(?:coffee drink|bevanda (?:al|di) caff[eè])\b/u and
        t =~ ~r/^(?:acqua|water|eau)\b/u and t =~ ~r/caff[eè]|coffee/u and
          not (n =~ ~r/diluire|concentrat|polvere/) ->
        [beverage: "bevanda al caffè"]

      f["kcal"] >= 700 and f["fat"] >= 85 and
        t =~
          ~r/^(?:olio (?:extra vergine|extravergine|di oliva|di semi di (?:girasole|mais|arachidi)|di cocco vergine)|huile d.olive|extra virgin olive oil)\b/u and
          not (n =~ ~r/spray|aromatizz|tartufo|piccante/) ->
        [oil: "olio"]

      f["kcal"] < 120 and f["fat"] < 2 and
        not (n =~ ~r/^acqua minerale|^acqua naturale/) and
        t =~ ~r/^(?:acqua|water|eau|infuso)\b/u and
        t =~
          ~r/anidride carbonica|carbon dioxide|carbonated|acqua gassata|acqua frizzante|infuso di (?:t[eèé]|th[eèé])|estratto di (?:t[eèé]|th[eèé])|foglie di (?:tè|thé|the)/u and
          not (t =~
                 ~r/aceto|salsa di soia|luppolo|malto d.orzo|barley malt|hops|alcool|alcol etilico|etanolo|brodo|succo di pomodoro/ or
                   n =~
                     ~r/sciropp|estratto da|diluire|concentrat|birra|beer|energy drink|energizz|integrator|isotonic|digestiv/) ->
        [beverage: "bibita"]

      f["kcal"] < 160 and
        n =~ ~r/\b(?:bbq|barbecue|salsa piccante|chili sauce|chilli dip|chili dip)\b/u and
          t =~ ~r/pomodor|tomato|peperon|pepper|aceto|vinegar/u ->
        [dip: "salsa da accompagnamento"]

      f["kcal"] <= 120 and f["fat"] < 4 and t =~ @fruit and
        t =~ ~r/^(?:frutta|succo|purea|polpa|acqua|water|eau)\b/u and
        (n =~ @ready_liquid or category =~ ~r/succhi di frutta|spremute/ or "en:beverages" in tags) and
          not (t =~
                 ~r/aceto|salsa di soia|sale|peperon|luppolo|malto d.orzo|barley malt|hops|alcool|alcol etilico|etanolo/ or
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
          not (t =~ ~r/luppolo|malto d.orzo|barley malt|hops|alcool|alcol etilico|aceto/ or
                   n =~ ~r/sciropp|estratto da|diluire/) ->
        [beverage: "bibita"]

      true ->
        []
    end
  end

  # An oil percentage much larger than the listed fat points to a different
  # serving basis (usually drained). Without that basis use no as-sold portion.
  defp oil_basis_ok?(%{"weight_basis" => "drained"}, _), do: false

  defp oil_basis_ok?(f, text) do
    case Regex.run(
           ~r/\bolio (?:di semi di (?:girasole|mais)|d.oliva|extra vergine d.oliva|extravergine d.oliva)\s*(\d+(?:[.,]\d+)?)\s*%/u,
           text
         ) do
      [_, amount] ->
        {oil, ""} = Float.parse(String.replace(amount, ",", "."))
        f["fat"] >= oil - 3 and f["fat"] <= oil + 5

      _ ->
        f["fat"] >= 3
    end
  end

  defp only?(words, allowed), do: words != [] and Enum.all?(words, &(&1 in allowed))
  defp any?(words, choices), do: Enum.any?(words, &(&1 in choices))
end
