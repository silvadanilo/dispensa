defmodule Dispensa.Barcode do
  @moduledoc """
  Manual import preview from Open Food Facts (ODbL). No catalog writes.
  Always compare the label and confirm the draft before using it. The
  ingredient heuristic is neither a vegan certification nor an allergy check.
  """
  alias Dispensa.Discovery.Client
  @unavailable "Open Food Facts non raggiungibile. Riprova o compila a mano."
  @missing "Prodotto assente su Open Food Facts. Puoi inserirlo a mano."
  @invalid "Dati Open Food Facts non validi. Controlla il codice e l’etichetta."

  @spec lookup(term()) :: {:ok, map()} | {:error, String.t()}
  def lookup(code) do
    case normalize(code) do
      nil -> {:error, "Controlla il codice a barre, incluse le cifre iniziali e finali."}
      digits -> fetch(digits)
    end
  end

  def normalize(s) when is_binary(s) and byte_size(s) <= 64 do
    code = String.replace(s, ~r/[ -]/, "")

    if byte_size(code) in [8, 12, 13, 14] and Regex.match?(~r/\A[0-9]+\z/, code) do
      check =
        code
        |> String.to_charlist()
        |> Enum.reverse()
        |> Enum.with_index()
        |> Enum.reduce(0, fn {d, i}, n -> n + (d - ?0) * (1 + rem(i, 2) * 2) end)

      if check > 0 and rem(check, 10) == 0, do: code
    end
  end

  def normalize(_), do: nil

  defp fetch(code) do
    case Client.get(Client.product_url(code)) do
      {:ok, body} ->
        preview(body, code)

      {:error, :missing} ->
        {:error, @missing}

      {:error, :rate_limit} ->
        {:error, "Troppe richieste a Open Food Facts. Riprova tra un minuto."}

      _ ->
        {:error, @unavailable}
    end
  end

  @doc false
  def preview(body, code) do
    case Jason.decode(body) do
      {:ok, %{"status" => 1, "product" => %{"code" => ^code} = p}} ->
        {:ok, draft(p, code)}

      {:ok, %{"status" => 0}} ->
        {:error, @missing}

      _ ->
        {:error, @invalid}
    end
  end

  defp stored(draft, nil), do: draft
  defp stored(draft, value), do: Map.put(draft, "storage", value)

  @doc false
  def draft(p, code) do
    ingredients =
      local(p, "ingredients_text")
      |> String.replace("&quot;", "\"")
      |> String.replace("&amp;", "&")

    tags = List.wrap(p["ingredients_analysis_tags"])
    allergens = List.wrap(p["allergens_tags"])

    {verdict, reason} =
      case classify(ingredients) do
        {"blocked", _} = block ->
          block

        result ->
          cond do
            "en:non-vegan" in tags ->
              {"blocked", "Open Food Facts segnala ingredienti di origine animale."}

            "en:maybe-vegan" in tags or "en:vegan-status-unknown" in tags ->
              {"review", "Origine incerta secondo Open Food Facts. Verifica gli ingredienti."}

            Enum.any?(allergens, &(&1 in ~w(en:milk en:eggs en:fish en:crustaceans en:molluscs))) ->
              {"review",
               "Open Food Facts segnala un allergene di origine animale. Verifica l’etichetta."}

            true ->
              result
          end
      end

    nutrition = if is_map(p["nutriments"]), do: p["nutriments"], else: %{}
    {unit, pack} = package(p)

    gluten =
      cond do
        "en:gluten" in allergens ->
          true

        ingredients == "" ->
          nil

        true ->
          Regex.match?(
            ~r/\b(?:seitan|frumento|grano(?! saraceno)|farro|orzo|segale|kamut|wheat|rye|barley|glutine di)\b/u,
            clean(ingredients)
          )
      end

    %{
      "barcode" => code,
      "source" => "https://it.openfoodfacts.org/product/#{code}",
      "name" => local(p, "product_name"),
      "brand" => text(p["brands"]),
      "ingredients" => ingredients,
      "verdict" => verdict,
      "reason" => reason,
      "unit" => unit,
      "pack" => pack,
      "gluten" => gluten,
      "kcal" => number(nutrition["energy-kcal_100g"], 1000),
      "protein" => number(nutrition["proteins_100g"]),
      "fat" => number(nutrition["fat_100g"]),
      "carbs" => number(nutrition["carbohydrates_100g"])
    }
    |> Dispensa.Culinary.Label.from_off(p)
    |> Map.merge(Dispensa.Nutrients.from_off(p))
    |> stored(Dispensa.Storage.from_off(p))
  end

  defp local(p, key) do
    case text(p[key <> "_it"]) do
      "" -> text(p[key])
      it -> it
    end
  end

  defp text(v) when is_binary(v), do: String.trim(v)
  defp text(_), do: ""

  defp number(n, max \\ 100)
  defp number(n, max) when is_number(n) and n >= 0 and n <= max, do: n

  defp number(v, max) when is_binary(v) do
    case Float.parse(String.replace(v, ",", ".")) do
      {n, ""} -> number(n, max)
      _ -> nil
    end
  end

  defp number(_, _), do: nil

  # OFF uses *_100g keys even for liquids. Use the serving unit only
  # when pack dimensions are missing, never the portion as the pack size.
  def unit(p) do
    case dimensions(p["quantity"], p["product_quantity_unit"]) do
      [] -> single_unit(dimensions(p["serving_size"], p["serving_quantity_unit"]))
      units -> single_unit(units)
    end
  end

  def missing_unit?(p) do
    dimensions(p["quantity"], p["product_quantity_unit"]) == [] and
      dimensions(p["serving_size"], p["serving_quantity_unit"]) == [] and
      not Regex.match?(
        ~r/\d\s*(?:oz|lb|fl|dl)\b/iu,
        text(p["quantity"]) <> " " <> text(p["serving_size"])
      )
  end

  @doc "An absent serving unit is fine; conflicting serving dimensions are not."
  def serving_matches?(p, unit) do
    dimensions(p["serving_size"], p["serving_quantity_unit"]) in [[], [unit]]
  end

  defp single_unit([unit]) when unit in ["g", "ml"], do: unit
  defp single_unit(_), do: nil

  defp dimensions(quantity, reported) do
    matches =
      Regex.scan(
        ~r/\d\s*(kg|gr|g|gramm[oi]|grammi|grams?|ml|cl|l|litri|litro)\b/iu,
        text(quantity),
        capture: :all_but_first
      )
      |> List.flatten()

    for u <- [text(reported) | matches], u != "", uniq: true do
      case String.downcase(u) do
        mass when mass in ~w(g kg gr gram grams grammi grammo) -> "g"
        volume when volume in ~w(ml cl l litri litro) -> "ml"
        _ -> :unknown
      end
    end
  end

  # A multipack may report just one piece in product_quantity. A drained
  # quantity may be smaller than the net weight. Leave uncertain sizes blank.
  defp package(p) do
    q = text(p["quantity"]) |> String.downcase()
    reported_unit = String.downcase(text(p["product_quantity_unit"]))

    unit = unit(p)

    pack =
      case Regex.run(~r/\A(\d+(?:[.,]\d+)?)\s*(kg|gr|g|ml|cl|l)(?:\s*[e℮])?\z/u, q) do
        [_, size, u] ->
          factor = %{"g" => 1, "gr" => 1, "kg" => 1000, "l" => 1000, "cl" => 10, "ml" => 1}[u]
          Float.round((number(size, 100_000) || 0) * factor * 1.0, 2)

        _ ->
          if q == "" and reported_unit in ["g", "ml"], do: number(p["product_quantity"], 100_000)
      end

    {unit, if(unit != nil and is_number(pack) and pack > 0 and pack <= 100_000, do: pack)}
  end

  @animal ~r/\b(?:
    (?:non|not)[\s-]*(?:vegan\w*|vegetarian\w*)|origine\s+animale|grass[oi]\s+animal[ei]|
    latte|latticini|lattosio|latticello|siero|panna|burro|casein\w*|formaggi[oi]|parmigian\w*|grana\s+(?:padano|d\.?\s*o\.?\s*p)|
    pecorino|ricotta|mozzarella|mascarpone|burrata|gorgonzola|feta|bufala|scamorza|provolone|stracchino|
    emmental|cheddar|yogh?urt|caglio|uov[ao]|tuorl[oi]|album[ie]|ovoprodotti|miele|cera\sd['’]api|pappa\sreale|
    strutto|nervett[oi]|lardo|pancetta|carn[ei]|manzo|vitell[oa]|suin[ao]|maiale|bovin[ao]|pollo|tacchino|anatra|agnello|coniglio|
    prosciutto|salsicc(?:ia|e)|salam[ie]|salumi|bacon|chorizo|speck\w*|bresaola|w[üu]rstel|mortadella|
    tonn[io]|salmone|pesc[ei]|acciugh[ae]|alici|gamber\w+|mollusch[io]|crostace[io]|sardin[ae]|sgombro|trota|seppi[ae]|
    caviale|calamar[io]|granchio|sogliola|polpo|cozze|vongole|merluzzo|
    mazzancoll[ae]|totan[oi]|branzin[oi]|orat[ae]|spigol[ae]|tripp[ae]|scamp[io]|astic[ei]|
    nasell[oi]|dentice|bottarga|surimi|ricciol[ae]|moscardin[oi]|capesant[ae]|anguill[ae]|
    platess[ae]|halibut|pangasio|cerni[ae]|aragost[ae]|baccal[àa]|stoccafisso|
    squid|octopus|prawns?|lobsters?|mussels?|oysters?|crabs?|crevettes?|moules?|coquilles\s+saint.jacques|
    gelatina(?!\s+vegetale)|collagene|cocciniglia|acido\s+carminico|carminio|carmine|gommalacca|shellac|beeswax|lisozima|
    e[\s-]?(?:120|441|542|901|904|913|966|1105)|
    milk|butter|eggs?|cheese|whey|honey|lard|pork|beef|fish|tuna|shrimp|salmon|ham|gelatin[e]?|
    chicken|sausage|lamb|dairy(?![-\s]free)|lait|œufs?|beurre|miel|saumon|fromage|viande|
    milch|eier|k[äa]se|honig|fleisch|leche|huevos?|pescado
  )\b/ux

  # Used for additional names/ingredients that must not contradict a positive
  # vegan claim. No match alone is insufficient to admit a new product.
  # Positive evidence can qualify a sales name. It never sanitises an
  # ingredient panel, a negative claim or an unresolved vegan verdict.
  # "Per latte" is an instruction for pure soluble coffee, not a component
  # of the powder. The ingredient panel must identify coffee alone.
  def blocked_name?(%{"archive" => true, "name" => name, "ingredients" => panel} = f)
      when is_binary(name) and is_binary(panel) do
    # Only strip the exact declared brand from a title. Neither a second
    # occurrence of "lamb" nor an ingredient can be hidden by this rule.
    f =
      if is_binary(f["brand"]) and f["brand"] =~ ~r/^Lamb Weston$/iu and
           panel =~ ~r/^patate\b/iu do
        Map.put(f, "name", String.replace(name, ~r/^Lamb Weston\s+/iu, ""))
      else
        f
      end

    if name =~ ~r/^caff[eè] solubile per latte$/iu and
         panel =~ ~r/^(?:100\s*%\s*)?caff[eè] solubile[. ]*(?:senza glutine[. ]*)?$/iu do
      false
    else
      blocked_archive_name?(f)
    end
  end

  def blocked_name?(%{"archive" => true} = food), do: blocked_archive_name?(food)
  def blocked_name?(food), do: blocked?(food["name"])

  defp blocked_archive_name?(
         %{"archive" => true, "off_vegan_tag" => true, "name" => name, "ingredients" => panel} = f
       )
       when is_binary(panel) and byte_size(panel) > 0 do
    tags = f["off_categories"] || []
    name = String.downcase(name)

    meat =
      "en:meat-alternatives" in tags or
        name =~ ~r/\b(?:vegetal[ei]|veg(?:an[oaie]?)?|plant[ -]based|chicken.free)\b/

    qualified =
      name
      |> String.replace(
        ~r/^(?:questo non è latte|bevanda avena al gusto latte|lait d.avoine)\b/u,
        ""
      )
      |> String.replace(~r/\buovo plant[ -]based\b|\balternativa all['’]albume\b/u, "")
      |> String.replace(~r/\b(?:peanut|nut|cashew|almond|hazelnut) butter\b/u, "")

    qualified =
      if meat and panel =~ ~r/soia|pisell|glutine|frumento|proteine vegetali|wheat|pea protein/iu do
        String.replace(
          qualified,
          ~r/\b(?:prosciutto(?: crudo)?|pollo|speck|salame|bresaola|salsicce?|w[üu]rstel|chicken|bacon|mortadella)\b/u,
          ""
        )
      else
        qualified
      end

    blocked?(qualified)
  end

  # "Spigole" is also a bakery snack name. The exact OFF category, a
  # certified mark and a cereal-like nutrition table resolve that homonym.
  # The animal word is still screened in every actual ingredient panel.
  defp blocked_archive_name?(%{
         "archive" => true,
         "off_vegan_tag" => true,
         "vegan_mark" => mark,
         "off_categories" => tags,
         "name" => name,
         "carbs" => carbs
       })
       when mark in ["VEGANOK", "V-Label Vegan", "The Vegan Society", "ICEA Bio Vegan"] and
              is_number(carbs) and carbs >= 55 do
    if "en:salty-snacks" in tags,
      do: blocked?(String.replace(name, ~r/^spigole\b/iu, "")),
      else: blocked?(name)
  end

  defp blocked_archive_name?(%{"archive" => true, "name" => name} = food) do
    panel = food["ingredients"] || ""
    safe_panel = panel != "" and not Dispensa.Discovery.ArchiveRecovery.animal?(panel)
    labelled = Dispensa.MenuForms.confirmed?(food) or Dispensa.Discovery.Screen.unlisted?(food)

    alternative =
      name =~ ~r/\b(?:vegan\w*|vegetal\w*|plant[ -]based|chicken[ -]free|di tofu|di seitan)\b/iu

    plant_protein =
      panel =~ ~r/soia|pisell|glutine|frumento|proteine vegetali|wheat|pea protein|tofu|seitan/iu

    cond do
      food["public_label"] == true and safe_panel and
          Dispensa.Discovery.ArchiveRecovery.qualified_flavour?(name, panel) ->
        blocked?(String.replace(name, ~r/\bgusto (?:di )?(?:bacon|pollo|prosciutto)$/iu, ""))

      labelled and name =~ ~r/\blatte senza latte\b/iu ->
        blocked?(String.replace(name, ~r/\blatte senza latte\b/iu, ""))

      alternative and ((safe_panel and plant_protein) or (panel == "" and labelled)) ->
        name
        |> String.replace(
          ~r/\b(?:salsicc(?:ia|e)|w[üu]rstel|pollo|tacchino|salame|bresaola|prosciutto|speck|mortadella|chicken|sausage|ham|bacon|tonno|salmone|pesce|fish|salmon|pancetta)\b/iu,
          ""
        )
        |> String.replace(~r/\bcheese style\b/iu, "")
        |> blocked?()

      true ->
        blocked?(name)
    end
  end

  defp blocked_archive_name?(food), do: blocked?(food["name"])

  def blocked?(value) when value in [nil, ""], do: false

  def blocked?(value) do
    Regex.match?(@animal, clean(value)) and
      Regex.match?(@animal, clean(Dispensa.Discovery.ArchiveRecovery.core(value)))
  end

  # Only simple, recognised ingredient lists get the positive hint. A single
  # plant token in a recipe cannot vouch for the other ingredients.
  @plants ~w(
    ceci cece soia riso lenticchie lenticchia fagioli fagiolo fagiolini piselli pisello borlotti fave fava legumi lupini edamame tofu seitan tempeh
    grano frumento avena mais orzo farro quinoa basmati semola saraceno segale miglio amaranto kamut sorgo tapioca patate patata
    mela mele pera pere banana banane arance arancia limone limoni pompelmo lime cedro pesca pesche albicocca albicocche
    ciliegia ciliegie prugna prugne fragola fragole lamponi lampone mirtilli mirtillo ribes mora more fichi fico datteri dattero
    kiwi mango ananas cocco uvetta uva melograno papaya
    pomodoro pomodori pomodorini verdure ortaggi carote carota sedano aglio cipolla cipolle scalogno porro porri melanzane melanzana
    cavolo cavoli cavolfiore verza zucchine zucchina carciofi carciofo spinaci spinacio broccoli broccolo zucca asparagi
    bietole cicoria radicchio rucola lattuga valeriana indivia finocchio finocchi rape rapa barbabietola cetriolo cetrioli
    funghi porcini insalata olive oliva peperone peperoni peperoncino zenzero capperi
    chia sesamo lino canapa papavero mandorle mandorla nocciole nocciola noci noce anacardi anacardio arachidi arachide
    pistacchi pistacchio castagne castagna pinoli semi colza cacao caffè zucchero olio oli
    farina fecola lievito sale acqua spezie erbe origano pepe salvia cannella curcuma vaniglia
    basilico rosmarino prezzemolo timo alloro menta maggiorana coriandolo cumino paprika zafferano
  )
  @known MapSet.new(@plants ++ ~w(
    ingredienti a al alla alle ai con da dal dalla di d e ed in l la le il lo i gli dei degli delle del dello senza
    bio biologico biologica biologici biologiche agricoltura sostenibile sostenibili naturale naturali
    vegetale vegetali integrale integrali extra vergine extravergine duro dura tenero tenera tipo
    malto maltato maltata alto oleico variabile proporzione
    rosso rossa rossi rosse nero nera neri nere verde verdi bianco bianca bianchi bianche giallo gialla gialli gialle
    cotto cotta cotti cotte precotto precotta precotti cottura vapore
    essiccato essiccata essiccati essiccate secco secca secchi secche
    disidratato disidratata disidratati disidratate
    tostato tostata tostate tostati affumicato affumicata
    sgusciato sgusciata sgusciati sgusciate decorticato decorticata decorticati decorticate
    pelato pelata pelati pelate tritato tritata tritati tritate tagliato tagliata tagliati tagliate
    surgelato surgelata surgelati surgelate fresco fresca freschi fresche
    candito candita canditi salato salata salati dolce dolci
    marino iodato fermentato fermentata inattivo amaro amara polvere
    canna crusca germe macinato macinata macinati macinate fibra fibre psillio
    biondo bionda puro pura puri pure grezzo grezza grezzi grezze fino fina fini
    misto mista misti miste italiano italiana italiani italiane ue
    concentrato concentrati concentrata passata polpa purea fiocchi soffiato soffiata granella
    proteine amido amidi salsa succo aceto balsamico
    cloruro magnesio calcio carbonato bicarbonato sodio potassio
    madre pasta acido citrico ascorbico malico tartarico
    correttore correttori acidità antiossidante antiossidanti
    gelificante pectina agar gellano xantano guar carrube
    glutine venere palma girasole mais
    coadiuvante tecnologico
  ))

  defp clean(ingredients) do
    ingredients
    |> text()
    |> String.downcase()
    |> Dispensa.Discovery.ArchiveRecovery.without_footnotes()
    |> String.replace(~r/[_*]+/, " ")
    |> String.replace(~r/[^\S\n]+/u, " ")
    |> String.replace(
      ~r/\b(?:pu[oò] contenere|potrebbe contenere|tracce di|may contain|peut contenir des traces)\b(?:[^.;\n()]|\([^.;\n()]*\))*/u,
      ""
    )
    |> String.replace(
      ~r/\b(?:senza|privo di) (?:latte|uova|lattosio|burro)(?: (?:e|o) (?:latte|uova|lattosio|burro))*\b/u,
      ""
    )
    |> String.replace(
      ~r/\b(?:senza|privo di) (?:ingredienti|derivati|prodotti) di origine animale\b/u,
      ""
    )
    |> String.replace(~r/\bkann spuren von\b[^.;\n)]*?\benthalten\b/u, "")
    |> String.replace(
      ~r/\balternativa (?:vegetale )?(?:al|allo|alla) (?:yogh?urt|latte|panna|burro|formaggio)\b/u,
      ""
    )
    |> String.replace(~r/\bburro di cacao\b/u, "cacao")
    |> String.replace(
      ~r/\b(?:latte|burro|panna|yogh?urt|formaggio|carne) (?:vegetale|vegan[ao]?|(?:di |d['’])(cocco|arachidi|soia|riso|avena|mandorl[ae]|anacard[io]|karit[eé]|nocciol[ae]|pisell[io]))\b/u,
      " \\1 "
    )
    |> String.replace(
      ~r/\b(?:(?:peanut|cocoa|almond|cashew|shea) butter|(?:coconut|oat|soya?|almond|rice) milk)\b/u,
      ""
    )
  end

  @spec classify(term()) :: {String.t(), String.t()}
  def classify(ingredients), do: classify(ingredients, [], MapSet.new())

  @panel_plants ~w(tè ibisco camomilla bergamotto senape lattughino cannellini cereali agrumi luppolo
    lupino finocchietto peperoncini cappuccio ravanelli carciofini limetta tarassaco melissa carvi crescione radicchi)
  @panel_words MapSet.new(@panel_plants ++ ~w(
    altoleico perlato perlata rimacinate rimacinati reidratate reidratati scorze scorza foglie foglia
    aromatiche semolato arabica decaffeinato magro solubile minimo min sansa modificato vanillina
    solfiti metabisolfito sorbato citrato pectine addensante addensanti acidificanti maltitolo
    sciroppo glucosio fruttosio destrosio maltodestrine maltodestrina carbonati ammonio difosfati
    denocciolata denocciolate taggiasca taggiasche raffinato piante seme maltati maltate
    affumicate grani tostatura miscela per moka robusta
  ))

  def classify_panel(text), do: classify(text, @panel_plants, @panel_words)

  defp classify(ingredients, plants, vocabulary) do
    clean = clean(ingredients)
    animal = if blocked?(ingredients), do: Regex.run(@animal, clean)
    words = String.split(clean, ~r/[^\p{L}]+/u, trim: true)

    cond do
      words == [] ->
        {"review", "Controlla la lista degli ingredienti sulla confezione."}

      animal ->
        {"blocked",
         "«#{hd(animal)}» indica una possibile origine animale. Controlla l’etichetta."}

      Regex.match?(~r/\be[\s-]?\d{3,4}/u, clean) or
        not Enum.any?(words, &(&1 in @plants or &1 in plants)) or
          not Enum.all?(words, &(MapSet.member?(@known, &1) or MapSet.member?(vocabulary, &1))) ->
        {"review", "Origine di alcuni ingredienti da verificare sulla confezione."}

      true ->
        {"compatible",
         "Nessun ingrediente animale riconosciuto. Conferma confrontando l’etichetta."}
    end
  end
end
