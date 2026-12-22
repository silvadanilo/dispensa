defmodule Dispensa.Portions do
  @moduledoc """
  Candidate servings of a recipe, not substitutions. Each candidate
  keeps its ingredients. Portions are evaluated after rounding against
  the label, pantry and preferences. The base serving remains available.
  """
  # Units used in the original recipes (one wrap, one bar, one burger).
  @unit %{
    "barretta" => 55,
    "piadina" => 100,
    "burger" => 110,
    "burger-melanzane" => 100,
    "es-720154" => 50,
    "kr-gallette-di-riso-integrale-al-cioccolato-fondente-90-g" => 18
  }

  def ratio(%{"set" => true, "kcal" => kcal, "protein" => protein}), do: ratio(kcal, protein)
  def ratio(_), do: nil
  def ratio(kcal, protein), do: {kcal / 2400, protein / kcal}

  def options(%{"pizza" => true} = r, _, _), do: [r["items"]]
  def options(r, _, nil), do: [r["items"]]

  def options(r, foods, {ratio, protein_per_kcal}) do
    # Stay close to a useful serving, including for very high or low
    # manual targets. Don't scale an earlier day's scaled quantities.
    centre = min(max(ratio, 0.6), 1.85)
    # Keep the coating, liquid or binder in proportion to the base.
    adjustments =
      if r["template"] in ~w(porridge biscotti french-toast pasta-pesto) do
        [%{}]
      else
        [%{}, balance(r["items"], foods, protein_per_kcal)]
      end

    adjusted =
      for offset <- [-0.15, 0.0, 0.15], weights <- adjustments do
        scale = min(max(centre + offset, 0.55), 1.9)

        Map.new(r["items"], fn {id, q} ->
          factor = scale * Map.get(weights, id, 1)
          grams = amount(id, q * min(max(factor, 0.4), 2), foods[id]["pack"])
          # Keep the new assembly recipes close to their culinary proportions.
          if r["template"] do
            {id, min(max(grams, ceil(q * 0.7)), floor(q * 1.3))}
          else
            {id, grams}
          end
        end)
      end

    Enum.uniq([r["items"] | adjusted])
  end

  # A single scale cannot change the protein/energy ratio. Offer a second
  # mix by transferring energy between ingredients in proportion to how
  # different their protein densities are from the whole dish. The weighted
  # deviations sum to zero. Clamp before rounding to keep the recipe viable.
  defp balance(items, foods, target) do
    parts =
      for {id, q} <- items,
          food = foods[id],
          energy = food["kcal"],
          energy > 0,
          do: {id, energy * q, food["protein"] / energy}

    total = Enum.sum(for {_, energy, _} <- parts, do: energy)
    mean = Enum.sum(for {_, energy, density} <- parts, do: energy * density) / max(total, 1)
    variance = Enum.sum(for {_, energy, density} <- parts, do: energy * (density - mean) ** 2)

    if variance > 0.000001 do
      slope = (target - mean) * total / variance

      for {id, _, density} <- parts, into: %{} do
        {id, min(max(1 + slope * (density - mean), 0.5), 1.5)}
      end
    else
      %{}
    end
  end

  defp amount(id, raw, pack) do
    unit = @unit[id]

    cond do
      unit ->
        max(1, round(raw / unit)) * unit

      # A half or whole pack may be more convenient than a few grams off.
      is_number(pack) and pack > 0 and abs(raw - pack) <= 0.06 * pack ->
        pack

      is_number(pack) and pack > 0 and abs(raw - pack / 2) <= 0.03 * pack ->
        pack / 2

      raw >= 100 ->
        round(raw / 10) * 10

      raw >= 20 ->
        round(raw / 5) * 5

      true ->
        max(1, round(raw))
    end
  end
end
