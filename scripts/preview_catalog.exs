# Public JSONL on standard input. No imports, personal data or Repo.
Code.require_file("culinary_trial.exs", __DIR__)

defmodule PreviewCatalog do
  alias Dispensa.{Bands, Kitchen, Kitchens, Menu}
  alias Dispensa.Discovery.PublicProduct

  def run(args) do
    {opts, []} = OptionParser.parse!(args, strict: [trials: :boolean, details: :boolean])
    Application.put_env(:dispensa, Menu, [])
    Bands.start()
    base = Kitchen.catalog("catalog")

    known =
      for {id, f} <- base, f["barcode"], reduce: %{} do
        acc -> Map.update(acc, key(f["barcode"]), [id], &[id | &1])
      end

    sources = MapSet.new(for {_, f} <- base, f["source"], do: f["source"])

    rows =
      for line <- IO.stream(:stdio, :line) do
        row = Jason.decode!(line)
        decision = PublicProduct.assess(row)
        ref = key(decision.food["barcode"]) || decision.food["id"]
        {row, decision, ref}
      end

    ids = Enum.frequencies_by(rows, &elem(&1, 2))

    candidates =
      Enum.map(rows, fn {row, decision, ref} ->
        identity =
          cond do
            is_nil(ref) -> :missing_or_invalid
            Map.has_key?(known, ref) -> :known
            ids[ref] > 1 -> :duplicate
            is_nil(decision.food["barcode"]) and decision.food["source"] in sources -> :known
            is_nil(decision.food["barcode"]) -> :source_only
            true -> :new
          end

        %{row: row, identity: identity, decision: decision}
      end)

    # A separate, ephemeral catalogue for simulated requests. Never include a
    # duplicate of an existing product, even under a different GTIN padding.
    additions =
      for %{identity: :new, decision: %{stage: :classified, food: f}} <- candidates,
          into: %{},
          do: {f["id"], f}

    foods = Map.merge(base, additions)
    recipes = Kitchen.catalog("recipes")

    kitchen =
      if opts[:trials] do
        Kitchens.planned(Kitchen.initial(), %{"stores" => [], "favour" => []}, ~D[2027-01-11])
      end

    results =
      Enum.map(candidates, fn %{row: row, identity: identity, decision: d} ->
        f = d.food
        id = f["id"]
        info = if d.stage == :classified, do: Bands.info(f)
        eligible = info && info.eligible
        test = opts[:trials] && identity in [:new, :source_only] && eligible
        # A local identity can be tested on its own. Never offer it as a
        # substitute or companion for a different row in the same batch.
        dish =
          if test do
            trial_foods = if identity == :source_only, do: Map.put(base, id, f), else: foods
            CulinaryTrial.trial(kitchen, trial_foods, recipes, id, info, nil)
          end

        status =
          cond do
            identity not in [:new, :source_only] -> identity
            d.stage != :classified -> d.stage
            !eligible -> :ineligible
            !test -> :untested
            dish -> :passed
            true -> :no_meal
          end

        report = %{
          external_id: row["external_id"],
          catalog_ids: Map.get(known, key(f["barcode"]), []),
          existing_stores:
            Map.get(known, key(f["barcode"]), [])
            |> Enum.flat_map(&Dispensa.Stores.outlets(Map.fetch!(base, &1)))
            |> Enum.uniq(),
          storage: row["storage"] || "unknown",
          observation: d.observation,
          name: f["name"],
          status: status,
          identity: identity,
          reasons: d.reasons,
          stage: d.stage,
          route: d.route,
          role: info && info.role,
          nutrition: row["nutrition_issue"] || if(:nutrition in d.reasons, do: "review"),
          dish: dish
        }

        if opts[:details], do: IO.puts(Jason.encode!(report))
        report
      end)

    summary = %{
      rows: length(results),
      prices:
        Enum.sum(
          for r <- results, do: Enum.count(r.observation["offers"], &Map.has_key?(&1, "price"))
        ),
      identities: Enum.frequencies_by(results, & &1.identity),
      nutrition: Enum.frequencies_by(results, &(&1.nutrition || "parsed")),
      outcomes: Enum.frequencies_by(results, & &1.status),
      issues: results |> Enum.flat_map(& &1.reasons) |> Enum.frequencies(),
      stages: Enum.frequencies_by(results, & &1.stage),
      roles: results |> Enum.filter(& &1.role) |> Enum.frequencies_by(& &1.role)
    }

    IO.puts(Jason.encode!(summary))
  end

  defp key(nil), do: nil
  defp key(code), do: String.trim_leading(code, "0")
end

PreviewCatalog.run(System.argv())
