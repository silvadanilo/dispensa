defmodule Dispensa.Culinary.Preserves do
  @moduledoc """
  Identify prepared vegetables and condiments from their actual composition.
  The edible basis of a preserve is declared or estimated explicitly; the net
  mass of a jar is not taken as the mass of its drained contents.
  """

  alias Dispensa.Discovery.ArchiveRecovery

  @oil ~r/\b(?:olio (?:di semi di (?:girasole|mais)|di oliva|d.oliva|extra vergine (?:di oliva|d.oliva)|extravergine (?:di oliva|d.oliva))|huile de tournesol|sunflower seed oil|aceite de (?:oliva|semilla de girasol))\b/u
  @oil_pct Regex.compile!(@oil.source <> "\\s*\\(?" <> "(\\d+(?:[.,]\\d+)?)\\s*%", "u")
  @solids_pct ~r/^.{0,110}?(\d+(?:[.,]\d+)?)\s*%/u
  @vinegar ~r/aceto|vinegar|vinaigre/u
  @veg_start ~r/^\s*["*]*(?:melanzan\w*|carciof\w*|radicchio|funghi|broccoli|peperon\w*|vegetali|ortaggi|verdure|grilled artichoke)\b/u
  @dried_tomato ~r/^\s*["*]*pomodor\w*(?: ciliegin\w*)? (?:semi.?secch\w*|secch\w*|essiccat\w*|disidratat\w*)\b/u
  @unknown_mixture ~r/\b(?:kit|assortiment\w*|assortit\w*|sapori di|marmellata|farina|impasto|ripien\w*|farcit\w*|surgelat\w*|crude|crudo)\b/u
  @drained_labels [
    "pomodori secchi sgocciolati",
    "verdure conservate sgocciolate",
    "verdure miste in salamoia"
  ]
  @whole_labels [
    "pomodori secchi sott’olio",
    "verdure conservate sott’olio",
    "funghi conservati sott’olio",
    "condimento piccante sott’olio",
    "insalata con condimento",
    "insalata capricciosa"
  ]

  def classify(
        %{"archive" => true, "unit" => "g", "fat" => fat, "kcal" => kcal} = food,
        name,
        text,
        tags
      )
      when is_number(fat) and is_number(kcal) do
    panel = text |> ArchiveRecovery.without_traces() |> String.trim()

    cond do
      name =~ @unknown_mixture or food["requires_cooking"] == true or "en:frozen-foods" in tags ->
        []

      kcal < 100 and name =~ ~r/\b(?:fire roasted tomato|tomatoes unpeeled)\b/u and
        panel =~ ~r/^(?:organic fire roasted tomatoes|small red .*tomatoes)/u and
          panel =~ ~r/tomato juice/u ->
        [sauce: "pomodoro"]

      kcal < 180 and name =~ ~r/\b(?:tomato marinara|marinara sauce)\b/u and
        panel =~ ~r/^crushed tomatoes\b/u and panel =~ ~r/garlic/u and panel =~ @oil ->
        [ready_sauce: "sugo al pomodoro"]

      kcal < 160 and name =~ ~r/\btomato paste\b/u and
        panel =~ ~r/^(?:organic )?tomato paste\b/u and not Regex.match?(@oil, panel) ->
        [tomato_paste: "concentrato di pomodoro"]

      kcal >= 180 and kcal <= 550 and name =~ ~r/\b(?:pest[oi]|crema di canapa e basilico)\b/u and
        panel =~ @oil and panel =~ ~r/basilico|pomodor\w* secch\w*/u and
          panel =~ ~r/anacard\w*|mandorl\w*|pinol\w*|semi di canapa/u ->
        [pesto: "pesto vegetale"]

      kcal >= 150 and kcal <= 450 and
        name =~ ~r/\b(?:cr[eéè]me d.artichauts|crema di carciofi)\b/u and
        panel =~ ~r/^(?:artichauts|carciofi)\b/u and panel =~ @oil ->
        [savory_spread: "crema di carciofi"]

      kcal <= 120 and name =~ ~r/\b(?:pasta di capperi|cr[eéè]me de câpres)\b/u and
        panel =~ ~r/^(?:capperi|câpres)\b/u and panel =~ ~r/senape|moutarde/u ->
        [mustard: "crema di capperi e senape"]

      kcal <= 130 and name =~ ~r/\b(?:pickle relish|relish di cetrioli)\b/u and
        panel =~ ~r/^(?:cucumber|cetriol\w*)\b/u and panel =~ @vinegar ->
        [savory_spread: "relish di cetrioli"]

      food["weight_basis"] != "drained" and kcal < 240 and
        name =~ ~r/\b(?:regionali|insalata|con mele e noci)\b/u and
        panel =~ ~r/^ortaggi in proporzione/u and panel =~ ~r/lattugh|rucola/u and
        panel =~ ~r/bustine separate/u and panel =~ @oil ->
        [dressed_salad: "insalata con condimento"]

      food["weight_basis"] != "drained" and kcal < 320 and name =~ ~r/\bcapricciosa\b/u and
        panel =~ ~r/^salsa vegetale|^ortaggi misti/u and
        panel =~ ~r/sedano rapa/u and panel =~ ~r/carote/u and panel =~ ~r/peperoni/u and
          panel =~ @oil ->
        [dressed_salad: "insalata capricciosa"]

      food["weight_basis"] != "drained" and kcal >= 150 and kcal <= 500 and
        name =~ ~r/\b(?:crema d[io] pepperoni|crema di peperoncin\w*|bomba piccante)\b/u and
        panel =~ @veg_start and panel =~ @oil and panel =~ @vinegar and
          panel =~ ~r/peperoncino piccante/u ->
        [hot_relish: "condimento piccante sott’olio"]

      food["weight_basis"] != "drained" and kcal >= 120 and kcal <= 450 and
        name =~ ~r/\bpeperoncino\b/u and
        panel =~ ~r/^peperoncino|^pimiento picante/u and panel =~ @oil ->
        [hot_relish: "condimento piccante sott’olio"]

      kcal >= 75 and kcal <= 420 and panel =~ @dried_tomato and panel =~ @oil and
          not Regex.match?(~r/crema|pesto|pat[eèé]|salsa/u, name) ->
        case oily_basis(food, panel) do
          :drained -> [drained_preserve: "pomodori secchi sgocciolati"]
          :whole -> [oil_preserve: "pomodori secchi sott’olio"]
          nil -> []
        end

      kcal >= 40 and kcal <= 490 and panel =~ @veg_start and panel =~ @oil and
          (name =~
             ~r/grigliat|grilled|trifolat|contadina|a filetti|inter[io]|sott.olio|condimento/u or
             Enum.any?(tags, &(&1 =~ ~r/canned-vegetables|canned-mushrooms|sott.olio/u))) ->
        case oily_basis(food, panel) do
          :drained ->
            [drained_preserve: "verdure conservate sgocciolate"]

          :whole ->
            if panel =~ ~r/^funghi\b/u,
              do: [oil_preserve: "funghi conservati sott’olio"],
              else: [oil_preserve: "verdure conservate sott’olio"]

          nil ->
            []
        end

      "en:prepared-salads" in tags and name =~ ~r/^insalata russa(?: di tofu)?$/u and
        kcal < 370 and panel == "" and food["evidence"] == "label" ->
        [dressed_salad: "insalata russa"]

      food["weight_basis"] != "as_sold" and kcal < 90 and fat <= 3 and
        panel =~ ~r/^(?:ortaggi|verdure) in proporzione variabile/u and
        panel =~ ~r/cetrioli/u and panel =~ ~r/carote/u and
          (panel =~ @vinegar or
             (name =~ ~r/risoinsieme senza olio/u and panel =~ ~r/acqua, sale/u)) ->
        [pickled: "verdure miste in salamoia"]

      true ->
        []
    end
  end

  def classify(_, _, _, _), do: []

  defp oily_basis(%{"weight_basis" => "drained"}, _), do: :drained
  defp oily_basis(%{"weight_basis" => "as_sold"}, _), do: :whole

  defp oily_basis(food, panel) do
    fat = food["fat"]
    oil = percentage(panel, @oil_pct)
    solids = percentage(panel, @solids_pct)

    cond do
      is_number(oil) and fat < oil - 5 ->
        :drained

      is_number(oil) and abs(fat - oil) <= 5 ->
        :whole

      is_number(oil) ->
        nil

      is_number(solids) and fat >= 15 and fat >= 100 - solids - 8 and fat <= 100 - solids + 3 ->
        :whole

      true ->
        nil
    end
  end

  defp percentage(panel, pattern) do
    with [_, printed] <- Regex.run(pattern, panel),
         {amount, ""} <- Float.parse(String.replace(printed, ",", ".")),
         true <- amount > 0 and amount < 100 do
      amount
    else
      _ -> nil
    end
  end

  def prepare(food, role) do
    label =
      case food["roles"] do
        [[_, name]] -> name
        _ -> nil
      end

    cond do
      role in [:drained_preserve, :pickled] and label in @drained_labels and
        is_number(food["drained_g"]) and food["weight_basis"] != "drained" ->
        food
        |> Map.merge(%{
          "weight_basis" => "drained",
          "pack" => food["drained_g"],
          "sale_pack" => food["sale_pack"] || food["pack"]
        })
        |> estimate(
          "Valori applicati al prodotto sgocciolato come stima. Peso sgocciolato dichiarato."
        )

      role in [:drained_preserve, :pickled] and label in @drained_labels and
          food["weight_basis"] != "drained" ->
        food
        |> Map.merge(%{
          "weight_basis" => "drained",
          "pack" => nil,
          "sale_pack" => food["sale_pack"] || food["pack"]
        })
        |> estimate(
          "Valori applicati al prodotto sgocciolato come stima. Peso sgocciolato da verificare."
        )

      role in [:oil_preserve, :hot_relish, :dressed_salad] and label in @whole_labels and
          food["weight_basis"] not in ["drained", "as_sold"] ->
        food
        |> Map.put("weight_basis", "as_sold")
        |> estimate(
          "Valori applicati al prodotto insieme al condimento come stima. Base da controllare sull'etichetta."
        )

      true ->
        food
    end
  end

  defp estimate(food, note) do
    Map.merge(food, %{
      "estimated" => true,
      "nutrition_note" =>
        Enum.join(Enum.reject([food["nutrition_note"], note], &(&1 in [nil, ""])), " ")
    })
  end
end
