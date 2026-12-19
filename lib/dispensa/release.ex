defmodule Dispensa.Release do
  @moduledoc "Migrazioni eseguite da Dokku prima di avviare la nuova release."

  def migrate do
    {:ok, _} = Application.ensure_all_started(:ssl)
    :ok = Application.ensure_loaded(:dispensa)

    for repo <- Application.fetch_env!(:dispensa, :ecto_repos) do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end

    :ok
  end
end
