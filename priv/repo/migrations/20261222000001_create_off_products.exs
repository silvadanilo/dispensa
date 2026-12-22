defmodule Dispensa.Repo.Migrations.CreateOffProducts do
  use Ecto.Migration

  @sha256 "a1095a427890a3e71ecf161c0977503129ead6e354f1576b0d9d42ff341b36a1"

  def up do
    data = Application.app_dir(:dispensa, "priv/discovery/off-20261222.json.gz") |> File.read!()
    @sha256 = :crypto.hash(:sha256, data) |> Base.encode16(case: :lower)
    %{"date" => "2026-12-22", "items" => items} = data |> :zlib.gunzip() |> Jason.decode!()

    create table(:off_products, primary_key: false) do
      add :code, :string, primary_key: true
      add :shops, {:array, :string}, null: false
      add :search, :text, null: false
      add :body, :map, null: false
    end

    flush()

    items
    |> Enum.chunk_every(250)
    |> Enum.each(fn batch ->
      rows =
        for item <- batch do
          search =
            Enum.map_join(~w(name brand ingredients code), " ", &item[&1])
            |> String.downcase()
            |> String.normalize(:nfd)
            |> String.replace(~r/\p{M}/u, "")

          %{code: item["code"], shops: item["shops"], search: search, body: item}
        end

      repo().insert_all("off_products", rows, log: false)
    end)

    12_563 = repo().aggregate("off_products", :count, :code)
    execute("ANALYZE off_products")
    IO.puts("Archivio OFF: 12563 codici distinti verificati in PostgreSQL")
  end

  def down, do: drop(table(:off_products))
end
