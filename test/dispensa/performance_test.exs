defmodule Dispensa.PerformanceTest do
  use ExUnit.Case, async: false
  alias Dispensa.{Kitchens, Performance, Repo}
  alias Ecto.Adapters.SQL.Sandbox

  test "metrics contain only aggregated timings and sizes" do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    Kitchens.ready()
    assert %{count: 1, bytes: n, largest_bytes: n} = Performance.documents()
    assert n > 0
    assert :ok == Performance.measure(:search, fn -> :ok end)

    :telemetry.execute([:dispensa, :repo, :query], %{total_time: 100}, %{query: "private example"})

    snapshot = Performance.snapshot()
    refute inspect(snapshot, limit: :infinity) =~ "private example"
    assert snapshot.current.operations.database.count > 0
    assert snapshot.current.operations.search.count > 0
    assert snapshot.current.beam_bytes > 0
    assert snapshot.current.persistent_bytes > 0
  end
end
