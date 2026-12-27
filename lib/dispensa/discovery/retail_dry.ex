defmodule Dispensa.Discovery.RetailDry do
  @moduledoc """
  Recognise plain dry staples with a compatible retailer nutrition panel.
  The denomination and title must agree; no ingredients or nutrients are added.
  """
  alias Dispensa.Discovery.{PublicProduct, Screen}

  @forms [
    {:beans, :dry_beans, "fagioli borlotti", ~r/^fagioli borlotti$/u},
    {:beans, :dry_beans, "fagioli cannellini", ~r/^fagioli cannellini$/u},
    {:beans, :dry_beans, "fagioli neri", ~r/^fagioli neri$/u},
    {:beans, :dry_beans, "ceci", ~r/^ceci$/u},
    {:lentils, :dry_lentils, "lenticchie",
     ~r/^lenticchie(?: (?:verdi|rosse|brune|giganti|mignon|piccole|grandi))*$/u},
    {:peas, :dry_split_pulses, "piselli", ~r/^piselli(?: verdi| gialli| spezzati)*$/u},
    {:rice, :rice, "basmati", ~r/^riso(?: (?:lungo|b|a))* basmati$/u},
    {:rice, :slow_grain, "riso integrale",
     ~r/^riso(?: (?:medio|lungo|a|b|nero|rosso|venere|basmati|parboiled))* integrale(?: parboiled)?$/u},
    {:rice, :rice, "riso",
     ~r/^riso(?: (?:arborio|ribe|roma|carnaroli|originario|vialone nano|lungo|medio|tondo|a|b|parboiled|versatile))*$/u},
    {:flour, :flour, "farina di frumento",
     ~r/^farina(?: (?:tipo )?(?:0|00|1|2))? di (?:grano|frumento) tenero(?: (?:tipo )?(?:0|00|1|2))?$/u},
    {:flour, :flour, "farina di grano saraceno", ~r/^farina di grano saraceno$/u},
    {:flour, :flour, "farina di riso", ~r/^farina di riso$/u},
    {:pulse_flour, :chickpea_flour, "farina di ceci", ~r/^farina di ceci$/u},
    {:corn, :cornmeal, "farina di mais",
     ~r/^farina di mais(?: per polenta)?(?: (?:bramata|fioretto|gialla|bianca))*$/u},
    {:nuts, :nuts, "mandorle", ~r/^mandorle(?: intere)? sgusciate(?: e pelate)?$/u},
    {:nuts, :nuts, "noci", ~r/^noci in guscio$/u},
    {:nuts, :meal, "farina di nocciole", ~r/^farina di nocciole$/u},
    {:starch, :starch, "fecola di patate", ~r/^fecola di patate(?: per dolci e salati)?$/u}
  ]

  @dry ~r/\b(?:secchi|secche|essiccati|essiccate)\b/u
  @qualifiers ~r/\b(?:bio|biologica|biologico|biologiche|biologici|senza glutine|secchi|secche|essiccati|essiccate|decorticate|decorticati)\b/u

  def identify(%{"unit" => "g", "name" => name} = row) when is_binary(name) do
    with true <- eligible?(row),
         title <- normalize(name),
         sale <- normalize(row["sales_name"] || ""),
         {family, role, label, _pattern} <-
           Enum.find(@forms, fn {_, _, _, pattern} ->
             plain(title) =~ pattern and plain(sale) =~ pattern
           end),
         true <- dry_form?(family, title, sale),
         true <- compatible_table?(row, family) do
      if role == :dry_lentils and (title =~ ~r/\bdecorticate\b/u or sale =~ ~r/\bdecorticate\b/u),
        do: {:split_lentils, label},
        else: {role, label}
    else
      _ -> nil
    end
  end

  def identify(_), do: nil

  defp eligible?(row) do
    Enum.all?(~w(sales_name ingredients allergens), &is_binary(row[&1] || "")) and
      String.trim(row["ingredients"] || "") == "" and row["ingredients_n"] in [nil, 0] and
      row["unknown_ingredients_n"] in [nil, 0] and
      not PublicProduct.animal_allergen?(row["allergens"] || "") and
      row["personal"] != true and not match?("my-" <> _, row["id"]) and
      row["receipt_confirmation"] != true and is_nil(row["duplicate_of"]) and
      row["retail_hold"] != true and row["manual_only"] != true and
      row["vegan"] != false and row["verdict"] not in ["review", "blocked"] and
      row["ingredients_checked"] != false and row["nutrition_checked"] != false and
      row["sales_name_conflict"] != true and row["storage"] in [nil, "", "unknown", "pantry"] and
      row["weight_basis"] in [nil, "net", "as_sold"] and is_nil(row["drained_g"]) and
      row["nutrition_basis"] in [nil, "100g"] and is_nil(row["nutrition_issue"]) and
      (row["estimated"] != true or row["unit_inferred"] == true) and
      Enum.all?(~w(category retail_category), &compatible_category?(row[&1]))
  end

  defp compatible_category?(value) when value in ["", nil], do: true

  defp compatible_category?(value) when is_binary(value) do
    not Regex.match?(
      ~r/\b(?:surgelat\w*|congelat\w*|conserv[ae]|scatol\w*|precott\w*|condit\w*|snack|pasti pronti|bevande|frigo|gastronomia)\b/iu,
      value
    )
  end

  defp compatible_category?(_), do: false

  defp dry_form?(family, title, sale) when family in [:beans, :lentils, :peas] do
    (title =~ @dry or sale =~ @dry) and
      (family != :peas or title =~ ~r/\bspezzati\b/u or sale =~ ~r/\bspezzati\b/u)
  end

  defp dry_form?(_, _, _), do: true

  defp compatible_table?(row, family) do
    Screen.valid_macros?(row) and
      (is_nil(row["salt"]) or (is_number(row["salt"]) and row["salt"] >= 0 and row["salt"] <= 0.3)) and
      macro_range?(row, family)
  end

  defp macro_range?(row, family) do
    {energy, protein, carbs, fat} =
      case family do
        :beans -> {290..390, 16..31, 32..65, 0..9}
        :pulse_flour -> {300..390, 16..30, 35..65, 0..10}
        :lentils -> {290..390, 20..32, 35..66, 0..5}
        :peas -> {290..390, 18..30, 35..66, 0..5}
        :rice -> {300..400, 5..12, 60..90, 0..5}
        :flour -> {300..395, 5..18, 55..85, 0..6}
        :corn -> {300..395, 5..12, 64..85, 0..6}
        :nuts -> {530..700, 10..24, 3..30, 42..70}
        :starch -> {300..390, 0..2, 75..96, 0..2}
      end

    Enum.all?(
      Enum.zip([~w(kcal protein carbs fat), [energy, protein, carbs, fat]]),
      fn {key, range} -> row[key] >= range.first and row[key] <= range.last end
    )
  end

  defp normalize(text) do
    text
    |> String.downcase()
    |> String.replace(~r/\s+\d+(?:[.,]\d+)?\s*(?:kg|gr?)$/u, "")
    |> String.replace(
      ~r/^(fecola di patate per dolci e salati) - per addensare [\p{L} ]+$/u,
      "\\1"
    )
    |> String.replace(~r/[^\p{L}\d]+/u, " ")
    |> String.trim()
  end

  defp plain(text) do
    text
    |> String.replace(@qualifiers, " ")
    |> String.replace(~r/\s+per (?:pizz[ae] e focacc[ae]|pizz[ae]|dolci|pane)$/u, "")
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
  end
end
