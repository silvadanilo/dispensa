defmodule Dispensa.Performance do
  @moduledoc """
  Node-local counters. Only operation names, numeric durations and process
  monitors cross into the collector. No request metadata or database values.
  """
  use GenServer
  alias Dispensa.{Catalog, Discovery, Kitchen}

  @events [
    [:dispensa, :repo, :query],
    [:phoenix, :endpoint, :stop],
    [:phoenix, :live_view, :mount, :stop],
    [:phoenix, :live_view, :handle_params, :stop]
  ]

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  def measure(operation, fun) when operation in [:search, :archive, :menu] do
    start = System.monotonic_time()

    try do
      fun.()
    after
      record(operation, System.monotonic_time() - start)
    end
  end

  defp record(key, time) do
    GenServer.cast(
      __MODULE__,
      {:duration, key, System.convert_time_unit(time, :native, :microsecond)}
    )
  end

  @doc "Current minute and up to 60 completed intervals, newest first."
  def snapshot, do: GenServer.call(__MODULE__, :snapshot)

  @doc "On-demand flat sizes in bytes. Shared terms can be counted more than once."
  def caches do
    keys = [
      Discovery,
      {Discovery, :base_snapshot},
      {Kitchen, :catalog, "catalog"},
      {Kitchen, :catalog, "recipes"},
      {Dispensa.Menu, :base_plates},
      {Dispensa.Plan, :base_containing},
      {Dispensa.Breakfasts, :base_pool},
      {Dispensa.DynamicRecipes.Templates, :base_flavours},
      {Dispensa.Functions, :table},
      {Dispensa.Offers, :base_said},
      {Dispensa.Imports.Recovery, :base_identities},
      {Dispensa.Imports.Identities, :base_targets} | Catalog.index_keys()
    ]

    for key <- keys, value = :persistent_term.get(key, nil), into: %{} do
      {key, :erts_debug.flat_size(value) * :erlang.system_info(:wordsize)}
    end
  end

  @doc "Aggregate size of stored kitchen documents. Only run on explicit request."
  def documents do
    %{rows: [[count, total, largest]]} =
      Dispensa.Repo.query!("""
      SELECT count(*), coalesce(sum(pg_column_size(body)), 0), coalesce(max(pg_column_size(body)), 0)
      FROM kitchen_documents WHERE key = 'home' OR key LIKE 'user:%'
      """)

    %{count: count, bytes: total, largest_bytes: largest}
  end

  @impl true
  def init(_) do
    :telemetry.detach(__MODULE__)
    :ok = :telemetry.attach_many(__MODULE__, @events, &__MODULE__.event/4, nil)
    Process.send_after(self(), :sample, 60_000)

    {:ok,
     %{
       started: System.system_time(:second),
       times: %{},
       live: MapSet.new(),
       history: [],
       cpu: cpu()
     }}
  end

  @impl true
  def terminate(_, _), do: :telemetry.detach(__MODULE__)

  @doc false
  def event([:dispensa, :repo, :query], %{total_time: time}, _, _), do: record(:database, time)

  def event(
        [:phoenix, :endpoint, :stop],
        %{duration: time},
        %{conn: %{private: %{phoenix_live_view: {view, _, _}}}},
        _
      )
      when is_atom(view),
      do: record({:http, view}, time)

  def event([:phoenix, :live_view, stage, :stop], %{duration: time}, %{socket: socket}, _) do
    if Phoenix.LiveView.connected?(socket) do
      if stage == :mount, do: GenServer.cast(__MODULE__, {:live, self()})
      record({stage, socket.view}, time)
    end
  end

  def event(_, _, _, _), do: :ok

  @impl true
  def handle_cast({:duration, key, us}, state) do
    times =
      Map.update(state.times, key, {1, us, us}, fn {n, sum, peak} ->
        {n + 1, sum + us, max(peak, us)}
      end)

    {:noreply, %{state | times: times}}
  end

  def handle_cast({:live, pid}, state) do
    unless MapSet.member?(state.live, pid), do: Process.monitor(pid)
    {:noreply, %{state | live: MapSet.put(state.live, pid)}}
  end

  @impl true
  def handle_info({:DOWN, _, :process, pid, _}, state),
    do: {:noreply, %{state | live: MapSet.delete(state.live, pid)}}

  def handle_info(:sample, state) do
    Process.send_after(self(), :sample, 60_000)
    cpu = cpu()
    sample = summary(state, cpu)

    {:noreply,
     %{
       state
       | history: [sample | Enum.take(state.history, 59)],
         started: System.system_time(:second),
         times: %{},
         cpu: cpu
     }}
  end

  @impl true
  def handle_call(:snapshot, _, state),
    do: {:reply, %{current: summary(state, cpu()), history: state.history}, state}

  defp summary(state, cpu) do
    times =
      Map.new(state.times, fn {key, {n, sum, peak}} ->
        {key, %{count: n, mean_ms: sum / n / 1000, max_ms: peak / 1000}}
      end)

    %{
      since: state.started,
      operations: times,
      live_views: MapSet.size(state.live),
      beam_bytes: :erlang.memory(:total),
      persistent_bytes: :persistent_term.info().memory,
      cpu_percent: cpu_percent(state.cpu, cpu)
    }
  end

  # Linux cgroup v2 reports microseconds across all cores. One core = 100%.
  defp cpu do
    with {:ok, data} <- File.read("/sys/fs/cgroup/cpu.stat"),
         [_, us] <- Regex.run(~r/^usage_usec (\d+)/m, data) do
      {System.monotonic_time(:microsecond), String.to_integer(us)}
    else
      _ -> nil
    end
  end

  defp cpu_percent({start, a}, {stop, b}) when stop > start and b >= a,
    do: 100 * (b - a) / (stop - start)

  defp cpu_percent(_, _), do: nil
end
