# Public JSONL on standard input. No imports, personal data or Repo.
Code.require_file("culinary_trial.exs", __DIR__)

defmodule PreviewCatalog do
  alias Dispensa.{Bands, Kitchen, Kitchens, Menu}
  alias Dispensa.Discovery.{PublicProduct, Retail}

  def run(args) do
    {opts, []} = OptionParser.parse!(args, strict: [trials: :boolean, details: :boolean])
    Application.put_env(:dispensa, Menu, [])
    Bands.start()
    base = Kitchen.catalog("catalog")

    # Incomplete products are searchable too, but must never enter trial meals.
    pending = Dispensa.Catalog.pending()
    catalog = Map.merge(pending, base)

    known =
      for {id, f} <- catalog, reduce: %{} do
        acc -> Map.update(acc, key(f["barcode"]) || id, [id], &[id | &1])
      end

    sources =
      for {id, f} <- catalog, is_binary(f["source"]), is_nil(f["review_source"]), reduce: %{} do
        acc -> Map.update(acc, f["source"], [id], &[id | &1])
      end

    inputs = IO.stream(:stdio, :line) |> Enum.map(&Jason.decode!/1)

    raw_rows =
      inputs
      |> Enum.with_index(fn row, i -> Map.put(row, :input_index, i) end)
      |> Dispensa.Discovery.RetailLabels.expand()

    split =
      for {i, n} <- Enum.frequencies_by(raw_rows, & &1.input_index),
          n > 1,
          into: MapSet.new(),
          do: i

    normalized =
      raw_rows |> Enum.map(&Retail.normalize/1) |> Dispensa.Discovery.RetailCollisions.separate()

    rows =
      for {raw, normalized_row} <- Enum.zip(raw_rows, normalized) do
        row = Dispensa.Discovery.RetailStaples.estimate(normalized_row, base)

        decision =
          row
          |> Retail.classify(PublicProduct.assess_retail(row))
          |> Map.put(:observation, Dispensa.Discovery.Observation.from(raw))

        ref = key(decision.food["barcode"]) || decision.food["id"]
        {row, decision, ref}
      end

    ids = Enum.frequencies_by(rows, &elem(&1, 2))

    candidates =
      Enum.map(rows, fn {row, decision, ref} ->
        matched =
          known[ref] ||
            if(is_nil(decision.food["barcode"]), do: sources[decision.food["source"]]) || []

        identity =
          cond do
            is_nil(ref) -> :missing_or_invalid
            matched != [] -> :known
            ids[ref] > 1 -> :duplicate
            is_nil(decision.food["barcode"]) -> :source_only
            true -> :new
          end

        %{row: row, identity: identity, decision: decision, matched: matched}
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
      Enum.map(candidates, fn %{row: row, identity: identity, decision: d, matched: matched} ->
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
          input_index: row.input_index,
          external_id: row["external_id"],
          barcode: f["barcode"],
          catalog_ids: matched,
          pending_ids: Enum.filter(matched, &Map.has_key?(pending, &1)),
          existing_stores:
            matched
            |> Enum.flat_map(&Dispensa.Stores.outlets(Map.fetch!(catalog, &1)))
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

        if opts[:details] do
          details =
            if row.input_index in split do
              Map.put(report, :assortment, %{
                original: row["source_title"],
                values: Map.take(row, ~w(kcal protein carbs fat unit unit_inferred storage))
              })
            else
              report
            end

          IO.puts(Jason.encode!(details))
        end

        report
      end)

    summary = %{
      rows: length(results),
      inputs: length(inputs),
      prices:
        Enum.sum(
          for r <- Enum.uniq_by(results, & &1.input_index),
              do: Enum.count(r.observation["offers"], &Map.has_key?(&1, "price"))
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
