defmodule Dispensa.Discovery.Retail do
  @moduledoc "Public retailer evidence. Catalogue membership is independent of recipe availability."
  alias Dispensa.{Barcode, Stores}
  alias Dispensa.Discovery.{ArchiveRecovery, PublicProduct, Screen}

  @nonfood ~r/^(?:cura (?:casa|persona)|articoli per|giocattoli|elettronica|salute e benessere|animali|cancelleria|biglietti|infanzia|birra, vino|bevande \/ (?:vini|birre)|carne|pesce|formaggi e salumi)\b/iu
  @unsafe ~r/\b(?:in vaso(?: diam|$)|piantina|astice|scamorz\w*|bottarga|muggine|lardo|polpo|scampi|seppie|filetti di orata|platess[ae]|lepidopsetta|aquadell[ae]|atherina|platichthys|pleuronectes|pollock|pollack|sogliol[ae]|nasell[oi]|alici|aring[ah]\w*|capasanta|piovr[ae]|polipi|pescata|filetti di mare|insalata di mare|seppioline|sarde|tacchin[oa]|anatra|vongol[ae]|storione|pesce spada|scorfano|palombo|seabass|baccal[aà]|gallina|bresaol[ae]|parmesan|pecorini|grana padano|fontina|bel paese|toma|brie|robiola|taleggio|asiago dop|camembert|gorgonzola|caciotta|squacquerone|kefir di latte|provola|provolone|panna fresca|mascarpone|caciocavallo|mozzarelline|lattosier\w*|gelatine animali|lanolin|beeswax|glycerin|cetearyl|dimethicone|parfum|beauty|crocchette per|mangime|cibo per|pet food|per (?:gatti|cani)|composizione:|cosmetic\w*|detergent\w*|dentifric\w*|shampoo|bagnoschiuma|integrator\w*|deodorant\w*|lettiera|tovagliol\w*|profumatore|detersivo|giardinaggio|concime|pianta in vaso|bicchieri|pellicola trasparente|sacchetti|stuzzicadenti|carta forno|carbone per|candeline|stampi per|filtri per|colla di pesce|sego|tonnetto|baccal[aà]|molluschi|capesante|surimi|lattosio animale|lanolina|coppa suina|asina|cavall[oa]|caprin[oa]|ghee|pecora|bufalina|vitello|taleggio|pescatrice|pescato|salame|salmone|granchio|gamberetti|ragù di carne|grasso di palma e animali|rennet|schmalz|schwein\w*|pancetta|porchetta|guanciale|cotechino|speck|ragout di manzo|culatello|salmerino|palamita|aragosta|luganega|insetti|tarme della farina|cioccolato bianco al latte)\b/iu
  @plant ~r/\b(?:tahin[ia]?|soffritto|gelsi|finocchietto|ortica|sale marino|sale iodato|bicarbonato di sodio|arabica|robusta|edulcorant[ei]|anidride carbonica|acqua potabile|acqua minerale|liquirizia|barbabietole|bietola|cime di rapa|erbette|cuori di palma|champignon|germogli|zuccher[oi]|farin[ae]|semol[ae]|grano|frumento|fecola|lievito|t[eè]|caff[eè]|camomilla|riso|orzo|avena|mais|farro|segale|sorgo|quinoa|miglio|cereali|amido|cacao|vaniglia|nocciol[ae]|mandorl[ae]|pistacch[io]|noci|arachidi|anacardi|sesamo|semi|olive|aceto|patat[ae]|pomodor\w*|zucca|carot[ae]|zucchin[ae]|cipoll[ae]|cavol\w*|broccoli|spinaci|pisell[oi]|fagiol\w*|soia|tofu|ceci|lenticchie|lupini|verdure|ortaggi|funghi|carciofi|finocch\w*|lattug\w*|rucola|insalata|basilico|aglio|peper\w*|limon[ei]|frutta|mel[ae]|aranc\w*|pere|datteri|fragol\w*|albicocc\w*|melagran\w*|uva|ananas|pesc[ah]\w*|banana|cocco|mango|mirtill[oi]|lamponi|zenzero|curcuma|spezie|pepe|rosmarino|paprika|capperi|cetrioli|erbe|glucosio|sciroppo|malto|agave|gomma arabica|cannella|alga|alghe|alghe marine|seitan|tempeh|edamame|chia|fichi|prugne|cicoria|crusca|cannellini|nocciole|carrube|asparagi|porro|melanzane|sedano|cappuccio|radicchio|maltodestrina|eritritolo|stevia|sorbitolo|xilitolo|isomalto|yacon|zafferano|anice|menta|prezzemolo|bieta|water|wheat|rice|soy|oats|sugar)\b/iu
  @simple ~r/\b(?:anice semi|bietola|pak choi|broccoletti|bulgur|carciofo|cimette di rapa|cipolline|crauti|farro perlato|orzo perlato|finocchietto|fior di sale|funghi trifolati|peperoncini|maggiorana|dragoncello|dragon fruit|pitaya|paprica|pepe nero|cardamomo|erba cipollina|cumino|cumino in semi|semi di papavero|semi di girasole|semi di sesamo|peperoncino|barbabietola|pistacchio|indivia|litchi|pompelmo|fava|mela|melanzana|ceci|quinoa|farina 00|frutti di bosco|lenticchie|bietoline|cavoletti|patata|arachide|dattero|kiwi|platano|cipollott[oi]|peperoncini|coffee beans|infuso di|tisana di|vaniglia in bacche|bacche di vaniglia|peperone|meloni|friarielli|misticanza|lattughino|scarola|cipolla|finocchio|anacardio|crescione|rape|rapa|limone|piattoni|friggitelli|papaya|aneto|alloro|cumino|maggiorana|basilico|coriandolo|erba cipollina|zenzero|chiodi di garofano|bacche di ginepro|cardamomo|origano|sale rosa|ghiaccio alimentare|carciofi|barbabietol[ae]|sedano rapa|rapanelli|erbette|cime di rapa|pompelmi|fave|susine|ciliegie|nespole|pesche|cachi|kaki|mora|more|ribes|papaia|litchi|castagne|cavolini|cavolfiori|indivia|angurie|melone|albicocche|prugne|uva|biet[ae]|bietole|coste|porro|champignon|funghi porcini|pioppini|scalogno|catalogna|ananas|cicoria|spinacino|songino|sedano rapa|valeriana|insalatina|pompelmo|melagrana|prugne|anacardi|girasole decorticato|farina bianca|bicarbonato di sodio|aceto di vino|aceto balsamico|seitan|zucchero|eritritolo|olio (?:extra ?vergine|di (?:oliva|cocco|semi|girasole|arachidi|mais|riso|lino)|ev\b|evo\b)|aceto di mele|farina (?:tipo|0|di|integrale)|semola di grano|riso (?:basmati|roma|arborio|integrale|carnaroli|venere|vialone|originario|parboiled|jasmine|nero|rosso)|caff[eè]|sencha|tè (?:verde|nero)|camomilla|origano|timo|rosmarino|salvia|noce moscata|prezzemolo|zafferano|pepe|peperoncino|curry|cannella|curcuma|paprika|sale (?:marino|fino|grosso|iodato)|tofu|tempeh|semi di (?:chia|lino|canapa|zucca|sesamo|girasole)|fagioli|ceci|lenticchie|piselli|fagiolini|spinaci|mandorle|nocciole|noci|arachidi|pistacchi|anacardi|fichi|datteri|capperi|avocado|cavolfiore|asparagi|patat[ae]|mel[ae]|pere|banane|lamponi|fragole|mirtilli|pomodor\w*|limoni|lime|arance|clementine|mandarini|kiwi|mango|ananas|zucca|carote|melanzane|zucchine|lattuga|rucola|radicchio|finocchi|insalata|sedano|cipolle|aglio|broccoli|cavolo|porri|germogli|cetrioli|ravanelli|peperoni|acqua (?:naturale|minerale|frizzante))\b/iu
  @composite ~r/\b(?:orecchiette|tagliatelle|alle |agli |ai |borek|panetton\w*|form|pandor\w*|mochi|kefir|panzero\w*|gateau|pasqualina|insalata russa|insalata di mare|strudel|chicch[ea]|piadin\w*|sfogli\w*|cestin[oi] di|sfizios\w*|pralinat\w*|mozz\w*|frittat\w*|parmigiana|al forno|crocchett\w*|bombolon\w*|fagottin\w*|pizzett\w*|pizzaiola|pancake|panzerott\w*|tortell\w*|raviol\w*|frittell\w*|specialit[aà]|medaglion\w*|pasticcio|con |al |alla |ripien\w*|bis[cq]\w*|snack|barr\w*|crema|tort\w*|gelat\w*|dessert|cioccolat\w*|froll\w*|patatine|bevanda|succo|zuppa|insalatona|granola|muesli|pesto|sugo|salsa|risotto|dolce|farcit\w*|yogurt|pasta|pane|aroma|brioche|cornett\w*|croissant|fritt\w*|pizza|gnocchi|pasticc\w*|confettura|croccant\w*|caramell\w*|condimento|bocconcini|sorbetto|focaccia|chips|cremos\w*|cappuccino|macchiato|gusto|caffelatte|taralli|grissini|tartuf\w*|ciambell\w*|corn flakes|crostat\w*|polpett\w*|mix per|panin\w*)\b/iu

  # Internal codes remain scoped to the issuing retailer. Never manufacture a GTIN.
  def normalize(row) do
    code = String.trim(row["barcode"] || "")

    if code in ["", "0"] or (row["dataset"] == "esselunga" and code =~ ~r/^0\d{10}$/) do
      Map.merge(row, %{"barcode" => nil, "source_code" => code})
    else
      Map.put(row, "barcode", code)
    end
  end

  @claim ~r/\b(?:vegan(?:ok|[oaie])?|100\s*%\s*vegetal[ei]|plant[ -]based)\b/iu
  @flavour ~r/\b(?:gusto (?:di )?(?:prosciutto(?: cotto| crudo)?|bresaola|pollo|manzo|bacon)|alternative alla carne|cheddar flavou?r(?:ed)?)\b/iu
  defp plant_style?(row, name, panel) do
    if name =~ @claim and name =~ @flavour and panel =~ @plant and
         not (name =~ ~r/\b(?:non|not|no) vegan/iu) and not ArchiveRecovery.animal?(panel) do
      clean =
        for k <- ~w(name sales_name),
            into: row,
            do: {k, String.replace(row[k] || "", @flavour, "")}

      reasons = PublicProduct.assess(clean).reasons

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
      String.trim(ArchiveRecovery.without_traces(panel)) == "" or
        panel =~ ~r/^Stili di vita; (?:Kosher|Adatto ai vegani)/iu

    sale = row["sales_name"] || ""
    title = row["name"] || ""

    cond do
      row["dataset"] not in ~w(carrefour tigros esselunga eurospin fresh) ->
        false

      name =~
          ~r/\b(?:integratore|crema di caffè|cappuccino|macchiato|latte|cioccolat\w*|ginseng|bevanda|aromatizzat\w*|caramello|solubile|detersivo|alimento a fini medici|iposodico)\b/iu ->
        false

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

  def evidence(row, d) do
    name = (row["name"] || "") <> " " <> (row["sales_name"] || "")
    category = row["category"] || ""
    panel = row["ingredients"] || ""
    style = plant_style?(row, name, panel)

    cond do
      row["personal"] || row["receipt_confirmation"] || row["manual_only"] ->
        :protected

      (row["store"] not in Stores.retailers() and row["store"] != "Altro") or
        not is_binary(row["source"]) or
          row["name"] in [nil, ""] ->
        :identity

      (not style and (String.trim(row["name"]) =~ @unsafe or String.trim(name) =~ @unsafe)) or
        category =~ @nonfood or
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

      category =~ ~r/(?:^|\/ )caffè(?: \/|$)/iu and panel == "" and
        name =~ ~r/\b(espresso|arabica|macinato|coffee beans|miscela|cialde|capsule)\b/iu and
          not (name =~ ~r/cappuccino|latte|caramello|cioccolat|macchiato|ginseng|bevanda/iu) ->
        :simple

      name =~ ~r/\blenticchie\b/iu and panel =~ ~r/^lenti\w{2,4}ie,\s*acqua,\s*sale\.?$/iu ->
        :panel

      d.stage == :classified ->
        :approved

      (name =~ @claim or row["vegan_statement"] == "Adatto ai vegani") and
          not (name =~ ~r/\b(?:non|not|no) vegan/iu) ->
        :claim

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

      retail_staple?(row, name, panel) ->
        :simple

      true ->
        :unknown
    end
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

  def apply_updates(foods, updates) do
    Enum.reduce(updates, foods, fn {id, %{"barcode" => code} = update}, acc ->
      original = acc[id]

      verified =
        is_binary(code) or
          (is_binary(update["original_source"]) and
             original["source"] == update["original_source"] and
             is_binary(Barcode.normalize(update["fields"]["barcode"])))

      case {original, original["barcode"]} do
        {%{} = food, ^code} when verified ->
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
