defmodule Dispensa.Profile do
  @moduledoc """
  A profile is a proposal until confirmed. The model can fill specific inputs,
  never account data, targets or the active kitchen. Chat and audio are excluded
  from persistence. Existing targets and meals remain available without a profile.
  """
  alias Dispensa.{Product, Stores, Wellness}
  @metrics ~w(age height weight sex goal activity)
  @preferences ~w(pizza gluten mode stores)
  @macros ~w(kcal protein carbs fat)
  @modes ~w(any instant express cook)

  def onboarding?({:user, _}, body), do: body["targets"]["set"] != true
  def onboarding?(_, _), do: false

  def current(body) do
    target = body["targets"]

    Map.take(body["profile"] || %{}, @metrics)
    |> Map.merge(%{
      "pizza" => target["pizza"] == true,
      "gluten" => Map.get(target, "gluten", true),
      "mode" => target["mode"] || "any",
      "stores" => body["stores"]["preferred"] || []
    })
  end

  def merge_fields(previous, changes) when is_map(changes) do
    for {k, v} <- Map.take(changes, @metrics ++ @preferences), valid?(k, v), into: previous do
      {k, v}
    end
  end

  def merge_fields(previous, _), do: previous

  defp valid?(k, value) when k in ~w(age height weight),
    do: is_number(value) and value > 0 and value <= 1000

  defp valid?("sex", value), do: value in ~w(male female)
  defp valid?("goal", value), do: value in ~w(lose gain maintain)
  defp valid?("activity", value), do: value in ~w(sedentary light moderate high)
  defp valid?("mode", value), do: value in @modes

  defp valid?("stores", list),
    do:
      is_list(list) and length(list) <= length(Stores.retailers()) and
        Enum.all?(list, &(&1 in Stores.retailers()))

  defp valid?(_, value), do: is_boolean(value)

  def from_form(params) do
    data = %{
      "age" => parse_int(params["age"], 1, 150),
      "height" => Product.number(params["height"], 0, 1000),
      "weight" => Product.number(params["weight"], 0, 1000)
    }

    data
    |> Map.merge(Map.take(params, ~w(sex goal activity mode)))
    |> Map.put("pizza", params["pizza"] == "yes")
    |> Map.put("gluten", params["gluten"] == "yes")
    |> Map.put("stores", params["stores"] || [])
  end

  defp parse_int(v, min, max) when is_binary(v) do
    case Integer.parse(String.trim(v)) do
      {n, ""} when n >= min and n <= max -> n
      _ -> nil
    end
  end

  defp parse_int(n, min, max) when is_integer(n) and n >= min and n <= max, do: n
  defp parse_int(_, _, _), do: nil

  def proposal(fields, eligibility) do
    with true <- eligibility == "yes",
         true <- Enum.all?(@metrics ++ @preferences, &valid?(&1, fields[&1])),
         {:ok, result} <- Wellness.estimate(fields) do
      {:ok, result}
    else
      false -> {:error, "Completa i dati e controlla la conferma in fondo alla scheda."}
      error -> error
    end
  end

  def confirm(body, fields, estimate, params, today) do
    with {:ok, expected} <- proposal(fields, "yes"),
         true <- expected == estimate,
         {:ok, values} <- Wellness.validate_targets(params, expected),
         {:ok, prefs} <-
           Stores.parse(%{
             "stores" => fields["stores"],
             "strict" => if(body["stores"]["strict"] and fields["stores"] != [], do: "yes")
           }) do
      targets =
        Map.merge(values, Map.take(expected, ~w(salt fiber)))
        |> Map.merge(Map.take(fields, ~w(pizza mode gluten)))
        |> Map.put("set", true)

      profile =
        Map.take(fields, @metrics)
        |> Map.put("saved_on", Date.to_iso8601(today))
        |> Map.put("formula", "msj-v1")
        |> Map.put("estimate", Map.take(expected, @macros ++ ~w(basal maintenance)))

      {:ok, Map.merge(body, %{"profile" => profile, "targets" => targets, "stores" => prefs})}
    else
      false -> {:error, "Ricalcola la stima prima di salvare."}
      other -> other
    end
  end

  def manual(body, params) do
    values =
      Map.new(@macros, fn k ->
        {k, Product.number(params[k], 1, if(k == "kcal", do: 10000, else: 1500))}
      end)

    if Enum.all?(Map.values(values), &is_number/1) do
      targets =
        Map.merge(body["targets"], values)
        |> Map.merge(%{
          "pizza" => params["pizza"] == "yes",
          "gluten" => params["gluten"] == "yes",
          "set" => true
        })

      {:ok, Map.put(body, "targets", targets)}
    else
      {:error, "Inserisci quattro valori positivi validi."}
    end
  end
end
