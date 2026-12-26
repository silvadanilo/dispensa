# MIX_ENV=test mix run --no-start scripts/culinary_review.exs tmp/culinary [--meals FILE] [--responses FILE]
Code.require_file("culinary_csv.exs", __DIR__)

defmodule CulinaryReview do
  alias Dispensa.{Bands, Catalog, Culinary, Kitchen}
  alias Dispensa.Culinary.{Neighbors, Semantic}

  def run(args) do
    {opts, [dir]} =
      OptionParser.parse!(args, strict: [responses: :string, meals: :string, benchmark: :boolean])

    foods = Kitchen.catalog("catalog")
    index = Bands.index(foods)
    meals = load(opts[:meals])
    responses = load(opts[:responses])

    if opts[:meals] do
      true = map_size(meals) == map_size(foods)

      true =
        Enum.all?(meals, fn {id, m} ->
          Map.has_key?(foods, id) and m["strict_store"] == nil and
            (m["code"] == foods[id]["barcode"] or
               (m["generated"] == true and id == "off-#{m["code"]}")) and
            m["eligible"] == index[id].eligible and
            m["role"] == if(index[id].role, do: to_string(index[id].role)) and
            Map.has_key?(m, "dish")
        end)
    end

    File.mkdir_p!(dir)

    if opts[:benchmark] do
      result = Neighbors.benchmark(foods)
      File.write!(Path.join(dir, "benchmark.json"), Jason.encode!(result))
      IO.inspect(result, label: "Concordanza sul campione escluso dall’indice")
    end

    neighbors = Neighbors.build(foods)

    queue =
      File.open!(Path.join(dir, "profiles.jsonl"), [:write], fn io ->
        for {_, raw} <- Catalog.source_cards(),
            id = raw["id"],
            f = Map.fetch!(foods, id),
            trial =
              if(opts[:meals],
                do: if(meals[id]["dish"], do: :passed, else: :failed),
                else: :untested
              ),
            p = Culinary.profile(raw, f, index[id], trial),
            :ok = IO.binwrite(io, [Jason.encode!(p), "\n"]),
            p.reasons != [] do
          potential =
            if p.stage in [:unrecognized, :unsound, :cooking, :format, :evidence],
              do: Neighbors.suggest(neighbors, f),
              else: []

          request =
            if p.stage in [:unrecognized, :unsound, :cooking, :format, :evidence],
              do: Semantic.request(f, potential)

          suggestion =
            if r = responses[id] do
              case Semantic.validate(request, r) do
                {:ok, data} -> data
                {:error, why} -> raise "Risposta non valida per #{id} (#{why})"
              end
            end

          group = group(f, p, potential)
          {Map.merge(p, %{group: group, neighbors: potential, suggestion: suggestion}), request}
        end
      end)

    rows =
      Enum.sort_by(queue, fn {p, _} ->
        {p.stores == [], p.evidence != "spesaveg", p.group, p.id}
      end)

    true =
      MapSet.subset?(MapSet.new(Map.keys(responses)), MapSet.new(rows, fn {p, _} -> p.id end))

    requests = for {_, r} <- rows, r, do: r
    review = Enum.map(rows, &elem(&1, 0))

    groups =
      review
      |> Enum.group_by(& &1.group)
      |> Enum.map(fn {group, items} ->
        %{
          group: group,
          count: length(items),
          stores: Enum.count(items, &(&1.stores != [])),
          ids: Enum.map(items, & &1.id)
        }
      end)
      |> Enum.sort_by(&{-&1.stores, -&1.count, &1.group})

    codes = for p <- review, code = Culinary.nutrition_code(p), uniq: true, do: code
    File.write!(Path.join(dir, "priorita.csv"), CulinaryCSV.priorities(review, foods, meals))
    File.write!(Path.join(dir, "prompt.txt"), Semantic.prompt())
    File.write!(Path.join(dir, "nutrition.txt"), Enum.map(codes, &[&1, "\n"]))

    for {file, rows} <- [{"queue", review}, {"groups", groups}, {"requests", requests}] do
      File.write!(Path.join(dir, file <> ".jsonl"), Enum.map(rows, &[Jason.encode!(&1), "\n"]))
    end

    IO.inspect(%{
      catalog: map_size(foods),
      queue: length(review),
      groups: length(groups),
      with_neighbors: Enum.count(review, &(&1.neighbors != [])),
      nutrition: length(codes),
      requests: length(requests),
      responses: map_size(responses),
      trials: map_size(meals)
    })

    IO.inspect(Enum.frequencies_by(review, & &1.reasons), label: "Controlli da risolvere")
  end

  defp group(f, p, neighbors) do
    # Grouping is a work suggestion, never a diagnosis.
    roles =
      for %{role: role, conflicts: [], score: score} <- neighbors,
          score >= 0.4,
          uniq: true,
          do: role

    category = List.last(f["off_categories"] || []) || f["retail_category"]
    # Where taxonomy is missing, keep the unit and the actual label term.
    first_word =
      (f["ingredients"] || "")
      |> Dispensa.Finder.words()
      |> Enum.find(
        &(&1 not in ~w(ingredienti ingredients di da e il la) and String.length(&1) >= 3)
      )

    fallback =
      if first_word, do: "#{f["unit"]} / #{first_word}", else: "#{f["unit"]} / senza lista"

    key =
      case roles do
        [role] -> "ipotesi #{role}"
        _ -> category || fallback
      end

    "#{hd(p.reasons)} / #{key}"
  end

  defp load(nil), do: %{}

  defp load(path) do
    Enum.reduce(File.stream!(path), %{}, fn line, rows ->
      %{"id" => id} = row = Jason.decode!(line)
      if Map.has_key?(rows, id), do: raise("ID ripetuto #{id}")
      Map.put(rows, id, row)
    end)
  end
end

CulinaryReview.run(System.argv())
