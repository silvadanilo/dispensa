defmodule Dispensa.Nutrients do
  @moduledoc """
  Optional label values per 100 g/ml. Missing, bounded and implausible
  measurements stay unknown. Keep a declared zero distinct from a missing field.
  """
  # key, Italian name, display/storage unit, OFF stem, data-entry ceiling
  # The ceilings catch obvious unit mistakes and are NOT intake limits.
  @definitions [
    {"salt", "Sale", "g", "salt", 100},
    {"fiber", "Fibre", "g", "fiber", 100},
    {"saturated", "Grassi saturi", "g", "saturated-fat", 100},
    {"sugars", "Zuccheri", "g", "sugars", 100},
    {"calcium", "Calcio", "mg", "calcium", 5_000},
    {"iron", "Ferro", "mg", "iron", 200},
    {"zinc", "Zinco", "mg", "zinc", 200},
    {"iodine", "Iodio", "µg", "iodine", 100_000},
    {"omega3", "Omega-3", "g", "omega-3-fat", 100},
    {"b12", "Vitamina B12", "µg", "vitamin-b12", 1_000},
    {"vitamin_d", "Vitamina D", "µg", "vitamin-d", 1_000}
  ]
  @fields Enum.map(@definitions, fn {key, name, unit, _, _} -> {key, name, unit} end)
  @keys Enum.map(@definitions, &elem(&1, 0))

  def fields, do: @fields
  def keys, do: @keys

  def format(n) when is_number(n) and n == round(n), do: Integer.to_string(round(n))
  def format(n) when is_number(n) and n > 0 and n < 0.001, do: "<0,001"

  def format(n) when is_float(n) do
    n |> Float.round(3) |> Float.to_string() |> String.replace(".", ",")
  end

  def format(_), do: "—"

  # OFF's *_100g values are normalized to grams even when the contributor
  # entered mg, µg or per-serving amounts. Never scale from the *_unit field.
  # https://openfoodfacts.github.io/documentation/docs/Product-Opener/schemas/schemas/product_nutrition/
  def from_off(product) do
    data = product["nutriments"]
    flags = List.wrap(product["data_quality_errors_tags"])

    if is_map(data) do
      for {key, _, unit, stem, max} <- @definitions,
          not Enum.any?(flags, fn f -> is_binary(f) and String.contains?(f, stem) end),
          data[stem <> "_modifier"] in [nil, "", "="],
          key != "salt" or data["sodium_modifier"] not in ["<", ">", "≤", "≥"],
          n = parse(data[stem <> "_100g"]),
          is_number(n) and n >= 0 and n <= 100,
          scaled = n * multiplier(unit),
          scaled <= max,
          within_parent?(key, scaled, data),
          into: %{},
          do: {key, scaled}
    else
      %{}
    end
  end

  defp multiplier("g"), do: 1
  defp multiplier("mg"), do: 1000
  defp multiplier("µg"), do: 1_000_000

  defp within_parent?(k, n, data) when k in ~w(omega3 saturated sugars) do
    parent = if k == "sugars", do: "carbohydrates_100g", else: "fat_100g"
    limit = parse(data[parent])
    is_number(limit) and n <= limit + 0.01
  end

  defp within_parent?(_, _, _), do: true

  defp parse(n) when is_number(n), do: n

  defp parse(s) when is_binary(s) do
    case Float.parse(String.replace(String.trim(s), ",", ".")) do
      {n, ""} -> n
      _ -> nil
    end
  end

  defp parse(_), do: nil

  def personal(params) do
    # Keep the optional data explicit. A value from a previous lookup
    # may have been cleared or changed by the owner before confirmation.
    for {key, _, _, _, max} <- @definitions, params[key] not in [nil, ""], into: %{} do
      n = parse(params[key])
      {key, if(is_number(n) and n >= 0 and n <= max, do: n)}
    end
  end
end
