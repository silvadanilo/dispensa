# Offline, exact EAN recovery from public retailer extracts.
# Run with a separate output file. Existing products and private kitchens stay intact.
defmodule RecoverRetail do
  alias Dispensa.{Barcode, Kitchen, MenuForms}
  alias Dispensa.Discovery.{ArchiveRecovery, ArchiveRefusals, Carrefour, Screen}

  @fields %{
    "kcal" => "kcal",
    "proteine" => "protein",
    "carboidrati" => "carbs",
    "grassi" => "fat",
    "fibre" => "fiber",
    "zuccheri" => "sugars",
    "saturi" => "saturated",
    "sale" => "salt"
  }

  def run(input, output) do
    foods = Kitchen.catalog("catalog")

    known =
      MapSet.new(for {_, f} <- foods, f["barcode"], do: String.trim_leading(f["barcode"], "0"))

    candidates =
      input
      |> File.read!()
      |> Jason.decode!()
      |> Enum.reject(&MapSet.member?(known, String.trim_leading(&1["ean"], "0")))
      |> Enum.group_by(& &1["ean"])

    results =
      for {code, rows} <- Enum.sort(candidates) do
        result =
          if Enum.uniq_by(
               rows,
               &Map.take(&1, Map.keys(@fields) ++ ~w(nome base ingredienti url limiti))
             )
             |> length() == 1 do
            read(hd(rows))
          else
            {:review, "Tabelle discordanti negli export"}
          end

        {code, hd(rows)["nome"], result}
      end

    products = for {_, _, {:ok, product}} <- results, do: product
    true = Enum.uniq_by(products, &String.trim_leading(&1["barcode"], "0")) == products
    File.write!(output, "[\n" <> Enum.map_join(products, ",\n", &Jason.encode!/1) <> "\n]\n")

    for {code, name, result} <- results do
      state =
        case result do
          {:ok, f} -> if MenuForms.apply_to(f)["manual_only"], do: "manuale", else: "ruolo"
          {:review, reason} -> reason
        end

      IO.puts(Jason.encode!([code, name, state]))
    end
  end

  defp read(row) do
    code = row["ean"]
    source = row["url"] || ""
    name = row["nome"] || ""
    panel = panel(row["ingredienti"] || "")
    basis = row["base"] || ""
    limits = Jason.decode!(if row["limiti"] in [nil, ""], do: "{}", else: row["limiti"])

    claim =
      (row["stile_di_vita"] || "") =~ ~r/\b(?:adatt[oa] ai vegani|vegano|vegan)\b/iu or
        name =~ ~r/\b(?:vegan[oaei]?|100\s*%\s*vegetale)\b/iu

    analysed = compatible?(panel) or reviewed?(row)

    with ^code <- Barcode.normalize(code),
         {^code, _} <- Carrefour.listing(source),
         nil <- ArchiveRefusals.reason(code),
         false <- restricted?(name, row, basis),
         [_, unit] <- Regex.run(~r/\b100\s*(ml|g)\b/i, basis),
         false <- Enum.any?(~w(kcal proteine carboidrati grassi), &Map.has_key?(limits, &1)),
         false <- ArchiveRecovery.animal?(row["ingredienti"] || ""),
         false <-
           Barcode.blocked?(name) or ArchiveRecovery.animal?(panel) or
             animal_allergen?(row["allergeni"] || ""),
         true <- claim or analysed,
         true <- String.length(panel) >= 2 and not Screen.incomplete_ingredients?(panel) do
      values =
        for {from, to} <- @fields,
            not Map.has_key?(limits, from),
            v = number(row[from]),
            into: %{},
            do: {to, v}

      unit = String.downcase(unit)
      drained = basis =~ ~r/sgocciolat/iu
      added = DateTime.to_unix(~U[2026-12-26 00:00:00Z])
      stamp = (row["letto"] || "") |> String.slice(0, 10)

      f =
        Map.merge(values, %{
          "id" => "cf-" <> code,
          "barcode" => code,
          "name" => name,
          "brand" => row["marca"] || "",
          "ingredients" => panel,
          "unit" => unit,
          "pack" => if(not drained, do: pack(name, row["peso"] || "", unit)),
          "store" => "Carrefour",
          "source" => source,
          "retail_category" => row["categorie"],
          "archive" => true,
          "manual_only" => true,
          "evidence" => "ingredients",
          "added_at" => added,
          "estimated" => false,
          "analysed" => analysed,
          "nutrition_note" =>
            "Carrefour Italia · #{stamp} per 100 #{unit}." <>
              if(drained, do: " Peso sgocciolato.", else: "") <>
              if(claim,
                do: " Dichiarazione vegana sulla scheda.",
                else: " Ingredienti verificati."
              )
        })

      f = if claim, do: Map.put(f, "vegan_claim", "scheda Carrefour"), else: f
      f = if drained, do: Map.put(f, "weight_basis", "drained"), else: f

      case Screen.admit_link(f, "ingredients") do
        {:ok, card} ->
          card =
            if claim,
              do: card |> Map.delete("vegan_claim") |> Map.put("retailer_vegan_claim", true),
              else: card

          case MenuForms.barriers(card) do
            [] -> {:ok, card}
            causes -> {:review, "Controlli motore: #{inspect(causes)}"}
          end

        _ ->
          {:review, "Tabella, confezione o idoneità non confermata"}
      end
    else
      nil -> {:review, "Identità o base non confermata"}
      false -> {:review, "Origine degli ingredienti o lista da confermare"}
      true -> {:review, "Destinazione, dichiarazione o tabella da verificare"}
      reason when is_binary(reason) -> {:review, reason}
      _ -> {:review, "Identità o base non confermata"}
    end
  end

  # Treat metadata after the panel separately. Check the original text for
  # animal content before the reviewed ingredient panel can enter the catalogue.
  defp panel(text) do
    text
    |> String.split(
      ~r/\b(?:ALLERGENI|Reclami nutrizionali|Stili? di vita|Stile di vita)\b\s*[:;]/iu,
      parts: 2
    )
    |> hd()
    |> String.replace(~r/\A\s*ingredienti\s*[:;]?\s*/iu, "")
    |> String.trim()
  end

  defp animal_allergen?(text) do
    text
    |> String.split(";")
    |> Enum.any?(fn clause ->
      clause = String.trim(clause)
      clause =~ ~r/\Acontiene\b/iu and ArchiveRecovery.animal?(clause)
    end)
  end

  # Only remove established neutral ingredients when testing vocabulary.
  # The entire original panel has already been checked for animal content.
  defp compatible?(text) do
    reviewed =
      text
      |> String.replace(
        ~r/\b(?:arom[ai](?: naturali?)?|emulsionant[ei]\s*:\s*mono e digliceridi degli acidi grassi)\b/iu,
        ""
      )
      |> String.replace(
        ~r/\b(?:e[\s-]?(?:300|330|296|202|211|471|472[a-f]?|500|501)|acidificante|correttore di acidità|agente lievitante|antiossidante|emulsionante|stabilizzante)\b/iu,
        ""
      )
      |> String.replace(~r/\b(?:da agricoltura biologica|da coltivazione biologica)\b/iu, "")

    match?({"compatible", _}, Barcode.classify(reviewed))
  end

  # Manual review is bound to the exact public URL and full source panel.
  defp reviewed?(row) do
    path = Path.join(__DIR__, "../priv/discovery/retail_reviews_20261226.json")
    checksum = :crypto.hash(:sha256, row["ingredienti"] || "") |> Base.encode16(case: :lower)

    case Jason.decode!(File.read!(path))[row["ean"]] do
      %{"source" => source, "ingredient_sha256" => ^checksum} -> source == row["url"]
      _ -> false
    end
  end

  defp restricted?(name, row, basis) do
    description = Enum.join([name, row["denominazione"], row["categorie"]], " ")

    description =~
      ~r/\b(?:omogeneizzat\w*|infanzia|baby|primi mesi|(?:dai|dal) \d+\s*°?\s*mes[ei]|plasmon|integrator\w*|energy drink|birra|liquore|amaro alcolico|pappa per)\b/iu or
      basis =~ ~r/\b(?:preparat[oa]|diluit[oa]|di brodo)\b/iu
  end

  defp number(s) when is_binary(s) do
    case Float.parse(String.replace(String.trim(s), ",", ".")) do
      {n, ""} when n >= 0 -> n
      _ -> nil
    end
  end

  defp number(_), do: nil

  defp pack(name, weight, unit) do
    value = if weight == "", do: name, else: weight
    match = Regex.run(~r/(\d+)\s*[x×]\s*(\d+(?:[.,]\d+)?)\s*(kg|g|ml|cl|l)\s*$/iu, value)

    {count, amount, measured} =
      case match do
        [_, count, amount, measured] ->
          {String.to_integer(count), number(amount), String.downcase(measured)}

        _ ->
          case Regex.run(~r/(\d+(?:[.,]\d+)?)\s*(kg|g|ml|cl|l)\s*$/iu, value) do
            [_, amount, measured] -> {1, number(amount), String.downcase(measured)}
            _ -> {1, nil, nil}
          end
      end

    factor = %{
      "g" => {"g", 1},
      "kg" => {"g", 1000},
      "ml" => {"ml", 1},
      "cl" => {"ml", 10},
      "l" => {"ml", 1000}
    }

    case factor[measured] do
      {^unit, multiplier}
      when is_number(amount) and amount > 0 and count > 0 and
             count * amount * multiplier <= 100_000 ->
        count * amount * multiplier

      _ ->
        nil
    end
  end
end

[input, output] = System.argv()
RecoverRetail.run(input, output)
