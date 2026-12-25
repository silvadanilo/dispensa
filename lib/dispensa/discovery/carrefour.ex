defmodule Dispensa.Discovery.Carrefour do
  @moduledoc """
  Evidence from the Italian product sitemap. Verify the bundled links again
  against the release's public cards before exposing them to a kitchen.
  """
  alias Dispensa.{Barcode, Kitchen, Stores}

  @path ~r"\Ahttps://www\.carrefour\.it/p/(?:([^/?#\\\s]+)/)?([0-9]{13})\.html\z"u
  @quantity ~r/(?:^|-)([1-9]\d{0,4}(?:[.,]\d{1,3})?)-?(kg|gr|g|ml|cl|lt|l)\z/
  @units %{
    "kg" => {"g", 1000},
    "gr" => {"g", 1},
    "g" => {"g", 1},
    "ml" => {"ml", 1},
    "cl" => {"ml", 10},
    "l" => {"ml", 1000},
    "lt" => {"ml", 1000}
  }

  def listing(url) when is_binary(url) and byte_size(url) <= 1024 do
    with [_, slug, code] <- Regex.run(@path, url),
         ^code <- Barcode.normalize(code),
         text = URI.decode(slug),
         true <- String.valid?(text) do
      {code, String.downcase(text)}
    else
      _ -> nil
    end
  end

  def listing(_), do: nil

  def key(code) when byte_size(code) == 8, do: "00000" <> code
  def key(code), do: code

  # Do not let a valid check digit vouch for a different product. A single
  # pack must be readable independently on both sides, in the same dimension.
  def check(food, slug) do
    # The sitemap describes the sale unit. Its mass can include liquid
    # or peel even if the menu has no dependable edible pack weight.
    pack = food["sale_pack"] || food["pack"]
    brand = words(food["brand"])
    name = words(food["name"]) -- brand
    tokens = words(slug)

    cond do
      food["store"] == "Base" or food["duplicate_of"] != nil ->
        :skip

      brand == [] or name == [] or brand -- tokens != [] or name -- (tokens -- brand) != [] ->
        :identity

      Regex.match?(~r{[/?#\\\x00-\x1f]}u, slug) or Barcode.blocked?(slug) ->
        :identity

      !pack || food["pack_estimated"] || food["net_g"] || food["drained_g"] ->
        :pack

      Regex.match?(~r/\d-?x-?\d|\d-?(?:g|ml|cl|l|kg)-?x|multipack|bipack|confezioni/, slug) ->
        :pack

      quantity(slug) == {food["unit"], pack} ->
        :verified

      true ->
        :pack
    end
  end

  defp words(text) do
    (text || "")
    |> String.downcase()
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{M}/u, "")
    |> String.split(~r/[^a-z0-9]+/, trim: true)
    |> Enum.reject(&(&1 in ~w(di e da al alla del della con il la gli le lo i l d)))
  end

  defp quantity(slug) do
    with [_, amount, unit] <- Regex.run(@quantity, slug) do
      {dimension, factor} = @units[unit]
      {value, ""} = Float.parse(String.replace(amount, ",", "."))
      {dimension, Float.round(value * factor, 3)}
    end
  end

  def snapshot do
    key = {__MODULE__, :snapshot}
    :persistent_term.get(key, nil) || load(key)
  end

  defp load(cache_key) do
    rows =
      Application.app_dir(:dispensa, "priv/discovery/carrefour.json")
      |> File.read!()
      |> Jason.decode!()

    foods = Kitchen.catalog("catalog") |> Map.values() |> Enum.group_by(&key(&1["barcode"]))

    links =
      for [code, date, url] <- rows,
          {ean, slug} <- [listing(url)],
          ean == key(code),
          [%{"barcode" => ^code} = food] <- [foods[ean]],
          {:ok, _} <- [Date.from_iso8601(date)],
          check(food, slug) == :verified,
          into: %{},
          do: {code, %{"url" => url, "date" => date}}

    :persistent_term.put(cache_key, links)
    links
  end

  def apply_to(foods, barcodes) do
    for {code, evidence} <- snapshot(),
        id = barcodes[code],
        %{"barcode" => ^code} = food <- [foods[id]],
        reduce: foods do
      acc ->
        updated =
          food
          |> Stores.associate("Carrefour", evidence["url"])
          |> Map.update(
            "official_stores",
            %{"Carrefour" => evidence},
            &Map.put(&1, "Carrefour", evidence)
          )

        Map.put(acc, id, updated)
    end
  end
end
