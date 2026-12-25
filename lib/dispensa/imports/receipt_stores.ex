defmodule Dispensa.Imports.ReceiptStores do
  @moduledoc """
  A read-only view over saved receipt lines, after personal foods are merged.
  A corrected link replaces its old evidence without copying or replaying purchases.
  """
  alias Dispensa.{Imports, Stores}
  alias Dispensa.Imports.Identities

  def apply_to(foods, body) do
    history = Imports.history(body)

    if Enum.any?(history, fn {_, item} ->
         Enum.any?(item["links"] || %{}, &match?({_, "raw-" <> _}, &1))
       end) do
      collect(foods, Imports.history(Identities.resolve(body, foods)))
    else
      collect(foods, history)
    end
  end

  defp collect(foods, history) do
    purchases =
      for {_, %{"receipt" => %{"store" => shop, "lines" => lines}} = item} <- history,
          shop in Stores.retailers(),
          %{"key" => key} when is_binary(key) <- lines,
          !item["for_others"][key] and !item["expense_only"][key],
          id = item["links"][key],
          food = foods[id],
          !food["duplicate_of"] and food["store"] != "Base",
          uniq: true,
          do: {id, shop}

    for {id, shop} <- Enum.sort(purchases), reduce: foods do
      acc ->
        Map.update!(acc, id, fn food ->
          food
          |> Stores.associate(shop, nil)
          |> Map.update("receipt_stores", [shop], &Enum.uniq(&1 ++ [shop]))
        end)
    end
  end
end
