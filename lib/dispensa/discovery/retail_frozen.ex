defmodule Dispensa.Discovery.RetailFrozen do
  @moduledoc """
  Match a single frozen vegetable with a compatible declared nutrition panel.
  Use only recipes that cook it fully according to the package. This does not
  establish vegan eligibility or override any deliberate hold on a product.
  """
  alias Dispensa.Discovery.{ArchiveRecovery, Screen}

  @frozen ~r/\b(?:surgelat[aeio]|congelat[aeio])\b/iu
  @families [
    {"piselli", ~r/^pisell(?:i|ini)(?: fini(?:ssimi)?| primizia| primavera| novelli)*$/u},
    {"fagiolini", ~r/^fagiolini(?: verdi| fini(?:ssimi)?| novelli)*$/u},
    {"fave", ~r/^fave(?: sgusciate)?$/u},
    {"spinaci", ~r/^spinaci(?: cubello foglia piu)?$/u},
    {"cime di rapa", ~r/^cim(?:e|ette) di rapa$/u},
    {"asparagi", ~r/^(?:punte di )?asparagi(?: verdi)?$/u},
    {"cavolo nero", ~r/^cavolo nero$/u},
    {"melanzane", ~r/^melanzane(?: grigliate)?$/u},
    {"broccoli", ~r/^(?:cimette di )?broccoli$/u},
    {"cavolfiore", ~r/^cavolfior[ei](?: roman(?:i|esco))?(?: rosette)?$/u},
    {"bietole", ~r/^biet(?:ol)?[ae](?: erbette| (?:da )?costa)?$/u},
    {"zucchine", ~r/^zucchine(?: grigliate)?$/u},
    {"carciofi", ~r/^(?:cuori di )?carciof[io](?: mezzi| cuore)?$/u},
    {"carote", ~r/^carote$/u},
    {"cicoria", ~r/^cicoria$/u},
    {"zucca", ~r/^zucca$/u},
    {"friarielli", ~r/^friarielli$/u},
    {"funghi porcini", ~r/^(?:fungh?i )?porcini(?: funghi porcini)?$/u},
    {"cipolla", ~r/^cipoll[ae](?: ross[ae]| bianch[ae]| dorat[ae])?$/u},
    {"edamame", ~r/^(?:soia )?edamame(?: in baccello| sgusciati)?$/u}
  ]

  def identify(%{"unit" => "g", "name" => name} = row) when is_binary(name) do
    with true <- eligible?(row),
         true <- frozen?(row),
         title <- title(row),
         {label, pattern} <- Enum.find(@families, fn {_, re} -> title =~ re end),
         true <- compatible?(row["sales_name"] || "", pattern),
         true <- compatible?(ArchiveRecovery.without_traces(row["ingredients"] || ""), pattern),
         true <- compatible_category?(row, label),
         true <- compatible_table?(row, label) do
      form(label, row)
    else
      _ -> nil
    end
  end

  def identify(_), do: nil

  defp eligible?(row) do
    Enum.all?(~w(brand ingredients sales_name category retail_category), fn key ->
      is_nil(row[key]) or is_binary(row[key])
    end) and
      row["storage"] in [nil, "", "unknown", "frozen"] and
      row["personal"] != true and not match?("my-" <> _, row["id"]) and
      row["receipt_confirmation"] != true and is_nil(row["duplicate_of"]) and
      row["vegan"] != false and row["verdict"] not in ["blocked", "review"] and
      row["ingredients_checked"] != false and row["sales_name_conflict"] != true and
      row["ingredients_n"] in [nil, 0, 1] and row["unknown_ingredients_n"] in [nil, 0] and
      row["weight_basis"] in [nil, "as_sold", "net", "edible"] and is_nil(row["drained_g"]) and
      row["nutrition_basis"] in [nil, "100g"] and is_nil(row["nutrition_issue"]) and
      row["nutrition_checked"] != false and
      (row["estimated"] != true or row["unit_inferred"] == true or
         (row["retail_declared"] == true and row["weight_basis"] == "edible" and
            row["pack"] == nil and row["roles"] == [["cooked_edamame", "edamame"]]))
  end

  defp frozen?(row) do
    row["storage"] == "frozen" or
      Enum.any?(~w(name sales_name category retail_category), &((row[&1] || "") =~ @frozen))
  end

  defp compatible_category?(row, label) do
    Enum.all?([row["category"], row["retail_category"]], fn
      value when value in ["", nil] ->
        true

      value ->
        path = value |> String.downcase() |> String.split("/") |> Enum.map(&String.trim/1)

        hd(path) in ["surgelati e gelati", "surgelati", "verdure", "verdure surgelate"] and
          Enum.all?(tl(path), fn part ->
            part in [
              "verdure e legumi",
              "verdure",
              "verdure e contorni",
              "contorni",
              "altre verdure e legumi",
              "verdure, funghi e piselli"
            ] or
              (part == "funghi" and label == "funghi porcini") or
              (part in ["piselli e legumi", "legumi"] and label in ["fave", "piselli", "edamame"]) or
              Enum.any?(@families, fn {other, pattern} -> other == label and part =~ pattern end)
          end)
    end)
  end

  defp title(row) do
    full = normalize(row["name"])
    brand = normalize(row["brand"] || "")

    title =
      if brand != "" and not ArchiveRecovery.animal?(brand) and
           not Regex.match?(
             ~r/\b(?:con|preparat\w*|mix|crema|ripien\w*|pizza|pasta|sugo)\b/u,
             brand
           ) do
        String.replace_prefix(full, brand <> " ", "")
      else
        full
      end

    title
    |> String.replace(~r/^(?:top|le verdurissime|il benessere|tantocuore) | dolce italia$/u, "")
    |> description()
  end

  defp normalize(text) do
    text
    |> String.downcase()
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{Mn}/u, "")
    |> String.replace(~r/\s+\d+(?:[.,]\d+)?\s*(?:kg|gr?)\s*$/u, "")
    |> String.replace(~r/\b100\s*%/u, "")
    |> String.replace(~r/[^\p{L}\d]+/u, " ")
    |> String.trim()
  end

  defp description(text) do
    text
    |> String.replace(~r/\b(?:scottat[ei]|grigliate) e (?=(?:surgelat|congelat))/u, " ")
    |> String.replace(@frozen, " ")
    |> String.replace(~r/\s+\d+\s*(?:kg|gr?)\s*$/u, "")
    |> String.replace(
      ~r/\b(?:bio|biologic(?:[aoi]|he)|singolarmente|scottat[ei]|(?:gia )?tagliat[ei]|porzionat[ei]|tritat[ae]|in fogli[ae]|foglia (?:a|per) foglia|a (?:cubetti|cubi|fette|disco|rondelle|rosette|spicchi|tocchetti)|fettine)\b/u,
      " "
    )
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
    |> String.replace(~r/^(.*\bporcini) boletus edulis e (?:relativo )?gruppo$/u, "\\1")
  end

  defp compatible?(text, pattern) do
    value = normalize(text)

    text =~ ~r/^[\s.,;]*$/u or
      description(String.replace_prefix(value, "ingredienti ", "")) =~ pattern
  end

  # Check that the table is for a plain vegetable, not a fried side dish,
  # a dry pulse or the prepared serving. Never supply a missing nutrient.
  defp compatible_table?(row, label) do
    k = row["kcal"]
    p = row["protein"]
    c = row["carbs"]
    fat = row["fat"]
    salt = row["salt"]

    Screen.valid_macros?(row) and
      (is_nil(salt) or (is_number(salt) and salt >= 0 and salt <= 0.6)) and
      abs(k - (4 * p + 4 * c + 9 * fat)) <= 18 and
      case label do
        "edamame" ->
          k >= 85 and k <= 180 and p >= 8 and p <= 17 and fat >= 2 and fat <= 10

        legume when legume in ["fave", "piselli"] ->
          k >= 40 and k <= 110 and p >= 3 and p <= 10 and c <= 18 and fat <= 2

        _ ->
          k >= 10 and k <= 75 and p > 0 and p <= 6 and c <= 13 and fat <= 1.5
      end
  end

  # MenuForms keeps the sale pack separate from the edible seeds in this role.
  defp form("edamame", _), do: {:cooked_edamame, "edamame"}

  defp form("cipolla", row) do
    if row["name"] =~ ~r/\b(?:tritat[ae]|a cubetti)\b/iu, do: {:soffritto, "cipolla"}
  end

  defp form(label, _), do: {:cook_veg, label}
end
