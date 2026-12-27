defmodule Dispensa.Discovery.Suggestions do
  @moduledoc "Untried products for the current plan and pantry."
  alias Dispensa.{Bands, Equivalents, Plan, Planner, Plates}
  alias Dispensa.Discovery.Ranking

  # Never tried, sold where the person shops and usable in a plate.
  def best(body, foods) do
    preferred = body["stores"]["preferred"]
    avoided = Plan.excluded(foods, body["plan"])

    home = for {id, q} <- body["stock"], q > 0, food = foods[id], into: [], do: food
    variants = Enum.group_by(home, &variant/1)
    wishes = Plan.named(foods, body["plan"]["favour"])

    pairs =
      for {id, food} <- foods,
          food["store"] != "Base",
          id not in avoided,
          is_nil(body["ratings"][id]),
          (body["stock"][id] || 0) <= 0,
          not is_map_key(body["foods"] || %{}, id),
          not Dispensa.Stores.outside?(food, preferred),
          Planner.suggestible_food?(id, food),
          info = Bands.info(food),
          info.eligible and Plates.role?(info.role),
          upgrade?(food, variants, body),
          do: {food, nil}

    pairs
    |> Ranking.rank(body["targets"], body["profile"]["goal"], body["ratings"], foods)
    |> Enum.map(fn pick ->
      wanted = pick.food["id"] in wishes
      reasons = if wanted, do: ["tra i tuoi gusti" | pick.reasons], else: pick.reasons

      reasons =
        if Map.has_key?(variants, variant(pick.food)),
          do: ["punteggio nutrizionale più alto rispetto alla variante in casa" | reasons],
          else: reasons

      Map.merge(pick, %{
        info: Bands.info(pick.food),
        reasons: reasons,
        priority: pick.score + if(wanted, do: 15, else: 0)
      })
    end)
    |> Enum.sort_by(& &1.priority, :desc)
    |> Enum.uniq_by(&(&1.info.family || &1.info.role))
    |> some_of_each()
    |> Enum.sort_by(& &1.priority, :desc)
  end

  # Ten legumes in a row would not help: a few for each piece of the plate.
  defp some_of_each(picks) do
    by_band = Enum.group_by(picks, & &1.info.band)

    for {band, count} <- [{"P", 3}, {"V", 3}, {"B", 2}, {"U", 1}, {"C", 1}],
        pick <- diverse(by_band[band] || [], count),
        do: pick
  end

  defp variant(food) do
    info = Bands.info(food)
    Equivalents.variant(info.role, info.label, food)
  end

  defp upgrade?(food, variants, body) do
    Enum.all?(Map.get(variants, variant(food), []), fn previous ->
      food["estimated"] != true and previous["estimated"] != true and
        case Ranking.lead(food, previous, body["targets"], body["profile"]["goal"]) do
          nil -> false
          lead -> lead >= Ranking.margin()
        end
    end)
  end

  # Prefer different protein sources. Keep the remaining choices as fallback.
  defp diverse(picks, count) do
    distinct = Enum.uniq_by(picks, &source/1)

    if length(distinct) >= count,
      do: Enum.take(distinct, count),
      else: distinct ++ Enum.take(picks -- distinct, count - length(distinct))
  end

  # Fermented tempeh is a separate culinary option from plain soya.
  defp source(%{info: %{role: :tempeh}}), do: :tempeh

  defp source(%{info: %{band: "P"} = info, food: food}) do
    text = String.downcase("#{food["name"]} #{food["ingredients"]}")

    cond do
      text =~ ~r/\b(soia|soja|soy|edamame)\b/u -> "soia"
      match = Regex.run(~r/\b(piselli|fave|ceci|lenticchie|lupini|fagioli)\b/u, text) -> hd(match)
      true -> info.family
    end
  end

  defp source(pick), do: pick.info.family || pick.info.role
end
