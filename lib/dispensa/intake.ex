defmodule Dispensa.Intake do
  @moduledoc """
  Supplementary nutrients per 100 g/ml, in the units used by the catalogue.
  Values cover only reported amounts. Counts refer to distinct foods in
  the combined ingredient list, not to the percentage of grams consumed.
  """
  @doc "An unknown total stays nil. A measured zero is a known value."
  def totals(foods, items, fields \\ Dispensa.Nutrients.keys()) do
    portions = for {id, q} <- items, q > 0, do: {Map.fetch!(foods, id), q / 100}
    count = length(portions)

    Map.new(fields, fn key ->
      values =
        for {food, factor} <- portions, n = food[key], is_number(n) and n >= 0, do: n * factor

      {key, %{value: if(values != [], do: Enum.sum(values)), known: length(values), total: count}}
    end)
  end
end
