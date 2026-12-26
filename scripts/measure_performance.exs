# MIX_ENV=test mix run scripts/measure_performance.exs
alias Dispensa.{Discovery, Kitchen, Kitchens, Repo}
alias Ecto.Adapters.SQL.Sandbox

unless Mix.env() == :test and Repo.config()[:hostname] in ["127.0.0.1", "localhost", "::1"] and
         Repo.config()[:database] == "dispensa_test" do
  raise "Serve il database locale dispensa_test"
end

ExUnit.start(autorun: false)
Dispensa.TestOptions.start()
Sandbox.mode(Repo, :manual)

defmodule Dispensa.NavigationMeasurement do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  @endpoint DispensaWeb.Endpoint

  @tag timeout: 180_000
  test "navigation and menu with synthetic data" do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    assert %{rows: [[0]]} = Repo.query!("SELECT count(*) FROM kitchen_documents")
    Application.put_env(:dispensa, Discovery, cache: true)
    Kitchens.ready(:home, &Kitchens.with_menu/1)
    conn = Kitchens.sign_in()

    IO.puts(
      "Pagina | prima apertura ms | mediana 5 aperture ms | mediana processo KiB | dopo GC KiB"
    )

    for path <- ~w(/ /prodotti /casa /spesa /settimana /prodotti?cerca=tofu /prodotti?cerca=latte) do
      [{first, _, _} | runs] =
        for _ <- 1..6 do
          {us, {:ok, view, _}} = :timer.tc(fn -> live(conn, path) end)
          {:memory, bytes} = Process.info(view.pid, :memory)
          # Outside the timed interval, only in the synthetic benchmark.
          :erlang.garbage_collect(view.pid)
          {:memory, retained} = Process.info(view.pid, :memory)
          GenServer.stop(view.pid, :normal)
          {round(us / 1000), round(bytes / 1024), round(retained / 1024)}
        end

      IO.puts("#{path} | #{first} | #{median(runs, 0)} | #{median(runs, 1)} | #{median(runs, 2)}")
    end

    date = ~D[2027-01-11]
    week = Kitchen.week_id(date)
    body = Kitchens.planned(Kitchen.initial(), %{}, date)

    for _ <- 1..3 do
      {us, menu} =
        :timer.tc(fn ->
          Kitchen.compose(
            body,
            week,
            Kitchen.catalog("catalog"),
            Kitchen.catalog("recipes"),
            date
          )
        end)

      assert map_size(Kitchen.meals(menu, week)) == 28
      IO.puts("Menù 28 pasti | #{round(us / 1000)} ms")
    end

    IO.inspect(:persistent_term.info().memory, label: "persistent_term bytes")

    if Code.ensure_loaded?(Dispensa.Performance) do
      IO.inspect(apply(Dispensa.Performance, :documents, []), label: "Cucina sintetica")
      IO.inspect(apply(Dispensa.Performance, :snapshot, []).current, label: "Metriche")
    end
  end

  defp median(runs, i), do: runs |> Enum.map(&elem(&1, i)) |> Enum.sort() |> Enum.at(2)
end

if ExUnit.run().failures > 0, do: System.halt(1)
