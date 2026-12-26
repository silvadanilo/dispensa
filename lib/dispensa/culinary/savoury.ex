defmodule Dispensa.Culinary.Savoury do
  @moduledoc """
  Preparation-specific evidence for savoury archive foods. Generic similarity
  never establishes readiness, the state of a dough or its nutritional basis.
  """

  alias Dispensa.Discovery.ArchiveRecovery

  @vegetables ~r/^en:vegetables[ -]+(?:un)?prepared[\/-](?:un)?processed[ (-]+frozen\)?$/iu
  @coating ~r/pastell|panat|tempura|crocchett|ripien|pangrattato|maionese|maionnaise|mayonnaise|besciamella|farina|impasto/u
  @frozen_veg ~r/^(?:scorzonera|fave|cavolo romanesco|fagiol(?:ini|i) verdi piatti|taccole|cavolfiori|broccoli|carote|biet[ae](?: erbette)?|indivia scarola)[ .%0-9]*$/u

  def frozen_tags(tags) do
    if Enum.any?(
         tags,
         &(&1 =~ @vegetables or
             &1 in ["en:Verdure surgelate", "en:Frozen shallots", "en:frozen-pizzas"])
       ),
       do: MapSet.put(tags, "en:frozen-foods"),
       else: tags
  end

  def frozen(n, t, e, tags) do
    plain = t |> ArchiveRecovery.without_traces() |> String.trim()

    cond do
      e >= 85 and e <= 260 and
        (("en:frozen-potatoes" in tags and n =~ ~r/\b(?:patasnella|extrafini|da forno)\b/u and
            (plain == "" or plain =~ ~r/^patate\b/u)) or
           (n =~ ~r/\bpotato petals\b/u and plain =~ ~r/^patat[ea]\b.*olio/u)) and
          not Regex.match?(
            ~r/pur[eè]|gnocch|ripien|zupp|friggitrice|solo in padella/u,
            n <> " " <> plain
          ) ->
        [oven_potatoes: "patate da forno"]

      Enum.any?(tags, &(&1 =~ @vegetables)) and n =~ ~r/^zucca\b.*grigliat/u and
        t =~ ~r/^zucca.*grigliat/u and e < 160 ->
        [roasted_squash: "zucca già cotta"]

      "en:frozen-pizzas" in tags and n =~ ~r/\bpizza\b/u and e >= 100 and e <= 400 and
          not Regex.match?(~r/base|impasto|preparato|pasta per/u, n) ->
        [topped_pizza: "pizza condita da cuocere"]

      "en:Frozen shallots" in tags and n =~ ~r/\bscalogno\b/u and t =~ ~r/^scalogno\b/u and
          e < 120 ->
        [soffritto: "scalogno"]

      e < 140 and not Regex.match?(@coating, n <> " " <> t) and
          (plain =~ @frozen_veg or
             (plain =~ ~r/^(?:misto di ortaggi|verdure miste surgelate)\b/u and
                plain =~ ~r/carote|cavolfior|broccoli|piselli/u)) ->
        [frozen_vegetable: "verdure da cuocere"]

      true ->
        []
    end
  end

  def saltimbocca?(n, t) do
    n =~ ~r/\bsaltimbocca\b/u and t =~ ~r/farina|flour|semola/u and
      t =~ ~r/acqua|water/u and t =~ ~r/lievito|yeast/u
  end

  def pastry_sheet?(n, t, tags) do
    ("en:puff-pastry-sheets" in tags and n =~ ~r/\bblätterteig\b/u and
       t =~ ~r/mehl/u and t =~ ~r/wasser/u) or
      ("en:raw-doughs" in tags and "en:pie-dough" in tags and n =~ ~r/\bsfoglia\b/u and
         t =~ ~r/^farina.*acqua.*(?:grassi|olio)/u and
         not Regex.match?(~r/ripien|farcit|crema|zucchero/u, t))
  end

  def classify(%{"archive" => true, "unit" => "g", "kcal" => e} = f, n, t, tags) do
    cond do
      e >= 200 and e <= 500 and pastry_sheet?(n, t, tags) ->
        [pastry_dough: "sfoglia da cuocere"]

      e >= 190 and e <= 360 and saltimbocca?(n, t) ->
        [bake_bread: "pane da infornare"]

      e >= 140 and e <= 380 and "en:pizzas" in tags and
        n =~ ~r/^pizz(?:a|ette) (?:alla|al|con) /u and t =~ ~r/farina/u and t =~ ~r/lievito/u and
        t =~ ~r/cipolla|pomodoro/u and not Regex.match?(~r/base|preparato|impasto per/u, n) ->
        [topped_pizza: "pizza condita da cuocere"]

      n =~ ~r/^(?:lievito|pasta) madre\b/u and not Regex.match?(~r/\bviv[oa]\b/u, n) and e >= 250 and
        e <= 500 and
        t =~ ~r/lievito (?:madre|naturale)/u and
        t =~ ~r/lievito (?:di birra )?(?:secco|essiccato)/u and
          not Regex.match?(~r/inattivo|disattivato/u, t) ->
        [baking_starter: "pasta madre con lievito secco"]

      n =~ ~r/^lievito.*\b(?:nutrizionale|alimentare)\b.*scaglie/u and e > 200 and
          (t =~ ~r/lievito alimentare/u or t == "") ->
        [yeast: "lievito alimentare in scaglie"]

      n =~ ~r/^lasagne\b/u and e > 280 and
          t =~ ~r/^farine de (?:maïs|riz)(?:, farine de (?:maïs|riz))*\.?$/u ->
        [lasagne: "lasagne secche"]

      n =~ ~r/^pizzoccher[iu]\b/u and e > 280 and t =~ ~r/^grano saraceno\b/u and f["carbs"] >= 50 ->
        [pasta: "pizzoccheri"]

      e < 90 and
        ((n =~ ~r/\bbrunoise\b/u and t =~ ~r/^cavolfiori\b/u) or
           (n =~ ~r/\bcubetti\b/u and t =~ ~r/^biete\b/u)) and
          ArchiveRecovery.without_traces(t) |> String.trim() =~ @frozen_veg ->
        [cook_veg: "ortaggi da cuocere"]

      e > 120 and e < 350 and f["protein"] >= 6 and
          ((n =~ ~r/^(?:soiapcici|cevapcici vegani|mini ?burgh?er?)\b/u and
              (t =~ ~r/soia|pisello/u or t == "")) or
             ("en:vegetarian-patties" in tags and n =~ ~r/\bburge\w*\b/u and
                t =~ ~r/pisello|soia/u)) ->
        [patty: "secondo vegetale da cuocere"]

      n =~ ~r/^tramezzin[oi]\b/u and e >= 140 and e <= 390 and
          (Enum.any?(~w(en:sandwiches en:club-sandwiches), &(&1 in tags)) or
             ("it:Panini veg" in tags and t =~ ~r/edamame/u)) ->
        [sandwich: "tramezzino farcito"]

      n =~ ~r/^condimento bianco\b/u and "en:vinegars" in tags and e <= 160 ->
        [vinegar: "aceto bianco"]

      n =~ ~r/^crema (?:di )?radicchio/u and t =~ ~r/^radicchio.*olio/u and
        "en:pasta-sauces" in tags and e > 180 ->
        [rich_sauce: "condimento al radicchio"]

      "en:bolognese-style-vegetarian-sauces" in tags and t =~ ~r/^tomaten.*sojamehl/u and e < 180 ->
        [ready_sauce: "ragù vegetale"]

      n =~ ~r/^passatina di pomodoro\b/u and t =~ ~r/^tomat/u and e < 90 ->
        [sauce: "passata di pomodoro"]

      t =~ ~r/^pat[eéè] di olive\b/u and t =~ ~r/denocciolat/u and e > 180 ->
        [savory_spread: "crema di olive"]

      true ->
        []
    end
  end

  def classify(_, _, _, _), do: []
end
