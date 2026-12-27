defmodule Dispensa.Discovery.RetailBrew do
  @moduledoc """
  Recognise unsweetened espresso and teas for which the serving, unlike
  the dry product on the shelf, is a filtered beverage.
  """
  alias Dispensa.Discovery.ArchiveRecovery

  @other ~r/\b(?:solubil\w*|instant\w*|istantane\w*|lungo|americano|moka|cappuccin\w*|macchiato|latte|panna|ginseng|orzo|cicoria|zuccher\w*|dolcificant\w*|sciropp\w*|miele|aromatizz\w*|flavou?r\w*|caramell\w*|vanigli\w*|cioccolat\w*|cacao|liquor\w*|bevanda|preparat\w*|fredd\w*|ice|polvere|estratt\w*|matcha|decott\w*|cialde miste|assortit\w*|ripien\w*|dessert|gelat\w*|biscott\w*|ml|cl|litri?)\b/u
  @coffee ~r/\bcaffe(?: decaffeinato)? (?:tostato|torrefatto)(?: e)? (?:macinato|in grani)\b/u
  @pure_coffee ~r/^(?:ingredienti )?(?:miscela di )?caffe(?: 100| arabica| robusta| tostato| torrefatto| macinato| e| decaffeinato| in grani)*$/u
  @espresso ~r/\b(?:espresso|nespresso|ristretto|a modo mio|cialde ese)\b/u
  @tea [
    {~r/^(?:te|the) verde(?: sencha| classico| biologico)?$/u, "usda:171917", "tè verde"},
    {~r/^(?:te|the) nero(?: classico| biologico| deteinato)?$/u, "usda:173227", "tè nero"},
    {~r/^(?:fiori di )?camomilla(?: in fiori| setacciata| biologica)?(?: in filtro)?$/u,
     "usda:173232", "camomilla"}
  ]

  def identify(%{"name" => name, "unit" => "g"} = row) when is_binary(name) do
    sale = clean(row["sales_name"])
    panel = clean(ArchiveRecovery.without_traces(row["ingredients"] || ""))
    title = clean(name)
    aisle = clean(row["category"] || row["retail_category"])
    text = Enum.join([title, sale, panel], " ")

    cond do
      row["storage"] not in [nil, "pantry", "unknown"] or text =~ @other or
          aisle =~ ~r/\b(?:bibite|bevande|gelati|liquori|integratori|dolci al cucchiaio)\b/u ->
        nil

      (text =~ @espresso or aisle =~ @espresso) and
        (sale =~ @coffee or panel =~ @coffee) and
        (sale == "" or
           (sale =~ @coffee and
              not (sale =~ ~r/\b(?:con (?!macchin)|miscela per|aromi|alla|al gusto)\b/u))) and
          (panel in ["", "stili di vita kosher"] or panel =~ @pure_coffee) ->
        {"usda:171891", :coffee, "caffè espresso"}

      title =~ ~r/\b(?:filtri|bustine|tea bags|foglie)\b/u or aisle =~ ~r/\b(?:infusi|tisane)\b/u ->
        details = Enum.reject([sale, panel], &(&1 == ""))

        Enum.find_value(@tea, fn {pattern, id, label} ->
          if details != [] and Enum.all?(details, &(&1 =~ pattern)) and
               not (title =~ ~r/\b(?:al|alla|con|altri|mix)\b/u) and
               consistent_title?(title, label) do
            {id, :infusion, label}
          end
        end)

      true ->
        nil
    end
  end

  def identify(_), do: nil

  defp consistent_title?(title, label) do
    families = [
      {"tè verde", ~r/\b(?:(?:te|the) verde|green tea)\b/u},
      {"tè nero", ~r/\b(?:(?:te|the) nero|black tea)\b/u},
      {"camomilla", ~r/\bcamomilla\b/u}
    ]

    Enum.filter(families, fn {_, re} -> title =~ re end) |> Enum.map(&elem(&1, 0)) == [label]
  end

  defp clean(text) do
    (text || "")
    |> String.downcase()
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{Mn}/u, "")
    |> String.replace(~r/[^a-z0-9]+/u, " ")
    |> String.trim()
  end
end
