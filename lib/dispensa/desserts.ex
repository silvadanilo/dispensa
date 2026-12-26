defmodule Dispensa.Desserts do
  @moduledoc """
  Optional final course of a generated lunch or dinner. A distinct recipe
  keeps its own rating and contains every item, including the dessert.
  """
  alias Dispensa.{Bands, Packs, Planner}

  @doses [pastry: 35, chocolate: 12, dessert: 100, ice_cream: 60, cookies: 20]
  @roles ~w(pastry chocolate plant_dessert ice_cream cookies biscuit)a

  def pieces, do: Keyword.keys(@doses)

  def requested?(foods, groups) do
    Enum.any?(groups, fn group ->
      Enum.any?(group, fn id -> foods[id] && Bands.info(foods[id]).role in @roles end)
    end)
  end

  def expand(recipes, pools, opts) do
    sweets =
      for {piece, dose} <- @doses,
          o <- pools[piece],
          opts.must == [] or o.asked,
          amount = serving(o.food, dose),
          amount != nil,
          do: {o, amount}

    # Keep the original dishes alongside a bounded, rotating set of variants.
    bases =
      recipes
      |> Map.values()
      |> Enum.filter(&base?(&1, opts))
      |> Enum.sort_by(&{&1["total"], :erlang.phash2({opts.seed, &1["id"]})})
      |> Enum.uniq_by(& &1["template"])
      |> Enum.take(12)

    for {o, q} <- Enum.sort_by(sweets, fn {o, _} -> o.rank end) |> Enum.take(4),
        r <- Enum.take(bases, if(o.asked, do: 12, else: 3)),
        not Map.has_key?(r["items"], o.food["id"]),
        variant = append(r, o, q),
        into: recipes,
        do: {variant["id"], variant}
  end

  defp base?(r, opts) do
    is_binary(r["template"]) and not Dispensa.Ideas.idea?(r) and r["slots"] == ~w(lunch dinner) and
      r["mode"] != "manual" and r["vegan"] != false and r["proposed"] != true and
      opts.recipe_ratings[r["id"]] != 1 and
      not Enum.any?(opts[:avoid] || %{}, fn {_, ids} -> r["id"] in ids end) and
      Enum.any?(opts.requested, fn {_, slot} = k ->
        slot in r["slots"] and Planner.fits_total?(r["total"] + 1, opts.minutes[k])
      end)
  end

  defp serving(f, dose) do
    piece = f["whole_pieces"] && Packs.piece(f)

    cond do
      is_number(piece) and piece > 1.65 * dose -> nil
      is_number(piece) -> piece * max(1, round(dose / piece))
      true -> dose
    end
  end

  defp append(r, o, q) do
    id = o.food["id"]
    label = o.word
    digest = :crypto.hash(:sha256, r["id"] <> "|" <> id)

    Map.merge(r, %{
      "id" => "dessert-" <> Base.url_encode64(binary_part(digest, 0, 12), padding: false),
      "dessert" => id,
      "name" => r["name"] <> " e " <> label <> " a fine pasto",
      "steps" =>
        r["steps"] ++ ["Dopo il piatto principale servi a parte la porzione di #{label}."],
      "minutes" => r["minutes"] + 1,
      "total" => r["total"] + 1,
      "items" => Map.put(r["items"], id, q),
      "whole" => [id | r["whole"] || []]
    })
  end
end
