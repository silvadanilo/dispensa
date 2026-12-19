defmodule Dispensa.Discovery.Worker do
  @moduledoc "Runs inside the production release. The clock uses UTC."
  use Oban.Worker,
    queue: :discovery,
    max_attempts: 2,
    unique: [period: 300, keys: [:task], states: [:scheduled, :available, :executing, :retryable]]

  alias Dispensa.Discovery

  @impl true
  def perform(%Oban.Job{args: %{"task" => "start"}}) do
    for {task, ttl} <- [{"index", 20 * 3600}, {"barcode", 600}, {"koro", 20 * 3600}],
        not Discovery.current?(task, ttl) do
      Oban.insert!(new(%{task: task}))
    end

    :ok
  end

  def perform(%Oban.Job{args: %{"task" => task}}) when task in ~w(index barcode koro) do
    case Discovery.run(task) do
      # Automatic barcode polls move to another candidate at the next tick.
      {:error, _} when task == "barcode" -> :ok
      other -> other
    end
  end

  @impl true
  def backoff(_job), do: 1800

  @impl true
  def timeout(_job), do: :timer.minutes(5)
end
