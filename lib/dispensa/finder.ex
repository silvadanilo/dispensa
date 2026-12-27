defmodule Dispensa.Finder do
  @moduledoc """
  Find products the way a person writes them: any order, no accents, singular or
  plural, by name, brand, kind or barcode. The simplest and nearest product
  comes first.
  """
  alias Dispensa.{Bands, Catalog, Stores}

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
    names = [
      food["name"],
      food["sales_name"],
      food["retail_sales_name"],
      Enum.join(food["retail_names"] || [], " "),
      food["brand"],
      Bands.info(food).label,
      food["search_name"]
    ]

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

  @doc "The words of a text without their endings, for `has?/3` on many texts at once."
  def roots(text), do: text |> String.split(~r/[^\p{L}]+/u, trim: true) |> MapSet.new(&root/1)

  @doc "`has?/2` with the `roots/1` of the text and the `stem/1` of the word ready."
  def has?(text, roots, {word, stem}),
    do: String.contains?(text, word) or (stem != nil and stem in roots)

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
    {items, _} = page(foods, query, opts)
    items
  end

  @doc "Keep only per-kitchen differences locally for successive keystrokes."
  def prepare(foods) do
    {base, _} = base_index()

    extra =
      if foods === base do
        %{}
      else
        for {id, food} <- foods,
            not Catalog.same_label?(food, base[id]),
            into: %{},
            do: {id, entry(food)}
      end

    %{foods: foods, extra: extra}
  end

  def page(foods, query, opts) do
    Dispensa.Performance.measure(:search, fn ->
      case words(query) do
        [] -> {[], 0}
        words -> matches(foods, words, opts)
      end
    end)
  end

  defp matches(foods, words, opts) do
    preferred = opts[:preferred] || []
    stock = opts[:stock] || %{}
    exact = Keyword.get(opts, :exact_codes, false)
    stems = Enum.map(words, &{&1, stem(&1)})
    {base, {entries, index}} = base_index()
    limit = opts[:limit] || 12

    {candidates, extra} =
      case Dispensa.FinderIndex.candidates(index, stems) do
        :all ->
          {foods, %{}}

        ids ->
          # Other screens perform one-off searches without a prepared socket.
          # Include every added or changed card, even if its old name did not match.
          case opts[:prepared] do
            %{foods: ^foods, extra: extra} ->
              {Map.take(foods, ids ++ Map.keys(extra)), extra}

            _ when foods === base ->
              {Map.take(foods, ids), %{}}

            _ ->
              changed = for {id, food} <- foods, not Catalog.same_label?(food, base[id]), do: id
              {Map.take(foods, ids ++ changed), %{}}
          end
      end

    for {id, food} <- candidates,
        is_nil(food["duplicate_of"]),
        fits_stemmed?(extra[id] || cached_entry(id, food, base, entries), stems, exact),
        reduce: new_page() do
      acc -> keep(acc, {rank(food, words, preferred, (stock[id] || 0) > 0), id}, limit)
    end
    |> finish(foods)
  end

  # Keep the best visible rows and the exact total. Do not retain or sort
  # all matching cards in the LiveView just to show the first page.
  def first(foods, limit, key) do
    Enum.reduce(foods, new_page(), fn {id, food}, acc -> keep(acc, {key.(food), id}, limit) end)
    |> finish(foods)
  end

  defp new_page, do: {:gb_sets.empty(), 0}

  defp keep({set, count}, item, limit) do
    next =
      cond do
        count < limit ->
          :gb_sets.add(item, set)

        limit == 0 or item >= :gb_sets.largest(set) ->
          set

        true ->
          {_, smaller} = :gb_sets.take_largest(set)
          :gb_sets.add(item, smaller)
      end

    {next, count + 1}
  end

  defp finish({set, count}, foods) do
    {Enum.map(:gb_sets.to_list(set), fn {_, id} -> Map.fetch!(foods, id) end), count}
  end

  defp cached_entry(id, food, base_foods, base_entries) do
    if Catalog.same_label?(food, base_foods[id]),
      do: Map.fetch!(base_entries, id),
      else: entry(food)
  end

  defp base_index do
    Dispensa.Kitchen.catalog_index({__MODULE__, :base_index}, fn foods ->
      entries = Map.new(foods, fn {id, food} -> {id, entry(food)} end)
      {entries, Dispensa.FinderIndex.build(entries)}
    end)
  end

  # A search for «funghi» means mushrooms before the risotto that has some.
  defp rank(food, words, preferred, home) do
    label = food |> Bands.name(Bands.info(food)) |> plain()
    name = plain(food["name"])
    first = List.first(words)

    {not home, not Enum.all?(words, &has?(label, &1)),
     not (starts?(label, first) or starts?(name, first)), Stores.outside?(food, preferred),
     food["manual_only"] == true, food["archive"] == true, String.length(name)}
  end

  # As typed, or with the first word in the singular or plural.
  defp starts?(text, word) do
    String.starts_with?(text, word) or
      same_root?(text |> String.split() |> List.first(""), stem(word))
  end
end
