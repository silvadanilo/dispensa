defmodule Dispensa.Imports.Identities do
  @moduledoc """
  Private receipt references to retailer products that are not foods yet.
  Only exact identities bridge these two catalogues. A receipt description
  is never used to transfer nutrition or to convert an amount into grams.
  """
  alias Dispensa.{Imports, Stores}
  alias Dispensa.Imports.{Recovery, Review}

  # Resolve old links on read, including when a later public release or a
  # private label supplies the food. Do not write during preview, manufacture
  # a price basis, or move stock. Ambiguous identities stay unresolved.
  def resolve(body, foods) do
    has_aliases? = is_map(body["receipt_aliases"]) and map_size(body["receipt_aliases"]) > 0
    has_imports? = is_map(body["imports"]) and map_size(body["imports"]) > 0

    if not has_aliases? and not has_imports? do
      body
    else
      targets = targets(foods)

      resolve_links = fn links ->
        Map.new(links, fn {key, id} -> {key, targets[id] || id} end)
      end

      body
      |> when_present("receipt_aliases", resolve_links)
      |> when_present("imports", fn imports ->
        Map.new(imports, fn {ref, entry} ->
          {ref, when_present(entry, "links", resolve_links)}
        end)
      end)
    end
  end

  defp targets(foods) do
    {base_foods, base_targets} = base_targets()

    if foods === base_foods do
      base_targets
    else
      for {id, food} <- foods,
          !food["duplicate_of"],
          key = Recovery.identity_id(food),
          reduce: %{} do
        acc -> Map.update(acc, key, id, fn _ -> nil end)
      end
    end
  end

  defp base_targets do
    key = {__MODULE__, :base_targets}

    case :persistent_term.get(key, nil) do
      nil ->
        foods = Dispensa.Kitchen.catalog("catalog")

        targets =
          for {id, food} <- foods,
              !food["duplicate_of"],
              k = Recovery.identity_id(food),
              reduce: %{} do
            acc -> Map.update(acc, k, id, fn _ -> nil end)
          end

        pair = {foods, targets}
        :persistent_term.put(key, pair)
        pair

      pair ->
        pair
    end
  end

  defp when_present(map, key, fun) do
    if is_map(map[key]), do: Map.update!(map, key, fun), else: map
  end

  def prepare(rows, identities, aliases, store) do
    suggestions = Recovery.suggestions(rows, identities, store)

    for row <- rows do
      remembered = remembered(row, identities, aliases, store)
      ids = Map.get(suggestions, row.key, [])

      if remembered do
        # A previous explicit choice takes precedence over estimates with
        # similar names. It cannot enter the batch of stock movements.
        row
        |> Map.merge(%{match: :identity, candidates: [], warnings: []})
        |> Map.put(:identities, Enum.uniq([remembered | ids]))
      else
        Map.put(row, :identities, ids)
      end
    end
  end

  defp remembered(row, identities, aliases, store) do
    with true <- row.match not in [:excluded, :barcode, :alias],
         true <- row.lines != [] and is_nil(row.product["barcode_candidate"]),
         [id] <- Enum.uniq(Enum.map(row.lines, &aliases[Review.alias_key(store, &1["raw"])])),
         %{} = item <- identities[id],
         true <- allowed?(row, item, store) do
      id
    else
      _ -> nil
    end
  end

  def allowed?(row, item, store) do
    store in Stores.retailers() and store in Stores.outlets(item) and
      row.lines != [] and row.match != :excluded and row.product["expense_only"] != true and
      is_nil(row.product["barcode_candidate"]) and
      Enum.all?(~w(barcode pack unit), fn k ->
        is_nil(row.product[k]) or row.product[k] == item[k] or
          (k != "barcode" and is_nil(item[k]))
      end)
  end

  # Used only when the user explicitly saves a receipt. A saved abbreviation
  # may be reused, but the absence of one never authorizes a fuzzy link.
  def remember_links(body, ref, rows, store) do
    entry = Imports.entry(body, ref)
    aliases = Imports.aliases(body)

    links =
      for %{match: :identity, identities: [id | _]} = row <- rows,
          !entry["links"][row.key],
          !entry["for_others"][row.key],
          !entry["expense_only"][row.key],
          row.lines != [],
          Enum.all?(row.lines, &(aliases[Review.alias_key(store, &1["raw"])] == id)),
          into: %{},
          do: {row.key, id}

    if links == %{} do
      {:ok, body}
    else
      {:ok, put_in(body, ["imports", ref, "links"], Map.merge(entry["links"] || %{}, links))}
    end
  end
end
