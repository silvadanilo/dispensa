defmodule Dispensa.Novelty do
  @moduledoc """
  How much of a week is new for its kitchen, in `body["novelty"]`: "none", "few" or
  "usual". It is not the variety of the plan, which is how much the dishes of one
  week differ from each other: a week can be varied with dishes all well known.

  Without a choice nothing is measured and the menus are those of always. Only the
  person asks for more, or for less.

  The distance is the one of `Dispensa.Habits`: a dish is familiar when a liked one
  has the same form and the same main food, a variant when one of them changes, and a
  discovery beyond that. A kitchen without votes or diary has no distance, and no
  quota. When nothing suits, the quota is given up.
  """
  alias Dispensa.Habits

  # Familiar, variants, discoveries.
  @shares %{"none" => {1.0, 0.0, 0.0}, "few" => {0.8, 0.15, 0.05}, "usual" => {0.6, 0.3, 0.1}}
  @main ~w(lunch dinner)

  def levels, do: ~w(none few usual)
  def get(body), do: if(is_map_key(@shares, body["novelty"]), do: body["novelty"])

  def put(body, level) when is_map_key(@shares, level), do: Map.put(body, "novelty", level)
  def put(body, _), do: Map.delete(body, "novelty")

  @doc "The shares of a level: familiar dishes, variants, discoveries."
  def shares(level), do: @shares[level]

  @doc """
  What `class/5` needs to tell how far a dish is, or nil when this kitchen made no choice or
  nobody knows yet what it likes.
  """
  def prepare(body, recipes, foods, %Date{} = day) do
    if level = get(body) do
      known =
        for slot <- ~w(breakfast dinner), do: index(Habits.build(body, recipes, foods, slot, day))

      [light, main] = known
      if light || main, do: %{level: level, light: light, main: main}
    end
  end

  # Every food of a liked dish is among the seen ones: what is new beside does not
  # depend on which one is the nearest, and three lookups are enough.
  defp index(%{liked: []}), do: nil

  defp index(%{liked: liked, seen: seen}) do
    traits = Enum.map(liked, & &1.traits)

    %{
      seen: seen,
      forms: MapSet.new(traits, & &1.form),
      cores: MapSet.new(traits, & &1.core),
      pairs: MapSet.new(traits, &{&1.form, &1.core}),
      sets: MapSet.new(traits, &Habits.foods/1),
      made: MapSet.new(traits, &{&1.form, Habits.foods(&1)})
    }
  end

  @doc "`:familiar`, `:variant` or `:discovery`, or nil when nobody can tell."
  def class(novelty, recipe, items, foods, slot) do
    known = if slot in @main, do: novelty.main, else: novelty.light

    if known do
      traits = Habits.traits(recipe, items, foods, slot)
      class(known, traits.form, traits.core, traits.beside)
    end
  end

  @doc "The same for a plate already told as form, main food and the ones beside."
  def class(nil, _, _, _), do: nil
  def class(_, _, nil, _), do: nil

  def class(known, form, core, beside) do
    new = Enum.count(beside, &(&1 not in known.seen))

    case {far(known, form, core, beside), new} do
      {0, few} when few < 2 -> :familiar
      {1, 0} -> :variant
      _ -> :discovery
    end
  end

  defp far(known, form, core, beside) do
    if {form, core} in known.pairs do
      0
    else
      all = Enum.into(beside, MapSet.new([core]))

      cond do
        {form, all} in known.made -> 0
        form in known.forms or core in known.cores or all in known.sets -> 1
        true -> 2
      end
    end
  end
end
