defmodule Dispensa.GenericNutrition do
  @moduledoc """
  Mean values for shared single-ingredient references, per 100 g edible portion.
  The public product retains its own ID, package, ingredients and label values.
  """

  alias Dispensa.Discovery.Screen
  alias Dispensa.FoodIdentity.{Simple, Table}

  @macros ~w(kcal protein carbs fat)
  @fields ~w(kcal protein carbs fat fiber)
  @field_names ~w(energia proteine carboidrati grassi fibre)

  defdelegate identity(food), to: Dispensa.FoodIdentity.Simple

  @doc """
  On a whole lemon with no panel, the recipes measure the juice after
  squeezing. Never turn the gross weight into usable stock or assume a yield.
  """
  def for_recipes(food) do
    if Enum.all?(@fields ++ ~w(sugars saturated salt omega3), &is_nil(food[&1])) do
      food |> edible_basis() |> apply_to()
    else
      apply_to(food)
    end
  end

  defp edible_basis(food) do
    # No label and no pack to reinterpret. 100 g here is a new reference
    # portion from the public table, never an assumed unit for a measurement.
    food =
      if is_nil(food["unit"]) and is_nil(food["pack"]) and
           Simple.produce?(Map.put(food, "unit", "g")) do
        Map.put(food, "unit", "g")
      else
        food
      end

    case identity(food) do
      :lemon ->
        separate_pack(food, "juice")

      key ->
        if Table.pulp?(key) and
             not ((food["name"] || "") =~
                    ~r/senza buccia|chicchi|polpa|a fette|a pezzi|tronchetto/iu),
           do: separate_pack(food, "pulp"),
           else: food
    end
  end

  defp separate_pack(food, basis) do
    food
    |> Map.put_new("sale_pack", food["pack"])
    |> Map.merge(%{"weight_basis" => basis, "pack" => nil})
  end

  @doc "Fills missing values of an incomplete primary panel and records their individual provenance."
  def apply_to(food) do
    with true <- Enum.any?(@macros, &is_nil(food[&1])),
         key when not is_nil(key) <- identity(food),
         profile =
           if(key == :lemon and food["weight_basis"] == "juice", do: :lemon_juice, else: key),
         nutrition = Table.nutrition(profile),
         %{label: label, url: source, density: density, values: values} = nutrition,
         values = per_unit(values, food["unit"], density),
         true <- compatible_panel?(food, values),
         missing =
           Enum.filter(Enum.zip(@fields, values), fn {field, _} -> is_nil(food[field]) end),
         fields = Enum.map(missing, &elem(&1, 0)),
         result =
           food |> Map.merge(Map.new(missing)) |> Map.put("generic_nutrition_fields", fields),
         true <- Screen.valid_macros?(result),
         true <- consistent_parts?(result) do
      names = for {field, name} <- Enum.zip(@fields, @field_names), field in fields, do: name

      basis =
        case {profile, food["unit"]} do
          {:lemon_juice, _} -> "100 g di succo spremuto"
          {_, "ml"} -> "100 ml"
          _ -> "100 g di parte edibile"
        end

      notes = [
        food["nutrition_note"],
        "Stima per #{basis} da «#{label}» per #{Enum.join(names, ", ")}.",
        trace_note(nutrition.trace, fields),
        if(food["unit"] == "ml", do: density_note(nutrition)),
        if("carbs" in fields and String.contains?(label, "USDA SR Legacy"),
          do: "Carboidrati disponibili stimati sottraendo le fibre dai carboidrati totali."
        ),
        if(food["nutrition_source"] not in [nil, "", source],
          do: "La stima proviene da #{source}."
        )
      ]

      Map.merge(result, %{
        "estimated" => true,
        "generic_nutrition_source" => source,
        "nutrition_source" =>
          if(food["nutrition_source"] in [nil, ""], do: source, else: food["nutrition_source"]),
        "nutrition_note" => notes |> Enum.reject(&(&1 in [nil, ""])) |> Enum.join(" ")
      })
    else
      _ -> food
    end
  end

  defp trace_note("", _), do: nil

  defp trace_note(trace, fields) do
    [field, note] = String.split(trace, ":", parts: 2)
    if field in fields, do: note
  end

  defp density_note(%{density: density, density_note: note}) do
    template =
      if note == "",
        do: "Densità dell’olio stimata a {density} g/ml (USAV).",
        else: note

    String.replace(template, "{density}", String.replace(to_string(density), ".", ","))
  end

  defp per_unit(values, "ml", density), do: Enum.map(values, &Float.round(&1 * density, 1))
  defp per_unit(values, "g", _), do: values

  # The normal energy check allows a fixed tolerance for low-energy foods.
  # Also check the partial label against this particular food before mixing
  # numbers. A mismatch leaves the whole draft for review.
  defp compatible_panel?(food, values) do
    Enum.all?(Enum.zip(@fields, values), fn {key, expected} ->
      actual = food[key]
      rounding = if key == "kcal", do: 5, else: 1

      is_nil(actual) or
        (is_number(actual) and actual >= 0 and
           abs(actual - expected) <= max(rounding, expected * 0.25))
    end)
  end

  defp consistent_parts?(food) do
    Enum.all?([{"sugars", "carbs"}, {"saturated", "fat"}], fn {part, total} ->
      is_nil(food[part]) or
        (is_number(food[part]) and food[part] >= 0 and food[part] <= food[total])
    end)
  end
end
