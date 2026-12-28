defmodule Dispensa.Discovery.RetailFacts do
  @moduledoc """
  Interpret explicit facts supplied alongside an incomplete product title.
  Never copy a free-text description into the ingredient panel.
  """
  alias Dispensa.Discovery.{ArchiveRecovery, Screen}

  @dry ~r/^(?:fagioli|ceci|piselli|lenticchie|farina|riso|fecola|mandorle|noci)\b/iu
  @baby ~r/\b(?:alimento|prodotto|preparato) (?:biologico )?per (?:la prima |l['’])infanzia\b/iu
  @alcohol ~r/\b(?:ripien[oaie]|farcit[oaie]) (?:al |con |di )(?:liquore|rum|brandy|cointreau|whisk[e]?y|vodka)\b/iu

  def normalize(row) do
    row |> description() |> storage() |> bounded()
  end

  def excluded(row) do
    description = row["description"] || ""

    cond do
      not is_binary(description) ->
        nil

      is_binary(row["sales_name"]) and
          row["sales_name"] =~ ~r/\b(?:complemento|integratore) alimentare\b/iu ->
        :destination

      description =~ @baby ->
        :destination

      description =~ @alcohol and is_binary(row["ingredients"]) and
          (row["ingredients"] || "") =~
            ~r/\b(?:liquore|rum|brandy|cointreau|whisk[e]?y|vodka)\b/iu ->
        :alcohol

      row["ingredients"] in ["", nil] and
          description =~
            ~r/^(?:praline di cioccolato al latte|latte di kefir|latte vaccino|yogurt di latte|formaggio di latte)\b/iu ->
        :animal

      true ->
        nil
    end
  end

  # Disambiguate misleading names before the generic ingredient classifiers.
  # These roles still pass MenuForms' nutrition, format and evidence checks.
  def form(%{"name" => name, "ingredients" => ingredients, "unit" => "g"} = row)
      when is_binary(name) and is_binary(ingredients) and ingredients != "" do
    panel = ArchiveRecovery.without_traces(ingredients)
    sale = if is_binary(row["sales_name"]), do: row["sales_name"], else: ""

    cond do
      name =~ ~r/^pasta di (?:cipolla|scalogno)$/iu and
          panel =~ ~r/^(?:cipolla|scalogno) \d+(?:[.,]\d+)?%.*\bolio\b/iu ->
        [soffritto: "pasta aromatica"]

      name =~ ~r/^(?:pasta e fagioli|minestrone|zuppa)\b/iu and
        sale =~ ~r/^piatto pronto a base di\b/iu and
          panel =~ ~r/^acqua,\s*(?:fagioli|verdure|legumi)/iu ->
        [ready_soup: "minestra pronta"]

      name =~ ~r/^(?:misto|zuppa) di (?:legumi|cereali)\b/iu and sale =~ ~r/\bsecch[ie]\b/iu and
        panel =~ ~r/\b(?:fagioli|ceci)\b/iu and not (panel =~ ~r/\bacqua\b|precott/iu) ->
        [soak_soup: "cereali e legumi secchi"]

      name =~ ~r/^piselli e carote al vapore\b/iu and
          panel =~ ~r/^ortaggi in proporzione variabile/iu ->
        [seasoned_vegetable: "ortaggi al vapore"]

      name =~ ~r/^salsa (?:al|di) pomodoro con verdure\b/iu and
          panel =~ ~r/^(?:polpa di pomodoro|pomodoro)\b/iu ->
        [ready_sauce: "sugo di verdure"]

      name =~ ~r/^salsicce vegetali\b/iu and panel =~ ~r/^proteine di (?:soia|pisello)\b/iu ->
        [patty: "salsicce vegetali"]

      name =~ ~r/^salsa teriyaki$/iu and panel =~ ~r/\bsalsa di soia\b/iu ->
        [soy_sauce: "salsa teriyaki"]

      name =~ ~r/^lingue croccanti con semi\b/iu and panel =~ ~r/^farina di (?:frumento|grano)/iu ->
        [crackers: "lingue croccanti"]

      name =~ ~r/^arachidi ricoperte gusto\b/iu and panel =~ ~r/^arachidi\b.*\bcopertura\b/iu and
        panel =~ ~r/\bsale\b/iu and not (panel =~ ~r/cioccolat|caramell/iu) ->
        [savory_nuts: "arachidi ricoperte"]

      name =~ ~r/^pistacchi sgusciati aromatizzati\b/iu and panel =~ ~r/^pistacchi\b.*\bsale\b/iu ->
        [savory_nuts: "pistacchi salati"]

      name =~ ~r/^snack con arachidi\b/iu and
          panel =~ ~r/^farina di mais\b.*\barachidi\b.*\bsale\b/iu ->
        [chips: "snack di mais"]

      name =~ ~r/^mix di frutta secca e cioccolato\b/iu and
        panel =~ ~r/\buvetta\b/iu and panel =~ ~r/\bcioccolato\b/iu ->
        [trail_mix: "frutta secca e cioccolato"]

      name =~ ~r/^(?:maxi )?croccante alle (?:arachidi|mandorle|nocciole)$/iu and
          panel =~ ~r/\bzucchero\b.*sciroppo/iu ->
        [candy: "croccante"]

      name =~ ~r/^bevanda\b/iu and sale =~ ~r/^(?:bevanda|bibita) analcolica\b/iu and
        panel =~ ~r/\bsuc(?:co|chi)\b/iu and not (panel =~ ~r/caffeina|taurina/iu) ->
        [beverage: "bevanda alla frutta"]

      name =~ ~r/^patate\b.*surgelate\b/iu and sale =~ ~r/\bprefritte e surgelate\b/iu and
          panel =~ ~r/^patate\b.*\bolio\b/iu ->
        [oven_potatoes: "patate prefritte"]

      name =~ ~r/^(?:filetti di arancia al cioccolato|amarene ricoperte di cioccolato)\b/iu and
          panel =~ ~r/cioccolato (?:extra ?)?fondente/iu ->
        [chocolate: "frutta al cioccolato"]

      name =~ ~r/^pane (?:baguette )?precott[oa]\b/iu and panel =~ ~r/^farina\b.*\blievito\b/iu ->
        [bake_bread: "pane precotto"]

      true ->
        []
    end
  end

  def form(_), do: []

  defp description(%{"description" => desc, "name" => title} = row)
       when is_binary(desc) and is_binary(title) and desc != "" do
    cond do
      row["sales_name"] not in [nil, ""] ->
        row

      String.length(desc) <= 210 and
          desc =~
            ~r/^(?:piatto pronto a base di|misto di (?:legumi|cereali) e (?:cereali|legumi) secchi|(?:bevanda|bibita) analcolica|patate .*prefritte e surgelate)\b/iu ->
        Map.put(row, "sales_name", desc)

      title =~ @dry and desc =~ @dry and row["ingredients"] in ["", nil] and
        String.length(desc) <= 160 and not String.contains?(desc, "/") ->
        Map.put(row, "sales_name", desc)

      title =~ ~r/^yog[h]?urt(?: cremoso)? (?:alla|di) soia$/iu and
        row["vegan_statement"] == "Adatto ai vegani" and
        desc =~ ~r/^preparazione fermentata a base di soia\b/iu and
          not ArchiveRecovery.animal?(desc) ->
        Map.merge(row, %{
          "source_title" => title,
          "sales_name" => desc,
          "name" =>
            title
            |> String.replace(~r/^yogh?urt/iu, "Preparazione fermentata")
            |> String.replace(~r/\bcremoso\b/iu, "cremosa")
        })

      true ->
        row
    end
  end

  defp description(row), do: row

  # Use the unopened form only. A chilled ready meal, fresh dough or
  # canned legume must not inherit the dry ingredient's storage.
  defp dry?(%{"name" => name, "unit" => "g", "kcal" => kcal} = row, desc)
       when is_binary(name) and is_number(kcal) and kcal >= 270 and desc != "" do
    dry_nuts = ~r/^(?:arachidi|noci|mandorle|pistacchi|anacardi|nocciole)\b/iu

    crisp =
      ~r/^(?:crackers?|grissini|gallette|fette biscottate|farro soffiato|riso soffiato|fiocchi di mais)\b/iu

    label = name <> " " <> desc

    cond do
      label =~
          ~r/\b(?:fresc\w*|umid\w*|pront\w*|refrigerat\w*|precott\w*|surgelat\w*|decongelat\w*)\b/iu ->
        false

      name =~ dry_nuts and desc =~ dry_nuts ->
        desc =~ ~r/\b(?:tostat\w*|sgusciat\w*|in guscio|pelat\w*)\b/iu

      name =~ crisp and desc =~ crisp ->
        true

      desc =~ ~r/^pasta (?:di semola|secca|a base di farina|senza glutine)\b/iu ->
        is_binary(row["ingredients"]) and row["ingredients"] =~ ~r/^(?:semola|farina)\b/iu

      desc =~ @dry ->
        not is_nil(Dispensa.Discovery.RetailDry.identify(row))

      true ->
        false
    end
  end

  defp dry?(_, _), do: false

  defp storage(%{"storage" => "unknown", "description" => desc} = row) when is_binary(desc) do
    kind =
      cond do
        desc =~ ~r/\b(?:non surgelat\w*|dopo (?:lo scongelamento|l['’]apertura))\b/iu ->
          nil

        desc =~ ~r/\bsurgelat[ieoa]\b/iu ->
          "frozen"

        is_binary(row["name"]) and
          desc =~ ~r/^(?:gelato\b|gelati\b|sorbetto\b|cono di cialda con gelato\b)/iu and
            (row["name"] || "") =~ ~r/\b(?:gelat[oi]|sorbett[oi]|con[oi] gelato)\b/iu ->
          "frozen"

        desc =~ ~r/\bdecongelat[oaie]\b/iu ->
          "fridge"

        dry?(row, desc) ->
          "pantry"

        true ->
          nil
      end

    if kind && row["storage_text"] in [nil, ""] do
      Map.merge(row, %{
        "storage" => kind,
        "storage_estimated" => true,
        "storage_source" => "retail_description"
      })
    else
      row
    end
  end

  defp storage(row), do: row

  # A labelled "<0.5 g" gives a ceiling even though there is no point
  # measurement. Use that ceiling for planning only and retain the operator.
  @names %{"carbs" => "carboidrati", "fat" => "grassi", "protein" => "proteine"}
  defp bounded(
         %{"nutrition_issue" => "missing_macros", "macro_upper_bounds" => bounds, "unit" => "g"} =
           row
       )
       when is_map(bounds) and map_size(bounds) > 0 do
    candidate = Map.merge(row, bounds)

    if row["nutrition_basis"] in [nil, "100g"] and row["weight_basis"] in [nil, "net"] and
         Enum.all?(bounds, fn {k, v} ->
           Map.has_key?(@names, k) and is_nil(row[k]) and is_number(v) and v > 0 and v <= 0.5
         end) and
         Screen.valid_macros?(candidate) do
      limits =
        Map.new(bounds, fn {k, v} ->
          {@names[k], "<" <> String.replace(to_string(v), ".", ",") <> " g"}
        end)

      note =
        String.trim(
          (row["nutrition_note"] || "") <>
            " Nei calcoli si usa il limite superiore dichiarato per " <>
            Enum.join(Map.keys(limits), ", ") <> "."
        )

      Map.merge(candidate, %{
        "limits" => limits,
        "nutrition_note" => note,
        "estimated" => true,
        "nutrition_issue" => nil
      })
    else
      row
    end
  end

  defp bounded(row), do: row
end
