defmodule Dispensa.Discovery.Koro do
  @moduledoc """
  Read a small rotating batch of public Italian product pages. The sitemap
  also lists recipes, country selectors and non-food products, so only
  direct, single-pack product slugs are considered. No private endpoints.
  """

  @index "https://www.koro-shop.it/sitemap.xml"
  @sitemap ~r{\Ahttps://www\.koro-shop\.it/sitemap-proxy/[\w-]+/[\w-]+\.xml(?:\.gz)?\z}
  @product ~r{\Ahttps://www\.koro-shop\.it/[a-z0-9-]+-\d+-(?:k?g|m?l)\z}
  @skip ~r{account|checkout|wishlist|admin|store-changer|ersatzteil|cmpscreencustom|-(?:x|miele|whey|collagene)-|/(?:barattolo|shampoo|integratore|detersivo|miele|borraccia|accessori)-}
  @batch 8
  @max_xml 2_000_000

  def scan(cursor, get, pause \\ &Process.sleep/1) when is_integer(cursor) and cursor >= 0 do
    with {:ok, index} <- get.(@index),
         url when is_binary(url) <- Enum.find(locations(index), &Regex.match?(@sitemap, &1)),
         {:ok, body} <- get.(url),
         {:ok, xml} <- decode(body),
         [_ | _] = urls <- products(xml) do
      start = rem(cursor, length(urls))
      batch = Enum.slice(urls, start, @batch)
      next = rem(start + length(batch), length(urls))
      read_batch(batch, get, pause, next)
    else
      {:error, :rate_limit} = err -> err
      _ -> {:error, :koro_sitemap}
    end
  end

  defp locations(xml) do
    for [_, url] <- Regex.scan(~r{<loc>\s*([^<\s]+)\s*</loc>}, xml), do: url
  end

  defp products(xml) do
    locations(xml)
    |> Enum.filter(
      &(byte_size(&1) < 300 and Regex.match?(@product, &1) and not Regex.match?(@skip, &1))
    )
    |> Enum.uniq()
  end

  # Bound the decompressed bytes, independently of the HTTP body limit.
  defp decode(<<31, 139, _::binary>> = compressed) do
    z = :zlib.open()

    try do
      :ok = :zlib.inflateInit(z, 31)
      result = inflate(z, compressed, [], @max_xml)
      :ok = :zlib.inflateEnd(z)
      result
    rescue
      ErlangError -> :invalid
    after
      :zlib.close(z)
    end
  end

  defp decode(xml) when byte_size(xml) <= @max_xml, do: {:ok, xml}
  defp decode(_), do: :invalid

  defp inflate(z, data, acc, left) do
    {state, chunk} = :zlib.safeInflate(z, data)
    left = left - IO.iodata_length(chunk)

    cond do
      left < 0 -> :invalid
      state == :continue -> inflate(z, <<>>, [chunk | acc], left)
      true -> {:ok, IO.iodata_to_binary(Enum.reverse([chunk | acc]))}
    end
  end

  defp read_batch(batch, get, pause, next) do
    results =
      Enum.reduce_while(batch, [], fn url, acc ->
        if acc != [], do: pause.(2_000)

        case get.(url) do
          {:ok, html} -> {:cont, [parse(html, url) | acc]}
          {:error, :rate_limit} -> {:halt, :rate_limit}
          {:error, :missing} -> {:cont, [:skip | acc]}
          _ -> {:cont, [:unavailable | acc]}
        end
      end)

    cond do
      results == :rate_limit -> {:error, :rate_limit}
      Enum.all?(results, &(&1 == :unavailable)) -> {:error, :koro_products}
      Enum.all?(results, &(&1 in [:unavailable, :unknown])) -> {:error, :koro_layout}
      true -> {:ok, results |> Enum.filter(&is_map/1) |> Enum.reverse(), next}
    end
  end

  defp sold_out?(html) do
    json =
      capture(
        html,
        ~r{<script type="application/ld\+json" data-hid="product-jsonld"[^>]*>(.*?)</script>}s
      )

    Regex.match?(
      ~r{"availability"\s*:\s*"https?://schema\.org/(?:OutOfStock|Discontinued)"},
      json
    )
  end

  defp parse(html, url) do
    if String.valid?(html) and capture(html, ~r{<link\s+rel="canonical"\s+href="([^"]+)"}) == url do
      rows =
        for [_, row] <- Regex.scan(~r{<tr\b[^>]*>(.*?)</tr>}s, html),
            [[_, key], [_, value]] <- [Regex.scan(~r{<t[dh]\b[^>]*>(.*?)</t[dh]>}s, row)],
            into: %{},
            do: {plain(key), plain(value)}

      if rows["EAN/GTIN"] && rows["Produttore"] do
        food(html, url, rows)
      else
        :unknown
      end
    else
      :unknown
    end
  end

  defp food(html, url, rows) do
    title =
      html
      |> capture(~r{<h1\b[^>]*>(.*?)</h1>}s)
      |> plain()
      |> String.split("|")
      |> hd()
      |> String.trim()

    with "KoRo" <- rows["Produttore"],
         false <- sold_out?(html),
         true <- String.length(title) in 2..140,
         false <- Dispensa.Barcode.blocked?(rows["Denominazione di vendita"]),
         code when is_binary(code) <- rows["EAN/GTIN"],
         true <- Regex.match?(~r/\A\d{13}\z/, code),
         ingredients when is_binary(ingredients) <- rows["Ingredienti"] || "",
         true <- ingredients == "" or String.length(ingredients) in 2..2400,
         [_, unit] <- Regex.run(~r/^per 100 (g|ml)$/, rows["Valori nutrizionali medi"] || ""),
         size when size != :inconsistent <- pack(rows["Contenuto"], unit),
         kcal when is_number(kcal) <-
           parse_number(
             rows["Valore energetico (in kj/kcal)"],
             ~r/^\d{1,6}(?:[.,]\d{1,6})?\s*\/\s*(\d{1,6}(?:[.,]\d{1,6})?)$/
           ),
         true <- kcal > 0 and kcal <= 900,
         [protein, carbs, fat] <- Enum.map(~w(Proteine Carboidrati Grassi), &grams(rows[&1])),
         true <- Enum.all?([protein, carbs, fat], &(is_number(&1) and &1 >= 0 and &1 <= 100)) do
      %{
        "id" => "kr-" <> code,
        "barcode" => code,
        "source" => url,
        "store" => "KoRo",
        "brand" => "KoRo",
        "name" => title,
        "unit" => unit,
        "pack" => size,
        "kcal" => kcal,
        "protein" => protein,
        "carbs" => carbs,
        "fat" => fat,
        "ingredients" => ingredients,
        "estimated" => false,
        "gluten" => has_gluten?(ingredients),
        "vegan_label" => vegan?(html, title, rows["Denominazione di vendita"] || "")
      }
      |> Dispensa.Culinary.Label.put_sales_name(rows["Denominazione di vendita"])
      |> Map.merge(
        for {key, label, parent} <- [
              {"salt", "Sale", 100},
              {"fiber", "Fibra alimentare", 100},
              {"saturated", "di cui acidi grassi saturi", fat},
              {"sugars", "di cui zuccheri", carbs}
            ],
            n = grams(rows[label]),
            is_number(n) and n <= parent,
            into: %{},
            do: {key, n}
      )
      |> then(fn food ->
        if ingredients == "" and Dispensa.Culinary.Label.staple(food) == [], do: :skip, else: food
      end)
    else
      _ -> :skip
    end
  end

  # Only the product name or an explicit badge counts. Recipe suggestions
  # and navigation links elsewhere on the page often contain "vegan".
  defp vegan?(html, title, description) do
    meta = capture(html, ~r{<meta name="description" content="([^"]*)"})
    name = title <> " " <> description

    not Regex.match?(~r/\bnon[- ]+vegan/iu, name) and
      (Regex.match?(~r/\bvegan[aoei]?\b/iu, name) or
         Regex.match?(~r/✓\s*vegan[aoei]?\s*(?:✓|$)/iu, meta))
  end

  defp pack(text, unit) do
    case Regex.run(~r/^(\d{1,6}(?:[.,]\d{1,6})?)\s*(kg|g|ml|l)$/, text || "") do
      [_, n, u] when (unit == "g" and u in ["kg", "g"]) or (unit == "ml" and u in ["l", "ml"]) ->
        size = round(number(n) * if(u in ["kg", "l"], do: 1000, else: 1))
        if size in 1..50_000, do: size

      [_, _, _] ->
        :inconsistent

      _ ->
        nil
    end
  end

  defp grams(s), do: parse_number(s, ~r/^(\d{1,6}(?:[.,]\d{1,6})?)\s*g$/)

  defp parse_number(s, re) do
    case Regex.run(re, s || "") do
      [_, value] -> number(value)
      _ -> nil
    end
  end

  defp number(s) do
    {n, ""} = s |> String.replace(",", ".") |> Float.parse()
    if n == round(n), do: round(n), else: n
  end

  defp capture(html, re) do
    case Regex.run(re, html) do
      [_, s] -> s
      _ -> ""
    end
  end

  defp has_gluten?(ingredients) do
    cleaned =
      ingredients
      |> String.downcase()
      |> String.replace(
        ~r/\b(?:pu[oò] contenere|potrebbe contenere|tracce di|may contain)\b[^.;\n)]*/u,
        ""
      )
      |> String.replace(~r/\b(?:senza|privo di)\s+glutine\b/u, "")

    Regex.match?(
      ~r/\b(seitan|frumento|grano(?! saraceno)|farro|avena|segale|orzo|glutine)\b/iu,
      cleaned
    )
  end

  defp plain(html) do
    html
    |> String.replace(~r/<[^>]*>/, " ")
    |> String.replace("&nbsp;", " ")
    |> String.replace("&amp;", "&")
    |> String.replace("&#39;", "'")
    |> String.replace("&#x27;", "'")
    |> String.replace("&rsquo;", "’")
    |> String.replace("&lsquo;", "‘")
    |> String.replace("&ndash;", "–")
    |> String.replace("&mdash;", "—")
    |> String.replace("&agrave;", "à")
    |> String.replace("&egrave;", "è")
    |> String.replace("&eacute;", "é")
    |> String.replace("&igrave;", "ì")
    |> String.replace("&ograve;", "ò")
    |> String.replace("&ugrave;", "ù")
    |> String.replace("&quot;", "\"")
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
  end
end
