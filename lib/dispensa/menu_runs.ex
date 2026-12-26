defmodule Dispensa.MenuRuns do
  @moduledoc """
  Share an in-flight automatic week on this node. The first LiveView task
  computes it. Each page still reconciles and saves against its own version.
  No menu or kitchen is retained once the task finishes.
  """
  use GenServer
  alias Dispensa.{Kitchen, Pairings}

  def start_link(_), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  def compose(document, weeks, body, foods, recipes, today) do
    inputs = digest({document, today, recipes, Pairings.learned(), catalog_changes(foods)})

    Enum.reduce(weeks, body, fn week, current ->
      # The previous week's result and local, unsaved edits affect this week.
      key = digest({inputs, week, current})
      run(key, fn -> Kitchen.compose(current, week, foods, recipes, today) end)
    end)
  end

  # The release is immutable. Avoid serializing the entire shared catalogue
  # in every task. A subset (e.g. a test fixture) also needs its missing IDs.
  defp catalog_changes(foods) do
    base = Kitchen.catalog("catalog")
    if foods === base, do: {%{}, []}, else: changes(foods, base)
  end

  defp changes(foods, base) do
    changed = for {id, food} <- foods, base[id] !== food, into: %{}, do: {id, food}
    removed = for {id, _} <- base, not is_map_key(foods, id), do: id
    {changed, removed}
  end

  defp digest(term), do: :crypto.hash(:sha256, :erlang.term_to_iovec(term))

  @doc false
  def run(key, fun) do
    case GenServer.call(__MODULE__, {:join, key}, :infinity) do
      :compute ->
        try do
          result = fun.()
          :ok = GenServer.call(__MODULE__, {:done, key, {:ready, result}}, :infinity)
          result
        catch
          kind, reason ->
            GenServer.cast(__MODULE__, {:abort, key, self()})
            :erlang.raise(kind, reason, __STACKTRACE__)
        end

      {:ready, result} ->
        result

      :retry ->
        run(key, fun)
    end
  end

  @impl true
  def init(state), do: {:ok, state}

  @impl true
  def handle_call({:join, key}, {pid, _} = from, runs) do
    case runs[key] do
      nil ->
        entry = {pid, Process.monitor(pid), []}
        {:reply, :compute, Map.put(runs, key, entry)}

      {owner, ref, waiting} ->
        {:noreply, Map.put(runs, key, {owner, ref, [from | waiting]})}
    end
  end

  def handle_call({:done, key, reply}, {pid, _}, runs) do
    {:reply, :ok, finish(runs, key, pid, reply)}
  end

  @impl true
  def handle_cast({:abort, key, pid}, runs), do: {:noreply, finish(runs, key, pid, :retry)}

  @impl true
  def handle_info({:DOWN, ref, :process, pid, _}, runs) do
    # A closed page must not strand the other pages waiting for its work.
    remaining =
      for {key, {^pid, ^ref, _}} <- runs, reduce: runs do
        acc -> finish(acc, key, pid, :retry)
      end

    {:noreply, remaining}
  end

  defp finish(runs, key, pid, reply) do
    case runs[key] do
      {^pid, ref, waiting} ->
        Process.demonitor(ref, [:flush])
        Enum.each(waiting, &GenServer.reply(&1, reply))
        Map.delete(runs, key)

      _ ->
        runs
    end
  end
end
