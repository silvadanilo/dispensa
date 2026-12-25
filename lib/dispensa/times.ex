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

  @doc """
  The minutes of a recipe that count against the limit. `"hands"` is there when
  they are fewer than those on the clock, as for a dish that almost cooks itself.
  """
  def needed(recipe), do: recipe["hands"] || recipe["total"]

  @doc "Whether the rest of the time on the clock is almost only waiting for the food to cook."
  def easy?(%{"chill" => _}), do: false

  def easy?(%{"hands" => hands, "total" => total}) when is_integer(hands) and is_integer(total),
    do: hands <= 5 and hands < total

  def easy?(_), do: false

  @doc """
  What fills the minutes that are no work, as `{:cooking, minutes}` or, for a
  dish that sets in the fridge, `{:chilling, minutes}`. Nil when there is no wait.
  """
  def rest(%{"chill" => minutes}), do: {:chilling, minutes}

  def rest(%{"hands" => hands, "total" => total})
      when is_integer(hands) and is_integer(total) and hands < total,
      do: {:cooking, total - hands}

  def rest(_), do: nil

  @doc "Whether no dish has to be planned."
  def closed?(value), do: normalize(value) in ~w(out skip)
end
