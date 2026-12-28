defmodule Dispensa.Sources.Importer do
  @moduledoc """
  A small, polite reading of one allowed source: robots.txt first, then its
  sitemaps, then a few recipe pages. One request at a time to a host, at least
  two seconds apart or the crawl delay if longer. Redirects are followed only
  within the host of the source. A site closed to AI crawlers is left alone.

  A source with `"included_by_owner"` is read although it shuts out AI crawlers:
  the rules for our own user agent, or for everyone, still hold.

  A source may give its own `"sitemaps"`, and the `"paths"` (prefixes) where its
  recipes are, instead of the path of its address.

  `opts` takes `:limit` (recipes kept, 15), `:recipes` (recipes read), `:pages`,
  `:known`, the cached facts by URL, which are not fetched again (nil for a page
  without a recipe), and `:keep`, called with what a new page gave.
  It also takes `:get`, `:sleep` and `:date`, so tests use no network.
  `get.(url)` answers `{:ok, status, headers, body}` with lowercase header
  names, or `{:error, reason}`.
  """
  alias Dispensa.Sources.{Page, Record, Robots}

  @agent "DispensaRecipeBot"
  @min_delay 2.0
  # Slugs that promise a tofu, a sweet cream, a breakfast, or a food of the
  # alternatives of the pantry techniques. The first two weigh more.
  @first ~w(tofu mousse pudding budino crema cream custard)
  @wanted ~w(chocolate cioccolat cacao smoothie frullato porridge oat avena breakfast colazione
             granola pancake yogurt chia date datter cashew anacard almond mandorl peanut arachid
             tahin hummus tempeh edamame pesto quinoa farro potato patat tomato pomodor bowl salad
             insalata toast wrap piadina)
  @skipped ~r/etiquetas|(?:category|categoria|tag|author|page|video|image|product|web-stor|attachment)[\w-]*sitemap|sitemap[\w-]*(?:category|tag|author|page)\b/i

  def agent, do: @agent

  @doc """
  `{url, facts}` of the raw pages saved in a directory, one gzip file each: the
  address on the first line, then the HTML. Facts are nil without a recipe.
  """
  def saved(dir) do
    for file <- dir |> Path.join("*.gz") |> Path.wildcard() do
      [url, html] = file |> File.read!() |> :zlib.gunzip() |> String.split("\n", parts: 2)
      url = String.trim(url)
      {url, facts(html, url)}
    end
    |> Enum.uniq_by(&elem(&1, 0))
  end

  defp facts(html, url) do
    with %{} = recipe <- Page.recipe(html), do: Record.facts(recipe, url, html)
  end

  @doc "`%{records, fetched, seen, dropped, mapped, unknown, ignored, errors}` of a source."
  def run(source, opts \\ []) do
    state = %{
      host: bare(URI.parse(source["url"]).host),
      get: opts[:get] || (&Dispensa.Sources.HTTP.get/1),
      sleep: opts[:sleep] || (&Process.sleep/1),
      delay: @min_delay,
      floor: max(source["delay"] || 0, @min_delay),
      asked: false,
      owner: source["included_by_owner"] != nil,
      robots: nil
    }

    stats = %{
      records: [],
      fetched: 0,
      dropped: 0,
      mapped: 0,
      unknown: 0,
      ignored: 0,
      seen: 0,
      stopped: false,
      streak: 0,
      errors: []
    }

    with {:ok, state} <- robots(state, source["url"]),
         {:ok, urls, state} <- pages(state, source) do
      visit(urls, source, state, stats, opts)
    else
      {:error, reason} -> %{stats | errors: [reason]}
    end
  end

  defp robots(state, home) do
    url = home |> URI.parse() |> Map.merge(%{path: "/robots.txt", query: nil}) |> URI.to_string()

    case fetch(state, url) do
      {:ok, body, state} -> ready(state, Robots.parse(body, @agent))
      # No robots.txt closes nothing. Any other failure stops the source.
      {{:status, 404}, state} -> ready(state, Robots.parse("", @agent))
      {reason, _} -> {:error, "robots.txt: #{inspect(reason)}"}
    end
  end

  defp ready(%{owner: false}, %{ai_closed: true}), do: {:error, "closed to AI crawlers"}

  defp ready(state, robots),
    do: {:ok, %{state | robots: robots, delay: max(robots.delay || 0, state.floor)}}

  # At most forty sitemaps, those of recipes or posts first.
  defp pages(state, source) do
    home = URI.parse(source["url"])
    root = "#{home.scheme}://#{home.host}"

    start =
      case source["sitemaps"] || state.robots.sitemaps do
        [] -> for name <- ~w(sitemap_index.xml sitemap.xml wp-sitemap.xml), do: "#{root}/#{name}"
        maps -> maps
      end

    crawl(start, state, [], 40, source)
  end

  defp crawl(queue, state, urls, left, source) when queue == [] or left == 0 do
    case choose(urls, source) do
      [] -> {:error, "no pages in the sitemaps#{if queue != [], do: " read"}"}
      chosen -> {:ok, chosen, state}
    end
  end

  defp crawl([map | queue], state, urls, left, source) do
    case fetch(state, map) do
      {:ok, body, state} ->
        case Page.sitemap(body) do
          {:index, maps} ->
            maps = maps |> Enum.reject(&(&1 =~ @skipped)) |> Enum.sort_by(&priority/1)
            crawl(maps ++ queue, state, urls, left - 1, source)

          {:urls, found} ->
            # One working list of a fallback guess is enough to stop guessing.
            queue = if found == [], do: queue, else: Enum.reject(queue, &guess?/1)
            crawl(queue, state, urls ++ found, left - 1, source)
        end

      {{:status, status}, _} when status in [429, 503] ->
        {:error, "asked to slow down (#{status}) at #{map}"}

      {_, state} ->
        crawl(queue, state, urls, left - 1, source)
    end
  end

  defp guess?(url), do: url =~ ~r{/(?:sitemap_index|sitemap|wp-sitemap)\.xml\z}

  defp priority(url) do
    cond do
      url =~ ~r/recipe|ricett/i -> 0
      url =~ ~r/post|article/i -> 1
      true -> 2
    end
  end

  # Favour sweet creams, breakfasts and tofu; spread the rest by a stable hash.
  defp choose(urls, source) do
    prefixes = source["paths"] || [URI.parse(source["url"]).path || "/"]

    urls
    |> Enum.uniq()
    |> Enum.filter(fn url ->
      path = URI.parse(url).path || "/"

      String.starts_with?(path, prefixes) and path not in prefixes and
        not (path =~
               ~r{\.(?:jpe?g|png|webp|xml)\z|/(?:category|tag|author|categoria|etiquetas-recetas)/}i)
    end)
    |> Enum.sort_by(fn url ->
      slug = String.downcase(URI.parse(url).path || "")

      score =
        2 * Enum.count(@first, &String.contains?(slug, &1)) +
          Enum.count(@wanted, &String.contains?(slug, &1))

      {-score, :erlang.phash2(url)}
    end)
  end

  defp visit(urls, source, state, stats, opts) do
    limit = opts[:limit] || 15
    recipes = opts[:recipes] || :infinity
    pages = opts[:pages] || 30
    date = opts[:date] || Date.to_iso8601(Date.utc_today())
    known = opts[:known] || %{}
    keep = opts[:keep] || fn _, _ -> :ok end

    urls
    |> Enum.reduce_while({state, stats}, fn url, {state, stats} ->
      cond do
        length(stats.records) >= limit or stats.seen >= recipes or stats.fetched >= pages or
            give_up?(stats) ->
          {:halt, {state, stats}}

        Map.has_key?(known, url) ->
          {:cont, {state, found(%{stats | fetched: stats.fetched + 1}, known[url], source, date)}}

        true ->
          {:cont, page(url, source, state, stats, date, keep)}
      end
    end)
    |> elem(1)
    |> Map.update!(:errors, &Enum.reverse/1)
  end

  defp page(url, source, state, stats, date, keep) do
    case fetch(state, url) do
      {:ok, body, state} ->
        facts = facts(body, url)
        keep.(url, facts)
        stats = %{stats | fetched: stats.fetched + 1, streak: 0}
        {state, found(stats, facts, source, date)}

      {reason, state} ->
        stats = %{
          stats
          | stopped: reason in [{:status, 429}, {:status, 503}],
            streak: stats.streak + 1,
            errors: ["#{url}: #{inspect(reason)}" | stats.errors]
        }

        {state, stats}
    end
  end

  defp found(stats, nil, _, _), do: stats

  defp found(stats, facts, source, date),
    do: add(%{stats | seen: stats.seen + 1}, Record.from(facts, source, date))

  # The host asks us to slow down, keeps failing or publishes no recipe data.
  defp give_up?(stats),
    do: stats.stopped or stats.streak >= 5 or (stats.fetched >= 40 and stats.seen == 0)

  defp add(stats, {record, mapping}) do
    stats =
      Enum.reduce([:mapped, :unknown, :ignored], stats, fn key, acc ->
        Map.update!(acc, key, &(&1 + Map.fetch!(mapping, key)))
      end)

    if record,
      do: %{stats | records: stats.records ++ [record]},
      else: %{stats | dropped: stats.dropped + 1}
  end

  # {:ok, body, state}, or {reason, state}.
  defp fetch(state, url, hops \\ 0) do
    cond do
      not ours?(state, url) ->
        {:other_host, state}

      state.robots && not Robots.allowed?(state.robots, url) ->
        {:disallowed, state}

      true ->
        if state.asked, do: state.sleep.(round(state.delay * 1000))
        state = %{state | asked: true}

        case state.get.(url) do
          {:ok, 200, _, body} ->
            {:ok, body, state}

          {:ok, status, headers, _} when status in [301, 302, 303, 307, 308] and hops < 3 ->
            case List.keyfind(headers, "location", 0) do
              {_, to} -> fetch(state, URI.to_string(URI.merge(url, to)), hops + 1)
              nil -> {{:status, status}, state}
            end

          {:ok, status, _, _} ->
            {{:status, status}, state}

          {:error, reason} ->
            {reason, state}
        end
    end
  end

  defp ours?(state, url) do
    uri = URI.parse(url)
    uri.scheme == "https" and is_binary(uri.host) and bare(uri.host) == state.host
  end

  defp bare("www." <> host), do: host
  defp bare(host), do: host
end
