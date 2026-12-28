defmodule Dispensa.Cookbook.Store do
  @moduledoc """
  Where the list of `Dispensa.Cookbook` is kept: one row of the database, that the owner
  loads from a file. The list is private and never goes in the repository.

  `mix dispensa.sources --cookbook FILE` writes the file. Only the fields below are
  stored, so that a text or a photo of a site cannot get in by mistake.

  Optional: `amounts` (grams of the forms), `minutes` (`active`, `total`), `serves`
  (people), `tools` (ids of `Dispensa.Tools`) and `keeps` (`fridge` days, `freezer`).
  """
  use Ecto.Schema
  alias Dispensa.Repo
  alias Dispensa.Sources.Course
  alias Dispensa.Tools

  @fields ~w(id title url site language kind taste forms more partial course amounts minutes serves tools keeps)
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
      Enum.all?(forms, &text?/1) and is_integer(more) and more >= 0 and
      amounts?(record["amounts"], forms) and minutes?(record["minutes"]) and
      serves?(record["serves"]) and tools?(record["tools"]) and keeps?(record["keeps"])
  end

  defp valid?(_), do: false

  # Grams by form, when the site said them.
  defp amounts?(nil, _), do: true

  defp amounts?(%{} = amounts, forms),
    do:
      map_size(amounts) <= 60 and
        Enum.all?(amounts, fn {form, grams} ->
          form in forms and is_number(grams) and grams > 0 and grams <= 20_000
        end)

  defp amounts?(_, _), do: false

  # Minutes of work and in all; the work is never longer than the whole.
  defp minutes?(nil), do: true

  defp minutes?(%{"total" => total} = minutes) when total in 1..10_000,
    do:
      Enum.all?(minutes, fn
        {"total", _} -> true
        {"active", n} -> n in 1..total
        _ -> false
      end)

  defp minutes?(_), do: false

  defp serves?(serves), do: is_nil(serves) or serves in 1..100

  defp tools?(nil), do: true

  defp tools?([_ | _] = tools) do
    ids = Enum.map(Tools.all(), &elem(&1, 0))
    length(tools) <= length(ids) and tools == Enum.uniq(tools) and Enum.all?(tools, &(&1 in ids))
  end

  defp tools?(_), do: false

  # Days in the fridge, and whether it freezes: nothing else, and never «no».
  defp keeps?(nil), do: true

  defp keeps?(%{} = keeps) when keeps != %{},
    do:
      Enum.all?(keeps, fn
        {"fridge", days} -> days in 1..180
        {"freezer", freezes} -> freezes == true
        _ -> false
      end)

  defp keeps?(_), do: false

  # PostgreSQL has no place for a null byte in a document.
  defp text?(text),
    do:
      is_binary(text) and text != "" and byte_size(text) <= 500 and
        not String.contains?(text, <<0>>)
end
