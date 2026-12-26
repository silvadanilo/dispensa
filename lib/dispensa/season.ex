defmodule Dispensa.Season do
  @moduledoc """
  When fresh fruit and vegetables are in season in Italy. A product outside its
  months can still be chosen: the planner only prefers the others. Frozen,
  dried and tinned food has no season.
  """
  @fresh ~w(fresh_fruit fruit tomato salad leaves carrot vegetable fresh_vegetable raw_vegetable)a
  @kept ~r/\b(surgelat\w*|congelat\w*|essiccat\w*|croccant\w*|purea|polvere|lattina|vetro|cott[oaie]|grigliat\w*|sgocciolat\w*)\b/iu
  @preserved ~r/sgocciolat|sciropp|\bsucco\b|\ba fette\b/iu

  @months [
    {~r/lampon|mirtill|ribes|more\b/iu, 6..9},
    {~r/fragol/iu, 4..6},
    {~r/ciliegi/iu, 5..7},
    {~r/pesc|albicocc|nettarin|melon|anguri/iu, 6..9},
    {~r/ravanell/iu, 3..10},
    {~r/sedano rapa|\brape\b/iu, [10, 11, 12, 1, 2, 3]},
    {~r/barbabietol/iu, 6..11},
    {~r/carciof/iu, [11, 12, 1, 2, 3, 4, 5]},
    {~r/prugn|susin|fichi\b/iu, 7..9},
    {~r/cachi|kaki|melagran/iu, 10..12},
    {~r/\bper[ae]\b/iu, [8, 9, 10, 11, 12, 1, 2, 3]},
    {~r/pomodor|datterin/iu, 5..10},
    {~r/zucchin|melanzan|peperon|cetriol/iu, 5..10},
    {~r/fagiolin/iu, 5..9},
    {~r/uva\b/iu, 8..11},
    {~r/kiwi/iu, [11, 12, 1, 2, 3, 4, 5]},
    {~r/aranc|mandarin|clementin|pompelm/iu, [11, 12, 1, 2, 3, 4]},
    {~r/broccol|cavol|verza|finocch|radicch|cime di rapa/iu, [10, 11, 12, 1, 2, 3, 4]},
    {~r/spinac|porr[io]\b/iu, [10, 11, 12, 1, 2, 3, 4, 5]},
    {~r/bietol|\bbiet[ae]\b/iu, [3, 4, 5, 6, 9, 10, 11]},
    {~r/zucca/iu, [9, 10, 11, 12, 1, 2]},
    {~r/asparag/iu, 4..6}
  ]

  @doc "Whether it is frozen, or the name says dried, tinned or already cooked."
  def kept?(food),
    do: Regex.match?(@kept, to_string(food["name"])) or Dispensa.Storage.of(food) == :frozen

  @doc """
  Fruit, vegetables, potatoes and avocado sold loose. They have no label, so values
  from the food tables are the best there are and not a weakness of the card.
  """
  def loose?(food, info) do
    (info.role in @fresh or info.role in [:potatoes, :avocado]) and food["store"] == "Base" and
      is_nil(food["pack"]) and not kept?(food) and not preserved?(food)
  end

  @doc "Whether the fruit comes from a tin or a jar, in its juice or in syrup."
  def preserved?(food),
    do: Regex.match?(@preserved, "#{food["name"]} #{inspect(food["roles"])}")

  @doc "False only for a fresh product that is clearly out of season in `month`."
  def in_season?(food, info, month) do
    info.role not in @fresh or kept?(food) or
      case Enum.find(@months, fn {words, _} -> Regex.match?(words, food["name"]) end) do
        nil -> true
        {_, months} -> month in months
      end
  end
end
