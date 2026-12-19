defmodule Dispensa.Repo.Migrations.CreateKitchen do
  use Ecto.Migration

  def up do
    create table(:kitchen_documents, primary_key: false) do
      add :key, :string, primary_key: true
      add :version, :integer, null: false, default: 1
      add :body, :map, null: false
      timestamps(type: :utc_datetime)
    end

    Oban.Migration.up()
  end

  def down do
    Oban.Migration.down(version: 1)
    drop table(:kitchen_documents)
  end
end
