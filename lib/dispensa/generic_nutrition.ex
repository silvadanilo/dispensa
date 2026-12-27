defmodule Dispensa.GenericNutrition do
  @moduledoc """
  Mean values for shared single-ingredient references, per 100 g edible portion.
  The public product retains its own ID, package, ingredients and label values.
  """

  alias Dispensa.Discovery.Screen
  alias Dispensa.FoodIdentity.{Simple, Table}

  @crea "https://www.alimentinutrizione.it/tabelle-nutrizionali/"
  @macros ~w(kcal protein carbs fat)
  @fields ~w(kcal protein carbs fat fiber)
  @field_names ~w(energia proteine carboidrati grassi fibre)

  # Sources checked 27–28 December 2026. CREA lists fennel lipids as traces.
  @profiles %{
    lemon: {"Limoni freschi · CREA", @crea <> "008030", [16, 0.6, 2.5, 0, 1.9]},
    lemon_juice: {"Succo di limone · CREA", @crea <> "008040", [10, 0.2, 2.5, 0, 0]},
    peppers: {"Peperoni crudi · CREA", @crea <> "005600", [26, 0.9, 4.2, 0.3, 1.9]},
    fennel: {"Finocchi crudi · CREA", @crea <> "005320", [15, 1.2, 1.5, 0, 2.2]},
    fresh_rosemary: {"Rosmarino fresco · CREA", @crea <> "006850", [110, 1.4, 13.5, 4.4, 7]},
    dried_rosemary:
      {"Rosmarino essiccato · Czech Food Composition Database",
       "https://www.nutridatabaze.cz/en/food/?id=1066", [322, 5.7, 30.6, 11.6, 36.6]},
    white_sugar:
      {"Zucchero bianco semolato · USDA SR28, n. 19335",
       "https://www.ars.usda.gov/ARSUserFiles/80400535/Data/SR/SR28/reports/sr28fg19.pdf#page=736",
       [387, 0, 99.98, 0, 0]},
    olive_oil: {"Olio di oliva · CREA", @crea <> "009200", [899, 0, 0, 99.9, 0]},
    extra_virgin_olive_oil:
      {"Olio extravergine di oliva · CREA", @crea <> "009210", [899, 0, 0, 99.9, 0]}
  }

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
         {label, source, values} = @profiles[profile] || Table.nutrition(profile),
         density = Table.density(key) || 0.915,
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
        if(profile == :lemon_juice and "fiber" in fields,
          do: "Fibre in tracce, arrotondate a 0 g."
        ),
        if(key == :fennel and "fat" in fields, do: "Grassi in tracce, arrotondati a 0 g."),
        if(food["unit"] == "ml", do: density_note(density)),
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

  # Density at 20 °C: https://pubchem.ncbi.nlm.nih.gov/compound/Olive-Oil#section=Density
  defp density_note(0.915),
    do: "Densità media dell’olio stimata a 0,915 g/ml (PubChem, Olive Oil)."

  defp density_note(density),
    do: "Densità dell’olio stimata a #{String.replace(to_string(density), ".", ",")} g/ml (USAV)."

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
