defmodule Dispensa.Substitutions do
  @moduledoc """
  Which changes of an ingredient are new substitutions, and what the approved
  recipes (`Dispensa.Corpus`) say of them. Another brand of the same form is not
  one. Neither is a plate composed piece by piece: its foods are chosen by how
  well they go together, and nothing is taken out of a written dish.

  Two places swap on their own and ask for proof:

  * a technique adapted to the pantry that puts a form of tofu in the place of
    another food (`technique/4`). The written variants of
    `Dispensa.DynamicRecipes.Pantry` are dishes of their own, with their doses,
    and the other alternatives are those reviewed by hand before this rule;
  * the swap that `Dispensa.Swaps` suggests unasked, for any change of form in a
    whole dish (`in_dish/6`).

  Where the person looks for another product, a tofu without proof stays among
  the choices, to try, with `Dispensa.Corpus.reason/0` beside it (`note/6`).
  """
  alias Dispensa.{Bands, Corpus, Ideas, Kitchen, Schemes, Sweets}
  alias Dispensa.DynamicRecipes.{Pantry, Templates}

  @tofu_roles ~w(silken tofu herb_tofu smoked_tofu ready_tofu)a
  # They season or bind: alone they say nothing about a dish.
  @neutral ~w(oil lemon yeast maple soy_sauce soffritto)a
  # The dishes where the swapped food is blended into a cream.
  @blended ~w(crema-cacao crema-fondente pasta-tofu crema-legumi frullato frullato-avena)
  # What gives a technique its character. Elsewhere every other food does.
  @character %{
    "crema-cacao" => [:cocoa],
    "crema-fondente" => [:chocolate],
    "pasta-tofu" => [:pasta],
    "piadina" => [:wrap],
    "insalata-cereali" => [:grain, :quinoa_mix],
    "patate-tofu" => [:potatoes]
  }
  @light ~w(breakfast snack)
  # Eaten between meals, and savoury all the same.
  @savoury_light ~w(crema-legumi tartine tofu-strapazzato spuntino-croccante)

  @doc "Whether an alternative role of a technique needs proof."
  def guarded?(role), do: role in @tofu_roles

  @doc """
  What the corpus says of the `parts` of a technique where `swapped` names the
  roles that took the place of another: `{product id, answer}` for each of them.
  `parts` are `%{id, role}`.
  """
  def technique(template, parts, swapped, context) do
    wanted = @character[template.id]

    for part <- parts, part.role in swapped do
      with_forms =
        for other <- parts,
            other.role != part.role,
            other.role not in @neutral,
            is_nil(wanted) or other.role in wanted,
            do: form(context.foods[other.id])

      result =
        Corpus.check(
          %{
            with: with_forms,
            taste: taste(template.id, template.slots),
            blended: template.id in @blended
          },
          form(context.foods[part.id]),
          context[:corpus]
        )

      {part.id, result}
    end
  end

  @doc "Whether all the answers of `technique/4` confirm."
  def confirmed?(results), do: Enum.all?(results, fn {_, r} -> r.status == :confirmed end)

  @doc "What stays written with a dish of the swaps that were proven."
  def proof(results) do
    for {id, r} <- results do
      r
      |> Map.take(~w(containing pertinent confirming sources version)a)
      |> Map.new(fn {key, value} -> {Atom.to_string(key), value} end)
      |> Map.put("id", id)
    end
  end

  @doc """
  Whether a saved recipe of a technique can still be proposed as new: each swap
  in it has its proof today. A vote is no proof. The saved recipe stays as it is.
  """
  def still_proven?(recipe, foods, corpus \\ nil)

  def still_proven?(%{"template" => id, "items" => items}, foods, corpus) do
    case Pantry.technique(id) do
      nil ->
        true

      template ->
        parts =
          for {food_id, _} <- items,
              food = foods[food_id],
              do: %{id: food_id, role: role(template, food)}

        swapped = for %{role: role} <- parts, Pantry.swapped?(template, role), do: role
        context = %{foods: foods, corpus: corpus}
        confirmed?(technique(template, parts, swapped, context))
    end
  end

  def still_proven?(_, _, _), do: true

  # The role a product takes in this technique, as the pantry reads it: its own
  # ones first, then the alternatives, each with the products it accepts.
  defp role(template, food) do
    info = Bands.info(food)

    Enum.find(Pantry.roles(template), info.role, fn role ->
      Enum.any?(info.roles, fn {other, label} ->
        other == role and Templates.accepts?(template.id, role, label)
      end)
    end)
  end

  @doc """
  What the corpus says of `new` in the place of `old` in a dish eaten at `slot`,
  or nil when this is no new substitution: the same form, or no written dish.
  """
  def in_dish(recipe, items, old, new, foods, slot, corpus \\ nil) do
    with true <- dish?(recipe),
         %{} = before <- foods[old],
         %{} = food <- foods[new],
         false <- form(before) == form(food) do
      source = source(recipe)

      with_forms =
        for {id, _} <- items,
            id != old,
            other = foods[id],
            Bands.info(other).role not in @neutral,
            do: form(other)

      Corpus.check(
        %{
          with: with_forms,
          taste: (source && source.taste) || taste_of(recipe, items, foods, slot),
          # The new food is used as the one it replaces was.
          blended:
            if(source,
              do: MapSet.member?(source.blended, form(before)),
              else: recipe["template"] in @blended
            )
        },
        form(food),
        corpus
      )
    else
      _ -> nil
    end
  end

  @doc "«abbinamento da verificare» for a tofu without proof in a dish, else nil."
  def note(recipe, items, old, new, foods, slot) do
    with %{} = food <- foods[new],
         true <- guarded?(Bands.info(food).role),
         %{status: status, reason: reason} <- in_dish(recipe, items, old, new, foods, slot),
         true <- status != :confirmed do
      reason
    else
      _ -> nil
    end
  end

  # A dish somebody wrote: a recipe, an idea of the book, a technique, an
  # invention. Composed plates, dishes by function and breakfasts are pieces.
  defp dish?(%{"composed" => true}), do: false

  defp dish?(%{"id" => id} = recipe) do
    (Ideas.idea?(recipe) and not Schemes.scheme?(recipe["template"])) or
      String.starts_with?(id, "auto-") or recipe["invented"] == true or
      is_map_key(Kitchen.catalog("recipes"), id)
  end

  defp dish?(_), do: false

  # What the corpus read of this very dish, when it is one of its sources.
  defp source(recipe) do
    cond do
      Ideas.idea?(recipe) ->
        Corpus.dish("ideas:#{recipe["template"]}")

      is_map_key(Kitchen.catalog("recipes"), recipe["id"]) ->
        Corpus.dish("recipes:#{recipe["id"]}")

      true ->
        nil
    end
  end

  # A dish the corpus never read: its technique says, else its foods.
  defp taste_of(recipe, items, foods, slot) do
    template = Pantry.technique(recipe["template"])

    cond do
      template -> taste(template.id, template.slots)
      slot not in @light -> :savoury
      Sweets.sweet?(recipe, items, foods) -> :sweet
      true -> :savoury
    end
  end

  defp form(food), do: Corpus.form(food)

  defp taste(id, slots) do
    if id in @savoury_light or Enum.any?(slots, &(&1 not in @light)),
      do: :savoury,
      else: :sweet
  end
end
