defmodule Dispensa.Discovery.Retail do
  @moduledoc "Public retailer evidence. Catalogue membership is independent of recipe availability."
  alias Dispensa.{Barcode, Stores}
  alias Dispensa.Discovery.{ArchiveRecovery, PublicProduct, Screen}

  @nonfood ~r/^(?:cura (?:casa|persona)|articoli per|giocattoli|elettronica|salute e benessere|animali|cancelleria|biglietti|infanzia|birra, vino|bevande \/ (?:vini|birre)|carne|pesce|formaggi e salumi)\b/iu
  @unsafe ~r/\b(?:in vaso(?: diam|$)|piantina|astice|scamorz\w*|bottarga|muggine|lardo|polpo|scampi|seppie|filetti di orata|platess[ae]|lepidopsetta|aquadell[ae]|atherina|platichthys|pleuronectes|pollock|pollack|sogliol[ae]|nasell[oi]|alici|aring[ah]\w*|capasanta|piovr[ae]|polipi|pescata|filetti di mare|insalata di mare|seppioline|sarde|tacchin[oa]|anatra|vongol[ae]|storione|pesce spada|scorfano|palombo|seabass|baccal[aà]|gallina|bresaol[ae]|parmesan|pecorini|grana padano|fontina|bel paese|toma|brie|robiola|taleggio|asiago dop|camembert|gorgonzola|caciotta|squacquerone|kefir di latte|provola|provolone|panna fresca|mascarpone|caciocavallo|mozzarelline|lattosier\w*|gelatine animali|lanolin|beeswax|glycerin|cetearyl|dimethicone|parfum|beauty|crocchette per|mangime|cibo per|pet food|per (?:gatti|cani)|composizione:|cosmetic\w*|detergent\w*|dentifric\w*|shampoo|bagnoschiuma|integrator\w*|deodorant\w*|lettiera|tovagliol\w*|profumatore|detersivo|giardinaggio|concime|pianta in vaso|bicchieri|pellicola trasparente|sacchetti|stuzzicadenti|carta forno|carbone per|candeline|stampi per|filtri per|colla di pesce|sego|tonnetto|baccal[aà]|molluschi|capesante|surimi|lattosio animale|lanolina|coppa suina|asina|cavall[oa]|caprin[oa]|ghee|pecora|bufalina|vitello|taleggio|pescatrice|pescato|salame|salmone|granchio|gamberetti|ragù di carne|grasso di palma e animali|rennet|schmalz|schwein\w*|pancetta|porchetta|guanciale|cotechino|speck|ragout di manzo|culatello|salmerino|palamita|aragosta|luganega|insetti|tarme della farina|cioccolato bianco al latte)\b/iu
  @plant ~r/\b(?:sale marino|sale iodato|bicarbonato di sodio|arabica|robusta|edulcorant[ei]|anidride carbonica|acqua potabile|acqua minerale|liquirizia|barbabietole|bietola|cime di rapa|erbette|cuori di palma|champignon|germogli|zuccher[oi]|farin[ae]|semol[ae]|grano|frumento|fecola|lievito|t[eè]|caff[eè]|camomilla|riso|orzo|avena|mais|farro|segale|sorgo|quinoa|miglio|cereali|amido|cacao|vaniglia|nocciol[ae]|mandorl[ae]|pistacch[io]|noci|arachidi|anacardi|sesamo|semi|olive|aceto|patat[ae]|pomodor\w*|zucca|carot[ae]|zucchin[ae]|cipoll[ae]|cavol\w*|broccoli|spinaci|pisell[oi]|fagiol\w*|soia|tofu|ceci|lenticchie|lupini|verdure|ortaggi|funghi|carciofi|finocch\w*|lattug\w*|rucola|insalata|basilico|aglio|peper\w*|limon[ei]|frutta|mel[ae]|aranc\w*|pere|datteri|fragol\w*|albicocc\w*|melagran\w*|uva|ananas|pesc[ah]\w*|banana|cocco|mango|mirtill[oi]|lamponi|zenzero|curcuma|spezie|pepe|rosmarino|paprika|capperi|cetrioli|erbe|glucosio|sciroppo|malto|agave|gomma arabica|cannella|alga|alghe|alghe marine|seitan|tempeh|edamame|chia|fichi|prugne|cicoria|crusca|cannellini|nocciole|carrube|asparagi|porro|melanzane|sedano|cappuccio|radicchio|maltodestrina|eritritolo|stevia|sorbitolo|xilitolo|isomalto|yacon|zafferano|anice|menta|prezzemolo|bieta|water|wheat|rice|soy|oats|sugar)\b/iu
  @simple ~r/\b(?:limone|piattoni|friggitelli|papaya|aneto|alloro|cumino|maggiorana|basilico|coriandolo|erba cipollina|zenzero|chiodi di garofano|bacche di ginepro|cardamomo|origano|sale rosa|ghiaccio alimentare|carciofi|barbabietol[ae]|sedano rapa|rapanelli|erbette|cime di rapa|pompelmi|fave|susine|ciliegie|nespole|pesche|cachi|kaki|mora|more|ribes|papaia|litchi|castagne|cavolini|cavolfiori|indivia|angurie|melone|albicocche|prugne|uva|biet[ae]|bietole|coste|porro|champignon|funghi porcini|pioppini|scalogno|catalogna|ananas|cicoria|spinacino|songino|sedano rapa|valeriana|insalatina|pompelmo|melagrana|prugne|anacardi|girasole decorticato|farina bianca|bicarbonato di sodio|aceto di vino|aceto balsamico|seitan|zucchero|eritritolo|olio (?:extra ?vergine|di (?:oliva|cocco|semi|girasole|arachidi|mais|riso|lino)|ev\b|evo\b)|aceto di mele|farina (?:tipo|0|di|integrale)|semola di grano|riso (?:basmati|roma|arborio|integrale|carnaroli|venere|vialone|originario|parboiled|jasmine|nero|rosso)|caff[eè]|sencha|tè (?:verde|nero)|camomilla|origano|timo|rosmarino|salvia|noce moscata|prezzemolo|zafferano|pepe|peperoncino|curry|cannella|curcuma|paprika|sale (?:marino|fino|grosso|iodato)|tofu|tempeh|semi di (?:chia|lino|canapa|zucca|sesamo|girasole)|fagioli|ceci|lenticchie|piselli|fagiolini|spinaci|mandorle|nocciole|noci|arachidi|pistacchi|anacardi|fichi|datteri|capperi|avocado|cavolfiore|asparagi|patat[ae]|mel[ae]|pere|banane|lamponi|fragole|mirtilli|pomodor\w*|limoni|lime|arance|clementine|mandarini|kiwi|mango|ananas|zucca|carote|melanzane|zucchine|lattuga|rucola|radicchio|finocchi|insalata|sedano|cipolle|aglio|broccoli|cavolo|porri|germogli|cetrioli|ravanelli|peperoni|acqua (?:naturale|minerale|frizzante))\b/iu
  @composite ~r/\b(?:orecchiette|tagliatelle|alle |agli |ai |borek|panetton\w*|form|pandor\w*|mochi|kefir|panzero\w*|gateau|pasqualina|insalata russa|insalata di mare|strudel|chicch[ea]|piadin\w*|sfogli\w*|cestin[oi] di|sfizios\w*|pralinat\w*|mozz\w*|frittat\w*|parmigiana|al forno|crocchett\w*|bombolon\w*|fagottin\w*|pizzett\w*|pizzaiola|pancake|panzerott\w*|tortell\w*|raviol\w*|frittell\w*|specialit[aà]|medaglion\w*|pasticcio|con |al |alla |ripien\w*|bis[cq]\w*|snack|barr\w*|crema|tort\w*|gelat\w*|dessert|cioccolat\w*|froll\w*|patatine|bevanda|succo|zuppa|insalatona|granola|muesli|pesto|sugo|salsa|risotto|dolce|farcit\w*|yogurt|pasta|pane|aroma|brioche|cornett\w*|croissant|fritt\w*|pizza|gnocchi|pasticc\w*|confettura|croccant\w*|caramell\w*|condimento|bocconcini|sorbetto|focaccia|chips|cremos\w*|cappuccino|macchiato|gusto|caffelatte|taralli|grissini|tartuf\w*|ciambell\w*|corn flakes|crostat\w*|polpett\w*|mix per|panin\w*)\b/iu

  def evidence(row, d) do
    name = (row["name"] || "") <> " " <> (row["sales_name"] || "")
    category = row["category"] || ""
    panel = row["ingredients"] || ""

    cond do
      row["personal"] || row["receipt_confirmation"] || row["manual_only"] ->
        :protected

      row["store"] not in Stores.retailers() or not is_binary(row["source"]) or
          row["name"] in [nil, ""] ->
        :identity

      String.trim(row["name"]) =~ @unsafe or String.trim(name) =~ @unsafe or category =~ @nonfood or
          :destination in d.reasons ->
        :destination

      :animal in d.reasons or :vegan in d.reasons or ArchiveRecovery.animal?(panel) or
        Barcode.blocked?(row["sales_name"]) or ArchiveRecovery.without_traces(panel) =~ @unsafe ->
        :animal

      :identity in d.reasons or :protected in d.reasons or :description in d.reasons ->
        :identity

      :alcohol in d.reasons or
          (name =~
             ~r/\b(?:chianti|spumante|whisky|vodka|liquore|champagne|vino|grappa|birra|docg?|prosecco|brandy|rum)\b/iu and
             not (name =~ ~r/aceto|lievito|analcolic/iu)) ->
        :alcohol

      row["ingredients_checked"] == false or Screen.incomplete_ingredients?(panel) ->
        :incomplete

      d.stage == :classified ->
        :approved

      name =~ ~r/\bvegan[oaie]?\b/iu and not (name =~ ~r/\b(?:non|not|no) vegan/iu) ->
        :claim

      panel != "" and
          (PublicProduct.compatible?(panel) or ArchiveRecovery.without_traces(panel) =~ @plant) ->
        :panel

      (panel =~ ~r/^(?:calibro|categoria|provenienza|lactuca sativa)\b/iu or
         String.trim(ArchiveRecovery.without_traces(panel)) == "") and
        (not (name =~ @composite) or
           name =~
             ~r/\b(?:tofu con erbette|seitan alla piastra|farina di grano|aceto di vino)\b/iu) and
          name =~ @simple ->
        :simple

      true ->
        :unknown
    end
  end

  def apply_updates(foods, updates) do
    Enum.reduce(updates, foods, fn {id, %{"barcode" => code} = update}, acc ->
      case acc[id] do
        %{"barcode" => ^code} = food when is_binary(code) ->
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

        _ ->
          acc
      end
    end)
  end
end
