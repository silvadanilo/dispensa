defmodule Dispensa.Times do
  @moduledoc """
  How long the person has for a meal, from the fridge to the table. The value
  belongs to a meal of the usual week or to one meal of a given week.

  Two of them mean that nothing has to be planned: a meal eaten out keeps its
  part of the day's energy, a skipped one leaves it to the others.
  """
  @options [
    {"5", "5 min", "Assemblo o scaldo"},
    {"15", "15 min", "Una padella e via"},
    {"30", "30 min", "Cucino con calma"},
    {"free", "Ho tempo", "Nessun limite"},
    {"out", "Fuori", "Mangio fuori casa"},
    {"skip", "Salto", "Non faccio questo pasto"}
  ]
  @values Enum.map(@options, &elem(&1, 0))
  @labels Map.new(@options, fn {value, label, _} -> {value, label} end)

  # Kitchens saved before minutes were introduced.
  @legacy %{"instant" => "5", "express" => "15", "cook" => "free", "any" => "free"}

  def options, do: @options
  def values, do: @values
  def valid?(value), do: value in @values

  def normalize(value) when value in @values, do: value
  def normalize(value), do: Map.get(@legacy, value, "free")

  def label(value), do: @labels[normalize(value)]

  @doc "The limit in minutes, or nil when there is none."
  def limit(value) do
    case normalize(value) do
      minutes when minutes in ~w(5 15 30) -> String.to_integer(minutes)
      _ -> nil
    end
  end

  @doc "Whether no dish has to be planned."
  def closed?(value), do: normalize(value) in ~w(out skip)
end
