defmodule Dispensa.DynamicRecipes.Ingredients do
  @moduledoc """
  Culinary roles for the shared catalogue. A role implies a usable form and
  unit, not just an ingredient mentioned somewhere in a product description.
  """
  alias Dispensa.Discovery.Screen
  alias Dispensa.Planner

  @unsuitable ~r/\b(seitan|da cuocere|previa cottura|consumare (?:solo )?dopo (?:la )?cottura|non consumare crud\w*|non consumare a crudo|da consumare cott\w*|cuocere prima|non edibile a crudo)\b/iu
  @dessert ~r/\b(cacao|cioccolat\w*|vaniglia|caramello|caff[eè]|dolce)\b/u
  @savoury ~r/\b(peperoncino|aglio|cipoll[ae]|salat[ei]|pomodor\w*|rosmarino|basilico|curry|origano|pesto|olive)\b/u
  @frozen ~r/\b(surgelat\w*|congelat\w*)\b/u
  @produce [
    "banana",
    "banana senza buccia",
    "mela",
    "lamponi freschi",
    "pomodorini",
    "pomodorini freschi",
    "carote",
    "carote fresche"
  ]
  @dry ~r/\bsecc(?:o|a|hi|he)\b/u
  @ready_pulse ~r/^(?:i pronti, )?(ceci|lenticchie|fagioli (?:borlotti|cannellini))\b.*\b(al vapore|in lattina|in scatola|in vetro|lessat[ie]|cott[ie])\b/u

  def group(foods, personal) do
    for {id, %{"id" => id, "name" => name, "ingredients" => ingredients} = food} <- foods,
        is_binary(name) and is_binary(ingredients),
        not Map.has_key?(personal, id),
        !food["duplicate_of"],
        roles = classify(normalize(name), normalize(ingredients), food["unit"], food["kcal"]),
        roles != [],
        eligible?(food),
        {role, label} <- roles,
        reduce: %{} do
      acc -> Map.update(acc, role, [{food, label}], &[{food, label} | &1])
    end
  end

  defp normalize(value) do
    value |> String.downcase() |> String.replace("’", "'") |> String.trim()
  end

  defp eligible?(food) do
    is_binary(food["source"]) and String.trim(food["source"]) != "" and
      food["nutrition_checked"] != false and
      (is_nil(food["pack"]) or (is_number(food["pack"]) and food["pack"] > 0)) and
      not Screen.incomplete_ingredients?(food["ingredients"]) and
      not Regex.match?(@unsuitable, food["name"]) and
      not Regex.match?(@unsuitable, food["ingredients"]) and
      Screen.valid_macros?(food) and Planner.suggestible_food?(food["id"], food)
  end

  defp classify(name, ingredients, "ml", _) do
    cond do
      name =~
          ~r/^bevanda (?:bio )?(?:a base |vegetale )?di (soia|avena)(?: (?:senza zuccheri|zero zuccheri|uht|bio|al naturale))?$/u ->
        base = if String.contains?(name, "soia"), do: "soia", else: "avena"
        if String.contains?(ingredients, base), do: [drink: base], else: []

      name in ["tamari", "salsa tamari", "salsa di soia"] and ingredients =~ ~r/\bsoia\b/u ->
        [soy_sauce: if(name == "salsa di soia", do: name, else: "tamari")]

      name == "succo di limone" and ingredients =~ ~r/\blimone\b/u ->
        [lemon: name]

      true ->
        []
    end
  end

  defp classify(name, ingredients, "g", kcal) when is_number(kcal) do
    cond do
      name =~
          ~r/\b(disidratat\w*|polvere|crud\w*|salat\w*|da bere|preparato|liofilizzat\w*|essiccat\w*)\b/u ->
        []

      name == "soffritto surgelato" and ingredients =~ ~r/\bcipoll[ae]\b/u ->
        [soffritto: "soffritto"]

      name =~ @frozen or ingredients =~ @frozen ->
        []

      name in @produce and
          ingredients =~ ~r/\b(disidratat\w*|polvere|essiccat\w*|liofilizzat\w*|sciroppat\w*)\b/u ->
        []

      name =~
        ~r/^(soia fermentata|yogurt (?:di |alla )?soia)(?: (?:bianc[oa]|naturale|al naturale|alla vaniglia|al mango|ai mirtilli|ai frutti di bosco|senza zuccheri))?$/u and
          ingredients =~ ~r/\bsoia\b/u ->
        [yogurt: name]

      name =~ ~r/^(granola|cruesli|muesli)\b/u and
        ingredients =~ ~r/\b(avena|frumento|orzo|segale|farro|riso|mais)\b/u and
        not Regex.match?(@savoury, name <> " " <> ingredients) and
          not Regex.match?(
            ~r/\b(barrett\w*|biscott\w*|da infornare)\b/u,
            name <> " " <> ingredients
          ) ->
        [cereal: name]

      name in ["banana", "banana senza buccia"] and ingredients =~ ~r/\bbanana\b/u ->
        [fruit: "banana", banana: "banana"]

      name == "mela" and ingredients =~ ~r/\bmela\b/u ->
        [fruit: name]

      name == "lamponi freschi" and ingredients =~ ~r/\blamponi\b/u ->
        [fruit: name]

      name in ["pomodorini", "pomodorini freschi"] and ingredients =~ ~r/\bpomodor(i|ini)\b/u ->
        [tomato: "pomodorini"]

      name in ["insalata in busta pronta", "insalata pronta al consumo"] and
        ingredients =~ ~r/\binsalata lavata\b/u and not String.contains?(ingredients, "da lavare") ->
        [leaves: "insalata"]

      name =~ ~r/^(quinoa|basmati|riso basmati)\b.*\b(pront[oa]|al vapore|cott[oa])\b/u and
        not Regex.match?(@dry, name) and
          kcal < 250 ->
        grain = if String.starts_with?(name, "quinoa"), do: "quinoa", else: "basmati"
        if String.contains?(ingredients, grain), do: [grain: grain], else: []

      name =~ ~r/^(i pronti, farro|farro (?:pronto|cotto|cotto al vapore|al vapore))$/u and
        ingredients =~ ~r/\bfarro\b/u and kcal < 250 ->
        [farro: "farro"]

      name in ["fagiolini al vapore", "fagiolini finissimi, sgocciolati", "fagiolini cotti"] and
          ingredients =~ ~r/\bfagiolini\b/u ->
        [green_beans: "fagiolini"]

      name =~ ~r/^olive verdi (?:giganti )?denocciolate(?:, sgocciolate)?$/u and
          ingredients =~ ~r/\bolive\b/u ->
        [olives: "olive verdi"]

      name =~ @ready_pulse and kcal < 230 and not Regex.match?(@dry, name) and
          not Regex.match?(@dessert, name <> " " <> ingredients) ->
        [_, pulse | _] = Regex.run(@ready_pulse, name)
        legume(pulse, ingredients)

      name in ["edamame al vapore", "edamame in lattina, sgocciolati"] and
          ingredients =~ ~r/\b(soia|edamame)\b/u ->
        [edamame: "edamame"]

      name =~ ~r/^hummus(?: cremoso)? (?:classico|di ceci|con barbabietola|piccante)\b/u and
        ingredients =~ ~r/\bceci\b/u and
          not Regex.match?(@dessert, name <> " " <> ingredients) ->
        [hummus: name]

      true ->
        cooking(name, ingredients, kcal)
    end
  end

  defp classify(_, _, _, _), do: []

  defp legume(pulse, ingredients) do
    label = List.last(String.split(pulse))

    cond do
      not String.contains?(ingredients, label) -> []
      label in ["ceci", "lenticchie"] -> [pulse: label, legume: label]
      true -> [legume: label]
    end
  end

  # A dry weight is not interchangeable with a cooked one. Check the
  # description and reject energy densities inconsistent with that form.
  defp cooking(name, ingredients, kcal) do
    cond do
      name =~ ~r/^fiocchi (?:grandi |piccoli )?(?:di |d')avena\b/u and
        ingredients =~ ~r/\bavena\b/u and kcal >= 270 and
          not Regex.match?(@savoury, name <> " " <> ingredients) ->
        [oats: "avena"]

      name =~ ~r/^crema di arachidi(?: crunchy)?(?: bio| pura)?$/u and
        ingredients =~ ~r/\barachidi\b/u and not Regex.match?(@dessert, ingredients) ->
        [peanut: "crema di arachidi"]

      name =~
        ~r/^pane (?:integrale(?: senza sale)?|proteico(?: ai semi| con lino e soia)?|morbido di grano tenero)$/u and
          ingredients =~ ~r/\b(frumento|grano|segale)\b/u ->
        label = String.replace_suffix(name, " senza sale", "")
        if ingredients =~ @savoury, do: [bread: label], else: [bread: label, sweet_bread: label]

      name =~ ~r/^(mandorle|nocciole) (?:sgusciate|tostate|al naturale|pelate)\b/u and
        not Regex.match?(@savoury, name <> " " <> ingredients) and
          not String.contains?(ingredients, "zucchero") ->
        nut = hd(String.split(name))
        if String.contains?(ingredients, nut), do: [nuts: nut], else: []

      name =~ ~r/^(fusilli|penne|pennette|sedanini|rigatoni|farfalle|pasta di semola)\b/u and
        not Regex.match?(@dessert, name <> " " <> ingredients) and
        not Regex.match?(~r/\b(fresc\w*|cott\w*|ripien\w*|pront\w*|sugo|istantane\w*)\b/u, name) and
        kcal >= 270 and ingredients =~ ~r/\b(farina|semola|grano duro|frumento)\b/u ->
        [pasta: name]

      name =~ ~r/^(passata|polpa) di pomodoro\b/u and ingredients =~ ~r/\bpomodor[oi]\b/u ->
        [sauce: "pomodoro"]

      name == "olio extravergine di oliva" and ingredients =~ ~r/\boliva\b/u ->
        [oil: name]

      name =~ ~r/^pesto (?:vegano al basilico|verde vegan)\b/u and
          ingredients =~ ~r/\bbasilico\b/u ->
        [pesto: "pesto al basilico"]

      name =~ ~r/^pesto (?:vegano rosso|rosso vegan)\b/u and ingredients =~ ~r/\bpomodor[oi]\b/u ->
        [pesto: "pesto rosso"]

      name =~ ~r/^(?:riso )?basmati(?: bianco| secco| bio)*$/u and
        ingredients =~ ~r/\bbasmati\b/u and kcal >= 270 ->
        [rice: "basmati"]

      name =~
        ~r/^tofu (?:bio )?(?:al naturale|plain|naturale|affumicato)(?: bio)?(?:, [\d ×]+ g)?$/u and
        ingredients =~ ~r/\bsoia\b/u and not Regex.match?(@dessert, ingredients) ->
        [tofu: if(String.contains?(name, "affumicato"), do: "tofu affumicato", else: "tofu")]

      name in ["carote", "carote fresche"] and ingredients =~ ~r/\bcarote\b/u ->
        [vegetable: "carote", carrot: "carote"]

      name == "broccoli cotti al naturale" and ingredients =~ ~r/\bbroccoli\b/u ->
        [vegetable: "broccoli"]

      true ->
        []
    end
  end
end
