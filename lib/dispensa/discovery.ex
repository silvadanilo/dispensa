defmodule Dispensa.Discovery do
  @moduledoc """
  Public, append-only discoveries live outside every personal kitchen. One
  queue serializes the small batches. The last successful data survives network
  errors, redeploys and incomplete feeds. Changes never regenerate a menu.
  """
  alias Dispensa.{Kitchen, Repo}
  alias Dispensa.Discovery.{Client, Index, Koro, Screen}
  import Ecto.Query
  @sources ~w(index barcode koro)
  @prefix "catalog.v1."
  @retry_days 30
  @topic "discovery:changed"

  def subscribe, do: Phoenix.PubSub.subscribe(Dispensa.PubSub, @topic)

  defp states do
    keys = Enum.map(@sources, &(@prefix <> &1))

    Repo.all(from d in Kitchen, where: d.key in ^keys)
    |> Map.new(&{String.replace_prefix(&1.key, @prefix, ""), &1.body})
  end

  def snapshot do
    state = states()

    foods =
      Kitchen.catalog("catalog")
      |> Map.merge(get_in(state, ["barcode", "added"]) || %{})
      |> Map.merge(get_in(state, ["koro", "added"]) || %{})

    seen = Screen.known(foods)
    checks = get_in(state, ["barcode", "checks"]) || %{}
    index = get_in(state, ["index", "entries"]) || Index.snapshot()

    candidates =
      Map.reject(index, fn {code, item} ->
        MapSet.member?(seen, code) or get_in(checks, [code, "result"]) in ["blocked", "duplicate"] or
          Screen.known?(seen, item)
      end)

    status =
      Map.new(@sources, fn name ->
        {name, Map.take(state[name] || %{}, ~w(success attempt error count))}
      end)

    %{foods: foods, candidates: candidates, status: status}
  end

  def current?(source, ttl) do
    case Repo.get(Kitchen, @prefix <> source) do
      nil -> false
      doc -> System.system_time(:second) - (doc.body["attempt"] || 0) < ttl
    end
  end

  # No I/O while holding a SQL lock. Store new results only if the previous
  # cursor/version is still current, including when two releases briefly overlap.
  def run(source, get \\ &Client.get/1) when source in @sources do
    key = @prefix <> source
    Repo.insert!(%Kitchen{key: key, body: %{}}, on_conflict: :nothing)
    doc = Repo.get!(Kitchen, key)
    stamp = System.system_time(:second)

    case fetch(source, doc.body, get, stamp) do
      :idle ->
        :ok

      {:ok, next, number} ->
        save(
          doc,
          Map.merge(next, %{"success" => stamp, "count" => number, "error" => false}),
          stamp,
          :ok
        )

      {:failed_check, updated, reason} ->
        save(doc, Map.put(updated, "error", true), stamp, {:error, reason})

      {:error, reason} ->
        save(doc, Map.put(doc.body, "error", true), stamp, {:error, reason})
    end
  end

  defp save(doc, body, stamp, result) do
    case Kitchen.save(doc, Map.put(body, "attempt", stamp)) do
      {:ok, _} ->
        Phoenix.PubSub.broadcast(Dispensa.PubSub, @topic, :catalog_changed)
        result

      :stale ->
        :ok

      _ ->
        {:error, :database}
    end
  end

  defp fetch("index", old, get, _) do
    with {:ok, csv} <- get.(Client.index_url()),
         {:ok, entries} <- Index.parse(csv) do
      previous = old["entries"] || Index.snapshot()

      if map_size(entries) < div(map_size(previous), 2) do
        {:error, :incomplete}
      else
        {:ok, Map.put(old, "entries", entries), map_size(entries)}
      end
    end
  end

  defp fetch("koro", old, get, stamp) do
    with {:ok, items, cursor} <- Koro.scan(old["cursor"] || 0, get) do
      foods = snapshot().foods
      accepted = for item <- items, {:ok, f} <- [Screen.admit(item)], do: f
      added = insert(accepted, foods, stamp)
      next = old |> Map.put("cursor", cursor) |> append(added)
      {:ok, next, map_size(added)}
    end
  end

  defp fetch("barcode", old, get, stamp) do
    %{foods: foods, candidates: pool} = snapshot()
    checks = old["checks"] || %{}
    # Sort unknown codes first. Retry missing facts slowly, never repeatedly
    # select the same failed record when OFF is unavailable.
    next =
      pool
      |> Enum.map(fn {code, r} ->
        {get_in(checks, [code, "due"]) || 0, :erlang.phash2(code), code, r}
      end)
      |> Enum.min(fn -> nil end)

    case next do
      {t, _, code, record} when t <= stamp ->
        result =
          case get.(Client.product_url(code)) do
            {:ok, body} -> Screen.from_off(record, body)
            {:error, :missing} -> :review
            err -> err
          end

        {decision, added} =
          case result do
            {:ok, food} ->
              items = insert([food], foods, stamp)
              {if(map_size(items) == 1, do: :accepted, else: :duplicate), items}

            {:error, _} ->
              {:retry, %{}}

            value when value in [:review, :blocked] ->
              {value, %{}}
          end

        retry_at = stamp + if(decision == :retry, do: 1, else: @retry_days) * 86400
        check = %{"due" => retry_at, "result" => to_string(decision)}
        updated = old |> Map.put("checks", Map.put(checks, code, check)) |> append(added)

        case result do
          {:error, reason} -> {:failed_check, updated, reason}
          _ -> {:ok, updated, map_size(added)}
        end

      _ ->
        :idle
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
          {Map.put(acc, id, Map.put(food, "added_at", stamp)),
           Enum.reduce(Screen.tokens(food), seen, &MapSet.put(&2, &1))}
        end
      end)

    added
  end
end
