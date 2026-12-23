defmodule Dispensa.Talk do
  @moduledoc """
  A saved conversation with a model: one row for each kitchen and subject. It
  continues on another day or another device, and it can be deleted at any
  moment. Its text is never written to logs.
  """
  use Ecto.Schema
  import Ecto.Changeset
  alias Dispensa.Repo

  @primary_key {:kitchen, :string, autogenerate: false}
  schema "consultations" do
    field :body, :map
    field :version, :integer, default: 1
    timestamps(type: :utc_datetime)
  end

  @kept 80
  @max_text 2000
  @patience 150
  @unexpected "Non ho ricevuto una risposta completa. Riprova tra poco: la conversazione è salva."

  def load(key, empty), do: Repo.get(__MODULE__, key) || %__MODULE__{kitchen: key, body: empty}

  @doc "Save with an optimistic lock. A second tab gets `:stale` and reloads."
  def save(%__MODULE__{} = doc, body) do
    if Ecto.get_meta(doc, :state) == :built do
      doc |> change(body: body) |> Repo.insert(on_conflict: :nothing) |> inserted(doc)
    else
      doc |> change(body: body) |> optimistic_lock(:version) |> Repo.update()
    end
  rescue
    Ecto.StaleEntryError -> :stale
  end

  # A row created meanwhile by another tab is not overwritten.
  defp inserted({:ok, saved}, doc) do
    case Repo.get(__MODULE__, doc.kitchen) do
      %{body: body} = found when body == saved.body -> {:ok, found}
      _ -> :stale
    end
  end

  defp inserted(error, _), do: error

  def delete(key) do
    if doc = Repo.get(__MODULE__, key), do: Repo.delete(doc)
    :ok
  end

  # A long answer must not be lost when the phone goes back in the pocket: the
  # task that asks also saves, and every open page is told.

  def subscribe(key), do: Phoenix.PubSub.subscribe(Dispensa.PubSub, topic(key))
  defp topic(key), do: "consultation:" <> key

  @doc """
  Run `reply`, which returns the new body or an error, and save what it says. The
  open pages receive `{event, version}`.
  """
  def answer(%__MODULE__{} = doc, event, reply) do
    with {:ok, body} <- reply.(),
         {:ok, saved} <- settle(doc, event, body) do
      {:ok, saved}
    else
      :stale ->
        {:error, "La conversazione è cambiata in un’altra scheda."}

      # Nothing is on its way any more: a page opened now can say so at once.
      {:error, message} when is_binary(message) ->
        settle(doc, event, doc.body)
        {:error, message}

      _ ->
        {:error, @unexpected}
    end
  end

  defp settle(doc, event, body) do
    with {:ok, saved} <- save(doc, Map.delete(body, "asked_at")) do
      Phoenix.PubSub.broadcast(Dispensa.PubSub, topic(doc.kitchen), {event, saved.version})
      {:ok, saved}
    end
  end

  @doc "Whether an answer was asked a moment ago and may still arrive."
  def pending?(body, now) do
    asked = body["asked_at"]
    is_integer(asked) and (now - asked) in 0..@patience
  end

  def waiting?(body), do: match?(%{"role" => "user"}, List.last(body["messages"]))

  def add_user(body, text) do
    if valid_text?(text, @max_text) do
      message = %{"role" => "user", "text" => String.trim(text)}
      asked = System.system_time(:second)
      {:ok, body |> append(message) |> Map.put("asked_at", asked)}
    else
      {:error, "Scrivi un messaggio di massimo 2.000 caratteri."}
    end
  end

  def append(body, message),
    do: Map.update!(body, "messages", &Enum.take(&1 ++ [message], -@kept))

  def valid_text?(s, limit) do
    is_binary(s) and byte_size(s) <= 4 * limit and String.valid?(s) and String.trim(s) != "" and
      String.length(s) <= limit
  end
end
