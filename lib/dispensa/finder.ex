defmodule Dispensa.Finder do
  @moduledoc """
  Find products the way a person writes them: any order, no accents, singular or
  plural, by name, brand, kind or barcode. The simplest and nearest product
  comes first.
  """
  alias Dispensa.{Bands, Stores}

  @doc "Lowercase words without accents and punctuation."
  def words(text) do
    text
    |> plain()
    |> String.split(~r/[^\p{L}\p{N}%]+/u, trim: true)
  end

  def plain(text) do
    text
    |> to_string()
    |> String.downcase()
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{Mn}/u, "")
  end

  @doc "Whether every word of the query is in the name, brand, kind or code of a product."
  def fits?(food, words) when is_list(words), do: fits?(food, words, false)
  def fits?(food, query), do: fits?(food, words(query))

  defp fits?(food, words, exact_codes) do
    word_stems = Enum.map(words, &{&1, stem(&1)})
    fits_stemmed?(entry(food), word_stems, exact_codes)
  end

  defp fits_stemmed?({names_text, _all_text, codes}, word_stems, true) do
    Enum.all?(word_stems, fn {w, s} -> w in codes or has_stemmed?(names_text, w, s) end)
  end

  defp fits_stemmed?({_names_text, all_text, _codes}, word_stems, false) do
    Enum.all?(word_stems, fn {w, s} -> has_stemmed?(all_text, w, s) end)
  end

  defp entry(food) do
    names = [food["name"], food["brand"], Bands.info(food).label, food["search_name"]]
    raw_codes = [food["asin"], reference(food) | food["article_codes"] || []]
    names_text = join(names)
    codes = for code <- raw_codes, is_binary(code), do: plain(code)

    all_text =
      case codes do
        [] -> names_text
        _ -> names_text <> " " <> Enum.join(codes, " ")
      end

    {names_text, all_text, codes}
  end

  defp join(fields), do: fields |> Enum.reject(&is_nil/1) |> Enum.join(" ") |> plain()

  @doc """
  Whether a word of a query is in a text: as typed, or as a whole word with the
  same root, so that «cotoletta» also finds «Cotolette».
  """
  def has?(text, word), do: has_stemmed?(text, word, stem(word))

  defp has_stemmed?(text, word, stem),
    do: String.contains?(text, word) or same_root?(text, stem)

  @doc """
  A word without its singular or plural ending. Nil when the word is too short,
  or not made of letters only, to be worth trying.
  """
  def stem(word) do
    with true <- String.length(word) > 3 and word =~ ~r/\A\p{L}+\z/u,
         stem when stem != "" <- root(word) do
      stem
    else
      _ -> nil
    end
  end

  defp root(word), do: String.replace(word, ~r/h?[aeio]+$/u, "")

  defp same_root?(_, nil), do: false

  defp same_root?(text, stem) do
    String.contains?(text, stem) and
      text |> String.split(~r/[^\p{L}]+/u, trim: true) |> Enum.any?(&(root(&1) == stem))
  end

  @doc "Search reference only: a barcode when available, otherwise the OFF page number."
  def reference(%{"barcode" => code}) when is_binary(code) and code != "", do: code
  def reference(%{"archive" => true, "id" => "off-" <> code}), do: code
  def reference(_), do: nil

  @doc "The products that match, best first. Without a word there is nothing to look for."
  def search(foods, query, opts \\ []) do
    case words(query) do
      [] ->
        []

      words ->
        preferred = opts[:preferred] || []
        stock = opts[:stock] || %{}
        exact_codes = Keyword.get(opts, :exact_codes, false)
        word_stems = Enum.map(words, &{&1, stem(&1)})
        {base_foods, base_entries} = base_index()

        for {id, food} <- foods,
            is_nil(food["duplicate_of"]),
            fits_stemmed?(
              cached_entry(id, food, base_foods, base_entries),
              word_stems,
              exact_codes
            ) do
          {rank(food, words, preferred, (stock[id] || 0) > 0), id, food}
        end
        |> Enum.sort()
        |> Enum.map(&elem(&1, 2))
        |> Enum.take(opts[:limit] || 12)
    end
  end

  defp cached_entry(id, food, base_foods, base_entries) do
    case Map.fetch(base_foods, id) do
      {:ok, ^food} -> Map.fetch!(base_entries, id)
      _ -> entry(food)
    end
  end

  defp base_index do
    key = {__MODULE__, :base_index}

    case :persistent_term.get(key, nil) do
      nil ->
        foods = Dispensa.Kitchen.catalog("catalog")
        entries = Map.new(foods, fn {id, food} -> {id, entry(food)} end)
        pair = {foods, entries}
        :persistent_term.put(key, pair)
        pair

      pair ->
        pair
    end
  end

  # A search for «funghi» means mushrooms before the risotto that has some.
  defp rank(food, words, preferred, home) do
    label = food |> Bands.name(Bands.info(food)) |> plain()
    name = plain(food["name"])
    first = List.first(words)

    {not home, not Enum.all?(words, &has?(label, &1)),
     not (starts?(label, first) or starts?(name, first)), Stores.outside?(food, preferred),
     food["manual_only"] == true, String.length(name)}
  end

  # As typed, or with the first word in the singular or plural.
  defp starts?(text, word) do
    String.starts_with?(text, word) or
      same_root?(text |> String.split() |> List.first(""), stem(word))
  end
end
