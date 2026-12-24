defmodule Dispensa.Stores do
  @moduledoc """
  Store links combine public evidence and private purchases in one kitchen.
  Multiple retailers selling the same pack share a rating and stock.
  """
  @retailers [
    "Aldi",
    "Amazon",
    "Amazon Fresh",
    "Bennet",
    "Carrefour",
    "Conad",
    "Coop",
    "Crai",
    "Decò",
    "Despar",
    "Dpiù",
    "Esselunga",
    "Eurospin",
    "Famila",
    "Il Gigante",
    "In’s",
    "Iper",
    "Iperal",
    "KoRo",
    "Lidl",
    "MD",
    "NaturaSì",
    "Pam",
    "Penny",
    "Prix",
    "Tigros",
    "Todis",
    "Tosano",
    "Unes"
  ]
  @owner_choices ["Esselunga", "KoRo", "Lidl", "Tigros"]

  def retailers, do: @retailers
  def labels, do: @retailers ++ ["Base", "Altro"]
  def defaults(:home), do: %{"preferred" => @owner_choices, "strict" => false}
  def defaults({:user, _}), do: %{"preferred" => [], "strict" => false}

  def parse(params) do
    choices = Map.get(params, "stores", [])
    strict = params["strict"] == "yes"

    cond do
      not is_list(choices) or not Enum.all?(choices, &(&1 in @retailers)) ->
        {:error, "Scegli i supermercati dall’elenco."}

      choices == [] and strict ->
        {:error, "Seleziona almeno un supermercato o disattiva il filtro esclusivo."}

      true ->
        {:ok, %{"preferred" => Enum.filter(@retailers, &(&1 in choices)), "strict" => strict}}
    end
  end

  def outlets(food), do: [food["store"] | Map.keys(food["also_at"] || %{})]

  def associate(food, shop, source) do
    cond do
      food["store"] == "Base" or shop in outlets(food) -> food
      food["store"] == "Altro" -> Map.put(food, "store", shop)
      true -> Map.put(food, "also_at", Map.put(food["also_at"] || %{}, shop, source))
    end
  end

  def counts(foods), do: foods |> Map.values() |> Enum.flat_map(&outlets/1) |> Enum.frequencies()

  def preferred?(food, choices) do
    store = food["store"]
    also = food["also_at"]
    Enum.any?(choices, fn shop -> shop == store or (is_map(also) and is_map_key(also, shop)) end)
  end

  def outside?(food, choices),
    do: choices != [] and food["store"] != "Base" and not preferred?(food, choices)

  @doc "An excluded shop can supply only what is already in the pantry."
  def stock_only?(food, %{"strict" => true, "preferred" => shops}), do: outside?(food, shops)
  def stock_only?(_, _), do: false

  def shop(food, choices) do
    Enum.find(outlets(food), food["store"], &(&1 in choices))
  end

  def order(store, choices) do
    cond do
      store in choices -> 0
      store == "Base" -> 1
      true -> 2
    end
  end

  def outside_items(items, foods, choices) do
    Enum.filter(Map.keys(items), &outside?(Map.fetch!(foods, &1), choices))
  end
end
