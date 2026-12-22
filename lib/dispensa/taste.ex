defmodule Dispensa.Taste do
  @moduledoc """
  What earlier votes and logged meals suggest about a dish not voted yet.

  Nothing is stored: every plan derives the signals again from the votes and
  the diary, so changing or removing a vote also removes its effect. A direct
  vote always counts more, and a signal never excludes a dish.

  * A vote on a dish speaks a little for the other dishes that combine its
    two main products, and less for those made with the same technique.
  * A dish logged in the last two weeks can wait, more so if it was recent.
  """
  @days 14
  @pair 0.8
  @technique 0.5
  # Below the reward of a direct four-star vote.
  @limit 1.0
  @again 1.6
  @again_technique 0.4

  @none %{pairs: %{}, techniques: %{}, eaten: []}

  def none, do: @none

  def build(body, recipes, foods, week) do
    known = Map.merge(recipes, body["recipes"] || %{})

    votes =
      for {id, vote} <- body["recipe_ratings"] || %{},
          vote in 1..5,
          recipe = known[id],
          is_map(recipe),
          do: {recipe, (vote - 3) / 2}

    %{
      pairs: average(votes, &main_pair(&1["items"], foods)),
      techniques: average(votes, & &1["template"]),
      eaten: eaten(body, known, Date.from_iso8601!(week))
    }
  end

  # One vote moves the estimate only part of the way. Several votes that
  # agree approach the full value, and opposite ones cancel out.
  defp average(votes, key) do
    votes
    |> Enum.group_by(fn {recipe, _} -> key.(recipe) end, &elem(&1, 1))
    |> Map.delete(nil)
    |> Map.new(fn {k, values} -> {k, Enum.sum(values) / (length(values) + 1)} end)
  end

  # The two products with the most energy characterize a dish. Oil and other
  # seasonings are excluded: sharing them says nothing about a combination.
  defp main_pair(items, foods) when is_map(items) do
    if Enum.all?(items, fn {id, q} -> is_map(foods[id]) and is_number(q) end) do
      items
      |> Enum.reject(fn {id, q} -> q < 25 or foods[id]["kcal"] > 800 end)
      |> Enum.sort_by(fn {id, q} -> {-foods[id]["kcal"] * q, id} end)
      |> Enum.take(2)
      |> Enum.map(&elem(&1, 0))
      |> case do
        [a, b] -> Enum.sort([a, b])
        _ -> nil
      end
    end
  end

  defp main_pair(_, _), do: nil

  # Days are relative to the Monday of the planned week, so a past day of the
  # same week and the previous weeks follow one rule.
  defp eaten(body, known, monday) do
    for {week, %{"meals" => meals}} <- body["weeks"] || %{},
        {:ok, start} <- [Date.from_iso8601(week)],
        offset = Date.diff(start, monday),
        offset <= 0 and offset >= -(@days + 6),
        {key, %{"done" => true, "id" => id}} <- meals,
        {day, _} <- [Integer.parse(key)],
        do: {offset + day, id, known[id]["template"]}
  end

  @doc "A bounded preference for a dish without its own vote."
  def affinity(taste, recipe, foods) do
    pair = Map.get(taste.pairs, pair_key(taste, recipe, foods), 0.0)
    technique = Map.get(taste.techniques, recipe["template"], 0.0)
    (@pair * pair + @technique * technique) |> max(-@limit) |> min(@limit)
  end

  defp pair_key(%{pairs: pairs}, _, _) when map_size(pairs) == 0, do: nil
  defp pair_key(_, recipe, foods), do: main_pair(recipe["items"], foods)

  @doc "How much a dish logged in the days before `day` should wait."
  def recent(%{eaten: []}, _, _, _), do: 0.0

  def recent(%{eaten: eaten}, dish, technique, day) do
    for {date, id, family} <- eaten,
        ago = day - date,
        ago > 0 and ago <= @days,
        weight = weight(id == dish, technique != nil and family == technique),
        reduce: 0.0 do
      worst -> max(worst, weight * (1 - ago / (@days + 1)))
    end
  end

  defp weight(true, _), do: @again
  defp weight(_, true), do: @again_technique
  defp weight(_, _), do: 0.0

  @doc "The signals behind a proposal, in the words shown to the person."
  def reasons(body, recipes, foods, week, recipe, day) do
    taste = build(body, recipes, foods, week)
    vote = body["recipe_ratings"][recipe["id"]]
    pair = Map.get(taste.pairs, pair_key(taste, recipe, foods), 0.0)
    technique = Map.get(taste.techniques, recipe["template"], 0.0)

    [
      vote in [4, 5] && "Gli hai dato #{vote} stelle.",
      is_nil(vote) && pair > 0 && "Hai apprezzato un piatto con gli stessi prodotti principali.",
      is_nil(vote) && pair <= 0 && technique > 0 &&
        "Hai apprezzato altri piatti preparati in modo simile.",
      (recent(taste, recipe["original_id"] || recipe["id"], nil, day) == 0 and
         repeated?(body, recipe["id"])) && "Non lo mangi da più di due settimane."
    ]
    |> Enum.filter(&is_binary/1)
  end

  defp repeated?(body, id) do
    Enum.any?(body["weeks"] || %{}, fn {_, week} ->
      Enum.any?(week["meals"] || %{}, fn {_, meal} -> meal["done"] && meal["id"] == id end)
    end)
  end
end
