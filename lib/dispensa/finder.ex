defmodule Dispensa.Finder do
  @moduledoc """
  Find products the way a person writes them: any order, no accents, by name,
  brand, kind or barcode. The simplest and nearest product comes first.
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
  def fits?(food, words) when is_list(words) do
    text = text(food)
    Enum.all?(words, &String.contains?(text, &1))
  end

  def fits?(food, query), do: fits?(food, words(query))

  defp text(food) do
    info = Bands.info(food)

    [
      food["name"],
      food["brand"],
      info.label,
      food["asin"],
      food["barcode"] | food["article_codes"] || []
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" ")
    |> plain()
  end

  @doc "The products that match, best first. Without a word there is nothing to look for."
  def search(foods, query, opts \\ []) do
    case words(query) do
      [] ->
        []

      words ->
        preferred = opts[:preferred] || []
        stock = opts[:stock] || %{}

        for {id, food} <- foods,
            is_nil(food["duplicate_of"]),
            fits?(food, words) do
          {rank(food, words, preferred, (stock[id] || 0) > 0), id, food}
        end
        |> Enum.sort()
        |> Enum.map(&elem(&1, 2))
        |> Enum.take(opts[:limit] || 12)
    end
  end

  # A search for «funghi» means mushrooms before the risotto that has some.
  defp rank(food, words, preferred, home) do
    label = food |> Bands.name(Bands.info(food)) |> plain()
    name = plain(food["name"])
    first = List.first(words)

    {not home, not Enum.all?(words, &String.contains?(label, &1)),
     not (String.starts_with?(label, first) or String.starts_with?(name, first)),
     Stores.outside?(food, preferred), String.length(name)}
  end
end
