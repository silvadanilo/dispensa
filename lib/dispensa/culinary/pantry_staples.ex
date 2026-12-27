defmodule Dispensa.Culinary.PantryStaples do
  @moduledoc "Whole denominations with a known food type and preparation state."

  @beans ~r/^(?:ceci(?: bianchi| neri| giganti| piccoli)?|fagioli(?: cannellini| borlotti| tondini| neri| rossi| bianchi| bianchi di spagna| di spagna| azuki| adzuki)?|cannellini|borlotti)$/u
  @lentils ~r/^lenticchi[ae](?: verdi| piccole| grandi| mignon| giganti| di castelluccio di norcia(?: igp)?| di altamura(?: igp)?)?$/u
  @peas ~r/^piselli(?: fini| finissimi| medi| novelli| extrafini| piccoli| dolci)?$/u
  @tomato ~r/^(?:(?:passata|polpa)(?: fine| finissima| rustica| classica| verace)?(?: (?:di )?(?:pomodor[oi]|datterin[oi]|ciliegino))?(?: ciliegino| datterino| italiano| italiani| italiana| rustica| fine| finissima| a pezzetti| a cubetti)?|(?:pomodori )?pelati(?: interi| italiani| interi italiani)?|pomodori a (?:pezzi|cubetti))$/u
  @nuts ~r/^(mandorle|nocciole|noci|pistacchi|arachidi|anacardi)(?: in guscio| con guscio| sgusciat[ei]| pelat[ei]| tostat[ei]| al naturale| italian[ei]| di sicilia| lara| del brasile| pecan| e salat[ei]| salat[ei])*$/u
  @flour ~r/^(?:farina(?: integrale| manitoba)?(?: di (?:frumento|grano tenero|grano duro))?(?: tipo)?(?: 00?| 1| 2| integrale| manitoba)?|semola(?: rimacinata)?(?: di grano duro)?)$/u
  @fruit ~r/^(?:uvetta sultanina|uva passa sultanina|albicocche (?:secche|essiccate|disidratate)|prugne secche(?: con nocciolo)?|datteri(?: medjoul| medjool| deglet nour| naturali| secchi)?|fichi essiccati)$/u

  def form(type, n, "g") do
    n = String.replace(n, ~r/^bio | (?:bio|biologic[oaie])$/u, "")

    case type do
      "dried_pulses" ->
        cond do
          n =~ @beans -> {:dry_beans, n}
          n =~ @lentils -> {:dry_lentils, "lenticchie"}
          true -> nil
        end

      "canned_pulses" ->
        if n =~ @beans or n =~ @lentils or n =~ @peas, do: {:legume, n}

      "frozen_greens" ->
        n = String.replace_suffix(n, " surgelati", "")

        if n =~ @peas or n =~ ~r/^fagiolini(?: fini| finissimi| extrafini)?$/u,
          do: {:frozen_vegetable, n}

      "tomato_preserve" ->
        if n =~ @tomato, do: {:sauce, "pomodoro"}

      "whole_nuts" ->
        case Regex.run(@nuts, n) do
          [_, kind] ->
            cond do
              n =~ ~r/\bsalat/ -> {:savory_nuts, kind}
              kind == "pistacchi" -> {:pistachios, kind}
              kind == "anacardi" -> {:cashews, kind}
              true -> {:nuts, kind}
            end

          _ ->
            nil
        end

      "oilseeds" ->
        if n =~
             ~r/^(?:semi di (?:zucca|papavero|chia|sesamo|girasole)|sesamo)(?: decorticati| sgusciati| nero| nera| dorato| tostati)?$/u,
           do: {:seeds, n}

      "dried_fruit" ->
        if n =~ @fruit, do: {:dried_fruit, n}

      "wheat_flour" ->
        if n =~ @flour, do: {:flour, "farina di frumento"}

      "dry_couscous" ->
        if n =~ ~r/^cous ?cous(?: integrale| di grano duro)?$/u, do: {:couscous, "cous cous"}

      "quinoa" ->
        if n =~ ~r/^(?:semi di )?quinoa(?: bianca| rossa| tricolore)?$/u,
          do: {:dry_grain, "quinoa"}

      _ ->
        nil
    end
  end

  def form(_, _, _), do: nil

  def consistent?(type, f) do
    p = f["protein"]
    fat = f["fat"]
    c = f["carbs"]
    e = f["kcal"]
    salt = f["salt"]
    plain = is_nil(salt) or salt <= 0.2

    case type do
      "dried_pulses" ->
        plain and e >= 260 and e <= 410 and p >= 14 and p <= 32 and c >= 25 and fat < 10

      "canned_pulses" ->
        e >= 40 and e <= 180 and p >= 3 and p <= 13 and c <= 30 and fat < 4 and
          (is_nil(salt) or salt <= 2)

      "frozen_greens" ->
        plain and e >= 15 and e <= 110 and fat < 2 and p < 10 and c < 20

      "tomato_preserve" ->
        e >= 10 and e <= 55 and p < 4 and c < 12 and fat < 1 and (is_nil(salt) or salt <= 1.5)

      "whole_nuts" ->
        p >= 10 and p <= 35 and fat >= 37 and fat <= 80 and c <= 35 and e >= 450 and e <= 790 and
          (plain or (salt <= 3 and String.downcase(f["name"]) =~ ~r/\bsalat/u))

      "oilseeds" ->
        plain and p >= 12 and p <= 40 and fat >= 25 and fat <= 65 and c <= 30 and e >= 380 and
          e <= 700

      "dried_fruit" ->
        plain and p < 7 and fat < 3 and c >= 40 and c <= 85 and e >= 180 and e <= 370

      "wheat_flour" ->
        plain and p >= 7 and p <= 18 and fat <= 4 and c >= 50 and c <= 82 and e >= 275 and
          e <= 400

      "dry_couscous" ->
        plain and p >= 9 and p <= 17 and fat <= 4 and c >= 55 and e >= 300 and e <= 400

      "quinoa" ->
        plain and p >= 10 and p <= 18 and fat <= 10 and c >= 50 and e >= 290 and e <= 410

      _ ->
        false
    end
  end
end
