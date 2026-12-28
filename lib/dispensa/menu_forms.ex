defmodule Dispensa.MenuForms do
  @moduledoc """
  Culinary classification of bundled cards and admitted public discoveries.
  Never applied to receipts or a user's own products.
  The source snapshot and its manual decisions remain reproducible.
  """
  alias Dispensa.Discovery.{ArchiveChoices, ArchiveRecovery, Screen}
  alias Dispensa.DynamicRecipes.Ingredients
  alias Dispensa.{Barcode, FoodIdentity, GenericNutrition, Packs, Vegetables}
  alias Dispensa.Culinary.{Bakery, Drinks, Forms, Label, Pantry, Preserves, Produce, Savoury}

  @cooked ~w(frozen_vegetable frozen_mushrooms frozen_spinach fresh_vegetable pasta_soup noodle_soup dry_noodles cooked_edamame bake_bread topped_pizza taco_shell squash roasted_squash dried_mushrooms pastry_dough pizza_dough pizza_base popping lasagne fresh_lasagne cannelloni udon cook_veg soffritto frittata_mix egg_mix plant_mince melting_slice gnocchi pasta fresh_pasta filled_pasta dry_grain slow_grain dry_beans patty dry_soup soak_soup flour batter soup_mix oven_potatoes breaded_vegetable oven_meal spring_rolls steamed_dumplings bake_sweet patty_mix)a
  @drained ~w(konjac olives pickled capers legume artichokes corn seasoned_vegetable)a
  @pieces ~w(taco_shell bun wrap patty bar pastry udon)a

  def apply_to(%{"id" => "my-" <> _} = f), do: f
  def apply_to(%{"personal" => true} = f), do: f
  def apply_to(%{"receipt_confirmation" => true} = f), do: f
  def apply_to(%{"manual_only" => true} = f), do: decision(f).food

  def apply_to(f) do
    f = GenericNutrition.for_recipes(f)

    if f["roles"] in [nil, []] and Packs.piece(f) != nil and
         match?([{:patty, _} | _], FoodIdentity.roles(f)),
       do: Map.put(f, "whole_pieces", true),
       else: decision(f).food
  end

  @doc """
  Classify already admitted public discoveries on read, just like bundled
  products. Preserve deliberate holds and never re-admit a personal entry.
  """
  # Preserve the basis of existing pantry quantities.
  def discovered(f) do
    candidate = new_discovery(f)

    if candidate["weight_basis"] == f["weight_basis"] and candidate["pack"] == f["pack"],
      do: candidate,
      else: f
  end

  @doc "Establish a new shared product’s measurement basis before any stock can refer to it."
  def new_discovery(%{"manual_only" => true} = f), do: f
  def new_discovery(%{"id" => "my-" <> _} = f), do: f
  def new_discovery(%{"personal" => true} = f), do: f
  def new_discovery(%{"receipt_confirmation" => true} = f), do: f
  def new_discovery(%{"requires_cooking" => true} = f), do: f
  def new_discovery(%{"roles" => [_ | _]} = f), do: apply_to(f)

  def new_discovery(%{"id" => id, "name" => name, "ingredients" => panel, "source" => source} = f)
      when is_binary(id) and is_binary(name) and is_binary(panel) and is_binary(source) do
    if (f["discovered"] == true or f["linked"] == true) and is_nil(f["duplicate_of"]) do
      f = GenericNutrition.for_recipes(f)

      case decision(
             Map.merge(f, %{"archive" => true, "public_label" => true, "manual_only" => true})
           ) do
        %{stage: :classified, food: classified} ->
          # A directly recognised variant must remain tied to the current
          # product name, even if a later public observation changes it.
          if f["evidence"] != "single" && FoodIdentity.roles(f) && Ingredients.recognized?(f) &&
               Ingredients.sound_form?(f),
             do: apply_to(f),
             else: classified

        %{stage: :barriers, reasons: reasons} ->
          if :vegan in reasons or :alcohol in reasons,
            do: Map.put(f, "manual_only", true),
            else: f

        _ ->
          f
      end
    else
      f
    end
  end

  def new_discovery(f), do: apply_to(f)

  @doc "Run the actual import gates, retaining all failed checks and the attempted roles."
  def decision(%{"id" => "my-" <> _} = f), do: result(f, :personal, [:personal])

  def decision(%{"manual_only" => true, "retail_hold" => true} = f),
    do: result(f, :manual, [:manual])

  def decision(%{"manual_only" => true, "archive" => true} = f), do: extend(f)
  def decision(%{"manual_only" => true} = f), do: result(f, :manual, [:manual])

  def decision(%{"roles" => [[kind, label]]} = f) when kind in ["cook_veg", "frozen_vegetable"] do
    current = [{String.to_existing_atom(kind), label}]

    case Vegetables.refine(
           current,
           f,
           Label.name(f["name"]),
           String.downcase(f["ingredients"] || "")
         ) do
      ^current ->
        result(f, :existing, [])

      [] ->
        result(Map.put(f, "manual_only", true), :manual, [:evidence])

      [{role, _} | _] = refined ->
        food =
          Map.put(
            f,
            "roles",
            Enum.map(refined, fn {key, name} -> [Atom.to_string(key), name] end)
          )

        result(prepare(food, role), :existing, [])
    end
  end

  def decision(%{"roles" => [_ | _]} = f), do: result(f, :existing, [])

  def decision(f) do
    if Ingredients.recognized?(f) and Ingredients.sound_form?(f),
      do: result(f, :existing, []),
      else: extend(f)
  end

  defp result(f, stage, reasons, route \\ nil, roles \\ []) do
    %{food: f, stage: stage, reasons: reasons, route: route, attempted: Keyword.keys(roles)}
  end

  # Normalized public labels can be evaluated without consulting a vendor
  # archive, even when the barcode also exists in the bundled snapshot.
  def kind(%{"public_label" => true}), do: nil
  def kind(f), do: get_in(ArchiveChoices.choices(), [f["barcode"], "kind"])

  defp enrich(%{"public_label" => true} = f), do: f
  defp enrich(f), do: Dispensa.MenuEvidence.enrich(f)

  defp extend(f) do
    f =
      f
      |> enrich()
      |> Dispensa.MenuEvidence.prepared_brew()
      |> Dispensa.MenuEvidence.normalized_water()

    case barriers(f) do
      [] -> decide_form(f, classify_with_source(f))
      reasons -> result(f, :barriers, reasons)
    end
  end

  defp decide_form(f, {route, [], reason, proposed}) do
    stage = reason || :unrecognized
    result(f, stage, [stage], route, proposed)
  end

  defp decide_form(f, {route, [{role, _} | _] = roles, _, _}) do
    needs_heat = Screen.requires_cooking?(f) or Ingredients.cooking_label?(f)

    if not needs_heat or Enum.all?(roles, fn {r, _} -> r in @cooked end) do
      candidate =
        if(needs_heat, do: Map.put(f, "requires_cooking", true), else: f)
        |> Map.drop(~w(manual_only band))
        |> Map.put("menu_form", true)
        |> Map.put("roles", Enum.map(roles, fn {r, w} -> [Atom.to_string(r), w] end))
        |> Forms.prepare(role)
        |> Preserves.prepare(role)
        |> prepare(role)

      if Ingredients.sound_form?(candidate),
        do: result(candidate, :classified, [], route, roles),
        else: result(f, :unsound, [:unsound], route, roles)
    else
      result(f, :cooking, [:cooking], route, roles)
    end
  end

  defp prepare(f, role) do
    f =
      if role in @cooked and Screen.requires_cooking?(f),
        do: Map.put(f, "cooked_in_recipe", true),
        else: f

    f =
      if role in [:nuts, :savory_nuts] and f["public_label"] == true and
           ((f["ingredients"] || "") =~
              ~r/^(?:arachidi|pistacchi[oi]?|noci|nocciole|mandorle) (?:in|con) guscio\b/iu or
              f["name"] =~
                ~r/^(?:arachidi|pistacchi|noci|nocciole|mandorle) (?:in|con) guscio\b/iu) do
        Map.put(f, "staple_type", "whole_nuts")
      else
        f
      end

    cond do
      # The sale pack has already been separated from the edible portion.
      # A second conversion to pulp would discard it and invalidate the estimate.
      f["weight_basis"] == "edible" and is_binary(f["retail_reference"]) ->
        f

      role in [:drink, :beverage, :fruit_juice] and f["unit"] == "g" and
          f["unit_inferred"] == true ->
        Map.merge(f, %{
          "estimated" => true,
          "nutrition_note" =>
            String.trim(
              (f["nutrition_note"] || "") <>
                " Stima sulla porzione pesata in grammi. Unità della tabella da verificare."
            )
        })

      f["staple_type"] in ~w(whole_nuts oilseeds dried_fruit) and
          not Regex.match?(
            ~r/sgusciat|pelat|decorticat|uvetta|uva passa|sesamo|papavero|chia|anacardi/iu,
            f["name"]
          ) ->
        Map.merge(f, %{
          "weight_basis" => "edible",
          "pack" => nil,
          "sale_pack" => f["pack"],
          "estimated" => true,
          "nutrition_note" =>
            Enum.join(
              Enum.reject(
                [
                  f["nutrition_note"],
                  "Pesa solo la parte edibile. Resa della confezione da verificare."
                ],
                &is_nil/1
              ),
              " "
            )
        })

      f["staple_type"] == "canned_pulses" ->
        Map.merge(f, %{
          "weight_basis" => "drained",
          "pack" => nil,
          "sale_pack" => f["pack"],
          "estimated" => true,
          "nutrition_note" =>
            Enum.join(
              Enum.reject(
                [
                  f["nutrition_note"],
                  "Valori applicati al peso sgocciolato come stima. Resa da verificare."
                ],
                &is_nil/1
              ),
              " "
            )
        })

      role == :cooked_edamame and f["weight_basis"] != "edible" ->
        Map.merge(f, %{
          "weight_basis" => "edible",
          "pack" => nil,
          "sale_pack" => f["sale_pack"] || f["pack"],
          "estimated" => true,
          "nutrition_note" =>
            String.trim(
              (f["nutrition_note"] || "") <>
                " Stima sulla sola parte edibile. Resa senza baccelli da verificare."
            )
        })

      f["roles"] == [["fruit", "frutta sgocciolata"]] and f["weight_basis"] != "drained" and
          not is_number(f["drained_g"]) ->
        # The panel may cover some of the packing liquid. Keep its values,
        # flag the estimate and never spend the full can as edible fruit.
        Map.merge(f, %{
          "estimated" => true,
          "weight_basis" => "drained",
          "pack" => nil,
          "sale_pack" => f["pack"],
          "nutrition_note" =>
            Enum.join(
              Enum.reject(
                [
                  f["nutrition_note"],
                  "Valori applicati alla frutta sgocciolata come stima. Resa da verificare."
                ],
                &(&1 in [nil, ""])
              ),
              " "
            )
        })

      role == :sundried_tomato and f["weight_basis"] != "drained" and
        not is_number(f["drained_g"]) and (f["ingredients"] || "") =~ ~r/\bolio\b/iu ->
        Map.merge(f, %{
          "weight_basis" => "drained",
          "sale_pack" => f["pack"],
          "pack" => nil,
          "estimated" => true,
          "nutrition_note" =>
            String.trim(
              (f["nutrition_note"] || "") <>
                " Valori applicati ai pomodori sgocciolati come stima. Resa da verificare."
            )
        })

      (role in @drained or f["roles"] == [["fruit", "frutta sgocciolata"]] or
         (role in [:ready_vegetable, :green_beans] and Vegetables.in_water?(f)) or
         (role == :lupini and f["public_label"] == true and
            f["ingredients"] =~ ~r/^lupini precotti\b.*\bacqua\b/iu)) and
        not is_number(f["drained_g"]) and f["weight_basis"] != "drained" ->
        # A jar's net mass isn't a serving or a dependable usable pack.
        Map.merge(f, %{"weight_basis" => "drained", "pack" => nil, "sale_pack" => f["pack"]})

      (role in @pieces or (role == :ready_meal and is_integer(f["piece_count"])) or
         (role == :candy and f["name"] =~ ~r/lecca lecca|lolli|melody pops/iu) or
         f["roles"] == [["soluble", "infuso solubile"]]) and
          Packs.piece(f) != nil ->
        Map.put(f, "whole_pieces", true)

      role == :nuts and f["roles"] == [["nuts", "cocco fresco"]] and f["weight_basis"] != "pulp" ->
        Map.merge(f, %{"weight_basis" => "pulp", "pack" => nil, "sale_pack" => f["pack"]})

      role == :citrus_pulp and f["weight_basis"] != "pulp" ->
        Map.merge(f, %{"weight_basis" => "pulp", "pack" => nil, "sale_pack" => f["pack"]})

      role in [:nuts, :fruit, :dried_fruit] and f["weight_basis"] != "as_sold" and
          ((f["roles"] == [["dried_fruit", "prugne secche"]] and
              not Regex.match?(~r/denocciolat|pitted/iu, f["name"] <> " " <> f["ingredients"])) or
             f["name"] =~
               ~r/in guscio|con guscio|datter|dattes|dates|banana|ananas|mango|melagrana|kiwi|mandarin/iu) ->
        Map.merge(f, %{"pack" => nil, "weight_basis" => "pulp", "sale_pack" => f["pack"]})

      true ->
        f
    end
  end

  def confirmed?(%{"public_label" => true, "evidence" => "single"} = f),
    do: Label.staple(f) != []

  def confirmed?(%{"archive" => true, "evidence" => "label"} = f) do
    kind(f) in ~w(brew water salt spice fruit nut) or
      (kind(f) == "sweetener" and f["off_vegan_tag"] == true and pure_erythritol?(f)) or
      f["vegan_mark"] in ["V-Label Vegan", "The Vegan Society", "ICEA Bio Vegan", "VEGANOK"] or
      f["vegan_claim"] in ["nome", "confezione"] or
      String.contains?(f["nutrition_note"] || "", [
        "Alimento di un solo vegetale,",
        "Il produttore dichiara vegana tutta"
      ])
  end

  def confirmed?(_), do: false

  def barriers(f) do
    text = f["ingredients"] || ""
    issue = Label.issue(f)

    for {cause, true} <- [
          description: issue in [:description, :destination],
          format: (f["sales_name"] || "") =~ ~r/^perline per aromatizzare\b/iu,
          confirmation:
            f["receipt_confirmation"] == true or f["duplicate_of"] != nil or
              f["name"] =~ ~r/^\s*(?:ne pas utiliser|do not use|non utilizzare|caricamento)\b/iu,
          alcohol:
            kind(f) in ~w(beer wine spirit) or
              (f["name"] =~ ~r/\blager\b/iu and text =~ ~r/luppolo|hops/iu and
                 not (f["name"] =~ ~r/analcolic|alcohol.free|\b0[,.]0\s*%/iu)) or
              "en:alcoholic-beverages" in (f["off_categories"] || []) or
              (f["name"] =~ ~r/\b(birra|vino (?:rosso|bianco)|liquore|prosecco|vodka|whisky)\b/iu and
                 not (f["name"] =~ ~r/aceto|lievito/iu)),
          # Ambiguous OCR for gelatina warrants a label check.
          vegan:
            issue == :animal or f["vegan"] == false or f["verdict"] in ["blocked", "review"] or
              Barcode.blocked_name?(f) or Barcode.blocked?(text) or
              ArchiveRecovery.animal?(text) or
              Regex.match?(~r/\bgeiatina\s+alimentare\b/iu, ArchiveRecovery.without_traces(text)),
          panel:
            (text == "" and Screen.incomplete_ingredients?(f["name"])) or
              f["ingredients_checked"] == false or Screen.incomplete_ingredients?(text) or
              (String.trim(text) == "" and not (confirmed?(f) or Screen.unlisted?(f))),
          nutrition:
            (not Screen.valid_macros?(f) and not resolved_macros?(f)) or
              (f["name"] =~ ~r/^(eritritolo|erythritol)( biologico)?$/iu and
                 not pure_erythritol?(f)) or
              conflicting_panel?(f, text) or f["nutrition_checked"] == false,
          unit: f["unit"] not in ["ml", "g"]
        ],
        do: cause
  end

  # A panel can add up while describing the wrong product or serving.
  # A wheat flour dough making up at least half the filling + wrapper
  # cannot account for only traces of both starch and protein.
  defp conflicting_panel?(%{"carbs" => c, "protein" => p}, text)
       when is_number(c) and is_number(p) and c < 5 and p < 1 do
    text =~ ~r/pasta\s*[5-9]\d\s*%\s*\(\s*(?:farina|semola) di grano/iu
  end

  defp conflicting_panel?(_, _), do: false

  # Energy attributed to fibre is absent from the simple 4/4/9 check.
  # Use only a recorded amount, never an assumed zero for a missing value.
  def resolved_macros?(f) do
    if polyol_candy?(f), do: true, else: resolved_energy?(f)
  end

  # Other polyols contribute 2.4 kcal/g (EU 1169/2011 annex XIV).
  # A zero-sugar candy labelled with these sweeteners can have energy
  # compatible with that factor. Keep the printed carbohydrate total and
  # energy; do not infer the grams of any specific polyol.
  def polyol_candy?(
        %{
          "unit" => "g",
          "kcal" => kcal,
          "carbs" => carbs,
          "sugars" => sugars,
          "protein" => protein,
          "fat" => fat
        } = f
      )
      when is_number(kcal) and is_number(carbs) and carbs > 0 and carbs <= 100 and
             sugars == 0 and protein == 0 and fat == 0 do
    panel = String.downcase(f["ingredients"] || "")

    f["name"] =~ ~r/\bcaramell[ae]\b/iu and
      panel =~ ~r/^edulco(?:lo)?ranti/u and
      panel =~ ~r/isomalto|maltitolo|xilitolo|sorbitolo|mannitolo/u and
      not (panel =~ ~r/eritritolo|gomma base|chewing gum/u) and
      abs(kcal - 2.4 * carbs) <= max(5, kcal * 0.05)
  end

  def polyol_candy?(_), do: false

  defp resolved_energy?(f) do
    case f do
      %{"fiber" => fiber, "kcal" => kcal}
      when is_number(fiber) and fiber > 0 and fiber <= 100 and is_number(kcal) and kcal > 0 ->
        Screen.valid_macros?(Map.put(f, "kcal", kcal - 2 * fiber))

      _ ->
        zero?(f)
    end
  end

  # EU 1169/2011, annex XIV. The carbohydrate grams on an erythritol
  # label are real, but their energy factor is zero. Never infer a missing
  # value or apply this to a blend or a product sweetened with erythritol.
  @doc false
  def pure_erythritol?(f) do
    f["unit"] == "g" and
      Dispensa.FoodIdentity.name(f) =~
        ~r/^(eritritolo|erythritol)( bio(?:logico)?| \d+ bustine)?$/iu and
      is_number(f["carbs"]) and f["carbs"] >= 99 and f["carbs"] <= 100 and
      Enum.all?(~w(kcal fat protein), &(f[&1] == 0)) and
      ((f["ingredients"] || "") =~
         ~r/^\s*(?:edulcorante\s*[:(]\s*)?(?:100\s*%\s*)?(eritritolo|erythritol)\)?(?:,\s*(?:senza glutine|un consumo eccessivo può avere effetti lassativi))?\.?\s*$/iu or
         (f["ingredients"] == "" and f["archive"] == true and kind(f) == "sweetener" and
            f["evidence"] == "label" and f["off_vegan_tag"] == true and
            Dispensa.Discovery.ArchivePhotos.claim(f["barcode"], f["nutrition_revision"]) ==
              "VEGAN"))
  end

  defp zero?(f) do
    pure_erythritol?(f) or
      ((kind(f) in ~w(water zero_drink salt) or f["pure_water"] == true) and
         Enum.all?(~w(kcal protein carbs fat), &(f[&1] == 0)))
  end

  defp produce_roles(%{"manual_only" => true}), do: nil
  defp produce_roles(%{"ingredients" => ""}), do: nil

  defp produce_roles(%{"salt" => salt}) when is_number(salt) and salt > 0.3, do: nil

  defp produce_roles(f) do
    case FoodIdentity.Simple.identity(f) do
      :peppers -> [fresh_vegetable: "peperoni"]
      key -> FoodIdentity.Table.roles(key)
    end
  end

  def classify(f), do: elem(classify_with_source(f), 1)

  defp classify_with_source(f) do
    n = Label.name(f["name"])
    t = String.downcase(f["ingredients"] || "")
    tags = MapSet.new(f["off_categories"] || [])

    tags =
      if (f["retail_category"] || "") =~ ~r/^surgelati/iu,
        do: MapSet.put(tags, "en:frozen-foods"),
        else: tags

    tags = Savoury.frozen_tags(tags)
    full = if f["sales_name"], do: n <> " " <> Label.name(f["sales_name"]), else: n

    tags =
      if f["sales_name"] && frozen_name?(full),
        do: MapSet.put(tags, "en:frozen-foods"),
        else: tags

    usable_panel = not frozen?(full, tags) and not cocoa_butter?(f, full)

    case strategies(f, n, t, tags, usable_panel) do
      {_, [], nil, []} = miss when usable_panel ->
        title = Label.title(f)
        panel = Label.panel(t)

        if (title != n or panel != t) and Label.retry?(f, title, panel) do
          case strategies(f, title, panel, tags, true) do
            {_, [], _, _} ->
              miss

            {_, roles, _, _} ->
              # Recheck the full unedited description after matching.
              case Dispensa.MenuEvidence.refine(
                     check_format(roles, n, t, f["kcal"]),
                     f,
                     n,
                     t,
                     tags
                   ) do
                [] -> {:label, [], :evidence, roles}
                checked -> {:label, checked, nil, []}
              end
          end
        else
          miss
        end

      answer ->
        answer
    end
  end

  defp strategies(f, n, t, tags, usable_panel) do
    strategies = [
      retail: fn ->
        if f["public_label"] == true and (usable_panel or n =~ ~r/^patate\b.*surgelate\b/u),
          do: Dispensa.Discovery.RetailFacts.form(f),
          else: []
      end,
      description: fn ->
        cond do
          f["retail_declared"] == true -> Label.staple(f)
          usable_panel -> Label.independent(f)
          true -> []
        end
      end,
      identity: fn -> FoodIdentity.roles(f) || produce_roles(f) || [] end,
      sales_name: fn ->
        if usable_panel and is_binary(f["sales_name"]) do
          Label.independent(Map.put(f, "name", f["sales_name"]))
        else
          []
        end
      end,
      name: fn -> classify_named(f, n, t, tags) end,
      panel: fn -> if usable_panel, do: Dispensa.MenuPanel.classify(f, n, tags), else: [] end,
      processing: fn ->
        if usable_panel,
          do: Dispensa.Culinary.Staples.classify(f, Label.title(f), Label.panel(t), tags),
          else: []
      end,
      family: fn ->
        if usable_panel do
          Enum.find_value(
            [Forms, Savoury, Bakery, Produce, Drinks, Pantry, Preserves],
            [],
            fn classifier ->
              case classifier.classify(f, n, t, tags) do
                [] -> nil
                roles -> roles
              end
            end
          )
        else
          []
        end
      end
    ]

    Enum.reduce_while(strategies, {:none, [], nil, []}, fn {source, fun}, failed ->
      proposed = fun.()
      formatted = check_format(proposed, n, t, f["kcal"])

      refined =
        if source != :name and proposed == [],
          do: [],
          else:
            formatted |> Dispensa.MenuEvidence.refine(f, n, t, tags) |> Vegetables.refine(f, n, t)

      cond do
        refined != [] -> {:halt, {source, refined, nil, []}}
        proposed == [] -> {:cont, failed}
        formatted == [] -> {:cont, {source, [], :format, proposed}}
        true -> {:cont, {source, [], :evidence, proposed}}
      end
    end)
  end

  # Wafers can describe the shape of pure cocoa butter, which must be
  # melted into a preparation and cannot be served as a biscuit.
  defp cocoa_butter?(f, name) do
    f["fat"] >= 95 and name =~ ~r/\b(?:cacao butter|cocoa butter|burro di cacao)\b/u
  end

  defp classify_named(f, n, t, tags) do
    k = kind(f)

    frozen =
      if f["unit"] == "g" and frozen?(n, tags) and not frozen_dessert?(n, tags),
        do: frozen_form(n, t, f["kcal"], tags),
        else: []

    cond do
      f["unit"] in ["g", "ml"] and t =~ ~r/^succo di limone\s*\(?99/u and f["kcal"] < 50 ->
        [lemon: "succo di limone"]

      f["unit"] == "g" and f["archive"] == true and not frozen?(n, tags) and
        Savoury.saltimbocca?(n, t) and t =~ ~r/forno/u and
          (Screen.requires_cooking?(f) or Ingredients.cooking_label?(f)) ->
        [bake_bread: "pane da infornare"]

      f["unit"] == "g" and n =~ ~r/\bsoffritto\b/u and
        t =~ ~r/\bcipoll[ae]\b/u and t =~ ~r/\bcarot[ae]\b/u and
        t =~ ~r/\b(?:sedano|porro)\b/u and f["kcal"] < 100 and
        not (n =~ ~r/brodo|salsa|sugo|risotto|dado|disidrat|essiccat|granular|in polvere/u) and
          vegetable_mix?(t) ->
        [soffritto: "soffritto"]

      f["prepared_brew"] == true ->
        [coffee: "orzo"]

      f["prepared_brew"] == "chicory" ->
        [coffee: "cicoria"]

      f["prepared_brew"] == "infusion" ->
        [infusion: "infuso"]

      f["pure_water"] == true ->
        [water: "acqua minerale"]

      f["unit"] == "g" and f["kcal"] >= 300 and
        n =~ ~r/\b(?:cipolle fritte croccanti|crispy (?:fried|friend) onions)\b/u and
        t =~ ~r/^cipoll[ae]|^onions/ and t =~ ~r/olio|oil/ ->
        [crispy_onion: "cipolle croccanti"]

      f["unit"] == "g" and f["kcal"] >= 300 and n =~ ~r/\bstevia\b/u and
        t =~ ~r/^zucchero di canna\b/u and t =~ ~r/glicosidi steviolici.*0[,.]5\s*%/u ->
        [sweetener_blend: "zucchero e stevia"]

      f["unit"] == "g" and f["kcal"] < 50 and n =~ ~r/^limon[ei]\b/u and
          t =~ ~r/^limon[ei][. ]*$/u ->
        [citrus_pulp: "limone"]

      f["unit"] == "g" and f["kcal"] < 150 and n =~ ~r/\bpappa al pomodoro\b/u and
        t =~ ~r/^acqua/u and t =~ ~r/passata di pomodoro/u and t =~ ~r/crostini|pane/u ->
        [ready_soup: "pappa al pomodoro"]

      f["unit"] == "g" and f["kcal"] >= 300 and t =~ ~r/^legumi tostati\b/u and
        t =~ ~r/piselli.*ceci|ceci.*piselli/u and n =~ ~r/legumi.to.go|snack/u ->
        [roasted_pulses: "legumi tostati"]

      f["unit"] == "g" and f["kcal"] >= 250 and n =~ ~r/snack.*(?:pisell|lenticch)/u and
        t =~ ~r/^piselli.*lenticchie/u and f["fat"] < 10 ->
        [crackers: "snack di legumi"]

      f["unit"] == "g" and n =~ ~r/cr[eèé]me.*vinaigre balsamique/u and
        t =~ ~r/vinaigre de vin/u and t =~ ~r/amidon|gomme xanthane/u ->
        [glaze: "crema di balsamico"]

      polyol_candy?(f) ->
        [candy: "caramelle senza zucchero"]

      f["unit"] == "g" and f["kcal"] < 160 and
        n =~ ~r/\bsugo.*basilico\b/u and t =~ ~r/^polpa di pomodoro/u and
        t =~ ~r/concentrato di pomodoro/u and t =~ ~r/cipolla/u and
        t =~ ~r/olio/u and t =~ ~r/basilico/u ->
        [ready_sauce: "sugo al basilico"]

      f["unit"] == "g" and f["kcal"] >= 300 and f["kcal"] <= 410 and
        n =~ ~r/\briso integrale\b/u and t =~ ~r/^riso ribe semigreggio/u ->
        [slow_grain: "riso integrale"]

      f["unit"] == "g" and f["kcal"] >= 260 and f["kcal"] <= 410 and
        n =~ ~r/\bzuppa di bulgur e quinoa\b/u and t =~ ~r/^grano duro spezzato.*quinoa/u ->
        [dry_grain: "bulgur e quinoa"]

      f["unit"] == "g" and f["kcal"] < 100 and
        n =~ ~r/\bminestrone\b/u and t =~ ~r/^acqua/u and
        t =~ ~r/fagioli cannellini/u and t =~ ~r/seitan/u and t =~ ~r/carote|broccoli/u ->
        [soup_mix: "minestra di verdure con legumi e seitan"]

      f["unit"] == "g" and f["kcal"] < 120 and
        n =~ ~r/\bmix di cereali\b/u and "en:vegetable-soups" in tags and
        t =~ ~r/^acqua/u and t =~ ~r/lenticchie/u ->
        [ready_soup: "zuppa di cereali e legumi"]

      f["unit"] == "g" and f["kcal"] < 150 and "en:frozen-foods" in tags and
        n =~ ~r/\bcereali\b/u and t =~ ~r/cooked barley/u and t =~ ~r/cooked spelt wheat/u ->
        [frozen_vegetable: "verdure miste con cereali da cuocere"]

      Dispensa.MenuPanel.plant_milk?(f, tags) and
          n <> " " <> t =~ ~r/\b(?:cacao|kakao|schoko|chocolate|cioccolato)\b/u ->
        [choc_drink: "bevanda vegetale al cacao"]

      f["unit"] == "g" and f["kcal"] >= 250 and n =~ ~r/\bsemola per pizza\b/u and
        t =~ ~r/^semola (?:integrale |rimacinata )?di grano duro/u and
          not (n =~ ~r/\b(?:pasta|penn\w*|spaghett\w*|fusill\w*|gnocchi|lasagn\w*)\b/u) ->
        [flour: "farina di semola"]

      f["unit"] == "g" and f["kcal"] >= 260 and
        n =~ ~r/\b(?:puntalette|puntine|semi di melone|seme di melone)\b/u and
          t =~ ~r/^semola (?:integrale )?di grano duro/u ->
        [small_pasta: "pastina"]

      f["weight_basis"] == "as_sold" and f["kcal"] >= 100 and
        n =~ ~r/\bconcentrato per (?:la )?(?:preparazione di )?(?:bevand[ae]|bibit[ae])/u and
        t =~ ~r/^(?:zucchero|acqua)\b/u and t =~ ~r/acido citrico|acidificante/u ->
        [soluble: "concentrato per bibita"]

      f["weight_basis"] == "as_sold" and f["unit"] == "g" and f["kcal"] < 190 and
        t =~ ~r/^(?:acqua[, ]+)?(?:ceci|fagiol\w*|lenticchi\w*)\b/u and t =~ ~r/olio|oil/u ->
        cond do
          t =~ ~r/\bceci\b/u -> [stewed_legume: "ceci pronti"]
          t =~ ~r/\blenticchi\w*\b/u -> [stewed_legume: "lenticchie pronte"]
          true -> [stewed_legume: "fagioli pronti"]
        end

      found = named(f, n, t) ->
        found

      n =~
          ~r/\b(?:chewing gum|gomme? da masticare|gomma da masticare|bubble gum|spearmint|brucia grassi|lassativ\w*|integratore)\b/ ->
        []

      cocoa_butter?(f, n) ->
        []

      f["unit"] == "g" and
        (f["retail_category"] || "") =~ ~r/^Surgelati e gelati\s*\| Verdure\s*\| Patate$/iu and
        t =~ ~r/^patate\b/ and f["kcal"] < 250 ->
        [oven_potatoes: "patate da forno"]

      f["unit"] in ["g", "ml"] and n =~ ~r/\b(?:topping|guarnizione|decorazione)\b/ and
        n =~ ~r/caramell|cioccol|frutt/ and t =~ ~r/^(?:zucchero|sciroppo di glucosio)/ ->
        [syrup: "topping dolce"]

      f["unit"] == "g" and f["fat"] >= 25 and
        n =~
          ~r/\b(?:burro\s+(?:di\s+|d\s+)?(?:arachid\w*|pistacch\w*|mandorl\w*|nocciol\w*|anacard\w*)|(?:peanut|hazelnut|pistachio|almond|cashew)\s+butter)\b/u and
          not (n =~ ~r/balls|bites|cups|cookies|biscott|barrett|bar\b|filled|ripien|farcit/) ->
        if(n =~ ~r/arachid|peanut/,
          do: [peanut: "crema di arachidi"],
          else: [nut_spread: "crema di frutta a guscio"]
        )

      f["unit"] == "g" and n =~ ~r/\b(?:gallett[ae]|galettes?)\b/u and
        n =~ ~r/chocolat|cioccolat/ and t =~ ~r/mais|maïs|riz|riso/ and
          t =~ ~r/chocolat|cioccolat|cacao/ ->
        [choc_cakes: "gallette al cioccolato"]

      f["unit"] == "g" and n =~ ~r/\bfetta alla frutta\b/ and
          t =~ ~r/^(?:pâte de dattes|pasta di datteri)/ ->
        [bar: "barretta di frutta e frutta secca"]

      f["unit"] == "g" and
        (f["retail_category"] || "") =~ ~r/caramelle e chewing gum/iu and
        t =~ ~r/^(?:zucchero|sciroppo di glucosio)/ and f["kcal"] >= 120 ->
        [candy: "caramelle"]

      f["unit"] == "g" and
        (f["retail_category"] || "") =~ ~r/\| Farina \| Farina bianca/iu and
        t =~ ~r/^farina di (?:grano|frumento)/ and
          not (t =~ ~r/lievito|zucchero|olio|grassi/) ->
        [flour: "farina di frumento"]

      f["unit"] == "g" and
        (f["retail_category"] || "") =~ ~r/\| Olive$/iu and t =~ ~r/^olive/ ->
        if(n =~ ~r/\bin olio\b/ and t =~ ~r/olio/,
          do: [savory_spread: "olive sott’olio"],
          else: [olives: "olive"]
        )

      f["unit"] == "g" and n =~ ~r/crema di funghi|crostino ai funghi/ and
          t =~ ~r/^funghi/ ->
        [savory_spread: "crema di funghi"]

      f["unit"] == "g" and n =~ ~r/porcini.*(?:sott.?olio|in olio)/ and
          t =~ ~r/^funghi porcini/ ->
        [savory_spread: "funghi conservati sott’olio"]

      f["unit"] == "g" and n =~ ~r/prugn[ae].*denocciolat/ and
        t =~ ~r/prugn/ and f["kcal"] >= 170 ->
        [dried_fruit: "prugne secche"]

      f["unit"] == "ml" and n =~ ~r/\b(?:bevanda|bibita)\b.*\bsenza alcol\b/ and
        t =~ ~r/^acqua/ and t =~ ~r/succo di / and f["kcal"] < 100 ->
        [beverage: "bibita analcolica"]

      f["unit"] == "g" and f["fat"] >= 95 and
        n =~ ~r/gocce di tartufo|olio.*(?:al tartufo|aromatizzato)/ and
          t =~ ~r/^olio/ ->
        [cold_oil: "olio aromatizzato"]

      f["unit"] == "g" and f["weight_basis"] == "as_sold" and f["kcal"] < 120 and
        n =~ ~r/(?:macedonia|ananas|pesche).*sciroppo|macedonia di frutta/u and
        t =~ ~r/frutta|ananas|pesche/u and t =~ ~r/acqua/u and t =~ ~r/zucchero|sciroppo/u ->
        [fruit: "frutta allo sciroppo"]

      f["unit"] == "ml" and f["kcal"] <= 65 and n =~ ~r/\b0[.,]0(?:%|\b)/u and
        t =~ ~r/^acqua/u and t =~ ~r/malto d.orzo|malto di frumento/u and t =~ ~r/luppolo/u and
          not (t =~ ~r/alcool|alcol etilico|etanolo|taurina/u) ->
        [beverage: "birra dichiarata 0,0%"]

      f["unit"] == "ml" and f["kcal"] <= 65 and n =~ ~r/\b0(?:[.,]0)?%/u and
        n =~ ~r/bevanda frizzante/u and t =~ ~r/^mosto d.uva/u and
        t =~ ~r/acqua/u and not (t =~ ~r/alcol|alcool|etanolo|vino/u) ->
        [beverage: "bevanda d'uva analcolica"]

      Dispensa.MenuPanel.plain_fruit_puree?(f, n, t, tags) ->
        [puree: "frutta frullata"]

      frozen != [] ->
        frozen

      f["unit"] == "g" and frozen_name?(n) and not frozen_dessert?(n, tags) ->
        []

      f["unit"] == "g" and "en:ketchup" in tags and
        n =~ ~r/\bke[t]?chup\b/ and t =~ ~r/pomodor|tomat/ ->
        [ketchup: "ketchup"]

      f["unit"] == "g" and "en:dried-tomatoes" in tags and t =~ ~r/olio|oil|huile/ and
        n =~ ~r/pomodor|tomat/ and f["kcal"] >= 150 ->
        if(n =~ ~r/puree|purea|crema|pat[eè]|trito|pasta di/,
          do: [savory_spread: "crema di pomodori secchi"],
          else: [sundried_tomato: "pomodori secchi sott’olio"]
        )

      f["unit"] == "g" and "en:tomato-sauces" in tags and
        t =~ ~r/^(?:pomodor|tomat|polpa |passata |pelat)/ and
        not (n =~ ~r/zupp|pappa|succo|ripien|concentrat|ketchup/) and f["kcal"] <= 240 ->
        [sauce: "sugo di pomodoro"]

      f["unit"] == "g" and n =~ ~r/pisarei e fagioli/ and t =~ ~r/pisarei/ and f["kcal"] < 150 ->
        [ready_soup: "pisarei e fagioli"]

      f["unit"] == "g" and n =~ ~r/^(?:la )?(?:mini )?pinsa\b/ and
          not (n =~ ~r/farcit|con pomodor|preparato/) ->
        [pizza_base: "base per pinsa"]

      f["unit"] == "g" and n =~ ~r/^(?:pane )?guttiau\b/ and t =~ ~r/semol/ ->
        [crackers: "pane guttiau"]

      f["unit"] == "g" and n =~ ~r/^cereales?\b/ and t =~ ~r/frumento.*riso.*avena/ ->
        [cereal: "cereali da colazione"]

      f["unit"] == "ml" and "en:vegetable-oils" in tags and t =~ ~r/^olio di semi/ and
          f["fat"] >= 85 ->
        [oil: "olio di semi"]

      f["unit"] == "g" and n =~ ~r/^cipoll[ae] (?:ross[ae] )?caramellat[ae]\b/ ->
        [dip: "cipolla caramellata"]

      f["unit"] == "g" and
        n =~ ~r/\b(?:semola rimacinata di grano duro|farina (?:tipo ["“]?0{1,2}\b|w ?\d{3}\b))/u and
        not (n =~
                 ~r/\b(?:con|pasta|pane|filone|focaccia|pizza|biscott\w*|preparato|lievit\w*)\b/) and
          f["kcal"] >= 250 ->
        [flour: "farina di grano"]

      f["unit"] == "g" and
          ("en:frozen-potato-fries" in tags or
             (n =~ ~r/^patate a spicchi/ and t =~ ~r/in forno/)) ->
        [oven_potatoes: "patate da forno"]

      f["unit"] == "g" and "en:vegan minced meat" in tags and t =~ ~r/sojaprotein/ ->
        [plant_mince: "macinato vegetale"]

      f["unit_inferred"] == true and f["unit"] == "g" and f["kcal"] < 100 and
        n =~ ~r/^(?:bio |100% )?(?:nettare |succo (?:di |e polpa ))/ and
          not (n =~ ~r/(?:limone|lime|concentrato|sciroppo|da diluire|agave|acero)/) ->
        [fruit_juice: "succo di frutta"]

      n =~ ~r/^infuso|^tisana/ and k == "brew" ->
        [infusion: "infuso"]

      n =~ ~r/^sorbetto|il sorbetto/ ->
        [ice_cream: "sorbetto"]

      f["unit"] == "g" and "en:chocolate-cereals" in tags and t =~ ~r/cacao|chocol/ ->
        [cereal: "cereali al cacao"]

      f["unit"] == "g" and n =~ ~r/biscuits ap[eé]ritifs?\b/u and t =~ ~r/\bsel\b/ ->
        [crackers: "salatini"]

      f["unit"] == "g" and n =~ ~r/^pumpkin cream/ and t =~ ~r/^pumpkin.*oil/ ->
        [savory_spread: "crema di zucca"]

      n =~ ~r/^taco shells?\b/ and f["unit"] == "g" and
        t =~ ~r/mais|corn/ and is_integer(f["piece_count"]) and Packs.piece(f) != nil ->
        [taco_shell: "gusci di mais"]

      n =~ ~r/^taco shells?\b/ ->
        []

      f["unit"] == "g" and
        n =~ ~r/preparazione (?:biologica )?a(?:i|lle) (?:mirtilli|fragole|pesche|albicocche)/ and
        t =~ ~r/pectina/ and not (t =~ ~r/fermenti|soia|yogurt/) ->
        [jam: "preparazione di frutta"]

      n =~ ~r/^formelle di frumento/ and t =~ ~r/frumento/ ->
        [cereal: "formelle integrali"]

      n =~ ~r/soffiat.*\bceci\b/ and t =~ ~r/sale/ ->
        [chips: "snack di ceci"]

      n =~ ~r/^drink avena$/ and f["unit"] == "ml" and t =~ ~r/avena/ ->
        [drink: "avena"]

      n =~ ~r/^(?:pasta )?ditalini\b/ and t =~ ~r/semola/ and f["kcal"] >= 300 ->
        [small_pasta: "ditalini"]

      f["unit"] == "g" and n =~ ~r/\bfrittata\b/u and
        t =~ ~r/^farina di ceci\*?\s*[5-9]\d\s*%/u and
        t =~ ~r/amido di mais/u and t =~ ~r/agenti lievitanti/u and
        f["kcal"] >= 280 and f["protein"] >= 10 ->
        [frittata_mix: "preparato per frittata di ceci"]

      f["unit"] == "g" and n =~ ~r/\bvaniglia\b/u and
          t =~
            ~r/^(?:vaniglia (?:bourbon )?(?:in polvere|macinata)|bourbon.vanille.?\s*gemahlen)/u ->
        [vanilla: "vaniglia macinata"]

      f["unit"] == "g" and n =~ ~r/\b(?:polvere aromatizzante|pasta con estratto)\b.*vaniglia/u and
          t =~ ~r/^zucchero, estratto di (?:bacca di )?vaniglia\b/u ->
        [vanilla: "aroma alla vaniglia"]

      f["unit"] == "g" and n =~ ~r/^vanill(?:in|e)zucker\b/u and
          t =~ ~r/^zucchero, arom[ia]\b/u ->
        [vanilla: "zucchero vanigliato"]

      pure_erythritol?(f) ->
        [erythritol: "eritritolo"]

      f["unit"] == "g" and n =~ ~r/\b(?:lasagn[ae]s?|cannelloni)\b/u ->
        sheets(n, t, tags, f)

      f["unit"] == "g" and n =~ ~r/^(?:zucca\b|pumpkin\b|butternut squash)/ and f["kcal"] < 160 and
        t =~ ~r/^(?:zucca|pumpkin|potimarron|butternut)/ and
          not (n =~ ~r/semi|snack|tortin|zuppa|mix|vellutat|ripien|farina/) ->
        if n =~ ~r/grigliat|al forno|arrost|cotta/ or t =~ ~r/grigliat|cotta/,
          do: [roasted_squash: "zucca già cotta"],
          else: [squash: "zucca da cuocere"]

      f["unit"] == "g" and n =~ ~r/^udon( noodle[s]?| vegani)?$/ and f["kcal"] < 260 and
          (t =~ ~r/farin/ or confirmed?(f)) ->
        [udon: "udon freschi"]

      f["unit"] == "g" and
        n =~ ~r/^(?:aivar|ajvar|roasted ajvar|green olive tapenade|babaganoush)/ and
          t =~ ~r/peperon|paprika|melanzan|olive|aubergin/ ->
        [savory_spread: "crema di verdure"]

      f["unit"] == "g" and n =~ ~r/^crema.*balsamico/ and t =~ ~r/aceto/ ->
        [glaze: "crema di balsamico"]

      f["unit"] == "g" and n =~ ~r/^cannella/ and not (n =~ ~r/stecc/) and
          (t =~ ~r/^cannella/ or confirmed?(f)) ->
        [cinnamon: "cannella"]

      f["unit"] == "g" and
        n =~
          ~r/^(?:timo\b|peperoncino (?:cayenna|frantumato|italiano)|italpepe curcuma|curry indiano|prezzemolo\b)/ and
          t =~ ~r/peperoncino|prezzemolo|timo|curcuma|curry/ ->
        [spice: "aromi per legumi"]

      f["unit"] == "g" and
        n =~ ~r/^(dadi (?:(?:da|per) brodo )?vegetal|brodo vegetale|vegetalbrodo)/ and
        t =~ ~r/sale/ and f["kcal"] > 80 ->
        [stock_cube: "brodo vegetale concentrato"]

      f["unit"] == "g" and n =~ ~r/^crema (?:di verdure con zucca|con zucca e carote)/ and
        t =~ ~r/zucca/ and f["kcal"] < 95 and f["pack"] >= 250 and is_number(f["pack"]) ->
        [ready_soup: "crema di zucca"]

      n =~ ~r/^gondino\b|grattugiat[oa].*vegetal|grattugiabile.*veg|alternativa.*parmigian/ ->
        [grated: "grattugiato vegetale"]

      n =~ ~r/^(?:uovo plant based|preparato .*alternativ.*uov|alternativa.*uov)/ and
        t =~ ~r/farina di lenticchia/ and f["unit"] == "g" ->
        [egg_mix: "preparato per uova vegetali"]

      n =~ ~r/^(?:questo non è latte|bevanda avena al gusto latte|lait d.avoine)/ and
        f["unit"] == "ml" and t =~ ~r/avena|avoine|oat/ ->
        [drink: "avena"]

      n =~ ~r/^(?:affettat[oi]|fette di veg|i gustosissimi al|prosciutto vegan|veg.fette)/ and
          t =~ ~r/glutine|soia|pisell|frumento|legumi/ ->
        [sandwich_slice: "affettato vegetale"]

      n =~
        ~r/^(?:salsicc|wurstel|würstel|bastoncini di pollo vegan|plant based like chicken|chicken.free)/ and
          t =~ ~r/glutine|soia|pisell|frumento|legumi/ ->
        [patty: "secondo vegetale"]

      n =~
        ~r/^(?:mozza ?risella|veggarella|filante|gusto mozzarella|fettine filanti|sottilette veg)/ and
          f["unit"] == "g" ->
        [melting_slice: "filante vegetale"]

      (n =~ ~r/\bcrema vegetale di (?:pisell\w*|soia|mandorl\w*)\b/u and
         t =~ ~r/proteine di (?:pisell|soia)|mandorl/u and f["kcal"] < 300) or
          n =~
            ~r/^(?:freshicotta|stracchetto|panetto vegano alla greca|cremoso vegetale|spalmabile vegetale)/ ->
        [soft_cheese: "crema vegetale salata"]

      n =~ ~r/macinato (?:vegan|vegetal)|vegan mince|ground meat substitute/ and f["kcal"] < 280 ->
        [plant_mince: "macinato vegetale"]

      n =~
          ~r/\b(?:panettone|pandoro|pandolce|dolce (?:di )?(?:natale|pasqua)|vegan d oro|easter cake|colomba (?:veg|al)|lievitato (?:di |del )?natale)\b/ ->
        [pastry: "dolce lievitato"]

      n =~ ~r/^margarina/ and f["unit"] == "g" ->
        [margarine: "margarina vegetale"]

      n =~ ~r/^miso\b/ and f["unit"] == "g" and not (n =~ ~r/zupp|soup|istant/) ->
        [miso: "miso"]

      f["requires_cooking"] == true and n =~ ~r/^strudel/ ->
        [bake_sweet: "strudel"]

      f["unit"] == "ml" ->
        case liquid(n, t, tags, k, f["kcal"]) do
          [] -> Dispensa.MenuEvidence.classify(f, n, t, tags)
          roles -> roles
        end

      f["unit"] != "g" ->
        []

      String.ends_with?(f["nutrition_source"] || "", "/007120") and n =~ ~r/^mel[ae]/ ->
        [fruit: "mela"]

      String.ends_with?(f["nutrition_source"] || "", "/006610") and n =~ ~r/^pomodor/ ->
        [tomato: "pomodoro"]

      k == "salt" ->
        [salt: "sale"]

      k == "soluble" ->
        [soluble: "bevanda solubile"]

      k == "jam" ->
        [jam: "confettura"]

      n =~ ~r/polpa.*pomodor/ ->
        [sauce: "pomodoro"]

      n =~ ~r/datterino|pomodorino|pomodori freschi/ and k == "fruit" ->
        [tomato: "pomodoro"]

      n =~ ~r/^limon[ei]/ and k == "fruit" ->
        []

      n =~ ~r/^(polpa di pomodoro|passata|pelati)/ ->
        [sauce: "pomodoro"]

      k == "fruit" and n =~ ~r/frullato/ ->
        [puree: "frutta frullata"]

      k == "fruit" and f["kcal"] < 120 ->
        [fruit: n]

      k == "nut" and n =~ ~r/^farina/ ->
        [meal: "farina per dolci"]

      k == "nut" and n =~ ~r/salat|sale/ ->
        [savory_nuts: "frutta secca salata"]

      k == "nut" ->
        [nuts: "frutta a guscio"]

      k == "spice" and not (n =~ ~r/zafferano|vanigli|cannella|noce moscata|chiodi/) ->
        [spice: n]

      true ->
        case solid(n, t, tags, f["kcal"]) do
          [] ->
            case Dispensa.MenuEvidence.classify(f, n, t, tags) do
              [] -> fallback(n, t, tags, f["kcal"])
              roles -> roles
            end

          roles ->
            roles
        end
    end
  end

  # A regional name can describe sheets too. Check the actual recipe
  # before distinguishing the dry weight from the weight of fresh pasta.
  defp sheets(n, t, tags, f) do
    pasta =
      t =~ ~r/semol|semoul|grano duro|farina di (?:mais|riso)|durum wheat/ or
        (t == "" and confirmed?(f) and
           (n == "lasagne" or "en:dry-pastas" in tags or "en:lasagna-sheets" in tags))

    cond do
      not pasta or
          n <> " " <> t =~
            ~r/rag[uùú]|pront|ripien|besciam|b[eé]chamel|pomodor|spinac|sugo|salsa|tofu|veggie|surgel|olio/ ->
        []

      "en:prepared-lasagne" in tags or "en:ready-made-meals" in tags ->
        []

      n =~ ~r/cannelloni/ and f["kcal"] >= 300 ->
        [cannelloni: "cannelloni secchi"]

      n =~ ~r/cannelloni/ ->
        []

      "en:fresh-pasta" in tags or n =~ ~r/fresc/ ->
        [fresh_lasagne: "sfoglia fresca"]

      f["kcal"] >= 300 and f["kcal"] <= 410 ->
        [lasagne: "sfoglia secca"]

      true ->
        []
    end
  end

  defp frozen_name?(n), do: n =~ ~r/\b(?:surgelat\w*|congelat\w*|frozen)\b/

  defp frozen?(n, tags),
    do: frozen_name?(n) or "en:frozen-foods" in tags or "en:frozen grilled vegetables" in tags

  defp frozen_dessert?(n, tags),
    do:
      n =~ ~r/\b(?:gelat[oi]|sorbett[oi]|ghiacciol[oi]|granita|ice cream|helado)\b/ or
        Enum.any?(~w(en:ice-creams en:sorbets en:ice-pops en:frozen-desserts), &(&1 in tags))

  # A frozen product must be classified by the food and its preparation.
  # The storage temperature alone cannot establish an edible serving.
  defp frozen_form(n, t, e, tags) do
    identified = Savoury.frozen(n, t, e, tags)

    cond do
      identified != [] ->
        identified

      e < 180 and "en:frozen grilled vegetables" in tags and
          t =~ ~r/^ortaggi grigliati/u ->
        [frozen_vegetable: "verdure miste grigliate"]

      e < 180 and
          (n =~ ~r/minestron|zupp[ae]|passato di verdure|vellutata/ or
             ("en:soups" in tags and t =~ ~r/verdure|ortaggi|patat|legumi/ and t =~ ~r/acqua/)) ->
        [soup_mix: "minestra da cuocere"]

      e < 320 and n =~ ~r/\b(?:pennett\w*|pasta|lasagn\w*|gnocchi)\b/u and
        t =~ ~r/pasta.*cotta|besciamella|salsa.*pomodor/u and
          t =~ ~r/salsa|rag[uù]|besciamella|pomodor/u ->
        [oven_meal: "pasta pronta da scaldare"]

      e < 320 and n =~ ~r/\bmarinara\b/u and t =~ ~r/impasto|farina/u and t =~ ~r/pomodor/u ->
        [oven_meal: "pizza marinara"]

      n =~ ~r/\b(?:patatine|rösti|rosti)\b/ and t =~ ~r/^patate/ and e < 250 ->
        [oven_potatoes: "patate da forno"]

      n =~
          ~r/\b(?:patate|patatine|potatoes)\b.*(?:fritt|spicchi|forno|grigliat|rustiche|rosmarino)|\b(?:french fries|potato fries|crinkle fries)\b|crocc?h?ette di patate|forno (?:chips|country)/ ->
        [oven_potatoes: "patate da forno"]

      e < 320 and n =~ ~r/\banelli di cipolla\b/u and
        t =~ ~r/^cipoll/u and t =~ ~r/pangrattato/u ->
        [breaded_vegetable: "anelli di cipolla panati"]

      n =~ ~r/pastell[ae]|tempura|impanat|panat[aeio]|gran fritto/ and
        t =~ ~r/\A(?:ortaggi|verdure|cipolla|zucchin|melanzan|carot|broccol|cavolfior)/ and
          e < 320 ->
        [breaded_vegetable: "verdure pastellate"]

      n =~ ~r/\bgyoza\b/ and t =~ ~r/farina|flour|gyoza/ and e < 300 ->
        [steamed_dumplings: "gyoza di verdure"]

      n =~ ~r/involtin[oi] primavera/ and e < 340 ->
        [spring_rolls: "involtini primavera"]

      n =~ ~r/farinata|torta di ceci/ and e < 340 ->
        [oven_meal: "farinata di ceci"]

      n =~ ~r/soffritto|scalogno tritato|cipoll[ae] (?:tritat[ae]|a cubetti)/ ->
        [soffritto: "soffritto"]

      n =~ ~r/(?:aglio|basilico) tritat|prezzemolo|erbe aromatiche/ ->
        [spice: "aromi da cuocere"]

      e < 120 and n =~ ~r/\bmango\b/u and "en:frozen-fruits" in tags and
          t =~ ~r/^(?:100\s*%\s*)?mango\.?$/u ->
        [stew_fruit: "mango"]

      e < 120 and n =~ ~r/\bciliegie\b/u and "en:frozen-foods" in tags and
          t =~ ~r/^ciliegie nere\s*100\s*%\.?$/u ->
        [stew_fruit: "ciliegie"]

      e < 120 and
          (("en:frozen-blueberries" in tags and
              t =~ ~r/^(?:100\s*%\s*)?(?:arándanos|blueberries|heidelbeeren|mirtilli)\.?$/u) or
             ("en:frozen-strawberries" in tags and
                t =~ ~r/^(?:100\s*%\s*)?(?:fraises|strawberries|erdbeeren|fragole)\.?$/u) or
             ("en:frozen-raspberries" in tags and
                t =~ ~r/^(?:100\s*%\s*)?(?:framboises|raspberries|himbeeren|lamponi)\.?$/u)) ->
        [stew_fruit: "frutti di bosco da cuocere"]

      n =~ ~r/frutt[ai](?: di)? bosco|mirtilli|lamponi|fragole|snack di frutta/ and e < 120 ->
        [stew_fruit: "frutti di bosco da cuocere"]

      n =~ ~r/funghi|champignon|porcini/ and e < 145 and
          (t =~ ~r/^\s*(?:funghi|champignon|porcini)/ or
             not (n =~ ~r/verdure|ortaggi|contorno|campestre|carot|fagiol/)) ->
        [frozen_mushrooms: "funghi da cuocere"]

      n =~ ~r/\bspinaci\b/ and e < 100 and not (n =~ ~r/tortin|panat|ripien|pastell/) ->
        [frozen_spinach: "spinaci da cuocere"]

      n =~
        ~r/(?:burg(?:er|e\b)|polpett|tortin|veggie stick|medaglion|cordon bleu|salsicce|bastoncini vegetali)/ and
        (t =~ ~r/ceci|legum|soia|verdure|carot|broccol|zucca|pisell|fiocchi di riso/ or
           (t == "" and n =~ ~r/vegetal/)) and e < 310 ->
        [patty: "secondo vegetale da cuocere"]

      n =~
        ~r/verdure|ortaggi|cavolfior|broccol|carot|fagiol|\bfave\b|zucca|pisell|borlott|edamame|zucchin|melanzan|friariell|bietol|biet[ae]|cicoria|contorno|caponata|ratatouille|campagnol|grigliat|verduri|mediterraneo|patate e carciofi|fior di rosette/ and
        e < 240 and
          not (n =~ ~r/pizza|pasta|farinat|ripien|croccant|pastell|panat|tempura|involtino/) ->
        if(n =~ ~r/grigliat|condit|gusto ricco|in padella|caponat|ratatouille/,
          do: [frozen_vegetable: "verdure miste grigliate"],
          else: [frozen_vegetable: "verdure da cuocere"]
        )

      true ->
        []
    end
  end

  # Disambiguate names that also describe unrelated products. Keep this
  # after the fallback so ambiguous cards cannot sneak back through a tag.
  # Foods that only the recipes of the cookbook ask for, and a few plain ones
  # that the rules below would miss or take for another.
  defp named(f, n, t) do
    cond do
      n =~ ~r/\bda montare\b/ ->
        [recipe_only: "panna da montare"]

      f["unit"] == "g" and n =~ ~r/\brice paper\b|carta di riso/ ->
        [recipe_only: "carta di riso"]

      n =~ ~r/\bmaple syrup\b/ and not (n =~ ~r/agave|flavou?r/) ->
        [syrup: "sciroppo"]

      n =~ ~r/^(?:yosoi bianco cremoso|bifidus bianco|soia bianco dolce)$/ and t =~ ~r/soia/ ->
        [yogurt: "soia fermentata bianca"]

      true ->
        nil
    end
  end

  defp check_format([], _, _, _), do: []

  defp check_format([{role, _} | _] = roles, n, t, e) do
    cond do
      role in [:coffee, :infusion] and n =~ ~r/tisana|infuso/ ->
        [infusion: "infuso"]

      role in [:drink, :fruit_juice, :beverage] and t =~ ~r/sauce soja|salsa di soia/ ->
        [soy_sauce: "salsa di soia"]

      role in [:drink, :fruit_juice, :beverage] and (e > 160 or n =~ ~r/estratto di .*aroma/) ->
        []

      role == :drink and n =~ ~r/acqua di cocco/ ->
        [beverage: "acqua di cocco"]

      role == :patty and n =~ ~r/crusca/ ->
        [cereal: "bastoncini di crusca"]

      role == :patty and n =~ ~r/spinacino/ ->
        []

      role == :stock_cube and n =~ ~r/dadolata/ ->
        if(t =~ ~r/pomodor/, do: [sauce: "pomodoro a cubetti"], else: [])

      role == :oven_potatoes and n =~ ~r/chicche/ and t =~ ~r/purea di patate/ ->
        [gnocchi: "gnocchi"]

      role == :chips and n =~ ~r/kokos|coconut|cocco/ ->
        [coconut: "cocco in scaglie"]

      role == :bread and n =~ ~r/^crema/ ->
        [sweet_spread: "crema dolce"]

      role == :bread and (e < 100 or t =~ ~r/rooibos|camomilla/) ->
        []

      role == :pasta and n =~ ~r/^pasta.*(?:nocciola|pistacchio|mandorle)/ and e > 500 ->
        [sweet_spread: "crema di frutta a guscio"]

      role == :pasta and n =~ ~r/palmine|fior di fette/ ->
        []

      role == :candy and n =~ ~r/clementine/ ->
        [fruit: "clementine"]

      role == :candy and n =~ ~r/avena caramellata/ ->
        [cereal: "avena croccante"]

      role == :flour and n =~ ~r/carote|carrube|banana|chufa/ ->
        []

      role == :cook_veg and n =~ ~r/sugo/ ->
        [sauce: "sugo di verdure"]

      role == :cook_veg and n =~ ~r/quadratoni|involtini|tofu|tortini|mini burge|^crema/ ->
        []

      role == :sweet_spread and t =~ ~r/^ceci cotti/ ->
        [savory_spread: "crema di ceci"]

      role == :sweet_spread and t =~ ~r/^ortaggi/ ->
        []

      role == :sweet_spread and n =~ ~r/^crema di cocco/ and e < 300 ->
        [cooking_cream: "crema di cocco"]

      role == :sweet_spread and n =~ ~r/cannolo/ ->
        [pastry: "dolce"]

      role == :trail_mix and n =~ ~r/\b(?:aperitivo|salat\w*)\b/u and
        t =~ ~r/arachid|mandorl|nocciol|anacard/u and t =~ ~r/\bsale(?:\b|\d)/u and
          not (t =~ ~r/mirtill|uvetta|datter|cioccol|cacao/u) ->
        [savory_nuts: "frutta secca salata"]

      role == :dry_grain and n =~ ~r/crusca|del mattino|cereali frutta/ ->
        [cereal: "cereali"]

      role == :dry_grain and
          n =~ ~r/farina|soffiett|sofiett|soffion|fior di riso|quadrette|hamburgotto|panchicco/ ->
        []

      role == :dry_beans and n =~ ~r/tubetti|laccetti/ ->
        [pasta: "pasta di legumi"]

      role == :dry_beans and n =~ ~r/triangle|bolle di/ ->
        [chips: "snack di legumi"]

      role == :dry_beans and n =~ ~r/farina.*ceci/ ->
        [flour: "farina di ceci"]

      role == :dry_beans and n =~ ~r/medaglion|marziani|tortine|specialit/ ->
        []

      role == :dry_beans and n =~ ~r/cereali|grano|farro|quinoa/ ->
        if(t =~ ~r/precott|decortic/,
          do: [dry_soup: "cereali e legumi"],
          else: [soak_soup: "cereali e legumi"]
        )

      true ->
        roles
    end
  end

  # Positive evidence for a chopped vegetable base, even without frozen tags.
  defp vegetable_mix?(panel) do
    panel
    |> ArchiveRecovery.without_traces()
    |> String.replace(~r/^ingredienti\s*:\s*/u, "")
    |> String.replace(~r/(?:ortaggi )?in proporzion[ei] variabil[ei]/u, "")
    |> String.replace(
      ~r/\b(?:carot[ae]|cipoll[ae]|sedano|porro|pomodor[oi]|aglio|prezzemolo)\b/u,
      ""
    )
    |> String.match?(~r/^[\s.,:;*()%0-9]*$/u)
  end

  defp liquid(n, t, tags, k, e) do
    cond do
      n =~ ~r/ketchup|ketch up/ ->
        [ketchup: "ketchup"]

      n =~ ~r/sciropp|syrup/ and n =~ ~r/agave|acero|maple|datter/ ->
        [syrup: "sciroppo"]

      n =~ ~r/sciropp|syrup|da diluire|energy drink|integratore|sport drink/ ->
        []

      n =~ ~r/condimento/ and n =~ ~r/olio|aceto|mela/ ->
        [cold_oil: "condimento a crudo"]

      n =~ ~r/^oli\b|^olio|olive oil/ and e > 650 ->
        oil(n)

      n =~ ~r/granita|ghiacciol/ ->
        [ice_cream: "granita"]

      n =~ ~r/\bbrodo\b/u and t =~ ~r/^acqua\b/u and t =~ ~r/cipolla|sedano|carota/u and
        e < 30 and not (n =~ ~r/concentrato|granulare/u) ->
        [broth: "brodo vegetale"]

      n =~ ~r/\bbrodo\b/u and n =~ ~r/concentrato|granulare/u ->
        []

      n =~ ~r/^brodo (?:pronto|vegetale)|brodo (?:di verdur|vegetale)/ ->
        [broth: "brodo vegetale"]

      n =~ ~r/passato.*verdur/ ->
        [ready_soup: "passato di verdure"]

      n =~ ~r/vinaigre|vinegar/ ->
        [vinegar: "aceto"]

      n =~ ~r/ma[yi]o/ ->
        [mayo: "maionese vegetale"]

      n =~ ~r/jus de citron/ ->
        [lemon: "succo di limone"]

      n =~ ~r/maple syrup/ ->
        [syrup: "sciroppo d’acero"]

      n =~
          ~r/^(?:bevanda di castagna|bebida de quinoa|quinoa drink|coco bebida vegetal)|soja sucr|cocodrink/ ->
        [drink: plant(n)]

      n =~ ~r/^(?:orange|multifruit|red orange)|frutti di bosco/ ->
        [fruit_juice: "succo di frutta"]

      n =~
        ~r/te[iì]nat|(?:tea|th[eèé]|té) (al |alla )?(?:limone|pesca)|santhè|bibita analcolica|aloe vera drink/ and
          k != "brew" ->
        [beverage: "bibita"]

      n =~ ~r/pomodor/ and e < 95 ->
        [sauce: "pomodoro"]

      n =~ ~r/teriyaki|sauce|salsa (?:bbq|barbecue)|sandwich spread/ ->
        [dip: "salsa"]

      n =~ ~r/salsa di pomodoro|passata|^pomodoro$/ ->
        [sauce: "pomodoro"]

      n =~ ~r/zuppa|vellutata/ ->
        [ready_soup: "zuppa"]

      n =~ ~r/iced tea|^t[eèé]|^th[eèé]\b|tè |bibita|aranciata|soda|limonata|kombucha/ and
          k != "brew" ->
        [beverage: "bibita"]

      k == "water" ->
        [water: "acqua minerale"]

      k == "brew" and n <> " " <> t =~ ~r/caff[eèé]|coffee|espresso|arabica|kaffee/ ->
        [coffee: "caffè"]

      k == "brew" ->
        [infusion: "infuso"]

      e > 650 and n =~ ~r/olio|extra ?vergine|oil|huile|oliv|frigg/ ->
        oil(n)

      n =~ ~r/aceto|vinegar|balsamic/ ->
        [vinegar: "aceto"]

      n =~ ~r/salsa di soia|shoyu|tamari|soy sauce/ ->
        [soy_sauce: "salsa di soia"]

      n =~ ~r/concentrato da diluire/ ->
        []

      n =~ ~r/limone|lime/ and n =~ ~r/succo (di )?(limon|lime)/ ->
        [lemon: "succo di limone"]

      n =~ ~r/cucina|cooking|cuisine|besciamella|panna|crema di cocco/ or
          (n =~ ~r/cocco|coconut/ and e > 100) ->
        [cooking_cream: "crema vegetale"]

      n =~ ~r/\bgelat[io]\b|sorbett|ice cream/ ->
        [ice_cream: "gelato"]

      e > 160 ->
        []

      n =~
        ~r/cashew|amande|mandel|hafer|almendra|bevanda vegetale|coconut drink|so[iy]|avena|mandorl|riso|cocco|oat|almond|hazelnut|noisett|barista|nocciol|farro|cereal|latte|pistacchi/ or
          "en:plant-milks" in tags ->
        if n =~ ~r/cacao|ciocc|choco|caff/ do
          [choc_drink: "bevanda aromatizzata"]
        else
          [drink: plant(n, t)]
        end

      k == "fruit" or "en:juices-and-nectars" in tags or
        n =~
          ~r/\bace\b|albicocca|džus|tropicale|saft|melograno|pêche|agrumi|arance|pêche|pomme|coconut water/ or
          n =~
            ~r/succo|spremut|juice|zumo|nettare|frutta|arancia|pesca|mela|pera\b|mango|ananas|smoothie|centrifuga|frullato|mirtillo|estratto|carota|pompelmo/ ->
        [fruit_juice: "succo di frutta"]

      e < 100 and
          (k in ["drink", "zero_drink"] or
             n =~
               ~r/cola|\btea\b|aranciata|soda|kombucha|tè |limonata|ginger|bibita|gassosa|chinotto|tonica/ or
             "en:soft-drinks" in tags) ->
        [beverage: "bibita"]

      e < 95 and t =~ ~r/^(acqua|water|eau|wasser).{0,30}(?:soia|soja|avena|mandorle|riso)/ ->
        [drink: plant(n, t)]

      true ->
        []
    end
  end

  # Prefer the stated base if the ingredients agree. A substring of the
  # brand or a secondary starch need not identify the drink.
  defp plant(name, panel) do
    Enum.find_value(
      [
        {"soia", ~r/\b(?:soia|soja|soya|soy)\b/u},
        {"avena", ~r/\b(?:avena|oat|hafer)\b/u},
        {"riso", ~r/\b(?:riso|rice)\b/u},
        {"mandorla", ~r/\b(?:mandorl[ae]|almonds?|mandel)\b/u},
        {"cocco", ~r/\b(?:cocco|coconut)\b/u}
      ],
      fn {base, pattern} -> if name =~ pattern and panel =~ pattern, do: base end
    ) || plant(name <> " " <> panel)
  end

  defp plant(text) do
    cond do
      text =~ ~r/so[iyj]/ -> "soia"
      text =~ ~r/avena|oat|hafer/ -> "avena"
      text =~ ~r/riso|rice/ -> "riso"
      text =~ ~r/mandorl|almond|mandel/ -> "mandorla"
      text =~ ~r/cocco|coconut/ -> "cocco"
      true -> "origine vegetale"
    end
  end

  defp oil(n) do
    if n =~ ~r/lino|canapa|zucca|noci|sesamo|arachide spremuto/,
      do: [cold_oil: "olio a crudo"],
      else: [oil: "olio"]
  end

  # Specific formats first. A bun is bread even when it says burger on the
  # front. Ingredients qualify a recognised format, never a free text search.
  defp solid(n, t, tags, e) do
    cond do
      n =~ ~r/^risveglio/ and t =~ ~r/avena|saraceno|semi di chia/ ->
        [porridge_mix: "preparato per porridge"]

      n =~ ~r/^(?:riccioli di crusca|oat flakes|instant oats|fiocchi d.avena)/ ->
        [cereal: "cereali"]

      n =~ ~r/^(?:insalatina|songino|radicchio|lattughino)/ and e < 40 and
          not (n =~ ~r/crema|sugo|grigliato|sott/) ->
        [salad: "insalata"]

      n =~ ~r/^(?:pop corn|popcorn)/ and t =~ ~r/(?:olio|oil|grasso)/ and
          not (n =~ ~r/microonde|da cuocere|dolc|caramell/) ->
        [chips: "popcorn salati"]

      n =~ ~r/^(?:basmati|riso.*parboiled)/ and e > 295 and not (t =~ ~r/olio|zucchero/) ->
        [dry_grain: "riso"]

      n =~ ~r/^(?:mix|misto).*topping.*(?:frutta|fragola|cocco)/ ->
        [coconut: "granella"]

      n =~ ~r/^(?:foglie di vite|involtini di vite).*riso/ ->
        [ready_meal: "involtini di riso"]

      n =~ ~r/^(?:mirtilli|lamponi|fragole|frutti di bosco).*liofilizz/ ->
        if n =~ ~r/polvere/,
          do: [fruit_powder: "frutta in polvere"],
          else: [crunchy_fruit: "frutta liofilizzata"]

      n =~
          ~r/pasta di tamarindo|pasta cacao|estratto di|per la pasta|sugo.*per pasta|^spaghettata/ ->
        []

      n =~ ~r/^super colazione/ ->
        [porridge_mix: "porridge"]

      n =~ ~r/^farina.*(?:carrub|lino|semi di canapa)/ ->
        [meal: "farina per dolci"]

      n =~ ~r/^(?:strudel|dolce).*mele/ and t =~ ~r/cottura|cuoc|forno/ ->
        [bake_sweet: "dolce di mele"]

      n =~ ~r/^(?:preparato|mix).*frittat/ ->
        [patty_mix: "preparato per frittata"]

      n =~ ~r/^(?:lievito (?:in scaglie|alimentare)|nutritional yeast)/ ->
        [yeast: "lievito alimentare"]

      n =~ ~r/madre|lievito di birra/ and not (n =~ ~r/pane|panin|grissin|cracker|piad|pizza/) ->
        []

      n =~ ~r/\bkonjac|shirataki/ and e < 65 ->
        [konjac: "konjac"]

      n =~ ~r/\b(?:ramen|instant noodle|pho\b)/ and e > 240 ->
        [noodle_soup: "noodles istantanei"]

      n =~ ~r/^(?:patate al vapore|patate precotte|patate novelle)/ ->
        [oven_potatoes: "patate da forno"]

      n =~ ~r/^(?:pur[eèé]\b|preparato per pur[eèé])/ and e > 225 and t =~ ~r/patat/ ->
        [mash: "purè"]

      n =~ ~r/^(?:piad[ai]|wrap).*(?:farina|lievito)/ and e < 450 ->
        [wrap: "piadina"]

      n =~ ~r/^pan(?:e | bauletto).*(?:farina|lievito)/ ->
        [bread: "pane"]

      n =~ ~r/^pasta.*(?:farina|semola)/ and e > 230 ->
        if(e < 300, do: [fresh_pasta: "pasta fresca"], else: [pasta: "pasta"])

      n =~ ~r/^pasta pronta per pizza/ ->
        [pizza_dough: "base per pizza"]

      n =~ ~r/^preparato.*cioccolata/ and t =~ ~r/cacao/ ->
        [hot_cocoa: "cioccolata calda"]

      n =~ ~r/^(?:fiocchi di segale|fiocchi.*(?:ceci|legumi))|fiocchi.*cereali/ ->
        [flakes: "fiocchi"]

      n =~ ~r/fiocchi di mais|fiocchi croccanti/ ->
        [cereal: "fiocchi croccanti"]

      n =~ ~r/(?:cocco.*(?:gratt|scagl)|fiocchi di cocco|fave di cacao|cacao in granella)/ ->
        [coconut: "granella"]

      n =~ ~r/^(?:frutta gratt|mela gratt|frullato .*frutta|mousse di mela)/ ->
        [puree: "frutta al cucchiaio"]

      n =~ ~r/^(?:ceci|piselli|soia|fave|legumi).*?(?:sna[c]?k|croccant|tostat)|^green pea snack/ and
          e >= 300 ->
        [crackers: "snack di legumi"]

      n =~ ~r/^(?:mais.*per pop ?corn|mais pop ?corn)|^pop ?corn$/ and e < 395 and
          not (t =~ ~r/zucchero|olio|sale|grasso/) ->
        [popping: "mais da popcorn"]

      n =~ ~r/^(?:panko|crumble salato)/ ->
        [crumbs: "pangrattato"]

      n =~ ~r/^farin[ae] (?:de bl|di grano)|^farina$|^farina per pizza|^farina tipo/ and
          not (n =~ ~r/lievit|preparato|miscela/) ->
        [flour: "farina"]

      n =~ ~r/^preparato (?:di |a base di )(?:albicocc|fragol|fichi|frutt)/ ->
        [jam: "confettura"]

      n =~ ~r/^(?:cacao.*(?:nero|amaro)|dark .*cacao)/ and e > 440 ->
        [chocolate: "cioccolato"]

      n =~ ~r/^(?:tramezzin|sandwich)/ ->
        []

      n =~ ~r/^(?:tortelli|raviol|raviorisell|tortellon)/ ->
        [filled_pasta: "pasta ripiena"]

      n =~ ~r/^(orzo|orzo bio|avena|mais pop ?corn|pop ?corn|mais per pop ?corn)$/ and
          "en:cereal-grains" not in tags ->
        []

      n =~
          ~r/fetta alla frutta|peanut butter balls|bisc[oò]ff|canestrelli|mattutini|krum[iì]|schoko.lebkuchen|panforte|dolce di natale/ ->
        [pastry: "dolce"]

      n =~ ~r/(?:chips|palline|pop ?corn|snack).*(?:mela|banana|cocco|cacao|dolci|caramell)/ and
          e > 200 ->
        [trail_mix: "snack dolce"]

      n =~ ~r/^(?:fetta alla frutta|barre bio crue|fruchtriegel|superfoodriegel)/ ->
        [bar: "barretta"]

      n =~ ~r/(?:pan ?pizza|pizzabrot|pizza base|pizza e focaccia|piada pizza|mignon gusto pizza)/ ->
        [pizza_base: "base per pizza"]

      n =~ ~r/^(?:pâte pour pizza|impasto.*pizza)|pasta per pizza|pizza dough/ ->
        [pizza_dough: "base per pizza"]

      n =~ ~r/^(?:salsa per pizza|salsa pizza)/ ->
        [sauce: "pomodoro"]

      n =~ ~r/^spezzatino.*pizzaiola/ ->
        [strips: "spezzatino alla pizzaiola"]

      n =~ ~r/^risoni|risoni\b/ ->
        [small_pasta: "pastina"]

      n =~ ~r/^(?:risette|rice crispies|rice krispies|weetabix|choco rice)/ ->
        [cereal: "cereali croccanti"]

      n =~ ~r/^(?:barritas|torrone|barres )/ ->
        [bar: "barretta"]

      n =~ ~r/^orzo moka|^caff[eè]|macinato per|^orzo bimbo|^orzo.*tostat/ and e > 200 and
          not (n =~ ~r/solubil|solub |istantane/) ->
        []

      n =~ ~r/^(?:sciroppo di riso|malto di riso)/ ->
        [syrup: "sciroppo di riso"]

      n =~ ~r/pasta (?:fresca )?(?:bris|fillo|sfoglia)/ ->
        [pastry_dough: "sfoglia"]

      n =~ ~r/pasta madre|lievito madre|integratore|lassativ|infanzia|neonat|chewing|da masticare/ ->
        []

      n =~
        ~r/^(?:latte|bevanda) (di |a base di |vegetale|alla)|\b(?:drink|milk)\b|^succo (?:di |e polpa)|^spremuta/ and
          e < 95 ->
        liquid(n, t, tags, nil, e)

      n =~ ~r/pastina|anellini|stelline|tempestina|filini/ and e >= 260 ->
        [small_pasta: "pastina"]

      n =~ ~r/instant oats|oats instant|haferflocken|oat flakes|avena istantanea/ ->
        [flakes: "fiocchi di avena"]

      n =~ ~r/panatura|chapelure/ ->
        [crumbs: "pangrattato"]

      n =~
          ~r/(?:orzo|caff[eè]|cicoria|coffee|cappuccin).*(?:solub|istant|instant)|(?:instant|solubile).*(?:coffee|caff|orzo)/ ->
        [soluble: "bevanda solubile"]

      n =~ ~r/^(?:orzo|caff[eè]).*tostat|cialde(?! di (?:riso|mais)\b)|capsule/ ->
        []

      true ->
        toppings(n, t, tags, e)
    end
  end

  defp toppings(n, t, tags, e) do
    cond do
      n =~ ~r/^(?:farina|granella|polvere).*?(mandorl|castagn|nocciol|pistacchi|cocco)/ or
          n =~ ~r/^(?:mandorle|nocciole) in polvere/ ->
        [meal: "farina per dolci"]

      n =~ ~r/protein.*(?:pisell|zucca|soia|powder|in polvere)|^proteine / ->
        [protein_powder: "proteine vegetali"]

      n =~ ~r/pan ?grattat|pane gratt|pangrat|pan grat|impanatura/ ->
        [crumbs: "pangrattato"]

      n =~ ~r/^(?:fiordifrutta|fior di frutta|fruttata|crema di marroni)/ ->
        [jam: "confettura"]

      n =~ ~r/^(?:succo|sciroppo|concentrato).*?(?:agave|acero|datter)/ ->
        [syrup: "sciroppo"]

      n =~ ~r/(?:pop ?corn|mais).*(?:microonde|per pop|scoppiare)|mais (?:blu )?per popcorn/ ->
        []

      n =~ ~r/(?:dolci|cacao|cioccolato)/ and n =~ ~r/si ?& ?no|pop ?corn/ ->
        [trail_mix: "snack dolce"]

      (n =~
         ~r/(?:patatina|crisps|nacho|doritos|si ?& ?no|pringles|triangoli|chips|snack salato|salatini|tortilla|pop crock|guttiau snack)/ and
         e > 385) or ("en:crisps" in tags and e > 370) ->
        [chips: "snack croccante"]

      n =~
        ~r/treccine|treccini|rubatà|crostini|bread ?sticks|grissin|schiacciatin|piadina snack|focacci|sfogli[eia].*croccant|snack.*(?:mais|farro|riso|lenticch)|risette|gran pavesi|crack|kräck|scrocch|tartine croccanti/ and
          e > 350 ->
        [crackers: "salatini"]

      n =~ ~r/^(?:panpiuma|pan piuma|panfiocco|tigelle|spuntinelle|fette di segale)/ ->
        [bread: "pane"]

      n =~ ~r/(?:per |condiverde )(?:(?:insalat[ae] (?:di |e )?)?riso\b)|condimento.*riso/ ->
        [pickled: "verdure in conserva"]

      n =~ ~r/^(?:spalmarisella|chicca di riso|strachicco)/ ->
        [savory_spread: "crema salata"]

      n =~ ~r/gomasio/ ->
        [savory_seeds: "sesamo tostato"]

      n =~ ~r/grattaveg|grattug.*veg|^grattugiato$|grattugiabile/ ->
        [grated: "grattugiato vegetale"]

      n =~ ~r/konjac|shirataki|miso |^miso$/ ->
        []

      n =~ ~r/(?:frutta e cereali|frutta cereali|cremoso alla soia|soia fermentata)/ and e < 150 ->
        [plant_dessert: "dessert vegetale"]

      n =~ ~r/(?:mezzelun|raviol|tortellon)/ ->
        [filled_pasta: "pasta ripiena"]

      n =~ ~r/olive/ and n =~ ~r/pat[eéè]|crema|trito|battuto/ ->
        [savory_spread: "crema di olive"]

      n =~
        ~r/^(?:pasta|crema|burro|purea|pura pasta) (?:di |d )?(?:nocciol|mandorl|arachid|pistacch|anacard)/ or
          (t =~ ~r/burro di cacao/ and n =~ ~r/mandorle|pistacch/) ->
        [sweet_spread: "crema dolce"]

      n =~ ~r/^(?:pasta di cacao|cioccolato|cioccolatino|cremino|praline)/ ->
        [chocolate: "cioccolato"]

      n =~ ~r/^(?:pasta di |pasta da |pasta per ).*(?:pizza|pane|zucchero|lievito)/ ->
        []

      n =~
        ~r/erba cipollina|^aglio|^origano|^basilico|^rosmarino|^pepe |^paprika|^curcuma|^curry in polvere|^peperoncino.*(?:secco|essiccat|polvere|macinat)/ and
        n =~ ~r/^[^,]{1,48}$/ and not (n =~ ~r/olio|crema|salsa/) ->
        [spice: "spezie"]

      n =~ ~r/^(?:pasta e |zuppa |minestrone|vellutata)/ ->
        soup(n, t, tags, e)

      true ->
        packaged(n, t, tags, e)
    end
  end

  defp packaged(n, t, tags, e) do
    cond do
      n =~
          ~r/preparato|miscela per|mix per|impasto|sfoglia|lievito|in polvere|^farin[ae] |^semol|^amido|^fecola/ ->
        powder(n, t, e)

      n =~
        ~r/\b(?:gelat[oi]|ghiacciol|chiacciol|sorbett|ice cream|(?:mini ?|gran)?stecc(?:o|hi)|granita)/u or
        (n =~ ~r/\bcon[oi]\b/u and t =~ ~r/\bgelato\b/u) or
          "en:frozen-desserts" in tags ->
        [ice_cream: "gelato"]

      n =~
          ~r/\b(buns?|hamburger buns?|panini? (da |per )?(?:hot dog|burger|hamburger)|burger bread|pane per hamburger)\b/ ->
        [bun: "panino"]

      n =~ ~r/pizzoccheri/ ->
        if(e >= 300, do: [pasta: "pizzoccheri"], else: [fresh_pasta: "pizzoccheri"])

      n =~ ~r/gnocch|chicche di patat/ and not (n =~ ~r/sard|romana|fritti/) ->
        [gnocchi: "gnocchi"]

      n =~ ~r/zupp[ae]|minestr|vellutat|passato di|ribollita|pasta e (?:fag|ceci)/ ->
        soup(n, t, tags, e)

      n =~ ~r/^(?:risott|riso (?:ai|al|con)|paella)|\brisotto\b/ ->
        if(e >= 240, do: [risotto: "risotto"], else: [warm_grain: "riso condito"])

      n =~ ~r/olive\b/ and n =~ ~r/^(?:bio |le |gran |mix di )?olive\b|^taggiasch/ and
          not (n =~ ~r/patè|crema|ascolan|fritt|ripi|impan/) ->
        [olives: "olive"]

      n =~ ~r/^(?:bio )?(?:olio|extra ?vergine)/ and e > 650 ->
        oil(n)

      n =~ ~r/^aceto|glassa.*balsamic/ ->
        [vinegar: "condimento balsamico"]

      n =~ ~r/ketchup|ketch up/ ->
        [ketchup: "ketchup"]

      n =~ ~r/\bsenape\b|mustard/ and not (n =~ ~r/semi|grissin/) ->
        [mustard: "senape"]

      n =~ ~r/ma[yi]one|mayo|maio|maionese/ ->
        [mayo: "maionese vegetale"]

      n =~ ~r/^(salsa (di |alla )?soia|tamari|shoyu)/ ->
        [soy_sauce: "salsa di soia"]

      n =~ ~r/^(?:bio )?(?:capperi|cucunci)/ ->
        [capers: "capperi"]

      n =~ ~r/concentrato.*pomodor/ ->
        [tomato_paste: "concentrato di pomodoro"]

      n =~ ~r/pesto\b/ and not (n =~ ~r/pasta|raviol|tortell|gnocchi|penne|fusill/) ->
        [pesto: "pesto vegetale"]

      n =~
          ~r/^(?:il |bio )?(?:sugo|sughi|rag[uù]|ragu|bolognese)|salsa (?:pronta|di pomodoro)|sauce tomate/ ->
        [ready_sauce: "sugo vegetale"]

      n =~
          ~r/passata|pelati|polpa (?:fine |di pomodor)|pomodor.*(?:cubett|pezzi|polpa|succo)|salsa di ciliegino/ ->
        [sauce: "pomodoro"]

      n =~ ~r/humm?us|houmous/ ->
        [hummus: "hummus"]

      n =~ ~r/\bsalsa (?:alla |di )?tahin/ and t =~ ~r/^acqua\b/ and e < 350 ->
        [dip: "salsa al sesamo"]

      n =~ ~r/tahin/ ->
        [tahini: "tahina"]

      n =~ ~r/^(?:salsa\b|salse\b|barbecue|bbq|guacamole|dressing|hot sauce)/ ->
        [dip: "salsa"]

      n =~
          ~r/^(?:pat[eèé]|crema|battuto|trito|spalmabile|pasta) (?:di |alle? |d |ai |con )?(?:oliv|carciof|peperon|melanz|pomodor|tartuf|fung|basilic|ceci|zucchin|lupin|avocado)/ ->
        [savory_spread: "crema di verdure"]

      true ->
        breakfast(n, t, tags, e)
    end
  end

  defp breakfast(n, t, tags, e) do
    cond do
      n =~ ~r/\b(?:barrett\w*|bars?|rawbar|proteinbar|energybar|cerealbar|snack proteico)\b/ or
          "en:cereal-bars" in tags ->
        [bar: "barretta"]

      n =~ ~r/gallette?|galletin|rice cakes?|maisette|cialde di (riso|mais)/ ->
        if(n =~ ~r/ciocc|fondent|choco/,
          do: [choc_cakes: "gallette al cioccolato"],
          else: [cakes: "gallette"]
        )

      n =~
        ~r/patatine|chips|nachos|pop ?corn|triangolin|tortillas? (?:gusto|salat)|salatini|sfogliatine salate|snack salat|stick di mais|anelli di mais|palline di mais/ and
          e > 280 ->
        [chips: "snack croccante"]

      n =~
        ~r/cracker|grissin|tarall|crostin|schiacciatin|lingue di|tuc\b|salat[i e] al|knäck|bruschett|croccantell|scrocchiar|sfogliett|panetti croccanti|mini snack salat/ or
          "en:crackers" in tags ->
        [crackers: "cracker salati"]

      n =~ ~r/\b(?:piad\w*|wraps?|tortillas?|piada|piadine?)\b/ ->
        [wrap: "piadina"]

      n =~ ~r/base (?:per )?pizza|pizza bianca|pinsa/ ->
        [pizza_base: "base per pizza"]

      n =~ ~r/\b(?:base|pasta|impasto) (?:per |da )?focaccia\b/u and
        t =~ ~r/farina/ and t =~ ~r/lievit/ and t =~ ~r/acqua/ ->
        [pizza_dough: "impasto per focaccia"]

      n =~ ~r/focacc|pita\b|naan\b|schiacciata/ ->
        [flatbread: "focaccia"]

      n =~ ~r/fette biscott|fette crocc/ ->
        [rusks: "fette biscottate"]

      n =~
          ~r/panettone|plum ?cake|muffin|cornett|brioche|croissant|merendin|crostat|ciambell|tort[ae] |pain au|pain chocolat|strudel|brownie|waffle|pancake|krapfen/ ->
        [pastry: "dolce da forno"]

      n =~
        ~r/biscott|biscuit|cookie|frollin|wafer|digestive|amarett|sabl[eé]|savoiard|cantucc|froll[ae] |gocciole/ or
          "en:biscuits" in tags ->
        [cookies: "biscotti"]

      n =~
        ~r/muesli|m[uü]sli|granola|corn ?flakes|flakes|cereali (?:da |per )?colaz|choco balls|crunchy.*(?:cereal|avena)|soffiat[oi]|riso soffiato/ or
          ("en:breakfast-cereals" in tags and not (n =~ ~r/porridge|fiocchi/)) ->
        [cereal: "cereali croccanti"]

      n =~
          ~r/porridge|fiocchi.*(?:avena|cereali|orzo|farro|riso|soia)|oat ?flakes|oatmeal|avena.*fiocchi/ ->
        [flakes: "fiocchi di cereali"]

      n =~ ~r/^crusca|germe di grano/ ->
        [bran: "crusca"]

      n =~ ~r/confettur|marmellat|composta|(?:extra )?jam\b|frutta da spalmare/ or
          "en:jams" in tags ->
        [jam: "confettura"]

      n =~
          ~r/yog[h]?urt|yog\b|yog[ou]|sojasun|soygurt|yogurt|fermentato di soia|alternativa allo yogurt/ ->
        [yogurt: "yogurt vegetale"]

      n =~ ~r/budino|dessert|mousse|pudding|creme caramel|créme dessert/ ->
        [plant_dessert: "dessert vegetale"]

      n =~ ~r/purea|polpa di (?:frutta|mela|pera)|frutta frullata|fruttino|omogeneizzato.*frutta/ or
          "en:fruit-purees" in tags ->
        [puree: "purea di frutta"]

      n =~ ~r/burro.*arachid|peanut butter|crema.*arachid/ ->
        [peanut: "crema di arachidi"]

      n =~
        ~r/crema.*(?:nocciol|pistacch|cacao|cioccol|mandorl|anacard|giandu|cocco|spalmabile)|spalmabile.*(?:dolce|cacao)|nocciolata|hazelnut spread/ or
          "en:sweet-spreads" in tags ->
        [sweet_spread: "crema dolce"]

      n =~ ~r/caramell[ea]|pastigli|liquirizia|gommose|bonbon|mentine/ and
          not (n =~ ~r/gomma da masticare|chewing/) ->
        [candy: "caramelle"]

      n =~
        ~r/cioccolat|chocolate|fondent|cioccolatin|pralin|gianduiott|tavoletta|schokolade|chocolat noir/ or
          "en:chocolates" in tags ->
        [chocolate: "cioccolato"]

      true ->
        savoury(n, t, tags, e)
    end
  end

  defp soup(n, t, tags, e) do
    cond do
      e > 200 and n <> " " <> t =~ ~r/precott|istantane|disidrat|liofilizz|instant/ ->
        [dry_soup: "zuppa secca"]

      e > 200 ->
        [soak_soup: "zuppa di cereali e legumi secchi"]

      "en:frozen-foods" in tags or n =~ ~r/surgel|minestrone|da cuocere|fresch.*cuocere/ ->
        [soup_mix: "minestra"]

      e < 160 ->
        [ready_soup: "zuppa"]

      true ->
        []
    end
  end

  defp powder(n, t, e) do
    cond do
      n =~ ~r/(?:mix|preparato).*?(?:burger|polpett|falafel|frittat)/ ->
        [patty_mix: "preparato vegetale"]

      n =~ ~r/(?:mix|preparato).*?(?:waffle|pancake)/ ->
        [batter: "preparato per pancake"]

      n =~ ~r/farina (?:di )?ceci/ ->
        [chickpea_flour: "farina di ceci"]

      n =~ ~r/(?:farina|semola).*?(?:mais|granoturco)|polenta/ ->
        [cornmeal: "farina di mais"]

      n =~ ~r/^farina.*(?:cocco|mandorl|semi|nocciol|lino|castagn|pistacchi|arachid)/ ->
        [meal: "farina per dolci"]

      n =~ ~r/farina|^semol/ and
        not (n =~ ~r/per (?:pizza|pane)|autolievitante|lievit|con farina/) and e >= 250 ->
        [flour: "farina"]

      n =~ ~r/pasta (?:sfoglia|bris)|^sfoglia (?:rettangolare|rotonda|vegetale)/ ->
        [pastry_dough: "sfoglia"]

      n =~ ~r/pizza/ and not (n =~ ~r/farin|preparat|miscela/) ->
        [pizza_dough: "base per pizza"]

      n =~ ~r/^amido|^fecola/ ->
        [starch: "amido"]

      n =~ ~r/cacao/ and t =~ ~r/cacao/ ->
        [cocoa: "cacao"]

      n =~ ~r/protein/ ->
        [protein_powder: "proteine vegetali"]

      true ->
        []
    end
  end

  defp savoury(n, t, tags, e) do
    cond do
      n =~
        ~r/\bpan[ei] |^pan[ei]$|panin|^pan |pagnot|baguette|panbauletto|bauletto|ciabatt|tramezzin|toast|brot\b|bread\b|bagel|filone|rosett[ae]/ or
          "en:breads" in tags ->
        [bread: "pane"]

      n =~ ~r/\b(?:tofu|tempeh)\b/ and
          (n =~ ~r/\b(?:polvere|liofilizzat\w*)\b/u or
             n <> " " <> t =~ ~r/\b(?:cacao|cioccolat\w*|vaniglia|dessert)\b/u) ->
        []

      n =~ ~r/^tofu (?:di |a base di )(?:ceci|piselli|lupini)/ ->
        [strips: "tofu di legumi"]

      n =~ ~r/^tofu|^bio tofu|^natural tofu|^tofu\b|\btofu (?:bio|al naturale|affumicato)/ and
          not (n =~
                   ~r/raviol|tortell|burger|bastonc|ragù|crema|vellutat|silken|setoso|morbido/) ->
        if n =~ ~r/affumic|smoked|fum[eé]/,
          do: [smoked_tofu: "tofu affumicato", tofu: "tofu affumicato"],
          else: [tofu: "tofu"]

      n =~ ~r/tempeh/ and not (n =~ ~r/raviol|tortell|burger|bastonc|ragù|crema|sugo|salsa/) ->
        [tempeh: "tempeh"]

      n =~ ~r/affettat|fettine vegan|fette veg|slices|fett[eia] (?:gusto|vegetal)/ ->
        [sandwich_slice: "fette vegetali"]

      n =~
        ~r/burger|cotolet|polpett|nugget|bastoncini|crocchet|crockett|falafel|schnitzel|cordon bleu|medaglion|spinacin|salsicc|wurstel|würstel|cotolette/ and
          e < 360 ->
        [patty: if(n =~ ~r/burger/, do: "burger vegetale", else: "secondo vegetale")]

      n =~ ~r/straccett|bocconcin|seitan|spezzatino|kebab|gyros|strips/ and e < 310 ->
        [strips: "bocconcini vegetali"]

      n =~ ~r/tortell|raviol|cappellett|mezzelune|agnolott/ ->
        [filled_pasta: "pasta ripiena"]

      n =~ ~r/lasagn|cannellon|pizza|surgel.*past/ ->
        []

      n =~
        ~r/\b(pasta|penne|pennette|fusill\w*|spaghett\w*|rigaton\w*|maccheron\w*|linguine|tagliatelle|farfall\w*|dital\w*|trofie|vermicell\w*|noodles?|tagliolin\w*|pappardell\w*|orecchiett\w*|paccheri|sedani\w*|casarecce|tortiglion\w*|bucatini|fettuccin\w*|pennoni|conchiglie|eliche|strozzapreti|pizzoccheri|garganelli|mezze maniche|capellini)\b/ or
          "en:pastas" in tags ->
        if e >= 300,
          do: [pasta: "pasta"],
          else: if(e > 190, do: [fresh_pasta: "pasta fresca"], else: [])

      n =~ ~r/cous ?cous|cuscus/ ->
        if(e > 250, do: [couscous: "cous cous"], else: [warm_grain: "cous cous"])

      n =~ ~r/polenta/ ->
        if(e > 250, do: [cornmeal: "farina per polenta"], else: [grill_polenta: "polenta pronta"])

      n =~ ~r/funghi.*secch|porcini.*secch/ ->
        [dried_mushrooms: "funghi secchi"]

      n =~ ~r/^(?:bio |i )?pomodori.*(?:secchi|essiccat)/ ->
        [sundried_tomato: "pomodori secchi"]

      n =~ ~r/\b(?:semi|sesamo|chia|lino|girasole)\b/ and e >= 400 and
          not (n =~ ~r/frutt|dolce|cocco|cioccol|mix.*nut/) ->
        [seeds: "semi"]

      n =~ ~r/frutta secca|frutta a guscio|mix.*(?:frutt|nuts|noci|mandorl|energi)|trail mix/ and
          e > 300 ->
        [trail_mix: "mix di frutta secca"]

      n =~
        ~r/arachid|nocciol|mandorl|anacard|pistacch|\bnoci\b|noce di|pinoli|peanuts?|walnut|cashew|almond|hazelnut/ and
          e >= 420 ->
        seasoning = String.replace(n, ~r/\b(?:non salat[ei]|senza sale(?: aggiunto)?)\b/, "")

        if(seasoning =~ ~r/salat|sale|pepe|paprik|speziat/,
          do: [savory_nuts: "frutta secca salata"],
          else: [nuts: "frutta a guscio"]
        )

      n =~
        ~r/datter|uvett|uva sultanina|fichi secchi|disidrat|prugne secche|essiccat|albicocche secche|cocco rapè|cocco gratt|granella di cocco|liofilizz|cranberr|goji|uva passa/ and
        e > 175 and
          not (n =~ ~r/funghi|spezie|pepe|aglio|cipoll|pomodor|peperon|verdure|algh|zenzero/) ->
        [dried_fruit: "frutta essiccata"]

      n =~ ~r/mais.*(?:tostat|croccant)|ceci.*(?:tostat|croccant)|edamame.*tostat/ ->
        [crackers: "snack tostato"]

      n =~ ~r/^mais\b|^chicchi di mais/ and e < 155 and "en:frozen-foods" not in tags ->
        [corn: "mais"]

      n =~
          ~r/cetriol|giardiniera|sottaceto|sott aceto|cipollin|antipasto|sott olio|sottolio|in agrodolce|peperoncin.*ripien/ ->
        [pickled: "verdure in conserva"]

      n =~ ~r/\b(?:riso|farro|orzo|grano|quinoa|cereali)\b/ and
        n =~ ~r/legumi|lenticch|fagiol|ceci/ and e < 200 ->
        [warm_grain: "cereali con legumi"]

      n =~
          ~r/\b(?:fagiol[io]|legumi|ceci|lenticchi[ae]|cannellini|borlotti|piselli|fave|fagiolata|lupini|soia (?:gialla|nera|verde|bio|rossa)|azuki)\b/ ->
        pulses(n, t, tags, e)

      n =~
        ~r/\b(?:orzo|riso|rice|quinoa|grano|avena|bulgur|farro|miglio|segale|amaranto|cereali|sorgo|kamut|grano saraceno)\b/ and
          not (n =~
                   ~r/caff|solubil|tostat|orzo bimbo|ciald|espresso|instant|malto|bevanda|dolc|snack/) ->
        cond do
          e < 225 and e > 70 and not (n =~ ~r/foglie di vite|pastiera|cuoci e scola/) ->
            [warm_grain: "cereali cotti"]

          e >= 260 and e < 405 and not (t =~ ~r/olio|zucchero|sciroppo|farina|cacao|estratto/) and
              not (n =~
                       ~r/snak|tost|choco|crema|fiocchi|crunch|croccant|olio|cacao|fette|flips|sciroppo|drink|barritas|solub/) ->
            [dry_grain: "cereali"]

          true ->
            []
        end

      n =~ ~r/patat/ and e < 220 and not (n =~ ~r/trecce|crema|purea|purè|insalata/) ->
        [oven_potatoes: "patate da forno"]

      n =~ ~r/dado|brodo granulare/ ->
        [stock_cube: "brodo vegetale"]

      n =~ ~r/^(?:bio )?(?:zucchero|sciroppo di agave|sciroppo d acero)/ ->
        [syrup: "dolcificante"]

      n =~ ~r/^cacao/ ->
        [cocoa: "cacao"]

      true ->
        produce(n, t, tags, e)
    end
  end

  defp pulses(n, t, tags, e) do
    cond do
      e >= 260 and e < 430 and not (n =~ ~r/tostat|snack|croccant|fiocchi|farinata|fette|crema/) and
          not (t =~ ~r/olio|zucchero|farina|estratto/) ->
        [dry_beans: "legumi"]

      e >= 230 ->
        []

      "en:frozen-foods" in tags or n =~ ~r/surgel|congel/ ->
        [frozen_vegetable: "verdure miste"]

      n =~ ~r/\briso al curry\b/ and e < 225 ->
        [warm_grain: "riso condito"]

      n =~ ~r/curry/ ->
        [curry: "legumi al curry"]

      n =~ ~r/umido|stufat|sugo|pomodoro|messican|baked beans|chili|uccelletto|scarola/ ->
        [stewed_legume: "legumi in umido"]

      n =~ ~r/lupini/ ->
        [lupini: "lupini"]

      n =~ ~r/insalata/ ->
        [ready_meal: "insalata di legumi"]

      n =~ ~r/vapore|lessat|scatola|naturale|cott|vetro/ or "en:canned-legumes" in tags or
          (t =~ ~r/acqua.*sale/ and not (t =~ ~r/olio|zucchero/)) ->
        [legume: "legumi cotti"]

      true ->
        []
    end
  end

  defp fallback(n, t, tags, e) do
    cond do
      n =~
          ~r/tamarindo|estratto di|spaghettata|^orzo moka|^caff[eè]|macinato per|^orzo bimbo|^orzo.*tostat/ ->
        []

      n =~ ~r/^(?:orzo|orzo bio|avena|mais pop ?corn|pop ?corn)$|(?:per|da) pop ?corn|microonde/ ->
        []

      n =~
          ~r/chewing|masticare|capsul|integratore|fermenti|lievito|in polvere|granulare|sciroppo|carbone|infanzia|lassativ|orzo tostat/ ->
        []

      "en:dried-fruits" in tags and e >= 170 ->
        [dried_fruit: "frutta essiccata"]

      "en:nuts" in tags and e > 390 and not (n =~ ~r/crema|fermentin|pasta|farina/) ->
        [trail_mix: "frutta a guscio"]

      "en:cereal-grains" in tags and e >= 250 and not (n =~ ~r/lievit|farin|tostat|solubil/) ->
        [dry_grain: "cereali"]

      n =~ ~r/^(?:lievito|impasto|pasta madre|mix per|preparato|caff[eè])/ ->
        []

      n =~
          ~r/^(?:sfogliatine di|crakers|legumi cakes|sfoglie multicereali|pancrik|quadrelli|cialde salate)/ ->
        [crackers: "sfoglie croccanti"]

      n =~ ~r/^(?:biogurt|yofu|sojade|soygurt)/ and e < 160 ->
        [yogurt: "yogurt vegetale"]

      n =~ ~r/^(?:nocciolata|crema.*(?:marroni|caramello|carruba)|topping caramello)/ ->
        [sweet_spread: "crema dolce"]

      n =~ ~r/^ajvar|^salsa|^peperoncino.*olio|^tabasco/ ->
        [dip: "salsa"]

      n =~ ~r/^purée de tomate/ ->
        [sauce: "pomodoro"]

      n =~ ~r/^mele secche|^prugne denocciolate|^(?:uvetta|ananas|mirtilli).*essiccat/ and e > 150 ->
        [dried_fruit: "frutta essiccata"]

      n =~ ~r/olive|aceitunas/ and t =~ ~r/^olive/ and e < 380 ->
        [olives: "olive"]

      n =~ ~r/\bpat[eèé]\b|spalmabile|crema .*verdure|vegan spread/ and
          not (n =~ ~r/dolc|cacao|choco|nocciol|marroni|pistac|ciocc|caramell/) ->
        [savory_spread: "crema salata"]

      n =~ ~r/kimchi|crauti/ ->
        [pickled: "verdure fermentate"]

      n =~
        ~r/^(?:cipoll[ae]|porr[oi]|bietol|spinacin[oi] fresch|cuori di carciofo|piselli|fagiolini|carotine|cime di rapa|broccoletti)/ and
          e < 130 ->
        [cook_veg: "ortaggi"]

      n =~ ~r/^(?:pomodor|datterin|polpa |pomarola|passata|pummar|sugo|salsa di pomodor)/ and
        t =~ ~r/pomodor/ and e < 90 ->
        [sauce: "pomodoro"]

      n =~ ~r/^(?:olio|olivo)|coconut oil/ and e > 650 ->
        oil(n)

      n =~ ~r/(?:salsa|teriyaki|mostarda|sauce|chutney)/ and not (n =~ ~r/pasta|riso/) ->
        [dip: "salsa"]

      n =~ ~r/mopur|carpaccio veg|bresaola vegetale|affettato|fettine vegetali/ ->
        [sandwich_slice: "fette vegetali"]

      n =~
          ~r/involtin.*primavera|arrosto vegan|bocconcini vegetali|würst|vege burger|nuggets|filett.*vege/ ->
        [patty: "secondo vegetale"]

      n =~ ~r/^(?:piselli|fave)/ and e < 160 and t =~ ~r/acqua/ ->
        [cook_veg: "ortaggi"]

      n =~ ~r/^(?:protein|vegan|plant) (?:blend|powder)|^proteine / ->
        [protein_powder: "proteine vegetali"]

      n =~ ~r/^(?:castagne|marroni)/ and n =~ ~r/vapore|cott|pront|arrost/ ->
        [chestnuts: "castagne"]

      n =~ ~r/^(?:noce |mix.*(?:pelat|tostat)|mandeln|pistacchi|frutta a guscio)/ and e > 470 ->
        [nuts: "frutta secca"]

      n =~ ~r/^(?:lecca lecca|mint chews|tic tac|golia |pastiglie|toffee)|bonbons/ or
        "en:candies" in tags or
          (t =~ ~r/^sucre/ and n =~ ~r/etui|sac |boite|étui|présentoir|coffret/) ->
        [candy: "caramelle"]

      e > 370 and
          ((t =~ ~r/^(?:patate|patata|mais|corn |fiocchi di patate)/ and t =~ ~r/olio|oil|grasso/) or
             "en:salty-snacks" in tags or n =~ ~r/crock|snack.*(?:salato|paprika|patate)|patatin/) ->
        [chips: "snack croccante"]

      n =~ ~r/gusto pizza/ and e > 350 ->
        [crackers: "salatini"]

      e > 360 and t =~ ~r/^farin/ and t =~ ~r/olio.*sale/ and
        not (t =~ ~r/zucchero|cacao|sciroppo|dolcific/) and
          not (n =~ ~r/preparato|impasto|pasta /) ->
        [crackers: "salatini"]

      e > 370 and t =~ ~r/^farin/ and t =~ ~r/zucchero/ and
          not (n =~ ~r/preparato|impasto|miscela|granola/) ->
        [cookies: "biscotti"]

      e >= 350 and n =~ ~r/krunchy|crunchy|cereali croccanti|granola|crunch.*avena/ ->
        [cereal: "cereali"]

      e >= 300 and t =~ ~r/^(?:semola|semoule|farina di (?:grano duro|lenticchie))/ and
        not (t =~ ~r/olio|zucchero|sciroppo/) and
          not (n =~ ~r/lasagn|cannellon|sfoglia|preparato|cuscus|cous/) ->
        [pasta: "pasta"]

      e > 380 and t =~ ~r/cacao/ and
          t =~ ~r/^(?:zucchero|pasta di cacao|burro di cacao|cacao|sugar)/ ->
        [chocolate: "cioccolato"]

      e < 130 and (t =~ ~r/^(?:purea|polpa|purée|frutta.{0,8}purea)/ or "en:compotes" in tags) and
          not (t =~ ~r/pomodor|aceto|carota|cipoll|olio|sale|zenzero/) ->
        [puree: "frutta al cucchiaio"]

      e < 140 and n =~ ~r/^(?:mirtilli|lamponi|frutti di bosco|fragole)/ and
          not (n =~ ~r/sciropp|succo|nettare|purea|bevanda/) ->
        [stew_fruit: "frutti di bosco"]

      # The name of a frozen bag can start with the brand.
      e < 70 and n =~ ~r/surgel|congel/ and
        n =~ ~r/mirtill|lampon|fragol|frutt[ai] (?:di )?bosco/ and not (t =~ ~r/zucchero/) ->
        [stew_fruit: "frutti di bosco"]

      e < 130 and t =~ ~r/^(?:acqua|water|wasser)/ and t =~ ~r/fermenti|cultures/ ->
        [yogurt: "yogurt vegetale"]

      true ->
        []
    end
  end

  defp produce(n, t, tags, e) do
    cond do
      n =~ ~r/^(?:insalata|lattugh|rucola|misticanza|songino)/ and e < 45 and
          not (n =~ ~r/insalata (di|per)/) ->
        [salad: "insalata"]

      n =~
        ~r/fungh|champign|carciof|zucchin|broccol|carot|spinac|cavolfior|bieta|cavolo|peperon[ie]|fagiolin|melanzan|asparag|friariell|verdure|contorno|ortolan|caponata|ratatouille|cicori|romanesc/ and
          e < 240 ->
        cond do
          n =~ ~r/fungh|champign/ and ("en:frozen-foods" in tags or n =~ ~r/surgel/) ->
            [frozen_mushrooms: "funghi"]

          "en:frozen-foods" in tags or n =~ ~r/surgel/ ->
            [frozen_vegetable: "verdure miste"]

          n =~ ~r/marinat|olio/ or t =~ ~r/aceto|acidificante/ ->
            [seasoned_vegetable: "verdure condite"]

          true ->
            [cook_veg: "ortaggi"]
        end

      true ->
        []
    end
  end
end
