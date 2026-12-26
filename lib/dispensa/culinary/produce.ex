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
        name =~ ~r/\b(?:pomodor\w*|ciliegin\w*)\b.*secc(?:h[ie]|[ao])\b/u and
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
