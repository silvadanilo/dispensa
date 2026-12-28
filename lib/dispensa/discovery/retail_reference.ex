defmodule Dispensa.Discovery.RetailReference do
  @moduledoc """
  Attach a generic table only to an already admitted retail observation
  lacking every nutrient. Recompute the identity and basis on reload.
  """
  alias Dispensa.Discovery.{ArchiveChoices, RetailBrew, RetailFresh, RetailPasta, RetailSpice}

  @fresh Path.expand("../../../priv/products/fresco.json", __DIR__)
  @catalog Path.expand("../../../priv/catalog.json", __DIR__)
  @external_resource @fresh
  @external_resource @catalog
  @nutrients ~w(kcal protein carbs fat fiber sugars saturated salt)
  # An import from a cold VM need not have loaded the recipe modules yet.
  @roles Map.new(
           ~w(fruit fresh_vegetable raw_vegetable salad potatoes avocado raw_chestnuts soffritto citrus_pulp)a,
           &{Atom.to_string(&1), &1}
         )
  @templates for path <- [@fresh, @catalog],
                 food <- Jason.decode!(File.read!(path)),
                 food["brand"] == "Generico" and food["estimated"] == true and
                   food["unit"] == "g",
                 path == @fresh or food["id"] == "pasta",
                 into: %{},
                 do: {food["id"], Map.take(food, ["roles" | @nutrients])}

  def estimate(%{"nutrition_issue" => "missing_table", "unit" => "g"} = row) do
    with true <- eligible?(row) and row["manual_only"] != true,
         true <- row["nutrition_basis"] in [nil, "100g"] and row["weight_basis"] in [nil, "net"],
         true <- Enum.all?(@nutrients, &is_nil(row[&1])),
         {id, form, basis} <- match(row) do
      attach(row, id, form, basis)
    else
      _ -> row
    end
  end

  def estimate(row), do: row

  # The second pass can use the same descriptions with a measured panel.
  # Its original quantities and source always take precedence.
  def declared(row) do
    if eligible?(row) and is_nil(row["nutrition_issue"]) and
         row["unit"] in ["g", "ml"] and row["nutrition_basis"] in [nil, "100" <> row["unit"]] and
         row["weight_basis"] in [nil, "net", "edible"] and
         Dispensa.Discovery.Screen.valid_macros?(row) do
      Dispensa.Discovery.RetailDry.identify(row) ||
        Dispensa.Discovery.RetailOil.identify(row) ||
        if row["unit_inferred"] != true do
          Dispensa.Discovery.RetailFrozen.identify(row) ||
            plain_food(row)
        end
    end
  end

  defp plain_food(%{"unit" => "g"} = row) do
    with {id, form, _} when is_map_key(@templates, id) <- match(row),
         template = @templates[id],
         true <-
           Enum.all?(~w(kcal carbs protein fat), fn k ->
             abs(row[k] - template[k]) <=
               max(if(k == "kcal", do: 10, else: 1), template[k] * 0.35)
           end) do
      form
    else
      _ -> nil
    end
  end

  defp plain_food(_), do: nil

  # The original sale weight includes shells. Revalidate the denomination
  # against the as-sold observation, keeping the serving weight edible.
  def form(
        %{
          "public_label" => true,
          "retail_declared" => true,
          "staple_type" => "whole_nuts",
          "weight_basis" => "edible",
          "pack" => nil
        } = f
      ) do
    row = Map.drop(f, ~w(manual_only staple_type weight_basis))

    case declared(row) do
      {:nuts, _} = form -> form
      _ -> nil
    end
  end

  def form(%{"public_label" => true, "retail_declared" => true} = f),
    do: declared(Map.delete(f, "manual_only"))

  def form(%{"public_label" => true, "estimated" => true, "retail_reference" => "simple"} = f) do
    if eligible?(f), do: Dispensa.GenericNutrition.retail_role(f)
  end

  def form(%{"public_label" => true, "estimated" => true, "retail_reference" => id} = f) do
    with true <- eligible?(f) and is_nil(f["nutrition_issue"]),
         row <- as_sold(f),
         {^id, form, basis} <- match(row),
         expected <- attach(row, id, form, basis),
         true <-
           Enum.all?(
             @nutrients ++ ~w(nutrition_source weight_basis unit pack prepared_brew),
             &(expected[&1] == f[&1])
           ) do
      form
    else
      _ -> nil
    end
  end

  def form(_), do: nil

  # Compare earlier, measured tables against the actual listing, before
  # any conversion of a dry pack into an estimated serving.
  def as_sold(%{"retail_reference" => "simple"} = f) do
    row =
      Map.drop(
        f,
        f["generic_nutrition_fields"] ++
          ~w(weight_basis generic_nutrition_fields generic_nutrition_source retail_reference)
      )

    if f["sale_pack"], do: Map.put(row, "pack", f["sale_pack"]), else: row
  end

  def as_sold(f) do
    row = Map.drop(f, @nutrients ++ ~w(weight_basis prepared_brew))

    case f do
      %{"as_sold_nutrition" => %{"unit" => "g"} = dry} ->
        Map.merge(row, Map.take(dry, ~w(unit pack)))

      %{"weight_basis" => "edible"} ->
        Map.put(row, "pack", f["sale_pack"])

      _ ->
        row
    end
  end

  def eligible?(row) do
    row["personal"] != true and row["receipt_confirmation"] != true and
      not match?("my-" <> _, row["id"]) and is_nil(row["duplicate_of"]) and
      is_nil(row["drained_g"]) and is_nil(row["staple_type"]) and row["retail_hold"] != true and
      row["ingredients_checked"] != false and row["nutrition_checked"] != false and
      row["sales_name_conflict"] != true and row["vegan"] != false and
      row["verdict"] not in ["review", "blocked"] and
      Enum.all?(
        ~w(name brand ingredients sales_name category retail_category allergens),
        &is_binary(row[&1] || "")
      )
  end

  defp match(row) do
    cond do
      id = RetailFresh.identify(row) ->
        [[role, label]] = @templates[id]["roles"]

        form =
          if row["requires_cooking"] == true or
               Dispensa.DynamicRecipes.Ingredients.cooking_label?(row) do
            if role == "fresh_vegetable", do: {:cook_veg, label}
          else
            {Map.fetch!(@roles, role), label}
          end

        if form, do: {id, form, "edible"}

      form = RetailPasta.identify(row) ->
        {"pasta", form, "net"}

      spice = RetailSpice.identify(row) ->
        reference(spice, "net")

      brew = RetailBrew.identify(row) ->
        reference(brew, "prepared")

      true ->
        nil
    end
  end

  defp reference({id, role, label}, basis), do: {id, {role, label}, basis}

  defp attach(row, id, form, basis) do
    {values, source} =
      case @templates[id] do
        nil ->
          ref = Map.fetch!(ArchiveChoices.references(), id)
          {ref["values"], ref["url"]}

        ref ->
          {Map.take(ref, @nutrients), id}
      end

    row
    |> Map.merge(values)
    |> Map.merge(%{
      "nutrition_source" => source,
      "retail_reference" => id,
      "nutrition_issue" => nil,
      "estimated" => true,
      "weight_basis" => basis
    })
    |> measure(form, basis)
  end

  defp measure(f, _, "edible") do
    Map.merge(f, %{
      "sale_pack" => f["pack"],
      "pack" => nil,
      "nutrition_note" =>
        "Tabella assente. Stima generica Dispensa per 100 g di parte edibile cruda. Resa da verificare."
    })
  end

  defp measure(f, {role, label}, "prepared") do
    f
    |> Map.drop(~w(unit_inferred nutrition_basis))
    |> Map.merge(%{
      "as_sold_nutrition" => Map.take(f, ~w(pack unit)),
      "pack" => nil,
      "unit" => "ml",
      "prepared_brew" => Atom.to_string(role),
      "nutrition_note" =>
        "Tabella assente. Stima USDA per #{label} senza aggiunte (100 g ≈ 100 ml). Misura i ml della bevanda filtrata. Resa della confezione sconosciuta."
    })
  end

  defp measure(f, {_, label}, "net") do
    source = if f["retail_reference"] == "pasta", do: "Dispensa", else: "USDA"

    Map.put(
      f,
      "nutrition_note",
      "Tabella assente. Stima generica #{source} per 100 g di prodotto secco (#{label})."
    )
  end
end
