defmodule Dispensa.Discovery.ArchivePhotos do
  @moduledoc """
  Vegan claims and nutrition tables read on the photographs of the packages,
  one barcode at a time.

  The pictures stay on the Open Food Facts servers: the file keeps the words
  read, the name of the image and the revision of the card it belonged to. A
  newer revision can carry another picture, so the reading no longer applies
  and has to be repeated. "Vegetale", "plant based" without 100% and a V mark
  whose word cannot be read were not enough to be listed here.

  A table is listed only when every main figure and the "per 100 g" or "per
  100 ml" heading are legible, and the printed kJ and kcal confirm each other.
  It replaces the whole OFF table: figures from two sources are never mixed.
  """

  @path Path.expand("../../../priv/discovery/off-photo-claims-20261224.json", __DIR__)
  @external_resource @path
  @claims @path |> File.read!() |> Jason.decode!()

  @tables_path Path.expand(
                 "../../../priv/discovery/off-photo-tables-20261224.json",
                 __DIR__
               )
  @external_resource @tables_path
  @tables @tables_path |> File.read!() |> Jason.decode!()

  @fields %{
    "kcal" => "energy-kcal_100g",
    "protein" => "proteins_100g",
    "carbs" => "carbohydrates_100g",
    "fat" => "fat_100g",
    "fiber" => "fiber_100g",
    "salt" => "salt_100g",
    "sugars" => "sugars_100g",
    "saturated" => "saturated-fat_100g"
  }

  @doc "Words read on the package of this exact revision, or nil."
  def claim(code, revision) do
    case @claims[code] do
      %{"revision" => ^revision, "claim" => claim} -> claim
      _ -> nil
    end
  end

  @doc "Name read on the package, only where the OFF card does not identify the food."
  def name(code, revision) do
    case @claims[code] do
      %{"revision" => ^revision, "name" => name} -> name
      _ -> nil
    end
  end

  def claims, do: @claims
  def tables, do: @tables

  @doc """
  The record with the table read on the photo, and the unit of its heading.
  Returns the record as it is, and nil, without a reading of this revision.
  """
  def with_table(raw, code, tables \\ @tables) do
    revision = raw["last_modified_t"]

    case tables[code] do
      %{"revision" => ^revision, "values" => values, "unit" => unit} = read ->
        table = Map.new(values, fn {key, value} -> {Map.fetch!(@fields, key), value} end)

        {raw
         |> Map.put("nutriments", table)
         |> Map.put("data_quality_errors_tags", [])
         |> with_pack(read["pack"], unit), unit}

      _ ->
        {raw, nil}
    end
  end

  # The net weight printed beside the table, where the card has none.
  defp with_pack(raw, pack, unit) do
    if is_number(pack) and raw["quantity"] in [nil, ""],
      do: Map.put(raw, "quantity", "#{pack} #{unit}"),
      else: raw
  end

  @doc "Address of the picture on the Open Food Facts servers."
  def url(code, readings \\ @claims) do
    with %{"image" => image} <- readings[code] do
      digits = String.pad_leading(code, 13, "0")
      {a, rest} = String.split_at(digits, 3)
      {b, rest} = String.split_at(rest, 3)
      {c, d} = String.split_at(rest, 3)
      "https://images.openfoodfacts.org/images/products/#{a}/#{b}/#{c}/#{d}/#{image}"
    end
  end
end
