defmodule Dispensa.PartitionTimings do
  @moduledoc "Report elapsed test module times, including setup_all and teardown."
  use GenServer

  @impl true
  def init(options), do: {:ok, %{running: %{}, files: %{}, max_cases: options[:max_cases]}}

  @impl true
  def handle_cast({:module_started, module}, state) do
    key = {module.name, module.parameters}
    {:noreply, put_in(state.running[key], System.monotonic_time(:microsecond))}
  end

  def handle_cast({:module_finished, module}, state) do
    key = {module.name, module.parameters}
    {started, running} = Map.pop(state.running, key)
    elapsed = System.monotonic_time(:microsecond) - started
    file = Path.relative_to_cwd(module.file)
    tests = Enum.count(module.tests, &is_nil(&1.state))

    files =
      Map.update(state.files, file, {tests, elapsed}, fn {count, duration} ->
        {count + tests, duration + elapsed}
      end)

    {:noreply, %{state | running: running, files: files}}
  end

  def handle_cast({:suite_finished, _}, state) do
    timings =
      for {file, {tests, elapsed}} <- Enum.sort(state.files) do
        "PARTITION_TIMING #{file} #{tests} #{elapsed}"
      end

    IO.puts(Enum.join(["", "PARTITION_TIMINGS max_cases=#{state.max_cases}" | timings], "\n"))
    {:noreply, state}
  end

  def handle_cast(_, state), do: {:noreply, state}
end
