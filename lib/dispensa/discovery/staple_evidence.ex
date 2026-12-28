defmodule Dispensa.Discovery.StapleEvidence do
  @moduledoc "Cross-check simple foods against the legal description and the most specific aisle."
  alias Dispensa.Discovery.ArchiveRecovery

  @compound ~r/\b(?:gelat\w*|dessert|pasticceri\w*|ripien\w*|pasta fresca|cioccolat\w*|pralin\w*|ricopert\w*|barrett\w*|biscott\w*|crem[ae]|condit\w*|sugh[io]|sals[ae]|preparat\w*|integrator\w*|iposodic\w*|fini medici|aromatizzat\w*|snack|gust[oi]|panificati|pizza|tort[ae]|pastellat\w*)\b/iu
  @botanicals ~r/\b(?:malva|verbena|melissa|ibisco|rooibos|tiglio|passiflora|tarassaco|echinacea|finocchio|biancospino|liquirizia|camomilla|sambuco|rosa canina)\b/iu
  @nuts ~r/^(?:(?:misto|mix|miscela) di )?(?:frutta secca|arachidi|mandorle|noci|pistacchi|nocciole|anacardi)(?: mista| tostat[ei]| salat[ei]| sgusciat[aei]| (?:in|con|senza) guscio| di gran qualità| bio)*$/iu
  @whole ~r/^(?:topinambur|verz[ae]|ravanelli(?: con foglia)?|litchees|litchis|(?:(?:piccoli )?frutti (?:tris |di )?bosco)|(?:misto|tris|mix) di (?:verdure|ortaggi)(?: grigliat[ie]| lessat[ie])?|verdure (?:lessate|grigliate)|(?:crusca|fiocchi) (?:di )?avena|riso (?:versatile|lungo [ab]|parboiled)|(?:alghe )?wakame essiccat[ae]|yerba mat[eè]|olio di sansa di oliva)(?: integrale| parboiled| mignon| s\/g| bio| confezionat[aei])*$/iu

  # Full names only. A flavour, a filling or a compound dish cannot match a prefix.
  @pantry [
    ~r/^(?:fagioli(?: borlotti| cannellini| bianchi| rossi| neri| bianchi di spagna| azuki)?|ceci|lenticchie(?: rosse| verdi| nere| gialle)?|piselli|fave|lupini|soia|edamame|cicerchie)(?: decorticat[ie]| lessat[ie]| al naturale| secch[ie]| cott[ie] al vapore| surgelat[ie]| in salamoia| italian[ie]| bio| biologic(?:he|i))*$/iu,
    ~r/^(?:olio (?:extra ?vergine di oliva|extra ?vergine d['’]oliva|di oliva|di semi di arachide|di semi di mais|di semi vari)|zucchero(?: di canna| semolato| integrale)?|farina (?:di grano tenero |di frumento )?(?:tipo )?(?:00|0|1|2)|semola (?:rimacinata )?di grano duro|amido di mais|fecola di patate|cacao amaro(?: in polvere)?|caff[eè] (?:macinato|tostato|in grani|decaffeinato|100% arabica)|acqua (?:minerale|naturale|frizzante|oligominerale))(?: integrale| 100% italiano| italiano| naturale| frizzante| bio| biologic[ao])*$/iu,
    ~r/^(?:rucola|lattuga(?: iceberg| romana)?|valeriana|songino|spinaci|spinacino|cavolfiore|broccoli|cavolini di bruxelles|fagiolini|carote|zucchine|peperoni|patate|cipolle|pomodori(?: pelati| ciliegino| datterini| secchi)?|pomodorini(?: ciliegino| datterini)?|melanzane|aglio|asparagi|cetrioli|carciofi|finocchi|radicchio|sedano|barbabietole|funghi (?:champignon|porcini)|zucca|avocado|mele(?: golden| gala| fuji| red delicious)?|pere|banane|fragole|mirtilli|lamponi|more di rovo|kiwi|limoni|arance|clementine|mandarini|datteri|fichi secchi|uva sultanina|uvetta|prugne secche|albicocche secche)(?: al naturale| surgelat[ie]| essiccat[ie]| denocciolat[ie]| italian[ie]| bio| biologic(?:he|i))*$/iu,
    ~r/^(?:rosmarino|origano|prezzemolo|timo|basilico|salvia|pepe nero|pepe bianco|peperoncino|curcuma|cannella|noce moscata|zafferano|zenzero|paprika dolce|cumino|coriandolo|anice stellato|chiodi di garofano)(?: macinat[ao]| in polvere| in grani| essiccat[ao]| surgelat[ao]| bio)?$/iu,
    ~r/^(?:passata|polpa|concentrato|doppio concentrato|triplo concentrato) (?:fine |rustica )?(?:di )?(?:pomodor[oi]|datterini|ciliegini)(?: italian[oi]| bio| rustica| fin[ae])?$/iu,
    ~r/^(?:semi (?:di )?(?:lino|girasole|chia|sesamo|zucca|canapa|papavero|finocchio)|(?:mix|miscela) di semi)(?: decorticati| tostati| dorati| bio| biologici)*$/iu,
    ~r/^(?:olio di (?:sansa di oliv[ae]|vinacciol[oi]|noc[ei]|sesamo|mais|riso|semi di lino|semi di girasole)|aceto di (?:riso|mele|vino)|succo di (?:limone|lime)|sale (?:marino|iodato|grosso|fino))(?: integrale| puro| bio| 100%)?$/iu,
    ~r/^(?:farina d['’]avena|farina (?:di )?(?:avena|cocco|riso|mais|ceci|castagne|mandorle|grano saraceno|farro)|(?:fiocchi|crusca) d['’]avena|riso (?:ribe|basmati|thai|arborio|carnaroli|venere|vialone nano|jasmine|originario|roma|rosso|nero|integrale))(?: parboiled| integrale| istantanea| naturale| bio| biologic[ao])*$/iu,
    ~r/^(?:infuso|tisana) (?:di |alla |al )?(?:malva|verbena|camomilla|finocchio|liquirizia|tiglio|melissa|zenzero|menta|ibisco|rooibos)(?: bio)?$/iu
  ]

  def whole_food?(title) do
    plain = title |> String.trim() |> String.replace(~r/^(?:bio|100%)\s+/iu, "")
    plain =~ @nuts or plain =~ @whole or Enum.any?(@pantry, &Regex.match?(&1, plain))
  end

  # Review suspicious per-100 values without changing food eligibility or estimating missing data.
  def suspect_table?(%{"name" => name, "fat" => fat, "kcal" => kcal})
      when is_number(fat) and is_number(kcal) do
    cond do
      name =~ ~r/^(?:bio )?riso\b/iu ->
        fat > 10

      name =~ ~r/^(?:bio )?(?:passata|polpa)\b.*\b(?:pomodor[oi]|datterini|ciliegini)\b/iu ->
        kcal > 100 or fat > 5

      name =~ ~r/^(?:bio )?(?:acqua minerale|sale marino|sale fino|sale grosso|sale iodato)\b/iu ->
        kcal > 5

      name =~ ~r/^(?:bio )?(?:fagioli|lenticchie|ceci|piselli)\b/iu ->
        fat > 15

      true ->
        false
    end
  end

  def suspect_table?(_), do: false

  def off_staple?(record) do
    title = record["product_name"] || ""
    categories = List.wrap(record["categories_tags"])

    # With no aisle, a bare fruit name may just be a flavour or a preserve.
    fruit_flavour =
      title =~
        ~r/^(?:bio |100% )?(?:frutti di bosco|fragole|mirtilli|lamponi|pere|mele|arance|limoni|mandarini|kiwi|banane|more di rovo)(?: bio| italian[ie])?$/iu

    whole_food?(title) and
      (not fruit_flavour or
         Enum.any?(categories, &(&1 in ~w(en:fresh-fruits en:frozen-fruits en:fruits)))) and
      not ((record["code"] || "") =~ ~r/^97[789]\d{10}$/) and
      not ((record["brands"] || "") =~
             ~r/\b(?:gelateria|latteria|caseificio|salumificio|macelleria|yogurt|gelato|gelati|pasticceria|birrificio)\b/iu) and
      not Enum.any?(
        categories,
        &(&1 =~
            ~r/(?:flavors|flavours|syrups|beer|infant|sauces-with|snack-bars|protein-powders|lollipops|sorbets|dairy|cheeses|sausages|meat|fishes|seafood|egg-pastas|meals|desserts|ice-creams|stuffed|chocolates|sweets|candies|biscuits|cakes|bars|pastries|sandwiches|pizzas|spreads|cosmetics|beauty|personal-care|pet-food|cleaning|supplements|flavoured|yogurts|confectioneries)/iu)
      ) and
      not Enum.any?(
        List.wrap(record["generic_name_all"]) ++ List.wrap(record["product_name_all"]),
        &(&1 =~ @compound)
      )
  end

  # A short produce panel can describe the whole product even when it
  # includes a variety, processing method or a repetition of the brand.
  @produce ~r/^(?<crop>banane|bananito|castagne|avocado|cachi|pompelmi|kumquat|melone|dragon fruit|pinoli|indivia|pak choi|cipollotti|zenzero|iceberg|carotine|friarielli|songino)(?: cotte| sbucciate| e pelate| pelate| morbide| snack| rossi| gialletto| di cedro siberiano| belga| baby)*$/iu
  defp crop(text) do
    text
    |> String.downcase()
    |> String.replace(~r/\bginger\b/u, "zenzero")
    |> String.replace(~r/\bkumqat\b/u, "kumquat")
    |> String.replace(~r/\bpack choi\b/u, "pak choi")
    |> String.replace(~r/\bfriarelli\b/u, "friarielli")
    |> String.replace(~r/\bcastagna\b/u, "castagne")
    |> String.replace(~r/\bbaby iceberg\b/u, "iceberg")
  end

  defp same_crop?(title, panel, brand) do
    text = crop(panel) |> String.replace(~r/,\s+/u, " ")
    brand = crop(brand || "")
    core = if brand == "", do: text, else: String.replace_suffix(text, " " <> brand, "")

    case Regex.named_captures(@produce, core) do
      %{"crop" => crop} ->
        String.contains?(crop(title), crop)

      _ ->
        # A brand in the listing can differ from the producer field.
        case Regex.run(~r/^banane (\p{L}+)$/u, text) do
          [_, producer] -> String.starts_with?(crop(title), producer <> ", banane ")
          _ -> false
        end
    end
  end

  # "Da forno" describes an intended use on the produce counter, but not
  # necessarily in the freezer or deli. Require a loose sale by weight and
  # an unambiguous produce department, including when the shop uses menus.
  defp loose_vegetables?(row, plain, leaf) do
    department =
      (leaf == "" and row["menus"] == ["verdura"]) or
        leaf =~ ~r/^(?:verdura|verdure fresche|ortaggi freschi)$/iu

    department and row["variable_weight"] in [true, 1] and
      row["unit_of_measure"] in ["kg", "g"] and
      plain =~
        ~r/^(?:patat(?:e|ine) (?:da forno|da lessare|per arrosto)|(?:minestrone|misto di ortaggi) intero(?: confezionato)?)$/u
  end

  # A simple pasta format must be sold as semolina pasta. Accept only
  # origin, cut and package attributes, never a filling, dressing or dish.
  defp plain_semolina?(plain, leaf) do
    leaf =~ ~r/^pasta (?:fresca )?di semola(?: di grano duro)?$/iu and
      plain =~
        ~r/^(?:testarol[oi]|trofie|orecchiette|strozzapreti|cavatelli|strascinati)(?: (?:di pontremoli|di sori|pugliesi|liguri|lucani))?(?: inter[oei]| tagliat[oei]| in vaschetta)*$/u
  end

  # A supermarket title can include a product line and texture descriptors.
  # Without a tomato aisle accept only an explicit plain passata title.
  defp rustic_passata?(plain, leaf) do
    (leaf == "" or leaf =~ ~r/^passate(?: e concentrati)?$/iu) and
      plain =~
        ~r/^(?:(?:cuore|sapore|tradizione) italian[ao] )?passata (?:di pomodoro )?(?:rustica|corposa|vellutata|verace)(?:, (?:corposa|densa|gustosa|rustica|vellutata)(?: e (?:corposa|densa|gustosa|rustica|vellutata))?)?$/u
  end

  def evidence(row) do
    title = String.trim(row["name"])
    sale = String.trim(row["sales_name"] || "")
    leaf = (row["category"] || "") |> String.split("/") |> List.last() |> String.trim()

    panel =
      (row["ingredients"] || "")
      |> ArchiveRecovery.without_traces()
      |> String.trim()
      |> String.trim_trailing(".")

    name = title <> " " <> sale

    cond do
      panel == "" and sale =~ ~r/^sale da cucina$/iu and
        title =~ ~r/\b(?:fleur de sel|fior di sale|sale)\b/iu and not (leaf =~ @compound) ->
        :simple

      panel == "" and sale == "" and
        ("verdura" in List.wrap(row["menus"]) or leaf =~ ~r/^verdura$/iu) and
          title =~
            ~r/^broccolett[oi](?: puglies[ie])?(?: confezionat[io])?(?: \d+(?:[.,]\d+)?\s*(?:g|kg))?$/iu ->
        :simple

      name =~ ~r/\bbicarbonato di sodio\b/iu and
          panel =~ ~r/^carbonato acido di sodio(?: e500ii)?$/iu ->
        :panel

      sale =~ ~r/^preparato per acqua da tavola$/iu and
          panel =~
            ~r/^carbonato acido di sodio \(E500\)(?:; acido (?:malico|citrico|tartarico)[^;]*)+$/iu ->
        :panel

      title =~ ~r/^aroma (?:limone|vaniglia|arancia|mandorla)$/iu and
          panel =~ ~r/^aromi naturali(?:; senza glutine)?$/iu ->
        :panel

      title =~ ~r/\btè\b/iu and sale =~ ~r/^collezione di tè (?:neri|verdi) assortiti\b/iu and
        panel == "" and not (name =~ ~r/\b(?:chai|latte|miele|crema|caramello|cioccolato)\b/iu) ->
        :simple

      # Retail headlines can continue with suggested uses after a complete
      # spice name. Do not read those uses as the food itself.
      panel == "" and sale == "" and not (leaf =~ @compound) and
          title =~
            ~r/^(?:[\p{L} '’.-]+, )?(?:cannella macinata|semi di finocchio|pepe nero|noce moscata|paprika dolce|origano|curcuma), (?:spezia\b|ideale per\b)/iu ->
        :simple

      (name =~ @compound and
         not (panel =~ ~r/^castagne snack$/iu and title =~ ~r/\bcastagne snack\b/iu)) or
        leaf =~ @compound or
          (row["category"] || "") =~
            ~r/\b(?:gelati|past[ae] ripien[ae]|cioccolato|caramelle)\b/iu ->
        nil

      title =~ ~r/\bchiodi di garofano\b/iu and
          panel =~
            ~r/^chiodi di garofano(?: interi| essiccati| bio)*(?:; eugenia caryophyllus(?: bio)?)?$/iu ->
        :panel

      panel != "" and same_crop?(title, panel, row["brand"]) ->
        :panel

      panel =~ ~r/^composizione bianco\s*\/\s*verde$/iu and
          title =~ ~r/^rosette di cavolfiore e broccolo\b/iu ->
        :simple

      panel =~ ~r/^olio extra ?vergine di oliva(?: \p{L}+)? (?:igp|dop)(?: \p{L}+)?$/iu and
          title =~ ~r/\bolio extra ?vergine di oliva\b/iu ->
        :panel

      panel in ["", "Vedere etichetta"] ->
        if simple?(title, sale, leaf, row), do: :simple

      name =~ ~r/\b(?:infus[oi]|tisan[ae]|miscela di erbe)\b/iu and panel =~ @botanicals ->
        :panel

      leaf =~ ~r/^(?:mele|pompelmi|agrumi)$/iu and
        title =~ ~r/^(?:melannurca|pompelmi|pomelo)\b/iu and
          panel =~
            ~r/^(?:categoria\s*:|agenti di rivestimento: (?:imazalil|tiabendazolo)[\s\-.a-z]+calibro:)/iu ->
        :simple

      name =~ ~r/\bscarola\b/iu and panel =~ ~r/^indivia scarola$/iu ->
        :panel

      name =~ ~r/\b(?:dolcificante|edulcorante)\b/iu and
          panel =~ ~r/\b(?:sucralosio|ciclamato di sodio|saccarina)\b/iu ->
        :panel

      name =~ ~r/\bagente lievitante\b/iu and
          panel =~ ~r/^agente lievitante: carbonati di (?:ammonio|sodio)\b/iu ->
        :panel

      true ->
        nil
    end
  end

  defp simple?(title, sale, leaf, row) do
    brand = row["brand"]

    plain =
      title
      |> String.downcase()
      |> String.replace_prefix(String.downcase(brand || "") <> ", ", "")
      |> String.replace_prefix(String.downcase(brand || "") <> " - ", "")
      |> String.replace_prefix(String.downcase(brand || "") <> " ", "")
      |> String.replace(~r/\s+\d+(?:[.,]\d+)?\s*(?:kg|g|ml|l)$/u, "")
      |> String.replace(~r/ confezionati[l1] kg$/u, "")

    plain =
      plain
      |> String.replace(~r/^,\s*/u, "")
      |> String.replace(
        ~r/,?\s+\d+(?:[.,]\d+)?\s*(?:kg\.?|gr?\.?|grammi|ml|l)(?:,\s*cat\.? [i1]+)?$/u,
        ""
      )
      |> String.trim_trailing(",")
      |> String.replace(~r/^(sesamo|girasole|lino|papavero|chia|finocchio) semi$/u, "semi di \\1")

    # Product descriptions with missing ingredient panels can only enter
    # here if no independent description suggests a different preparation.
    item = String.replace(plain, ~r/\s+(?:da|[-–])$/u, "")

    simple_listing =
      sale == "" and row["description"] in [nil, ""] and
        (loose_vegetables?(row, item, leaf) or plain_semolina?(item, leaf) or
           rustic_passata?(item, leaf))

    simple_listing or tomato?(plain, leaf) or
      plain =~
        ~r/^(?:olio di semi di arachide|olio di cocco vergine|noci in guscio al naturale)(?: bio)?$/u or
      plain =~ ~r/^(?:linea \p{L}+, )?cumino macinato, confezione da \d+/u or
      whole_food?(sale) or whole_food?(plain) or
      sale =~ ~r/^sale alimentare(?: estratto [^,]+)?(?:, non trattato)?$/iu or
      sale =~
        ~r/^patat[ae] (?:ross[ae] )?(?:da consumo |a )?pasta (?:e buccia )?(?:gialla|bianca|soda)(?: da consumare con la buccia)?$/iu or
      sale =~
        ~r/^(?:portobello )?funghi (?:coltivati )?(?:pleurotus eryngii|agaricus bisporus)\b/iu or
      sale =~ ~r/^100% succo di \p{L}+(?: da concentrato)?$/iu or
      (plain =~ ~r/^yerba mat[eè]\b/u and sale =~ ~r/ilex paraguayensis/iu) or
      sale =~ ~r/^denominazione legale: [a-z] - riso \w+ parboiled\b/iu or
      (plain =~ ~r/^(?:\p{L}+ )?(?:misto di verdure confezionat[ae]|litchees)$/u and sale == "") or
      (List.last(String.split(plain, " - ")) =~ @nuts and plain =~ ~r/^mix\b/u)
  end

  # Only the leaf can disambiguate "polpa". The parent also contains prepared sauces.
  defp tomato?(plain, leaf) do
    leaf =~
      ~r/^(?:polpe|pelati|passate|concentrati|pomodori pelati)(?: e (?:pelati|concentrati|polpe))?$/iu and
      plain =~
        ~r/^(?:polpa|passata|pelati|concentrato)(?: fine| rustica| classica| la classica| di pomodoro|(?: di)? (?:puglia|sicilia|toscana|campania|emilia)| bio| nichel free| italiana| extrafine)*$/u
  end
end
