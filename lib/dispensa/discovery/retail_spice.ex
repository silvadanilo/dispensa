defmodule Dispensa.Discovery.RetailSpice do
  @moduledoc """
  Recognize a culinary form for a generic dry spice estimate. A match says
  nothing about vegan clearance, the merchant's actual table or pack yield.
  """

  alias Dispensa.Discovery.{ArchiveRecovery, PublicProduct}

  @leaves %{
    "alloro" => {"usda:170917", :spice, "alloro secco"},
    "maggiorana" => {"usda:170928", :spice, "maggiorana secca"},
    "salvia" => {"usda:170935", :spice, "salvia secca"},
    "timo" => {"usda:170938", :spice, "timo secco"},
    "origano" => {"usda:171328", :spice, "origano secco"},
    "rosmarino" => {"usda:171333", :spice, "rosmarino secco"}
  }
  @leaf ~r/^(?:foglie di )?(alloro|maggiorana|salvia|timo|origano|rosmarino)(?: (?:in foglie|foglie|essicc?at[aeoi]|secc[oa]|(?:e )?frantumat[aeo]|macinat[aeo]))*$/u
  @powder ~r/\b(?:macinat[ao]|polvere)\b/u
  @dry ~r/\b(?:essicc?at[aeoi]|secc[oa]|macinat[aoe])\b/u
  @aisle ~r/(?:^|\/\s*)(?:spezie|spezie e aromi|spezie e insaporitori|zafferano)$/iu
  @candidate ~r/\b(?:alloro|maggiorana|salvia|timo|origano|rosmarino|pepe nero|zafferano|zenzero|curcuma|papri[ck]a|cumino|carvi|peperoncino)\b/iu

  @doc "Return the reference, role and culinary label only for concordant descriptions."
  def identify(%{"name" => name, "unit" => "g"} = row) when is_binary(name) do
    categories = [row["category"], row["retail_category"]] |> Enum.reject(&(&1 in [nil, ""]))

    with true <- name =~ @candidate,
         true <- Enum.all?(categories, &(is_binary(&1) and String.trim(&1) =~ @aisle)),
         true <- row["storage"] in [nil, "unknown", "pantry"],
         true <- row["weight_basis"] in [nil, "net", "edible"],
         true <- row["nutrition_basis"] in [nil, "100g"],
         false <- row["sales_name_conflict"] == true or row["ingredients_checked"] == false,
         true <- Enum.all?(~w(ingredients sales_name brand allergens), &is_binary(row[&1] || "")),
         false <- PublicProduct.animal_allergen?(row["allergens"] || ""),
         panel <- ArchiveRecovery.without_traces(row["ingredients"] || ""),
         title <- title(name, row["brand"]),
         descriptions <-
           Enum.reject([title, clean(row["sales_name"]), clean(panel)], &(&1 == "")),
         true <- title != "" do
      match(descriptions, categories, row)
    else
      _ -> nil
    end
  end

  def identify(_), do: nil

  defp match([title | _] = descriptions, categories, row) do
    text = Enum.join(descriptions, " ")

    cond do
      title =~ @leaf ->
        [_, herb] = Regex.run(@leaf, title)

        if Enum.all?(descriptions, &(&1 =~ @leaf and String.contains?(&1, herb))) and
             (text =~ @dry or categories != [] or
                (text =~ ~r/\bfoglie\b/u and row["storage"] == "pantry")) do
          @leaves[herb]
        end

      text =~ @powder and
        Enum.all?(
          descriptions,
          &(&1 =~ ~r/^zafferano(?: essiccato)?(?: (?:in )?polvere| macinato)?$/u)
        ) and
          (is_nil(row["pack"]) or
             (is_number(row["pack"]) and row["pack"] > 0 and row["pack"] <= 10)) ->
        {"usda:170934", :saffron, "zafferano in polvere"}

      text =~ @powder and
          Enum.all?(
            descriptions,
            &(&1 =~ ~r/^curcuma(?: essicc?ata)?(?: (?:e )?macinata| (?:in )?polvere)?$/u)
          ) ->
        {"usda:172231", :spice, "curcuma in polvere"}

      text =~ @powder and
          Enum.all?(
            descriptions,
            &(&1 =~
                  ~r/^zenzero(?: essicc?ato)?(?: (?:e )?macinato| (?:in )?polvere)?(?: zingiber officinale)?$/u)
          ) ->
        {"usda:170926", :spice, "zenzero in polvere"}

      text =~ @powder and
          Enum.all?(
            descriptions,
            &(&1 =~
                  ~r/^pepe nero(?: essicc?ato)?(?: (?:e )?macinato| (?:in )?polvere)?(?: piper nigrum)?$/u)
          ) ->
        {"usda:170931", :spice, "pepe nero macinato"}

      Enum.all?(
        descriptions,
        &(&1 =~ ~r/^papri[ck]a(?: dolce)?(?: essicc?ata)?(?: (?:e )?macinata| (?:in )?polvere)?$/u)
      ) ->
        {"usda:171329", :spice, "paprika"}

      text =~ @powder and
          Enum.all?(
            descriptions,
            &(&1 =~ ~r/^peperoncino(?: essicc?ato)?(?: (?:e )?macinato| (?:in )?polvere)?$/u)
          ) ->
        {"usda:170932", :spice, "peperoncino in polvere"}

      Enum.all?(
        descriptions,
        &(&1 =~ ~r/^(?:semi di )?cumino(?: semi| macinato)?(?: essiccati)?$/u)
      ) ->
        {"usda:170923", :spice, "cumino"}

      Enum.all?(descriptions, &(&1 =~ ~r/^(?:semi di carvi|carvi semi)(?: essiccati)?$/u)) ->
        {"usda:170918", :spice, "semi di carvi"}

      true ->
        nil
    end
  end

  # Packaging and marketing descriptors belong to the title only. Never strip
  # them from an ingredient list or use them as proof that a herb is dry.
  defp title(name, brand) do
    name = String.downcase(name)
    brand = String.downcase(brand || "")

    if brand != "" and String.starts_with?(name, [brand <> " ", brand <> ","]) do
      String.replace_prefix(name, brand, "")
    else
      name
    end
    |> String.replace(
      ~r/\b(?:confen?zione da |bustine )?(?:\d+\s*x\s*)?\d+(?:[.,]\d+)?\s*g\b/u,
      " "
    )
    |> String.replace(
      ~r/\b(?:vasetto|mini pet|selezione di alta qualità|piccantezza decisa)\b/u,
      " "
    )
    |> String.replace(
      ~r/\b(?:di sicilia|di calabria|mediterraneo|brasile dolce|lampong|originario dell['’]india)\b/u,
      " "
    )
    |> clean()
    |> String.replace(
      ~r/^(?:1880 dispensa dello speziale|linea (?:maxi oro|oro|bionatura)|la dispensa|spezie|erbe|le regionali|bionatura) /u,
      ""
    )
  end

  defp clean(value) do
    (value || "")
    |> String.downcase()
    |> String.replace(~r/^ingredienti\s*:\s*/u, "")
    |> String.replace(~r/\b(?:100\s*%|bio(?:logic[oaie])?\b)/u, " ")
    |> String.replace(~r/[\s,;.*-]+/u, " ")
    |> String.trim()
  end
end
