defmodule Dispensa.Undo do
  @moduledoc """
  The kitchen as it was before the last change, for a few minutes, so that
  «Annulla» also works after moving to another page. It lives in memory only
  and is valid for exactly one version of the document.
  """
  use GenServer

  @table __MODULE__
  @keep :timer.minutes(5)

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc "Remember what `version` of a kitchen can go back to."
  def put(kitchen, version, body) do
    now = System.monotonic_time(:millisecond)
    :ets.insert(@table, {kitchen, version, body, now})
    :ok
  end

  @doc "The body to go back to, only while nothing else changed."
  def get(kitchen, version) do
    case :ets.lookup(@table, kitchen) do
      [{_, ^version, body, at}] -> if fresh?(at), do: %{body: body, version: version}
      _ -> nil
    end
  end

  defp fresh?(at), do: System.monotonic_time(:millisecond) - at < @keep

  @impl true
  def init(_) do
    :ets.new(@table, [:named_table, :public, read_concurrency: true])
    {:ok, nil, @keep}
  end

  @impl true
  def handle_info(:timeout, state) do
    limit = System.monotonic_time(:millisecond) - @keep
    :ets.select_delete(@table, [{{:_, :_, :_, :"$1"}, [{:<, :"$1", limit}], [true]}])
    {:noreply, state, @keep}
  end
end
