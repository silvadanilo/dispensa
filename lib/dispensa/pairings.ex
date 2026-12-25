defmodule Dispensa.Pairings do
  @moduledoc """
  What goes with what. Each entry judges two families of products, such as
  "tempeh" and "funghi", from -3 (they clash) to 3 (a classic). A pair that is
  not written is neutral.

  The first table was written by a language model and ships with the app in
  `priv/pairings.json`. When a new kind of product becomes available,
  `Dispensa.Pairings.Refresh` asks a model for the missing judgements only and
  stores them in `pairing_scores`. The planner uses both, and hard rules such
  as the vegan screen, the votes and the time available always come first.
  """
  alias Dispensa.Repo
  import Ecto.Query

  @path Path.expand("../../priv/pairings.json", __DIR__)
  @external_resource @path
  @data @path |> File.read!() |> Jason.decode!()

  @written for {a, row} <- @data["pairs"],
               {b, score} <- row,
               into: %{},
               do: {if(a <= b, do: {a, b}, else: {b, a}), score}
  @dishes MapSet.new(@data["dishes"], &Enum.sort/1)
  @families @data["pairs"]
            |> Enum.flat_map(fn {a, row} -> [a | Map.keys(row)] end)
            |> Enum.uniq()
            |> Enum.sort()

  @doc "Families judged in the file shipped with the app."
  def families, do: @families

  @doc "Every known judgement as `{family, family} => score`, with sorted keys."
  def table(learned \\ learned()), do: Map.merge(learned, @written)

  def score(table, a, b) when is_binary(a) and is_binary(b), do: Map.get(table, key(a, b), 0)
  def score(_, _, _), do: 0

  def key(a, b) when a <= b, do: {a, b}
  def key(a, b), do: {b, a}

  @doc "Combinations known to work as a whole. Order and doses do not matter."
  def dish?(families), do: MapSet.member?(@dishes, Enum.sort(families))
  def dishes, do: @dishes

  @doc """
  The same judgement in words, for a dish the person is composing. Only the
  worst or the best pair is worth a sentence.
  """
  def comment(table, families) do
    pairs = for a <- families, b <- families, a < b, do: {score(table, a, b), a, b}

    case {Enum.min(pairs, fn -> nil end), Enum.max(pairs, fn -> nil end)} do
      {{low, a, b}, _} when low <= -2 -> {:clash, a, b}
      {_, {high, a, b}} when high >= 2 -> {:good, a, b}
      _ -> nil
    end
  end

  @doc """
  Judgements added after the release, when new kinds of products appeared.
  They change rarely: every process reads the copy loaded by `reload/0`.
  """
  def learned, do: :persistent_term.get(__MODULE__, %{})

  def reload do
    scores =
      from(p in "pairing_scores", select: {p.a, p.b, p.score})
      |> Repo.all()
      |> Map.new(fn {a, b, score} -> {{a, b}, score} end)

    :persistent_term.put(__MODULE__, scores)
  end

  @doc "Store judgements coming from a model. Unknown families and odd scores are dropped."
  def learn(rows, model) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    entries =
      for %{"a" => a, "b" => b, "score" => score} <- rows,
          is_binary(a) and is_binary(b) and a != b,
          is_integer(score) and score in -3..3,
          {a, b} = key(a, b),
          not is_map_key(@written, {a, b}),
          uniq: true,
          do: %{a: a, b: b, score: score, model: model, inserted_at: now}

    {count, _} =
      Repo.insert_all("pairing_scores", Enum.uniq_by(entries, &{&1.a, &1.b}),
        on_conflict: {:replace, [:score, :model, :inserted_at]},
        conflict_target: [:a, :b]
      )

    reload()
    count
  end

  @doc """
  Kinds of main-meal products that nobody has judged yet, most common first.
  `index` is the result of `Dispensa.Bands.index/1` on the usable catalogue.
  """
  def missing(index, table) do
    judged = table |> Map.keys() |> Enum.flat_map(&Tuple.to_list/1) |> MapSet.new()

    # Template-only roles have explicit pairings in the formula. They
    # never participate in the free composition of a plate.
    index
    |> Map.values()
    |> Enum.filter(
      &(&1.band in ~w(P V B T) and is_binary(&1.family) and main?(&1) and
          Dispensa.Plates.role?(&1.role))
    )
    |> Enum.frequencies_by(&{&1.family, &1.band})
    |> Enum.reject(fn {{family, _}, _} -> MapSet.member?(judged, family) end)
    |> Enum.sort_by(fn {{family, _}, count} -> {-count, family} end)
    |> Enum.map(fn {{family, band}, _} -> {family, band} end)
  end

  # Breakfast and snacks are composed by their own techniques.
  @sweet ~w(protein_powder crispies banana fruit fresh_fruit puree sweet_bread oats flakes
            porridge_mix cereal puffed rusks nuts cashews pistachios peanut nut_spread powder
            sweet_spread jam compote cocoa maple dates dried_fruit crunchy_fruit fruit_powder
            silken soffritto cooking_cream dried_mushrooms)a
  def main?(%{role: role}), do: role not in @sweet
end
