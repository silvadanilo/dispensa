defmodule Dispensa.Discovery.RetailOil do
  @moduledoc """
  Match a pure olive oil panel without changing its nutrient values.
  A bottle volume is never evidence for the basis of the nutrition panel.
  """
  alias Dispensa.Discovery.{ArchiveRecovery, PublicProduct, Screen}
  alias Dispensa.FoodIdentity.Table

  @family ~r/\bolio (?:extra ?vergine|ex[ .]vergine|vergine|evo?|d(?:i |['’])oliva|oliva)\b/iu
  @extra ~r/\bolio (?:extra vergine|evo?)\b/u
  @excluded ~r/\b(?:spray|nebulizz\w*|aromat\w*|aromi?|condiment\w*|preparat\w*|sansa|piccant\w*|peperonc\w*|tartufo|limone|basilico|aglio|rosmarino|aceto|semi|girasole|colza|mais|avocado|frittura|friggere|miscela di oli vegetali|sottolio|sott olio|con(?! oli ottenuti da olive)|al|alla|all)\b/u
  @aisle ~r/(?:^|\/\s*)oli[oi] (?:(?:extra ?vergine |vergine )?d[i'’ ]*oliva|extra ?vergine)$/iu

  # These descriptions attest that every component of the blend comes from
  # olives. Do not generalise "miscela di oli" to other vegetable oil blends.
  @mechanical ~r/\bolio di oliva(?: di categoria superiore)? ottenuto direttamente d[ae]ll[ae] olive e unicamente mediante procedimenti meccanici\b/u
  @refined ~r/\bcomposto di oli di oliva raffinati e oli di oliva vergini(?: olio contenente esclusivamente oli di oliva che hanno subito un processo di raffinazione e oli ottenuti direttamente dalle olive)?\b/u
  @origin ~r/\b(?:miscela di olio? di oliva (?:originari dell unione europea(?: e non originari dell unione)?|100% italiani)|prodotto dell unione europea|olio estratto in italia da olive coltivate in italia|prodotto in italia da olive 100% italiane|(?:prodotto )?estratto a freddo(?: da olive coltivate e molite (?:in italia|nell areale della dop valli trapanesi in sicilia)| dalle migliori cultivar autoctone siciliane)?|(?:prodotto con oli )?ottenut[io] da olive raccolte e (?:molite|frante) in italia|da agricoltura biologica)\b/u
  @qualifiers ~r/\b(?:100% italiano|italiano|classico|classic|delicato|novello|cucina delicata|equilibrato|bio|biologico|grezzo|naturale|non filtrato|fruttato|leggero|latta|ue|dop|igp|denominazione di origine protetta|toscano|sicilia|sardegna|garda|bresciano|orientale|monti iblei|terra di bari|castel del monte|da olive (?:taggiasca|taggiasche|coratina|nocellara|leccino)|cilento|terra d otranto salento|valli trapanesi|dauno|terra di marca marche|cuor d olivo|le origini|terre degli iblei)\b/u
  @pure ~r/^olio (?:extra vergine |vergine )?di oliva(?: vergine| extra vergine)?$/u

  @doc """
  Recover a missing denominator for a pure oil with a measured panel.
  Only the assumed gram fallback can change. A gram panel on a bottle
  keeps its grams and no pack weight is inferred from the sale volume.
  """
  def normalize_basis(
        %{"unit" => "g", "unit_inferred" => true, "estimated" => true, "name" => name} = row
      )
      when is_binary(name) do
    with true <- name =~ @family,
         true <- row["nutrition_basis"] in [nil, ""] and is_nil(row["oil_basis_inferred"]),
         true <- row["nutrition_note"] in [nil, "", "Base di 100 g presunta."],
         true <- is_nil(row["pack"]),
         {unit, pack} <- inferred_basis(row),
         candidate =
           Map.merge(row, %{
             "unit" => unit,
             "pack" => pack,
             "nutrition_basis" => "100" <> unit,
             "nutrition_note" => note(unit),
             "oil_basis_inferred" => true,
             "retail_declared" => true
           }),
         {:oil, _} <- identify(candidate) do
      candidate
    else
      _ -> row
    end
  end

  def normalize_basis(row), do: row

  defp note(unit) do
    profile = Table.nutrition(:olive_oil)
    density = String.replace(to_string(profile.density), ".", ",")
    source = String.replace(profile.density_note, "{density}", density)

    "Base di 100 #{unit} dedotta dai grassi e dall’energia dichiarati per l’olio puro. #{source} Valori della tabella invariati."
  end

  # Require both fat and energy to fit the same basis to within one gram
  # of pure oil, allowing for rounded label values. The intervals are disjoint.
  defp inferred_basis(row) do
    with true <- row["manual_only"] != true and row["retail_hold"] != true,
         true <- row["personal"] != true and row["receipt_confirmation"] != true,
         false <- match?("my-" <> _, row["id"]),
         true <- row["vegan"] != false and row["verdict"] not in ~w(review blocked),
         true <- Dispensa.Culinary.Label.single_count?(row),
         true <-
           Enum.all?(
             ~w(duplicate_of sale_pack drained_g energy_correction macro_upper_bounds generic_nutrition_fields),
             &is_nil(row[&1])
           ),
         true <- row["weight_basis"] in [nil, "net"],
         true <- is_binary(row["description"] || "") and Screen.valid_macros?(row),
         volume when is_number(volume) <- volume(row["quantity"]),
         true <- title_volume?(row["name"], volume),
         true <- abs(row["kcal"] - 9 * row["fat"]) <= 9 do
      ml_fat = 100 * Table.nutrition(:olive_oil).density

      cond do
        matches?(row, ml_fat) -> {"ml", volume}
        matches?(row, 100) -> {"g", nil}
        true -> nil
      end
    else
      _ -> nil
    end
  end

  defp matches?(row, fat),
    do: abs(row["fat"] - fat) <= 1 and abs(row["kcal"] - 9 * fat) <= 9

  defp volume(text) when is_binary(text) do
    with [_, size, unit] <-
           Regex.run(~r/^\s*(\d{1,5}(?:[.,]\d{1,3})?)\s*(ml|cl|l|lt)\s*$/iu, text),
         false <- String.downcase(unit) == "ml" and String.contains?(size, [".", ","]),
         {n, ""} <- Float.parse(String.replace(size, ",", ".")),
         ml = n * %{"ml" => 1, "cl" => 10, "l" => 1000, "lt" => 1000}[String.downcase(unit)],
         true <- ml >= 1 and ml <= 100_000 do
      Float.round(ml, 3)
    else
      _ -> nil
    end
  end

  defp volume(_), do: nil

  defp title_volume?(title, ml) do
    title = String.replace(title, ~r/\blt\s+(\d+(?:[.,]\d+)?)/iu, "\\1 l")

    Regex.scan(~r/\d+(?:[.,]\d+)?\s*(?:g|kg|gr|ml|cl|l|lt)\b/iu, title)
    |> Enum.all?(fn [size] -> volume(size) == ml end)
  end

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
         description <-
           if(row["oil_basis_inferred"] == true, do: clean(row["description"]), else: ""),
         panel <- clean(ArchiveRecovery.without_traces(row["ingredients"] || "")),
         evidence = [sale, panel, description],
         false <- Enum.any?([title | evidence], &(&1 =~ @excluded)),
         true <- row["oil_basis_inferred"] != true or Enum.any?(evidence, &(&1 != "")),
         true <- concordant?(title, evidence),
         true <-
           title?(title, clean(row["brand"]), if(sale == "", do: description, else: sale), panel) do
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
      verified_basis?(row, unit) and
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

  # Recompute on serialized cards. A flag or a nutrition note alone conveys
  # neither the unit nor the product identity.
  defp verified_basis?(%{"oil_basis_inferred" => true} = row, unit) do
    row["estimated"] == true and row["unit_inferred"] == true and
      row["nutrition_basis"] == "100" <> unit and row["nutrition_note"] == note(unit) and
      inferred_basis(row) == {unit, row["pack"]}
  end

  defp verified_basis?(row, _),
    do: row["estimated"] != true and row["unit_inferred"] != true

  defp concordant?(title, evidence) do
    fields = [title | evidence]

    Enum.all?(evidence, &(&1 == "" or pure?(&1))) and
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
