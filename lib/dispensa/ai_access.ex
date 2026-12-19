defmodule Dispensa.AiAccess do
  @moduledoc """
  Server-only credentials and daily request budgets. No key, prompts or audio
  in an Oban job, a kitchen export, a session or any LiveView assign.
  """
  alias Dispensa.{Kitchen, Repo}
  alias DispensaWeb.Endpoint
  import Ecto.Query
  @config "integration.openai.v1"
  @usage "integration.openai.usage"
  @salt "dispensa/openai/project/v1"
  @limits %{"text" => {24, 200}, "audio" => {6, 40}}

  def environment?, do: is_binary(env_key())

  defp env_key do
    case System.get_env("OPENAI_API_KEY") do
      key when is_binary(key) and byte_size(key) > 0 -> key
      _ -> nil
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

  # Bound API use across reconnects and simultaneous clients. Reserve before
  # sending, including failed requests. Keep only the current UTC day.
  def reserve(scope, kind) do
    {per_user, all} = Map.fetch!(@limits, kind)

    who =
      case scope do
        :home -> "owner"
        {:user, n} -> Integer.to_string(n)
      end

    date = Date.utc_today() |> Date.to_iso8601()

    result =
      Repo.transaction(fn ->
        Repo.insert!(%Kitchen{key: @usage, body: %{}}, on_conflict: :nothing)
        doc = Repo.one!(from k in Kitchen, where: k.key == @usage, lock: "FOR UPDATE")
        data = if doc.body["day"] == date, do: doc.body, else: %{"day" => date}
        counts = Map.get(data, kind, %{})
        count = Map.get(counts, who, 0)
        total = Map.get(counts, "total", 0)

        if count >= per_user or total >= all, do: Repo.rollback(:limited)
        next = Map.merge(counts, %{who => count + 1, "total" => total + 1})
        {:ok, _} = Kitchen.save(doc, Map.put(data, kind, next))
        :ok
      end)

    case result do
      {:ok, :ok} -> :ok
      _ -> {:error, "Limite giornaliero raggiunto. Puoi proseguire a mano o riprovare domani."}
    end
  end
end
