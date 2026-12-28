defmodule Dispensa.Discovery.RetailTitles do
  @moduledoc """
  Disambiguate retailer titles against the ingredient panel before classification.
  Preserve both source strings and leave composition, claims and allergens alone.
  """

  alias Dispensa.Discovery.{ArchiveRecovery, PublicProduct, Screen}

  @advice ~r/[,;.]\s+(?:ideal[ei] per|adatt[oaie] a|(?<=g, )insaporitore per|per arricchire di gusto)\s+/iu
  @seasoning ~r/\b(?:insaporitore|insapore|miscela di (?:sale|erbe aromatiche))\b/iu
  @spice ~r/\b(?:alloro|aglio|aneto|basilico|cannella|cardamomo|chiodi di garofano|cipolla|coriandolo|cumino|curcuma|curry|finocchio|ginepro|maggiorana|noce moscata|origano|paprika|pepe|peperoncino|prezzemolo|rosmarino|salvia|sesamo|timo|zafferano|zenzero)\b/iu
  @qualifiers ~w(agente antiagglomerante contiene naturalmente anidride solforosa
    sale fino iodato iodio protetto presal potassio pari circa a mg di per g marino
    scorza limone arancia senape lauro fieno greco dolce affumicata
    biologico bio foglie bacche semi grani fiocchi in nero verde bianco
    essicate essicati essiccati essiccato essiccata essiccate macinato macinata
    interi intera frantumate frantumato e piper nigrum eugenia caryophyllus
    zingiber officinale allium sativum senza glutine naturale)

  # "Per latte" describes how to serve the coffee. "Con latte" would be
  # composition. Require the complete sales denomination for the former.
  def normalize(%{"name" => name, "sales_name" => sale, "ingredients" => ""} = row)
      when is_binary(name) and is_binary(sale) do
    title =
      name
      |> String.replace(~r/\bper latte\s*/iu, "")
      |> String.replace(~r/\bcaffe['’]/iu, "Caffè")
      |> String.trim()

    if name =~ ~r/\bper latte\b/iu and title =~ ~r/\bcaffè solubile\b/iu and
         sale =~ ~r/^(?:100% )?caffè solubile(?:\. senza glutine)?\.?$/iu and
         not PublicProduct.animal_allergen?(row["allergens"] || "") do
      preserve(
        row,
        "name",
        "source_title",
        name,
        title
      )
    else
      row
    end
  end

  def normalize(%{"name" => name, "ingredients" => panel} = row)
      when is_binary(name) and is_binary(panel) and panel != "" do
    sale = row["sales_name"] || ""

    if is_binary(sale) and candidate?(name, sale) and is_binary(row["allergens"] || "") and
         row["ingredients_checked"] != false and
         not Screen.incomplete_ingredients?(panel) and not ArchiveRecovery.animal?(panel) and
         not PublicProduct.animal_allergen?(row["allergens"] || "") do
      panel = ArchiveRecovery.without_traces(panel) |> String.trim()

      if panel == "" do
        row
      else
        {title, label} = qualify(name, sale, panel, row)

        row
        |> preserve("name", "source_title", name, title)
        |> preserve("sales_name", "source_sales_name", sale, label)
      end
    else
      row
    end
  end

  def normalize(row), do: row

  defp preserve(row, _, _, value, value), do: row

  defp preserve(row, key, source, original, value) do
    row |> Map.put_new(source, original) |> Map.put(key, value)
  end

  defp candidate?(name, sale) do
    name =~ @advice or
      name <> " " <> sale =~
        ~r/\b(?:carn[ei]|pesce|gelatin[ae]|s\/latte|salsicc(?:ia|e)|no-salmon|peanut-butter|per yogurt|centro latte|preparato per pollo|curcuma latte|guarnizione|per decorazione|per aromatizzare|condimento in polvere|insaporitore|noodles|crème caramel|al gusto rum|senape)\b/iu
  end

  defp qualify(name, sale, panel, row) do
    # Only trim serving advice when the product type and the complete
    # ingredient list agree. Never erase a free-form suffix ("con latte").
    cond do
      sale =~ ~r/^(?:guarnizione|crema)\b/iu and
          panel =~ ~r/^(?:sciroppo|edulcoranti|zucchero)\b/iu ->
        {name,
         String.replace(
           sale,
           ~r/ per (?:decorazione di )?gelati, (?:dessert|dolci), yogurt e macedonie\b/iu,
           ""
         )}

      sale =~ ~r/^condimento in polvere con spezie\b/iu and
        panel =~ @spice and panel =~ ~r/\bsale\b/iu ->
        advice = ~r/\s+per (?:pollo|costine(?: di maiale)?) al forno\b/iu
        {String.replace(name, advice, ""), String.replace(sale, advice, "")}

      sale =~ ~r/^insaporitore con \w+, \w+ e \w+$/iu and
        name =~ ~r/\b(?:air\s*-\s*fry(?: mix)?|per) pollo\b/iu and
        panel =~ ~r/\bspezie\b/iu and panel =~ @spice ->
        {sale, sale}

      sale =~ ~r/^salsa a base di salsa di soia\b/iu and panel =~ ~r/^salsa di soia\b/iu ->
        {name, String.replace(sale, ~r/ per insalata a base di pesce, poke$/iu, " per poke")}

      sale =~ ~r/^noodles\b.+\bgusto (manzo|pollo)\b/iu and
        panel =~ ~r/^noodles\b/iu and panel =~ ~r/\barom[ai]\b/iu ->
        {String.replace(name, ~r/\b(?:beef|chicken) taste\b/iu, "aromatizzati"),
         String.replace(sale, ~r/\b(?:al )?gusto (?:manzo|pollo)\b/iu, "aromatizzati")}

      sale =~ ~r/^senape\b.+con vino (?:bianco|rosso)$/iu and
        panel =~ ~r/\bsemi di senape\b/iu and panel =~ ~r/\baceto\b/iu ->
        {name, String.replace(sale, ~r/ con vino (?:bianco|rosso)$/iu, "")}

      sale =~ ~r/^perline per aromatizzare il latte\b/iu and
          panel =~ ~r/^zucchero[,;]\s*cacao\b/iu ->
        label = String.replace(sale, ~r/il latte/iu, "bevande")
        {label, label}

      sale =~ ~r/^preparato per crème caramel\b/iu and panel =~ ~r/\bcarragenina\b/iu ->
        {String.replace(name, ~r/\bcrème caramel\b/iu, "budino al caramello"),
         String.replace(sale, ~r/\bcrème caramel\b/iu, "budino al caramello")}

      sale =~ ~r/^cioccolato fondente\b.+al gusto rum$/iu and
        not (panel =~ ~r/\b(?:rhum|rum|alcoo?l|liquore)\b/iu) and
          panel =~ ~r/\barom[ai]\b/iu ->
        {name, String.replace(sale, ~r/al gusto rum$/iu, "aromatizzato")}

      name =~ ~r/\bs\/latte\b/iu and
          (row["allergens"] || "") =~ ~r/\bnon contiene\s*:?\s*latte\b/iu ->
        {String.replace(name, ~r/\bs\/latte\b/iu, "senza latte"), sale}

      name =~ ~r/^salsiccia$/iu and
        sale =~ ~r/^preparazione alimentare vegetale a base di soia\b/iu and
          panel =~ ~r/^proteine di soia\b/iu ->
        {"Salsiccia vegetale di soia", sale}

      name =~ ~r/^salsicce veg\b/iu and panel =~ ~r/^proteine di soia\b/iu ->
        {String.replace(name, ~r/^salsicce veg\b/iu, "Salsicce vegetali"), sale}

      name =~ ~r/\bno-salmon\b/iu and sale =~ ~r/^preparazione alimentare vegetale\b/iu and
          panel =~ ~r/^proteine di (?:grano|soia|pisello)\b/iu ->
        {String.replace(name, ~r/\bno-salmon\b/iu, "vegetali"), sale}

      name =~ ~r/\bpeanut-butter\b/iu and panel =~ ~r/^arachidi\b/iu ->
        {String.replace(name, ~r/\bpeanut-butter\b/iu, "Peanut Butter"), sale}

      sale =~ ~r/^misto con frutta secca\b/iu and panel =~ ~r/\b(?:noci|mandorle|nocciole)\b/iu ->
        {String.replace(name, ~r/\bper yogurt\s+/iu, ""), sale}

      row["brand"] == "Centro Latte Rapallo" and sale =~ ~r/^(?:pasta fresca|gnocchi)$/iu and
          panel =~ ~r/\bfarina di grano\b/iu ->
        {String.replace_prefix(name, row["brand"] <> " ", ""), sale}

      name =~ ~r/\s+senza gelatina$/iu and panel =~ ~r/\b(?:zucchero|sciroppo)\b/iu ->
        {String.replace(name, ~r/\s+senza gelatina$/iu, ""), sale}

      panel =~ ~r/\bgelificante\s*[:(]\s*(?:pectine?|carragenina|agar)\b/iu ->
        {name, gel_label(sale)}

      name =~ ~r/\bpreparato per pollo al curry\b/iu and
          panel =~ ~r/^farina di riso,\s*curry\b/iu ->
        {String.replace(name, ~r/\bpreparato per pollo al curry\b/iu, "Preparato al curry"), sale}

      name =~ ~r/\bcurcuma latte\b.*\bper la preparazione del golden milk\b/iu and
          panel =~ ~r/^curcuma [\d.,]+%, cannella [\d.,]+%, zenzero\b/iu ->
        {name
         |> String.replace(~r/\bcurcuma latte\b/iu, "Mix alla curcuma")
         |> String.replace(
           ~r/\bmix per la preparazione del golden milk\b/iu,
           "per bevanda speziata"
         ), sale}

      (name =~ @advice or sale =~ @seasoning) and spice_panel?(panel) ->
        season(name, sale, panel)

      true ->
        {name, sale}
    end
  end

  defp gel_label(sale) do
    sale
    |> String.replace(~r/^preparato per gelatina per torte\b/iu, "Gelificante per torte")
    |> String.replace(~r/\bper la cottura di confetture e gelatine\b/iu, "per confetture")
  end

  defp spice_panel?(panel) do
    panel =~ @spice and
      panel
      |> String.downcase()
      |> String.replace(@spice, " ")
      |> String.replace("e536", "")
      |> String.split(~r/[^\p{L}]+/u, trim: true)
      |> Enum.all?(&(&1 in @qualifiers))
  end

  defp season(name, sale, panel) do
    [title | tail] = Regex.split(@advice, name, parts: 2)
    herbs = Regex.scan(@spice, String.downcase(panel)) |> List.flatten() |> Enum.uniq()

    cond do
      tail != [] and
          hd(tail) =~ ~r/\b(?:non|not|no|contiene|ingredienti|cani|gatti|mangime|integratore)\b/iu ->
        {name, sale}

      (sale =~ @seasoning or title =~ @seasoning) and length(herbs) >= 2 and
          title <> " " <> sale =~ ~r/\b(?:carn[ei]|pesce)\b/iu ->
        flavour =
          if panel =~ ~r/\bscorza di (?:arancia|limone)\b/iu,
            do: "alle erbe e agrumi",
            else: "alle erbe"

        {seasoning_title(title, flavour), seasoning_title(sale, flavour)}

      title =~ ~r/\bcurry\b/iu and "curcuma" in herbs and "coriandolo" in herbs ->
        {title, sale}

      length(herbs) == 1 and hd(herbs) in spice_names(title) ->
        {title, sale}

      true ->
        {name, sale}
    end
  end

  defp spice_names(title) do
    text = String.replace(String.downcase(title), "noci moscate", "noce moscata")
    Regex.scan(@spice, text) |> List.flatten()
  end

  defp seasoning_title(text, flavour) do
    text
    |> String.replace(
      ~r/\b(?:insaporitore|insapore) (?:per )?(?:carne e pesce|carni bianche pesce|carne|pesce)\b/iu,
      "Insaporitore " <> flavour
    )
    |> String.replace(~r/\bcarne insaporitore\b/iu, "Insaporitore " <> flavour)
    |> String.replace(~r/\bcarni in genere\b/iu, flavour)
    |> String.replace(~r/\bpesce(?= \d+ g$)/iu, flavour)
  end
end
