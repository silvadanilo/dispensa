defmodule Dispensa.Catalog do
  @moduledoc """
  Public, bundled products only. Build the release from JSON and the current
  menu rules. No discovery, user data or database access during assembly.
  """
  @filename "catalog.etf"

  alias Dispensa.{Bands, Equivalents, Finder, Kitchen, Planner}
  alias Dispensa.DynamicRecipes.Ingredients

  @indexes %{
    {Bands, :base_index} => "bands.etf",
    {Ingredients, :base_cache} => "ingredients.etf",
    {Planner, :base_suggestible} => "suggestible.etf",
    {Equivalents, :scores} => "scores.etf",
    {Finder, :base_index} => "search.etf",
    {Dispensa.Plan, :base_containing} => "exclusions.etf"
  }

  def index_keys, do: Map.keys(@indexes)

  # Store annotations change availability, not culinary roles or ingredients.
  # Never use this comparison for shop filters, scoring or prices.
  @outlets ~w(store also_at index_stores index_source official_stores)
  def same_label?(food, food), do: true

  def same_label?(food, base) when is_map(food) and is_map(base),
    do: Map.drop(food, @outlets) === Map.drop(base, @outlets)

  def same_label?(_, _), do: false

  # Always run inside the release build. Only the public, immutable indexes
  # below may be bundled. Each is decoded on demand in a fresh node.
  def bundle!(priv) do
    foods = Kitchen.catalog("catalog")
    write!(priv, foods)
    {id, sample} = Enum.at(foods, 0)
    Planner.suggestible_food?(id, sample)
    Ingredients.eligible?(sample)
    Bands.index(foods)
    Equivalents.estimate(sample, :direct)
    Finder.prepare(foods)
    Dispensa.Plan.base_containing()

    for {key, file} <- @indexes do
      write_term!(priv, file, :persistent_term.get(key))
    end

    :ok
  end

  def index(key, foods, build) do
    with file when is_binary(file) <- @indexes[key],
         {:ok, bytes} <- File.read(Application.app_dir(:dispensa, "priv/" <> file)) do
      # Safe ETF decoding requires the fixed vocabulary of culinary roles.
      Code.ensure_loaded!(elem(key, 0))

      if key in [{Ingredients, :base_cache}, {Bands, :base_index}] do
        Code.ensure_loaded!(Bands)
        Code.ensure_loaded!(Dispensa.FoodIdentity)
        Code.ensure_loaded!(Ingredients)
        Code.ensure_loaded!(Dispensa.DynamicRecipes.Forms)
        Code.ensure_loaded!(Dispensa.DynamicRecipes.PantryIngredients)
      end

      decode(bytes)
    else
      nil -> build.(foods)
      {:error, :enoent} -> build.(foods)
      {:error, reason} -> raise File.Error, reason: reason, action: "read", path: @indexes[key]
    end
  end

  def load(priv \\ Application.app_dir(:dispensa, "priv")) do
    path = Path.join(priv, @filename)

    case File.read(path) do
      {:ok, bytes} -> decode(bytes)
      {:error, :enoent} -> from_json()
      {:error, reason} -> raise File.Error, reason: reason, action: "read", path: path
    end
  end

  def write!(priv, foods \\ from_json()) do
    write_term!(priv, @filename, foods)
  end

  defp write_term!(priv, file, foods) do
    bytes = :erlang.term_to_binary(foods, [:compressed])
    ^foods = decode(bytes)
    File.write!(Path.join(priv, file), bytes)
  end

  defp decode(bytes), do: :erlang.binary_to_term(bytes, [:safe])

  @doc "Raw shared cards and source filenames, for reproducible import diagnostics."
  def source_cards do
    paths = [
      Application.app_dir(:dispensa, "priv/catalog.json")
      | Path.wildcard(Application.app_dir(:dispensa, "priv/products/*.json"))
    ]

    Stream.flat_map(paths, fn path ->
      Enum.map(Jason.decode!(File.read!(path)), &{path, &1})
    end)
  end

  defp retailer_file(name) do
    Application.app_dir(:dispensa, "priv/retail/#{name}.json") |> File.read!() |> Jason.decode!()
  end

  # Searchable by every kitchen, kept outside arithmetic on complete portions.
  def pending do
    key = {__MODULE__, :pending}

    case :persistent_term.get(key, nil) do
      nil ->
        data = Map.new(retailer_file("pending"), &{&1["id"], &1})
        :persistent_term.put(key, data)
        data

      data ->
        data
    end
  end

  # A legacy ID can still be used in recipes, votes, shopping and the diary.
  # Collapse only the public search results, never rewrite kitchen data.
  def browse(foods, body) do
    aliases = retailer_file("aliases")

    Enum.reduce(aliases, Map.merge(pending(), foods), fn {old, target}, catalog ->
      if foods[old] && foods[target] && !foods[target]["duplicate_of"] &&
           !get_in(body, ["ratings", old]) && (get_in(body, ["stock", old]) || 0) <= 0 &&
           Dispensa.Discovery.Retail.same_pack?(foods[old], foods[target]) do
        catalog
        |> Map.delete(old)
        |> Map.update!(target, fn f ->
          Map.update(f, "retail_names", [foods[old]["name"]], &[foods[old]["name"] | &1])
        end)
      else
        catalog
      end
    end)
  end

  defp updates do
    key = {__MODULE__, :updates}

    case :persistent_term.get(key, nil) do
      nil ->
        data = Map.new(retailer_file("updates"), &{&1["id"], &1})
        :persistent_term.put(key, data)
        data

      data ->
        data
    end
  end

  def enriched(%{"id" => id} = card) do
    Dispensa.Discovery.Retail.apply_updates(%{id => card}, Map.take(updates(), [id]))[id]
  end

  defp from_json do
    Dispensa.Discovery.Retail.apply_updates(original(), updates())
  end

  defp original do
    storage =
      Application.app_dir(:dispensa, "priv/storage.json") |> File.read!() |> Jason.decode!()

    changes = updates()

    for {path, raw} <- source_cards(),
        f =
          raw
          |> with_storage(storage, changes[raw["id"]])
          |> Dispensa.MenuForms.apply_to(),
        into: %{} do
      if Path.basename(path) == "catalog.json" do
        {f["id"], f}
      else
        {f["id"], Map.put_new(f, "added_at", DateTime.to_unix(~U[2026-12-19 00:00:00Z]))}
      end
    end
  end

  # Resolve storage before assigning a role, checking retailer identity just
  # as for the other fields. A verified store label takes priority over OFF.
  @doc false
  def with_storage(f, storage, update \\ nil)

  def with_storage(%{"storage" => value} = f, _, _)
      when value in ~w(ambient pantry frozen fridge),
      do: f

  def with_storage(f, storage, %{"fields" => %{"storage" => value} = fields} = update)
      when value in ~w(ambient pantry frozen fridge) do
    if Dispensa.Discovery.Retail.verified_update?(f, update),
      do: Map.merge(f, Map.take(fields, ~w(storage storage_source storage_estimated))),
      else: with_storage(f, storage)
  end

  def with_storage(f, storage, _) do
    case storage["reviewed"][f["id"]] do
      %{"storage" => value} ->
        Map.put(f, "storage", value)

      nil ->
        case storage["off"][f["barcode"]] do
          nil ->
            f

          value ->
            f = Map.put(f, "off_storage", value)

            case Dispensa.Storage.of(f) do
              nil -> f
              agreed -> Map.put(f, "storage", Atom.to_string(agreed))
            end
        end
    end
  end
end
