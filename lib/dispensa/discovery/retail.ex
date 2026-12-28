defmodule Dispensa.Discovery.Retail do
  @moduledoc "Public retailer evidence. Catalogue membership is independent of recipe availability."
  alias Dispensa.{Barcode, Stores}
  alias Dispensa.Discovery.{ArchiveRecovery, PublicProduct, Screen}

  @nonfood ~r/^(?:cura (?:casa|persona)|articoli per|giocattoli|elettronica|salute e benessere|animali|cancelleria|biglietti|infanzia|birra, vino|bevande \/ (?:vini|birre)|carne|pesce|formaggi e salumi)\b/iu
  @unsafe ~r/\b(?:in vaso(?: diam|$)|piantina|astice|scamorz\w*|bottarga|muggine|lardo|polpo|scampi|seppie|filetti di orata|platess[ae]|lepidopsetta|aquadell[ae]|atherina|platichthys|pleuronectes|pollock|pollack|sogliol[ae]|nasell[oi]|alici|aring[ah]\w*|capasanta|piovr[ae]|polipi|pescata|filetti di mare|insalata di mare|seppioline|sarde|tacchin[oa]|anatra|vongol[ae]|storione|pesce spada|scorfano|palombo|seabass|baccal[aà]|gallina|bresaol[ae]|parmesan|pecorini|grana padano|fontina|bel paese|toma|brie|robiola|taleggio|asiago dop|camembert|gorgonzola|caciotta|squacquerone|kefir di latte|provola|provolone|panna fresca|mascarpone|caciocavallo|mozzarelline|lattosier\w*|gelatine animali|lanolin|beeswax|glycerin|cetearyl|dimethicone|parfum|beauty|crocchette per|mangime|cibo per|pet food|per (?:gatti|cani)|composizione:|cosmetic\w*|detergent\w*|dentifric\w*|shampoo|bagnoschiuma|integrator\w*|deodorant\w*|lettiera|tovagliol\w*|profumatore|detersivo|giardinaggio|concime|pianta in vaso|bicchieri|pellicola trasparente|sacchetti|stuzzicadenti|carta forno|carbone per|candeline|stampi per|filtri per|colla di pesce|sego|tonnetto|baccal[aà]|molluschi|capesante|surimi|lattosio animale|lanolina|coppa suina|asina|cavall[oa]|caprin[oa]|ghee|pecora|bufalina|vitello|taleggio|pescatrice|pescato|salame|salmone|granchio|gamberetti|ragù di carne|grasso di palma e animali|rennet|schmalz|schwein\w*|pancetta|porchetta|guanciale|cotechino|speck|ragout di manzo|culatello|salmerino|palamita|aragosta|luganega|insetti|tarme della farina|cioccolato bianco al latte)\b/iu
  @plant ~r/\b(?:tahin[ia]?|soffritto|gelsi|finocchietto|ortica|sale marino|sale iodato|bicarbonato di sodio|arabica|robusta|edulcorant[ei]|anidride carbonica|acqua potabile|acqua minerale|liquirizia|barbabietole|bietola|cime di rapa|erbette|cuori di palma|champignon|germogli|zuccher[oi]|farin[ae]|semol[ae]|grano|frumento|fecola|lievito|t[eè]|caff[eè]|camomilla|riso|orzo|avena|mais|farro|segale|sorgo|quinoa|miglio|cereali|amido|cacao|vaniglia|nocciol[ae]|mandorl[ae]|pistacch[io]|noci|arachidi|anacardi|sesamo|semi|olive|aceto|patat[ae]|pomodor\w*|zucca|carot[ae]|zucchin[ae]|cipoll[ae]|cavol\w*|broccoli|spinaci|pisell[oi]|fagiol\w*|soia|tofu|ceci|lenticchie|lupini|verdure|ortaggi|funghi|carciofi|finocch\w*|lattug\w*|rucola|insalata|basilico|aglio|peper\w*|limon[ei]|frutta|mel[ae]|aranc\w*|pere|datteri|fragol\w*|albicocc\w*|melagran\w*|uva|ananas|pesc[ah]\w*|banana|cocco|mango|mirtill[oi]|lamponi|zenzero|curcuma|spezie|pepe|rosmarino|paprika|capperi|cetrioli|erbe|glucosio|sciroppo|malto|agave|gomma arabica|cannella|alga|alghe|alghe marine|seitan|tempeh|edamame|chia|fichi|prugne|cicoria|crusca|cannellini|nocciole|carrube|asparagi|porro|melanzane|sedano|cappuccio|radicchio|maltodestrina|eritritolo|stevia|sorbitolo|xilitolo|isomalto|yacon|zafferano|anice|menta|prezzemolo|bieta|water|wheat|rice|soy|oats|sugar)\b/iu
  @simple ~r/\b(?:anice semi|bietola|pak choi|broccoletti|bulgur|carciofo|cimette di rapa|cipolline|crauti|farro perlato|orzo perlato|finocchietto|fior di sale|funghi trifolati|peperoncini|maggiorana|dragoncello|dragon fruit|pitaya|paprica|pepe nero|cardamomo|erba cipollina|cumino|cumino in semi|semi di papavero|semi di girasole|semi di sesamo|peperoncino|barbabietola|pistacchio|indivia|litchi|pompelmo|fava|mela|melanzana|ceci|quinoa|farina 00|frutti di bosco|lenticchie|bietoline|cavoletti|patata|arachide|dattero|kiwi|platano|cipollott[oi]|peperoncini|coffee beans|infuso di|tisana di|vaniglia in bacche|bacche di vaniglia|peperone|meloni|friarielli|misticanza|lattughino|scarola|cipolla|finocchio|anacardio|crescione|rape|rapa|limone|piattoni|friggitelli|papaya|aneto|alloro|cumino|maggiorana|basilico|coriandolo|erba cipollina|zenzero|chiodi di garofano|bacche di ginepro|cardamomo|origano|sale rosa|ghiaccio alimentare|carciofi|barbabietol[ae]|sedano rapa|rapanelli|erbette|cime di rapa|pompelmi|fave|susine|ciliegie|nespole|pesche|cachi|kaki|mora|more|ribes|papaia|litchi|castagne|cavolini|cavolfiori|indivia|angurie|melone|albicocche|prugne|uva|biet[ae]|bietole|coste|porro|champignon|funghi porcini|pioppini|scalogno|catalogna|ananas|cicoria|spinacino|songino|sedano rapa|valeriana|insalatina|pompelmo|melagrana|prugne|anacardi|girasole decorticato|farina bianca|bicarbonato di sodio|aceto di vino|aceto balsamico|seitan|zucchero|eritritolo|olio (?:extra ?vergine|di (?:oliva|cocco|semi|girasole|arachidi|mais|riso|lino)|ev\b|evo\b)|aceto di mele|farina (?:tipo|0|di|integrale)|semola di grano|riso (?:basmati|roma|arborio|integrale|carnaroli|venere|vialone|originario|parboiled|jasmine|nero|rosso)|caff[eè]|sencha|tè (?:verde|nero)|camomilla|origano|timo|rosmarino|salvia|noce moscata|prezzemolo|zafferano|pepe|peperoncino|curry|cannella|curcuma|paprika|sale (?:marino|fino|grosso|iodato)|tofu|tempeh|semi di (?:chia|lino|canapa|zucca|sesamo|girasole)|fagioli|ceci|lenticchie|piselli|fagiolini|spinaci|mandorle|nocciole|noci|arachidi|pistacchi|anacardi|fichi|datteri|capperi|avocado|cavolfiore|asparagi|patat[ae]|mel[ae]|pere|banane|lamponi|fragole|mirtilli|pomodor\w*|limoni|lime|arance|clementine|mandarini|kiwi|mango|ananas|zucca|carote|melanzane|zucchine|lattuga|rucola|radicchio|finocchi|insalata|sedano|cipolle|aglio|broccoli|cavolo|porri|germogli|cetrioli|ravanelli|peperoni|acqua (?:naturale|minerale|frizzante))\b/iu
  @composite ~r/\b(?:sformat[oi]|orecchiette|tagliatelle|alle |agli |ai |borek|panetton\w*|form|pandor\w*|mochi|kefir|panzero\w*|gateau|pasqualina|insalata russa|insalata di mare|strudel|chicch[ea]|piadin\w*|sfogli\w*|cestin[oi] di|sfizios\w*|pralinat\w*|mozz\w*|frittat\w*|parmigiana|al forno|crocchett\w*|bombolon\w*|fagottin\w*|pizzett\w*|pizzaiola|pancake|panzerott\w*|tortell\w*|raviol\w*|frittell\w*|specialit[aà]|medaglion\w*|pasticcio|con |al |alla |ripien\w*|bis[cq]\w*|snack|barr\w*|crema|tort\w*|gelat\w*|dessert|cioccolat\w*|froll\w*|patatine|bevanda|succo|zuppa|insalatona|granola|muesli|pesto|sugo|salsa|risotto|dolce|farcit\w*|yogurt|pasta|pane|aroma|brioche|cornett\w*|croissant|fritt\w*|pizza|gnocchi|pasticc\w*|confettura|croccant\w*|caramell\w*|condimento|bocconcini|sorbetto|focaccia|chips|cremos\w*|cappuccino|macchiato|gusto|caffelatte|taralli|grissini|tartuf\w*|ciambell\w*|corn flakes|crostat\w*|polpett\w*|mix per|panin\w*)\b/iu

  # Internal codes remain scoped to the issuing retailer. Never manufacture a GTIN.
  def normalize(row) do
    row =
      row
      |> Dispensa.Discovery.RetailFacts.normalize()
      |> Dispensa.Discovery.RetailTitles.normalize()
      |> storage()
      |> Dispensa.Discovery.RetailOil.normalize_basis()

    # Salt is a separate component. Count only reported masses. Some labels
    # include fibre in carbohydrate, so it cannot safely be added here.
    declared = for k <- ~w(protein carbs fat salt), is_number(row[k]), do: row[k]

    row =
      if row["unit"] == "g" and is_nil(row["nutrition_issue"]) and Enum.sum(declared) > 105.05,
        do: Map.put(row, "nutrition_issue", "ambiguous"),
        else: row

    code =
      case row["barcode"] do
        n when is_integer(n) -> Integer.to_string(n)
        s when is_binary(s) -> String.trim(s)
        _ -> ""
      end

    case Barcode.normalize(code) do
      nil -> row |> Map.put("barcode", nil) |> Map.put_new("source_code", code)
      gtin -> Map.put(row, "barcode", gtin)
    end
  end

  # Frozen products can also have a shorter refrigerator limit after
  # thawing. Require the product description and freezer instructions.
  defp storage(%{"storage" => existing, "storage_text" => text} = row)
       when existing in ["unknown", "pantry"] and is_binary(text) do
    case Dispensa.Storage.retail_instruction(text) do
      nil ->
        frozen_storage(row)

      value ->
        Map.merge(row, %{
          "storage" => value,
          "storage_source" => row["source"],
          "storage_estimated" => false
        })
    end
  end

  defp storage(row), do: row

  defp frozen_storage(%{"storage" => "unknown", "storage_text" => text} = row) do
    if product_label(row) =~ ~r/\bsurgelat[oaie]\b/iu and
         text =~ ~r/\bnel congelatore\b|[-−]\s*18\s*°?\s*c\b/iu and
         not (text =~ ~r/non (?:riporre|conservare) nel congelatore|non congelare/iu) do
      Map.merge(row, %{
        "storage" => "frozen",
        "storage_source" => row["source"],
        "storage_estimated" => false
      })
    else
      row
    end
  end

  defp frozen_storage(row), do: row

  @claim ~r/\b(?:vegan(?:ok|[oaie])?|100\s*%\s*vegetal[ei]|plant[ -]based)\b/iu
  @flavour ~r/\b(?:gusto (?:di )?(?:prosciutto(?: cotto| crudo)?|bresaola|pollo|manzo|bacon)|alternativ[ae] (?:vegetal[ei] )?(?:alla carne|ai salumi)|senza latticini|cheddar flavou?r(?:ed)?)\b/iu
  defp plant_style?(row, name, panel) do
    alternative = ~r/\b(?:salsicce vegetali|alternativa vegetale (?:allo yogurt|alla carne))\b/iu

    plant_base =
      name =~ ~r/\b(?:végétal|preparazione alimentare vegetale|a base di glutine di frumento)\b/iu

    dairy_style =
      name =~ ~r/\b(?:specialità|alternativa|preparazione) vegetale\b/iu and
        name =~ ~r/\bmascarpone\b/iu and
        panel =~ ~r/^bevanda (?:alla |di )(?:mandorla|soia|avena)\b/iu

    if (((name =~ @claim or plant_base) and name =~ @flavour) or name =~ alternative or
          dairy_style) and
         (panel =~ @plant or
            panel =~ ~r/\b(?:glutine di frumento|proteine di (?:soia|pisello)|semi di soia)\b/iu) and
         not (name =~ ~r/\b(?:non|not|no) vegan/iu) and not ArchiveRecovery.animal?(panel) do
      clean =
        for k <- ~w(name sales_name),
            into: row,
            do:
              {k,
               (row[k] || "")
               |> String.replace(@flavour, "vegetale")
               |> String.replace(alternative, "vegetale")
               |> then(fn text ->
                 if dairy_style,
                   do: String.replace(text, ~r/\bmascarpone\b/iu, "vegetale"),
                   else: text
               end)}

      reasons = PublicProduct.assess_retail(clean).reasons

      not Enum.any?(reasons, &(&1 in [:animal, :identity, :protected, :destination, :alcohol])) and
        not (clean["name"] <> " " <> clean["sales_name"] =~ @unsafe)
    else
      false
    end
  end

  defp compatible_sale?(row, panel) do
    sale = row["sales_name"] || ""
    title = row["name"] || ""

    (title =~ ~r/\btortiglion[ei]\b/iu and sale =~ ~r/\bsemola\b/iu and panel =~ ~r/\bsemola\b/iu) or
      (title =~ ~r/\b(?:peperoni|carote)\b/iu and
         sale =~ ~r/^(?:calibro|cat(?:egoria)?|carote)\b/iu and
         panel =~ ~r/^(?:calibro|provenienza|carote|$)/iu) or
      (title =~ ~r/\bbulgur\b/iu and sale =~ ~r/^grano duro\b/iu and
         panel =~ ~r/^(?:grano|frumento|$)/iu)
  end

  defp retail_staple?(row, name, panel) do
    empty =
      String.trim(ArchiveRecovery.without_traces(panel)) in ["", "Vedere etichetta"] or
        panel =~ ~r/^Stili di vita; (?:Kosher|Adatto ai vegani)/iu

    sale = row["sales_name"] || ""
    title = row["name"] || ""

    plain =
      title
      |> String.downcase()
      |> String.replace(~r/^cucina\s+/u, "")
      |> then(fn n ->
        brand = String.downcase(row["brand"] || "")

        if brand != "" and String.starts_with?(n, [brand <> " ", brand <> ", "]),
          do: String.replace_prefix(n, brand, ""),
          else: n
      end)
      |> String.replace(~r/^, [^,]+? (?=lenticchi[ae] di castelluccio)/u, "")
      |> String.trim()
      |> String.replace(
        ~r/^(?:(?:naturama|natura matura|bio|top|smart|il benessere|i cereali)\s+)+/u,
        ""
      )
      |> String.replace(~r/\s+\d+(?:[.,]\d+)?\s*(?:kg|g|ml|l)$/u, "")
      |> String.replace(~r/ confezionati[l1] kg$/u, " confezionati")
      |> String.trim()

    cond do
      row["dataset"] not in ~w(carrefour tigros esselunga eurospin fresh) ->
        false

      empty and
        sale =~
          ~r/^olio extra ?vergine di oliva\.? olio d['’]oliva di categoria superiore ottenuto direttamente dalle olive e unicamente mediante procedimenti meccanici\b/iu and
        title =~ ~r/\bolio extra ?vergine di oliva\b/iu and
          not (String.replace(title, ~r/\bolio dolce\b/iu, "olio") =~ @composite) ->
        true

      name =~
          ~r/\b(?:integratore|crema di caffè|cappuccino|macchiato|latte|cioccolat\w*|ginseng|bevanda|aromatizzat\w*|caramello|solubile|detersivo|alimento a fini medici|iposodico)\b/iu ->
        false

      empty and sale =~ ~r/^macinato per moka$/iu and
          (row["category"] || "") =~ ~r/caff[eè]'? macinato$/iu ->
        true

      empty and sale =~ ~r/^riso varietà \(vedi lettera riportata dopo il lotto\)/iu and
        (row["category"] || "") =~ ~r/(?:^|\/ )riso$/iu and
          title =~ ~r/^(?:riso|risotti) \p{L}+$/iu ->
        true

      empty and title =~ ~r/^sushi rice$/iu and sale =~ ~r/\briso originario\b/iu ->
        true

      empty and title =~ ~r/^pizzoccheri(?: di \p{L}+)?$/iu and
          (row["category"] || "") =~ ~r/\bpasta\s*\/\s*pasta (?:speciale|secca)$/iu ->
        true

      empty and title =~ ~r/^(?:mix|tris) (?:vapore|grigliat[ao])$/iu and
          (row["category"] || "") =~
            ~r/\bverdura\s*\/\s*verdure cotte e pronte da cuocere\s*\/\s*precotti$/iu ->
        true

      empty and title =~ ~r/^lievito madre(?: panificazione)?$/iu and
          (row["category"] || "") =~ ~r/lievito e vanillina$/iu ->
        true

      empty and
          (title =~
             ~r/^(?:amido di mais|acqua (?:lievemente )?frizzante|vaniglia in bacca|succo mirtillo)$/iu or
             plain =~
               ~r/^(?:vaniglia \d+ bacc(?:a|he)|verdure miste biologiche cassetta)$/u or
             sale =~ ~r/^(?:orzo tostato macinato|cipolla ramata di milano)$/iu) ->
        true

      empty and title =~ ~r/\bvanillina\b/iu and sale =~ ~r/^aroma (?:in polvere )?per dolci\b/iu ->
        true

      empty and
          title =~
            ~r/^(?:(?:cucina )?[\p{L}]+ )?(?:cavolfiori|carotine|broccoletti) cott[ie] al vapore$/iu ->
        true

      empty and
          title =~
            ~r/^(?:carciofi con gambo|cocco essiccato|olive riviera denocciolate olio|olive taggiasche rond asciutte|anacardi tostati al naturale|(?:\p{L}+ )?anacardi tostati al naturale \d+ g)$/iu ->
        true

      empty and (row["category"] || "") =~ ~r/\/ capsule compatibili\b/iu and
          title =~ ~r/^(?:caff[eè]'? |espresso |capsule napoli forte$|oro di napoli caps )/iu ->
        true

      empty and sale =~ ~r/^miscela di caffè decaffeinato, tostato e macinato/iu ->
        true

      empty and (row["category"] || "") =~ ~r/\/ (?:riso|pasta)$/iu and
          title =~ ~r/^(?:arborio cello|orecchiette|ziti n\.\d+)$/iu ->
        true

      empty and sale =~ ~r/^nova$/iu and (row["category"] || "") =~ ~r/\/ clementine\b/iu ->
        true

      empty and
          plain =~
            ~r/^(?:olive (?:verdi|nere)(?: giganti)? denocc(?:iolate)?(?: giganti)?|bacche (?:rosa intere|di alkekengi)|spremuta arancia rossa|succo (?:mela|di limone)|100% olio di sesamo biologico|s\. andrea riso di baraggia biellese e vercellese dop)$/u ->
        true

      empty and sale =~ ~r/^(?:orzo precotto|farro precotto|tè bianco)$/iu and
          title =~ ~r/\b(?:orzo|farro|tè bianco)\b/iu ->
        true

      (empty or
         (String.starts_with?(String.downcase(row["category"] || ""), "frutta e verdura") and
            panel =~ ~r/^(?:\.|valerianella|(?:origine|calibro):[ \p{L}\d.,:\/-]+)$/iu)) and
          plain =~
            ~r/^(?:bananito|tacle|litchees|litchis|kumquat|cranberry|cramberry|passion fruit|pleurotus ostreatus|menta|melannurca campana igp|pompelmi rossi|aromi misti|cavoli verdi romaneschi|clementine con foglia|cuore di scarola|datteri senza nocciolo|finocchi puliti|mais popcorn|mais tostato salato|mela con cannella disidratata|mirtilli|misto di frutta secca sgusciata|peperoncino dolce verde|pomelo giallo|pomodoro camone|pomodoro costoluto insalataro|porri|songino|verze|zucchine verdi|ginger|datterini|cetriolo lungo|verdure miste|menta foglie|ginepro bacche|sesamo semi|zucchina grigliata|carciofo a spicchi al vapore|olio di sansa|olio evo 100% italiano|tahin chiaro sesamo bio|pepe nero brasile dolce|lievito fresco)(?: via aerea| biologic[oaie]| confezionat[oaie]| vasetto| mini pet)*$/u ->
        true

      empty and title =~ ~r/\briso\b/iu and
        (sale =~ ~r/^(?:denominazione legale: [a-z] - )?(?:riso\b|miscela di risi\b)/iu or
           plain =~
             ~r/^(?:riso (?:lungo b|per sushi|thay aromatico))$/iu) and
          not (name =~
                   ~r/\b(?:preparato|aromatizzat\w*|pronto|condit\w*|zuppa|sugo|verdure|crema|brodo|con(?! rosso e nero)|agli|alla|al|latte)\b/iu) ->
        true

      empty and sale =~ ~r/^(?:succo|spremuta) di (?:pompelmo|limone|arancia|ananas)\b/iu and
          title =~ ~r/100%|spremuta|succo di limone/iu ->
        true

      sale =~ ~r/^(?:aglio|cipolla) essiccat/iu and
          panel =~ ~r/^contiene naturalmente anidride solforosa\.?$/iu ->
        true

      empty and title =~ ~r/\b(?:caff[eè]|coffee)\b/iu and
        title =~ ~r/\b(?:capsule|cialde|coffee beans|miscela|macinato|arabica)\b/iu and
          not (name =~
                   ~r/\b(?:vaniglia|nocciola|mocaccino|dolcificat\w*|preparato|tiramisu|biscott\w*)\b/iu) ->
        true

      empty and
        title =~
          ~r/\b(?:mafalde|penne|paccheri|calamarata|trofie|rigatoni|spaghetti|fusilli|ditalini|linguine|farfalle|maccheroni|tortiglioni)\b/iu and
        (row["category"] || "") =~
          ~r/\/ pasta (?:fresca di semola|di semola|integrale e speciale|secca|di grano duro)$/iu and
          not (name =~ ~r/\b(?:all[ae]|con|ripien\w*|uov\w*|condit\w*|sugo)\b/iu) ->
        true

      empty and
          plain =~
            ~r/^(?:agaricus bisporus(?: bianco)?(?: affettato)?|lenticchi[ae] di castelluccio(?: di norcia)?(?: igp)?|avena decorticata|soia edamame(?: in baccello)?|pisellini primizia|piselli fini(?: dolce italia)?|carote|carotine|mais per pop corn|puntarelle|anice stellato|paprika dolce|radice di liquirizia)(?: bio| confezionat[oaie]| surgelat[oaie]| vasetto)*$/u ->
        true

      sale =~
        ~r/\bcaff[eè]\s+(?:(?:decaffeinato|pregiati|biologico|naturale)\s+)?(?:torrefatt\w*|tostat\w*|arabica|macinat\w*|in grani)/iu and
          empty ->
        true

      name =~ ~r/\baceto di vino\b/iu and panel =~ ~r/^vino\b/iu ->
        true

      title =~ ~r/\bsale (?:fin\w*|marino|iodato|integrale|rosa|grosso|nero)\b/iu and
          (empty or panel =~ ~r/^(?:sale|salgemma|fiocchi di sale)\b/iu) ->
        true

      empty and sale =~ ~r/^pasta di semola (?:integrale )?di grano duro\b/iu and
          not (name =~ ~r/ripien|condit|farcit|sugo/iu) ->
        true

      title =~ ~r/\bmelograno\b/iu and panel =~ ~r/^calibro/iu ->
        true

      empty and
        title =~
          ~r/^(?:farina (?:gialla|grano|multicereali|sen\.cappelli)|melograno|noce di cocco|patate (?:per frittura|pasta gialla|mini rosse)|prugne con nocciolo|cetriolo|cetrioli snack|carote baby|carota|insalatina tagliata|spinacino baby)\b/iu and
          not (title =~ ~r/biscott|dolci|preparat|cioccolat|mix per|ripien|crema|farcit/iu) ->
        true

      true ->
        false
    end
  end

  # Alternatives are often shelved with the foods they replace. Require the
  # actual composition as well as the plant description, never the aisle alone.
  defp excluded_aisle?(category, name, panel) do
    category =~ @nonfood and
      not (category =~ ~r/^(?:formaggi e salumi|carne|pesce)\b/iu and
             name =~
               ~r/\b(?:specialità|preparazione(?: alimentare)?|alternativa|prodotto) vegetal[ei]\b/iu and
             ArchiveRecovery.without_traces(panel) =~
               ~r/\b(?:soia|mandorl[ae]|anacardi|avena|pisell[oi]|cocco|seitan|tofu)\b/iu)
  end

  # A complete retailer panel may contain words outside the generic vocabulary.
  # Require two independent signals: the culinary engine's classification
  # (including all its barriers) and a matching product denomination.
  @forms %{
    lupini: ~r/^lupini\b/iu,
    legume: ~r/\b(?:ceci|cannellini|fagioli|borlotti|pisell\w*|lenticchi[ae]|mix di legumi)\b/iu,
    corn: ~r/\bmais\b/iu,
    pickled:
      ~r/\b(?:cetriol\w*|cipoll\w*|giardiniera|antipasto di verdure|peperoni|fungh\w*|champignon\w*|carciof\w*|condiriso|lampascioni)\b/iu,
    seasoned_vegetable:
      ~r/\b(?:caponata|carciof\w*|funghi|champignon\w*|melanzane|peperoni|verdure|cipolle)\b/iu,
    sundried_tomato: ~r/\bpomodor\w* (?:secch|essiccat)/iu,
    capers: ~r/\bcapperi\b/iu,
    fruit: ~r/\b(?:macedonia|albicocche allo sciroppo)\b/iu,
    puree: ~r/\b(?:purea|polpa|frullato|mousse) (?:di )?(?:frutta|mela|mele|pera|pere)\b/iu,
    patty: ~r/\b(?:(?:mini|crock|ham)?burger|cotolett[ae]|cordon bleu)\b/iu,
    mayo: ~r/\bmaionese vegetale\b/iu,
    sandwich_slice: ~r/\bfette vegetali\b/iu,
    bun: ~r/\b(?:pane|panini) per (?:ham)?burger\b/iu,
    stewed_legume: ~r/\bfagioli\b.*\b(?:messicana|stufati|in umido)\b/iu,
    choc_drink: ~r/\bbevanda (?:proteica )?(?:alla|di) soia\b.*\bcacao\b/iu,
    dry_soup: ~r/^misto di (?:legumi e cereali|cereali e legumi)\b/iu,
    warm_grain: ~r/\b(?:cereali|riso|orzo|farro|bulgur|cous ?cous)\b/iu,
    dry_grain: ~r/\b(?:farro (?:integrale|perlato)|mix (?:di |5 )?cereali)\b/iu,
    dry_beans: ~r/\b(?:fagioli|ceci|lenticchi[ae])\b/iu,
    frozen_vegetable:
      ~r/\b(?:verdure|ortaggi|pisell\w*|broccoli|zucchine|asparagi|fagiolini|carciofi|cavolfiore|spinaci|melanzane)\b/iu,
    frozen_spinach: ~r/\bspinaci\b/iu,
    frozen_mushrooms: ~r/\b(?:funghi|porcini)\b/iu,
    dried_mushrooms: ~r/\b(?:funghi|porcini)\b/iu,
    soup_mix: ~r/\b(?:minestrone|zuppa|passato di verdur\w*|pasta e ceci)\b/iu,
    oven_potatoes: ~r/\b(?:patat\w*|r[oö]sti)\b/iu,
    savory_nuts: ~r/\b(?:anacardi|pistacchi|arachidi|macadamia|frutta sgusciata)\b/iu,
    pizza_base: ~r/\b(?:pinsa|base per pizza|basi per pizza)\b/iu,
    flatbread: ~r/\b(?:focacc(?:ia|e|in[ae])|pita|naan)\b/iu,
    pizza_dough: ~r/\b(?:impasto|pasta|base) (?:per |da )?(?:pizza|focaccia)\b/iu,
    crumbs: ~r/\bpan ?grattato\b/iu,
    pesto: ~r/\bpesto\b/iu,
    savory_spread: ~r/\b(?:pat[eèé]|spalmabile|crema di olive)\b/iu,
    soy_sauce: ~r/\b(?:salsa di soia|soy sauce|tamari)\b/iu,
    tahini: ~r/\b(?:tahin[ia]?|crema di sesamo)\b/iu,
    cooking_cream: ~r/\b(?:cucina|crema vegetale|panna vegetale)\b/iu,
    choc_cakes: ~r/\b(?:gallette|cialde)\b/iu,
    tempeh: ~r/\btempeh\b/iu,
    tofu: ~r/\btofu\b/iu,
    cocoa: ~r/\bcacao (?:amaro|magro|in polvere)\b/iu,
    flakes: ~r/\bfiocchi (?:d['’]|di )(?:avena|farro|riso)\b/iu,
    cakes: ~r/\bgallette\b/iu,
    crackers:
      ~r/\b(?:crackers?|grissini|taralli|crostini|schiacciatine|lingue di pane|pane bruschettato|pane guttiau)\b/iu,
    cookies: ~r/\b(?:biscott[oi]|frollini|cookies|biscuit[si]?)\b/iu,
    bread:
      ~r/\b(?:pane|pan bauletto|panini|panino|pagnotta|pagnotte|tramezzini|pan carré|pancarr[eè])\b/iu,
    rusks: ~r/\bfette (?:tostate|biscottate)\b/iu,
    wrap: ~r/\b(?:piadin[ae]|wraps?|tortillas?)\b/iu,
    cereal:
      ~r/\b(?:m[uü]esli|müsli|granola|corn ?flakes|cereali da colazione|farro soffiato|riso soffiato)\b/iu,
    bar: ~r/\b(?:barrett[ae]|bars?)\b/iu,
    ketchup: ~r/\bketchup\b/iu,
    mustard: ~r/^(?:senape|mostarda di senape)\b/iu,
    dip:
      ~r/\b(?:guacamole|barbecue|bbq|maionese|salsa messicana|salsa (?:alla |di )?tahin[ia]?|salsa (?:hot )?dip|taco salsa|salsa verde|salsa thai|sweet chilli sauce)\b/iu,
    hummus: ~r/\bhummus\b/iu,
    jam: ~r/\b(?:confettura|marmellata)\b/iu,
    drink:
      ~r/\b(?:bevanda|drink|latte) (?:vegetale|a base di|di|all['’]|all[ae]|al |con (?:cocco|riso|avena)|avena|so[yi]a|riso)|\b(?:soia|avena|mandorla|riso|cocco) drink\b/iu,
    beverage:
      ~r/\b(?:bibita|cola|limonata|aranciata|gassosa|tonica|th?[eè] (?:al|alla)|bevanda (?:analcolica|gassata|isotonica|reintegratore di sali minerali))\b/iu,
    fruit_juice: ~r/\b(?:succo|spremuta|nettare|smoothie|frullato|estratto di frutta)\b/iu,
    yogurt:
      ~r/\b(?:yogurt|specialità fermentata|preparazione fermentata|prodotto fermentato|yosoi)\b/iu,
    ice_cream: ~r/\b(?:gelato|sorbetto|ghiacciolo)\b/iu,
    plant_dessert: ~r/\b(?:mousse|budino|dessert)\b/iu,
    sweet_spread: ~r/\bcrema (?:spalmabile|di nocciole|di mandorle|di pistacchi|gianduia)\b/iu,
    chocolate:
      ~r/\b(?:cioccolato (?:extra ?)?fondente|tavoletta (?:di cioccolato|fondente)|praline|gocce di cioccolato)\b/iu,
    chips: ~r/\b(?:chips|patatine|snack (?:di|a base di))\b/iu,
    candy: ~r/\b(?:caramell[ae]|gel[eé]e)\b/iu,
    olives: ~r/\bolive\b/iu,
    oil: ~r/\bolio (?:extra ?vergine|di (?:semi|oliva)|d['’]oliva|evo)\b/iu,
    vinegar: ~r/\baceto\b/iu,
    sauce: ~r/\b(?:polpa|passata|pomodori pelati|datterini|pomodorini)\b/iu,
    ready_sauce: ~r/\b(?:sugo|rag[uù]|salsa pronta|salsa di pomodoro)\b/iu,
    stock_cube: ~r/\b(?:dado|dadi|brodo granulare|granulare vegetale)\b/iu,
    gnocchi: ~r/\b(?:gnocchi|gnocchetti|chicche)\b/iu,
    pasta:
      ~r/\b(?:spaghetti|penne|fusilli|rigatoni|paccheri|linguine|farfalle|pasta di semola)\b/iu,
    fresh_pasta: ~r/\b(?:trofie|strozzapreti|orecchiette|cavatelli|pasta fresca)\b/iu,
    ready_soup: ~r/\b(?:vellutata|zuppa|minestrone|passato di verdure)\b/iu,
    salad:
      ~r/\b(?:insalat[ae]|misticanza|rucola|lattuga|songino|lattughino|radicchio|valeriana)\b/iu,
    dried_fruit:
      ~r/\b(?:datteri|prugne secche|albicocche (?:secche|denocciolate|essiccate)|cranberry|mango essiccato|uvetta|frutta essiccata)\b/iu,
    seeds: ~r/\bsemi (?:di|misti)\b/iu,
    trail_mix:
      ~r/\b(?:(?:mix|misto|miscela|assortimento) (?:di )?frutta (?:secca|sgusciata|a guscio)|frutta secca (?:mista|(?:fitness |vitamina )?mix))\b/iu,
    nuts:
      ~r/\b(?:mandorle|nocciole|arachidi|pistacchi|anacardi|noci) (?:tostat[ei]|sgusciat[ei]|pelat[ei]|a scaglie|crud[ei])\b/iu
  }

  @not_ready ~r/\b(?:preparato|preparazione in polvere|miscela per|kit|da preparare|da diluire|in polvere|liofilizzat\w*|sostitutiv[oi]|sostituto di un pasto|parzialmente cott\w*|infanzia|svezzamento|mesi|spray|frittura|friggere|integratore|insaporitore)\b/iu

  def classify(row, decision) do
    current = classify_form(row, decision)

    case retry_declared(row, current) do
      %{stage: :classified, food: food} = result ->
        %{result | food: Dispensa.Discovery.RetailPacks.prepare(food, row)}

      result ->
        result
    end
  end

  defp retry_declared(_, %{stage: :classified} = current), do: current

  defp retry_declared(row, current) do
    with true <-
           row["manual_only"] != true and
             (row["estimated"] != true or row["unit_inferred"] == true) and
             is_nil(row["panel_source"]) and is_nil(row["vegan_source"]),
         {role, _} <- Dispensa.Discovery.RetailReference.declared(row),
         trial = Map.put(row, "retail_declared", true),
         %{stage: :classified, attempted: [candidate | _]} = decision <-
           PublicProduct.assess_retail(trial),
         true <-
           role == candidate or
             (role == :cook_veg and
                candidate in [
                  :frozen_vegetable,
                  :frozen_mushrooms,
                  :frozen_spinach,
                  :fresh_vegetable
                ]) do
      decision
    else
      _ -> current
    end
  end

  # The label refers to 100 g after draining. The mass of the closed
  # package says nothing about how many edible portions it contains.
  @drained_forms ~w(legume olives corn pickled fruit capers sundried_tomato seasoned_vegetable)a
  defp classify_form(%{"unit" => "g", "nutrition_issue" => "drained_basis"} = row, decision) do
    with true <- decision.reasons in [[:nutrition], [:ingredients, :nutrition]],
         true <- Screen.valid_macros?(row) and plausible_table?(row),
         true <- evidence(row, decision) in [:panel, :claim],
         true <- is_nil(row["panel_source"]) and is_nil(row["vegan_source"]),
         cleared =
           Map.merge(row, %{
             "pack" => nil,
             "nutrition_issue" => nil,
             "weight_basis" => "drained",
             "nutrition_note" =>
               "Valori per 100 g di prodotto sgocciolato. Pesa dopo aver scolato. Resa della confezione sconosciuta."
           }),
         %{stage: :classified, attempted: [role | _]} = trial <-
           classify_form(cleared, PublicProduct.assess_retail(cleared)),
         true <- role in @drained_forms and supported?(role, product_label(row), cleared) do
      trial
    else
      _ -> decision
    end
  end

  defp classify_form(row, %{stage: :review, reasons: [:ingredients]} = decision) do
    panel = ArchiveRecovery.without_traces(row["ingredients"] || "")
    label = product_label(row)

    if is_binary(row["sales_name"] || "") and is_binary(row["allergens"] || "") and
         decision.food["evidence"] != "single" and
         ready_form?(label) and panel =~ @plant and
         not (panel =~ ~r/\b(?:cointreau|whisk[e]?y|liquore|vodka|brandy|rum)\b/iu) and
         is_nil(row["panel_source"]) and is_nil(row["vegan_source"]) and
         evidence(row, decision) in [:panel, :claim] and
         plausible_table?(row) do
      trial =
        decision.food
        |> Map.merge(%{"archive" => true, "public_label" => true})
        |> Dispensa.MenuForms.decision()

      case trial do
        %{stage: :classified, attempted: [role | _]} ->
          if supported?(role, label, row), do: trial, else: decision

        _ ->
          decision
      end
    else
      decision
    end
  end

  defp classify_form(_, decision), do: decision

  # Reject inconsistent panels for this second pass. The masses of the
  # declared, disjoint components cannot exceed the reference weight.
  defp plausible_table?(row) do
    grams = for field <- ~w(protein carbs fat fiber salt), is_number(row[field]), do: row[field]
    energy = 4 * (row["protein"] + row["carbs"]) + 9 * row["fat"]

    (row["unit"] != "g" or Enum.sum(grams) <= 104) and
      (energy - row["kcal"] <= max(20, row["kcal"] * 0.15) or
         Dispensa.MenuForms.polyol_candy?(row))
  end

  defp product_label(row), do: (row["name"] || "") <> " " <> (row["sales_name"] || "")

  defp ready_form?(label) do
    label
    |> String.replace(~r/\bpreparato (?:granulare )?per brodo\b/iu, "brodo")
    |> String.replace(~r/\bcacao (?:amaro )?in polvere\b/iu, "cacao")
    |> then(&(not (&1 =~ @not_ready)))
  end

  defp supported?(role, label, row) do
    panel = ArchiveRecovery.without_traces(row["ingredients"] || "")

    confirmed =
      Keyword.has_key?(Dispensa.Discovery.RetailFacts.form(row), role) or
        (role in [:noodle_soup, :pasta_soup, :savory_seeds] and
           Keyword.has_key?(Dispensa.Culinary.Label.independent(row), role))

    unsupported =
      case role do
        :lupini ->
          not (panel =~ ~r/^lupini precotti\b.*\bacqua\b/iu)

        :legume ->
          label =~ ~r/zupp|minestr|farina|sugo|crema|pasta|burger|hummus/iu or
            not (row["weight_basis"] == "drained" or panel =~ ~r/\bacqua\b/iu or
                   label =~ ~r/al vapore|lessat/iu)

        r when r in [:pickled, :seasoned_vegetable, :corn, :capers, :sundried_tomato] ->
          preserve =
            row["weight_basis"] == "drained" or panel =~ ~r/\b(?:aceto|olio|salamoia)\b/iu or
              (label =~ ~r/\bal naturale\b/iu and panel =~ ~r/\bacqua\b/iu and
                 panel =~ ~r/\bsale\b/iu and panel =~ ~r/^(?:funghi|carciof\w*|peperoni)\b/iu)

          label =~ ~r/pat[eèé]\b|salsa|pasta di|gyoza|crema|bevanda|ripien|panat|snack/iu or
            (r == :seasoned_vegetable and panel =~ ~r/^acqua[,;]\s*ortaggi\b/iu) or
            not (preserve or (r != :seasoned_vegetable and panel =~ ~r/\bacqua\b/iu))

        :fruit ->
          not (label =~ ~r/sciroppo|sciroppat|al succo|in succo/iu or
                 row["weight_basis"] == "drained")

        :patty ->
          label =~ ~r/\b(?:pane|panini|buns?|salsa|sauce|ketchup|crocchette)\b/iu or
            (panel =~ ~r/^farina/iu and
               not (panel =~ ~r/^farina di soia ristrutturata e reidratata\b/iu)) or
            not (panel =~
                   ~r/\b(?:soia|pisell\w*|seitan|glutine|spinaci|verdure|melanzane|lenticchie|ceci|broccoli|fagiol\w*)\b/iu)

        :dry_soup ->
          row["kcal"] < 270 or panel =~ ~r/\bacqua\b|precott/iu or
            not ((row["description"] || "") =~ ~r/\bsecch[ie]\b/iu) or
            not (panel =~ ~r/\b(?:fagioli|ceci|lenticchie)\b/iu)

        :warm_grain ->
          not (label =~ ~r/\b(?:pront[oaie]|cotto|al vapore|lunchbox)\b/iu) or
            label =~ ~r/yogurt|yosoi|rapid|bevanda/iu

        r when r in [:dry_beans, :dry_grain] ->
          label =~ ~r/farina|pront|vapore|cott|zuppa|scatola|mix per/iu or
            row["kcal"] < 270 or panel =~ ~r/\bacqua\b/iu

        :oven_potatoes ->
          row["storage"] != "frozen" or not (panel =~ ~r/^\s*patat[ae]\b/iu)

        r when r in [:frozen_vegetable, :frozen_spinach, :frozen_mushrooms, :soup_mix] ->
          row["storage"] != "frozen" or
            label =~ ~r/panat|pastella|fritt|pizzata|lasagn|cremos[ae]|vellutat[ae]/iu

        :dried_mushrooms ->
          not (label =~ ~r/secchi|essiccat/iu)

        r when r in [:pizza_base, :flatbread] ->
          row["storage"] == "frozen" or
            label =~
              ~r/impasto|da lievitare|farcit|ripien|bas[ei] per focacc|farin[ae] per|da cuocere/iu

        :pesto ->
          label =~ ~r/gnocchi|pasta al|lasagn|focaccia/iu

        :savory_nuts when confirmed ->
          false

        :savory_nuts ->
          label =~ ~r/ricopert|caramell|cioccolat|croccantin|bruschetta|confetti/iu or
            (panel =~ ~r/in guscio|con guscio/iu and
               not (panel =~ ~r/^pistacchi[oi]? in guscio\b/iu))

        :trail_mix when confirmed ->
          false

        r when r in [:trail_mix, :dried_fruit] ->
          label =~
            ~r/ricopert|caramell|cioccolat|croccantin|in guscio|con guscio|bruschetta|confetti/iu or
            panel =~ ~r/in guscio|con guscio/iu

        :chips ->
          row["storage"] == "frozen" or
            label =~ ~r/air[- ]?fr|surgel|da forno|da cuocere|chewy|caramell/iu or
            row["ingredients"] =~ ~r/^(?:sciroppo|zucchero)/iu

        :bread ->
          row["storage"] == "frozen" or label =~ ~r/da cuocere|da infornare/iu

        :cookies ->
          label =~ ~r/porridge|fette biscottate|gusto cookies/iu

        :ice_cream ->
          row["storage"] == "fridge" or label =~ ~r/sorbetto fresco/iu

        :nuts ->
          label =~ ~r/ricopert|aromatizzat|\bconfett[io]\b/iu or
            (row["ingredients"] =~ ~r/in guscio/iu and
               not (panel =~ ~r/^arachidi in guscio tostate\.?$/iu))

        :plant_dessert ->
          label =~ ~r/mousse (?:di )?(?:mela|frutta)/iu

        :wrap ->
          label =~ ~r/spicchi/iu

        :ready_soup ->
          row["storage"] == "frozen" or label =~ ~r/istantane|passata|datterin|secch|disidratat/iu

        :gnocchi ->
          not Regex.match?(~r/\bpatat[ae]\b/iu, row["ingredients"])

        :olives ->
          label =~ ~r/\b(?:pat[eé]|crema|salsa|sugo|pane|taralli|cracker|olio di olive)\b/iu

        :seeds ->
          label =~ ~r/filoncin|pane|crack|grissin|fette|barrett|crema|olio|biscott|lingue/iu or
            row["ingredients"] =~ ~r/^farina/iu

        :drink ->
          label =~ ~r/fermentat|yogurt|dessert|budino|gelato|cappuccino/iu

        :bar ->
          label =~ ~r/cioccolato in barretta/iu

        :fruit_juice ->
          label =~ ~r/sciroppo|gelato|caramell|biscott|confettura/iu

        :jam ->
          label =~ ~r/cipoll|peperonc|biscott|crostat|tort[ae]/iu

        :chocolate when confirmed ->
          false

        :chocolate ->
          label =~
            ~r/biscott|cereal|muesli|barrett|frutta secca|granola|cracker|crema|gelato|ciald|croccantin|dessert|cointreau|filetti/iu

        :stock_cube ->
          label =~ ~r/pronto|liquido/iu

        _ ->
          false
      end

    not unsupported and
      (role in [:ready_soup, :patty, :soup_mix, :warm_grain, :bake_bread, :lupini] or
         not (label =~ ~r/\bprecott\w*/iu)) and
      (confirmed or (is_struct(@forms[role], Regex) and label =~ @forms[role]))
  end

  # A retailer sometimes repeats the title in the ingredient field.
  # For a composite this provides no information about its composition.
  defp repeated_title?(name, panel) do
    text = panel |> String.trim() |> String.trim_trailing(".") |> String.downcase()

    text =~
      ~r/^(?:maionese|salsa|pesto|burger|lasagne|piadina|zuppa|vellutata|croissant|gelato|torta)\b/u and
      not (text =~ ~r/[,;:%\d]/u) and String.contains?(String.downcase(name), text)
  end

  def evidence(row, d) do
    name = (row["name"] || "") <> " " <> (row["sales_name"] || "")
    category = row["category"] || ""
    panel = row["ingredients"] || ""
    style = plant_style?(row, name, panel)
    excluded = Dispensa.Discovery.RetailFacts.excluded(row)

    cond do
      row["personal"] || row["receipt_confirmation"] || row["manual_only"] ->
        :protected

      (row["store"] not in Stores.retailers() and row["store"] != "Altro") or
        not is_binary(row["source"]) or
          row["name"] in [nil, ""] ->
        :identity

      excluded ->
        excluded

      (not style and (String.trim(row["name"]) =~ @unsafe or String.trim(name) =~ @unsafe)) or
        excluded_aisle?(category, name, panel) or
          :destination in d.reasons ->
        :destination

      (not style and (:animal in d.reasons or Barcode.blocked?(row["sales_name"]))) or
        :vegan in d.reasons or ArchiveRecovery.animal?(panel) or
          ArchiveRecovery.without_traces(panel) =~ @unsafe ->
        :animal

      (:identity in d.reasons and
         not (is_binary(d.food["id"]) and
                row["nutrition_issue"] in ["prepared_basis", "ambiguous"] and
                (Dispensa.Discovery.ArchiveRefusals.reason(row["barcode"]) || "") =~
                  "brodo pronto" and name =~ ~r/\bbrodo vegetale\b/iu and panel =~ @plant)) or
        :protected in d.reasons or
          (:description in d.reasons and
             not compatible_sale?(row, panel)) ->
        :identity

      :alcohol in d.reasons or
          (name =~
             ~r/\b(?:chianti|spumante|whisky|vodka|liquore|champagne|vino|grappa|birra|docg?|prosecco|brandy|rum)\b/iu and
             not (name =~ ~r/aceto|lievito|analcolic/iu)) ->
        :alcohol

      row["ingredients_checked"] == false or Screen.incomplete_ingredients?(panel) ->
        :incomplete

      repeated_title?(name, panel) and not (name =~ @claim) and
          row["vegan_statement"] != "Adatto ai vegani" ->
        :unknown

      not retailer_panel?(row) and not (name =~ @claim) and
        row["vegan_statement"] != "Adatto ai vegani" and
          (ambiguous_staple?(name, []) or
             ("gastronomia" in List.wrap(row["menus"]) and
                name =~ ~r/\b(?:trifolat[ei]|carciofi con gambo)\b/iu)) ->
        :unknown

      category =~ ~r/(?:^|\/ )caffè(?: \/|$)/iu and panel == "" and
        name =~ ~r/\b(espresso|arabica|macinato|coffee beans|miscela|cialde|capsule)\b/iu and
          not (name =~ ~r/cappuccino|latte|caramello|cioccolat|macchiato|ginseng|bevanda/iu) ->
        :simple

      panel == "" and row["source_title"] != nil and name =~ ~r/\bcaffè solubile\b/iu and
          (row["sales_name"] || "") =~ ~r/^(?:100% )?caffè solubile(?:\. senza glutine)?\.?$/iu ->
        :simple

      name =~ ~r/\bsale iodato\b/iu and
          panel =~
            ~r/^potassio cloruro; sodio cloruro; magnesio solfato; magnesio carbonato; iodato di potassio\b/iu ->
        :panel

      panel =~ ~r/^(?:fung[h]?i porcini \(boletus edulis e relativo gruppo\)|spinacino)$/iu ->
        :panel

      String.trim(ArchiveRecovery.without_traces(panel)) =~
          ~r/^(?:foglie di |semi di |bacche di )?(?:rosmarino|salvia|alloro|aneto|ginepro|coriandolo|cumino|maggiorana|origano|timo|noce moscata|chiodi di garofano|zafferano|cannella|pepe)(?: ner[oa]| bianco| macinat[oa]| foglie| essicc?at[oaie]| frantumate| intera| in polvere| biologic[oa])*\.?$/iu ->
        :panel

      title_aroma?(row, panel) ->
        :panel

      panel =~
          ~r/^sale alimentare estratto dai giacimenti salini [^,]+, iodato di potassio [\d.,]+%, apporto di iodio per [^,]+(?:, contiene antiagglomerante e536)?$/iu ->
        :panel

      panel =~
          ~r/^(?:foglie di (?:malva \(malva sylvestris l\.\)|melissa \(melissa officinalis l\.\)) biologica|rooibos da agricoltura biologica|fiori di ibisco\* 95%, foglie di mora dolci 5%, \*certificat[^,;]*)$/iu ->
        :panel

      panel =~
          ~r/^(?:succo di (?:pompelmo rosa|ananas|arancia) 100%|fruttosio(?: puro cristallino)?|melissa 70%; verbena 30%|(?:spinacio baby|insalatina t\.v\.) (?:gr)?\d+\s*g?(?: bio)?)$/iu ->
        :panel

      name =~ ~r/\blenticchie\b/iu and panel =~ ~r/^lenti\w{2,4}ie,\s*acqua,\s*sale\.?$/iu ->
        :panel

      d.stage == :classified ->
        :approved

      (name =~ @claim or row["vegan_statement"] == "Adatto ai vegani") and
          not (name =~ ~r/\b(?:non|not|no) vegan/iu) ->
        :claim

      style ->
        :panel

      panel != "" and
          (PublicProduct.compatible?(panel) or ArchiveRecovery.without_traces(panel) =~ @plant) ->
        :panel

      (panel =~ ~r/^(?:calibro|categoria|provenienza|lactuca sativa)\b/iu or
         String.trim(ArchiveRecovery.without_traces(panel)) == "") and
        (not (name =~ @composite) or
           name =~
             ~r/\b(?:tofu con erbette|seitan alla piastra|farina di grano|aceto di vino)\b/iu) and
        name =~ @simple and
          not (name =~
                   ~r/\b(?:ricopert\w*|pralin\w*|croccan\w*|chocolate|tramezzin\w*|formagg\w*|maionese|mezzelune)\b/iu) ->
        :simple

      evidence = Dispensa.Discovery.StapleEvidence.evidence(row) ->
        evidence

      retail_staple?(row, name, panel) ->
        :simple

      true ->
        :unknown
    end
  end

  # A flavour cannot identify a single-ingredient product when the aisle
  # describes a composite food. This is not evidence of an animal ingredient.
  @compound_categories ~w(en:frozen-desserts en:ice-creams-and-sorbets
    en:stuffed-pastas en:ravioli en:crescioni en:chocolates en:chocolate-candies
    en:candies en:bonbons en:biscuits en:croissants en:caesar-salads
    en:chocolate-spreads en:cocoa-and-hazelnuts-spreads en:meals-with-fish)
  def ambiguous_staple?(name, categories) do
    leaf = List.last(categories)

    leaf == "en:desserts" or
      (leaf == "en:meals" and name =~ ~r/^insalata\b/iu) or
      (leaf == "en:salty-snacks" and
         name =~ ~r/^(?:paprika|sale|rosmarino|pomodoro|cipolla|quinoa)\b/iu) or
      (leaf == "en:confectioneries" and
         name =~ ~r/\b(?:mango|caff[eè]|ruby|boncrock|riso soffiato)\b/iu) or
      Enum.any?(categories, &(&1 in @compound_categories)) or
      name =~
        ~r/\b(?:caesar|cesar|insalata (?:greca|orzo|boscaiola|cap[rt]ic{1,2}iosa)|burger|pur[eè]['’]? di patate|vellutat[ae]|insalata \w+ di mare|pansotti|gianduia)\b/iu
  end

  # Decide once per GTIN, before enriching individual rows. A missing field
  # at one store must not let OFF override another store's composition.
  def retailer_panel?(row) do
    panel = row["ingredients"] || ""
    listed = panel |> ArchiveRecovery.without_traces() |> String.trim()

    row["vegan_statement"] == "Adatto ai vegani" or
      (listed =~ ~r/\p{L}/u and not (listed =~ ~r/^vedere etichetta\.?$/iu))
  end

  defp title_aroma?(row, panel) do
    row["name"] =~ ~r/\baroma\b/iu and
      String.trim(ArchiveRecovery.without_traces(panel)) =~
        ~r/^(?:acqua, 1,2-propandiolo \(e1520\), aromi,?|propilenglicole, acqua, diacetina, aromi|aromi; senza glutine)$/iu
  end

  def off_exclusion(rows, record) do
    cond do
      Enum.any?(rows, &retailer_panel?/1) -> nil
      not off_animal?(record) -> nil
      Enum.any?(rows, &same_off_product?(&1, record)) -> :off_animal
      true -> :identity_conflict
    end
  end

  def off_animal?(nil), do: false

  def off_animal?(off) do
    Enum.any?([off["ingredients_text"] || "" | List.wrap(off["ingredients_text_all"])], fn text ->
      text = String.replace(text, ~r/\bpuo['’]\s+contenere\b/iu, "può contenere")
      ArchiveRecovery.animal?(text) or Barcode.blocked?(text)
    end)
  end

  # Match the food separately from the pack. "Zucche" and "zucca" can
  # describe the same recipe, but a different flavour is a different food.
  defp words(text) do
    (text || "")
    |> String.downcase()
    |> String.replace(~r/\b\d+(?:[.,]\d+)?\s*(?:kg|g|ml|cl|l)\b/u, "")
    |> String.split(~r/[^\p{L}\d]+/u, trim: true)
    |> Enum.reject(&(&1 in ~w(con di e alla al alle)))
  end

  defp stems(tokens) do
    Enum.map(tokens, fn t ->
      if String.length(t) >= 5, do: String.replace(t, ~r/(?:h?[aeio])$/u, ""), else: t
    end)
  end

  def same_off_product?(row, off) do
    code = Barcode.normalize(row["barcode"])
    brand = words(row["brand"])
    brands = Enum.map(String.split(off["brands"] || "", ","), &words/1)
    title = words(row["name"])
    other = words(off["product_name"])
    branded = brand != [] and (brand in brands or other in [title ++ brand, brand ++ title])

    code != nil and code == off["code"] and title != [] and off["conflict"] != true and
      ((title == other and (brand == [] or brands == [[]])) or
         (branded and title -- brand != [] and stems(title -- brand) == stems(other -- brand)))
  end

  def off_vegan?(off) do
    "en:vegan" in List.wrap(off["labels_tags"]) or
      Enum.any?(List.wrap(off["categories_tags"]), &String.starts_with?(&1, "en:vegan-"))
  end

  defp trace_only?(off, text) do
    allergens =
      List.wrap(off["allergens_tags"])
      |> Enum.filter(&(&1 in ~w(en:milk en:eggs en:fish en:crustaceans en:molluscs)))

    traces = MapSet.new(List.wrap(off["traces_tags"]))

    names = %{
      "en:milk" => "latte",
      "en:eggs" => "uova",
      "en:fish" => "pesce",
      "en:molluscs" => "molluschi",
      "en:crustaceans" => "crostacei"
    }

    tail =
      case Regex.run(~r/pu[oòó]\s+contenere(?: tracce di)?\s*:?([^.!?\n]+)/iu, text) do
        [_, warning] -> words(warning)
        _ -> []
      end

    Enum.all?(allergens, fn a ->
      a in traces or names[a] in tail
    end)
  end

  # Some feeds encode a piece as a gram. Only resolve this if the retailer
  # URL gives both factors and OFF independently confirms the single size.
  defp fix_pack(row, off) do
    case Regex.run(~r/-(\d+)-(g|ml)-x-(\d+)(?:-|$)/, row["source"] || "") do
      [_, grams, unit, count] ->
        size = String.to_integer(grams)
        pieces = String.to_integer(count)

        if pieces > 1 and size > 1 and row["unit"] == unit and row["pack"] == pieces and
             (row["quantity"] || "") =~ ~r/^\d+ *[xX×] *1 (?:g|ml)$/ and
             off["product_quantity_unit"] == unit and
             Float.parse(to_string(off["product_quantity"])) == {size * 1.0, ""} do
          Map.merge(row, %{"pack" => size * pieces, "pack_source" => row["source"]})
        else
          row
        end

      _ ->
        row
    end
  end

  # A retailer URL or a matching GTIN alone is insufficient for copying ingredients.
  def corroborated_panel(row, off) when is_map(off) do
    text = String.trim(off["ingredients_text"] || "")
    tags = List.wrap(off["labels_tags"]) ++ List.wrap(off["ingredients_analysis_tags"])
    code = Barcode.normalize(row["barcode"])

    negative = Enum.any?(tags, &(&1 in ~w(en:non-vegan en:non-vegetarian)))
    source = "https://it.openfoodfacts.org/product/" <> (code || "")

    if not retailer_panel?(row) and same_off_product?(row, off) and
         not off_animal?(off) and trace_only?(off, text) do
      cond do
        text == "" and off_vegan?(off) and not negative ->
          row
          |> fix_pack(off)
          |> Map.merge(%{
            "vegan_statement" => "Adatto ai vegani",
            "vegan_source" => source,
            "panel_revision" => off["last_modified_t"]
          })

        text != "" and not Screen.incomplete_ingredients?(text) and
          (not negative or
             (List.wrap(off["allergens_tags"]) != [] and text =~ ~r/pu[oòó]\s+contenere/iu)) and
            (PublicProduct.compatible?(text) or vegetable_panel?(text)) ->
          # Preserve the retailer's trace notice even when OFF supplies the list.
          notice = String.trim(row["ingredients"] || "")

          panel =
            if notice =~ ~r/\p{L}/u and not (notice =~ ~r/^vedere etichetta\.?$/iu),
              do: text <> "\n" <> notice,
              else: text

          Map.merge(row, %{
            "ingredients" => panel,
            "panel_source" => source,
            "panel_revision" => off["last_modified_t"]
          })

        true ->
          nil
      end
    end
  end

  def corroborated_panel(_, _), do: nil

  defp vegetable_panel?(text) do
    core = ArchiveRecovery.without_traces(text)

    core =~ ~r/\bvegetables\b/iu and
      core
      |> String.downcase()
      |> String.split(~r/[^\p{L}]+/u, trim: true)
      |> Enum.all?(
        &(&1 in ~w(salt palm oil sapidity enhancing monosodium glutamate yeast extract sugar dehydrated vegetables in variable proportion onion celery garlic tomato carrot parsley turmeric rice flour))
      )
  end

  # A short, complete single-ingredient panel can corroborate a staple
  # even when the source lacks a useful category or vegan tag.
  def matching_staple?(name, panel) when is_binary(name) and is_binary(panel) do
    clean = fn text ->
      text
      |> String.downcase()
      |> String.trim()
      |> String.replace(~r/^(?:(?:bio|100\s*%)\s*)+/u, "")
      |> String.replace(~r/(?:\s+origine:?\s+\p{L}+\.?)?$/u, "")
      |> String.replace(~r/(?:\s+(?:bio|biologic[oaie]|inter[oi]|100\s*%))?\.?$/u, "")
      |> String.trim()
    end

    food = clean.(panel)

    food == clean.(name) and food =~ ~r/^[\p{L}'’ -]{3,55}$/u and
      (staple_title?(food) or
         food =~
           ~r/^(?:susin[ae]|chiodi di garofano|sciroppo d['’]acero|anice stellato|cannella|curcuma|noce moscata|paprika|origano|rosmarino|salvia|pepe nero|zafferano)$/u)
  end

  # With only a public database entry, a flavour or an ingredient mentioned
  # in the middle of a title does not establish the identity of a staple.
  def staple_title?(name) do
    core =
      String.replace(
        name,
        ~r/^(?:(?:il|la|le|i|lo|bio|biologic[oaie]|italiano|100%|semi di|cuori di|foglie di|passata di|polpa di|purea di|succo di|spremuta di|chicchi di|gherigli di|crema 100% di|mix di|mix|fiocchi di|pomodori secchi in)\s+)+/iu,
        ""
      )

    match?([{0, _}], Regex.run(@simple, core, return: :index)) and
      not Regex.match?(@composite, name) and
      not (name =~
             ~r/\b(?:insalata di|maiones\w*|mezzelune|noodles|crocc\w*|latte|creme|risotti|panat\w*|ciocco\w*|sauce|pudding|cookies|cake|mousse|rosti|burger|nuggets|farcit\w*|bar|sushi|crackers?|sticks|mealworm|insett\w*|nachos|spuntino|tempura|pasta|polpette|piatto|mozzarella|formagg\w*|condit[oaie]|mantec\w*|ripien\w*|farc\w*|gratin\w*|bowl|impana\w*|panat\w*|bites|bake\w*|miele|tartufo|panati|wafer|pastry|panna)\b/iu)
  end

  # Only after the two historical cards agree on the complete table and size.
  # A retailer may omit the pack field but keep it in the quantity or slug.
  def corroborates?(f, r) do
    size = f["pack"]
    unit = f["unit"]

    pack_match =
      cond do
        is_number(r["pack"]) ->
          size == r["pack"] and unit == r["unit"]

        not is_number(size) or size != round(size) or unit not in ["g", "ml"] ->
          false

        is_binary(r["quantity"]) and r["quantity"] != "" ->
          String.match?(
            r["quantity"],
            ~r/^\s*#{round(size)}\s*#{unit}(?:\s+\d+\s*(?:pz|porzioni))?\s*$/iu
          )

        true ->
          String.contains?(r["source"] || "", "-#{round(size)}-#{unit}-")
      end

    pack_match and Enum.all?(~w(kcal protein fat carbs), &(is_nil(r[&1]) or r[&1] == f[&1]))
  end

  def same_pack?(a, b) do
    is_number(a["pack"]) and a["pack"] > 0 and a["unit"] in ["ml", "g"] and
      Enum.all?(~w(pack unit kcal protein carbs fat), &(a[&1] != nil and a[&1] == b[&1]))
  end

  # A verified update can fill a missing barcode only for the same source page.
  def verified_update?(%{} = food, %{"barcode" => code} = update) do
    food["barcode"] == code and
      (is_binary(code) or
         (is_binary(update["original_source"]) and
            food["source"] == update["original_source"] and
            is_binary(Barcode.normalize(update["fields"]["barcode"]))))
  end

  def verified_update?(_, _), do: false

  def apply_updates(foods, updates) do
    Enum.reduce(updates, foods, fn {id, update}, acc ->
      food = acc[id]

      if verified_update?(food, update) do
        changed =
          Enum.reduce(update["stores"], food, fn {shop, link}, f ->
            # Keep generic availability for staples while showing confirmed listings.
            if f["store"] == "Base" do
              Map.put(f, "also_at", Map.put_new(f["also_at"] || %{}, shop, link))
            else
              Stores.associate(f, shop, link)
            end
          end)

        fields =
          for {k, v} <- update["fields"],
              changed[k] in [nil, "", "Altro", "unknown"],
              into: %{},
              do: {k, v}

        filled = Map.merge(changed, fields)
        # Extra wording can change the cooking or single-ingredient checks.
        # Preserve the original classification and display this evidence separately.
        safe =
          if food["manual_only"] != true and
               (Map.has_key?(fields, "sales_name") or Map.has_key?(fields, "ingredients")) and
               (food["vegan_claim"] != nil or
                  not Dispensa.DynamicRecipes.Ingredients.sound_form?(filled)) do
            Enum.reduce(["sales_name", "ingredients"], filled, fn key, row ->
              if fields[key] do
                row |> Map.put("retail_" <> key, fields[key]) |> Map.put(key, food[key])
              else
                row
              end
            end)
          else
            filled
          end

        Map.put(acc, id, Map.put(safe, "retail_sources", update["sources"]))
      else
        acc
      end
    end)
  end
end
