defmodule Dispensa.Sources.Course do
  @moduledoc "The course of a meal that the category of a site, Italian or English, names."

  @courses [
    {"primo", ~r/\bprim[oi]\b/iu},
    {"secondo", ~r/\bsecond[oi]\b/iu},
    {"contorno", ~r/\bcontorn[oi]\b|\bside\s+dish|\bsides\b/iu},
    {"antipasto", ~r/\bantipast|\bappetizers?\b|\bstarters?\b/iu},
    {"zuppa", ~r/\bzupp[ae]\b|\bvellutat|\bminestr|\bsoups?\b|\bstews?\b/iu},
    {"insalata", ~r/\binsalat[ae]\b|\bsalads?\b/iu},
    {"panino", ~r/\bpanin[oi]\b|\bsandwich|\bpiadin|\btoast\b/iu},
    {"dolce",
     ~r/\bdolc[ei]\b|\bdessert|\btort[ae]\b|\bbiscotti\b|\bcakes?\b|\bcookies?\b|\bsweets\b/iu},
    {"colazione", ~r/\bcolazion|\bbreakfast/iu},
    {"salsa", ~r/\bsals[ae]\b|\bsauces?\b|\bcondiment|\bdressing|\bdips?\b/iu},
    {"bevanda", ~r/\bbevand[ae]\b|\bdrinks?\b|\bbeverages?\b|\bsmoothie/iu},
    {"pane", ~r/\bpane\b|\bfocacc|\bbreads?\b/iu}
  ]

  @doc "The courses there are."
  def all, do: Enum.map(@courses, &elem(&1, 0))

  @doc "The one course these categories name, nil when they name none or more than one."
  def of(category) do
    case for {course, words} <- @courses, category =~ words, do: course do
      [course] -> course
      _ -> nil
    end
  end
end
