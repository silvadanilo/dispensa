defmodule Dispensa.Repo.Migrations.AddAccounts do
  use Ecto.Migration

  def change do
    create table(:accounts) do
      add :username, :string, null: false, size: 32
      add :password_hash, :binary, null: false
      add :password_salt, :binary, null: false
      add :iterations, :integer, null: false
      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:accounts, [:username])

    create table(:account_invitations) do
      add :digest, :binary, null: false
      add :expires_at, :bigint, null: false
    end

    create unique_index(:account_invitations, [:digest])

    create table(:revoked_sessions, primary_key: false) do
      add :digest, :binary, null: false, primary_key: true
      add :expires_at, :bigint, null: false
    end

    create index(:revoked_sessions, [:expires_at])

    create table(:login_limits, primary_key: false) do
      add :bucket, :binary, null: false, primary_key: true
      add :attempts, :integer, null: false
      add :expires_at, :bigint, null: false
    end

    create index(:login_limits, [:expires_at])
  end
end
