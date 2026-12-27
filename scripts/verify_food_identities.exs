# MIX_ENV=test mix run --no-start scripts/verify_food_identities.exs
# The bundled catalogue only. No account, database, network or file writes.
defmodule Dispensa.FoodIdentityAudit do
  alias Dispensa.{Bands, Equivalents, FoodIdentity, GenericNutrition, Kitchen, MenuForms}
  alias Dispensa.DynamicRecipes.Ingredients

  def run do
    foods = Kitchen.catalog("catalog")
    index = Bands.index(foods)
    grouped = by_id(foods)

    for {id, food} <- foods do
      info = Map.fetch!(index, id)
      roles = Map.get(grouped, id, [])

      # A display band or a role on a manual card is not permission to use it.
      expected = if info.eligible, do: Enum.sort(info.roles), else: []
      check!(roles == expected, id, "ruoli del menù diversi dall’indice")
      check!(info.eligible == (Ingredients.eligible?(food) and roles != []), id, "idoneità")

      check!(
        roles == [] or (food["manual_only"] != true and is_nil(food["duplicate_of"])),
        id,
        "scheda esclusa proposta"
      )

      if fields = food["generic_nutrition_fields"] do
        check!(
          is_list(fields) and fields != [] and fields -- ~w(kcal protein carbs fat fiber) == [],
          id,
          "campi stimati"
        )

        check!(
          food["estimated"] == true and not is_nil(GenericNutrition.identity(food)),
          id,
          "stima senza identità"
        )

        source = food["generic_nutrition_source"]
        check!(is_binary(source) and String.starts_with?(source, "https://"), id, "fonte assente")
      end

      if info.role do
        check!(
          info.identity == FoodIdentity.key(info.role, info.label, food),
          id,
          "identità nell’indice"
        )
      end

      for {role, label} <- info.roles do
        {^role, kind} = FoodIdentity.key(role, label, food)

        check!(
          Equivalents.variant(role, label, food) ==
            {role, food["unit"], food["weight_basis"], kind},
          id,
          "variante"
        )
      end
    end

    trials =
      for {id, food} <- foods, roles = FoodIdentity.roles(food) do
        if index[id].eligible, do: simulate(food, roles), else: {id, "originale non idoneo"}
      end

    skipped = Enum.reject(trials, &(&1 == :ok))
    variants = Enum.sum(for {_, info} <- index, do: length(info.roles))

    IO.puts(
      "Schede #{map_size(foods)}, idonee #{map_size(grouped)}, varianti controllate #{variants}"
    )

    IO.puts(
      "Prove di cambio marca #{length(trials) - length(skipped)}, non applicabili #{length(skipped)}"
    )

    for {id, reason} <- Enum.sort(skipped), do: IO.puts("  #{id} — #{reason}")
    IO.puts("Nessuna violazione")
  end

  defp by_id(foods) do
    for {role, list} <- Ingredients.group(foods, %{}, true), {f, label} <- list do
      {f["id"], {role, label}}
    end
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Map.new(fn {id, roles} -> {id, Enum.sort(roles)} end)
  end

  # Without a transcribed ingredient list, a verdict valid only for one
  # barcode cannot follow a hypothetical brand. Never invent that evidence.
  defp simulate(%{"ingredients" => "", "evidence" => evidence} = f, _)
       when evidence in ["single", "spesaveg"],
       do: {f["id"], "idoneità legata al codice di origine"}

  defp simulate(food, roles) do
    id = food["id"]
    new_id = "audit-" <> id

    copy =
      food
      |> Map.drop(~w(roles menu_form barcode))
      |> Map.merge(%{
        "id" => new_id,
        "brand" => "Marca prova",
        "name" => "Marca prova " <> FoodIdentity.name(food),
        "source" => "https://example.org/" <> URI.encode(id),
        "store" => "Negozio prova"
      })
      |> MenuForms.discovered()

    check!(by_id(%{new_id => copy})[new_id] == Enum.sort(roles), id, "ruoli dopo il cambio marca")

    for {role, label} <- roles do
      check!(
        Equivalents.variant(role, label, food) == Equivalents.variant(role, label, copy),
        id,
        "variante dopo il cambio marca"
      )
    end

    :ok
  end

  defp check!(true, _, _), do: :ok
  defp check!(false, id, message), do: raise("#{id} — #{message}")
end

Dispensa.FoodIdentityAudit.run()
