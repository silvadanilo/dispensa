defmodule Dispensa.Imports.Document do
  @moduledoc false

  alias Dispensa.Barcode

  @fields ~w(format prepared_on scope auto_apply description sources products receipt observations recipe_test)
  @product_fields ~w(key name brand sources catalog_id_hint candidates review expense_only pack unit
    net_g drained_g receipt_g barcode store ingredients may_contain per_100_g requires_cooking
    barcode_candidate external_sources nutrition_basis label_instructions label_review_required water_ml_per_bag ready_minutes)
  @receipt_fields ~w(source currency date store_hint store_verified food_lines total_cents lines)
  @line_fields ~w(position key raw gross_cents discount_cents paid_cents packages)
  @observation_fields ~w(key source visible unit remaining note)
  @containers ~w(confezione lattina barattolo vaschetta busta bottiglia brick multipack vaso
    vasetto scatola pezzo contenitore pacco pacchetto sacchetto)
  @nutrients ~w(kcal kj fat saturated carbs sugars fiber protein salt)
  @recipe_fields ~w(name dry_mix_g passata_g oil_g water_g soffritto_g finished_g served_g
    expected_remaining_g expected_nutrient_fraction actual_stock_change)
  @invalid "Formato non valido. Usa un file dispensa.review.v1 per l’anteprima privata."
  @limit 524_288

  def parse(bytes) when is_binary(bytes) and byte_size(bytes) in 1..@limit do
    case Jason.decode(bytes, objects: :ordered_objects) do
      {:ok, json} -> {:ok, validate(unpack(json, 0))}
      _ -> {:error, @invalid}
    end
  catch
    {:invalid, message} -> {:error, message}
  end

  def parse(_), do: {:error, "Usa un file JSON non vuoto di massimo 512 KiB."}

  # Reject ambiguous objects before constructing maps. The only recognised
  # references below are local keys. Source strings are never dereferenced.
  defp unpack(_, depth) when depth > 8, do: throw({:invalid, @invalid})

  defp unpack(%Jason.OrderedObject{values: pairs}, depth) do
    map = Map.new(pairs, fn {k, v} -> {k, unpack(v, depth + 1)} end)
    check(map_size(map) == length(pairs), "Il JSON contiene campi duplicati.")
    map
  end

  defp unpack(list, depth) when is_list(list), do: Enum.map(list, &unpack(&1, depth + 1))
  defp unpack(value, _depth), do: value

  defp validate(doc) do
    check(
      fields?(doc, @fields) and doc["format"] == "dispensa.review.v1" and
        Map.get(doc, "scope", "private_preview") == "private_preview" and
        Map.get(doc, "auto_apply", false) == false and date?(doc["prepared_on"]) and
        text?(doc["description"], 2000),
      @invalid
    )

    sources = doc["sources"]

    check(
      is_map(sources) and map_size(sources) in 1..100 and
        Enum.all?(sources, fn {key, info} -> key?(key) and text?(info, 1024, true) end),
      "Controlla i riferimenti alle fonti."
    )

    products = doc["products"]

    check(
      list?(products, 1..200) and Enum.all?(products, &product?(&1, sources)),
      "Controlla prodotti, codici a barre, unità e valori nutrizionali."
    )

    keys = MapSet.new(products, & &1["key"])
    check(MapSet.size(keys) == length(products), "Due prodotti hanno la stessa chiave.")

    check(
      receipt?(doc["receipt"], sources, keys),
      "Controlla le righe dello scontrino, i riferimenti e gli importi in centesimi."
    )

    observations = Map.get(doc, "observations", [])

    check(
      list?(observations, 0..500) and Enum.all?(observations, &observation?(&1, sources, keys)),
      "Controlla riferimenti, contenitori e quantità delle osservazioni."
    )

    check(recipe?(doc["recipe_test"]), "Dati della preparazione non validi.")

    doc
    |> Map.put_new("observations", [])
    |> Map.put_new("scope", "private_preview")
    |> Map.put_new("auto_apply", false)
  end

  defp product?(p, sources) do
    fields?(p, @product_fields) and key?(p["key"]) and text?(p["name"], 240, true) and
      text?(p["brand"], 150) and text?(p["review"], 2000) and text?(p["store"], 150) and
      list?(p["sources"], 1..100) and Enum.all?(p["sources"], &Map.has_key?(sources, &1)) and
      (is_nil(p["catalog_id_hint"]) or key?(p["catalog_id_hint"])) and
      strings?(p["candidates"], &key?/1) and strings?(p["may_contain"], &text?(&1, 150, true)) and
      text?(p["ingredients"], 4000) and text?(p["label_instructions"], 1000) and
      (is_nil(p["barcode"]) or Barcode.normalize(p["barcode"]) == p["barcode"]) and
      Enum.all?(
        ~w(expense_only requires_cooking label_review_required),
        &(p[&1] in [true, false, nil])
      ) and
      (is_nil(p["barcode_candidate"]) or
         Barcode.normalize(p["barcode_candidate"]) == p["barcode_candidate"]) and
      strings?(p["external_sources"], &text?(&1, 1500, true)) and text?(p["nutrition_basis"], 120) and
      p["unit"] in [nil, "g", "ml"] and (is_nil(p["pack"]) or not is_nil(p["unit"])) and
      Enum.all?(~w(pack net_g drained_g receipt_g water_ml_per_bag), &quantity?(p[&1])) and
      (is_nil(p["net_g"]) or is_nil(p["drained_g"]) or p["drained_g"] <= p["net_g"]) and
      (is_nil(p["ready_minutes"]) or p["ready_minutes"] in 0..1440) and
      nutrients?(p["per_100_g"])
  end

  defp nutrients?(nil), do: true

  defp nutrients?(values) do
    fields?(values, @nutrients) and
      Enum.all?(values, fn {field, value} ->
        max = Map.get(%{"kcal" => 1000, "kj" => 4200}, field, 100)
        is_nil(value) or (is_number(value) and value >= 0 and value <= max)
      end)
  end

  defp receipt?(nil, _, _), do: true

  defp receipt?(receipt, sources, keys) do
    fields?(receipt, @receipt_fields) and receipt["currency"] == "EUR" and
      Map.has_key?(sources, receipt["source"]) and date?(receipt["date"]) and
      text?(receipt["store_hint"], 150) and receipt["store_verified"] in [nil, true, false] and
      (is_nil(receipt["total_cents"]) or cents?(receipt["total_cents"])) and
      list?(receipt["lines"], 1..500) and Enum.all?(receipt["lines"], &line?(&1, keys)) and
      MapSet.size(MapSet.new(receipt["lines"], & &1["position"])) == length(receipt["lines"]) and
      (is_nil(receipt["food_lines"]) or
         receipt["food_lines"] === Enum.count(receipt["lines"], & &1["key"]))
  end

  defp line?(line, keys) do
    fields?(line, @line_fields) and line["position"] in 1..10000 and
      (is_nil(line["key"]) or MapSet.member?(keys, line["key"])) and text?(line["raw"], 240, true) and
      (is_nil(line["packages"]) or line["packages"] in 1..1000) and
      Enum.all?(~w(gross_cents discount_cents paid_cents), &cents?(line[&1])) and
      line["gross_cents"] - line["discount_cents"] == line["paid_cents"]
  end

  defp observation?(obs, sources, keys) do
    fields?(obs, @observation_fields) and MapSet.member?(keys, obs["key"]) and
      Map.has_key?(sources, obs["source"]) and
      (is_nil(obs["visible"]) or obs["visible"] in 1..1000) and
      obs["unit"] in @containers and (obs["remaining"] == 0 or quantity?(obs["remaining"])) and
      text?(obs["note"], 1000)
  end

  # Informational only. This sample never authorises any kitchen operation.
  defp recipe?(nil), do: true

  defp recipe?(sample) do
    fields?(sample, @recipe_fields) and text?(sample["name"], 240, true) and
      sample["actual_stock_change"] == false and text?(sample["expected_nutrient_fraction"], 32) and
      Enum.all?(
        Enum.filter(@recipe_fields, &String.ends_with?(&1, "_g")),
        &(sample[&1] == 0 or quantity?(sample[&1]))
      )
  end

  defp fields?(m, keys), do: is_map(m) and Enum.all?(Map.keys(m), &(&1 in keys))
  defp key?(v), do: is_binary(v) and Regex.match?(~r/\A[A-Za-z0-9_-]{1,96}\z/, v)
  defp list?(v, range), do: is_list(v) and length(v) in range
  defp strings?(v, f), do: is_nil(v) or (list?(v, 0..32) and Enum.all?(v, f))
  defp cents?(v), do: v in 0..100_000_000
  defp quantity?(v), do: is_nil(v) or (is_number(v) and v > 0 and v <= 100_000)
  defp date?(nil), do: true

  defp date?(s),
    do: is_binary(s) and byte_size(s) == 10 and match?({:ok, _}, Date.from_iso8601(s))

  defp text?(s, max, required \\ false) do
    (not required and is_nil(s)) or
      (is_binary(s) and byte_size(s) <= max and not String.contains?(s, <<0>>) and
         (not required or String.trim(s) != ""))
  end

  defp check(true, _), do: :ok
  defp check(false, message), do: throw({:invalid, message})
end
