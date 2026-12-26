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
  alias Dispensa.{Bands, Corpus, Ideas, Kitchen, Schemes}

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
    "patate-tofu" => [:potatoes],
    "tempeh-contorno" => [:warm_potatoes, :quinoa_mix]
  }
  @light ~w(breakfast snack)

  @doc "Whether an alternative role of a technique needs proof."
  def guarded?(role), do: role in @tofu_roles

  @doc """
  What the corpus says of the `parts` of a technique where `swapped` names the
  roles that took the place of another: the first answer that does not confirm,
  or nil when all do. `parts` are `%{id, role}`.
  """
  def technique(template, parts, swapped, context) do
    wanted = @character[template.id]

    Enum.find_value(parts, fn part ->
      if part.role in swapped do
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
              taste: taste(template.slots),
              blended: template.id in @blended
            },
            form(context.foods[part.id]),
            context[:corpus]
          )

        if result.status != :confirmed, do: result
      end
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
      with_forms =
        for {id, _} <- items,
            id != old,
            other = foods[id],
            Bands.info(other).role not in @neutral,
            do: form(other)

      Corpus.check(
        %{
          with: with_forms,
          taste: taste([slot]),
          blended: recipe["template"] in @blended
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

  defp form(food), do: Bands.info(food).family

  defp taste(slots), do: if(Enum.any?(slots, &(&1 not in @light)), do: :savoury, else: :sweet)
end
