defmodule Dispensa.Progress do
  @moduledoc """
  Optional, per-kitchen check-ins. One entry per local calendar day.
  Weigh-ins are kept separate from approved profile data and meal targets.
  """

  alias Dispensa.Product

  @levels ~w(low medium high)

  def levels, do: @levels

  def record(%{"profile" => profile} = body, %Date{} = today, params)
      when is_map(profile) and is_map(params) do
    date = Date.to_iso8601(today)
    history = body["progress"] || %{}
    entry = Map.merge(history[date] || %{}, Map.take(params, ~w(weight hunger energy)))
    weight = read_weight(entry["weight"])

    cond do
      weight == :invalid ->
        {:error, "Controlla il peso in kg. Puoi usare al massimo due decimali."}

      entry["hunger"] not in [nil, "" | @levels] or entry["energy"] not in [nil, "" | @levels] ->
        {:error, "Scegli un valore dall’elenco per fame ed energia."}

      is_nil(weight) and entry["hunger"] in [nil, ""] and entry["energy"] in [nil, ""] ->
        {:error, "Indica almeno uno tra peso, fame ed energia."}

      true ->
        readings =
          entry
          |> Map.put("weight", weight)
          |> Map.reject(fn {_, value} -> value in [nil, ""] end)

        {:ok, Map.put(body, "progress", Map.put(history, date, readings))}
    end
  end

  def record(_, _, _), do: {:error, "Prima di registrare i progressi salva il tuo profilo."}

  defp read_weight(value) when value in [nil, ""], do: nil
  defp read_weight(value) when is_number(value), do: read_weight(to_string(value))

  defp read_weight(value) when is_binary(value) and byte_size(value) <= 16 do
    trimmed = String.trim(value)

    if Regex.match?(~r/^[0-9]{1,3}([.,][0-9]{1,2})?$/, trimmed),
      do: Product.number(trimmed, 1, 500) || :invalid,
      else: :invalid
  end

  defp read_weight(_), do: :invalid

  def due?(body, %Date{} = today) do
    with date when is_binary(date) <- get_in(body, ["profile", "saved_on"]),
         last <- Enum.max([date | Map.keys(body["progress"] || %{})]),
         {:ok, check} <- Date.from_iso8601(last) do
      Date.diff(today, check) >= 14
    else
      _ -> false
    end
  end

  @doc "Only use measurements at least as recent as the saved profile for a new proposal."
  def latest(body) do
    saved_on = get_in(body, ["profile", "saved_on"]) || ""

    (body["progress"] || %{})
    |> Enum.filter(fn {date, entry} -> date >= saved_on and is_number(entry["weight"]) end)
    |> Enum.max_by(&elem(&1, 0), fn -> {"", %{}} end)
    |> elem(1)
    |> Map.get("weight")
  end

  @doc "Reflect repeated self-reported feelings without interpreting weight changes."
  def prompt(body, %Date{} = today) do
    recent =
      for date <- Date.range(Date.add(today, -13), today),
          entry = get_in(body, ["progress", Date.to_iso8601(date)]),
          do: entry

    cond do
      Enum.count(recent, &(&1["hunger"] == "high")) >= 3 ->
        "Negli ultimi 14 giorni hai indicato molta fame almeno tre volte. Come ti trovi con gli orari dei pasti e le porzioni?"

      Enum.count(recent, &(&1["energy"] == "low")) >= 3 ->
        "Negli ultimi 14 giorni hai segnalato poca energia almeno tre volte. Sono cambiati i ritmi della giornata o gli allenamenti?"

      true ->
        "Sono cambiati i tuoi ritmi o gli allenamenti?"
    end
  end

  @doc "Two adjacent seven-day windows. Missing days never count as zero."
  def trend(body, %Date{} = today) do
    history = body["progress"] || %{}
    recent = window(history, today)
    previous = window(history, Date.add(today, -7))

    delta =
      if recent.count >= 2 and previous.count >= 2 do
        Float.round(recent.mean - previous.mean, 2)
      end

    %{recent: recent, previous: previous, delta: delta}
  end

  defp window(history, last_day) do
    first_day = Date.add(last_day, -6)

    values =
      for date <- Date.range(first_day, last_day),
          kg = get_in(history, [Date.to_iso8601(date), "weight"]),
          is_number(kg),
          do: kg

    count = length(values)

    %{
      from: first_day,
      to: last_day,
      count: count,
      mean: if(count > 0, do: Enum.sum(values) / count)
    }
  end
end
