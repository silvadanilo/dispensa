defmodule Dispensa.Culinary.Staples do
  @moduledoc """
  Whole-food names and processing states. A cooking method has to be
  stated or evidenced by the panel, never inferred from calories alone.
  """
  @beans ~r/^(?:ceci(?: bianchi| neri)?|fagioli(?: cannellini| borlotti| neri| rossi| bianchi| azuki| adzuki| di spagna)?|lenticchie(?: rosse| verdi| nere)?|piselli) (?:cotti(?: al vapore)?|lessati|cotte(?: al vapore)?|lessate|al vapore)$/u
  @dry ~r/^(?:ceci(?: bianchi| neri)?|fagioli(?: cannellini| borlotti| neri| rossi| bianchi| azuki| adzuki| di spagna)?) secchi$/u

  def form(n, "g") do
    n = String.replace(n, ~r/^(?:bio|organic|organico) | (?:bio|biologic[oaie]|organic)$/u, "")

    cond do
      n =~
          ~r/^(?:passata|polpa) di pomodor[oi](?: italian[oi]| bio| finissima| rustica| a pezzi)*$|^pomodori pelati(?: italiani)?$/u ->
        {:sauce, "pomodoro"}

      n =~
          ~r/^gallette di (?:riso|mais|farro|grano saraceno)(?: integrale| integrali| senza sale)*$/u ->
        {:cakes, "gallette di cereali"}

      n =~
          ~r/^(?:pasta|penne(?: rigate)?|spaghetti|fusilli|rigatoni|tortiglioni|maccheroni|mezze penne|linguine)(?: integrale| integrali)? di semola(?: integrale)? di grano duro(?: italiano| integrale)?$/u ->
        {:pasta, "pasta di semola di grano duro"}

      n =~ @dry ->
        {:dry_beans, "legumi secchi"}

      n =~ @beans ->
        {:legume, "legumi cotti"}

      n =~
          ~r/^(?:fiocchi (?:di |d )?avena(?: (?:piccoli|grandi|integrali|sottili))*|(?:rolled|wholegrain rolled) oats|flocons d avoine)$/u ->
        {:oats, "fiocchi di avena"}

      n =~
          ~r/^(?:fiocchi di (?:riso|farro|orzo|segale|mais)|corn flakes) (?:tostati|pronti al consumo)$/u ->
        {:flakes, "fiocchi di cereali"}

      n =~
          ~r/^(?:farina (?:integrale )?di riso(?: integrale)?|farine de riz(?: demi complet| complet| complète)?|(?:brown |white )?rice flour)$/u ->
        {:flour, "farina di riso"}

      n =~
          ~r/^(?:farina di mais(?: rosso| giallo)? precotta|farine de maïs(?: rouge)? précuite)$/u ->
        {:cornmeal, "farina di mais precotta"}

      n =~
          ~r/^(?:cacao(?: magro)?(?: amaro)? in polvere|cacao magro amaro|(?:unsweetened )?(?:cacao|cocoa) powder|cacao maigre en poudre)$/u ->
        {:cocoa, "cacao amaro"}

      n =~
          ~r/^(?:nocciole|mandorle|arachidi|noci pecan|noci del brasile)(?: sgusciate| pelate| tostate| al naturale)+$/u ->
        {:nuts, n}

      n =~ ~r/^(?:granella|lamelle) di (?:nocciole|mandorle|noci|arachidi)(?: tostate)?$/u ->
        {:nuts, n}

      n =~
          ~r/^(?:semi di (?:sesamo|chia|girasole|canapa|zucca)(?: sgusciati| decorticati| tostati)+|sesamo tostato)$/u ->
        {:seeds, n}

      n =~
          ~r/^(?:cocco (?:rapè|rapé|grattugiato|in scaglie)|scaglie di cocco)(?: essiccato| essiccate)?$/u ->
        {:coconut, "cocco in scaglie"}

      n =~
          ~r/^(?:mele|pere|albicocche denocciolate|banane|fragole) (?:essiccate|disidratate|liofilizzate)(?: a fette)?$|^(?:mirtilli|fichi) (?:essiccati|disidratati|liofilizzati)$/u ->
        {:dried_fruit, n}

      n =~ ~r/^(?:orzo|cicoria|caffè)(?: tostato| tostata)? solubile$/u ->
        {:soluble, "bevanda solubile"}

      true ->
        nil
    end
  end

  def form(_, _), do: nil

  def checked(form, %{"kcal" => e, "protein" => p, "fat" => fat, "carbs" => c})
      when is_number(p) do
    case form do
      {:sauce, _} when e >= 10 and e <= 55 and fat < 1 and p < 4 and c < 12 ->
        [form]

      {:cakes, _} when e >= 300 and e <= 420 and c >= 55 and fat < 6 ->
        [form]

      {:pasta, _} when e >= 300 and e <= 390 and p >= 8 and p <= 19 and c >= 55 and fat < 5 ->
        [form]

      {:dry_beans, _} when e >= 260 and e <= 410 and p >= 14 and fat < 10 ->
        [form]

      {:legume, _} when e >= 40 and e <= 190 and p >= 3 and fat < 6 ->
        [form]

      {:flakes, _} when e >= 280 and e <= 430 and c >= 50 and fat < 12 ->
        [form]

      {:coconut, _} when e >= 500 and e <= 760 and fat >= 45 ->
        [form]

      {:soluble, _} when e >= 180 and e <= 400 and fat < 5 ->
        [form]

      _ ->
        []
    end
  end

  def checked(_, _), do: []

  # A second path for admitted products where preparation is specified
  # separately from the marketed title, including translations.
  def classify(%{"unit" => "g", "kcal" => e, "protein" => p, "fat" => fat}, n, t, tags) do
    cond do
      n in ["cicoria", "cicoria tostata"] and "en:instant-chicory" in tags and
        t in ["", "cicoria", "cicoria tostata"] and e >= 180 and e <= 400 and fat < 5 ->
        [soluble: "bevanda solubile"]

      n in ["cocco", "noce di cocco"] and t in ["cocco", "noce di cocco"] and
        e >= 280 and e <= 460 and fat >= 27 and p < 8 ->
        [nuts: "cocco fresco"]

      n =~ ~r/\bcacao (?:magro|amaro)\b/u and
        t =~
          ~r/^cacao (?:magro |amaro )?in polvere,? correttor[ei] di acidit[aà]:? carbonato di potassio(?:, idrossido di potassio)?\.?$/u and
        e >= 200 and e <= 490 and p >= 10 ->
        [cocoa: "cacao amaro"]

      n =~ ~r/^(?:mais|polenta)\b/u and
        t =~ ~r/^(?:100\s*%\s*)?farine de maïs(?: rouge)? précuite\.?$/u and e >= 280 and e <= 400 ->
        [cornmeal: "farina di mais precotta"]

      n == "avena" and t =~ ~r/^hojuelas de avena\.?(?: contiene gluten\.)?$/u and e >= 270 and
          e <= 440 ->
        [oats: "fiocchi di avena"]

      n =~ ~r/^(?:ceci|fagioli|lenticchie)\b/u and e >= 45 and e <= 190 and p >= 3 and fat < 6 and
          (("en:canned-foods" in tags and t =~ ~r/^нут, соль,/u) or
             ("en:cooked-chick-peas" in tags and t == "" and n =~ ~r/^ceci(?: snack)?$/u)) ->
        [legume: "legumi cotti"]

      n =~ ~r/^(?:lenticchie|lentils)(?: al pomodoro)?$/u and e >= 55 and e <= 160 and p >= 3 and
        fat < 6 and
        t =~
          ~r/^(?:lentils, water, tomato (?:paste|puree)|lenticchie, acqua, (?:concentrato|passata) di pomodoro), (?:salt|sale)\b/u and
          not (t =~ ~r/olio|oil|zucchero|sugar/u) ->
        [stewed_legume: "lenticchie al pomodoro"]

      n =~ ~r/^ananas (?:a fette|a pezzi) in succo$/u and e < 120 and fat < 2 and
        t =~ ~r/\bananas, [^,]*succo d['’]ananas\b/u and
          not (t =~ ~r/zucchero aggiunto|sciroppo|olio/u) ->
        [fruit: "frutta sgocciolata"]

      n =~ ~r/^(?:ananas|mango) allo stato puro$/u and t in ["ananas", "mango"] and
        String.starts_with?(n, t) and e >= 35 and e < 95 and fat < 2 ->
        [fruit: "polpa di " <> t]

      true ->
        []
    end
  end

  def classify(_, _, _, _), do: []
end
