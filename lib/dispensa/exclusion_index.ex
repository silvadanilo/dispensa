defmodule Dispensa.ExclusionIndex do
  @moduledoc """
  Public label words in lexical order. A posting identifies the product,
  the word position and whether the preceding word is a short connector.
  No personal labels or preferences are retained.
  """

  def build(texts) do
    ids = Map.keys(texts)
    # The current catalogue fits in 16 bits. Widen identifiers automatically
    # when a future release has more than 65,536 products.
    bits = if map_size(texts) <= 65_536, do: 16, else: 32

    {words, special} =
      Enum.reduce(Enum.with_index(ids), {%{}, %{}}, fn {id, number}, {words, special} ->
        text = texts[id]
        tokens = Regex.scan(~r/[a-z0-9]+/, text)

        # Underscores and some UTF-8 punctuation can separate words inside a
        # phrase without creating the boundary required at either end.
        if length(tokens) <= 32_768 and tokens == Regex.scan(~r/\b[a-z0-9]+\b/, text) do
          {postings_for_label(words, tokens, number, bits), special}
        else
          {words, Map.put(special, id, text)}
        end
      end)

    sorted =
      for {word, entries} <- words do
        {:binary.copy(word), IO.iodata_to_binary(entries)}
      end

    {List.to_tuple(ids), List.to_tuple(Enum.sort(sorted)), special, bits}
  end

  defp postings_for_label(words, tokens, number, bits) do
    {result, _} =
      Enum.reduce(Enum.with_index(tokens), {words, 0}, fn {[token], pos}, {dict, skip} ->
        entry = <<number::size(bits), pos::15, skip::1>>
        dict = Map.update(dict, token, [entry], &[entry | &1])
        {dict, if(Regex.match?(~r/^[a-z]{1,4}$/, token), do: 1, else: 0)}
      end)

    result
  end

  def matches({ids, words, special, bits}, [stem | rest], check) do
    extra = for {id, text} <- special, check.(text), into: MapSet.new(), do: id

    case rest do
      [] ->
        for entries <- postings(words, stem),
            <<id::size(bits), _::16 <- entries>>,
            into: extra,
            do: elem(ids, id)

      _ ->
        first =
          for entries <- postings(words, stem),
              <<id::size(bits), pos::15, _::1 <- entries>>,
              into: MapSet.new(),
              do: {id, pos}

        final =
          Enum.reduce_while(rest, first, fn part, previous ->
            next =
              for entries <- postings(words, part),
                  <<id::size(bits), pos::15, skip::1 <- entries>>,
                  {id, pos - 1} in previous or (skip == 1 and {id, pos - 2} in previous),
                  into: MapSet.new(),
                  do: {id, pos}

            if MapSet.size(next) == 0, do: {:halt, next}, else: {:cont, next}
          end)

        for {id, _} <- final, into: extra, do: elem(ids, id)
    end
  end

  # Seek to the first possible word. Singular and plural endings follow Plan.pattern/2.
  # A sorted tuple keeps the dictionary flat, without a tree node per word.
  defp postings(words, stem) do
    first = lower_bound(words, stem, 0, tuple_size(words))
    collect(words, first, stem, [])
  end

  defp lower_bound(_, _, low, low), do: low

  defp lower_bound(words, stem, low, high) do
    mid = div(low + high, 2)

    if elem(elem(words, mid), 0) < stem,
      do: lower_bound(words, stem, mid + 1, high),
      else: lower_bound(words, stem, low, mid)
  end

  defp collect(words, i, _, found) when i == tuple_size(words), do: found

  defp collect(words, i, stem, found) do
    size = byte_size(stem)

    case elem(words, i) do
      {<<^stem::binary-size(size), suffix::binary>>, positions} ->
        found = if Regex.match?(~r/^[a-z]{0,2}$/, suffix), do: [positions | found], else: found
        collect(words, i + 1, stem, found)

      _ ->
        found
    end
  end
end
