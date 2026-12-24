defmodule Dispensa.Discovery.Enrichment do
  @moduledoc """
  Fill missing optional nutrients for previously catalogued public products.
  The saved supplement only applies while the public label still matches the
  same EAN, unit, energy and macros. A later catalogue value always wins.
  """
  alias Dispensa.{Barcode, Nutrients}
  alias Dispensa.Discovery.ArchiveLabels
  @basis ~w(barcode unit kcal protein fat carbs)

  def due(snapshot, now) do
    snapshot.foods
    |> Enum.flat_map(fn {_, f} ->
      code = f["barcode"]
      due = snapshot.enrichment[code]["due"] || 0

      if is_nil(f["duplicate_of"]) and not ArchiveLabels.reviewed?(f) and
           (is_nil(f["salt"]) or is_nil(f["fiber"])) and
           due <= now and not is_nil(Barcode.normalize(code)) do
        [{code, {:existing, due}}]
      else
        []
      end
    end)
    |> Enum.uniq_by(&elem(&1, 0))
    |> Enum.sort_by(fn {code, {_, due}} -> {due, code} end)
  end

  def decode(code, body) do
    case Jason.decode(body) do
      {:ok, %{"status" => 1, "product" => %{"code" => ^code} = p}} ->
        draft = Barcode.draft(p, code)
        flags = List.wrap(p["data_quality_errors_tags"])

        if draft["verdict"] != "blocked" and
             not Enum.any?(flags, &(is_binary(&1) and String.contains?(&1, "100g"))) do
          {:enrich, Map.take(draft, @basis ++ Nutrients.keys())}
        else
          {:enrich, %{}}
        end

      {:ok, %{"status" => 0}} ->
        {:enrich, %{}}

      _ ->
        {:error, :format}
    end
  end

  def save(body, food, result, due) do
    code = food["barcode"]
    prev = body["enrichment"][code] || %{}

    entry =
      with {:enrich, draft} <- result,
           true <- matches?(food, draft) do
        saved = if matches?(food, prev), do: Map.take(prev, Nutrients.keys()), else: %{}
        additional = Map.take(draft, Nutrients.keys()) |> Map.drop(Map.keys(food))
        Map.merge(Map.take(food, @basis), Map.merge(additional, saved))
      else
        _ -> prev
      end

    put_in(body, [Access.key("enrichment", %{}), code], Map.put(entry, "due", due))
  end

  def merge(foods, entries) do
    Map.new(foods, fn {id, f} ->
      entry = entries[f["barcode"]]
      {id, supplement(f, entry)}
    end)
  end

  defp supplement(f, nil), do: f

  defp supplement(f, entry) do
    extra = Map.take(entry, Nutrients.keys()) |> Map.drop(Map.keys(f))

    # A reviewed photo may deliberately leave an OFF value unknown.
    if map_size(extra) > 0 and not ArchiveLabels.reviewed?(f) and matches?(f, entry) do
      f |> Map.merge(extra) |> Map.put("off_nutrients", Map.keys(extra))
    else
      f
    end
  end

  defp matches?(f, data) do
    f["barcode"] == data["barcode"] and f["unit"] == data["unit"] and
      Enum.all?(~w(kcal protein fat carbs), fn k ->
        is_number(f[k]) and is_number(data[k]) and abs(f[k] - data[k]) <= 0.005
      end)
  end
end
