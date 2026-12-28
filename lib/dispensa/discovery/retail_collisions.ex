defmodule Dispensa.Discovery.RetailCollisions do
  @moduledoc """
  Demotes a reused barcode to source metadata before retailer rows are grouped.
  The local references still go through the ordinary food and ingredient checks.
  """

  def separate(rows) do
    refs = Enum.frequencies_by(rows, &local_ref/1)

    reused =
      for {code, [_, _ | _] = group} <- Enum.group_by(rows, &key/1),
          not is_nil(code),
          different_scales?(code, group, refs) or distinct_articles?(group, refs),
          into: MapSet.new(),
          do: code

    Enum.map(rows, fn row ->
      if key(row) in reused do
        row |> Map.put("source_code", row["barcode"]) |> Map.put("barcode", nil)
      else
        row
      end
    end)
  end

  defp key(%{"barcode" => code}) when is_binary(code) and code != "",
    do: String.trim_leading(code, "0")

  defp key(_), do: nil

  defp local_ref(row), do: {row["dataset"], String.trim(to_string(row["external_id"]))}

  # Stores can encode different goods on their scales using the same
  # restricted-circulation code. Require an explicit weight flag, distinct
  # stores and article references, not merely a leading digit or name change.
  defp different_scales?(code, group, refs) do
    code =~ ~r/^2\d{12}$/ and
      Enum.any?(group, &(&1["variable_weight"] in [true, 1])) and
      Enum.all?(group, fn row ->
        usable_ref?(row, refs) and row["dataset"] not in [nil, ""] and
          row["store"] not in [nil, ""] and
          match?(
            %URI{scheme: "https", host: h, path: "/" <> _} when is_binary(h),
            URI.parse(row["source"] || "")
          )
      end) and
      length(Enum.uniq_by(group, & &1["dataset"])) > 1 and
      length(Enum.uniq_by(group, & &1["store"])) > 1
  end

  # A code observed in another feed, a repeated local ID or an ambiguous variant
  # keeps the entire group together. Query parameters do not distinguish articles.
  defp distinct_articles?(rows, refs) do
    with [{dataset, store}] <- Enum.map(rows, &{&1["dataset"], &1["store"]}) |> Enum.uniq(),
         true <- dataset not in [nil, ""] and store not in [nil, ""],
         true <- Enum.all?(rows, &usable_ref?(&1, refs)),
         urls = Enum.map(rows, &URI.parse(&1["source"] || "")),
         [host] when is_binary(host) and host != "" <- Enum.map(urls, & &1.host) |> Enum.uniq(),
         true <- Enum.all?(urls, &(&1.scheme == "https" and &1.path not in [nil, "", "/"])),
         true <- length(Enum.uniq_by(urls, & &1.path)) == length(rows) do
      identities = Enum.map(rows, &identity/1)

      nil not in identities and length(Enum.uniq(identities)) == length(rows) and
        length(Enum.uniq_by(rows, &label_key/1)) == length(rows) and
        length(Enum.uniq_by(identities, &elem(&1, 0))) > 1
    else
      _ -> false
    end
  end

  defp usable_ref?(row, refs) do
    {_, id} = ref = local_ref(row)

    id != "" and refs[ref] == 1 and row["source_code"] in [nil, "", row["barcode"]] and
      String.trim(row["name"] || "") != ""
  end

  defp label_key(row) do
    name = String.downcase(String.trim(row["name"] || ""))
    brand = String.downcase(String.trim(row["brand"] || ""))
    {name, brand}
  end

  # Require independent evidence from the aisle and the label. Flavours, pack
  # sizes and recipe changes alone never distinguish two products. Mineral water
  # can repeat in a mixed group if the brand and carbonation pair is unique.
  defp identity(row) do
    {name, brand} = label_key(row)
    aisle = row["category"] || ""
    sale = row["sales_name"] || ""
    panel = row["ingredients"] || ""

    cond do
      name in ["acqua naturale", "acqua frizzante"] and brand != "" and panel == "" and
        sale =~ ~r/^acqua minerale\b/iu and aisle =~ ~r/\bacqua\s*\//iu ->
        {:water, {brand, name}}

      name =~ ~r/^birra\b/u and aisle =~ ~r/\bbirre\b/iu ->
        {:beer, nil}

      name =~ ~r/\bcola\b/u and aisle =~ ~r/\bcola$/iu and sale =~ ~r/^bevanda analcolica\b/iu ->
        {:cola, nil}

      aisle =~ ~r/\bth?[eè]['’]? freddo$/iu and sale =~ ~r/\bdi th?[eè]\b/iu and
          panel =~ ~r/\binfuso di (?:foglie di )?th?[eè]\b/iu ->
        {:tea, nil}

      name =~ ~r/^sciroppo\b/u and aisle =~ ~r/\bsciroppi$/iu and sale =~ ~r/^sciroppo\b/iu ->
        {:syrup, nil}

      name =~ ~r/^(?:torta|crostata)\b/u and aisle =~ ~r/\b(?:crostate|torte)\b/iu and
          panel =~ ~r/^(?:ingredienti:\s*)?farina\b/iu ->
        {:cake, nil}

      aisle =~ ~r/\bformaggio?\b/iu and panel =~ ~r/^latte\b.*\bcaglio\b/iu ->
        {:cheese, nil}

      name =~ ~r/^salame\b/u and aisle =~ ~r/\bsalumi\b/iu and panel =~ ~r/^carne di suino\b/iu ->
        {:salami, nil}

      true ->
        nil
    end
  end
end
