defmodule Dispensa.Discovery.RetailOil do
  @moduledoc """
  Match a declared olive oil table to the oil role in its original unit.
  A bottle volume is never evidence for the basis of the nutrition panel.
  """
  alias Dispensa.Discovery.{ArchiveRecovery, PublicProduct, Screen}

  @family ~r/\bolio (?:extra ?vergine|ex[ .]vergine|vergine|evo?|d(?:i |['’])oliva|oliva)\b/iu
  @extra ~r/\bolio (?:extra vergine|evo?)\b/u
  @excluded ~r/\b(?:spray|nebulizz\w*|aromat\w*|aromi?|condiment\w*|preparat\w*|sansa|piccant\w*|peperonc\w*|tartufo|limone|basilico|aglio|rosmarino|aceto|semi|girasole|colza|mais|avocado|frittura|friggere|miscela di oli vegetali|sottolio|sott olio|con(?! oli ottenuti da olive)|al|alla|all)\b/u
  @aisle ~r/(?:^|\/\s*)oli[oi] (?:(?:extra ?vergine |vergine )?d[i'’ ]*oliva|extra ?vergine)$/iu

  # These descriptions attest that every component of the blend comes from
  # olives. Do not generalise "miscela di oli" to other vegetable oil blends.
  @mechanical ~r/\bolio di oliva(?: di categoria superiore)? ottenuto direttamente d[ae]ll[ae] olive e unicamente mediante procedimenti meccanici\b/u
  @refined ~r/\bcomposto di oli di oliva raffinati e oli di oliva vergini(?: olio contenente esclusivamente oli di oliva che hanno subito un processo di raffinazione e oli ottenuti direttamente dalle olive)?\b/u
  @origin ~r/\b(?:miscela di oli[o]? di oliva originari dell unione europea(?: e non originari dell unione)?|prodotto dell unione europea|olio estratto in italia da olive coltivate in italia|prodotto in italia da olive 100% italiane|(?:prodotto )?estratto a freddo(?: da olive coltivate e molite (?:in italia|nell areale della dop valli trapanesi in sicilia)| dalle migliori cultivar autoctone siciliane)?|(?:prodotto con oli )?ottenut[io] da olive raccolte e (?:molite|frante) in italia|da agricoltura biologica)\b/u
  @qualifiers ~r/\b(?:100% italiano|italiano|classico|classic|delicato|cucina delicata|equilibrato|bio|biologico|grezzo|naturale|non filtrato|fruttato|leggero|latta|ue|dop|igp|denominazione di origine protetta|toscano|sicilia|sardegna|garda|bresciano|orientale|monti iblei|cilento|terra d otranto salento|valli trapanesi|dauno|terra di marca marche|cuor d olivo|le origini|terre degli iblei)\b/u
  @pure ~r/^olio (?:extra vergine |vergine )?di oliva(?: vergine| extra vergine)?$/u

  def identify(%{"unit" => unit, "name" => name} = row)
      when unit in ["g", "ml"] and is_binary(name) do
    with true <- name =~ @family,
         true <- declared_table?(row, unit),
         true <- row["weight_basis"] in [nil, "net", "edible"],
         true <- row["storage"] in [nil, "unknown", "pantry"],
         true <- row["sales_name_conflict"] != true and row["ingredients_checked"] != false,
         true <- Enum.all?(~w(sales_name ingredients brand allergens), &is_binary(row[&1] || "")),
         true <- Enum.all?([row["category"], row["retail_category"]], &oil_aisle?/1),
         false <- PublicProduct.animal_allergen?(row["allergens"] || ""),
         false <- ArchiveRecovery.animal?(row["ingredients"] || ""),
         title <- clean(name),
         sale <- clean(row["sales_name"]),
         panel <- clean(ArchiveRecovery.without_traces(row["ingredients"] || "")),
         false <- Enum.any?([title, sale, panel], &(&1 =~ @excluded)),
         true <- concordant?(title, sale, panel),
         true <- title?(title, clean(row["brand"]), sale, panel) do
      {:oil, "olio di oliva"}
    else
      _ -> nil
    end
  end

  def identify(_), do: nil

  defp oil_aisle?(value), do: value in [nil, ""] or (is_binary(value) and value =~ @aisle)

  # An inferred gram basis on a typical 91 g fat / 100 ml label is unsafe.
  # Conversely keep a near-100 g fat panel out of the millilitre path.
  defp declared_table?(row, unit) do
    fat = row["fat"]

    row["nutrition_basis"] in [nil, "100" <> unit] and is_nil(row["nutrition_issue"]) and
      row["estimated"] != true and row["unit_inferred"] != true and
      row["nutrition_checked"] != false and Screen.valid_macros?(row) and
      row["protein"] == 0 and row["carbs"] == 0 and
      Enum.all?(~w(fiber sugars salt), &(is_nil(row[&1]) or row[&1] == 0)) and
      (is_nil(row["saturated"]) or
         (is_number(row["saturated"]) and row["saturated"] >= 0 and row["saturated"] <= fat)) and
      abs(row["kcal"] - 9 * fat) <= 20 and
      case unit do
        "ml" -> fat >= 89 and fat <= 94
        "g" -> fat >= 98 and fat <= 100
      end
  end

  defp concordant?(title, sale, panel) do
    fields = [title, sale, panel]

    Enum.all?([sale, panel], &(&1 == "" or pure?(&1))) and
      not (Enum.any?(fields, &(&1 =~ @extra)) and
             Enum.any?(fields, &(&1 =~ ~r/\b(?:raffinati|olio di oliva vergine)\b/u)))
  end

  defp pure?(text) do
    text
    |> String.replace(@mechanical, " ")
    |> String.replace(@refined, " ")
    |> String.replace(@origin, " ")
    |> plain()
    |> then(
      &(&1 =~ @pure or (&1 == "" and text =~ @mechanical) or
          (&1 == "olio extra vergine di oliva olio extra vergine di oliva" and text =~ @mechanical))
    )
  end

  defp title?(title, brand, sale, panel) do
    title =
      title
      |> String.replace(~r/\s+\d+(?: \d+)?\s*(?:ml|cl|l|g|kg)$|\s+lt \d+(?: \d+)?$/u, "")
      |> strip_brand(brand)
      |> String.replace_prefix("oliva olio di oliva", "olio di oliva")
      |> String.replace(@refined, " ")
      |> plain()

    cond do
      title =~ @pure ->
        true

      sale == "" and panel == "" ->
        false

      title =~ ~r/^olio (?:ev|evo|extra vergine)(?: oliva)?$/u ->
        true

      true ->
        # Product-line names are accepted only alongside the full legal statement.
        sale =~ @mechanical and
          title =~
            ~r/^(?:casa \p{L}+|villa \p{L}+|il casolare|l extra|il|segreto degli dei|di frantoio|riserva \p{L}+ \p{L}+) olio extra vergine di oliva$/u
    end
  end

  defp strip_brand(title, ""), do: title

  defp strip_brand(title, brand) do
    title
    |> String.replace_prefix(brand <> " ", "")
    |> String.replace_prefix(String.replace(brand, " e ", " ") <> " ", "")
    |> String.replace_prefix("olio " <> brand <> " olio ", "olio ")
    |> String.replace_suffix(" " <> brand, "")
  end

  defp plain(text), do: text |> String.replace(@qualifiers, " ") |> spaces()

  defp clean(text) do
    (text || "")
    |> String.downcase()
    |> String.replace(~r/\b(?:d\.o\.p|i\.g\.p)\b/u, &String.replace(&1, ".", ""))
    |> String.replace(~r/\b(?:extravergine|ex\.vergine)\b/u, "extra vergine")
    |> String.replace(~r/\bd['’]oliva\b/u, "di oliva")
    |> String.replace(~r/^ingredienti:\s*/u, "")
    |> String.replace(~r/[\s,.'’:-]+/u, " ")
    |> spaces()
  end

  defp spaces(text), do: text |> String.replace(~r/\s+/u, " ") |> String.trim()
end
