defmodule Dispensa.DynamicRecipes.PantryStaples do
  @moduledoc """
  Forms used to adapt existing pantry techniques. A positive match
  requires both a plain product description and consistent ingredients.
  A topping never inherits the dose of the base it can accompany.
  """

  @savoury ~r/\b(aglio|cipoll\w*|spezie|pepe\w*|pomodor\w*|rosmarino|basilico|curry|origano|pesto|olive|salat[ei]|curcuma)\b/u
  @sweet ~r/\b(cacao|cioccolat\w*|vaniglia|caramello|caff[eè]|dolce|ripien\w*)\b/u
  @nuts %{
    "noci sgusciate" => {"noci", ~r/^(noci|gherigli di noce)$/u},
    "noci sgusciate extra chiare" => {"noci", ~r/^noci$/u},
    "noci pecan sgusciate" => {"noci pecan", ~r/^noci pecan$/u},
    "noci di macadamia" => {"noci di macadamia", ~r/^noci di macadamia(?: sgusciate)?$/u}
  }
  @creams %{
    "crema di mandorle bianca" => "mandorle",
    "crema di mandorle scura" => "mandorle",
    "crema di mandorle" => "mandorle",
    "crema di nocciole" => "nocciole",
    "crema di noci" => "noci",
    "crema di pistacchio" => "pistacchi",
    "crema di anacardi" => "anacardi"
  }
  @tomato [
    "salsa pronta di datterino",
    "salsa pronta di piccadilly",
    "salsa pronta ai datterini",
    "sugo al basilico",
    "sugo di pomodoro e basilico",
    "sugo all'arrabbiata",
    "sugo di pomodoro e ortaggi",
    "ragù di verdure grigliate",
    "ragù alla bolognese vegan"
  ]
  @spreads %{
    "crema spalmabile al pomodoro e basilico" => ~r/\bpomodoro\b.*\bbasilico\b/u,
    "crema spalmabile alle melanzane" => ~r/\bmelanzane\b/u,
    "crema spalmabile di olive nere" => ~r/\bolive\b/u,
    "crema spalmabile di olive verdi" => ~r/\bolive verdi\b/u
  }

  def drinks(name, ingredients) do
    cond do
      name in [
        "100% succo di arancia rossa",
        "100% succo di arancia bionda",
        "100% succo d'arancia"
      ] and
          ingredients =~
            ~r/^(?:puro )?succo (?:di |d')aranc(?:ia|e)(?: ross[ae]| biond[ae]| da concentrato\. frutta: 100%\.)?$/u ->
        [orange_juice: "succo di arancia"]

      name == "bevanda bio di avena e cacao" and
        ingredients =~ ~r/\bavena\b.*\bcacao\b/u and not Regex.match?(@savoury, ingredients) ->
        [choc_drink: "bevanda di avena al cacao"]

      not Regex.match?(~r/\bacqua\b/u, ingredients) or
        Regex.match?(@savoury, ingredients) or Regex.match?(@sweet, ingredients) ->
        []

      name in ["bevanda di avena barista", "avena classica da 500 ml", "barista avena"] and
          ingredients =~ ~r/\bavena\b/u ->
        [drink: "avena"]

      name =~ ~r/^bevanda (?:bio )?(?:a base )?di riso(?: uht)?$/u and
          ingredients =~ ~r/\briso\b/u ->
        [drink: "riso"]

      name =~ ~r/^bevanda (?:bio )?di mandorla(?: senza zuccheri)?$/u and
          ingredients =~ ~r/\bmandorl[ae]\b/u ->
        [drink: "mandorla"]

      true ->
        []
    end
  end

  def foods(product, ingredients, kcal) do
    name = String.replace_suffix(product, " bio", "")

    cond do
      name in ["sciroppo di acero", "sciroppo d'acero"] and
          ingredients in ["sciroppo di acero", "sciroppo d'acero", "100% sciroppo d'acero"] ->
        [maple: "sciroppo d’acero"]

      name == "il delicato, passata di pomodoro toscano" and
        ingredients == "pomodoro (99,5%) e sale" and kcal < 60 ->
        [sauce: "pomodoro"]

      name == "top, sugo al pomodoro di pachino igp" and kcal < 120 and
          ingredients ==
            "pomodoro di pachino (97%), cipolla, basilico, olio extravergine di oliva e sale" ->
        [ready_sauce: "sugo al pomodoro di Pachino"]

      name == "datteri deglet nour denocciolati koro" and ingredients == "datteri" ->
        [dates: "datteri"]

      name == "datteri" and ingredients in ["datteri", "datteri biologici e acqua"] ->
        [dates: "datteri"]

      name == "banana essiccata a fettine" and ingredients == "banana essiccata" ->
        [dried_fruit: "banana essiccata"]

      name == "mango brooks essiccato a strisce" and ingredients == "mango essiccato" ->
        [dried_fruit: "mango essiccato"]

      name in ["anacardi premium sgusciati", "anacardi naturali xxl", "anacardi al naturale"] and
          ingredients == "anacardi" ->
        [cashews: "anacardi"]

      is_map_key(@nuts, name) ->
        {label, pattern} = @nuts[name]
        if Regex.match?(pattern, ingredients), do: [nuts: label], else: []

      is_map_key(@creams, name) and kcal >= 450 ->
        ingredient = @creams[name]

        if ingredients in [ingredient, "100% " <> ingredient, name],
          do: [nut_spread: name],
          else: []

      name == "crema di frutta secca con anacardi, mandorle, nocciole e noci" and
          ingredients == "anacardi, mandorle, nocciole e noci" ->
        [nut_spread: "crema di frutta secca"]

      name =~ ~r/^composta spalmabile di (albicocche|fragole|lamponi)$/u and
        String.starts_with?(ingredients, List.last(String.split(name)) <> ",") and
          not Regex.match?(@savoury, ingredients) ->
        [compote: name]

      name in ["farro soffiato", "quinoa soffiata"] and ingredients == name ->
        [puffed: name]

      name in @tomato and kcal < 120 and ingredients =~ ~r/\b(pomodor[oi]|datterini)\b/u and
          not Regex.match?(@sweet, ingredients) ->
        [ready_sauce: name]

      is_map_key(@spreads, name) and Regex.match?(@spreads[name], ingredients) and
          not Regex.match?(@sweet, ingredients) ->
        [savory_spread: name]

      name in ["ceci tostati salati", "ceci tostati e salati"] and
          ingredients in ["ceci tostati con sale", "ceci, olio di girasole e sale"] ->
        [roasted_chickpeas: "ceci tostati"]

      name =~ ~r/^borlotti (?:bio, sgocciolati|in vetro, sgocciolati|al vapore, tre lattine)$/u and
        ingredients =~ ~r/^fagioli borlotti\b.*\bacqua\b/u and kcal < 200 and
          not Regex.match?(@sweet, ingredients) ->
        [legume: "borlotti"]

      name == "fagioli neri in salamoia" and ingredients == "fagioli neri in acqua e sale" and
          kcal < 200 ->
        [legume: "fagioli neri"]

      kcal >= 300 and not Regex.match?(@sweet, ingredients) and
          not Regex.match?(@savoury, ingredients) ->
        crisp(name, ingredients)

      true ->
        []
    end
  end

  defp crisp("fette biscottate " <> _ = name, ingredients) do
    if name =~
         ~r/^fette biscottate (?:classiche|ai cereali|con farina integrale)(?: \(\d+ fette\))?$/u and
         ingredients =~ ~r/\bfrumento\b/u,
       do: [rusks: "fette biscottate"],
       else: []
  end

  defp crisp("gallette " <> _ = name, ingredients) do
    case Regex.run(
           ~r/^gallette (?:bio )?(?:di |al |le )(mais|grano saraceno|farro|riso)(?: senza sale)?$/u,
           name
         ) do
      [_, grain] ->
        # Rice cakes matching the weekly rule already have a role.
        if String.contains?(ingredients, grain) and
             not String.starts_with?(name, "gallette di riso"),
           do: [cakes: "gallette di " <> grain],
           else: []

      _ ->
        []
    end
  end

  defp crisp(_, _), do: []
end
