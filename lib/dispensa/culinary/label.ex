defmodule Dispensa.Culinary.Label do
  @moduledoc """
  A second reading of the product description, independent of barcode, shop
  and source taxonomy. Never replace the original label on the card.
  """
  alias Dispensa.Discovery.{ArchiveForms, ArchiveRecovery}

  @size ~r/\s+(?:\d+\s*[x×]\s*)?\d+(?:[.,]\d+)?\s*(?:kg|g|gr|ml|cl|l)\s*$/u

  def name(text) do
    text |> String.downcase() |> String.replace(~r/[_’'–-]/u, " ") |> String.trim()
  end

  def title(f) do
    full = name(f["name"])
    brand = if is_binary(f["brand"]), do: name(f["brand"]), else: ""
    without_pack = String.replace(full, @size, "")

    if brand != "" and String.starts_with?(without_pack, brand <> " ") do
      String.replace_prefix(without_pack, brand, "") |> String.trim()
    else
      without_pack
    end
  end

  def panel(text) do
    text
    |> ArchiveRecovery.without_traces()
    |> String.downcase()
    |> String.replace(~r/^\s*ingredient[i]?\s*[:;]\s*/u, "")
    |> String.replace(~r/[_*]+/u, "")
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
  end

  # Only retry a missing classification. Do not repair a truncated ingredient
  # list, a marketing slogan or an unresolved net/drained basis by trimming.
  def retry?(f, title, panel) do
    title != "" and
      not Regex.match?(~r/[,;] *[a-z]{1,2}$|\b(?:dal|since)\s+\d{4}\b/u, panel) and
      not (title =~ ~r/pomodor.*secch/u and panel =~ ~r/olio/u and is_nil(f["weight_basis"]))
  end

  def single_count?(row) do
    row["ingredients_n"] in [nil, 0, 1] and row["unknown_ingredients_n"] in [nil, 0]
  end

  # Dry staples may have a legal name and a trace notice but no ingredient list.
  # Require the *entire* title and a plausible dry profile, never a flavour
  # keyword. Keep the actual panel (or its absence) for display.
  def denomination(%{"unit" => unit, "name" => name} = f)
      when unit in ["g", "ml"] and is_binary(name) do
    n = title(f) |> String.replace(~r/["«»]/u, "") |> String.replace(~r/\s+/u, " ")
    t = panel(f["ingredients"] || "")
    plain = t =~ ~r/^[\s.;,]*$/u or String.trim_trailing(t, ".") == n

    cond do
      not plain or f["ingredients_checked"] == false ->
        nil

      unit == "g" and
          n =~
            ~r/^(?:bio )?(?:farina (?:integrale )?di (?:grano (?:tenero|duro|saraceno)|frumento|riso|avena|segale|farro)|semola (?:rimacinata )?(?:di )?grano duro)(?: (?:tipo (?:00?|1|2|manitoba)|integrale|bio|rimacinata|manitoba))*$/u ->
        {:flour, "farina di cereali"}

      unit == "g" and n =~ ~r/^(?:bio )?farina di ceci(?: bio)?$/u ->
        {:chickpea_flour, "farina di ceci"}

      unit == "g" and
          n =~ ~r/^(?:bio )?farina (?:bramata )?di mais(?: bramata| fioretto| per polenta)?$/u ->
        {:cornmeal, "farina di mais"}

      unit == "g" and
          n =~
            ~r/^(?:bio )?zucchero(?: semolato| bianco| finissimo| di (?:pura )?canna| grezzo| integrale| bio| demerara| moscovado)*$/u ->
        {:sugar, "zucchero"}

      true ->
        ArchiveForms.single(%{"name" => n, "unit" => unit, "ingredients" => ""})
    end
  end

  def denomination(_), do: nil

  # Keep a recognizable denomination even if the table still needs checking.
  def staple(%{"kcal" => e, "fat" => fat, "carbs" => c} = f)
      when is_number(e) and is_number(fat) and is_number(c) do
    protein = f["protein"]

    case denomination(f) do
      {:flour, _} = form when e >= 275 and e <= 410 and c >= 45 and fat < 12 ->
        [form]

      {:chickpea_flour, _} = form
      when e >= 280 and e <= 425 and is_number(protein) and protein >= 15 ->
        [form]

      {:cornmeal, _} = form when c >= 55 and e >= 275 and e <= 410 ->
        [form]

      {:sugar, _} = form when c >= 90 and e >= 355 and e <= 420 and fat <= 1 ->
        [form]

      {:oil, _} = form when e >= 790 and fat >= 85 ->
        [form]

      {role, _} = form
      when role in [
             :puffed,
             :dry_grain,
             :rice,
             :slow_grain,
             :split_lentils,
             :dry_lentils,
             :dry_split_pulses,
             :oats
           ] and e >= 270 and e <= 440 ->
        [form]

      {role, _} = form
      when role in [:nuts, :seeds, :pistachios, :cashews] and e >= 400 and fat >= 20 ->
        [form]

      {role, _} = form when role in [:dates, :dried_fruit] and e >= 180 and e <= 410 ->
        [form]

      {:cocoa, _} = form when e >= 200 and e <= 490 ->
        [form]

      _ ->
        []
    end
  end

  def staple(_), do: []

  def independent(%{"unit" => "g"} = f) do
    n = title(f)
    t = panel(f["ingredients"] || "")
    e = f["kcal"]

    cond do
      n =~ ~r/^(?:bio )?(?:silken tofu|tofu (?:vellutato|setoso|silken))\b/u and
        t =~ ~r/^(?:acqua|soia|water|soybeans)\b/u and t =~ ~r/soia|soy/u and
        e < 160 and not Regex.match?(~r/\b(?:salsa|ripieno|dessert|cacao|burger)\b/u, n) ->
        [silken: "tofu vellutato"]

      n =~
        ~r/\b(?:cavatelli|orecchiette|trofie|strozzapreti|pici|strascinati|fettuccelle|fusilloni)\b/u and
        t =~ ~r/^semola (?:di )?grano duro(?: italiano| integrale)?(?:,?\s*(?:e )?acqua)?[., ]*$/u and
          not Regex.match?(~r/ripien|rag[uù]|sugo|condit|pront|istantane/u, n) ->
        cond do
          e >= 300 and e <= 400 -> [pasta: "pasta secca"]
          e >= 200 and e < 300 and t =~ ~r/\bacqua\b/u -> [fresh_pasta: "pasta fresca"]
          true -> []
        end

      n =~ ~r/\b(?:monoporzion\w*|pront[ao])\b.*\b(?:crema|vellutata|passato)\b/u and
        t =~ ~r/\bacqua\b/u and t =~ ~r/zucca|carot|pisell|fagiol|porr[oi]|patate|zucchin/u and
          e <= 120 ->
        [ready_soup: "crema di verdure"]

      true ->
        staple(f)
    end
  end

  def independent(f), do: staple(f)
end
