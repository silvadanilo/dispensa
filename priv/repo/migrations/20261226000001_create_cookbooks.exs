defmodule Dispensa.Repo.Migrations.CreateCookbooks do
  use Ecto.Migration

  def change do
    # The list of the real recipes: one row, loaded by the owner from a file.
    create table(:cookbooks, primary_key: false) do
      add :id, :string, primary_key: true
      add :body, :map, null: false
      timestamps(type: :utc_datetime)
    end
  end
end
