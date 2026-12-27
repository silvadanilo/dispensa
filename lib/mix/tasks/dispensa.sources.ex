defmodule Mix.Tasks.Dispensa.Sources do
  @moduledoc """
  Read the allowed sources of `priv/sources.json` into a local cache outside the
  repository: structured facts only, one file for each source. Nothing read is
  approved evidence: `priv/imported_recipes.json` holds only what was reviewed.

      mix dispensa.sources                  # every allowed source
      mix dispensa.sources vegolosi ...     # only these
      mix dispensa.sources --limit 50       # recipes read per source (200 if not said)
      mix dispensa.sources --all            # every page of each source
      mix dispensa.sources --pages DIR      # read DIR/<source id>/*.gz instead, no network
      mix dispensa.sources --prune          # only drop removed sources, no network
      mix dispensa.sources --cookbook FILE  # only write the list of «Ricette vere», no network
      mix dispensa.sources --cookbook FILE --merge OLD.json
                                            # keep from OLD the sites with no cache

  The cache is `$DISPENSA_SOURCES_CACHE`, or `~/.cache/dispensa_sources`. A page
  already there is not fetched again. `--pages` rewrites the cache of each source
  that has a folder: a raw page is its address on the first line, then the HTML, gzipped.

  The list of `--cookbook` is private: the file stays outside the repository, and the
  owner loads it from «Impostazioni».
  """
  use Mix.Task
  alias Dispensa.Sources
  alias Dispensa.Sources.Importer

  @shortdoc "Read structured facts from the allowed recipe sources into a local cache"

  @impl true
  def run(args) do
    {opts, ids} =
      OptionParser.parse!(args,
        strict: [
          limit: :integer,
          all: :boolean,
          pages: :string,
          prune: :boolean,
          cookbook: :string,
          merge: :string
        ]
      )

    Mix.Task.run("compile")
    registry = Sources.read("priv/sources.json")

    cond do
      opts[:prune] ->
        path = "priv/imported_recipes.json"
        Sources.write(Sources.prune(Sources.read(path), registry), path)

      path = opts[:cookbook] ->
        records = list(registry, opts[:merge])
        lines = records |> Enum.map(&Jason.encode!/1) |> Enum.intersperse(",\n")
        File.write!(path, ["[\n", lines, "\n]\n"])
        Mix.shell().info("#{path}: #{length(records)} recipes")

      dir = opts[:pages] ->
        reread(registry, ids, dir)

      true ->
        fetch(registry, ids, opts)
    end
  end

  defp list(registry, nil), do: Sources.cookbook(registry)

  defp list(registry, old),
    do:
      Sources.merge(
        Sources.cookbook(registry),
        Sources.read(old),
        Sources.unread_sites(registry)
      )

  defp chosen(registry, ids),
    do: Enum.filter(Sources.allowed(registry), &(ids == [] or &1["id"] in ids))

  defp reread(registry, ids, dir) do
    File.mkdir_p!(Sources.cache_dir())

    for %{"id" => id} <- chosen(registry, ids), File.dir?(Path.join(dir, id)) do
      pages = Importer.saved(Path.join(dir, id))

      lines =
        for {url, facts} <- pages, do: [Jason.encode!(%{"url" => url, "facts" => facts}), "\n"]

      File.write!(Sources.cache_path(id), lines)
      found = Enum.count(pages, &elem(&1, 1))
      Mix.shell().info("#{id}: pages #{length(pages)}, recipes #{found}")
    end
  end

  defp fetch(registry, ids, opts) do
    chosen = chosen(registry, ids)
    limit = if opts[:all], do: :infinity, else: opts[:limit] || 200
    File.mkdir_p!(Sources.cache_dir())

    # One source per task, all at once: each host is still asked one page at a time.
    chosen
    |> Task.async_stream(&{&1["id"], read(&1, limit)},
      max_concurrency: max(length(chosen), 1),
      timeout: :infinity,
      ordered: false
    )
    |> Enum.each(fn {:ok, result} -> report(result) end)
  end

  defp read(source, limit) do
    path = Sources.cache_path(source["id"])

    Importer.run(source,
      limit: limit,
      recipes: limit,
      pages: if(limit == :infinity, do: :infinity, else: limit + 80),
      known: Sources.cached(source["id"]),
      keep: fn url, facts ->
        line = Jason.encode!(%{"url" => url, "facts" => facts})
        File.write!(path, [line, "\n"], [:append])
      end
    )
  end

  defp report({id, s}) do
    Mix.shell().info(
      "#{id}: pages #{s.fetched}, recipes #{s.seen}, mapped enough #{length(s.records)}, " <>
        "lines mapped #{s.mapped}, unknown #{s.unknown}, ignored #{s.ignored}, " <>
        "errors #{length(s.errors)}#{if s.stopped, do: ", stopped: asked to slow down"}"
    )

    for error <- Enum.take(s.errors, 3), do: Mix.shell().info("  #{error}")
  end
end
