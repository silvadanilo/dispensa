defmodule Dispensa.Discovery.StoreReports do
  @moduledoc """
  Public, unverified hints for the product sheet. Historic price observations
  are informational only and never grant access to a strict shopping filter.
  """
  alias Dispensa.Discovery.Index

  @external_resource "priv/discovery/open_prices.json"
  @prices @external_resource |> File.read!() |> Jason.decode!() |> Enum.group_by(&hd/1)

  def for_food(food, brand) do
    index = Index.reported_stores(food)

    confirmed =
      Map.keys(food["official_stores"] || %{}) ++
        List.wrap(brand && elem(brand, 0)) ++
        (food["receipt_stores"] || []) ++ ["Base", "Altro"]

    off =
      for {shop, url} <- Map.put(food["also_at"] || %{}, food["store"], food["source"]),
          is_binary(url) and
            String.starts_with?(url, [
              "https://it.openfoodfacts.org/",
              "https://world.openfoodfacts.org/"
            ]),
          shop not in index,
          do: shop

    prices =
      for [_, shop, date] <- Map.get(@prices, food["barcode"], []),
          shop not in confirmed,
          do: {shop, date}

    %{off: Enum.sort(off -- confirmed), index: index -- confirmed, prices: prices}
  end
end
