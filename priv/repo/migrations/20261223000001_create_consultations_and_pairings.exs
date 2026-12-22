defmodule Dispensa.Repo.Migrations.CreateConsultationsAndPairings do
  use Ecto.Migration

  def change do
    # The conversation that leads to a plan. One per kitchen, deleted on request.
    create table(:consultations, primary_key: false) do
      add :kitchen, :string, primary_key: true
      add :body, :map, null: false
      add :version, :integer, null: false, default: 1
      timestamps(type: :utc_datetime)
    end

    # Judgements on new kinds of products, added to priv/pairings.json.
    create table(:pairing_scores, primary_key: false) do
      add :a, :string, primary_key: true
      add :b, :string, primary_key: true
      add :score, :integer, null: false
      add :model, :string, null: false
      add :inserted_at, :utc_datetime, null: false
    end
  end
end
