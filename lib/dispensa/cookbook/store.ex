defmodule Dispensa.Cookbook.Store do
  @moduledoc """
  Where the list of `Dispensa.Cookbook` is kept: one row of the database, that the owner
  loads from a file. The list is private and never goes in the repository.

  `mix dispensa.sources --cookbook FILE` writes the file. Only the fields below are
  stored, so that a text or a photo of a site cannot get in by mistake.
  """
  use Ecto.Schema
  alias Dispensa.Repo
  alias Dispensa.Sources.Course

  @fields ~w(id title url site language kind taste forms more partial course)
  @texts ~w(id title url site language kind taste)
  @most 10_000
  @unreadable "Il file non è un elenco di ricette di Dispensa. Quello di prima è rimasto."

  @primary_key {:id, :string, autogenerate: false}
  schema "cookbooks" do
    field :body, :map
    timestamps(type: :utc_datetime)
  end

  @doc "The stored records, none when nobody loaded them."
  def records do
    case Repo.get(__MODULE__, "recipes") do
      nil -> []
      row -> row.body["recipes"]
    end
  end

  @doc "Replace the whole list with the text of a file, or say why not."
  def replace(text) do
    with {:ok, [_ | _] = records} when length(records) <= @most <- Jason.decode(text),
         true <- Enum.all?(records, &valid?/1) do
      records = records |> Enum.map(&Map.take(&1, @fields)) |> Enum.uniq_by(& &1["id"])

      Repo.insert!(%__MODULE__{id: "recipes", body: %{"recipes" => records}},
        on_conflict: {:replace, [:body, :updated_at]},
        conflict_target: :id
      )

      {:ok, length(records)}
    else
      _ -> {:error, @unreadable}
    end
  end

  defp valid?(%{"url" => "https://" <> _, "forms" => forms, "more" => more} = record) do
    record["partial"] in [nil, true, false] and record["course"] in [nil | Course.all()] and
      Enum.all?(@texts, &text?(record[&1])) and is_list(forms) and length(forms) <= 60 and
      Enum.all?(forms, &text?/1) and is_integer(more) and more >= 0
  end

  defp valid?(_), do: false

  # PostgreSQL has no place for a null byte in a document.
  defp text?(text),
    do:
      is_binary(text) and text != "" and byte_size(text) <= 500 and
        not String.contains?(text, <<0>>)
end
