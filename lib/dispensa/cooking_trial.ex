defmodule Dispensa.CookingTrial do
  @moduledoc """
  Optional, private observations attached to a logged catalogue serving.
  They describe the actual quantities on that occasion. They never alter
  the technique, the nutrition totals, the pantry or the planner's targets.
  """
  alias Dispensa.Kitchen

  @textures [
    {"right", "Giusta"},
    {"dry", "Troppo asciutta"},
    {"wet", "Troppo liquida"},
    {"firm", "Troppo dura"},
    {"soft", "Troppo morbida"}
  ]
  @numbers [{"active", 1440}, {"cook", 1440}, {"total", 1440}, {"yield_g", 10_000}]

  def textures, do: @textures

  def save(body, week, key, id, fields) do
    meal = Kitchen.meals(body, week)[key]

    with %{"id" => ^id, "done" => true} <- meal,
         %{"template" => family} when is_binary(family) <- body["recipes"][id],
         {:ok, trial} <- parse(fields) do
      updated =
        if trial == nil, do: Map.delete(meal, "trial"), else: Map.put(meal, "trial", trial)

      {:ok, put_in(body, ["weeks", week, "meals", key], updated)}
    else
      {:error, _} = error -> error
      _ -> {:error, "Riapri un piatto del catalogo già registrato."}
    end
  end

  defp parse(:delete), do: {:ok, nil}

  defp parse(params) when is_map(params) do
    values =
      for {field, limit} <- @numbers,
          value = Map.get(params, field, ""),
          value != "",
          into: %{} do
        valid =
          is_binary(value) and byte_size(value) <= 5 and String.match?(value, ~r/\A[0-9]+\z/)

        n = if valid, do: String.to_integer(value)
        {field, if(n in 1..limit, do: n)}
      end

    texture = Map.get(params, "texture", "")
    values = if texture == "", do: values, else: Map.put(values, "texture", texture)

    cond do
      map_size(values) == 0 ->
        {:error, "Inserisci almeno una misura o scegli la consistenza."}

      nil in Map.values(values) or (texture != "" and !List.keymember?(@textures, texture, 0)) ->
        {:error, "Controlla le misure e la consistenza."}

      values["total"] && max(values["active"] || 0, values["cook"] || 0) > values["total"] ->
        {:error, "Il tempo totale deve includere sia il lavoro attivo sia la cottura."}

      true ->
        {:ok, values}
    end
  end

  defp parse(_), do: {:error, "Controlla le misure e la consistenza."}

  # Active work can overlap cooking. Don't add these two measurements or
  # infer an unreported time. Compare only the same variant and quantities.
  def previous(body, recipe_id, quantities, date) do
    for {week, menu} <- body["weeks"],
        {key, %{"done" => true, "id" => ^recipe_id, "trial" => trial} = m} <- menu["meals"],
        (m["items"] || body["recipes"][recipe_id]["items"]) == quantities,
        day = Date.add(Date.from_iso8601!(week), String.to_integer(String.first(key))),
        Date.before?(day, date),
        reduce: nil do
      last ->
        if !last || Date.after?(day, last.date), do: %{date: day, trial: trial}, else: last
    end
  end
end
