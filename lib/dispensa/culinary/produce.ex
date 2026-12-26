defmodule Dispensa.Culinary.Produce do
  @moduledoc """
  Additional produce forms supported by the ingredient panel and the declared
  state. Common eligibility and recipe checks belong to MenuForms.
  """

  alias Dispensa.Discovery.{ArchiveRecovery, Screen}

  @frozen ~r/\b(?:surgelat\w*|congelat\w*|frozen|minute \d+k\d)\b/u
  @fruit_preparations ~r/\b(?:conserv[ae]|succo|nettare|bevanda|purea|concentrato|essiccat\w*|sciroppo|marmellata|confettura|preparat\w*)\b/u
  @leaves ~w(lattuga lattughino lattughini radicchio radicchietto indivia scarola riccia rucola songino valeriana bietolina spinacino spinaci tatsoi mizuna senape cavolo cappuccio)
  @salad_words @leaves ++
                 ~w(riecia insalata insalate mista ortaggi in proporzione variabile ingredienti verde verdi rosso rossi rossa rosse biondo biondi bionda romana variegata chioggia di igp pomodorini zucchine ravanelli)

  # Both form and ingredients must agree. Multilingual product names may be
  # commercial descriptions while the ingredient panel uses another language.
  @preserve_name ~r/(?:marmelad\w*|marmalad\w*|marmellat\w*|fruchtaufstrich|confitur\w*|confettur\w*|fruit spread|pr[ée]paration de fruits?)/u
  @preserve_fruit ~r/orange|orangen|aranc|lemon|limon|erdbeer|frambois|raspberr|himbeeren|strawberr|fraises?|fragol|groseill|apricot|abricot|albicocc|pesche|pêches|waldbeeren|waldfrucht|fruits? des bois|mirtill|castagn|châtaign|figue|fruits?\b/u
  @preserve_sweetener ~r/zuccher|zucker|sucre|sugar|sciroppo|sirop|apfelsaftkonzentrat|grape sugar/u
  @preserve_gel ~r/pectin|pektin|e\s*440|sin\s*440/u
  @nuts ~r/\b(?:mandorl\w*|anacard\w*|nocciol\w*|noci|arachid\w*|peanuts?|almonds?|hazelnuts?|cashews?)\b/u
  @mix_fruit ~r/\b(?:uvetta|uva|mirtill\w*|cranberries|goji|fichi|datter\w*|raisins?|albicocc\w*)\b/u
  @mix_words ~w(semi girasole zucca nocciole mandorle anacardi noci arachidi peanuts almonds cranberries goji berries mirtilli neri rossi essiccati essiccata essiccato secco secca sgusciata sgusciate sgusciati uva uvetta sultanina zuccherati zuccherate zucchero olio di semi cotone low salt content marino aggiunti senza zuccheri frutta in proporzione variabile misto mix ingredienti ed e disidratata anidride solforosa conservante)
  @fruit_names ~r/\b(?:banana|banane|mela|mele|pera|pere|fragole|fragola|mirtillo|mirtilli|albicocca|albicocche|pesca|pesche)\b/u

  def classify(
        %{"archive" => true, "unit" => "g", "kcal" => kcal, "protein" => protein, "fat" => fat} =
          food,
        name,
        text,
        tags
      )
      when is_number(kcal) and is_number(protein) and is_number(fat) do
    panel =
      text
      |> ArchiveRecovery.without_traces()
      |> ArchiveRecovery.tidy()
      |> String.downcase()
      |> String.trim()

    cond do
      name =~ @frozen or
          Enum.any?(tags, &String.contains?(String.downcase(&1), "frozen")) ->
        []

      kcal < 65 and fat < 2 and protein < 6 and
        name =~ ~r/\b(?:da cuocere|spaghett\w* di verdure)\b/u and
          cooking_vegetables?(panel) ->
        [cook_veg: "ortaggi"]

      Screen.requires_cooking?(food) ->
        []

      kcal >= 160 and kcal <= 410 and fat < 5 and
        String.downcase(food["sales_name"] || name) =~ ~r/\b(?:crioessiccat|liofilizzat)[oaie]\b/u and
        panel =~ ~r/^100\s*%\s*\p{L}+\.?$/u and panel =~ @fruit_names ->
        [dried_fruit: "frutta essiccata"]

      # Dried dates are identifiable from a whole fruit panel and form words.
      kcal >= 220 and kcal <= 350 and fat < 4 and
        name =~ ~r/\b(?:dates|d[áa]tiles)\b/u and
          panel =~ ~r/^(?:organic )?(?:pitted )?(?:deglet noor |medjool )?dates(?: medjool)?\.?$/u ->
        [dried_fruit: "datteri"]

      kcal >= 160 and kcal <= 370 and fat < 4 and
        ("it:frutta-essiccata" in tags or
           name =~
             ~r/\b(?:pruneaux|fichi? italiani cotti al forno|semplicemente frutta|frutta (?:secca|essiccata))\b/u) and
        panel =~ ~r/^(?:prugne secche|fichi secchi|ananas essiccato|mele .*essiccate)\b/u and
          not (panel =~ ~r/olio|glassa|cioccolato|farina|preparato/u) ->
        [dried_fruit: "frutta essiccata"]

      kcal >= 90 and kcal <= 340 and fat < 3 and protein < 6 and
        name =~ @preserve_name and panel =~ @preserve_fruit and panel =~ @preserve_sweetener and
        (panel =~ @preserve_gel or panel =~ ~r/purea di castagne/u) and
          not (panel =~
                 ~r/aceto|vinaigre|vinegar|senape|pepe|olio|huile|farina|flour|mehl|salsa|sauce|cioccolat|chocolat|cacao/u or
                   name =~
                     ~r/biscott|biscuit|cookie|crostat|tort[ae]|cake|muffin|caramell|candy|ripieno|farcit|yogurt|gelato|bevanda|succo/u) ->
        [jam: "confettura"]

      kcal >= 120 and kcal <= 300 and fat < 2 and protein < 4 and
        ("en:compotes" in tags or name =~ ~r/\bsolo frutta\b/u) and
        panel =~ ~r/^\*?(?:limoni|apricot|albicocche)\b/u and
        panel =~ ~r/succo d['’]uva concentrato|grape sugar/u and
          not (panel =~ ~r/olio|aceto|farina/u) ->
        [jam: "composta di frutta"]

      kcal < 110 and fat < 2 and protein < 3 and puree_panel?(panel) and
        (name =~ ~r/\b(?:spremi[ ,]+(?:e )?gusta|frullato|mousse|polpa)\b/u or
           Enum.any?(
             tags,
             &(&1 in [
                 "it:purea-di-frutta",
                 "it:frutta-grattuggiata",
                 "en:fruits-puree-without-sugar-added"
               ])
           )) and
          not (name =~ ~r/\b(?:succo|bevanda|da bere|nettare|concentrata|sciroppo)\b/u) ->
        [puree: "frutta frullata"]

      kcal >= 280 and kcal <= 460 and fat >= 27 and protein < 8 and
        name =~ ~r/\bcocco\b/u and
        (name =~ ~r/\b(?:tagliat[oa]|decorticato|snack)\b/u or
           "en:fresh-immature-coconut-kernel" in tags) and
          panel =~
            ~r/^(?:noce di )?cocco(?: decorticato)?(?:, antiossidante: acido ascorbico)?\.?$/u ->
        [nuts: "cocco fresco"]

      kcal >= 450 and kcal <= 740 and fat >= 30 and protein >= 10 and
        name =~ ~r/\b(?:sunflower seeds|sesam|semi di girasole)\b/u and
          panel =~
            ~r/^(?:organic sprouted sunflower seeds, sea salt|sesamo non decorticato biologico|semi di girasole)\.?$/u ->
        if(panel =~ ~r/sea salt/u, do: [savory_seeds: "semi di girasole"], else: [seeds: "semi"])

      kcal >= 400 and kcal <= 750 and fat >= 25 and protein >= 7 and
        panel =~ @nuts and (panel =~ @mix_fruit or panel =~ ~r/\bsemi di (?:girasole|zucca)\b/u) and
        (name =~ ~r/\b(?:mix|frutta da viaggio|nature of nuts)\b/u or
           "en:nut-seed-and-dried-fruit-mixes-for-breakfast" in tags) and
          Enum.all?(
            Dispensa.Finder.words(panel),
            &(Regex.match?(~r/^\d+%?$/u, &1) or &1 in @mix_words)
          ) ->
        [trail_mix: "mix di frutta secca"]

      kcal >= 400 and kcal <= 750 and fat >= 25 and protein >= 8 and
          panel =~ ~r/^noci\.?\s*(?:senza glutine\.?)?$/u ->
        [nuts: "noci"]

      kcal < 120 and fat < 2 and protein < 3 and
        not (name =~ @fruit_preparations) and
        name =~ ~r/\b(?:kiwi|arance|mandarino|banana|banane)\b/u and
          panel =~ ~r/^(?:kiwi(?: variet[aà]['’]? hayward)?|arance|mandarino|banana|banane)\.?$/u ->
        [fruit: if(panel =~ ~r/^kiwi/u, do: "kiwi", else: String.trim_trailing(panel, "."))]

      kcal >= 45 and kcal <= 180 and fat < 5 and protein >= 3 and
        food["weight_basis"] == "drained" and
        name =~ ~r/\b(?:fagiol\w*|ceci|legumi|lenticchi\w*)\b/u and
        panel =~ ~r/^legumi in proporzione variabile \([^)]+\)\s*acqua\.?$/u and
          Enum.all?(
            Dispensa.Finder.words(
              String.replace(panel, "fagioli cannelloni", "fagioli cannellini")
            ),
            &(&1 in ~w(legumi in proporzione variabile ceci fagioli borlotti cannellini neri rossi red kidney biologici biologiche bio acqua))
          ) ->
        [legume: "legumi cotti"]

      kcal < 120 and fat < 2 and protein < 3 and
        name =~ ~r/\bananas\b/u and
        panel =~ ~r/^(?:(?:pezzi|fette) di )?ananas[,; ]+succo (?:d['’]|di )ananas\b/u and
          not (panel =~ ~r/zucchero|sciroppo|salsa|gelificante|amido|olio/u) ->
        [fruit: "frutta sgocciolata"]

      kcal < 120 and fat < 2 and protein < 3 and
        name =~ ~r/\b(?:frutta del frutteto|cocktail (?:di frutta|tropicale)|macedonia)\b/u and
        panel =~ ~r/^frutta (?:tropicale )?in proporzione variabile \([^)]+\)/u and
        panel =~ ~r/succo d['’](?:uva|ananas)/u and not (panel =~ ~r/olio|amido|gelificante/u) ->
        [fruit: "frutta sgocciolata"]

      kcal >= 160 and kcal <= 320 and fat < 5 and
        name =~ ~r/\bprugne\b/u and panel =~ ~r/^(?:prugne secche|prugne essiccate)\b/u and
          not (panel =~ ~r/zucchero|sciroppo|farina|cioccolato/u) ->
        [dried_fruit: "prugne secche"]

      kcal >= 55 and kcal < 130 and fat < 3 and
        name =~ ~r/\bprugne denocciolate\b/u and panel =~ ~r/^prugne[, ]+acqua\.?$/u and
          "en:dried-fruits" in tags ->
        [dried_fruit: "prugne reidratate"]

      kcal >= 130 and kcal <= 300 and fat < 4 and
        name =~ ~r/\bprugne aromatizzate\b/u and panel =~ ~r/^prugne[, ]+acqua[, ]+sciroppo\b/u and
        panel =~ ~r/denocciolatura|denocciolate/u and not (panel =~ ~r/olio|farina|cioccolato/u) ->
        [dried_fruit: "prugne reidratate aromatizzate"]

      kcal < 65 and fat < 2 and protein < 3 and
        name =~ ~r/\b(?:pomodoro|pomodori)\b/u and name =~ ~r/\bconserv[ae]\b/u and
          panel =~ ~r/^pomodor[oi][,.]?$/u ->
        [sauce: "pomodoro"]

      kcal >= 100 and kcal <= 360 and fat < 5 and
        (name =~ ~r/\b(?:pomodor\w*|ciliegin\w*)\b.*secc(?:h[ie]|[ao])\b/u or
           (name =~ ~r/^pomodori\b/u and panel =~ ~r/^pomodori secchi,\s*sale(?:,\s*e330)?\.?$/u)) and
        panel =~ ~r/^pomodor\w*\b.*\bsale\b/u and
          not (panel =~ ~r/olio|oil|huile|zucchero|sciroppo|salsa|farina/u) ->
        [sundried_tomato: "pomodori secchi"]

      kcal < 70 and fat < 3 and
        name =~ ~r/\b(?:frutti di cappero|cucunci)\b/u and
        panel =~ ~r/^(?:fleur de câpres|frutti di cappero|cucunci)\b/u and
          panel =~ ~r/\b(?:aceto|vinaigre)\b/u ->
        [capers: "frutti di cappero"]

      kcal < 70 and fat < 3 and name =~ ~r/\bbarbabietol\w*\b/u and
        panel =~ ~r/^barbabietol\w* rosse\b.*\bacqua\b/u and panel =~ ~r/\baceto\b/u ->
        [pickled: "barbabietole in conserva"]

      kcal < 60 and fat < 2 and protein < 5 and salad_panel?(panel) and
          not (name =~ ~r/\b(?:da cuocere|wok|zuppa|minestra)\b/u) ->
        [salad: "insalata"]

      kcal < 55 and fat < 2 and protein < 4 and name =~ ~r/\bravanell\w*\b/u and
        panel =~ ~r/^ravanell[oi]\.?$/u and "en:fresh-vegetables" in tags ->
        [raw_vegetable: "ravanelli"]

      kcal < 100 and fat < 2 and protein < 3 and
        not (name =~ @fruit_preparations) and
        name =~ ~r/\b(?:golden|mele|mela)\b/u and panel =~ ~r/^mel[ae]\.?$/u ->
        [fruit: "mela"]

      kcal < 100 and fat < 2 and protein < 3 and
        not (name =~ @fruit_preparations) and
        name =~ ~r/\bper[ae]\b/u and panel =~ ~r/^per[ae]\.?$/u ->
        [fruit: "pera"]

      kcal < 120 and fat < 2 and protein < 3 and "en:fresh-fruit-salad" in tags and
        name =~ ~r/\bmacedonia\b/u and panel =~ ~r/^(?:ananas|mela|pera|kiwi|uva|frutta)\b/u and
          not (panel =~ ~r/zucchero|sciroppo|olio|succo|gelificante|amido/u) ->
        [fruit: "macedonia fresca"]

      true ->
        []
    end
  end

  def classify(_, _, _, _), do: []

  defp puree_panel?(panel) do
    plain = String.replace(panel, ~r/[()]|\*/u, " ")

    (panel =~ @fruit_names or panel =~ ~r/organic plums/u) and
      not (panel =~ ~r/olio|farina|amido|sciroppo|bevanda|acqua|estratto|verdure|carot|pomodor/u) and
      Enum.all?(Dispensa.Finder.words(plain), fn word ->
        Regex.match?(~r/^\d+%?$/u, word) or
          word in ~w(frutta mela mele pera pere banana banane fragole fragola mirtillo mirtilli albicocca albicocche pesca pesche mango purea purep linea biologica biologici bio da agricoltura biologico golden delicious circa polpa vitamina c succo di limone concentrato organic plums williams senza glutine)
      end)
  end

  defp cooking_vegetables?(panel) do
    words = Dispensa.Finder.words(panel)

    Enum.any?(words, &(&1 in ~w(spinaci erbette verza carote zucchine barbabietola))) and
      Enum.all?(words, &(&1 in (@salad_words ++ ~w(erbette verza carote barbabietola))))
  end

  defp salad_panel?(panel) do
    words = Dispensa.Finder.words(panel)
    Enum.any?(words, &(&1 in @leaves)) and Enum.all?(words, &(&1 in @salad_words))
  end
end
