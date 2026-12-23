defmodule Dispensa.Discovery.Worker do
  @moduledoc "Runs inside the production release. The clock uses UTC."
  use Oban.Worker,
    queue: :discovery,
    max_attempts: 2,
    unique: [period: 300, keys: [:task], states: [:scheduled, :available, :executing, :retryable]]

  alias Dispensa.Discovery

  @impl true
  def perform(%Oban.Job{args: %{"task" => "start"}}) do
    for {task, ttl} <- [{"index", 20 * 3600}, {"barcode", 60}, {"koro", 20 * 3600}],
        not Discovery.current?(task, ttl) do
      Oban.insert!(new(%{task: task}))
    end

    :ok
  end

  def perform(%Oban.Job{args: %{"task" => "barcode"}}) do
    case Discovery.Off.scheduled() do
      # Automatic barcode polls move to another candidate at the next tick.
      {:error, _} -> :ok
      other -> other
    end
  end

  def perform(%Oban.Job{args: %{"task" => "amazon"}}) do
    if System.get_env("DISPENSA_AMAZON_SCAN") == "1", do: Discovery.run("amazon"), else: :ok
  end

  def perform(%Oban.Job{args: %{"task" => task}}) when task in ~w(index koro),
    do: Discovery.run(task)

  @impl true
  def backoff(_job), do: 1800

  @impl true
  def timeout(_job), do: :timer.minutes(5)
end
