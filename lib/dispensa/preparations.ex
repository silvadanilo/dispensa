defmodule Dispensa.Preparations do
  @moduledoc """
  A cooked batch is a private food. Its nutrition is frozen when the yield
  is weighed, so portions use only the batch, never its raw ingredients.
  """
  alias Dispensa.{Intake, Kitchen, Nutrients, Planner, Product}

  @macros ~w(kcal protein carbs fat)

  def preview(body, foods, %{"name" => name, "yield" => weight, "qty" => qty})
      when is_binary(name) and is_map(qty) and map_size(qty) in 1..50 do
    items = for {id, value} <- qty, foods[id], n = amount(value), into: %{}, do: {id, n}

    with name = String.trim(name),
         true <- String.length(name) in 2..90 and not String.contains?(name, <<0>>),
         true <- map_size(items) == map_size(qty),
         yield when is_number(yield) <- Product.number(weight, 1, 100_000) do
      # Incomplete micronutrients stay unknown, not zero or a partial sum.
      values =
        for {key, info} <- Intake.totals(foods, items, @macros ++ Nutrients.keys()),
            info.known == info.total,
            into: %{},
            do: {key, info.value * 100 / yield}

      used = Map.new(items, fn {id, qty} -> {id, min(qty, body["stock"][id] || 0)} end)

      labels =
        for {id, q} <- items,
            do: "#{foods[id]["name"]} (#{Nutrients.format(q)} #{foods[id]["unit"]})"

      if Enum.all?(@macros, fn key ->
           is_number(values[key]) and values[key] <= if(key == "kcal", do: 1000, else: 100)
         end) do
        batch = %{"yield" => yield, "items" => items, "used" => used, "withdrawals" => []}

        food =
          Map.merge(values, %{
            "id" => Product.uid(),
            "name" => name,
            "brand" => "Fatto in casa",
            "store" => "Base",
            "source" => "Stima dagli ingredienti e dal peso finale",
            "manual_only" => true,
            "unit" => "g",
            "ingredients" => Enum.join(labels, ", "),
            "estimated" => true,
            "gluten" => Enum.any?(items, fn {id, _} -> foods[id]["gluten"] == true end),
            "batch" => batch
          })

        {:ok, food}
      else
        {:error, "Controlla la resa e i valori nutrizionali degli ingredienti."}
      end
    else
      _ -> invalid()
    end
  end

  def preview(_, _, _), do: invalid()
  defp invalid, do: {:error, "Indica nome, peso finale e quantità di ciascun ingrediente."}

  defp amount(value) do
    case Product.number(value, 0.01, 100_000) do
      n when is_number(n) and n > 0 -> n
      _ -> nil
    end
  end

  # Only the server-side result of preview/3, never client input.
  def confirm(body, %{"id" => id, "batch" => batch} = food) do
    if body["foods"][id] ||
         Enum.any?(batch["used"], fn {key, n} -> n > (body["stock"][key] || 0) end) do
      {:error, "Anteprima già salvata o scorte cambiate. Ricontrolla le quantità."}
    else
      stock =
        Enum.reduce(batch["used"], body["stock"], fn
          {_, n}, stock when n == 0 -> stock
          {key, n}, stock -> Map.update!(stock, key, &Product.round_qty(&1 - n))
        end)

      food = put_in(food, ["batch", "created"], System.system_time(:second))

      {:ok,
       body |> put_in(["foods", id], food) |> Map.put("stock", Map.put(stock, id, batch["yield"]))}
    end
  end

  def portion(body, id, value) do
    with %{} <- body["foods"][id]["batch"],
         amount when is_number(amount) <- amount(value),
         current when is_number(current) and current >= amount <- body["stock"][id] do
      {:ok,
       %{
         qty: amount,
         left: Product.round_qty(current - amount),
         totals: Planner.totals(body["foods"], %{id => amount})
       }}
    else
      _ -> {:error, "Indica una porzione entro la quantità disponibile."}
    end
  end

  # Stock-only movement, e.g. a portion served to a guest. For one's own
  # meals the ordinary Kitchen.toggle_done/4 path handles the same food.
  def withdraw(body, id, value) do
    with {:ok, serving} <- portion(body, id, value) do
      {:ok,
       body
       |> put_in(["stock", id], serving.left)
       |> update_in(["foods", id, "batch", "withdrawals"], &[serving.qty | &1])}
    end
  end

  def restore(body, id) do
    case body["foods"][id]["batch"]["withdrawals"] do
      [qty | rest] ->
        {:ok,
         body
         |> update_in(["stock", id], &Product.round_qty((&1 || 0) + qty))
         |> put_in(["foods", id, "batch", "withdrawals"], rest)}

      _ ->
        {:error, "Nessun prelievo da annullare."}
    end
  end

  def undo(body, id) do
    with %{"withdrawals" => [], "yield" => yield} = batch <- body["foods"][id]["batch"],
         true <- Product.round_qty(body["stock"][id]) == Product.round_qty(yield),
         false <- referenced?(body, id) do
      stock =
        body["stock"]
        |> Map.delete(id)
        |> Kitchen.add(Map.reject(batch["used"], fn {_, n} -> n == 0 end))

      {:ok, body |> Map.put("stock", stock) |> update_in(["foods"], &Map.delete(&1, id))}
    else
      _ ->
        {:error,
         "La preparazione è già in uso o la quantità è cambiata. Le scorte restano invariate."}
    end
  end

  defp referenced?(body, id) do
    body["ratings"][id] != nil or
      Enum.any?(body["recipes"], fn {_, r} -> r["items"][id] end) or
      Enum.any?(body["weeks"], fn {_, w} ->
        Enum.any?(w["meals"], fn {_, m} -> m["items"][id] || m["used"][id] end)
      end) or
      Enum.any?(body["foods"], fn {_, f} -> f["batch"]["items"][id] end) or
      Enum.any?(body["imports"] || %{}, fn {_, item} ->
        id in Map.values(item["links"] || %{})
      end)
  end
end
