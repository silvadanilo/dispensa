defmodule Dispensa.DynamicRecipes.Ingredients do
  @moduledoc """
  Culinary roles for the shared catalogue. A role implies a usable form and
  unit, not just an ingredient mentioned somewhere in a product description.
  """
  alias Dispensa.{Bands, Planner}
  alias Dispensa.Discovery.Screen
  alias Dispensa.DynamicRecipes.{Forms, PantryIngredients}

  @unsuitable ~r/\b(
    da\s+cuocere | previa\s+cottura | cottura\s+obbligatoria | terminare\s+la\s+cottura |
    (?:necessita|necessitano)\s+di\s+cottura | (?:deve|devono)\s+essere\s+cott[oaie] |
    consumare\s+(?:solo\s+)?dopo\s+(?:la\s+)?cottura | non\s+consumare\s+crud\w* |
    non\s+consumare\s+a\s+crudo | da\s+consumare\s+cott\w* |
    cuocere\s+(?:prima|per|almeno|\d+) | non\s+edibile\s+a\s+crudo
  )\b/iux
  @dessert ~r/\b(cacao|cioccolat\w*|vaniglia|caramello|caff[eè]|dolce)\b/u
  @savoury ~r/\b(peperoncino|aglio|cipoll[ae]|salat[ei]|pomodor\w*|rosmarino|basilico|curry|origano|pesto|olive)\b/u
  # Roles previously used only when cooking from stock.
  @weekly_pantry ~w(soup dry_ragu tomato_paste dried_mushrooms filled_pasta hummus_powder cooking_cream small_pasta)a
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
  # Match the entire description so that a prepared dish mentioning
  # cooked pulses does not stand in for plain, drained pulses.
  @ready_pulse ~r/^(?:i pronti, )?(ceci|lenticchie|cannellini|piselli|fagioli (?:borlotti|cannellini|rossi|neri))(?: (?:bio|kidney|bianchi|marroni|medi|piccoli|fini|al naturale))*,? (?:al vapore|in lattina|in scatola|in vetro|lessat[ie]|cott[ie](?: al vapore)?|pront[ei] all'uso(?: in barattolo)?|sgocciolati|(?:in )?tre lattine)(?: bio)?(?:, (?:tre lattine|(?:[\d ×]+ g (?:netti e \d+ g )?)?sgocciolati))?(?: \([\d ×]+ g\))?$/u

  def group(foods, personal, pantry \\ false) do
    base = base_cache()

    cond do
      foods === base.foods and map_size(personal) == 0 ->
        if pantry, do: base.pantry_groups, else: base.weekly_groups

      foods === base.foods ->
        groups = if pantry, do: base.pantry_groups, else: base.weekly_groups

        for {role, list} <- groups,
            kept = Enum.reject(list, fn {f, _} -> Map.has_key?(personal, f["id"]) end),
            kept != [],
            into: %{},
            do: {role, kept}

      true ->
        by_id = if pantry, do: base.pantry_by_id, else: base.weekly_by_id
        base_foods = base.foods

        for {id, food} <- foods,
            not Map.has_key?(personal, id),
            roles = cached_roles(id, food, pantry, base_foods, by_id),
            roles != [],
            {role, label} <- roles,
            reduce: %{} do
          acc -> Map.update(acc, role, [{food, label}], &[{food, label} | &1])
        end
    end
  end

  defp cached_roles(id, food, pantry, base_foods, by_id) do
    case Map.fetch(base_foods, id) do
      {:ok, ^food} ->
        Map.get(by_id, id, [])

      _ ->
        case food do
          %{"id" => ^id, "name" => name, "ingredients" => ingredients}
          when is_binary(name) and is_binary(ingredients) ->
            found = roles(normalize(name), normalize(ingredients), food, pantry)
            if found != [] and compute_eligible?(food), do: found, else: []

          _ ->
            []
        end
    end
  end

  defp base_cache do
    key = {__MODULE__, :base_cache}

    case :persistent_term.get(key, nil) do
      nil ->
        foods = Dispensa.Kitchen.catalog("catalog")
        {weekly_groups, weekly_by_id, eligible} = compute_base(foods, false)
        {pantry_groups, pantry_by_id, _} = compute_base(foods, true)

        cache = %{
          foods: foods,
          eligible: eligible,
          weekly_groups: weekly_groups,
          pantry_groups: pantry_groups,
          weekly_by_id: weekly_by_id,
          pantry_by_id: pantry_by_id
        }

        :persistent_term.put(key, cache)
        cache

      cache ->
        cache
    end
  end

  defp compute_base(foods, pantry) do
    Enum.reduce(foods, {%{}, %{}, MapSet.new()}, fn
      {id, %{"id" => id, "name" => name, "ingredients" => ingredients} = food},
      {groups, by_id, eligible}
      when is_binary(name) and is_binary(ingredients) ->
        found = roles(normalize(name), normalize(ingredients), food, pantry)

        if found != [] and compute_eligible?(food) do
          groups =
            Enum.reduce(found, groups, fn {role, label}, acc ->
              Map.update(acc, role, [{food, label}], &[{food, label} | &1])
            end)

          {groups, Map.put(by_id, id, found), MapSet.put(eligible, id)}
        else
          {groups, by_id, eligible}
        end

      _, acc ->
        acc
    end)
  end

  defp normalize(value) do
    value |> String.downcase() |> String.replace("’", "'") |> String.trim()
  end

  # The words on some packages are not enough to recognise the product. When
  # one has been reviewed by hand, the catalogue says what it is.
  defp roles(_, _, %{"roles" => [_ | _] = roles}, _) do
    for [name, label] <- roles, role = Bands.role(name), do: {role, label}
  end

  defp roles(name, ingredients, food, pantry) do
    regular =
      classify(name, ingredients, food["unit"], food["kcal"]) ++
        packaged(name, ingredients, food)

    known =
      cond do
        pantry -> regular ++ pantry_roles(regular, name, ingredients, food)
        regular != [] -> regular
        true -> Keyword.take(pantry_roles([], name, ingredients, food), @weekly_pantry)
      end

    known =
      if known == [], do: Forms.classify(name, ingredients, food, not pantry), else: known

    known =
      if known == [] and not pantry,
        do: Keyword.take(Forms.classify(name, ingredients, food, false), @weekly_pantry),
        else: known

    # In the usual menus any fresh fruit can take the place of another one.
    if not pantry and known[:fresh_fruit], do: [fruit: known[:fresh_fruit]], else: known
  end

  defp pantry_roles(regular, name, ingredients, food) do
    cond do
      regular[:tofu] == "tofu affumicato" ->
        # Also fills the seasoning role in a sauce without another flavouring.
        [smoked_tofu: regular[:tofu]]

      Regex.match?(@frozen, name <> " " <> ingredients) ->
        PantryIngredients.frozen(name, ingredients, food)

      true ->
        PantryIngredients.classify(name, ingredients, food)
    end
  end

  def eligible?(%{"id" => id} = food) when is_binary(id) do
    base = base_cache()

    case Map.fetch(base.foods, id) do
      {:ok, ^food} ->
        if MapSet.member?(base.eligible, id), do: true, else: compute_eligible?(food)

      _ ->
        compute_eligible?(food)
    end
  end

  def eligible?(_), do: false

  def recognized?(%{"name" => n, "ingredients" => t} = f) when is_binary(t),
    do: roles(normalize(n), normalize(t), f, true) != []

  def recognized?(_), do: false

  defp compute_eligible?(f), do: sound_form?(f) and Planner.suggestible_food?(f["id"], f)

  def sound_form?(%{"id" => id, "name" => name, "ingredients" => ingredients} = food)
      when is_binary(id) and is_binary(name) and is_binary(ingredients) do
    !food["duplicate_of"] and food["unit"] in ["g", "ml"] and
      is_binary(food["source"]) and String.trim(food["source"]) != "" and
      String.trim(name) != "" and (String.trim(ingredients) != "" or Screen.unlisted?(food)) and
      (not Regex.match?(~r/\bseitan\b/iu, ingredients) or Regex.match?(~r/\bseitan\b/iu, name)) and
      food["nutrition_checked"] != false and
      (is_nil(food["pack"]) or (is_number(food["pack"]) and food["pack"] > 0)) and
      not Screen.incomplete_ingredients?(food["ingredients"]) and
      ((food["menu_form"] == true and food["cooked_in_recipe"] == true) or
         (not Regex.match?(@unsuitable, name) and not Regex.match?(@unsuitable, ingredients))) and
      (Screen.valid_macros?(food) or
         (food["menu_form"] == true and Dispensa.MenuForms.resolved_macros?(food)))
  end

  def sound_form?(_), do: false

  # Distinguish the verified drained can from frozen edamame and
  # the two-burger pack from products needing a different method.
  defp packaged("edamame al naturale", "soia edamame, acqua, sale e cloruro di calcio", %{
         "unit" => "g",
         "brand" => "Bonduelle Il tuo tocco",
         "pack" => 130,
         "barcode" => "3083681079647"
       }),
       do: [edamame: "edamame"]

  defp packaged("burger vegetale di soia", "soia, oli vegetali, amidi, aromi e fibre", %{
         "unit" => "g",
         "brand" => "Unconventional",
         "pack" => 220,
         "barcode" => "8002670504019"
       }),
       do: [soy_burger: "burger di soia"]

  defp packaged("fave al vapore", "fave, acqua, zucchero, sale, aroma naturale", %{
         "unit" => "g",
         "brand" => "Bonduelle",
         "pack" => 265,
         "barcode" => "3083681003888"
       }),
       do: [legume: "fave"]

  # Cold use was verified for the two 220 g pouches. The 250 g mix
  # needs reheating. Do not infer either use from "precotto" alone.
  defp packaged(name, ingredients, %{"unit" => "g", "brand" => "Riso Gallo", "pack" => pack}) do
    case {name, ingredients, pack} do
      {"orzo pronto da gustare",
       "orzo perlato precotto, acqua, olio extravergine di oliva e sale", 220} ->
        [grain: "orzo"]

      {"avena pronta da gustare", "avena precotta, acqua, olio extravergine di oliva e sale", 220} ->
        [grain: "avena in chicchi"]

      {"bontà pronte, tre cereali", "riso, farro, orzo, acqua, olio di girasole e sale", 250} ->
        [grain: "riso, farro e orzo"]

      _ ->
        []
    end
  end

  defp packaged(
         "patate al rosmarino",
         "patate con olio extravergine d'oliva, rosmarino, sale, pepe e curcuma",
         %{
           "unit" => "g",
           "brand" => "Ortonuovo",
           "pack" => 250,
           "barcode" => "8021465001557"
         }
       ),
       do: [warm_potatoes: "patate al rosmarino"]

  defp packaged(_, _, _), do: []

  defp classify(name, ingredients, "ml", _) do
    cond do
      ingredients =~ @frozen ->
        []

      name =~
          ~r/^bevanda (?:bio )?(?:a base |vegetale )?di (soia|avena)(?: (?:senza zuccheri|zero zuccheri|uht|bio|al naturale))?$/u ->
        base = if String.contains?(name, "soia"), do: "soia", else: "avena"

        if ingredients =~ ~r/\bacqua\b/u and String.contains?(ingredients, base) and
             not Regex.match?(@dessert, ingredients) and not Regex.match?(@savoury, ingredients),
           do: [drink: base],
           else: []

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
        ingredients =~ ~r/\bsoia\b/u and not Regex.match?(@savoury, ingredients) and
          not Regex.match?(~r/\b(cacao|cioccolat\w*|caff[eè])\b/u, ingredients) ->
        [yogurt: name]

      name =~ ~r/^(granola|cruesli|muesli)\b/u and
        ingredients =~ ~r/\b(avena|frumento|orzo|segale|farro|riso|mais)\b/u and
        not Regex.match?(@savoury, name <> " " <> ingredients) and
          not Regex.match?(
            ~r/\b(barrett\w*|biscott\w*|da infornare)\b/u,
            name <> " " <> ingredients
          ) ->
        [cereal: name]

      name =~ ~r/^corn flakes(?: bio| biologici| al naturale)?$/u and
        ingredients =~ ~r/\bmais\b/u and not Regex.match?(@savoury, ingredients) ->
        [cereal: "corn flakes"]

      name =~
        ~r/^gallette di riso(?: integrale)?(?: 7 semi| bio| senza sale| con amaranto e miglio)*$/u and
        ingredients =~ ~r/\briso\b/u and not Regex.match?(@savoury, ingredients) and
          not Regex.match?(@dessert, ingredients) ->
        [cakes: name]

      name =~ ~r/^confettura (?:extra )?di (?:frutti di bosco|lamponi)(?: bio)?$/u and
        ingredients =~ ~r/\blamponi\b/u and not Regex.match?(@savoury, ingredients) ->
        [jam: String.replace_suffix(name, " bio", "")]

      name =~ ~r/^purea (?:di |100% )mela(?: bio)?$/u and ingredients =~ ~r/\bmel[ae]\b/u and
          not Regex.match?(@savoury, ingredients) ->
        [puree: "purea di mela"]

      name =~ ~r/^purea (?:di |100% )pere(?: bio)?$/u and ingredients =~ ~r/\bper[ae]\b/u and
          not Regex.match?(@savoury, ingredients) ->
        [puree: "purea di pera"]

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

      name =~
        ~r/^(quinoa|basmati|riso basmati)(?: bianca e rossa| bio)? (?:pront[oa]|al vapore|cott[oa](?: al vapore)?)(?: al naturale| bio)?$/u and
        not Regex.match?(@dessert, ingredients) and
          kcal < 250 ->
        grain = if String.starts_with?(name, "quinoa"), do: "quinoa", else: "basmati"
        if String.contains?(ingredients, grain), do: [grain: grain], else: []

      name =~ ~r/^(i pronti, farro|farro (?:pronto|cotto|cotto al vapore|al vapore))$/u and
        ingredients =~ ~r/\bfarro\b/u and kcal < 250 ->
        [farro: "farro"]

      name in ["i pronti, bulgur e quinoa", "bulgur e quinoa pronti"] and
        ingredients =~ ~r/\bbulgur\b/u and ingredients =~ ~r/\bquinoa\b/u and kcal < 250 ->
        [grain: "bulgur e quinoa"]

      name in ["riso rapido per insalate", "basmati apri e scalda"] and
        ingredients =~ ~r/\briso\b/u and ingredients =~ ~r/\bacqua\b/u and kcal < 250 ->
        [warm_rice: if(String.starts_with?(name, "basmati"), do: "basmati", else: "riso")]

      name =~
        ~r/^mais(?: italiano| bio)? (?:in scatola|cotto a[l]? vapore)(?:, [\d ×]+ g sgocciolati)?$/u and
        ingredients =~ ~r/\bmais\b/u and kcal < 180 ->
        [corn: "mais"]

      name in ["fagiolini al vapore", "fagiolini finissimi, sgocciolati", "fagiolini cotti"] and
          ingredients =~ ~r/\bfagiolini\b/u ->
        [green_beans: "fagiolini"]

      name =~ ~r/^olive verdi (?:giganti )?denocciolate(?:, sgocciolate)?$/u and
          ingredients =~ ~r/\bolive\b/u ->
        [olives: "olive verdi"]

      name =~ @ready_pulse and kcal < 230 and not Regex.match?(@dessert, ingredients) ->
        [_, pulse | _] = Regex.run(@ready_pulse, name)
        legume(pulse, ingredients)

      name == "i pronti, ceci con olio evo" and ingredients =~ ~r/\bceci\b/u and kcal < 230 ->
        [pulse: "ceci", legume: "ceci"]

      name in ["edamame al vapore", "edamame in lattina, 2 × 130 g sgocciolati"] and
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
      label in ["neri", "rossi"] ->
        if String.contains?(ingredients, pulse), do: [legume: pulse], else: []

      not String.contains?(ingredients, label) ->
        []

      label in ["ceci", "lenticchie"] ->
        [pulse: label, legume: label]

      true ->
        [legume: label]
    end
  end

  # A dry weight is not interchangeable with a cooked one. Check the
  # description and reject energy densities inconsistent with that form.
  defp cooking(name, ingredients, kcal) do
    cond do
      name =~ ~r/^fiocchi (?:grandi |piccoli )?(?:di |d')avena\b/u and
        ingredients =~ ~r/\bavena\b/u and kcal >= 270 and
        not Regex.match?(@dessert, name <> " " <> ingredients) and
          not Regex.match?(@savoury, name <> " " <> ingredients) ->
        [oats: "avena"]

      name =~ ~r/^crema di arachidi(?: crunchy)?(?: bio| pura)?$/u and
        ingredients =~ ~r/\barachidi\b/u and not Regex.match?(@dessert, ingredients) and
          not Regex.match?(@savoury, ingredients) ->
        [peanut: "crema di arachidi"]

      name =~ ~r/^tahina(?: bianca| nera| scura)?(?: bio)?$/u and
        ingredients =~ ~r/\bsesamo\b/u and not Regex.match?(@dessert, ingredients) ->
        [tahini: String.replace_suffix(name, " bio", "")]

      name =~
        ~r/^pane (?:integrale(?: senza sale)?|proteico(?: ai semi| con lino e soia)?|morbido di grano tenero)$/u and
          ingredients =~ ~r/\b(frumento|grano|segale)\b/u ->
        label = String.replace_suffix(name, " senza sale", "")
        if ingredients =~ @savoury, do: [bread: label], else: [bread: label, sweet_bread: label]

      name =~ ~r/^(mandorle|nocciole) (?:sgusciate|tostate|al naturale|pelate)\b/u and
        not Regex.match?(@savoury, name <> " " <> ingredients) and
        not Regex.match?(@dessert, name <> " " <> ingredients) and
          not Regex.match?(
            ~r/\b(zuccher\w*|sale)\b/u,
            String.replace(ingredients, "senza sale", "")
          ) ->
        nut = hd(String.split(name))
        if String.contains?(ingredients, nut), do: [nuts: nut], else: []

      name =~
        ~r/^(?:al bronzo, )?(fusilli|penne|pennette|sedanini|rigatoni|farfalle|spaghetti|spaghettoni|pasta di semola)\b/u and
        not Regex.match?(@dessert, name <> " " <> ingredients) and
        not Regex.match?(~r/\b(fresc\w*|cott\w*|ripien\w*|pront\w*|sugo|istantane\w*)\b/u, name) and
        kcal >= 270 and ingredients =~ ~r/\b(farina|semola|grano duro|frumento)\b/u ->
        [pasta: String.replace_prefix(name, "al bronzo, ", "")]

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

      name =~ ~r/^tempeh(?: bio)?(?: di soia)?(?: bio)?$/u and ingredients =~ ~r/\bsoia\b/u and
          not Regex.match?(@dessert, ingredients) ->
        [tempeh: "tempeh"]

      name == "patate fresche" and ingredients =~ ~r/\bpatate\b/u and kcal < 130 ->
        [potatoes: "patate"]

      name == "patate rustiche precotte" and ingredients =~ ~r/^patate, olio\b/u and kcal < 180 ->
        [warm_potatoes: "patate precotte"]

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
