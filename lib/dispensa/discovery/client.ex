defmodule Dispensa.Discovery.Client do
  @moduledoc "Fixed HTTPS sources for the catalogue. No account data or credentials leave the app."
  @index "https://spesaveg.com/api/data/products.csv"
  @sitemap "https://spesaveg.com/sitemap.xml"
  @fields ~w(code product_name_it product_name generic_name_it generic_name brands product_quantity product_quantity_unit quantity serving_quantity_unit serving_size ingredients_text_it ingredients_text ingredients_analysis_tags ingredients_n unknown_ingredients_n labels_tags allergens_tags traces_tags categories_tags packaging_tags conservation_conditions conservation_conditions_it packaging_text_it data_quality_errors_tags nutrition_data_per nutrition_data_prepared nutriments)
  def index_url, do: @index

  def sitemap_url, do: @sitemap
  def page_url(code), do: "https://spesaveg.com/prodotto/" <> code

  def product_url(code) do
    "https://world.openfoodfacts.org/api/v2/product/#{code}.json?fields=#{Enum.join(@fields, ",")}"
  end

  # The v2 search endpoint only supports structured filters. Use the
  # keyword endpoint and verify each retailer again on the returned product.
  def search_url(store, words) do
    query =
      URI.encode_query(
        search_simple: 1,
        action: "process",
        json: 1,
        search_terms: Enum.join(words, " "),
        cc: "it",
        lc: "it",
        tagtype_0: "stores",
        tag_contains_0: "contains",
        tag_0: store,
        page_size: 20,
        fields: Enum.join(["stores_tags", "stores" | @fields], ",")
      )

    "https://world.openfoodfacts.org/cgi/search.pl?" <> query
  end

  def get(url) do
    case URI.parse(url) do
      %URI{scheme: "https", host: host, port: 443, userinfo: nil}
      when host in ["www.koro-shop.it", "world.openfoodfacts.org"] or url in [@index, @sitemap] ->
        request(url)

      %URI{host: "spesaveg.com"} ->
        with "https://spesaveg.com/prodotto/" <> code <- url,
             ^code <- Dispensa.Barcode.normalize(code) do
          request(url)
        else
          _ -> {:error, :unknown_source}
        end

      _ ->
        {:error, :unknown_source}
    end
  end

  @max_bytes 4_000_000

  # Zero Touch, no credentials. Restrict both the service and its target.
  def amazon(path) when is_binary(path) do
    if Regex.match?(
         ~r"\A(?:s\?k=[a-z+]{4,60}&(?:i=amazonfresh&almBrandId=QW1hem9uIEZyZXNo&)?|dp/[A-Z0-9]{10}\?(?:almBrandId=QW1hem9uIEZyZXNo&)?)language=it_IT\z",
         path
       ) do
      request(
        "https://api.anakin.io/v1/url-scraper/scrape",
        Jason.encode!(%{url: "https://www.amazon.it/" <> path})
      )
    else
      {:error, :unknown_source}
    end
  end

  defp request(url, payload \\ nil) do
    uri = URI.parse(url)
    contact = System.get_env("OFF_CONTACT", "https://" <> System.get_env("PHX_HOST", "localhost"))
    path = (uri.path || "/") <> if(uri.query, do: "?" <> uri.query, else: "")

    headers =
      if payload do
        [
          {"user-agent", "Dispensa/0.2"},
          {"content-type", "application/json"},
          {"accept-encoding", "identity"}
        ]
      else
        [{"user-agent", "Dispensa/0.2 (#{contact})"}, {"accept-encoding", "identity"}]
      end

    timeout =
      cond do
        payload -> 35_000
        uri.host == "world.openfoodfacts.org" -> 8_000
        true -> 18_000
      end

    deadline = System.monotonic_time(:millisecond) + timeout

    opts = [
      mode: :passive,
      protocols: [:http1],
      transport_opts: [cacerts: :public_key.cacerts_get(), timeout: 6_000, send_timeout: 6_000]
    ]

    with {:ok, conn} <- Mint.HTTP.connect(:https, uri.host, 443, opts) do
      try do
        method = if payload, do: "POST", else: "GET"

        with {:ok, next, ref} <- Mint.HTTP.request(conn, method, path, headers, payload),
             {:ok, status, body} <- receive_response(next, ref, deadline, nil, [], 0) do
          case status do
            200 -> {:ok, body}
            404 -> {:error, :missing}
            status when status in [402, 429] -> {:error, :rate_limit}
            503 -> {:error, :busy}
            _ -> {:error, :unavailable}
          end
        else
          _ -> {:error, :unavailable}
        end
      after
        Mint.HTTP.close(conn)
      end
    else
      _ -> {:error, :unavailable}
    end
  rescue
    _ -> {:error, :unavailable}
  end

  defp receive_response(conn, ref, deadline, status, chunks, size) do
    remaining = deadline - System.monotonic_time(:millisecond)

    if remaining > 0 do
      case Mint.HTTP.recv(conn, 0, remaining) do
        {:ok, next, events} ->
          case consume(events, ref, status, chunks, size) do
            {:cont, code, acc, bytes} -> receive_response(next, ref, deadline, code, acc, bytes)
            result -> result
          end

        {:error, _conn, _reason, events} when is_list(events) and events != [] ->
          case consume(events, ref, status, chunks, size) do
            {:ok, _, _} = ok -> ok
            _ -> :error
          end

        _ ->
          :error
      end
    else
      :error
    end
  end

  defp consume(events, ref, status, chunks, size) do
    Enum.reduce_while(events, {:cont, status, chunks, size}, fn
      {:status, ^ref, code}, {:cont, _, acc, bytes} ->
        if code == 200,
          do: {:cont, {:cont, code, acc, bytes}},
          else: {:cont, {:cont, code, [], 0}}

      {:headers, ^ref, _}, state ->
        {:cont, state}

      {:data, ^ref, _data}, {:cont, code, acc, bytes} when code != 200 and not is_nil(code) ->
        {:cont, {:cont, code, acc, bytes}}

      {:data, ^ref, data}, {:cont, code, acc, bytes} when bytes + byte_size(data) <= @max_bytes ->
        {:cont, {:cont, code, [data | acc], bytes + byte_size(data)}}

      {:done, ^ref}, {:cont, code, acc, _} when is_integer(code) ->
        body = if code == 200, do: acc |> Enum.reverse() |> IO.iodata_to_binary(), else: ""
        {:halt, {:ok, code, body}}

      _, _ ->
        {:halt, :error}
    end)
  end
end
