defmodule Dispensa.Discovery.ArchiveChoices do
  @moduledoc """
  Products of the archive that the owner chose to keep by hand, one barcode at
  a time, after reading the list of the excluded ones on 24/12/2026.

  His rules: water, salt, coffee, tea, jam, fruit and nuts always belong to the
  catalogue. Spices and fresh fruit may use the values of an official food
  table. Alcoholic drinks can be logged, but the app never suggests them.

  Every card is `manual_only`. A value that does not come from the package is
  marked `estimated`, with its table in `nutrition_source` and a sentence in
  `nutrition_note`. A choice is valid for one revision of the OFF card: a newer
  one has to be read again. An animal ingredient still excludes the product.
  """
  alias Dispensa.Barcode
  alias Dispensa.Discovery.ArchiveRecovery

  @path Path.expand("../../../priv/discovery/owner-choices-20261224.json", __DIR__)
  @external_resource @path
  @data @path |> File.read!() |> Jason.decode!()
  @choices @data["choices"]
  @references @data["references"]

  @nutrients %{
    "kcal" => "energy-kcal_100g",
    "protein" => "proteins_100g",
    "carbs" => "carbohydrates_100g",
    "fat" => "fat_100g",
    "fiber" => "fiber_100g",
    "salt" => "salt_100g",
    "sugars" => "sugars_100g",
    "saturated" => "saturated-fat_100g"
  }
  @macros ~w(kcal protein carbs fat)
  # The shelf of the pantry, where the name alone would mislead: a cup of coffee
  # has as few calories as a vegetable. Other kinds keep the usual reading.
  @shelves %{
    "C" => ~w(water brew soluble beer wine spirit drink zero_drink nut),
    "T" => ~w(salt spice sweetener declared jam),
    "V" => ~w(fruit)
  }
  @shelf for {band, kinds} <- @shelves, kind <- kinds, into: %{}, do: {kind, band}
  @fluid ~w(water brew beer wine spirit drink zero_drink)

  def choices, do: @choices
  def references, do: @references

  # Single-ingredient foods in the separately reviewed Italian snapshot.
  # Only these exact revisions lack the entire primary panel.
  @simple %{
    "2100024006694" => {1_774_919_357, "MANDORLE NATURALI SICILIANE", "crea:008540"},
    "4056489186373" => {1_750_332_109, "Mele Pinova", "crea:007120"},
    "8032774560345" => {1_774_919_315, "POMODORO PICCADILLY", "crea:006610"},
    "8053853450180" => {1_780_082_818, "POMODORO PICCADILLY", "crea:006610"},
    "8054036770170" => {1_781_897_016, "POMODORO PICCADILLY", "crea:006610"},
    "8057017680291" => {1_778_009_839, "Pomodoro piccadilly", "crea:006610"},
    "8058368010126" => {1_782_251_042, "POMODORO DATTERINO SGRAPPOLATO", "crea:006610"}
  }

  def estimate_reviewed(item, raw) do
    with {revision, panel, ref} <- @simple[item["code"]],
         true <-
           raw["last_modified_t"] == revision and raw["panels"] == [panel] and
             raw["ingredients_text"] == panel and raw["product_quantity_unit"] == "g",
         false <- Enum.any?(@macros, &is_number(raw["nutriments"][@nutrients[&1]])) do
      choice =
        case ref do
          "crea:008540" -> %{"kind" => "nut", "shell" => true}
          "crea:007120" -> %{"kind" => "fruit", "edible" => true}
          "crea:006610" -> %{"kind" => "fruit"}
        end

      case food(Map.put(choice, "reference", ref), item, raw) do
        {:ok, estimated, _} -> {:ok, estimated, %{strict: false}}
        _ -> {:error, [:missing_nutrition]}
      end
    else
      _ -> {:error, [:missing_nutrition]}
    end
  end

  @doc """
  `{:ok, food, rule}` for a chosen product, `:form` when only the refusal of its
  form (coffee, alcohol) was wrong and the ordinary reading has to decide, nil
  for every other card or revision.
  """
  def read(item, raw) do
    revision = raw["last_modified_t"]

    case @choices[item["code"]] do
      %{"revision" => ^revision, "kind" => "food"} -> :form
      %{"revision" => ^revision} = choice -> food(choice, item, raw)
      _ -> nil
    end
  end

  defp food(choice, item, raw) do
    label = Barcode.draft(raw, item["code"])
    # A list read on the package replaces those of OFF, otherwise all of them count.
    texts =
      if choice["ingredients"], do: [choice["ingredients"]], else: ArchiveRecovery.panels(raw)

    text = List.first(texts, "")
    name = choice["name"] || ArchiveRecovery.tidy(item["name"] || label["name"])
    {values, notes} = choice |> values(raw) |> unlisted_salt(choice, text)
    unit = unit(choice, label)

    evidence = evidence(text, raw)

    if name != "" and evidence != nil and Enum.all?(@macros, &is_number(values[&1])) and
         not Enum.any?(texts, &ArchiveRecovery.animal?/1) do
      food =
        values
        |> Map.merge(%{
          "name" => name,
          "brand" => choice["brand"] || item["brand"] || label["brand"] || "",
          "ingredients" => text,
          "evidence" => evidence,
          "unit" => unit,
          "pack" => pack(choice, label, unit),
          "estimated" => Map.has_key?(choice, "reference"),
          "nutrition_revision" => raw["last_modified_t"],
          "nutrition_note" => sentences(notes, choice, text)
        })
        |> copy(item, ~w(allergens traces))
        |> put_if("gluten", gluten(choice, item, label))
        |> put_if("band", @shelf[choice["kind"]])
        |> put_if("requires_cooking", choice["cook"])
        |> put_if("nutrition_source", @references[choice["reference"]]["url"])
        |> Map.reject(fn {key, value} -> key == "nutrition_note" and value == "" end)

      {:ok, food, String.to_atom("owner_" <> choice["kind"])}
    end
  end

  defp sentences(notes, choice, text) do
    Enum.join(notes ++ about(choice) ++ List.wrap(choice["note"]) ++ no_list(text), " ")
  end

  # The grams of a box of tea are not the millilitres of the cups.
  defp pack(%{"kind" => "brew"}, _, _), do: nil
  defp pack(%{"pack" => false}, _, _), do: nil
  # The pack weighs shells, peel and stones too, and their share is unknown.
  defp pack(%{"shell" => true}, _, _), do: nil
  defp pack(%{"edible" => true}, _, _), do: nil
  defp pack(_, label, unit), do: if(label["unit"] == unit, do: label["pack"])

  defp put_if(food, _, nil), do: food
  defp put_if(food, key, value), do: Map.put(food, key, value)

  defp copy(food, item, keys) do
    Enum.reduce(keys, food, fn key, acc ->
      if item[key] in [nil, ""], do: acc, else: Map.put(acc, key, item[key])
    end)
  end

  defp gluten(choice, item, label) do
    Enum.find([choice["gluten"], item["gluten"], label["gluten"]], &is_boolean/1)
  end

  # Without a list, the vegan declaration on the code is the least we ask for.
  defp evidence("", raw) do
    if "en:vegan" in List.wrap(raw["labels_tags"]), do: "label"
  end

  defp evidence(_, _), do: "ingredients"

  defp no_list(""),
    do: ["Lista degli ingredienti assente: controlla sulla confezione allergeni e ingredienti."]

  defp no_list(_), do: []

  ## Values

  # Mineral water and pure salt are known without a table.
  defp values(%{"kind" => "water"}, _), do: {zero(), []}
  defp values(%{"kind" => "salt"}, _), do: {Map.put(zero(), "salt", 100.0), []}

  # The alcohol gives most of the energy: when the label states only that, keep
  # it and say that the other figures come from the table.
  defp values(%{"reference" => id, "kcal" => kcal}, _) do
    ref = Map.fetch!(@references, id)

    {Map.put(ref["values"], "kcal", kcal),
     [
       "Calorie dell’etichetta. Gli altri valori mancano: sono una stima dalle tabelle #{ref["source"]} per «#{ref["label"]}»."
     ]}
  end

  defp values(%{"reference" => id}, _) do
    ref = Map.fetch!(@references, id)

    {ref["values"],
     ["Valori stimati dalle tabelle #{ref["source"]} per «#{ref["label"]}», non dall’etichetta."]}
  end

  defp values(%{"values" => values}, _),
    do: {values, ["Valori letti sulla foto dell’etichetta."]}

  defp values(choice, raw) do
    n = raw["nutriments"] || %{}

    values =
      for {key, off} <- @nutrients, value = number(n[off]), into: %{}, do: {key, value}

    {values |> Map.drop(List.wrap(choice["omit"])) |> drop_parts(), []}
  end

  # A pack of instant coffee with 14.5 g of salt repeats the figure of another
  # row. Where the list has no salt, a salty value stays unknown.
  @salted ~r/\b(?:sale|salat\w*|salt\w*|salz|sel|sal|sodio|salamoia)\b/iu
  defp unlisted_salt({%{"salt" => salt} = values, notes}, %{"kind" => kind}, text)
       when salt > 1 and kind not in ["salt", "photo"] do
    if text =~ @salted,
      do: {values, notes},
      else:
        {Map.delete(values, "salt"),
         notes ++ ["Il sale indicato da Open Food Facts non è credibile: resta sconosciuto."]}
  end

  defp unlisted_salt(read, _, _), do: read

  defp zero, do: Map.new(~w(kcal protein carbs fat salt), &{&1, 0.0})

  defp number(v) when is_number(v) and v >= 0, do: Float.round(v * 1.0, 2)
  defp number(_), do: nil

  # "Of which" cannot exceed its total: leave the detail unknown.
  defp drop_parts(values) do
    Enum.reduce([{"sugars", "carbs"}, {"saturated", "fat"}], values, fn {key, total}, acc ->
      if (acc[key] || 0) > (acc[total] || 0) + 0.05, do: Map.delete(acc, key), else: acc
    end)
  end

  defp unit(%{"unit" => unit}, _), do: unit
  defp unit(%{"kind" => kind}, _) when kind in @fluid, do: "ml"
  defp unit(_, _), do: "g"

  ## What the person has to know before logging it

  defp about(%{"kind" => "brew"}),
    do: [
      "I valori sono della bevanda pronta, senza zucchero né latte: registra i ml che bevi, non i grammi di polvere o di foglie."
    ]

  defp about(%{"kind" => "soluble"}), do: ["I valori sono della polvere, da pesare asciutta."]

  defp about(%{"kind" => "beer", "alcohol" => false}), do: []

  defp about(%{"kind" => "beer"}),
    do: ["Bevanda alcolica: puoi registrarla, l’app non la propone mai."]

  defp about(%{"kind" => kind}) when kind in ~w(wine spirit),
    do: [
      "Bevanda alcolica: puoi registrarla, l’app non la propone mai. Per chiarire vini e liquori si possono usare sostanze di origine animale, che l’etichetta non sempre riporta."
    ]

  defp about(%{"kind" => "sweetener", "unit" => "g"}),
    do: [
      "L’eritritolo compare fra i carboidrati ma non dà calorie. Un consumo eccessivo di polioli può avere effetti lassativi."
    ]

  defp about(%{"kind" => "zero_drink"}), do: ["Praticamente senza calorie."]

  defp about(%{"shell" => true}), do: ["Pesa solo la parte che mangi, senza guscio."]

  defp about(%{"edible" => true}),
    do: ["Pesa solo la parte che mangi, senza buccia dura e nocciolo."]

  defp about(_), do: []
end
