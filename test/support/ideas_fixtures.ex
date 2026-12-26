defmodule Dispensa.IdeasFixtures do
  @moduledoc "Shared synthetic kitchens and idea generation for the recipe tests."
  alias Dispensa.{Ideas, Kitchen, Kitchens}

  @today ~D[2027-01-11]
  @shops ~w(Esselunga KoRo Lidl Tigros)

  def catalog do
    %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
  end

  def body(changes \\ %{}) do
    Kitchen.initial()
    |> Kitchens.planned(%{"stores" => @shops}, @today, Kitchens.fields())
    |> Map.merge(changes)
  end

  def ideas(body, foods, opts \\ %{}) do
    {recipes, votes} = Ideas.candidates(body, foods, Map.merge(%{month: 1}, opts))
    {Map.new(recipes, fn {_, r} -> {r["template"], r} end), votes}
  end
end
