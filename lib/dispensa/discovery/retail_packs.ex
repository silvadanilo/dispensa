defmodule Dispensa.Discovery.RetailPacks do
  @moduledoc """
  Recover labelled retail pack sizes after classification, without inferring
  any conversion between purchased, drained, edible or prepared weights.
  """

  @multiple ~r/\b(\d{1,2})\s*[×x]\s*(\d{1,3})\s*gr?\b/iu
  @count ~r/\b(\d{1,2})\s*(?:pz|pezzi)\b/iu
  @quantity ~r/^\s*(\d{2,4})\s*gr?\s*\(\s*(\d{1,2})\s*[×x]\s*(\d{1,3})\s*gr?\s*\)\s*$/iu
  @rounded ~r/^\s*(\d{2,4})\s*gr?\s*\(\s*(\d{1,2})\s*[×x]\s*(\d{1,3})[.,](\d)\s*gr?\s*\)\s*$/iu
  @slug ~r/(?:^|-)(\d{2,4})g-(\d{1,2})-x-(\d{1,3})g(?:-\d+)?\/?$/iu
  @cubes ~r/^\s*(\d{2,4})\s*gr?\s+(\d{1,2})\s*(?:pz|pezzi)\.?\s*$/iu
  @volume ~r/\b\d+(?:[,.]\d+)?\s*(?:ml|cl|l)\s*$/iu

  def prepare(%{"unit" => "g", "roles" => [[role, _] | _]} = food, row)
      when role in ["patty", "ice_cream", "stock_cube", "dip", "flatbread"] do
    if Enum.any?([food, row], &protected?/1) or row["unit"] not in [nil, "g"] or
         row["variable_weight"] in [true, 1] or
         (is_binary(food["source"]) and is_binary(row["source"]) and
            food["source"] != row["source"]) do
      food
    else
      prepare(role, food, row, row["name"] || food["name"] || "")
    end
  end

  def prepare(food, _), do: food

  defp protected?(f) do
    f["manual_only"] == true or f["retail_hold"] == true or f["personal"] == true or
      f["receipt_confirmation"] == true or match?("my-" <> _, f["id"]) or
      not is_nil(f["duplicate_of"]) or f["weight_basis"] not in [nil, "net", "as_sold"] or
      not is_nil(f["drained_g"]) or not is_nil(f["sale_pack"]) or
      f["nutrition_issue"] in ~w(ambiguous drained_basis prepared_basis unknown_basis)
  end

  # A volume printed on a sauce bottle does not verify a mass in the feed.
  defp prepare("dip", food, _, name) do
    if is_number(food["pack"]) and name =~ @volume and
         not (name =~ ~r/\b\d+\s*(?:gr?|kg)\b/iu) do
      food |> Map.put("pack", nil) |> Map.delete("pack_source")
    else
      food
    end
  end

  # The first number is already the total. A bouillon cube is divisible
  # when seasoning a dish, so this is never a whole-piece serving constraint.
  defp prepare("stock_cube", food, row, name) do
    with true <- is_nil(food["pack"]) and name =~ ~r/\bdad[oi]\b/iu,
         false <- name =~ ~r/liquid|granular|polvere|crema/iu,
         [total, count] <- numbers(@cubes, row["quantity"]),
         true <- count > 1 and rem(total, count) == 0 and div(total, count) in 5..20 do
      put_pack(food, row, total, count, false)
    else
      _ -> food
    end
  end

  # The total is authoritative. Six focacce labelled 33.3 g each can
  # legitimately weigh 200 g together. Keep bread divisible after purchase.
  defp prepare("flatbread", food, row, name) do
    with true <- is_nil(food["pack"]),
         [total, count, grams, tenth] <- numbers(@rounded, row["quantity"]),
         true <- count > 1 and grams > 0 and round(total * 10 / count) == grams * 10 + tenth,
         true <- numbers(@count, name) in [[], [count]],
         true <- numbers(@multiple, name) == [] do
      put_pack(food, row, total, count, false)
    else
      _ -> food
    end
  end

  defp prepare(role, food, row, name) do
    with true <- is_nil(food["pack"]),
         true <- role == "patty" or name =~ ~r/\b(?:con[oi]|stecch[io])\b/iu,
         [total, count, weight] <- confirmed_format(row, name),
         true <- count > 1 and total == count * weight,
         true <- weight in 25..250,
         true <- numbers(@count, name) in [[], [count]],
         true <- numbers(@multiple, name) in [[], [count, weight]] do
      put_pack(food, row, total, count, true)
    else
      _ -> food
    end
  end

  defp confirmed_format(row, name) do
    quantity = to_string(row["quantity"] || "")
    path = URI.parse(row["source"] || "").path
    slug = numbers(@slug, path)
    declared = numbers(@quantity, quantity)

    cond do
      declared != [] and slug in [[], declared] ->
        declared

      quantity == "" and slug != [] and numbers(@count, name) != [] ->
        slug

      row["unit_of_measure"] == "g" and slug == [] ->
        with [total] <- numbers(~r/^(\d{2,4})$/u, quantity),
             [count, weight] <- numbers(@multiple, name) do
          [total, count, weight]
        else
          _ -> []
        end

      true ->
        []
    end
  end

  defp numbers(pattern, text) do
    case Regex.scan(pattern, text || "", capture: :all_but_first) do
      [parts] -> Enum.map(parts, &String.to_integer/1)
      _ -> []
    end
  end

  defp put_pack(food, row, total, count, whole?) do
    if (is_nil(row["pack"]) or row["pack"] == total) and food["piece_count"] in [nil, count] do
      packed = Map.merge(food, %{"pack" => total, "piece_count" => count})
      packed = if whole?, do: Map.put(packed, "whole_pieces", true), else: packed
      if is_binary(row["source"]), do: Map.put(packed, "pack_source", row["source"]), else: packed
    else
      food
    end
  end
end
