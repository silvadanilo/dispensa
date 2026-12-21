defmodule Dispensa.Discovery.Client do
  @moduledoc "Fixed HTTPS sources for the catalogue. No account data or credentials leave the app."
  @index "https://spesaveg.com/api/data/products.csv"
  @fields ~w(code product_name_it product_name brands product_quantity product_quantity_unit quantity serving_quantity_unit serving_size ingredients_text_it ingredients_text ingredients_analysis_tags ingredients_n unknown_ingredients_n labels_tags allergens_tags data_quality_errors_tags nutriments)
  def index_url, do: @index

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
      when host in ["www.koro-shop.it", "world.openfoodfacts.org"] or url == @index ->
        request(url)

      _ ->
        {:error, :unknown_source}
    end
  end

  defp request(url) do
    contact = System.get_env("OFF_CONTACT", "https://" <> System.get_env("PHX_HOST", "localhost"))

    headers = [
      {~c"user-agent", ~c"Dispensa/0.2 (#{contact})"},
      {~c"accept-encoding", ~c"identity"}
    ]

    opts = [
      timeout:
        if(String.starts_with?(url, "https://world.openfoodfacts.org/"), do: 8_000, else: 18_000),
      connect_timeout: 6_000,
      autoredirect: false,
      ssl: :httpc.ssl_verify_host_options(true)
    ]

    case :httpc.request(:get, {String.to_charlist(url), headers}, opts, body_format: :binary) do
      {:ok, {{_, 200, _}, _, body}} when byte_size(body) <= 4_000_000 -> {:ok, body}
      {:ok, {{_, 404, _}, _, _}} -> {:error, :missing}
      {:ok, {{_, 429, _}, _, _}} -> {:error, :rate_limit}
      {:ok, {{_, 503, _}, _, _}} -> {:error, :busy}
      _ -> {:error, :unavailable}
    end
  rescue
    _ -> {:error, :unavailable}
  end
end
