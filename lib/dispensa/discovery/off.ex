defmodule Dispensa.Discovery.Off do
  @moduledoc """
  A catalogue candidate and a scheduled check share a single verification
  path. Only OFF responses for public EANs can update the common catalogue.
  An unrelated, privately entered barcode stays in the personal form.
  """
  alias Dispensa.{Barcode, Discovery, Kitchen, Repo}
  alias Dispensa.Discovery.{Client, Enrichment, Screen}
  import Ecto.Query

  @key "catalog.v1.barcode"
  @batch 8
  @spacing 6_000
  @pause 300
  @version 3
  @retry_days 30

  # Previous versions discarded the draft and scheduled checks a month
  # ahead. Give those candidates one new pass under the new rules.
  def candidate(row, %{"version" => @version} = check) do
    row
    |> Map.put("check", check["result"])
    |> Map.put("preview", check["preview"])
    |> Map.put("due", check["due"])
  end

  def candidate(row, _), do: row

  # Scheduled polls share the eight slots between discovery and old labels.
  # A direct discovery run still focuses on candidates alone.
  def scheduled(get \\ &Client.get/1, pause \\ &Process.sleep/1), do: batch(get, pause, true)

  def batch(get, pause \\ &Process.sleep/1, backfill \\ false) do
    now = System.system_time(:second)
    %{candidates: pool, status: status} = snapshot = Discovery.snapshot()

    if (status["barcode"]["paused_until"] || 0) <= now do
      known = if backfill, do: Enrichment.due(snapshot, now), else: []

      candidates =
        pool
        |> Enum.filter(fn {_, row} -> (row["due"] || 0) <= now end)
        |> Enum.sort_by(fn {code, row} ->
          {row["due"] || 0, String.downcase(row["name"]), code}
        end)
        |> Enum.take(if known == [], do: @batch, else: @batch - 1)

      results =
        (candidates ++ Enum.take(known, @batch - length(candidates)))
        |> Enum.reduce_while([], fn {code, row}, acc ->
          if acc != [], do: pause.(@spacing)
          result = fetch(code, row, get)

          action =
            if match?({:error, reason} when reason != :format, result), do: :halt, else: :cont

          {action, [{code, result} | acc]}
        end)

      case results do
        [] ->
          :ok

        entries ->
          case commit(entries) do
            {:ok, _} ->
              case hd(entries) do
                {_, {:error, reason}} when reason != :format -> {:error, reason}
                _ -> :ok
              end

            err ->
              err
          end
      end
    else
      :ok
    end
  end

  def lookup(code, get \\ &Client.get/1) do
    code = Barcode.normalize(code)
    data = Discovery.snapshot()

    cond do
      is_nil(code) ->
        {:error, "Codice a barre non valido."}

      id = find_food(data.foods, code) ->
        {:catalog, id}

      is_nil(data.candidates[code]) ->
        {:error, "Scheda non più disponibile. Aggiorna la ricerca."}

      (data.status["barcode"]["paused_until"] || 0) > System.system_time(:second) ->
        {:error, "Open Food Facts è in pausa. Riproveremo automaticamente."}

      true ->
        result = fetch(code, data.candidates[code], get)

        case commit([{code, result}]) do
          {:ok, replies} -> replies[code]
          _ -> {:error, "Impossibile aggiornare il catalogo. Riprova."}
        end
    end
  end

  defp fetch(code, {:existing, _}, get) do
    case get.(Client.product_url(code)) do
      {:ok, body} -> Enrichment.decode(code, body)
      {:error, :missing} -> {:enrich, %{}}
      err -> err
    end
  end

  defp fetch(code, row, get) do
    case get.(Client.product_url(code)) do
      {:ok, body} -> Screen.from_off(row, body)
      {:error, :missing} -> :missing
      err -> err
    end
  end

  defp find_food(foods, code),
    do:
      Enum.find_value(foods, fn {id, f} ->
        if is_nil(f["duplicate_of"]) and f["barcode"] == code, do: id
      end)

  # No HTTP during a transaction. The batch may have taken almost a minute
  # while a user fetched the same EAN. Re-check against the freshest records
  # under a row lock instead of overwriting newer decisions.
  defp commit(results) do
    stamp = System.system_time(:second)
    Repo.insert!(%Kitchen{key: @key, body: %{}}, on_conflict: :nothing)

    tx =
      Repo.transaction(fn ->
        doc = Repo.one!(from k in Kitchen, where: k.key == @key, lock: "FOR UPDATE")
        %{foods: foods, candidates: candidates} = Discovery.snapshot()

        known =
          for {id, food} <- foods,
              is_nil(food["duplicate_of"]),
              token <- Screen.tokens(food),
              into: %{},
              do: {token, id}

        {updated, _, replies, count} =
          Enum.reduce(results, {doc.body, known, %{}, 0}, fn {code, result},
                                                             {body, seen, replies, count} ->
            {next, new_seen, reply, n} =
              cond do
                id = seen[code] ->
                  body =
                    if foods[id] && (match?({:enrich, _}, result) or match?({:error, _}, result)) do
                      delay =
                        case result do
                          {:error, reason} when reason != :format -> @pause
                          _ -> @retry_days * 86400
                        end

                      Enrichment.save(body, foods[id], result, stamp + delay)
                    else
                      body
                    end

                  {body, seen, {:catalog, id}, 0}

                match?({:enrich, _}, result) ->
                  {body, seen, :skipped, 0}

                not Map.has_key?(candidates, code) ->
                  {body, seen, {:error, "Scheda non più disponibile."}, 0}

                true ->
                  apply_result(body, seen, code, result, stamp)
              end

            {next, new_seen, Map.put(replies, code, reply), count + n}
          end)

        changes = Map.merge(updated, %{"attempt" => stamp, "count" => count})
        existing_pause = doc.body["paused_until"] || 0

        changes =
          case hd(results) do
            {_, {:error, reason}} when reason != :format ->
              seconds = if reason in [:busy, :rate_limit], do: @pause, else: 60

              Map.merge(changes, %{
                "error" => true,
                "paused_until" => max(existing_pause, stamp + seconds)
              })

            _ ->
              paused = if existing_pause > stamp, do: existing_pause, else: 0

              Map.merge(changes, %{"error" => false, "success" => stamp, "paused_until" => paused})
          end

        case Kitchen.save(doc, changes) do
          {:ok, _} -> replies
          _ -> Repo.rollback(:database)
        end
      end)

    if match?({:ok, _}, tx), do: Discovery.notify()
    tx
  end

  defp apply_result(body, seen, code, {:ok, food}, stamp) do
    tokens = Screen.tokens(food)

    if existing = Enum.find_value(tokens, &seen[&1]) do
      {check(body, code, "duplicate", nil, stamp), seen, {:catalog, existing}, 0}
    else
      id = food["id"]
      food = food |> Dispensa.MenuForms.new_discovery() |> Map.put("added_at", stamp)

      next =
        body
        |> check(code, "accepted", nil, stamp)
        |> Enrichment.save(food, :fresh, stamp + @retry_days * 86400)
        |> Map.update("added", %{id => food}, &Map.put(&1, id, food))

      {next, Enum.reduce(tokens, seen, &Map.put(&2, &1, id)), {:catalog, id}, 1}
    end
  end

  defp apply_result(body, seen, code, :blocked, stamp) do
    {check(body, code, "blocked", nil, stamp), seen, :blocked, 0}
  end

  defp apply_result(body, seen, code, :missing, stamp) do
    previous = get_in(body, ["checks", code, "preview"]) || %{}

    draft =
      Map.put(
        previous,
        "reason",
        "Codice assente su Open Food Facts. Completa i dati dall’etichetta."
      )

    {check(body, code, "missing", draft, stamp), seen, {:ok, draft}, 0}
  end

  defp apply_result(body, seen, code, {:review, draft}, stamp) do
    {check(body, code, "review", draft, stamp), seen, {:ok, draft}, 0}
  end

  defp apply_result(body, seen, code, {:error, :format}, stamp) do
    previous = get_in(body, ["checks", code, "preview"])

    {check(body, code, "format", previous, stamp), seen,
     {:error, "Dati Open Food Facts non validi. Compila la scheda dall’etichetta."}, 0}
  end

  defp apply_result(body, seen, code, {:error, _}, stamp) do
    previous = get_in(body, ["checks", code, "preview"])

    {check(body, code, "retry", previous, stamp), seen,
     {:error, "Open Food Facts non raggiungibile. Riproveremo automaticamente."}, 0}
  end

  defp check(body, code, result, preview, stamp) do
    delay = if result == "retry", do: @pause, else: @retry_days * 86400

    info = %{
      "version" => @version,
      "result" => result,
      "due" => stamp + delay,
      "preview" => preview
    }

    Map.update(body, "checks", %{code => info}, &Map.put(&1, code, info))
  end
end
