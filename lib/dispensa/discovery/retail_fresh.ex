defmodule Dispensa.Discovery.RetailFresh do
  @moduledoc """
  Recognise single fresh produce against the raw edible portions in fresco.json.
  This is a match of culinary form, never a claim about the pack yield, vegan
  clearance, or the presence of a nutrition label.
  """
  alias Dispensa.Discovery.ArchiveRecovery

  # Whole descriptions only. Varieties and colour refer to the same raw food.
  # The generic references do not cover every fruit, citrus or cabbage.
  @fruit [
    {"fr-arance",
     ~r/^aranc(?:ia|e)(?: bionde| rosse(?: di sicilia)?| siciliane| tarocco| navelina| newhall|(?: washington)? navel| vaniglia)?$/u},
    {"fr-mandarini", ~r/^mandarin[oi]$/u},
    {"fr-pere", ~r/^per[ae](?: abate| decana| william(?: ?s)?(?: verd[ei]| ross[ae])?)?$/u},
    {"fr-kiwi",
     ~r/^kiwi(?: verd[ei](?: dulcis)?| green| hayward| giall[oi]| sungold| ross[oi]| kikoka)?$/u},
    {"fr-cachi", ~r/^(?:cachi|kaki)(?: mela| rosso brillante| vaniglia)?$/u},
    {"fr-uva", ~r/^uva(?: bianca(?: vittoria)?| rossa| nera)?(?: senza semi)?$/u},
    {"fr-fragole", ~r/^fragol[ae]$/u},
    {"fr-mirtilli", ~r/^mirtill[oi](?: jumbo| neri)?$/u},
    {"fr-pesche", ~r/^pesc(?:a|he)(?: gialle| bianche| nettarine)?$/u},
    {"fr-albicocche", ~r/^albicocc(?:a|he)$/u},
    {"fr-prugne", ~r/^(?:prugne susine|(?:prugn[ae]|susin[ae])(?: nere| rosse)?)$/u},
    {"fr-ciliegie", ~r/^ciliegie$/u},
    {"fr-melone", ~r/^melon[ei](?: liscio(?: dino)?| giallo| gialletto| retato)?$/u},
    {"fr-avocado", ~r/^avocado(?: hass| verde| maturo)?$/u},
    {"fr-ananas", ~r/^ananas(?: gold(?: selection)?| extra premium)?$/u},
    {"fr-mango", ~r/^mango(?: via aerea| maturo| kent)?$/u},
    {"fr-melagrana", ~r/^mel[ao]gran[aeoi]$/u},
    {"fr-anguria", ~r/^(?:anguri[ae]|cocomer[oi])$/u},
    {"fr-fichi", ~r/^fichi$/u},
    {"fr-pompelmo", ~r/^pompelm[oi](?: ross[oi]| rosa)?$/u},
    {"fr-castagne", ~r/^castagne(?: crude)?$/u},
    {"fr-limoni", ~r/^limon[ei](?: primofiore| di siracusa| naturali foglia)?$/u},
    {"fr-lime", ~r/^lime(?: non trattato)?(?: senza semi)?(?: (?:a )?buccia edibile)?$/u}
  ]

  @vegetables [
    {"fr-zucchine", ~r/^zucchin[aeio](?: verdi| bianche| scure(?: extra)?| a fette)?$/u},
    {"fr-peperoni", ~r/^peperon[ei](?: gialli| rossi| verdi| corno| a fette)?$/u},
    {"fr-melanzane", ~r/^melanzan[ae](?: lunghe| tonde| tonde viola| viola)?$/u},
    {"fr-broccoli", ~r/^(?:rosette di )?broccol(?:[oi]|etti)$/u},
    {"fr-cavolfiore", ~r/^(?:rosette di )?cavolfior[ei](?: bianc(?:o|hi)| verde| romanesco)?$/u},
    {"fr-verza", ~r/^(?:cavolo )?verz[ae](?: tagliata)?$/u},
    {"fr-cavolo-nero", ~r/^cavolo nero$/u},
    {"fr-cime-di-rapa", ~r/^(?:cuore di )?cim[ae] (?:di )?rapa$/u},
    {"fr-spinaci", ~r/^spinac(?:io|i|ino)(?: baby| novelli)?(?: tagliato e lavato)?$/u},
    {"fr-bietole", ~r/^(?:bietol[ae]|biete|coste|erbette(?: da cuocere)?)$/u},
    {"fr-zucca",
     ~r/^zucc(?:a|he)(?: (?:tonda )?delica| moscata di provenza| violina| butternut| tipo napoletana| tagliata| a cubetti)?$/u},
    {"fr-funghi", ~r/^(?:funghi )?champignon(?: affettati| a fette| agaricus bisporus)?$/u},
    {"fr-fagiolini", ~r/^fagiolini(?: verdi)?(?: spuntati)?$/u},
    {"fr-asparagi", ~r/^asparagi(?: verdi| bianchi)?$/u},
    {"fr-porri", ~r/^(?:cuor[ei] di )?porr[oi]$/u},
    {"fr-finocchi", ~r/^finocchi(?:o)?(?: puliti| tagliati)?$/u},
    {"fr-cetrioli", ~r/^cetriol[io](?: lunghi| lungo| olandesi)?$/u},
    {"fr-cavolo-cappuccio", ~r/^cavolo cappuccio(?: bianco)?$/u},
    {"fr-cavolo-rosso", ~r/^cavolo cappuccio rosso$/u},
    {"fr-radicchio",
     ~r/^radicchio (?:rosso(?: (?:tondo|lungo))?(?: tardivo)?|(?:tondo|lungo) rosso)$/u},
    {"fr-lattuga",
     ~r/^(?:(?:insalata )?lattuga(?: gentile| iceberg| trocadero| romana| cappuccio verde)?|lattughino|lactuca sativa l)$/u},
    {"fr-patate-dolci", ~r/^patat[ae](?: americane)? dolc[ei]$/u},
    {"fr-sedano", ~r/^(?:cuore di )?sedano(?: verde| bianco)?$/u},
    {"fr-ravanelli", ~r/^ravanelli(?: con foglia)?$/u},
    {"fr-sedano-rapa", ~r/^sedano rapa$/u},
    {"fr-barbabietole", ~r/^barbabietol[ae](?: ross[ae])?(?: crud[ae])?$/u},
    {"fr-cavolini", ~r/^cavol(?:ini|etti) (?:di )?bruxelles$/u},
    {"fr-carciofi", ~r/^carciof[io](?: con gambo| tagliati)?$/u},
    {"fr-rape", ~r/^rape$/u},
    {"fr-rucola", ~r/^rucola$/u},
    {"fr-cipolle",
     ~r/^cipoll[ae](?: bianch(?:e|a)| ross[ae](?: di tropea(?: calabria)?)?| dorat[ae](?: piacentina)?| ramata(?: di montoro| di milano)?)(?: treccia)?$|^cipoll[ae]$/u}
  ]

  @families @fruit ++ @vegetables
  @fruit_ids Enum.map(@fruit, &elem(&1, 0))
  @not_raw ~r/\b(?:gelat\w*|surgel\w*|congel\w*|decongel\w*|essiccat\w*|disidrat\w*|sciropp\w*|precott\w*|cott[aeio]|conserv[ae]|sottoli\w*|sottacet\w*|olio|aceto|succo|succhi|spremut\w*|preparat\w*|gastronomia|dolciumi|salse|frullat\w*|ripien\w*|confettur\w*|yogurt|vapore|purea|snack|in scatola|macedoni[ae]|polpe|mix|semi di|fiori di|composta|mousse|nettare|frutta secca|frutta disidratata|confettura|macinato|sottaceto|sottolio|bevanda|pasta|marmellata|infusi|puree|gelatine|caramelle|frutta in scatola)\b/iu
  @metadata ~r/^(?:calibro|cat|categoria|origine|provenienza|varieta)(?: (?:cat|categoria|calibro|cm|gr|g|oltre|frutto corto|nc|n c|provenienza|varieta|vittoria|trocadero|dolci quadrati|marocco|peru|grecia|italia|spagna|i{1,2}|\d+))*$/u

  def identify(%{"unit" => "g", "name" => name} = row) when is_binary(name) do
    with true <-
           Enum.all?(
             ~w(category retail_category brand description),
             &(is_nil(row[&1]) or is_binary(row[&1]))
           ),
         true <- row["weight_basis"] in [nil, "edible", "net"],
         true <- row["storage"] in [nil, "", "unknown", "fridge", "pantry"],
         true <- is_nil(row["drained_g"]) and row["sales_name_conflict"] != true,
         true <- row["ingredients_n"] in [nil, 0, 1] and row["unknown_ingredients_n"] in [nil, 0],
         true <- row["personal"] != true and not match?("my-" <> _, row["id"]),
         true <- row["ingredients_checked"] != false,
         false <- (row["description"] || "") =~ @not_raw,
         false <- name =~ @not_raw,
         {id, pattern} <- family(name, row["brand"]),
         true <- compatible_category?(row, id),
         true <-
           row["storage"] != "pantry" or
             (id in ["fr-arance", "fr-limoni", "fr-cipolle"] and
                clean(row["sales_name"] || "") =~ pattern),
         true <- compatible?(row["sales_name"], id, pattern),
         true <- compatible?(panel(row["ingredients"]), id, pattern) do
      id
    else
      _ -> nil
    end
  end

  def identify(_), do: nil

  defp family(name, brand) do
    title = clean(name)
    brand = clean(brand || "")

    plain =
      if brand != "" and not (brand =~ @not_raw) and
           not Enum.any?(@families, fn {_, re} -> brand =~ re end),
         do: String.replace_prefix(title, brand <> " ", ""),
         else: title

    Enum.find(@families, fn {_, pattern} ->
      title =~ pattern or (title != plain and plain =~ pattern)
    end)
  end

  defp compatible_category?(row, id) do
    category =
      case row["category"] do
        value when is_binary(value) and value != "" -> value
        _ -> row["retail_category"] || ""
      end

    path = category |> String.downcase() |> String.split("/") |> Enum.map(&String.trim/1)
    leaf = List.last(path)
    section = Enum.at(path, 1)

    cond do
      category == "" ->
        id not in ["fr-castagne", "fr-fichi", "fr-albicocche"] or
          String.contains?(String.downcase(row["name"]), "fresch")

      leaf =~ @not_raw or
          leaf =~
            ~r/\b(?:secch[aeio]|sottaceti|cucinati|piatti pronti|lavorati|conditi|grigliati)\b/u ->
        false

      hd(path) not in [
        "frutta e verdura",
        "frutta fresca",
        "verdura fresca",
        "ortofrutta",
        "frutta",
        "verdura"
      ] ->
        false

      (section == "frutta" or hd(path) in ["frutta", "frutta fresca"]) and id not in @fruit_ids ->
        false

      (section in ["verdura", "verdura fresca"] or hd(path) in ["verdura", "verdura fresca"]) and
          id in @fruit_ids ->
        false

      Enum.any?(@families, fn {other, pattern} -> id != other and leaf =~ pattern end) ->
        false

      true ->
        not Enum.any?(path -- ["verdure cotte e pronte da cuocere"], &(&1 =~ @not_raw))
    end
  end

  defp panel(text) when is_binary(text), do: ArchiveRecovery.without_traces(text)
  defp panel(text), do: text

  defp compatible?(nil, _, _), do: true

  defp compatible?(text, id, pattern) when is_binary(text) do
    value = clean(text)
    parts = String.split(value, ~r/ (?=(?:origine|calibro|categoria|provenienza) )/u, parts: 2)

    value == "" or value =~ pattern or value =~ @metadata or
      (length(parts) == 2 and hd(parts) =~ pattern and List.last(parts) =~ @metadata) or
      (id == "fr-radicchio" and value == "radicchio") or
      (id in ["fr-cavolo-rosso", "fr-cavolo-cappuccio"] and value == "cavolo")
  end

  defp compatible?(_, _, _), do: false

  defp clean(text) do
    text
    |> String.downcase()
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{Mn}/u, "")
    |> String.replace(~r/\b(?:\d+(?:[.,]\d+)?\s*(?:kg|gr?)\b|100\s*%)/u, " ")
    |> String.replace(~r/\bf\.lli\b/u, "fratelli")
    |> String.replace(~r/[^\p{L}\d]+/u, " ")
    |> String.trim()
    |> String.replace(
      ~r/^(?:consumo immediato |esselunga |carrefour |filiera qualita |natura matura |naturama |ingredienti )+/u,
      ""
    )
    |> String.replace(
      ~r/\b(?:bio|biologic[oa]|biologic(?:he|i)|fresc(?:hi|he|o|a)|igp|dop|d o p|cat i{1,2}|confezionat[aeio]|(?:in )?cassetta|cass|cestino|sfus[aeio]|prodotto da lavare|naturama)\b/u,
      " "
    )
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
  end
end
