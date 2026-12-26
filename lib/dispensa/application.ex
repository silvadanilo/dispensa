defmodule Dispensa.Application do
  use Application

  def start(_, _) do
    Dispensa.Bands.start()

    children = [
      Dispensa.Performance,
      Dispensa.MenuRuns,
      Dispensa.Repo,
      {Dispensa.Discovery.NameSearch, name: Dispensa.Discovery.NameSearch},
      {Phoenix.PubSub, name: Dispensa.PubSub},
      {Task.Supervisor, name: Dispensa.TaskSupervisor},
      Dispensa.Undo,
      {Oban, Application.fetch_env!(:dispensa, Oban)},
      DispensaWeb.Endpoint
    ]

    with {:ok, pid} <-
           Supervisor.start_link(children, strategy: :one_for_one, name: Dispensa.Supervisor) do
      load_pairings()
      {:ok, pid}
    end
  end

  # The menus also work with the table shipped with the app: a database that is
  # not migrated yet must not keep the application from starting.
  defp load_pairings do
    Dispensa.Pairings.reload()
  rescue
    _ -> :ok
  end

  def config_change(changed, _, removed) do
    DispensaWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end

defmodule Dispensa.Repo do
  use Ecto.Repo, otp_app: :dispensa, adapter: Ecto.Adapters.Postgres
end
