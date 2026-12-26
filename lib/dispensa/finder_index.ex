defmodule Dispensa.FinderIndex do
  @moduledoc """
  Adjacent byte pairs in the public search text. The shortest posting list
  supplies candidates only. Finder still checks every word and code.
  """

  def build(entries) do
    ids = Map.keys(entries)

    postings =
      for {id, pos} <- Enum.with_index(ids),
          {_, text, _} = Map.fetch!(entries, id),
          pair <- pairs(text),
          reduce: %{} do
        acc -> Map.update(acc, pair, [pos], &[pos | &1])
      end

    # Store positions, not another copy of each product ID per pair.
    packed =
      Map.new(postings, fn {key, positions} ->
        {key, for(pos <- positions, into: <<>>, do: <<pos::32>>)}
      end)

    {List.to_tuple(ids), packed}
  end

  def candidates({ids, packed}, words) do
    # Plural variants need only contain the stem, even for an exact-code query.
    keys = Enum.flat_map(words, fn {word, stem} -> pairs(stem || word) end)

    case Enum.min_by(keys, &byte_size(Map.get(packed, &1, <<>>)), fn -> nil end) do
      nil -> :all
      key -> for <<pos::32 <- Map.get(packed, key, <<>>)>>, do: elem(ids, pos)
    end
  end

  defp pairs(text) do
    for i <- 0..(byte_size(text) - 2)//1, uniq: true do
      :binary.at(text, i) * 256 + :binary.at(text, i + 1)
    end
  end
end
