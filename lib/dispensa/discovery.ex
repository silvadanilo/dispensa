defmodule Dispensa.Discovery do
  @moduledoc """
  Public discoveries live outside every personal kitchen. One
  queue serializes the small batches. The last successful data survives network
  errors, redeploys and incomplete feeds. Changes never regenerate a menu.
  """
  alias Dispensa.{Kitchen, Repo}

  alias Dispensa.Discovery.{
    Amazon,
    Carrefour,
    Client,
    Enrichment,
    Index,
    Koro,
    Off,
    Roles,
    Screen,
    StoreBrands
  }

  alias Dispensa.Imports.ReceiptStores
  import Ecto.Query
  @sources ~w(index barcode koro amazon)
  @prefix "catalog.v1."
  @topic "discovery:changed"

  def subscribe, do: Phoenix.PubSub.subscribe(Dispensa.PubSub, @topic)

  def notify do
    :persistent_term.erase(__MODULE__)
    Phoenix.PubSub.broadcast(Dispensa.PubSub, @topic, :catalog_changed)
  end

  @fresh 600
  @doc """
  The last snapshot, kept in memory: every screen opens with it. It is read
  again when something changes and in any case after ten minutes, because an
  overlapping release can write to the same database.
  """
  def current do
    if Application.get_env(:dispensa, __MODULE__, [])[:cache] == false do
      snapshot()
    else
      now = System.monotonic_time(:second)

      case :persistent_term.get(__MODULE__, nil) do
        {data, stamp} when now - stamp < @fresh -> expand(data)
        _ -> tap(snapshot(), &:persistent_term.put(__MODULE__, {compact(&1), now}))
      end
    end
  end

  defp states do
    keys = Enum.map(["roles", "links" | @sources], &(@prefix <> &1))

    Repo.all(from d in Kitchen, where: d.key in ^keys)
    |> Map.new(&{String.replace_prefix(&1.key, @prefix, ""), &1.body})
  end

  @doc false
  def base_snapshot_data, do: expand(base_snapshot().snapshot)

  # Discoveries add or annotate cards. The bundled IDs always remain available
  # for old meals. Never keep another complete catalogue in a persistent term.
  defp changes(foods) do
    bundled = Kitchen.catalog("catalog")
    for {id, food} <- foods, bundled[id] !== food, into: %{}, do: {id, food}
  end

  defp restore(changes), do: Map.merge(Kitchen.catalog("catalog"), changes)

  defp compact(snapshot), do: Map.update!(snapshot, :foods, &changes/1)
  defp expand(snapshot), do: Map.update!(snapshot, :foods, &restore/1)

  defp base_snapshot do
    key = {__MODULE__, :base_snapshot}

    case :persistent_term.get(key, nil) do
      nil ->
        foods = StoreBrands.apply_to(Kitchen.catalog("catalog"))
        barcodes = for {id, f} <- foods, f["barcode"], into: %{}, do: {f["barcode"], id}
        seen = Screen.known(foods)
        index = Index.snapshot()

        candidates =
          for {code, item} <- index,
              not Screen.known?(seen, item),
              into: %{},
              do: {code, Off.candidate(item, nil)}

        status = Map.new(@sources, &{&1, %{}})

        base = %{
          brand_changes: changes(foods),
          barcodes: barcodes,
          seen: seen,
          index: index,
          candidates: candidates,
          snapshot: %{
            foods:
              foods
              |> Index.add_stores(barcodes, index)
              |> Carrefour.apply_to(barcodes)
              |> changes(),
            candidates: candidates,
            status: status,
            enrichment: %{},
            amazon: Amazon.items(%{})
          }
        }

        :persistent_term.put(key, base)
        base

      base ->
        base
    end
  end

  def snapshot do
    state = states()
    base = base_snapshot()

    if state == %{} do
      expand(base.snapshot)
    else
      enrichment = state["barcode"]["enrichment"] || %{}
      barcode_added = get_in(state, ["barcode", "added"]) || %{}
      koro_added = get_in(state, ["koro", "added"]) || %{}
      links_added = get_in(state, ["links", "added"]) || %{}
      roles = state["roles"]["roles"] || %{}

      index = get_in(state, ["index", "entries"])

      {foods, barcodes} =
        {restore(base.brand_changes), base.barcodes}
        |> add_discovered(barcode_added)
        |> add_discovered(koro_added)
        |> add_discovered(links_added)

      foods =
        foods
        |> Index.add_stores(barcodes, index || base.index)
        |> Carrefour.apply_to(barcodes)
        |> merge_enrichment(enrichment)
        |> merge_roles(roles)

      checks = get_in(state, ["barcode", "checks"]) || %{}
      added = barcode_added |> Map.merge(koro_added) |> Map.merge(links_added)
      added_any? = map_size(added) > 0

      candidates =
        if is_nil(index) and map_size(checks) == 0 and not added_any? do
          base.candidates
        else
          seen =
            if added_any? do
              extra_foods =
                for {id, _} <- added,
                    is_map_key(foods, id),
                    do: foods[id]

              Enum.reduce(extra_foods, base.seen, fn f, acc ->
                Enum.reduce(Screen.tokens(f), acc, &MapSet.put(&2, &1))
              end)
            else
              base.seen
            end

          for {code, item} <- index || base.index,
              get_in(checks, [code, "result"]) not in ["blocked", "duplicate"],
              not Screen.known?(seen, item),
              into: %{},
              do: {code, Off.candidate(item, checks[code])}
        end

      status =
        Map.new(@sources, fn name ->
          {name, Map.take(state[name] || %{}, ~w(success attempt error count paused_until))}
        end)

      %{
        foods: foods,
        candidates: candidates,
        status: status,
        enrichment: enrichment,
        amazon: Amazon.items(state["amazon"] || %{})
      }
    end
  end

  defp merge_enrichment(foods, enrichment) when map_size(enrichment) == 0, do: foods
  defp merge_enrichment(foods, enrichment), do: Enrichment.merge(foods, enrichment)

  defp merge_roles(foods, roles) when map_size(roles) == 0, do: foods
  defp merge_roles(foods, roles), do: Roles.merge(foods, roles)

  # A release can bring an EAN already discovered in production. Keep archived
  # IDs addressable for old recipes and votes, but don't offer a second card.
  defp add_discovered(pair, added) when map_size(added) == 0, do: pair

  defp add_discovered({foods, existing}, added) do
    next_foods =
      Enum.reduce(StoreBrands.apply_to(added), foods, fn {id, food}, acc ->
        case existing[food["barcode"]] do
          nil -> Map.put_new(acc, id, Dispensa.MenuForms.discovered(food))
          canonical -> Map.put_new(acc, id, Map.put(food, "duplicate_of", canonical))
        end
      end)

    next_barcodes =
      Enum.reduce(added, existing, fn {id, food}, acc ->
        case food["barcode"] do
          nil -> acc
          code -> Map.put_new(acc, code, id)
        end
      end)

    {next_foods, next_barcodes}
  end

  def for_kitchen(foods, body) do
    foods |> merge_personal(body["foods"] || %{}) |> ReceiptStores.apply_to(body)
  end

  defp merge_personal(foods, personal_foods) when map_size(personal_foods) == 0, do: foods

  defp merge_personal(foods, personal_foods) do
    personal = for {id, f} <- personal_foods, f["barcode"], into: %{}, do: {f["barcode"], id}

    if map_size(personal) == 0 do
      Map.merge(foods, personal_foods)
    else
      foods
      |> Enum.reduce(foods, fn {id, food}, acc ->
        # Preserve the shared map branches for all unaffected products.
        case personal[food["barcode"]] do
          nil -> acc
          other -> Map.put(acc, id, Map.put(food, "duplicate_of", other))
        end
      end)
      |> Map.merge(personal_foods)
    end
  end

  def current?(source, ttl) do
    case Repo.get(Kitchen, @prefix <> source) do
      nil -> false
      doc -> System.system_time(:second) - (doc.body["attempt"] || 0) < ttl
    end
  end

  # No I/O while holding a SQL lock. Store new results only if the previous
  # cursor/version is still current, including when two releases briefly overlap.
  def run("amazon"), do: run("amazon", &Client.amazon/1)
  def run(source), do: run(source, &Client.get/1)
  def run("barcode", get), do: Off.batch(get)

  # Reserve the week before any request. A retry or a second node cannot
  # spend the allowance twice. No network calls under a database lock.
  def run("amazon", get) do
    key = @prefix <> "amazon"
    Repo.insert!(%Kitchen{key: key, body: %{}}, on_conflict: :nothing)
    doc = Repo.get!(Kitchen, key)
    stamp = System.system_time(:second)
    week = Date.utc_today() |> Date.beginning_of_week() |> Date.to_iso8601()
    cursor = doc.body["cursor"] || 0

    reserved =
      Map.merge(doc.body, %{
        "week" => week,
        "attempt" => stamp,
        "cursor" => cursor + 1,
        "error" => true
      })

    with false <- doc.body["week"] == week,
         {:ok, claim} <- Kitchen.save(doc, reserved) do
      case Amazon.scan(doc.body, cursor, get) do
        {:ok, items, checked} ->
          next =
            reserved
            |> amazon_results(items, checked)
            |> Map.merge(%{"success" => stamp, "error" => false})

          save(claim, next, stamp, :ok)

        {:partial, reason, items, checked} ->
          save(claim, amazon_results(reserved, items, checked), stamp, {:error, reason})

        {:error, reason} ->
          save(claim, reserved, stamp, {:error, reason})
      end
    else
      true -> :ok
      :stale -> :ok
      _ -> {:error, :database}
    end
  end

  def run(source, get) when source in ~w(index koro) do
    key = @prefix <> source
    Repo.insert!(%Kitchen{key: key, body: %{}}, on_conflict: :nothing)
    doc = Repo.get!(Kitchen, key)
    stamp = System.system_time(:second)

    case fetch(source, doc.body, get, stamp) do
      {:ok, next, number} ->
        save(
          doc,
          Map.merge(next, %{"success" => stamp, "count" => number, "error" => false}),
          stamp,
          :ok
        )

      {:error, reason} ->
        save(doc, Map.put(doc.body, "error", true), stamp, {:error, reason})
    end
  end

  defp amazon_results(state, items, checked) do
    Map.merge(state, %{"items" => items, "checked" => checked, "count" => map_size(items)})
  end

  defp save(doc, body, stamp, result) do
    case Kitchen.save(doc, Map.put(body, "attempt", stamp)) do
      {:ok, _} ->
        notify()
        result

      :stale ->
        :ok

      _ ->
        {:error, :database}
    end
  end

  defp fetch("index", old, get, stamp), do: Dispensa.Discovery.SpesaVeg.refresh(old, get, stamp)

  defp fetch("koro", old, get, stamp) do
    with {:ok, items, cursor} <- Koro.scan(old["cursor"] || 0, get) do
      foods = snapshot().foods
      accepted = for item <- items, {:ok, f} <- [Screen.admit(item)], do: f
      added = insert(accepted, foods, stamp)
      next = old |> Map.put("cursor", cursor) |> append(added)
      {:ok, next, map_size(added)}
    end
  end

  defp append(old, added), do: Map.update(old, "added", added, &Map.merge(&1, added))

  defp insert(batch, foods, stamp) do
    {added, _} =
      Enum.reduce(batch, {%{}, Screen.known(foods)}, fn food, {acc, seen} ->
        id = food["id"]

        if Map.has_key?(foods, id) or Map.has_key?(acc, id) or Screen.known?(seen, food) do
          {acc, seen}
        else
          food = Dispensa.MenuForms.new_discovery(food)

          {Map.put(acc, id, Map.put(food, "added_at", stamp)),
           Enum.reduce(Screen.tokens(food), seen, &MapSet.put(&2, &1))}
        end
      end)

    added
  end
end
