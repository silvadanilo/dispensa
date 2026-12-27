defmodule Dispensa.Culinary.PanelVocabulary do
  @moduledoc "Additional ingredient vocabulary for public labels, after the animal checks."
  alias Dispensa.Barcode

  # Normalize expressions as a whole. In particular, do not accept arbitrary
  # extracts, fats or alcohol on the strength of a neighbouring plant.
  def compatible?(text) do
    text =
      if text =~ ~r/\b(?:farina|semola)\b/u and text =~ ~r/\bolio\b/u,
        do: String.replace(text, ~r/\bvino (?:bianco|rosso)\b/u, " "),
        else: text

    normalized =
      text
      |> String.replace(~r/\b(?:lievito di birra|lievito naturale di birra)\b/u, "lievito")
      |> String.replace(~r/\baceto di vino\b/u, "aceto")
      |> String.replace(~r/\b(?:mosto d['’ ]uva|mosto di uva)\b/u, "uva")
      |> String.replace(
        ~r/\b(?:estratt[oi]|infuso) (?:di |d['’])(?=malto|tè|orzo|rosmarino|lievito|vaniglia|caffè|camomilla|limone|frutta)/u,
        ""
      )
      |> String.replace(~r/\b(?:grasso|grassi) vegetal[ei]\b/u, "olio vegetale")
      |> String.replace(~r/\b(?:rosa canina|the verde)\b/u, "erbe")
      |> String.replace(~r/\bconservant[ei]\s*:?\s*(?=sorbato|metabisolfito|acido sorbico)/u, " ")
      |> String.replace(
        ~r/\b(?:contiene (?:solfiti|glutine)|alcoo?l etilico|olio essenziale|acido lattico|acido sorbico|anidride (?:carbonica|solforosa)|gomma arabica|e[ -]?(?:150d|220|223|224|270|290|322|331|412|415|440|450|503))\b/u,
        " "
      )
      |> String.replace(
        ~r/\b(?:semoule de blé dur|durum wheat semolina)\b/u,
        "semola di grano duro"
      )
      |> String.replace(~r/\b(?:wheat flour|farine de blé)\b/u, "farina di frumento")
      |> String.replace(~r/\b(?:water|eau)\b/u, "acqua")
      |> String.replace(~r/\b(?:sunflower oil|huile de tournesol)\b/u, "olio di girasole")
      |> String.replace(~r/\bsalt\b/u, "sale")
      |> String.replace(~r/\b(?:sugar|sucre)\b/u, "zucchero")

    match?({"compatible", _}, Barcode.classify_panel(normalized))
  end
end
