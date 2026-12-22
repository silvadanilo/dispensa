defmodule Dispensa.AiAccess do
  @moduledoc """
  Server-only credentials, daily request limits and per-account spending caps. No key, prompts or audio
  in an Oban job, a kitchen export, a session or any LiveView assign.
  """
  alias Dispensa.{Kitchen, Repo}
  alias DispensaWeb.Endpoint
  import Ecto.Query
  @config "integration.openai.v1"
  @usage "integration.openai.usage"
  @limit 10_000_000_000
  @exhausted "Il budget OpenAI di 10 USD non basta per questa richiesta. Puoi continuare a mano."
  @daily "Limite giornaliero raggiunto. Puoi proseguire a mano o riprovare domani."
  @salt "dispensa/openai/project/v1"
  @limits %{"text" => {24, 200}, "audio" => {6, 40}}

  def environment?, do: is_binary(env_key())

  defp env_key do
    case System.get_env("OPENAI_API_KEY") do
      key when is_binary(key) ->
        trimmed = String.trim(key)
        if trimmed != "" and String.match?(trimmed, ~r/\A[!-~]+\z/), do: trimmed

      _ ->
        nil
    end
  end

  def api_key do
    env_key() ||
      with %Kitchen{body: %{"cipher" => cipher}} <- Repo.get(Kitchen, @config),
           {:ok, key} <- Phoenix.Token.decrypt(Endpoint, @salt, cipher, max_age: :infinity) do
        key
      else
        _ -> nil
      end
  end

  def configure(mode, input) when is_binary(input) do
    key = String.trim(input)

    cond do
      environment?() ->
        {:error, "La chiave è gestita su Dokku."}

      mode == "remove" ->
        store(%{})

      mode == "save" and byte_size(key) in 28..512 and
          Regex.match?(~r/\Ask-[a-zA-Z0-9_-]+\z/, key) ->
        store(%{"cipher" => Phoenix.Token.encrypt(Endpoint, @salt, key, max_age: :infinity)})

      true ->
        {:error, "Controlla il formato della chiave di progetto."}
    end
  end

  def configure(_, _), do: {:error, "Controlla la chiave."}

  defp store(data) do
    case Repo.insert(%Kitchen{key: @config, body: data},
           on_conflict: {:replace, [:body, :updated_at]},
           conflict_target: :key
         ) do
      {:ok, _} -> :ok
      _ -> {:error, "Impossibile salvare la configurazione."}
    end
  end

  # Integer nanodollars, including amounts already reserved for in-flight calls.
  # The account document survives UTC rollover, profile erasure and key changes.
  def remaining(scope) do
    case Repo.get(Kitchen, budget_key(identity(scope))) do
      nil -> @limit
      doc -> max(0, @limit - used(doc))
    end
  end

  def insufficient, do: {:error, @exhausted}

  defp identity(:home), do: "owner"
  defp identity({:user, n}) when is_integer(n) and n > 0, do: Integer.to_string(n)
  defp budget_key(who), do: "integration.openai.budget." <> who
  defp used(%Kitchen{body: %{"used_nusd" => n}}) when is_integer(n) and n >= 0, do: n

  # Run billable network I/O and settlement in an unlinked supervised task so
  # cancelling or disconnecting a LiveView never abandons the reservation hold.
  def run(fun) when is_function(fun, 0) do
    task = Task.Supervisor.async_nolink(Dispensa.TaskSupervisor, fun)

    case Task.yield(task, :infinity) do
      {:ok, value} ->
        value

      {:exit, _} ->
        {:error, "Servizio temporaneamente non disponibile. Riprova o continua a mano."}
    end
  end

  # Commit both limits before network I/O. Only this process can return the
  # difference, once. A crash or an ambiguous result leaves the hold charged.
  def metered(scope, kind, low..high//1, perform)
      when low > 0 and high >= low and is_function(perform, 1) do
    who = identity(scope)
    key = budget_key(who)
    day = Date.to_iso8601(Date.utc_today())

    reservation =
      Repo.transaction(fn ->
        daily = lock_doc(@usage, %{})
        budget = lock_doc(key, %{"used_nusd" => 0})
        held = min(high, @limit - used(budget))
        if held < low, do: Repo.rollback(:budget)

        count_attempt(daily, who, kind, day)
        charge(budget, held)
        held
      end)

    case reservation do
      {:ok, held} ->
        {result, cost, refund_attempt?} =
          case perform.(held) do
            {res, c, :not_attempted} -> {res, c, true}
            {res, c} -> {res, c, false}
          end

        if (is_integer(cost) and cost >= 0 and cost != held) or refund_attempt? do
          # Never subtract a second time on DB failure or an uncertain commit.
          {:ok, _} =
            Repo.transaction(fn ->
              if refund_attempt?, do: uncount_attempt(lock_doc(@usage), who, kind, day)

              if is_integer(cost) and cost >= 0 and cost != held do
                charge(lock_doc(key), cost - held)
              end
            end)
        end

        result

      {:error, :budget} ->
        insufficient()

      {:error, :daily} ->
        {:error, @daily}
    end
  end

  defp lock_doc(key, initial) do
    Repo.insert!(%Kitchen{key: key, body: initial}, on_conflict: :nothing)
    lock_doc(key)
  end

  defp lock_doc(key), do: Repo.one!(from k in Kitchen, where: k.key == ^key, lock: "FOR UPDATE")

  defp charge(doc, delta) do
    {:ok, _} = Kitchen.save(doc, %{"used_nusd" => used(doc) + delta})
  end

  defp count_attempt(doc, who, kind, date) do
    {per_user, all} = Map.fetch!(@limits, kind)
    data = if doc.body["day"] == date, do: doc.body, else: %{"day" => date}
    counts = Map.get(data, kind, %{})
    count = Map.get(counts, who, 0)
    total = Map.get(counts, "total", 0)

    if count >= per_user or total >= all, do: Repo.rollback(:daily)
    next = Map.merge(counts, %{who => count + 1, "total" => total + 1})
    {:ok, _} = Kitchen.save(doc, Map.put(data, kind, next))
  end

  defp uncount_attempt(doc, who, kind, date) do
    if doc.body["day"] == date do
      counts = Map.get(doc.body, kind, %{})
      count = Map.get(counts, who, 0)
      total = Map.get(counts, "total", 0)

      if count > 0 and total > 0 do
        next = Map.merge(counts, %{who => count - 1, "total" => total - 1})
        {:ok, _} = Kitchen.save(doc, Map.put(doc.body, kind, next))
      end
    end
  end
end
