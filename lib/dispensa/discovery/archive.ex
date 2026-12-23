defmodule Dispensa.Discovery.Archive do
  @moduledoc """
  Read-only OFF references. Only an explicit personal form submission can
  turn one into a food. Keep them out of Discovery.snapshot and Oban.
  """
  import Ecto.Query
  alias Dispensa.{Barcode, Repo}

  @size 24

  def search(text, store, preferred, page \\ 0) do
    shops =
      case store do
        "" -> []
        "mine" -> preferred
        shop -> [shop]
      end

    query = from(p in "off_products")

    # A brand match can help find a card, but it never preselects a store.
    query =
      if shops == [] do
        query
      else
        where(
          query,
          [p],
          fragment("? && ?::varchar[]", p.shops, ^shops) or
            fragment("jsonb_exists_any(?->'brand_shops', ?::text[])", p.body, ^shops)
        )
      end

    words =
      text
      |> String.downcase()
      |> String.normalize(:nfd)
      |> String.replace(~r/\p{M}/u, "")
      |> String.split()

    query =
      Enum.reduce(words, query, fn word, q ->
        where(q, [p], fragment("strpos(?, ?) > 0", p.search, ^word))
      end)

    total = Repo.aggregate(query, :count, :code)
    page = page |> max(0) |> min(div(max(total - 1, 0), @size))

    # A known shop first, then the products whose name begins with the search.
    first = List.first(words) || ""

    items =
      Repo.all(
        from p in query,
          order_by: [
            fragment("? = ARRAY['Altro']::varchar[]", p.shops),
            fragment("strpos(?, ?)", p.search, ^first),
            p.code
          ],
          offset: ^(page * @size),
          limit: @size,
          select: p.body
      )

    %{items: items, total: total, page: page, more: (page + 1) * @size < total}
  end

  def draft(item, store, preferred) do
    shops = item["shops"]

    selected =
      case store do
        "mine" -> Enum.find(preferred, &(&1 in shops))
        shop when shop != "" -> if shop in shops, do: shop
        _ -> nil
      end

    Map.merge(item, %{
      "store" => selected || hd(shops),
      "barcode" => Barcode.normalize(item["code"]),
      "source" => "https://it.openfoodfacts.org/product/" <> item["code"]
    })
  end
end
