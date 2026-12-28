defmodule Dispensa.Sources do
  @moduledoc """
  The registry of external recipe sites (`priv/sources.json`) and the facts
  imported from them (`priv/imported_recipes.json`). The permission is the
  owner's statement; the original link of each recipe is always kept.

  What is read of the sites stays in a cache outside the repository, and proves
  nothing. The records of `priv/imported_recipes.json` are those somebody
  compared with the page: only an `approvata` one is a source of
  `Dispensa.Corpus`, and its forms are those that have their function in it.
  """

  alias Dispensa.Sources.{Amount, Course, Mapping, Record, Vegan}

  @fields ~w(id source url title kind taste forms blended revision date status reviewed reviewer)

  # «40+ Vegan Super Bowl Recipes» is a page about many recipes.
  @roundup ~r/^(the )?\d+\+? .*\b(recipes|ideas|ricette|idee)\b/iu
  # The same in Italian, courses and menus, and what is not to eat; «3 ingredienti» starts a real recipe.
  @raccolta ~r/\A(?:come fare )?\d+\s+(?!ingredient)\p{L}{3}|\b\d+\s+(?:\p{L}+\s+)?(?:ricette|idee|modi)\b|\bricette da provare\b|\A(?:due|tre|quattro|cinque)\s+(?:insalate|tartine|salse|ricette|idee)\b|\Aricette\s|\bcors[oi] di cucina\b|\Amen[uù]\s|\babbronzant|\bdetersiv|\bsapon[ei]\b|\bper (?:il viso|i capelli)\b/iu

  @doc "The registry as written."
  def registry, do: read(registry_path())

  def registry_path, do: Application.app_dir(:dispensa, "priv/sources.json")
  def records_path, do: Application.app_dir(:dispensa, "priv/imported_recipes.json")

  @doc "The sources that may be fetched."
  def allowed(registry), do: Enum.filter(registry["sources"], &(&1["status"] == "allowed"))

  @doc "The imported records whose source is still allowed."
  def records(records \\ read(records_path()), registry \\ registry()),
    do: prune(records, registry)

  @doc "The approved ones, the only records that prove a swap."
  def approved(records \\ records()), do: Enum.filter(records, &(&1["status"] == "approvata"))

  @doc """
  `%{url, title, site}` of the approved records among these source ids, to show
  the recipes a swap rests on. A recipe written in this repository has no link.
  """
  def links(ids, records \\ approved(), registry \\ registry()) do
    sites = Map.new(registry["sources"], &{&1["id"], &1["site"]})

    for r <- records,
        r["id"] in ids,
        do: %{url: r["url"], title: r["title"], site: sites[r["source"]]}
  end

  @doc "Records without those of a source that is removed, held or unknown."
  def prune(records, registry) do
    ids = MapSet.new(allowed(registry), & &1["id"])
    Enum.filter(records, &MapSet.member?(ids, &1["source"]))
  end

  @doc "Writes records, one per line and in a stable order, only the known fields."
  def write(records, path) do
    lines =
      records
      |> Enum.sort_by(&{&1["source"], &1["url"]})
      |> Enum.map(fn record ->
        fields = for key <- @fields, do: [Jason.encode!(key), ":", Jason.encode!(record[key])]
        ["{", Enum.intersperse(fields, ","), "}"]
      end)

    File.write!(path, ["[\n", Enum.intersperse(lines, ",\n"), "\n]\n"])
  end

  @doc "Records as external sources of a corpus manifest."
  def manifest_entries(records) do
    for r <- records do
      %{
        "id" => r["id"],
        "revision" => r["revision"],
        "taste" => r["taste"],
        "ingredients" => r["forms"],
        "blended" => r["blended"]
      }
    end
  end

  @doc "Where the facts read of the sources are cached, outside the repository."
  def cache_dir,
    do: System.get_env("DISPENSA_SOURCES_CACHE") || Path.expand("~/.cache/dispensa_sources")

  def cache_path(id), do: Path.join(cache_dir(), "#{id}.jsonl")

  @doc "The cached facts of a source by URL, nil for a page without a recipe."
  def cached(id) do
    case File.read(cache_path(id)) do
      {:ok, text} ->
        for line <- String.split(text, "\n", trim: true),
            {:ok, %{"url" => url, "facts" => facts}} <- [Jason.decode(line)],
            into: %{},
            do: {url, facts}

      {:error, _} ->
        %{}
    end
  end

  @doc """
  The cached recipes of the allowed sources as `Dispensa.Cookbook` lists them: no text,
  in `amounts` the grams of the forms whose amount is known, for the whole recipe,
  in `minutes`, `serves`, `tools` and `keeps` what `Dispensa.Sources.Practical` found,
  and in `more` only how many ingredients were not recognised.
  """
  def cookbook(registry) do
    for source <- allowed(registry),
        {_, %{} = facts} <- cached(source["id"]),
        {:ok, entry} <- [entry(facts, source)] do
      entry
    end
    |> Enum.uniq_by(& &1["url"])
    |> Enum.sort_by(& &1["id"])
  end

  @doc """
  What the list does with the cached facts of a page: `{:ok, entry}`,
  `{:not_vegan, line}` or `:dropped`. An Italian recipe is browsed also when too
  little of it was recognised, marked `partial`.
  """
  def entry(facts, source) do
    {complete, read} = Record.from(facts, source, "")
    several? = facts["several"] == true

    record =
      cond do
        complete ->
          complete

        source["language"] == "it" and facts["title"] != "" and read.forms != [] ->
          Record.record(facts, read, source, "")

        true ->
          nil
      end

    cond do
      record == nil or roundup?(record["title"], source) ->
        :dropped

      line = facts["animal"] || Vegan.culprit(facts["names"]) ->
        {:not_vegan, line}

      true ->
        extra = %{
          "partial" => (several? or complete == nil) || nil,
          "course" => Course.of(to_string(facts["category"])),
          "amounts" => if(not several?, do: amounts(facts, read))
        }

        extra =
          if several?,
            do: extra,
            else: Map.merge(extra, Map.take(facts, ~w(minutes serves tools keeps)))

        {:ok,
         record
         |> Map.take(~w(id url kind taste forms))
         |> Map.merge(%{
           "title" => clean_title(record["title"], source["site"]),
           "site" => source["site"],
           "language" => source["language"],
           "more" => read.unknown
         })
         |> Map.merge(Map.reject(extra, fn {_, value} -> is_nil(value) end))}
    end
  end

  # The grams of each form. A form with a line that cannot be weighed has none,
  # unless that line is only a little («q.b.»).
  defp amounts(%{"names" => names, "measures" => measures}, %{by_line: forms})
       when length(measures) == length(names) do
    found =
      [names, measures, forms]
      |> Enum.zip()
      |> Enum.filter(fn {_, _, form} -> form end)
      |> Enum.group_by(&elem(&1, 2), fn {name, measure, form} ->
        if not two_foods?(name), do: Amount.grams(measure, form, name)
      end)

    amounts =
      for {form, grams} <- found,
          Enum.all?(grams, &is_number/1),
          total = rounded(Enum.sum(grams)),
          total > 0 and total <= 20_000,
          into: %{},
          do: {form, total}

    if amounts != %{}, do: amounts
  end

  defp amounts(_, _), do: nil

  # «farina e semola 200 g»: whose amount it is cannot be said.
  defp two_foods?(name) do
    parts = String.split(name, ~r/\s+(?:e|ed|and|&|\+)\s+|\s*\+\s*/iu, trim: true)

    length(parts) > 1 and
      parts |> Enum.map(&Mapping.line/1) |> Enum.filter(&is_binary/1) |> Enum.uniq() |> length() >
        1
  end

  defp rounded(grams) when grams < 5, do: Float.round(grams / 1, 1)
  defp rounded(grams), do: round(grams)

  defp roundup?(title, source),
    do: title =~ @roundup or (source["language"] == "it" and title =~ @raccolta)

  @doc """
  A title without what the site adds after it: its own name and what follows, a section
  after «|», «Video ricetta» and «Veg blogger», a guest's page. A dash that belongs to the title stays.
  """
  def clean_title(title, site) do
    name = site |> String.split(~r/[^\p{L}\p{N}]+/u, trim: true) |> Enum.join("\\W*")

    title
    |> String.split(" | ")
    |> hd()
    |> String.replace(Regex.compile!("\\s+[-–—]\\s*#{name}(?!\\p{L}).*\\z", "iu"), "")
    |> String.replace(
      ~r/\s*(?:[-–—]\s*(?:(?:ricetta|le\s+ricette\s+dei)[-–—\s]*)?)?veg\W*blog+ers?\b.*\z/iu,
      ""
    )
    |> String.replace(~r/\s+[-–—]\s*video(?:\s+ricetta)?\s*\z/iu, "")
    |> String.trim()
  end

  @doc """
  The list with the entries of an older one for the sites that were not read this
  time: those of `sites`, by name.
  """
  def merge(records, old, sites) do
    (records ++ Enum.filter(old, &(&1["site"] in sites)))
    |> Enum.uniq_by(& &1["url"])
    |> Enum.sort_by(& &1["id"])
  end

  @doc "The names of the allowed sites with nothing in the cache."
  def unread_sites(registry) do
    for source <- allowed(registry),
        not File.exists?(cache_path(source["id"])),
        do: source["site"]
  end

  def read(path), do: path |> File.read!() |> Jason.decode!()
end
