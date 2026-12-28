defmodule Dispensa.Discovery.RetailStaples do
  @moduledoc """
  Match an already admitted retailer item to a generic edible-food estimate.
  A match is neither evidence of vegan status nor a pack weight or yield.
  """
  alias Dispensa.Discovery.{ArchiveRecovery, RetailReference, Screen}
  alias Dispensa.GenericNutrition

  @nutrients ~w(kcal protein carbs fat fiber sugars saturated salt)
  @fresh ~w(mela banana lamponi carote patate pomodorini insalata)

  # Require a complete name, not just the presence of a food somewhere in it.
  # When present, the sales description and ingredient panel must also agree.
  @apple ~r/^(?:melannurca(?: campana)?|mel[ae](?: melinda)?(?: samboa| kissabel| pink lady| ambrosia| kanzi| opal| golden(?: delicious)?| granny smith| gala| fuji| cripps pink| scilate envy| cosmic crisp| shinano gold| red delicious| renett[ae]| stark(?: delicious)?)?(?: val di non| alto adige)?)$/u
  @banana ~r/^banan[ae](?: chiquita| extra premium)?$/u
  @raspberry ~r/^lampon[ie](?: fresch[io])?$/u
  @carrot ~r/^(?:baby )?carot[ae](?: baby| mini| viola| del fucino| julienne)?(?: prodotto lavato e pronto al consumo)?$/u
  @potato ~r/^patat[ae](?: gialle| rosse| novelle| fresche| per frittura| di bologna| (?:a )?pasta gialla(?: dell insubria)?)?$/u
  @tomato ~r/^(?:pomodor[oi] (?:oblung[oi]|(?:a )?grappolo|insalatar[oi](?: tond[oi])?|camone)|pomodorin[oi](?: colorati| grappolo(?: siciliano)?)?|(?:datterin[oi]|ciliegin[oi])|(?:pomodor[oi](?: di)? (?:pachino |signor |a grappolo )?|pomodorin[oi] )(?:datterin[oi]|cilie?gin[oi]|piccadilly|cherry)(?: giall[oi]| ross[oi])?)$/u
  @almond ~r/^mandorle(?: sgusciate| pelate| al naturale)(?: siciliane)?(?: senza sale)?$/u
  @hazelnut ~r/^nocciole (?:tostate(?: (?:e )?sgusciate)?|sgusciate (?:e )?tostate)$/u
  @oil ~r/^olio (?:evo|extra ?vergine (?:di|d) oliva)(?: italiano| ita| taggiasco| sardegna| ue non ue| fruttato intenso ita)?$/u
  @basmati ~r/^riso (?:lungo b )?basmati(?: secco)?$/u
  @maple ~r/^sciroppo d(?:i)? acero(?: canadese)?$/u
  @passata ~r/^(?:la )?passata (?:di )?(?:pomodor[oi](?: rustica| marzanino| datterin[oi])?|datterini)$/u
  @tomato_panel ~r/^(?:passata di )?(?:pomodor[oi](?: marzanino| datterin[oi])?(?: siciliano)? ?)+(?:sale ?)?(?:correttore di acidit[aà] acido citrico ?)?(?:origine del pomodoro italia)?$/u

  def estimate(f, base) do
    if GenericNutrition.retail_candidate?(f) do
      f |> estimate_existing(base) |> GenericNutrition.for_retail()
    else
      f
    end
  end

  defp estimate_existing(f, base) do
    if template = template(f, base) do
      id = template["id"]

      f
      |> Map.merge(Map.take(template, ~w(kcal protein carbs fat)))
      |> Map.merge(%{
        "estimated" => true,
        "nutrition_issue" => nil,
        "nutrition_note" => estimate_note(id, f),
        "nutrition_source" => id,
        "sale_pack" => f["pack"],
        "pack" => nil,
        "weight_basis" => "edible"
      })
    else
      RetailReference.estimate(f)
    end
  end

  defp estimate_note("soffritto", %{"storage" => storage}) when storage != "frozen" do
    "Stima per 100 g di ortaggi crudi, in base al misto generico di carote, sedano e cipolle surgelati. Proporzioni variabili."
  end

  defp estimate_note(_, _) do
    "Stima generica Dispensa per 100 g di parte edibile. Tabella del prodotto assente."
  end

  def template(%{"nutrition_issue" => "missing_table", "unit" => "g"} = row, base) do
    with true <- Enum.all?(@nutrients, &is_nil(row[&1])),
         id when is_binary(id) <- identify(row),
         %{"id" => ^id, "unit" => "g", "brand" => "Generico", "estimated" => true} = food <-
           base[id],
         true <- Screen.valid_macros?(food) do
      food
    else
      _ -> nil
    end
  end

  def template(_, _), do: nil

  @doc "Identify only the culinary form. Does not require a missing table or grant vegan clearance."
  def identify(%{"name" => name, "unit" => "g"} = row) when is_binary(name) do
    with true <- row["weight_basis"] in [nil, "edible", "net"],
         false <- row["sales_name_conflict"] == true,
         id when is_binary(id) <- match_food(row),
         true <- compatible_form?(id, row) do
      id
    else
      _ -> nil
    end
  end

  def identify(_), do: nil

  defp match_food(row) do
    title = title(row)
    sale = clean(row["sales_name"])

    panel =
      (row["ingredients"] || "")
      |> ArchiveRecovery.without_traces()
      |> String.replace(~r/^\s*ingredienti\s*[:;]\s*/iu, "")
      |> clean()

    details = Enum.reject([sale, panel], &(&1 == ""))

    cond do
      title =~ @apple and Enum.all?(details, &(&1 =~ @apple)) ->
        "mela"

      title =~ @banana and Enum.all?(details, &(&1 =~ @banana)) ->
        "banana"

      title =~ @raspberry and Enum.all?(details, &(&1 =~ @raspberry)) ->
        "lamponi"

      title =~ @carrot and Enum.all?(details, &(&1 =~ @carrot)) ->
        "carote"

      title =~ @potato and Enum.all?(details, &(&1 =~ @potato)) ->
        "patate"

      (title =~ @tomato or
         (title == "pomodoro di pachino" and Enum.any?(details, &(&1 =~ @tomato)))) and
          Enum.all?(details, &(&1 =~ @tomato or &1 in ["pomodoro", "pomodori"])) ->
        "pomodorini"

      title in [
        "insalata iceberg",
        "fili di iceberg",
        "insalatina tagliata e lavata",
        "insalata mista",
        "misticanza"
      ] and
        (sale == "" or sale == title) and salad?(panel, title, row) ->
        "insalata"

      title =~ @almond and Enum.all?(details, &(&1 =~ @almond or &1 == "mandorle")) ->
        "mandorle"

      title =~ @hazelnut and Enum.all?(details, &(&1 =~ @hazelnut or &1 == "nocciole")) ->
        "nocciole"

      title =~ @basmati and Enum.all?(details, &(&1 =~ @basmati)) ->
        "riso"

      title =~ @maple and Enum.all?(details, &(&1 =~ @maple)) ->
        "sciroppo"

      title =~ @oil and Enum.all?(details, &pure_oil?/1) ->
        "olio"

      title =~ @passata and (sale == "" or sale =~ @passata) and
          (panel == "" or panel =~ @tomato_panel) ->
        "passata"

      title =~ ~r/^(?:misto per )?soffritto (?:tagliato e lavato|fresco|tritato)$/u and
        sale =~ ~r/^(?:soffritto(?: t v)?(?: gr \d+)?)?$/u and
        category(row) =~ ~r/\bverdura fresca\b/u and
        row["storage"] in [nil, "fridge", "unknown"] and soffritto?(panel) ->
        "soffritto"

      title in ["misto per soffritto", "soffritto", "soffritto surgelato"] and
        sale in ["", "vegetali misti surgelati", "soffritto surgelato"] and
        row["storage"] == "frozen" and soffritto?(panel) ->
        "soffritto"

      true ->
        nil
    end
  end

  defp category(row) do
    case row["category"] do
      value when is_binary(value) and value != "" -> String.downcase(value)
      _ -> String.downcase(row["retail_category"] || "")
    end
  end

  # Only plain washed leaves. A head of lettuce or a prepared meal does not
  # have the same edible form as the bagged salad used by Dispensa.
  defp salad?(panel, title, row) do
    bagged = category(row) =~ ~r/in busta/u or title == "insalatina tagliata e lavata"

    leaves =
      ~r/\b(?:lattuga iceberg|lattughin[io] (?:verdi|rossi|biondo)|indivia (?:riccia|scarola)|radicchio rosso tondo|cicoria pan di zucchero|rucola)\b/u

    bagged and panel =~ leaves and
      panel
      |> String.replace(~r/\b(?:ortaggi in proporzion[ei] variabil[ei]|ingredienti)\b/u, "")
      |> String.replace(leaves, "")
      |> String.trim() == ""
  end

  defp compatible_form?(id, row) when id in @fresh do
    category = category(row)

    row["storage"] not in ["frozen", "pantry"] and
      (category == "" or
         (category =~ ~r/\b(?:frutta|verdura|ortofrutta|ortaggi)\b/u and
            not (category =~
                   ~r/secc|disidrat|conserv|surgel|sciropp|cott|succo|succhi|purea|sottoli|pront|barattol|gelat/u)))
  end

  defp compatible_form?("soffritto", _), do: true

  defp compatible_form?(_, row) do
    row["storage"] != "frozen" and
      not (category(row) =~
             ~r/gelat|piatti pronti|precott|gastronomia|surgel|dolciumi|pasticceria|bevande|snack/u)
  end

  defp pure_oil?(detail) do
    detail =~ @oil or
      detail =~
        ~r/^olio d(?:i)? oliva(?: di categoria superiore ottenuto direttamente dalle olive e unicamente mediante procedimenti meccanici)?$/u
  end

  defp soffritto?(panel) do
    panel
    |> String.replace(~r/\b(?:vegetali|ortaggi|in proporzion[ei] variabil[ei]|e)\b/u, " ")
    |> String.replace(~r/\bcipolle\b/u, "cipolla")
    |> String.split()
    |> Enum.sort()
    |> Kernel.==(~w(carote cipolla sedano))
  end

  defp title(row) do
    name = clean(row["name"])
    brand = clean(row["brand"])

    if brand != "" and String.starts_with?(name, brand <> " ") do
      String.replace_prefix(name, brand <> " ", "")
    else
      name
    end
  end

  defp clean(text) do
    (text || "")
    |> String.downcase()
    |> String.replace(~r/\bf\.lli\b/u, "fratelli")
    |> String.replace(~r/\b(?:confezione da )?\d+(?:[.,]\d+)?\s*(?:kg|gr?)\b|\b100\s*%/u, " ")
    |> String.replace(~r/\b\d{2,3}\s*[-\/]\s*\d{2,3}\b/u, " ")
    |> String.replace(~r/[^\p{L}\d]+/u, " ")
    |> String.trim()
    |> String.replace(
      ~r/^(?:consumo immediato |esselunga |naturama |altromercato |smart |chiquita )+/u,
      ""
    )
    |> String.replace(
      ~r/\b(?:da agricoltura biologica|bio|biologic[oa]|biologiche|biologici|igp|dop|confezionat[aeio]|vassoio|cat i{1,2}|naturama)\b/u,
      " "
    )
    |> String.replace(
      ~r/^(?:calibro|categoria|provenienza)(?: (?:\d+|cm|categoria|calibro|provenienza|i{1,2}|italia|campania|varietà|golden|delicious))*$/u,
      ""
    )
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
  end
end
