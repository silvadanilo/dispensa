defmodule Dispensa.Packs do
  @moduledoc """
  Packs, pieces and weights of the same stock. Quantities are always stored in
  grams or millilitres. Counting packs is only a way to enter and read them.
  """
  alias Dispensa.Product

  def preparation_steps(steps, foods) do
    if Enum.any?(
         foods,
         &(&1["weight_basis"] == "edible" and
             &1["staple_type"] in ~w(whole_nuts oilseeds dried_fruit))
       ) do
      ["Elimina eventuali gusci o noccioli e pesa solo la parte edibile." | steps]
    else
      steps
    end
  end

  @multipack ~r/\b(\d) ?[×x] ?(\d+)/u
  @cans ~r/\b(due|tre|quattro) lattine\b/iu
  @numbers %{"due" => 2, "tre" => 3, "quattro" => 4}

  @doc "The weight of one can or block of a multipack described by its name, or nil."
  def piece(%{"pack" => pack, "piece_count" => count})
      when is_number(pack) and pack > 0 and is_integer(count) and count > 1,
      do: pack / count

  def piece(%{"pack" => pack, "name" => name} = food) when is_number(pack) and pack > 0 do
    with [_, count, size] <- Regex.run(@multipack, name),
         {count, size} = {String.to_integer(count), String.to_integer(size)},
         true <- count > 1 and count * size == pack do
      size
    else
      _ ->
        case Regex.run(@cans, name) do
          [_, word] -> pack / @numbers[String.downcase(word)]
          nil -> declared_piece(food)
        end
    end
  end

  def piece(food), do: declared_piece(food)

  defp declared_piece(%{"whole_pieces" => true, "serving_g" => size})
       when is_number(size) and size > 0,
       do: size

  defp declared_piece(_), do: nil

  @doc "Unit of the edible quantity, including the basis when the pack contains waste or liquid."
  def weight_unit(food, format \\ :short)

  def weight_unit(%{"unit" => "ml"}, format),
    do: if(format == :short, do: "ml", else: "millilitri")

  def weight_unit(food, format) do
    grams = if format == :short, do: "g", else: "grammi"

    cond do
      is_number(food["drained_g"]) or food["weight_basis"] == "drained" -> "#{grams} sgocciolati"
      food["weight_basis"] == "juice" -> "#{grams} di succo spremuto"
      food["weight_basis"] == "pulp" -> "#{grams} di polpa"
      food["weight_basis"] == "edible" -> "#{grams} di parte edibile"
      true -> grams
    end
  end

  @doc "The units a stock can be entered in, as `{key, size}`, the handiest first."
  def units(food) do
    pack = food["pack"]
    packs = if is_number(pack) and pack > 0, do: [{"pack", pack}], else: []
    pieces = if size = piece(food), do: [{"piece", size}], else: []
    packs ++ pieces ++ [{"base", 1}]
  end

  @doc "Grams or millilitres for a count of units. Without a unit the count is a weight."
  def amount(count, unit, food) when is_number(count) do
    case List.keyfind(units(food), unit || "base", 0) do
      {_, size} -> Product.round_qty(count * size)
      nil -> nil
    end
  end

  def amount(_, _, _), do: nil

  @doc "The same quantity counted in another unit, rounded for reading."
  def count(quantity, unit, food) do
    {_, size} = List.keyfind(units(food), unit, 0)
    Product.round_qty(Float.round(quantity / size, 2))
  end

  @doc "The unit that describes this quantity without odd fractions."
  def natural(quantity, food) do
    Enum.find_value(units(food), fn {unit, size} ->
      quarters = quantity / size * 4
      if unit == "base" or abs(quarters - round(quarters)) < 0.001, do: unit
    end)
  end
end
