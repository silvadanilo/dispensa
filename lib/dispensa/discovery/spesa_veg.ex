defmodule Dispensa.Discovery.SpesaVeg do
  @moduledoc """
  Public SpesaVeg catalogue. The sitemap only discovers pages. A CSV row,
  even a negative or inconsistent one, takes precedence over the same EAN.
  """
  alias Dispensa.Barcode
  alias Dispensa.Discovery.{Client, Index}

  @limit 8
  @initial_size 3111
  @loc ~r"<loc>\s*https://spesaveg\.com/prodotto/(\d{8,14})\s*</loc>"

  def refresh(old, get, stamp, pause \\ &Process.sleep/1) do
    csv = csv(old, get)
    site = sitemap(old, get)

    case {csv, site} do
      {{:ok, index, codes}, _} ->
        merge(Map.delete(old, "csv_stale"), index, codes, site, get, stamp, pause)

      {{:error, _}, {:ok, _}} when is_map_key(old, "csv_codes") ->
        # The previous CSV also tells us which codes it quarantined.
        index = Map.take(old["entries"], old["csv_codes"])
        merge(Map.put(old, "csv_stale", true), index, old["csv_codes"], site, get, stamp, pause)

      {error, _} ->
        error
    end
  end

  defp csv(old, get) do
    with {:ok, csv} <- get.(Client.index_url()),
         {:ok, index, codes} <- Index.parse_with_codes(csv) do
      baseline =
        max(old["csv_count"] || map_size(old["entries"] || %{}), map_size(Index.snapshot()))

      if map_size(index) < div(baseline, 2), do: {:error, :incomplete}, else: {:ok, index, codes}
    end
  end

  defp sitemap(old, get) do
    with {:ok, xml} <- get.(Client.sitemap_url()),
         true <-
           String.valid?(xml) and String.contains?(xml, "<urlset ") and
             String.ends_with?(String.trim_trailing(xml), "</urlset>") and
             not String.contains?(xml, ["<!DOCTYPE", "<!ENTITY"]) do
      codes =
        for [_, code] <- Regex.scan(@loc, xml),
            Barcode.normalize(code) == code,
            into: MapSet.new(),
            do: code

      if MapSet.size(codes) >= div(max(old["sitemap_size"] || 0, @initial_size), 2),
        do: {:ok, codes},
        else: :error
    else
      _ -> :error
    end
  end

  defp merge(old, index, codes, site, get, stamp, pause) do
    previous = old["page_checks"] || %{}

    {extras, size} =
      case site do
        {:ok, found} -> {MapSet.to_list(found), MapSet.size(found)}
        :error -> {Map.keys(previous), old["sitemap_size"]}
      end

    missing = extras -- codes
    checks = Map.take(previous, missing)
    pages = Map.take(old["entries"] || %{}, Map.keys(checks))

    queue =
      if site == :error,
        do: [],
        else: Enum.sort_by(missing, &{checks[&1] || 0, &1}) |> Enum.take(@limit)

    {pages, checks} =
      Enum.reduce_while(queue, {pages, checks}, fn code, {pages, checks} ->
        pause.(1000)

        case get.(Client.page_url(code)) do
          {:ok, html} ->
            pages =
              case Index.page(code, html) do
                {:ok, nil} -> Map.delete(pages, code)
                {:ok, entry} -> Map.put(pages, code, entry)
                {:error, _} -> pages
              end

            {:cont, {pages, Map.put(checks, code, stamp)}}

          {:error, _} ->
            {:halt, {pages, Map.put(checks, code, stamp)}}
        end
      end)

    entries = Map.merge(pages, index)

    next =
      Map.merge(old, %{
        "entries" => entries,
        "csv_codes" => codes,
        "csv_count" => map_size(index),
        "page_checks" => checks,
        "sitemap_size" => size,
        "sitemap_stale" => site == :error
      })

    {:ok, next, map_size(entries)}
  end
end
