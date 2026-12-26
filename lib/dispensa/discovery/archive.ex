defmodule Dispensa.Discovery.Archive do
  @moduledoc """
  Read-only OFF references. Only an explicit personal form submission can
  turn one into a food. Keep them out of Discovery.snapshot and Oban.
  """
  import Ecto.Query
  alias Dispensa.{Barcode, Finder, Repo}
  alias Dispensa.Discovery.{Carrefour, StoreBrands}

  @size 24

  def search(text, store, preferred, page \\ 0) do
    Dispensa.Performance.measure(:archive, fn -> do_archive(text, store, preferred, page) end)
  end

  defp do_archive(text, store, preferred, page) do
    shops =
      case store do
        "" -> []
        "mine" -> preferred
        shop -> [shop]
      end

    query = from(p in "off_products")

    # Unverified hints are searchable but never preselect a store.
    query =
      if shops == [] do
        query
      else
        official = if "Carrefour" in shops, do: Map.keys(Carrefour.snapshot()), else: []
        verified = StoreBrands.archive_codes(shops) ++ official

        where(
          query,
          [p],
          p.code in ^verified or fragment("? && ?::varchar[]", p.shops, ^shops) or
            fragment("jsonb_exists_any(?->'brand_shops', ?::text[])", p.body, ^shops)
        )
      end

    words =
      text
      |> String.downcase()
      |> String.normalize(:nfd)
      |> String.replace(~r/\p{M}/u, "")
      |> String.split()

    query = Enum.reduce(words, query, &matching(&2, &1))

    total = Repo.aggregate(query, :count, :code)
    page = page |> max(0) |> min(div(max(total - 1, 0), @size))

    # A known shop first, then the products whose name begins with the search.
    first = List.first(words) || ""
    root = Finder.stem(first) || first

    items =
      Repo.all(
        from p in query,
          order_by: [
            fragment("? = ARRAY['Altro']::varchar[]", p.shops),
            fragment(
              "coalesce(nullif(strpos(?, ?), 0), strpos(?, ?))",
              p.search,
              ^first,
              p.search,
              ^root
            ),
            p.code
          ],
          offset: ^(page * @size),
          limit: @size,
          select: p.body
      )

    %{
      items: Enum.map(items, &archive_item/1),
      total: total,
      page: page,
      more: (page + 1) * @size < total
    }
  end

  defp archive_item(row) do
    item = StoreBrands.archive_item(row)

    if Carrefour.snapshot()[item["code"]] do
      shops = Enum.uniq((item["shops"] -- ["Altro"]) ++ ["Carrefour"])
      hints = (item["brand_shops"] || []) -- shops

      Map.merge(item, %{
        "shops" => shops,
        "verified_catalog" => "Carrefour",
        "brand_shops" => if(hints != [], do: hints)
      })
    else
      item
    end
  end

  # The word as typed or, as a whole word, its singular or plural.
  defp matching(query, word) do
    case Finder.stem(word) do
      s when is_nil(s) or s == word ->
        where(query, [p], fragment("strpos(?, ?) > 0", p.search, ^word))

      stem ->
        pattern = "\\m#{stem}(h?[aeio]+)?\\M"

        where(
          query,
          [p],
          fragment(
            "strpos(?, ?) > 0 AND (strpos(?, ?) > 0 OR ? ~ ?)",
            p.search,
            ^stem,
            p.search,
            ^word,
            p.search,
            ^pattern
          )
        )
    end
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
