defmodule Dispensa.Season do
  @moduledoc """
  When fresh fruit and vegetables are in season in Italy. A product outside its
  months can still be chosen: the planner only prefers the others. Frozen,
  dried and tinned food has no season.
  """
  @fresh ~w(fresh_fruit fruit tomato salad leaves carrot vegetable)a
  @kept ~r/\b(surgelat\w*|congelat\w*|essiccat\w*|croccant\w*|purea|polvere|lattina|vetro|cott[oaie]|grigliat\w*|sgocciolat\w*)\b/iu

  @months [
    {~r/lampon|mirtill|ribes|more\b/iu, 6..9},
    {~r/fragol/iu, 4..6},
    {~r/ciliegi/iu, 5..7},
    {~r/pesc|albicocc|nettarin|melon|anguri/iu, 6..9},
    {~r/pomodor|datterin/iu, 5..10},
    {~r/zucchin|melanzan|peperon/iu, 5..10},
    {~r/uva\b/iu, 8..11},
    {~r/kiwi/iu, [11, 12, 1, 2, 3, 4, 5]},
    {~r/aranc|mandarin|clementin|pompelm/iu, [11, 12, 1, 2, 3, 4]},
    {~r/broccol|cavol|finocch|radicch/iu, [10, 11, 12, 1, 2, 3, 4]},
    {~r/zucca/iu, 9..12},
    {~r/asparag/iu, 4..6}
  ]

  @doc "False only for a fresh product that is clearly out of season in `month`."
  def in_season?(food, info, month) do
    info.role not in @fresh or Regex.match?(@kept, to_string(food["name"])) or
      case Enum.find(@months, fn {words, _} -> Regex.match?(words, food["name"]) end) do
        nil -> true
        {_, months} -> month in months
      end
  end
end
