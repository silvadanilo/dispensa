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

      n in ["anacardi", "anacardi tostati"] ->
        {:cashews, "anacardi"}

      n in ["fichi secchi", "uva sultanina", "uvetta"] ->
        {:dried_fruit, n}

      n =~ ~r/^semi di (?:chia|sesamo|girasole|zucca sgusciati|canapa decorticati)$/u ->
        {:seeds, n}

      true ->
        nil
    end
  end

  def single(_), do: nil

  # A named vegan mark reported by OFF can support these specific finished
  # products. A generic vegan tag is insufficient for a mixed recipe.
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
          nil
      end
    end
  end

  def certified(_), do: nil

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
  @vegetables ~r/^(broccoli|spinaci|carote|cavolfiore|cavolfiori|fagiolini|zucchine|melanzane|peperoni|zucca|piselli)(?: a rosette| in cimette| a cimette| a rondelle| fini| extra fini| finissimi| novelli| in foglia| in foglie| a cubetti| grigliat[ei]| al vapore| surgelat[ei])*$/u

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

      n =~ ~r/^olio\b/u ->
        :review

      n =~ @pasta and main =~ @semolina and
          not Regex.match?(
            ~r/\b(?:ripien\w*|lasagn\w*|cannelloni|sugo|pront\w*|cott\w*|istantane\w*|surgelat\w*|olio|zucchero|cacao)\b/u,
            n <> " " <> main
          ) ->
        pasta(n, main, k)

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

      true ->
        pantry(n, main, f)
    end
  end

  defp plain?(main) do
    not Regex.match?(
      ~r/\b(acqua|olio|sale|farina|fiocchi|soffiat\w*|tostat\w*|solubile|macinat\w*|polvere|cott[aeio]|reidratat\w*|zucchero|sciroppo|cacao)\b/u,
      main
    )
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
    {"arancia", ~r/\baranc(?:ia|e)\b/u, ~r/\b(arancia|arance|orange)\b/u},
    {"ananas", ~r/\bananas\b/u, ~r/\bananas\b/u},
    {"mela", ~r/\bmel[ae]\b/u, ~r/\b(mela|mele|pomme)\b/u},
    {"melagrana", ~r/\bmelagrana\b/u, ~r/\bmelagrana\b/u},
    {"mandarino", ~r/\bmandarin[oi]\b/u, ~r/\bmandarin[io]\b/u}
  ]
  defp juice(n, main) do
    with true <- main =~ ~r/^(?:100% )?(?:succo|spremuta|jus)\b/u,
         [{fruit, name, _}] <-
           Enum.filter(@fruit, fn {_, _, ingredient} -> main =~ ingredient end),
         true <- n =~ name do
      {:fruit_juice, if(n =~ " e ", do: n, else: "succo di " <> fruit)}
    else
      _ -> :review
    end
  end
end
