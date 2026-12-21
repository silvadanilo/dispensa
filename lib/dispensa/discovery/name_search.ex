defmodule Dispensa.Discovery.NameSearch do
  @moduledoc """
  Private product previews. The node-wide limiter stores only a time and
  a status, never search terms, account IDs or responses. A search result
  never qualifies a product for publication in the shared catalogue.
  """
  use Agent
  alias Dispensa.{Barcode, Stores}
  alias Dispensa.Discovery.Client

  @spacing 6_500
  @cooldown 300_000

  def start_link(opts), do: Agent.start_link(fn -> nil end, opts)

  def search(store, words), do: search(store, words, &Client.get/1, __MODULE__)

  @doc false
  def search(store, words, get, limiter) do
    with true <- store in Stores.retailers() and valid_words?(words),
         :ok <- reserve(limiter) do
      case get.(Client.search_url(store, words)) do
        {:ok, body} ->
          decode(body, store)

        {:error, :rate_limit} ->
          Agent.update(limiter, fn _ -> {now() + @cooldown, :rate_limit} end)
          {:error, :rate_limit}

        _ ->
          {:error, :unavailable}
      end
    else
      false -> {:error, :invalid}
      error -> error
    end
  end

  defp valid_words?(words) when is_list(words) and length(words) in 1..4 do
    Enum.all?(words, fn word ->
      is_binary(word) and byte_size(word) <= 112 and String.valid?(word) and
        Regex.match?(~r/\A\p{Ll}{3,28}\z/u, word)
    end)
  end

  defp valid_words?(_), do: false
  defp now, do: System.monotonic_time(:millisecond)

  defp reserve(limiter) do
    Agent.get_and_update(limiter, fn state ->
      stamp = now()

      case state do
        {until, reason} when until > stamp -> {{:error, reason}, state}
        _ -> {:ok, {stamp + @spacing, :busy}}
      end
    end)
  end

  defp decode(body, store) when is_binary(body) and byte_size(body) <= 4_000_000 do
    case Jason.decode(body) do
      {:ok, %{"products" => products}} when is_list(products) ->
        drafts =
          for p <- Enum.take(products, 20),
              is_map(p),
              code = p["code"],
              code == Barcode.normalize(code) or page_code?(code),
              stocked?(p, store),
              safe_product?(p),
              draft = Barcode.draft(p, code),
              draft["verdict"] != "blocked",
              String.length(draft["name"]) in 2..90,
              String.length(draft["brand"]) <= 80,
              String.length(draft["ingredients"]) <= 3000,
              do: draft |> Map.put("store", store) |> Map.put("barcode", Barcode.normalize(code))

        {:ok, Enum.uniq_by(drafts, & &1["source"])}

      _ ->
        {:error, :format}
    end
  end

  defp decode(_, _), do: {:error, :format}

  # Some loose goods have long, numeric OFF page IDs. Keep the source URL
  # for private review, never use it as a barcode or rescue a bad GTIN.
  defp page_code?(code) when is_binary(code) and byte_size(code) in 15..24,
    do: Regex.match?(~r/\A[0-9]+\z/, code) and String.trim(code, "0") != ""

  defp page_code?(_), do: false

  def page_reference?(%{
        "barcode" => nil,
        "source" => "https://it.openfoodfacts.org/product/" <> code
      }),
      do: page_code?(code)

  def page_reference?(_), do: false

  defp stocked?(p, store) do
    names = if is_binary(p["stores"]), do: String.split(p["stores"], [",", ";"]), else: []
    retailer = normalize(store)

    Enum.any?(List.wrap(p["stores_tags"]) ++ names, fn name ->
      is_binary(name) and byte_size(name) <= 80 and normalize(name) == retailer
    end)
  end

  defp normalize(name) do
    name
    |> String.downcase()
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{M}+/u, "")
    |> String.trim()
    |> String.replace(~r/[\s'’]+/u, "-")
  end

  defp safe_product?(p) do
    not Enum.any?(~w(product_name_it product_name ingredients_text_it ingredients_text), fn key ->
      value = p[key] || ""

      not is_binary(value) or byte_size(value) > 12_000 or Barcode.blocked?(value) or
        String.contains?(String.downcase(value), "seitan")
    end) and "en:non-vegan" not in List.wrap(p["labels_tags"])
  end
end
