defmodule Dispensa.Catalog do
  @moduledoc """
  Public, bundled products only. Build the release from JSON and the current
  menu rules. No discovery, user data or database access during assembly.
  """
  @filename "catalog.etf"

  def load(priv \\ Application.app_dir(:dispensa, "priv")) do
    path = Path.join(priv, @filename)

    case File.read(path) do
      {:ok, bytes} -> decode(bytes)
      {:error, :enoent} -> from_json()
      {:error, reason} -> raise File.Error, reason: reason, action: "read", path: path
    end
  end

  def write!(priv, foods \\ from_json()) do
    bytes = :erlang.term_to_binary(foods, [:compressed])
    ^foods = decode(bytes)
    File.write!(Path.join(priv, @filename), bytes)
  end

  defp decode(bytes), do: :erlang.binary_to_term(bytes, [:safe])

  defp from_json do
    paths = [
      Application.app_dir(:dispensa, "priv/catalog.json")
      | Path.wildcard(Application.app_dir(:dispensa, "priv/products/*.json"))
    ]

    for path <- paths,
        raw <- Jason.decode!(File.read!(path)),
        f = Dispensa.MenuForms.apply_to(raw),
        into: %{} do
      if Path.basename(path) == "catalog.json" do
        {f["id"], f}
      else
        {f["id"], Map.put_new(f, "added_at", DateTime.to_unix(~U[2026-12-19 00:00:00Z]))}
      end
    end
  end
end
