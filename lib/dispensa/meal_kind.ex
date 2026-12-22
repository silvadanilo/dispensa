defmodule Dispensa.MealKind do
  @moduledoc """
  Tell a complete lunch or dinner from a light one, and both from a snack.

  The thresholds describe the serving actually proposed. They are a product
  assumption used to rank proposals and to report coverage honestly, not a
  dietary recommendation: a light meal remains a valid proposal.
  """
  @kcal 400
  @protein 15

  def of(slot, %{kcal: kcal, protein: protein}) when slot in ~w(lunch dinner) do
    if kcal >= @kcal and protein >= @protein, do: :complete, else: :light
  end

  def of("breakfast", _), do: :breakfast
  def of("snack", _), do: :snack

  # Below these energies a composition is a taste, not the requested meal.
  # They only discard compositions: reviewed recipes keep their own doses.
  @floor %{"breakfast" => 200, "lunch" => 250, "dinner" => 250, "snack" => 90}

  def enough?(slot, %{kcal: kcal}), do: kcal >= @floor[slot]

  def thresholds, do: %{kcal: @kcal, protein: @protein}
end
