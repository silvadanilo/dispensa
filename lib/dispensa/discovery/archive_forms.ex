defmodule Dispensa.Discovery.ArchiveForms do
  @moduledoc """
  Narrow exceptions for the OFF archive. With no transcribed ingredients,
  recognise the entire product name and its method together. These rules
  never supply ingredient text or nutritional values.
  """

  @marks %{
    "en:european-vegetarian-union-vegan" => "V-Label Vegan",
    "en:the-vegan-society" => "The Vegan Society",
    "it:icea-bio-vegan" => "ICEA Bio Vegan",
    "en:veganok" => "VEGANOK"
  }
  def mark(tags), do: Enum.find_value(tags, &@marks[&1])

  @oil ~r/^olio (?:extra ?vergine (?:di oliva|d'oliva)|(?:di oliva|d'oliva) extra ?vergine)(?: 100% italiano| italiano| biologico| bio| estratto a freddo)*$/u
  @seed_oil ~r/^olio (?:di )?(?:semi (?:di )?)?(girasole|arachid[ei]|mais|soia)(?: alto ?oleico| biologico)*$/u
  @rice ~r/^riso(?: basmati| arborio| carnaroli| parboiled| ribe| roma| originario| thai| jasmine| tondo| a grani lunghi| vialone nano| nano vialone veronese igp| superfino| nero| rosso| integrale| semi integrali| semilavorato| bianco| italiano)*$/u
  @grains ~r/^(?:farro(?: monococco| dicocco)?(?: perlato| decorticato| integrale)?|orzo (?:perlato|decorticato|mondo|in chicchi)|miglio(?: decorticato)?|grano saraceno(?: decorticato)?|quinoa(?: integrale| bianca| rossa| tricolore)?|bulgur)(?: bio)?(?: italiano)?$/u
  @split ~r/^(?:fave (?:sgusciate|decorticate|spezzate)|piselli(?: verdi)? (?:spezzati|decorticati))$/u
  @lentils ~r/^lenticchi[ae](?: rosse| gialle| verdi| nere| marroni| secche| decorticate| piccole| grandi)*$/u
  @puffed ~r/^(?:amaranto|avena|riso(?: integrale)?|farro|orzo|miglio(?: decorticato)?|quinoa|grano saraceno) soffiat[oa]$/u

  defp normalize(text) do
    text
    |> String.downcase()
    |> String.replace("’", "'")
    |> String.replace(~r/^(?:bio |100% )| (?:bio|biologic[oaie])$/u, "")
  end

  def single(%{"ingredients" => "", "name" => name, "unit" => unit}) when is_binary(name) do
    n = normalize(name)

    cond do
      n =~ @oil and unit in ["g", "ml"] ->
        {:oil, "olio extravergine di oliva"}

      n =~ @seed_oil and unit in ["g", "ml"] ->
        {:oil, n}

      unit != "g" ->
        nil

      n =~ @puffed ->
        {:puffed, n}

      n =~ @grains ->
        grain(n)

      n =~ @rice ->
        rice(n)

      n =~ @lentils ->
        lentils(n)

      n =~ @split ->
        {:dry_split_pulses, first(n)}

      n == "farina di ceci" ->
        {:chickpea_flour, n}

      n =~ ~r/^farina di grano tenero(?: integrale| tipo (?:0|00|1|2))?$/u ->
        {:pan_bread, "pane in padella"}

      n =~ ~r/^farina di mais (?:bramata|per polenta)$/u ->
        {:polenta, "polenta"}

      n =~ ~r/^fiocchi (?:di |d')avena(?: integrali)?$/u ->
        {:oats, "fiocchi di avena"}

      n =~ ~r/^(mandorle|nocciole|noci) (?:sgusciate|pelate)$/u ->
        {:nuts, first(n)}

      n in ["pinoli", "pinoli sgusciati", "pinoli mediterranei"] ->
        {:nuts, "pinoli"}

      n in ["pistacchi sgusciati", "granella di pistacchi"] ->
        {:pistachios, "pistacchi"}

      n in ["anacardi", "anacardi tostati"] ->
        {:cashews, "anacardi"}

      n in [
        "fichi secchi",
        "uva sultanina",
        "uvetta",
        "uva passa",
        "albicocche secche denocciolate",
        "prugne secche denocciolate",
        "mango essiccato",
        "mele essiccate",
        "ananas essiccato"
      ] ->
        {:dried_fruit, n}

      n in ["datteri denocciolati", "datteri secchi denocciolati"] ->
        {:dates, "datteri"}

      n in [
        "fiocchi avena",
        "fiocchi di avena integrale",
        "fiocchi d'avena integrale",
        "fiocchi d'avena piccoli",
        "fiocchi di avena piccoli"
      ] or String.downcase(name) == "fiocchi di avena integrali e biologici" ->
        {:oats, "fiocchi di avena"}

      n in ["grano saraceno in chicchi", "chicchi di grano saraceno"] ->
        {:dry_grain, n}

      n in ["cacao amaro in polvere", "cacao amaro"] ->
        {:cocoa, "cacao amaro"}

      n =~ ~r/^semi di (?:chia|sesamo|girasole|zucca sgusciati|canapa decorticati)$/u ->
        {:seeds, n}

      true ->
        nil
    end
  end

  def single(_), do: nil

  @doc """
  A finished food known from its name and from a vegan mark or a vegan claim
  printed on its package. The claim settles that it is vegan, nothing else.
  """
  def labelled(food), do: certified(food) || written(food)

  @bio ~r/\b(?:bio|biologic(?:o|a|i|he)|vegan[oaie]?|100% vegetale)\b/u

  # The package says that the food is vegan. Its form still comes from the
  # whole name, and the usual bounds on its figures apply afterwards.
  defp written(%{"archive" => true, "ingredients" => "", "name" => name, "unit" => unit} = f)
       when is_binary(name) do
    if f["vegan_claim"] in ["nome", "confezione"] or f["vegan_mark"] in Map.values(@marks) do
      n = clean(name)
      if unit == "ml", do: poured(n), else: served(n, f)
    end
  end

  defp written(_), do: nil

  defp clean(name) do
    name
    |> String.downcase()
    |> String.replace("’", "'")
    |> String.replace(@bio, " ")
    |> String.replace(~r/\s+/u, " ")
    |> String.trim(" ")
  end

  # Mixes, savoury bakes and crisps that share a noun with the finished food.
  @unfinished ~r/\b(?:preparat[oi]|mix|impasto|base per|per|rolls?|chips|snack|snak|topping|insalata|crostin[oi]|al tofu|scherzo|migas|farcit[aeo]|slim|polvere)\b/u

  @juices %{
    "orangen saft" => "succo di arancia",
    "apfel mango saft" => "succo di mela e mango",
    "saft apfel himbeer" => "succo di mela e lampone"
  }

  defp poured(n) do
    cond do
      n =~ ~r/^(?:altro barista avena|barista avena|avena (?:drink|da bere)|bevanda all'avena)$/u ->
        {:drink, "avena"}

      n in ["soia da bere", "soia calcio da bere", "soia con calcio", "spar bebida de soja"] ->
        {:drink, "soia"}

      n == "latte di riso" ->
        {:drink, "riso"}

      n in ["latte di mandorla", "bevanda alla mandorla di sicilia"] ->
        {:drink, "mandorla"}

      n == "panna vegetale soia" ->
        {:cooking_cream, "panna vegetale"}

      n == "olio extra vergine" ->
        {:oil, "olio extravergine di oliva"}

      juice = @juices[n] ->
        {:fruit_juice, juice}

      true ->
        nil
    end
  end

  # The whole name, so that a pasta sold with its sauce is left out.
  @shapes ~r/^(?:pasta|mezze maniche|mezze penne|penne(?: rigate)?|fusilli|fusilloni|spaghetti|maccheroni|tagliatelle|protein pasta(?: penne)?)(?: (?:di|100%|31%|farina|integrali|senza grano|senatore cappelli|bianco|lenticchie|rosse|piselli|ceci|fave|fagioli neri|trevisan|farro|mais|sorgo|avena|oat))*$/u

  defp served(n, f) do
    # Below this a dry bake has figures that do not add up.
    dry = f["kcal"] >= 380

    cond do
      n =~ ~r/^(?:mini )?(?:taralli|tarallini)(?! .*\b(?:cioccolato|dolci|zucchero)\b)(?: |$)/u and
          dry ->
        {:crackers, first(String.replace_prefix(n, "mini ", ""))}

      n =~
        ~r/^crackers?(?: con grano duro s\. cappelli papavero e curcuma| multicereali| integrali al farro| senza lievito)?$/u and
          dry ->
        {:crackers, "cracker"}

      n == "grissini tipo torinesi" ->
        {:crackers, "grissini"}

      n =~ ~r/^fette biscottate(?: di farro)?(?: integrali| classiche)?$/u and
          (f["salt"] || 0) <= 3 ->
        {:rusks, "fette biscottate"}

      n =~ ~r/^(?:gallette di farro|gallette di grano antico timilia|rice cakes)$/u ->
        {:cakes, if(n == "rice cakes", do: "gallette di riso", else: n)}

      n =~ ~r/^(?:biscotti|frollini)(?: 6 cereali e semi| variè multicereali)?$/u ->
        {:cookies, "biscotti"}

      n =~ @shapes and f["protein"] >= 5 ->
        {:pasta, pasta_label(n)}

      n =~ ~r/^(?:pane (?:di segale|com cereali)|pan bauletto|superpane)\b/u ->
        {:bread, if(n =~ "integrale", do: "pane integrale", else: "pane")}

      n =~ ~r/^(?:senza zuccheri aggiunti )?granola\b/u ->
        {:cereal, "granola"}

      n =~ ~r/^barrett[ae]\b|\bbar\b/u and not Regex.match?(~r/\bbox\b/u, n) ->
        {:bar, "barretta"}

      n =~ ~r/^(?:maionese(?: vegetale| di riso)?|mayo(?: soy| di riso)?|majo|mayonese veg)$/u ->
        {:mayo, "maionese vegetale"}

      n =~ ~r/^pesto(?: al basilico)?$/u ->
        {:pesto, n}

      n =~ ~r/^(?:sugo|ragù|ragu)\b/u or n =~ ~r/^bolognese(?: con soia)?$/u ->
        {:ready_sauce, if(n =~ ~r/^sugo/u, do: n, else: "ragù vegetale")}

      n =~ ~r/^pass(?:ata|\.) (?:rustica|di pomodoro)\b/u ->
        {:sauce, "pomodoro"}

      n =~
          ~r/^(?:affettat[oi]|affetato|veg fette|petali)\b/u ->
        {:slices, "affettato vegetale"}

      n =~ ~r/^(?:mini ?|soy ?|tofu)?burger\b|^the wonder burger$/u ->
        {:patty, "burger vegetale"}

      n =~ ~r/^cotolette\b/u ->
        {:patty, "cotolette vegetali"}

      n =~ ~r/^polpettine vegetali\b/u ->
        {:patty, "polpette vegetali"}

      n =~ ~r/^falafel(?: di ceci)?$/u ->
        {:falafel, "falafel"}

      n =~ ~r/^(?:veggie )?tofu[ -]*(?:al naturale)?$/u ->
        {:tofu, "tofu"}

      n == "tempeh" ->
        {:tempeh, "tempeh"}

      n =~ ~r/^s[ae]itan(?: alla piastra| rustico| tradizionale)?$/u ->
        {:strips, "seitan"}

      n in ["hummus ceci", "hummus piccante", "hummus curry", "argeta humus natur"] ->
        {:hummus, "hummus"}

      n =~ ~r/^(?:bocconcini|granulare) di soia$/u ->
        {:textured_protein,
         if(n =~ "granulare", do: "granulare vegetale", else: "bocconcini vegetali reidratati")}

      n =~ ~r/^cioccolato (?:extra )?fondente(?: extra)?(?: \d+%)?$/u ->
        {:chocolate, "cioccolato fondente"}

      n =~ ~r/^marmellata(?: di arance di sorrento)?$/u ->
        {:compote, if(n == "marmellata", do: n, else: "marmellata di arance")}

      n =~ ~r/^tahin\b/u ->
        {:tahini, "tahina"}

      f["protein"] >= 15 and f["fat"] >= 40 ->
        spread(n)

      true ->
        finished(n)
    end
  end

  @doc """
  A finished food recognised by the noun of its name, whatever its flavour.
  The limits on its figures decide whether it is really that food: tortilla
  chips and hummus crisps are not a wrap or a dip.
  """
  def finished(%{"name" => name, "unit" => "g"}) when is_binary(name), do: finished(clean(name))
  def finished(%{}), do: nil

  def finished(n) when is_binary(n) do
    if not Regex.match?(@unfinished, n), do: main_food(n) || sweet(n)
  end

  defp main_food(n) do
    cond do
      n =~
          ~r/^(?:mini )?(?:piadin[ae]|tortillas? wrap|(?:corn )?wraps?|wheat flours? tortilla|protein tortillas?)\b/u ->
        {:wrap, if(n =~ "integral", do: "piadina integrale", else: "piadina")}

      n =~
          ~r/^(?:il poeta )?(?:gnocchi|gnocchetti)\b(?!.*\b(?:sard[io]|rag[uù]|sugo|pomodoro|ripieni)\b)/u ->
        {:gnocchi, gnocchi(n)}

      n =~ ~r/burgers?\b/u ->
        {:patty, "burger vegetale"}

      n =~ ~r/^(?:cotolett[ae]|s[ae]itan alla milanese|(?:vegane )?nuggets)\b/u ->
        {:patty, "cotolette vegetali"}

      n =~ ~r/^polpett(?:e|ine)\b/u ->
        {:patty, "polpette vegetali"}

      n =~ ~r/^tofu affumicato\b/u ->
        {:smoked_tofu, "tofu affumicato"}

      n =~ ~r/^tofu naturale$/u ->
        {:tofu, "tofu"}

      n =~ ~r/^tofu (?:all[ae]|al|ai|agli|con|caprese)\b/u and String.length(n) <= 34 ->
        {:herb_tofu, n}

      n =~ ~r/^tempeh\b/u ->
        {:tempeh, "tempeh"}

      n =~ ~r/^s[ae]itan (?:al )?(?:naturale|fum[eé]|affumicato|grigliato)$/u ->
        {:strips, "seitan"}

      n =~ ~r/^(?:straccetti|scaglie|super muscolo)\b/u ->
        {:strips, "straccetti vegetali"}

      n =~ ~r/^falafel\b/u ->
        {:falafel, "falafel"}

      n =~ ~r/^hummus\b/u ->
        {:hummus, "hummus"}

      n =~ ~r/^pesto\b/u ->
        {:pesto, pesto(n)}

      n =~ ~r/^tarall(?!.*\b(?:cioccolato|dolci|zucchero)\b)/u ->
        {:crackers, "taralli"}

      n =~ ~r/\bgranola\b/u ->
        {:cereal, "granola"}

      n =~ ~r/^(?:basis )?muesli\b/u ->
        {:cereal, "muesli"}

      n =~ ~r/^crema (?:di|d') ?arachidi\b/u ->
        {:peanut, "crema di arachidi"}

      n =~ ~r/^crema di carciof[oi]\b/u ->
        {:savory_spread, "crema di carciofi"}

      n =~ ~r/^vellutata\b/u ->
        {:ready_soup, soup(n)}

      true ->
        nil
    end
  end

  defp pesto(n) do
    cond do
      n =~ ~r/basilico|genovese/u -> "pesto al basilico"
      n =~ "rosso" -> "pesto rosso"
      n =~ "finocchietto" -> "pesto al finocchietto"
      n =~ ~r/^pesto di noci\b/u -> "pesto di noci"
      true -> "pesto"
    end
  end

  defp soup(n) do
    case Regex.run(~r/\b(zucca|carciofi|asparagi)\b/u, n) do
      ["zucca" | _] -> "vellutata di zucca"
      ["carciofi" | _] -> "vellutata di carciofi"
      ["asparagi" | _] -> "vellutata di asparagi"
      nil -> "vellutata di verdure"
    end
  end

  defp gnocchi(n) do
    case Regex.run(~r/\b(?:alla zucca|al cavolfiore)\b/u, n) do
      [flavour] -> "gnocchi " <> flavour
      nil -> if n =~ "patat", do: "gnocchi di patate", else: "gnocchi"
    end
  end

  # Not a piece of a dish, but fine as a dessert.
  defp sweet(n) do
    cond do
      n =~ ~r/\bsorbetto\b/u ->
        {:ice_cream, "sorbetto" <> flavour(n)}

      n =~ ~r/\b(?:gelat[oi]|ministecco)\b/u ->
        {:ice_cream, "gelato" <> flavour(n)}

      n =~ ~r/^ghiaccioli?o?\b/u ->
        {:ice_cream, "ghiacciolo" <> flavour(n)}

      n =~ ~r/^(?:mini )?(?:brioche|croissant|cornett[oi])\b(?!.*\b(?:style|riso)\b)/u ->
        {:pastry, "cornetto" <> flavour(n)}

      n =~ ~r/^crostatin[ae]\b/u ->
        {:pastry, "crostatina" <> flavour(n)}

      n =~ ~r/^(?:crostata|torta)\b/u ->
        {:pastry, hd(String.split(n)) <> flavour(n)}

      n =~ ~r/^muffins?\b/u ->
        {:pastry, "muffin" <> flavour(n)}

      n =~ ~r/^(?:le gel[ée]es )?(?:caramelle|gommose|bonelle)\b/u ->
        {:candy, "caramelle"}

      n =~ ~r/^tiramisù\b/u ->
        {:plant_dessert, "tiramisù"}

      n =~ ~r/^budino\b/u ->
        {:plant_dessert, "budino" <> flavour(n)}

      n =~ ~r/\bdessert\b/u ->
        {:plant_dessert, "dessert" <> flavour(n)}

      n =~ ~r/\bshake\b/u ->
        {:shake, "shake"}

      true ->
        nil
    end
  end

  @flavours [
    {~r/cioccolat|cacao|chocolate|fondente/u, " al cioccolato"},
    {~r/pistacchio/u, " al pistacchio"},
    {~r/nocciol|gianduia/u, " alla nocciola"},
    {~r/caramello/u, " al caramello"},
    {~r/cocco/u, " al cocco"},
    {~r/vaniglia/u, " alla vaniglia"},
    {~r/limone/u, " al limone"},
    {~r/aranci/u, " all’arancia"},
    {~r/albicocc/u, " all’albicocca"},
    {~r/fragola/u, " alla fragola"},
    {~r/mirtill/u, " ai mirtilli"},
    {~r/frutti di bosco/u, " ai frutti di bosco"},
    {~r/melagrana/u, " alla melagrana"},
    {~r/mango/u, " al mango"},
    {~r/\bmele\b/u, " di mele"}
  ]
  defp flavour(n), do: Enum.find_value(@flavours, "", fn {word, label} -> n =~ word && label end)

  @flours ~r/\b(lenticchie rosse|lenticchie|piselli|ceci|fave|fagioli neri|mais|sorgo|avena)\b/u
  defp pasta_label(n) do
    case Regex.run(@flours, n) do
      [_, flour] -> "pasta di #{flour}"
      nil -> if n =~ "protein", do: "pasta proteica", else: "pasta"
    end
  end

  # High protein and fat mean that the jar is nearly all nuts.
  defp spread(n) do
    cond do
      n =~ ~r/\bpeanut (?:cream|butter)\b(?!.*\bbar\b)/u -> {:peanut, "crema di arachidi"}
      n =~ ~r/\balmond cream$/u -> {:nut_spread, "crema di mandorle"}
      n == "pistachio cream" -> {:nut_spread, "crema di pistacchi"}
      n == "crema nocciola" -> {:nut_spread, "crema di nocciole"}
      true -> nil
    end
  end

  # A named vegan mark reported by OFF can support these specific finished
  # products. A generic vegan tag is insufficient for a mixed recipe.
  def certified(%{
        "archive" => true,
        "barcode" => "4056289451893",
        "name" => "Falafel",
        "ingredients" => "",
        "vegan_mark" => "V-Label Vegan",
        "unit" => "g",
        "label_revision" => 1_774_912_820
      }),
      do: {:falafel, "falafel"}

  def certified(%{
        "archive" => true,
        "barcode" => "4335619023314",
        "name" => "Mini cake",
        "label_revision" => 1_774_922_791,
        "ingredients" => "",
        "vegan_mark" => "V-Label Vegan",
        "unit" => "g",
        "pack" => size
      })
      when size == 150 do
    {:mini_cake, "mini cake"}
  end

  def certified(%{
        "archive" => true,
        "brand" => brand,
        "vegan_mark" => mark,
        "ingredients" => "",
        "unit" => "ml",
        "name" => name
      })
      when is_binary(name) and is_binary(brand) and brand != "" do
    if mark in Map.values(@marks) do
      case normalize(name) do
        "riso bevanda vegetale" -> {:drink, "riso"}
        "succo mirtillo" -> {:fruit_juice, "succo di mirtillo"}
        "succo e polpa pesca" -> {:fruit_juice, "succo di pesca"}
        _ -> nil
      end
    end
  end

  def certified(%{
        "archive" => true,
        "brand" => brand,
        "vegan_mark" => mark,
        "ingredients" => "",
        "unit" => "g",
        "name" => name
      })
      when is_binary(name) and is_binary(brand) and brand != "" do
    if mark in Map.values(@marks) do
      n = normalize(name)

      cond do
        n =~
            ~r/^gallette di (?:mais|riso|farro|grano saraceno|grano kamut)(?: integrale| e riso| e quinoa)?$/u ->
          {:cakes, n}

        n =~
            ~r/^(?:tarallini|taralli|crackers?|grissini)(?: integrali| gusto classico| al rosmarino| al sesamo| al finocchio| con finocchio)?$/u ->
          {:crackers, n}

        n =~ ~r/^fette biscottate(?: integrali| di farro| di farro integrale| ai cereali)?$/u ->
          {:rusks, "fette biscottate"}

        n =~ ~r/^(?:biscotti|frollini)(?: integrali| di farro| al cacao| di avena| ai cereali)?$/u ->
          {:cookies, n}

        n =~
            ~r/^(?:fusilli|penne|spaghetti|sedanini|maccheroni|pasta) di (?:lenticchie(?: rosse)?|piselli(?: verdi)?|ceci|farro|grano saraceno|mais|riso)$/u ->
          {:pasta, n}

        n in ["tofu", "tofu al naturale", "tofu bio al naturale"] ->
          {:tofu, "tofu"}

        n in ["seitan", "seitan al naturale", "seitan alla piastra"] ->
          {:strips, "seitan"}

        true ->
          packaged(n)
      end
    end
  end

  def certified(_), do: nil

  # With a specific certification, recognise the form of a finished food
  # only. Neither its flavour nor the mark establishes a list of ingredients.
  @dry_shapes ~r/^(?:pasta|penne|mezze penne|fusilli|spaghetti|maccheroncini|mezzi rigatoni|paccheri|gancetti|tortiglioni)(?: - pasta)? (?:100% |con |di |al )?(?:farin[ae] (?:di )?)?(?:lenticchie(?: rosse)?|piselli|ceci|multi legumi|mais e riso|riso|avena|grano saraceno|grano duro cappelli|timilia|kamut|farro)(?: integral[ei])?$/u
  defp packaged(n) do
    cond do
      n =~ @dry_shapes or
          n in [
            "penne",
            "spaghetti",
            "pasta senza glutine",
            "pasta senza glutine di mais e riso",
            "spaghetti integrali di grano duro cappelli",
            "pasta con farina di amaranto",
            "pasta con farina di amaranto teff e quinoa",
            "pasta alla canapa",
            "pasta con spirulina",
            "fusilli tricolore con quinoa",
            "fusilli mais bianco gusto curcuma e pepe nero"
          ] ->
        {:pasta, n}

      n == "pasta fresca di semola di grano duro" ->
        {:fresh_pasta, "pasta fresca"}

      n in [
        "cous cous",
        "cous cous integrale",
        "cous cous di farro",
        "cous cous integrale di grano duro"
      ] ->
        {:couscous, "cous cous"}

      n =~
          ~r/^(?:mini )?(?:gallette|cialde)(?: bio)?(?: di)? (?:mais|riso|quinoa|con legumi|con quinoa)(?: integrale| e soia| & mais| e mais)?$/u ->
        {:cakes, n}

      n =~
          ~r/^(?:mini )?(?:crackers?|grissini|tarallini) (?:con cereali|bio leggeri|integrali di grano duro cappelli|quinoa & chia|al pomodoro|con quinoa soffiata|di riso integrali|quinoa e curcuma|all'olio d'oliva|senza sale aggiunto|tipo torinesi con rosmarino|lenticchie rosse|limone e pepe)$/u ->
        {:crackers, n |> String.replace_prefix("mini ", "") |> first()}

      n =~ ~r/^fette biscottate (?:bio integrali a pasta madre|con grano kamut|farro)$/u ->
        {:rusks, "fette biscottate"}

      n in [
        "novellini",
        "novellini con gocce di cioccolato",
        "novellini di farro",
        "novellini senatore cappelli"
      ] ->
        {:cookies, "biscotti"}

      n =~
        ~r/^(?:vegan )?(?:biscotti|frollini?) (?:al(?:la|le|lo|i)? |con |di |all'|integrali |rustici |farro |limone|nocciole|grano duro|exstradark|dolci )/u and
          not Regex.match?(
            ~r/\b(preparato|impasto|crudi|cottura|da forno|polvere|surgelati|gelato|per|cuocere)\b/u,
            n
          ) ->
        {:cookies, "biscotti"}

      n in [
        "pane a fette senza glutine",
        "pane tramezzino",
        "american sandwich pane integrale",
        "pane azzimo",
        "pane azzimo morbido integrale",
        "american sandwich pane bianco",
        "pane di segale e semi di girasole"
      ] ->
        {:bread, if(n =~ "integrale", do: "pane integrale", else: "pane")}

      n in [
        "muesli con avena",
        "muesli al cacao",
        "crunchy muesli con cocco e cacao",
        "avena crunchy muesli bio con nocciole",
        "avena crunchy",
        "fiocchi avena peanut butter",
        "fiocchi di mais",
        "fiocchi di riso con mais e frutti rossi"
      ] ->
        {:cereal, n}

      n in [
        "crema di arachidi",
        "crema di mandorle",
        "crema di mandorle bianca",
        "crema di anacardi"
      ] ->
        {:nut_spread, n}

      n in [
        "hummus",
        "hummus ceci",
        "hummus di ceci",
        "hummus di borlotti",
        "hummus di ceci con sesamo",
        "hummus di ceci con curcuma e sesamo",
        "hummus bio con curcuma",
        "hummus guacamole",
        "hummus light",
        "hummus al curry"
      ] ->
        {:hummus, n}

      n in ["maionese vegana", "maionese di quinoa", "maionese di riso", "maionese vegetale"] ->
        {:mayo, "maionese vegetale"}

      n in [
        "passata di pomodoro",
        "polpa di pomodoro",
        "passata verace",
        "passata rustica",
        "passata extrafine",
        "passata exstrafine"
      ] ->
        {:sauce, "pomodoro"}

      n == "tofu affumicato" ->
        {:smoked_tofu, n}

      true ->
        nil
    end
  end

  defp first(name), do: hd(String.split(name))

  defp grain(n) do
    if n =~ ~r/^(farro|orzo)\b.*\b(integrale|mondo|decorticato)\b/u,
      do: {:slow_grain, n},
      else: {:dry_grain, n}
  end

  defp rice(n) do
    cond do
      n =~ ~r/\bintegral[ei]\b/u -> {:slow_grain, n}
      n == "riso basmati" -> {:rice, "basmati"}
      true -> {:rice, n}
    end
  end

  defp lentils(text) do
    if text =~ ~r/decorticat|sgusciat|descascarad/u,
      do: {:split_lentils, "lenticchie"},
      else: {:dry_lentils, "lenticchie"}
  end

  @pasta ~r/^(?:pasta(?: fresca| di semola)|trofie(?:tte)?|orecchiette|strozzapreti|troccoli|scialatielli|paccheri|pici|linguine|maccheroni|fusilli|penne|busiate|bucatini|calamarata|capellini|conchiglie|ditali|ditalini|eliche|fettucce|fusilloni|gnocchetti sardi|mafaldine|pennoni|pipette|spaghettini|tagliatelle|tagliolini|trenette|zitoni|gnocco sardo|malloreddus sardi|pipe rigate|elicoidali|cellentani|rigatini|ruote|gramigna)\b/u
  @semolina ~r/^(?:100% )?(?:semola|semolato)(?: integrale)? di (?:grano|frumento) duro\b/u
  @pastina ~r/^(?:barilla |gli |\d+ )?(?:stelline(?: integrali(?: biologiche)?)?|acini di pepe(?: n\.64)?|pastina semi di mela|filini|tempestina|corallini)$/u
  @pastina_panel ~r/^(?:semola(?: integrale)? di grano duro(?: biologico)?(?:, acqua)?|semoule de blé dur(?: de qualité supérieure)?(?:, eau)?)$/u
  @vegetables ~r/^(broccoli|spinaci|carote|cavolfiore|cavolfiori|fagiolini|zucchine|melanzane|peperoni|zucca|piselli)(?: a rosette| in cimette| a cimette| a rondelle| fini| extra fini| finissimi| novelli| in foglia| in foglie| a cubetti| grigliat[ei]| al vapore| surgelat[ei])*$/u

  # Names in the extract without the usual "succo di …" on both fields.
  # Match the entire panel so concentrates to dilute cannot slip through.
  @pressed %{
    {"granatapfelsaft", "granatapfelsaft"} => "melagrana",
    {"puro succo succo d'arancia senza polpa", "orange pressée"} => "arancia",
    {"succo succo di uva", "jus de raisin"} => "uva",
    {"succo di aronia", "100% succo di aronia"} => "aronia",
    {"succo di pompelmo", "pompelmo"} => "pompelmo",
    {"spremuta di mela torbido naturale", "mele, acido ascorbico"} => "mela",
    {"spremuta succo di sole", "succo d'arancia"} => "arancia",
    {"spremuta di pura melagrana", "melagrana 100%"} => "melagrana",
    {"spremuta di pura clementina", "clementina 100%"} => "clementina",
    {"100%spremuto succo d'arancia con polpa", "succo d'arancia, polpa di arancia 3%"} =>
      "arancia con polpa",
    {"spremuta di melagrana zenzero limone", "melagrana 97%, zenzero 2%, limone 1%"} =>
      "melagrana, zenzero e limone",
    {"succo di limone mela menta",
     "90% mela, 9% limone, 1% menta, antiossidante: acido ascorbico"} => "mela, limone e menta"
  }

  # Additional forms with a transcribed and analysed recipe. Return nil
  # for the ordinary Bands classifier, :review for an ambiguous preparation.
  def classify(f, name, ingredients) do
    n = normalize(name)
    text = ingredients |> String.replace(~r/[_*]/u, "") |> String.replace("’", "'")

    main =
      text
      |> String.split(~r/\b(?:può contenere|potrebbe contenere|may contain)\b/u, parts: 2)
      |> hd()

    k = f["kcal"]
    trimmed = main |> String.trim() |> String.trim_trailing(".")

    cond do
      n =~ ~r/^(farina|semola)\b.*\bper pasta\b/u or
          n <> " " <> main =~ ~r/\b(crud[ei]|in guscio|con guscio|con nocciolo)\b/u ->
        :review

      n =~ ~r/^farina (?:di grano tenero|di frumento|0{1,2}|manitoba|integrale)\b/u and
          main =~
            ~r/^farina (?:integrale )?di (grano tenero|frumento)(?: integrale)?(?: tipo ["']?(?:00|[012])["']?)?[., ]*$/u ->
        {:pan_bread, "pane in padella"}

      n =~ ~r/^farina di mais\b.*\b(bramata|polenta)\b/u and main =~ ~r/\bmais\b/u ->
        {:polenta, "polenta"}

      n =~ ~r/^olio (?:extra ?vergine|evo|di oliva|d'oliva)\b/u and
        main =~ ~r/\b(?:oliv[ae]|olivenöl)\b/u and
          not Regex.match?(~r/\b(?:girasole|semi|mais|miscela|aromatizzat\w*)\b/u, main) ->
        {:oil, "olio di oliva"}

      n =~ @seed_oil and seed(n) == seed(trimmed) ->
        {:oil, n}

      n in ["olio", "olio d'oliva extra vergine", "olio extravergine d'oliva"] and
          trimmed in ["olio d'oliva", "olivenöl", "olijfolie", "ekstra-neitsytoliiviöljy"] ->
        {:oil, "olio di oliva"}

      n == "olio vergine di girasole" and seed(trimmed) == "girasole" ->
        {:oil, "olio di girasole"}

      n == "olio di semi di arachide selex" and seed(trimmed) == "arachidi" ->
        {:oil, "olio di arachidi"}

      n in ["olio extravegine di oliva", "olio extra virgine di oliva", "olio di calabria"] and
          trimmed =~ @oil ->
        {:oil, "olio extravergine di oliva"}

      n =~ ~r/^olio\b/u ->
        :review

      n =~ @pastina and trimmed =~ @pastina_panel ->
        {:small_pasta, "pastina"}

      n == "risoni senza glutine" and trimmed == "maismel(90%), rismel(10%), vann" ->
        {:small_pasta, "pastina di mais e riso"}

      n =~ @pastina or n == "risoni senza glutine" ->
        :review

      n == "crema di riso per cucinare" and
          trimmed =~ ~r/^acqua, riso \(\d+%\), olio di semi di girasole\b/u ->
        {:cooking_cream, "crema di riso da cucina"}

      n =~ @pasta and main =~ @semolina and
          not Regex.match?(
            ~r/\b(?:ripien\w*|lasagn\w*|cannelloni|sugo|pront\w*|cott\w*|istantane\w*|surgelat\w*|olio|zucchero|cacao)\b/u,
            n <> " " <> main
          ) ->
        pasta(n, main, k)

      n in ["pasta fresca", "pasta fresca di semola di grano duro", "orecchiette pasta fresca"] and
          main =~ ~r/^(?:durum wheat semolina, water|semola di grano duro(?:, acqua)?)[. ]*$/u ->
        {:fresh_pasta, if(n =~ "orecchiette", do: "orecchiette", else: "pasta fresca")}

      n =~ ~r/^(?:pasta|farina)\b.*\b(fresca|ripiena|per pasta)\b/u ->
        :review

      n =~
        ~r/^(?:farro|orzo|quinoa|riso(?: basmati| nero| nerone)?)(?: cott[ao](?: al? vapore)?| al? vapore| pront[oa])?$/u and
        k < 230 and String.contains?(main, first(n)) and
        n <> " " <> main =~ ~r/\b(?:cott[ao]|al? vapore|pront[oa])\b/u and
          not Regex.match?(
            ~r/\b(?:crudo|surgelat\w*|secc\w*|disidratat\w*|da scolare)\b/u,
            n <> " " <> main
          ) ->
        {if(first(n) == "riso", do: :warm_rice, else: :warm_grain), first(n)}

      n =~ @puffed and String.contains?(main, first(n)) ->
        {:puffed, n}

      n =~ @rice and main =~ ~r/\b(riso|riz|rice)\b/u and k >= 300 and plain?(main) ->
        rice(n)

      n == "semi di quinoa" and main =~ ~r/^semi di quinoa\b/u and plain?(main) ->
        {:dry_grain, "quinoa"}

      (n =~ @grains or n in ["orzo", "orzo umbro perlato"]) and
        String.contains?(main, first(n)) and plain?(main) and k >= 300 ->
        if n == "orzo" and
             not Regex.match?(~r/\b(perlato|decorticato|precotto|in chicchi)\b/u, main),
           do: :review,
           else: grain(n)

      n =~ ~r/^cous ?cous(?: bianco| integrale| fine| di grano integrale)?$/u and
        main =~ @semolina and plain?(main) ->
        {:couscous, "cous cous"}

      n =~ ~r/^lenticchi[ae]\b/u and k >= 290 and plain?(main) ->
        lentils(n <> " " <> main)

      (n =~ @split or n == "fave") and
        main =~ ~r/^(?:fave|piselli)\b/u and String.starts_with?(main, first(n)) and
        n <> " " <> main =~ ~r/\b(decorticat[ie]|spezzat[ie]|sgusciate)\b/u and plain?(main) ->
        {:dry_split_pulses, first(n)}

      n =~ ~r/^(?:passata|polpa)\b/u and main =~ ~r/^(?:100% )?pomodor\w*\b/u ->
        {:sauce, "pomodoro"}

      n =~ ~r/^tofu(?: al naturale)?$/u and main =~ ~r/\bso[ij]a\b/u and main =~ ~r/\bacqua\b/u ->
        {:tofu, "tofu"}

      n == "tempeh" and main =~ ~r/\bsoia\b/u ->
        {:tempeh, "tempeh"}

      n =~ ~r/^hummus(?: di ceci| classico| classic| di ceci e peperoni| barbabietola)?$/u and
        main =~ ~r/\b(ceci|chickpeas)\b/u and not String.contains?(main, "polvere") ->
        {:hummus, n}

      n =~ @vegetables and String.starts_with?(main, first(n)) and
          not Regex.match?(~r/\b(acqua|salamoia|olio|aceto|essiccat\w*|polvere|farina)\b/u, main) ->
        vegetable(n, main, f["brand"])

      n in ["grigliatissima di verdure", "contorno grigliato"] and
        main =~ ~r/\bgrigliat[ei]\b/u and main =~ ~r/\b(zucchine|melanzane|peperoni)\b/u and
          not String.contains?(main, ["acqua", "aceto", "olio"]) ->
        {:fresh_vegetable, "verdure miste grigliate"}

      n =~ ~r/^patate (?:grigliate al rosmarino|a bastoncino surgelate)$/u and
        String.starts_with?(main, "patate") and frozen_potatoes?(f, n, main) ->
        {:oven_potatoes, n}

      n =~ ~r/^patate (?:cotte|già cotte|pronte da scaldare|al vapore)$/u and
        String.starts_with?(main, "patate") and not String.contains?(main, ["surgelat", "crud"]) ->
        {:warm_potatoes, n}

      n == "patate grigliate al rosmarino" ->
        :review

      f["unit"] == "ml" and Map.has_key?(@pressed, {n, trimmed}) ->
        {:fruit_juice, "succo di " <> Map.fetch!(@pressed, {n, trimmed})}

      true ->
        pantry(n, main, f)
    end
  end

  defp seed("huile de graines de tournesol"), do: "girasole"
  defp seed("huile de tournesol vierge issue de l'agriculture biologique"), do: "girasole"

  defp seed(text) do
    case Regex.run(@seed_oil, text) do
      [_, "arachide"] -> "arachidi"
      [_, plant] -> plant
      _ -> nil
    end
  end

  defp plain?(main) do
    not Regex.match?(
      ~r/\b(acqua|olio|sale|farina|fiocchi|soffiat\w*|tostat\w*|solubile|macinat\w*|polvere|cott[aeio]|reidratat\w*|zucchero|sciroppo|cacao)\b/u,
      main
    )
  end

  # A number of Italian packages have a foreign-language ingredient panel.
  # Require both a pasta shape and a cereal or pulse flour. A list consisting
  # of semolina and water alone can also be a dough or a sheet for lasagne.
  @shapes ~r/\b(
    spaghett(?:i|ini|one|oni|o)|bucatin[ei]|fusill[io]|fusilloni|penne|pennoni|rigatoni|tortiglion[ie]|
    linguine|maccheroni|maccheroncini|macaroni|pacc(?:heri|arielli)|cas[ae]rec(?:ce|cie)|conchiglie|
    farfalle|orecch?iette|orechiette|elicoidali|cellentani|pipe|strozzapreti|tagliatelles?|fettuccine|
    sedani|sedanini|mezze\ maniche|ruote|trofie|strascinati|gnocc?hetti\ sardi|gnocchi\ sardi|gomiti|
    mafaldine|mafalda\ corta|ditalini|pici|pizzocch(?:i)?eri|fregola|fregula|fileja|rotelle|
    conchiglioni|lumaconi|lumachine|anelli\ siciliani|anelletti|cavatelli|cicatelli|napellini|trottole|
    strangoloni|croxetti|rigacuore|spirelli|coquillettes|vesuviotti|taccozze|rintrocili|boccoli|
    girandole|gramigna|farfalline|gomitini|laccetti|rison[ei]|pasta|chitarra|fidelin|maglie\ siciliane|
    gnocco\ napoletano|mista\ corta|o\ sole\ di\ gragnano
  )\b/ux
  @flour ~r/^(?:100\s*%\s*|organic\ |whole\ |integral[ei]\ |bio[ -]|biologischer\ |pasta\ di\ )*(?:
    semol[ao](?:to)?\ (?:integrale\ )?di\ (?:grano|frumento)\ duro|
    semoule\ (?:complète\ |intégrale\ |semi-complète\ |biologique\ )?de\ blé\ (?:dur|entier)|
    s[éê]mola\ de\ trigo[ -]duro|(?:wholegrain\ )?durum\ (?:whole\ )?wheat,?\ semolina|
    hartweizen(?:vollkorn)?grie(?:ß|ss)|(?:farin[ae]|sfarinato)\ (?:integrale\ |complète\ )?
    (?:di\ |de\ |de\ la\ )?(?:grano\ saraceno|grano\ duro|mais|maïs|riso|riz|sarrasin|farro|avena|
    lenticchie|lentilles|ceci|piselli|fagioli\ verdi\ mung|petit\ pois)|(?:mais|riso)\ \d+%|segale\ 100%|mais\ e\ riso$|chickpea\ flour$
  )/ux
  @not_pasta ~r/\b(?:ripien\w*|lasagn\w*|cannelloni|sfoglia|frolla|madre|fillo|kataifi|filo|pizza|pane|brodo|preparat\w*|sugo|pront\w*|cott[aeio]|istantane\w*|surgelat\w*|olio|zucchero|cacao|konjac|burro|condiment\w*|al pomodoro|per pasta|olio|oil|huile)\b/u
  @olive_oil ~r/^(?:olio extra ?vergine (?:di oliva|d'oliva)|huile d'olive (?:vierge extra|extra vierge)|extra virgin olive oil|natives olivenöl extra)(?: biologico| bio)?$/u
  @plain_wheat ~r/^farina (?:integrale )?di (?:grano tenero|frumento)(?: integrale| tipo ["'“]?(?:00|[012])["'”]?| biologic[ao])*$/u
  @rice_variety ~r/\b(?:basmati|riso|carnaroli|arborio|vialone nano|ribe|roma|venere)\b/u
  @short_rice ~r/^(?:riso|riz|rice)(?: (?:italiano|integrale|basmati|carnaroli|arborio|roma|ribe|parboiled|per risotti|vialone nano|nero|venere|100%|biologico))*$/u

  # Extend only unmatched cards; an established role or an explicit review
  # always takes precedence. The original ingredients stay on the card.
  def additional(f, name, text) do
    n = normalize(name)

    main =
      text
      |> String.replace(~r/[_*]/u, "")
      |> String.replace("’", "'")
      |> String.split(
        ~r/\b(?:pu[oò] contenere|potrebbe contenere|may contain|peut contenir|kann spuren)\b/u,
        parts: 2
      )
      |> hd()
      |> String.replace(~r/[\s.,;]+$/u, "")
      |> String.replace(~r/\s+/u, " ")

    both = n <> " " <> main
    k = f["kcal"]

    cond do
      main =~ @olive_oil and
          not Regex.match?(
            ~r/\b(?:aromatizzat\w*|peperoncino|limone|tartufo|condimento|semi|miscela)\b/u,
            n
          ) ->
        {:oil, "olio extravergine di oliva"}

      n in ["huile d'olive vierge extra", "huile d'olive extra"] and
          main in [
            "huile d'olive",
            "huile d'olive vierge extra biologique",
            "bio natives olivenöl extra aus spanien"
          ] ->
        {:oil, "olio di oliva"}

      f["unit"] == "ml" ->
        beverage(n, main)

      n == "spaghetti" and main == "griz tvrde pšenice (durum)" ->
        {:pasta, "spaghetti"}

      n == "gallette kamut" and main == "grano khorasan kamut" ->
        {:cakes, "gallette di kamut"}

      n =~ @shapes and main =~ @flour and not Regex.match?(@not_pasta, both) and
          not Regex.match?(~r/^(?:farina|semola|mix|preparato|sugo|salsa)\b/u, n) ->
        [_, shape] = Regex.run(@shapes, n)

        cond do
          k < 320 and main =~ ~r/\b(acqua|water|eau|wasser)\b/u and
              n =~
                ~r/\b(trofie|pici|orecchiette|orechiette|fettuccine|fresch\w*|taccozze|strascinati|rintrocili)\b/u ->
            {:fresh_pasta, shape}

          k >= 320 and not Regex.match?(~r/\bfresc\w*/u, n) ->
            case Regex.run(~r/\b(ceci|piselli|lenticchie|fagioli)\b/u, n) do
              [_, pulse] -> {:pasta, "#{shape} di #{pulse}"}
              _ when main == "100% organic chickpea flour" -> {:pasta, "#{shape} di ceci"}
              _ -> {:pasta, shape}
            end

          true ->
            nil
        end

      main =~ @plain_wheat and n =~ ~r/\bfarina\b/u and
          not Regex.match?(~r/\b(?:mix|preparato|lievitante|multicereali)\b/u, n) ->
        {:pan_bread, "pane in padella"}

      n =~ @rice_variety and main =~ @short_rice and
          not Regex.match?(
            ~r/\b(?:farina|gallette|mix|pasta|linguine|soffiat\w*|bevanda|fiocchi|crema|amido|snack|konjac|legumi)\b/u,
            n
          ) ->
        cond do
          both =~ ~r/\b(integrale|nero|venere)\b/u -> {:slow_grain, "riso integrale"}
          both =~ ~r/\bbasmati\b/u -> {:rice, "basmati"}
          true -> {:rice, "riso"}
        end

      n =~ ~r/^cous? ?cous(?: integrale| di grano integrale| di mais| maïs)?$/u and
          main =~
            ~r/^(?:(?:farina di )?semola di grano duro(?: integrale)?(?:, acqua|, sale)?|semoule de maïs biologique|sêmola de trigo-duro|harde tarwegriesmeel|mais\. biologico)$/u ->
        {:couscous, "cous cous"}

      n in [
        "farina per polenta gialla istantanea",
        "farina di mais fioretto per polenta",
        "instant polenta",
        "polenta instantanée",
        "la classica polenta valsugana",
        "farina bramata gialla"
      ] and
          main =~ ~r/^(?:farina di mais|semoule de maïs|semola di mais)\b/u ->
        {:polenta, "polenta"}

      n in [
        "pane carasau",
        "pane carasau integrale",
        "pane carasatu integrale",
        "carasau d'ogliastra"
      ] and
          (main =~ @semolina or main =~ ~r/^farina integrale di grano duro\b/u) ->
        {:flatbread, "pane carasau"}

      n == "riso basmati taraori maturato un anno" and main == "riz long grain basmati" ->
        {:rice, "basmati"}

      n == "risotto rice" and main == "riso ribe" ->
        {:rice, "riso ribe"}

      n == "ceci medi" and main == "kichererbsen" ->
        {:dry_beans, "ceci"}

      n == "riso biologico soffiato" and main == "100% riso biologico" ->
        {:puffed, "riso soffiato"}

      n =~
        ~r/^ceci(?: secchi| bianchi della murgia| della murgia| marchigiani(?: conad)?| umbri| italiani| toscani| della puglia| viaverde)?$/u and
          main =~ ~r/^ceci(?: secchi| biologici| della puglia)?$/u ->
        {:dry_beans, "ceci"}

      n =~ ~r/^fagioli (?:borlotti|cannellini|neri)(?: bio origine italia)?$/u and
        main =~
          ~r/^(?:100% )?fagioli (?:borlotti|cannellini|neri)(?: secchi|\. \(da agricoltura biologica\))?$/u and
          Enum.at(String.split(n), 1) in String.split(main, ~r/[ .]/u) ->
        {:dry_beans, n |> String.split() |> Enum.take(2) |> Enum.join(" ")}

      n in [
        "amaranto",
        "amaranto in chicchi",
        "quinoa in chicchi",
        "tris di quinoa bianca, rossa e nera"
      ] and
        main =~ ~r/^(amaranto|quinoa)\b/u and plain?(main) ->
        {:dry_grain, first(main)}

      n =~ ~r/^tris di lenticchie\b/u and main =~ ~r/^lenticchie\b/u and plain?(main) ->
        lentils(main)

      n =~
        ~r/^(?:tofu equilibrio|vemondo bio organic tofu classic vlabel \.com vegan|tofu bio denner)$/u and
        main =~ ~r/\b(soia|soja|sojabonen)\b/u and main =~ ~r/\b(acqua|wasser|water)\b/u ->
        {:tofu, "tofu"}

      n == "tofu affumicato" and
          main == "semi di soia (56%), acqua,sale marino, cloruro di magnesio, fumo naturale" ->
        {:smoked_tofu, "tofu affumicato"}

      n in [
        "hummus ceci & erbe",
        "hummus ceci pomodoro & basilico",
        "hummus natur",
        "hummus di melanzane (senza aglio)"
      ] and
          main =~ ~r/\b(ceci|kichererbsen)\b/u ->
        {:hummus, "hummus"}

      n == "lievito secco alimentare in fiocchi" and main == "lievito in fiocchi inattivato" ->
        {:yeast, "lievito alimentare"}

      n in [
        "lievito alimentare",
        "lievito alimentare in fiocchi",
        "lievito alimentare in scaglie"
      ] and
          main =~
            ~r/^lievito (?:\(saccharomyces cerevisiae\) )?alimentare(?: in (?:fiocchi|scaglie))?$/u ->
        {:yeast, "lievito alimentare"}

      true ->
        vegetables(n, main, f) || bakery(n, main) || snacks(n, main)
    end
  end

  @greens ~r/^(?:cavolo broccolo|broccoli|cavolfior[ei]|cavol(?:ett|in)i di bruxelles|cicoria(?: catalogna)?|bieta|bietola(?: da foglia)?|biet[ae] erbett[ae]|verza|scarola|spinaci(?: in foglie)?|foglie spinaci|carot[ae]|carotine|zucca(?: butternut)?|peperoni(?: rossi)?|zucchin[ie](?: verdi)?|fagiolini(?: verdi)?|taccole|piselli(?: mangiatutto)?|asparagi|porri|carciofi)(?: grigliat[ei]| surgelat[ei]| 100%)*$/u
  @mix ~r/^(?:tris di (?:cimette|verdure)|contorno (?:misto di verdure|tricolore)|verdure per insalata russa|piselli e carotine|i grigliati|trivoglio - piselli patate e carotine)\b/u
  defp vegetables(n, main, f) do
    cond do
      n == "verdure per minestrone" and main =~ ~r/^patate \d+%, carote \d+%, pomodori/u ->
        {:soup_mix, "minestrone"}

      n in ["carciofi a vapore", "spinaci a vapore"] and main == first(n) ->
        {:ready_vegetable, main}

      n == "spinaci in foglia" and main == "épinards 100%" ->
        {:fresh_vegetable, "spinaci"}

      n =~ "broccoli" and main in ["brocolis", "cavoli broccoli"] ->
        {:fresh_vegetable, "broccoli"}

      n =~ ~r/^peperoni .*grigliati/u and
          main == "peperoni rossi e gialli grigliati in proporzione variabile" ->
        {:fresh_vegetable, "peperoni"}

      n =~ ~r/^pisell(?:i|ini) (?:extra fini|novelli fini|tenerezza|senza residuo)/u and
          main == "piselli" ->
        {:fresh_vegetable, "piselli"}

      n =~ @mix and
        length(
          Regex.scan(
            ~r/\b(?:broccoli|broccolo|cavolfior[ei]|carote|carotine|peperoni|spinaci|verza|scarola|piselli|zucchine|cipolla)\b/u,
            main
          )
        ) >= 2 and
          not Regex.match?(
            ~r/\b(?:acqua|olio|aceto|salsa|amido|salamoia|farina|polvere|essiccate)\b/u,
            main
          ) ->
        vegetable("verdure miste", main, f["brand"]) |> mixed()

      n in [
        "barbabietole rosse cotte al vapore",
        "cavolfiori lessati",
        "fagiolini lessati",
        "fagiolini verdi cotti al vapore"
      ] and
        String.starts_with?(main, String.trim_trailing(first(n), "i")) and
          main =~ ~r/^(?:barbabietole rosse|cavolfiore|fagiolini)(?:, sale)?$/u ->
        {:ready_vegetable, first(n)}

      n =~ ~r/^(?:le )?patat[ea](?: classich[ea]| di bologna dop| agata| da consumo| iodì)$/u and
          main =~ ~r/^patat[ea](?: gialle)?$/u ->
        {:potatoes, "patate"}

      n =~ ~r/^funghi porcini congelati$/u and main =~ ~r/^funghi porcini\b/u ->
        {:frozen_mushrooms, "funghi porcini"}

      n =~ ~r/^(funghi champignon|funghi prataioli|funghi coltivati portobello)\b/u and
          main =~
            ~r/^(?:funghi champignon|champignon|agaricus bisporus)(?: ?\(agaricus bisporus\))?(?: 100%)?$/u ->
        {:fresh_vegetable, "funghi"}

      n =~ ~r/^(?:pomodor[oi](?:ni)? (?:piccadilly|ciliegin[oi]|datterino))$/u and
          main =~ ~r/^pomodor[oi](?:ni)?(?: piccadilly| ciliegin[oi]| datterino)?$/u ->
        {:tomato, n}

      main =~ @greens and
          not Regex.match?(
            ~r/\b(?:pront\w*|cott\w*|vapore|lessat\w*|essiccat\w*|secch\w*|tritat\w* per|pur[eè]\w*|farina|polvere|olio|crema|conserva|passato|zuppa)\b/u,
            n
          ) ->
        green(n, main, f["brand"])

      n =~ ~r/^(?:sugo\b|salsa (?:pronta |di pomodor))/u and
        main =~ ~r/^(?:passata di |polpa di |semi concentrato di )?pomodor\w*\b/u and
          not Regex.match?(~r/\b(?:secc\w*|polvere|doppio|triplo|piccante)\b/u, main) ->
        {:ready_sauce, "sugo di pomodoro"}

      n =~ ~r/\b(?:pelati|passata|polpa|pomodor[oi] (?:a cubetti|in pezzi|pelato))\b/u and
        main =~ ~r/^(?:\d+(?:,\d+)?% )?(?:pomodor\w*|tomate[ns]?|tomatoes)\b/u and f["kcal"] <= 60 ->
        {:sauce, "pomodoro"}

      true ->
        nil
    end
  end

  defp mixed({role, _}), do: {role, "verdure miste"}

  defp green(n, main, brand) do
    label =
      cond do
        main =~ ~r/^(?:cavolo broccolo|broccoli)/u -> "broccoli"
        main =~ ~r/^biet/u -> "bieta"
        main =~ "spinaci" -> "spinaci"
        main =~ ~r/^carot/u -> "carote"
        main =~ ~r/^zucchin/u -> "zucchine"
        main =~ ~r/^cavol(?:ett|in)i/u -> "cavolini di bruxelles"
        main =~ "mangiatutto" -> "taccole"
        true -> first(main)
      end

    stem =
      case label do
        "bieta" -> "biet"
        "taccole" -> ["taccole", "mangiatutto"]
        "cavolini di bruxelles" -> "bruxelles"
        _ -> String.replace(label, ~r/[aei]$/u, "")
      end

    if String.contains?(n, stem) do
      case vegetable(label, main <> " " <> n, brand) do
        :review -> nil
        {role, _} -> {role, label}
      end
    end
  end

  @bakery_grain ~r/\b(?:farin[ae]|semola|semoule|grano|frumento|wheat|flour|weizenmehl|segale|mais|avena|riso|kamut|farro|cereali)\b/u
  defp bakery(n, main) do
    ready =
      not Regex.match?(
        ~r/\b(?:cuocere|cottura|precott\w*|preparato|crostat\w*|impasto|crudo|surgelat\w*|polvere|grattugiat\w*|ripien\w*)\b/u,
        n <> " " <> main
      )

    cond do
      not ready or not Regex.match?(@bakery_grain, main) ->
        nil

      n in ["freselle", "freselline integrale", "friselline pugliesi biologiche"] and
          main =~ ~r/^farina di grano tenero\b/u ->
        {:frisella, "friselle"}

      n in ["pane azzimo", "pane azzimo integrale"] and
          main =~ ~r/^farina di frumento(?: integrale)?, acqua(?:\. glutine)?$/u ->
        {:crackers, "pane azzimo"}

      n in [
        "filone rustico",
        "filone semi e noci",
        "pagnotta del dittaino dop",
        "pane intégrale",
        "pan carrè integrale",
        "pan carrè mb",
        "il pancarrè bianco",
        "fette di pane spesse rustico",
        "pane di tipo 0, filone primo prezzo 1000"
      ] and
        main =~ ~r/^(?:farina (?:integrale )?di grano tenero|semola di grano duro)\b/u and
          main =~ ~r/\bacqua\b/u ->
        {:bread, if(n =~ "integrale" or n =~ "intégrale", do: "pane integrale", else: "pane")}

      n =~
        ~r/^(?:american sandwich )?pane (?:arabo|bianco|morbido|soffice|integrale|integral[ei] affettato|integrale a fette|integrale bio a fette|integrale agli 8 cereali|a fette bianco|al grano duro a fette|bauletto integrale|biologico (?:di farro|integrale)|cotto a legna|di segale integrale|per bruschette|morbido integrale senza crosta|soffice di grano tenero|bianco maxi fette)$/u or
          (n in ["tramezzino", "tramezzino essenza", "tramezzini"] and
             main =~ ~r/^(?:farina|weizenmehl)\b/u and
             not Regex.match?(~r/\b(salsa|crema|tofu|pomodor\w*|verdure)\b/u, main)) ->
        {:bread, if(n =~ "integrale", do: "pane integrale", else: "pane")}

      n =~ ~r/^(?:mini )?(?:gallette|gallete|cialde|risette)\b/u and
        main =~ ~r/\b(?:mais|riso|saraceno|sorgo|quinoa|khorasan)\b/u and
          not Regex.match?(~r/\b(?:cioccolat\w*|zucchero|cacao|dolc\w*|lino)\b/u, main) ->
        {:cakes, "gallette"}

      n =~
        ~r/^(?:mini |crispy )?(?:cracker[s]?|grissini|crostini|crostino|taralli|tarallini|fette croccanti)\b/u and
          not Regex.match?(~r/\b(?:cacao|cioccolat\w*|dolc\w*|zucchero|sucre|sugar)\b/u, main) ->
        {:crackers, if(n =~ "crostin", do: "crostini", else: n)}

      n =~ ~r/^(?:22 protein )?fette biscottate\b/u ->
        {:rusks, "fette biscottate"}

      n =~ ~r/^(?:bio )?(?:biscotti|frollini)\b/u ->
        {:cookies, "biscotti"}

      n =~ ~r/\bfiocchi\b/u and n =~ ~r/\bavena\b/u and
          main =~
            ~r/^(?:100% )?(?:fiocchi (?:di |d'))?avena(?: integrale| integrali| biologic[ai]| 100%)*$/u ->
        {:oats, "fiocchi di avena"}

      n =~ ~r/^(?:muesli|granola|corn flakes)\b/u and
          not Regex.match?(
            ~r/\b(?:barrett\w*|biscott\w*|solubile|preparato|porridge|polvere|crusca|lino)\b/u,
            n <> " " <> main
          ) ->
        {:cereal, if(n =~ "corn flakes", do: "corn flakes", else: first(n))}

      true ->
        nil
    end
  end

  # Match both the commercial name and the entire panel. No syrups,
  # juices or preserves. A berry from the freezer needs another method.
  @produce %{
    {"kiwi biologici", "kiwi"} => "kiwi",
    {"banane biologiche", "banana"} => "banana",
    {"banane biologiche", "banana (biologico)"} => "banana",
    {"mele royal gala", "mela"} => "mela",
    {"mele nicoter", "mela"} => "mela",
    {"mele", "jabuka"} => "mela",
    {"uva bianca senza semi", "trauben"} => "uva",
    {"fragole", "fragola"} => "fragole",
    {"fragole marisma", "fresas"} => "fragole",
    {"mirtilli", "mirtilli"} => "mirtilli"
  }
  def produce(name, ingredients) do
    @produce[
      {String.downcase(name), ingredients |> String.downcase() |> String.trim_trailing(".")}
    ]
  end

  defp snacks(n, main) do
    cond do
      n == "all natural almond butter" and main == "amandes (100%) (non épluchées)" ->
        {:nut_spread, "crema di mandorle"}

      n == "melamangio mele essiccate" and main == "mele golden italiane essiccate" ->
        {:dried_fruit, "mele essiccate"}

      n =~ ~r/^banane(?: varietà cavendish| bio origine perù)?$/u and
          main in ["banana", "banana . origine: ecuador"] ->
        {:fresh_fruit, "banana"}

      n == "ceci tostati salati" and main == "ceci, sale" ->
        {:roasted_chickpeas, "ceci tostati"}

      n == "mix di frutta a guscio" and
          main == "25% noci, 25% nocciole, 25% noci di acagiù, 25% mandorle pelate" ->
        {:nuts, "frutta a guscio"}

      n == "pinienkerne naturbelassen" and main == "pinienkerne" ->
        {:nuts, "pinoli"}

      n == "pecannoten onbehandeld" and main == "noci de pecan" ->
        {:nuts, "noci pecan"}

      (n == "noisettes hachées et grillées" and main == "noisettes") or
        (n == "nocciole pelate" and main == "100% hazelnuts") or
          (n == "nocciola piemonte igp sgusciata" and
             main == "nocciola piemonte igp sgusciata e tostata") ->
        {:nuts, "nocciole"}

      (n == "mandorle sgusciate" and main == "almonds") or
          (n == "mandorle di sicilia" and main == "mandorle sgusciate origine: italia") ->
        {:nuts, "mandorle"}

      n == "anacardi" and main =~ ~r/^(?:noci di acagiù|anacardi)\b/u and
        main =~ ~r/\bsale\b/u and not Regex.match?(~r/\b(zucchero|miele|sciroppo)\b/u, main) ->
        {:savory_nuts, "anacardi salati"}

      n =~ ~r/^arachidi(?: salate| sgusciate e tostate)?$/u and
        main =~ ~r/^(?:arachidi|peanuts)\b/u and
        main =~ ~r/\b(?:sale|salt)\b/u and main =~ ~r/\b(?:olio|oil|pelate|sgusciate|tostate)\b/u ->
        {:savory_nuts, "arachidi salate"}

      n == "mandorle sgusciate tostate" and main == "mandorle sale 0,25%" ->
        {:savory_nuts, "mandorle salate"}

      n == "arachidi tostate" and main =~ ~r/^arachidi.*\bolio di semi di girasole\b/u and
          not Regex.match?(~r/\b(?:sale|zucchero|aromi|spezie)\b/u, main) ->
        {:nuts, "arachidi tostate"}

      n == "uva sultanina essiccata" and
          main == "uva sultanina essiccata, olio di semi di girasole" ->
        {:dried_fruit, "uva sultanina"}

      n =~ ~r/^noci sgusciate(?: biologiche)?$/u and
          main in ["noci", "noci sgusciate", "noci da agricoltura biologica"] ->
        {:nuts, "noci"}

      n =~ ~r/\bpinoli\b/u and
          main =~ ~r/^(?:100% )?pinoli(?: mediterranei| sgusciati| 100%| biologici)*$/u ->
        {:nuts, "pinoli"}

      n =~ ~r/^(?:mandorl[ae]|nocciol[ae]|anacardi|arachidi)\b/u and
        main =~
          ~r/^(?:100% )?(?:mandorl[ae]|nocciol[ae]|anacardi|arachidi)(?: tostat[ei]| sgusciat[aei]| pelat[aei]| italiane| biologic[hei]+| 100%| e)*$/u and
        String.contains?(main, String.replace(first(n), ~r/[ae]$/u, "")) and
          (n <> " " <> main =~ ~r/\b(?:pelat[aei]|sgusciat[aei])\b/u or first(n) == "anacardi") ->
        {if(first(n) == "anacardi", do: :cashews, else: :nuts), first(n)}

      n =~ ~r/\b(?:burro di arachidi|crema (?:100% |di )?arachidi|peanut butter)\b/u and
        main =~ ~r/^(?:100% )?(?:arachidi|peanuts?|erdnüsse)\b/u and
          not String.contains?(n, "cups") ->
        {:peanut, "crema di arachidi"}

      n =~ ~r/^crema\b.*\bmandorle\b/u and main =~ ~r/^(?:100% )?mandorle\b/u ->
        {:nut_spread, "crema di mandorle"}

      n =~ ~r/^uva (?:secca )?sultanina(?: essiccata)?$/u and
          main =~
            ~r/^uva(?: sultanina| secca)?(?: \(?99(?:,5)?%\)?)?(?:[,.] (?:olio (?:di semi di (?:girasole|cotone)|di girasole|vegetale \(semi di cotone\))))?(?:\. senza glutine)?$/u ->
        {:dried_fruit, "uva sultanina"}

      n =~ ~r/^(ananas|mango|mele|banane|albicocche)\b.*essiccat/u and
        String.contains?(main, first(n)) and
        not Regex.match?(~r/\b(?:zucchero|sciroppo|olio|nocciolo)\b/u, main) and
          (first(n) != "albicocche" or n =~ "denocciolate") ->
        {:dried_fruit, n}

      n =~ ~r/^(?:mousse|polpa|purea|frutta frullata|frullà|melinda mousse|valfrutta polpa)\b/u and
        main =~ ~r/^(?:mela|pera|mele|pere|purea di mela)\b/u and
          not Regex.match?(
            ~r/\b(?:acqua|zucchero|sciroppo|gelificante|cacao|addensante|bere|omogenizzato)\b/u,
            n <> " " <> main
          ) ->
        {:puree, "purea di frutta"}

      n =~ ~r/^(?:mela|mele|fragole|uva bianca)\b/u and
        main =~
          ~r/^(?:mele|mela|fragole|uva bianca)(?: 100%| golden delicious| red delicious| senza semi| biologiche)*$/u and
        String.starts_with?(main, first(n)) and
          not Regex.match?(~r/\b(?:secc\w*|surgelat\w*|essiccat\w*|frullat\w*|succo|purea)\b/u, n) ->
        {:fresh_fruit, if(first(n) == "mele", do: "mela", else: first(n))}

      n =~ ~r/\bfondente\b/u and n =~ ~r/\b(?:[7-9]\d|100)\s*%/u and
          main =~ ~r/^(?:pasta di cacao|massa di cacao|cacao|kakaomasse|cocoa mass)\b/u ->
        {:chocolate, "cioccolato fondente"}

      true ->
        nil
    end
  end

  @juices [
    {"arancia", ~r/\b(?:aranc[ie]a?|orange)\b/u},
    {"mela", ~r/\b(?:mel[ae]|pomme|apple)\b/u},
    {"ananas", ~r/\b(?:ananas|pineapple)\b/u},
    {"pompelmo", ~r/\b(?:pompelmo|pamplemousse|grapefruit)\b/u},
    {"melagrana", ~r/\b(?:melagrana|melograno)\b/u},
    {"mandarino", ~r/\bmandarin[oi]\b/u},
    {"clementina", ~r/\b(?:clementin[ae]|clémentine)\b/u}
  ]
  defp beverage(n, main) do
    cond do
      n == "scotti soya barista bio 20days" and main == "acqua, soia biologica 6.5%" ->
        {:drink, "soia"}

      main =~ ~r/^(?:100\s*% )?(?:succo|spremuta|jus|orange juice)\b/u and
          not Regex.match?(
            ~r/\b(?:zucchero|sucre|sugar|sciroppo|nettare|diluire|acqua|eau|water|vino|alcool|aroma|polpa di)\b/u,
            main
          ) ->
        case Enum.filter(@juices, fn {_, re} -> main =~ re end) do
          [{fruit, re}] ->
            if n =~ re, do: {:fruit_juice, if(n =~ " con ", do: n, else: "succo di " <> fruit)}

          _ ->
            nil
        end

      n =~ ~r/\b(?:bevanda|drink)\b/u and main =~ ~r/^(?:acqua|eau|water|wasser)\b/u and
          not Regex.match?(
            ~r/\b(?:cacao|cocoa|vaniglia|chocolate|cioccolato|alcol|caffè|luppolo)\b/u,
            n <> " " <> main
          ) ->
        Enum.find_value(
          [
            {"avena", ~r/\b(?:avena|oat|avoine|hafer)\b/u},
            {"riso", ~r/\b(?:riso|rice|riz|reis)\b/u},
            {"mandorla", ~r/\b(?:mandorl[ae]|almonds?|amandes?)\b/u}
          ],
          fn {label, re} ->
            if n =~ re and main =~ re, do: {:drink, label}
          end
        )

      true ->
        nil
    end
  end

  defp pasta(n, main, k) do
    cond do
      k < 320 and main =~ ~r/\bacqua\b/u -> {:fresh_pasta, n}
      n =~ ~r/\bfresc\w*\b/u -> :review
      true -> {:pasta, n}
    end
  end

  defp vegetable(n, main, brand) do
    cond do
      String.contains?(n <> " " <> main, ["surgelat", "congelat"]) or
          brand =~ ~r/\b(orogel|frosta|findus|valle degli orti|surgelati)\b/iu ->
        {:frozen_vegetable, first(n)}

      n =~ "al vapore" ->
        {:ready_vegetable, first(n)}

      first(n) == "piselli" ->
        :review

      true ->
        {:fresh_vegetable, first(n)}
    end
  end

  # The archive name omits "surgelate". Same EAN, format and recipe on
  # https://world.openfoodfacts.org/product/8019730014906/patate-grigliate-al-rosmarino-surgelate-pronti-al-vol
  defp frozen_potatoes?(f, n, main) do
    n =~ "surgelate" or
      (f["barcode"] == "8019730014906" and f["pack"] == 450 and
         main == "patate grigliate (99%) (patate, sale), rosmarino (1%).")
  end

  defp pantry(n, main, f) do
    cond do
      n =~ ~r/^cacao (?:amaro|in polvere amaro)\b/u and main =~ ~r/^(?:cacao|cocoa powder)\b/u and
          not String.contains?(main, ["zucchero", "sciroppo"]) ->
        {:cocoa, "cacao amaro"}

      n =~ ~r/^castagne (?:cotte al vapore|cotte e pelate|pelate morbide cotte al vapore)$/u and
          String.starts_with?(main, "castagne") ->
        {:chestnuts, "castagne cotte"}

      # https://www.malerbacastagne.it/castagne-morbide/
      # https://www.domenicodelucia.it/prodotto/castagne-morbide-cotte-a-vapore/
      n == "castagne morbide" and main == "castagne" and
          {f["barcode"], f["brand"]} in [
            {"8005815911154", "DeLucia"},
            {"8019233059169", "Malerba"}
          ] ->
        {:chestnuts, "castagne morbide"}

      n =~
        ~r/^(?:anacardi|mandorle|nocciole)(?: non salati| al naturale| naturali| sgusciati| sgusciate| pelate| a scaglie| affettate)?$/u and
        String.starts_with?(main, first(n)) and plain?(main) ->
        {if(first(n) == "anacardi", do: :cashews, else: :nuts), first(n)}

      n =~ ~r/^arachidi (?:tostate e salate|tostate salate|salate)$/u and
        main =~ ~r/\barachidi\b/u and main =~ ~r/\bsale\b/u ->
        {:savory_nuts, "arachidi salate"}

      n =~
        ~r/^(?:gallette|cialde) (?:bio )?di (?:mais|riso|farro|grano saraceno)(?: integrale| senza sale| e mais| e soia| e riso| senza glutine)?$/u and
        Enum.any?(
          ~w(mais riso farro saraceno),
          &(String.contains?(n, &1) and String.contains?(main, &1))
        ) and
          not Regex.match?(~r/\b(cacao|cioccolat\w*|zucchero)\b/u, main) ->
        {:cakes, n}

      n =~ ~r/^(?:tarallini|taralli|crackers?|grissini)\b/u and
        main =~ ~r/\b(farina|semola|frumento)\b/u and
          not Regex.match?(~r/\b(cacao|cioccolat\w*|zucchero|dolci)\b/u, main) ->
        {:crackers, first(n)}

      n =~ ~r/^datteri\b.*\bdenocciolati\b/u and main =~ ~r/\bdatteri\b/u ->
        {:dates, "datteri"}

      n =~ ~r/^(?:succo|spremuta)\b/u and f["unit"] == "ml" and
          not Regex.match?(~r/\b(zucchero|sciroppo|diluire|acqua|nettare|liquore)\b/u, main) ->
        juice(n, main)

      n =~ ~r/^(?:bevanda |drink |avena\b|soia\b|riso\b)/u and f["unit"] == "ml" and
        main =~ ~r/\bacqua\b/u and
          not Regex.match?(~r/\b(cacao|caffè|cioccolat\w*|vaniglia|frutta)\b/u, n <> " " <> main) ->
        bases =
          for [word] <-
                Regex.scan(~r/\b(?:avena|soia|riso|mandorl[ae]|nocciol[ae]|cocco|farro)\b/u, n),
              uniq: true,
              do: word

        if bases != [] and
             Enum.all?(bases, &String.contains?(main, String.replace(&1, ~r/[ae]$/u, ""))) do
          {:drink, Enum.join(bases, " e ")}
        end

      true ->
        nil
    end
  end

  @fruit [
    {"pompelmo", ~r/\bpompelmo\b/u, ~r/\b(pompelmo|pamplemousse|grapefruit)\b/u},
    {"mirtillo", ~r/\bmirtill[oi]\b/u, ~r/\bmirtill[oi]\b/u},
    {"clementina", ~r/\bclementin[ae]\b/u, ~r/\b(?:clementin[ae]|clémentine)\b/u},
    {"arancia", ~r/\baranc(?:ia|e)\b/u, ~r/\b(arancia|arance|orange)\b/u},
    {"ananas", ~r/\bananas\b/u, ~r/\bananas\b/u},
    {"mela", ~r/\bmel[ae]\b/u, ~r/\b(mela|mele|pomme)\b/u},
    {"melagrana", ~r/\bmelagrana\b/u, ~r/\bmelagrana\b/u},
    {"mandarino", ~r/\bmandarin[oi]\b/u, ~r/\bmandarin[io]\b/u}
  ]
  defp juice(n, main) do
    with false <- n =~ ~r/\bconcentrato\b/u and not String.contains?(n, "da concentrato"),
         true <- main =~ ~r/^(?:100% )?(?:succo|spremuta|jus)\b/u,
         [{fruit, _, _} | _] = found <-
           Enum.filter(@fruit, fn {_, _, ingredient} -> main =~ ingredient end),
         true <- Enum.all?(found, fn {_, name, _} -> n =~ name end),
         true <- length(found) == 1 or n =~ " e " do
      {:fruit_juice, if(n =~ " e ", do: n, else: "succo di " <> fruit)}
    else
      _ -> :review
    end
  end
end
