defmodule Mix.Tasks.Dispensa.Sources do
  @moduledoc """
  Read the allowed sources of `priv/sources.json` into a local cache outside the
  repository: structured facts only, one file for each source. Nothing read is
  approved evidence: `priv/imported_recipes.json` holds only what was reviewed.

      mix dispensa.sources                  # every allowed source
      mix dispensa.sources vegolosi ...     # only these
      mix dispensa.sources --limit 50       # recipes read per source (at most 200)
      mix dispensa.sources --prune          # only drop removed sources, no network
      mix dispensa.sources --cookbook FILE  # only write the list of «Ricette vere», no network

  The cache is `$DISPENSA_SOURCES_CACHE`, or `~/.cache/dispensa_sources`. A page
  already there is not fetched again.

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
      OptionParser.parse!(args, strict: [limit: :integer, prune: :boolean, cookbook: :string])

    Mix.Task.run("compile")
    registry = Sources.read("priv/sources.json")

    cond do
      opts[:prune] ->
        path = "priv/imported_recipes.json"
        Sources.write(Sources.prune(Sources.read(path), registry), path)

      path = opts[:cookbook] ->
        records = Sources.cookbook(registry)
        lines = records |> Enum.map(&Jason.encode!/1) |> Enum.intersperse(",\n")
        File.write!(path, ["[\n", lines, "\n]\n"])
        Mix.shell().info("#{path}: #{length(records)} recipes")

      true ->
        fetch(registry, ids, opts)
    end
  end

  defp fetch(registry, ids, opts) do
    chosen =
      Enum.filter(Sources.allowed(registry), &(ids == [] or &1["id"] in ids))

    limit = min(opts[:limit] || 200, 200)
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
      pages: limit + 80,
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
