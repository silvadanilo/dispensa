defmodule Dispensa.Imports.ReceiptLabels do
  @moduledoc false

  # OCR sometimes changes one letter of a repeated description. Restrict
  # comparisons to the same receipt and line price. Keep the printed lines
  # and their discounts intact, and display only a name that was observed.
  def representatives(pairs) do
    pairs
    |> Enum.group_by(&elem(&1, 1), &elem(&1, 0))
    |> Enum.flat_map(fn {amount, names} ->
      groups = Enum.group_by(names, &signature/1)

      for {signature, group} <- groups,
          chosen = representative(signature, best(group), groups),
          name <- Enum.uniq(group) do
        {{name, amount}, chosen}
      end
    end)
    |> Map.new()
  end

  defp best(names) do
    names
    |> Enum.frequencies()
    |> Enum.min_by(fn {name, n} ->
      {length(Regex.scan(~r/[^\p{L}\s]/u, name)), -n, name}
    end)
  end

  # A further OCR substitution is only considered if there is a single
  # independently repeated spelling and other matching words. No edit
  # distance on sizes, short variants, prices or user-confirmed aliases.
  defp representative(words, {name, 1}, groups) when length(words) >= 2 do
    candidates =
      for {other, [_, _ | _] = rows} <- groups,
          words != other and length(words) == length(other),
          long_typo?(words, other) or trailing_mark?(words, other),
          do: elem(best(rows), 0)

    case candidates do
      [one] -> one
      _ -> name
    end
  end

  defp representative(_, {name, _}, _), do: name

  # Used only with two aligned OCR passes. A short suffix is too weak
  # to compare on its own and numbers must never be treated as letters.
  def confusable?(a, b) do
    left = String.split(a)
    right = String.split(b)
    pairs = Enum.zip(left, right)

    with true <- length(left) == length(right),
         [{x, y}] <- Enum.reject(pairs, fn {x, y} -> x == y end),
         true <-
           Enum.count(pairs, fn {l, r} -> l == r and byte_size(l) >= 4 end) >= 2 or
             (byte_size(y) >= 6 and
                Enum.any?(pairs, fn {l, r} -> l == r and byte_size(l) >= 8 end)),
         true <- Regex.match?(~r/^[A-Z]+$/i, x) and Regex.match?(~r/^[A-Z]+$/i, y) do
      if byte_size(x) == byte_size(y) do
        case Enum.reject(Enum.zip(String.codepoints(x), String.codepoints(y)), fn {i, j} ->
               i == j
             end) do
          [{i, j}] -> String.upcase(i <> j) in ~w(DO OD TI IT RP PR CG GC LI IL)
          _ -> false
        end
      else
        byte_size(y) >= 5 and byte_size(x) == byte_size(y) + 1 and String.starts_with?(x, y)
      end
    else
      _ -> false
    end
  end

  # A stray edge can be read as an accented character at the end of
  # the line. Require two other identical words and a repeated reading.
  defp trailing_mark?(words, other) do
    with true <- length(words) >= 3,
         {last, rest} <- List.pop_at(words, -1),
         {word, ^rest} <- List.pop_at(other, -1),
         true <- Regex.match?(~r/^[a-z]{5,}$/, word) do
      last in Enum.map(~w(à è ì ò ù), &(word <> &1))
    else
      _ -> false
    end
  end

  defp long_typo?(a, b) do
    pairs = Enum.zip(a, b)

    with [{x, y}] <- Enum.reject(pairs, fn {x, y} -> x == y end),
         true <- Enum.any?(pairs, fn {l, r} -> l == r and Regex.match?(~r/^[a-z]{5,}$/, l) end),
         true <- Regex.match?(~r/^[a-z]{9,}$/, x) and Regex.match?(~r/^[a-z]{9,}$/, y),
         true <- byte_size(x) == byte_size(y) do
      String.last(x) == String.last(y) and
        Enum.count(Enum.zip(String.to_charlist(x), String.to_charlist(y)), fn {i, j} -> i != j end) ==
          1
    else
      _ -> false
    end
  end

  defp signature(name) do
    name
    |> String.downcase()
    |> String.replace(~r/^[^\p{L}\d]+|[^\p{L}\d%]+$/u, "")
    |> String.split()
    |> Enum.map(&glyphs/1)
  end

  # Never fold standalone numbers or weights into a word.
  def glyphs(token) do
    if Regex.match?(~r/^[a-z0154,]+$/, token) and
         Regex.match?(~r/\d/, token) and length(Regex.scan(~r/[a-z]/, token)) >= 3 do
      String.replace(token, ["0", "1", "5", "4", ","], fn
        "0" -> "o"
        "1" -> "i"
        "5" -> "s"
        "4" -> "a"
        "," -> ""
      end)
    else
      token
    end
  end
end
