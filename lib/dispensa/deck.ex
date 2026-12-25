defmodule Dispensa.Deck do
  @moduledoc """
  The products to vote one at a time: does this one appeal to you?

  Only what is eaten as it is or nearly so. Oil, passata, dry pasta or a flour
  say nothing alone: they are judged inside a dish. Products already voted, to
  avoid, or sold outside the person's shops stay out.

  The order goes through many kinds of food before showing a second brand of
  the same one. The votes given so far bring the kinds that appeal closer and
  send the others back, without hiding them.
  """
  alias Dispensa.{Bands, Plan, Planner, Stores, Taste}

  # How early a role comes, by how much a vote on it can change a meal.
  @roles [
    {~w(tofu smoked_tofu herb_tofu ready_tofu tempeh patty falafel strips slices soy_burger
        microwave_burger stewed_legume curry)a, 0.0},
    {~w(ready_soup soup ready_meal sandwich steamed_dumplings gazpacho marinara filled_pasta
        curry_rice)a, 0.2},
    {~w(edamame lupini hummus savory_spread gnocchi wrap flatbread vegetable_stew
        seasoned_vegetable seasoned_mushrooms artichokes warm_potatoes oven_potatoes mash)a, 0.5},
    {~w(legume pulse bread pan_bread frisella warm_grain grain farro warm_rice quinoa_mix olives
        sundried_tomato avocado tomato salad leaves corn pickled kimchi vegetable
        fresh_vegetable raw_vegetable carrot green_beans ready_vegetable frozen_vegetable
        frozen_spinach frozen_mushrooms)a, 1.0}
  ]
  @early for {roles, wait} <- @roles, role <- roles, into: %{}, do: {role, wait}

  @size 6
  # A product set aside comes back after this many days.
  @days 30

  @doc "Whether a vote on this product alone makes sense."
  def role?(role), do: is_map_key(@early, role)

  @doc """
  Fill the queue of ids up to a few cards. What is already in it keeps its
  place, so the card seen underneath is the one that comes next.
  """
  def fill(queue, body, foods, today) do
    skipped = skipped(body, today)
    avoided = Plan.containing(foods, body["plan"]["avoid"])
    open? = &open?(&1, body, foods, skipped, avoided)
    kept = Enum.filter(queue, open?)

    if length(kept) >= div(@size, 2),
      do: kept,
      else: kept ++ more(kept, body, foods, open?)
  end

  defp more(kept, body, foods, open?) do
    signals = Taste.families(body, foods)
    names = MapSet.new(kept, &same(foods[&1]))

    voted =
      for {id, _} <- body["ratings"], food = foods[id], reduce: %{} do
        seen -> Map.update(seen, Bands.info(food).family, 1, &(&1 + 1))
      end

    seen =
      Enum.reduce(kept, voted, fn id, seen ->
        Map.update(seen, Bands.info(foods[id]).family, 1, &(&1 + 1))
      end)

    foods
    |> Map.keys()
    |> Enum.filter(&(&1 not in kept and open?.(&1)))
    |> Enum.sort_by(&{:erlang.phash2(&1), &1})
    |> Enum.uniq_by(&same(foods[&1]))
    |> Enum.reject(&(same(foods[&1]) in names))
    |> Enum.group_by(&Bands.info(foods[&1]).family)
    |> Enum.flat_map(fn {family, ids} ->
      from = seen[family] || 0
      signal = signals[family] || 0.0

      for {id, n} <- Enum.with_index(ids, from) do
        # A kind that appeals fully shows its next brand two rounds earlier.
        {n + @early[Bands.info(foods[id]).role] - 2.0 * signal, :erlang.phash2(id), id}
      end
    end)
    |> Enum.sort()
    |> Enum.take(@size - length(kept))
    |> Enum.map(&elem(&1, 2))
  end

  # The same product sold with two codes is one card.
  defp same(food),
    do: {String.downcase(food["name"] || ""), String.downcase(food["brand"] || "")}

  defp open?(id, body, foods, skipped, avoided) do
    with %{} = food <- foods[id],
         true <- is_nil(body["ratings"][id]) and not is_map_key(skipped, id),
         true <- id not in avoided and is_nil(food["duplicate_of"]),
         true <- Planner.suggestible_food?(id, food),
         %{eligible: true, role: role} <- Bands.info(food),
         true <- role?(role) do
      (body["stock"][id] || 0) > 0 or
        not Stores.outside?(food, body["stores"]["preferred"] || [])
    else
      _ -> false
    end
  end

  @doc "Set a product aside for a while, without a vote."
  def skip(body, id, today),
    do: Map.put(body, "skipped", Map.put(skipped(body, today), id, Date.to_iso8601(today)))

  defp skipped(body, today) do
    limit = today |> Date.add(-@days) |> Date.to_iso8601()
    Map.filter(body["skipped"] || %{}, fn {_, date} -> date > limit end)
  end
end
