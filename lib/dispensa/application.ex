defmodule Dispensa.Application do
  use Application

  def start(_, _) do
    children = [
      Dispensa.Repo,
      {Dispensa.Discovery.NameSearch, name: Dispensa.Discovery.NameSearch},
      {Phoenix.PubSub, name: Dispensa.PubSub},
      {Task.Supervisor, name: Dispensa.TaskSupervisor},
      {Oban, Application.fetch_env!(:dispensa, Oban)},
      DispensaWeb.Endpoint
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Dispensa.Supervisor)
  end

  def config_change(changed, _, removed) do
    DispensaWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end

defmodule Dispensa.Repo do
  use Ecto.Repo, otp_app: :dispensa, adapter: Ecto.Adapters.Postgres
end
