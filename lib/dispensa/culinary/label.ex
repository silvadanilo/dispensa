defmodule Dispensa.Culinary.Label do
  @moduledoc """
  A second reading of the product description, independent of barcode, shop
  and source taxonomy. Never replace the original label on the card.
  """
  alias Dispensa.Discovery.{ArchiveForms, ArchiveRecovery, RetailStaples, Screen}

  @size ~r/\s+(?:\d+\s*[x×]\s*)?\d+(?:[.,]\d+)?\s*(?:kg|g|gr|ml|cl|l)\s*$/u

  def name(text) do
    text |> String.downcase() |> String.replace(~r/[_’'–-]/u, " ") |> String.trim()
  end

  def title(f) do
    full = name(f["name"])
    brand = if is_binary(f["brand"]), do: name(f["brand"]), else: ""
    without_pack = String.replace(full, @size, "")

    if brand != "" and String.starts_with?(without_pack, brand <> " ") do
      String.replace_prefix(without_pack, brand, "") |> String.trim()
    else
      without_pack
    end
  end

  def panel(text) do
    text
    |> ArchiveRecovery.without_traces()
    |> String.downcase()
    |> String.replace(~r/^\s*ingredient[i]?\s*[:;]\s*/u, "")
    |> String.replace(~r/[_*]+/u, "")
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
  end

  # Only retry a missing classification. Do not repair a truncated ingredient
  # list, a marketing slogan or an unresolved net/drained basis by trimming.
  def retry?(f, title, panel) do
    title != "" and
      not Regex.match?(~r/[,;] *[a-z]{1,2}$|\b(?:dal|since)\s+\d{4}\b/u, panel) and
      not (title =~ ~r/pomodor.*secch/u and panel =~ ~r/olio/u and is_nil(f["weight_basis"]))
  end

  def single_count?(row) do
    row["ingredients_n"] in [nil, 0, 1] and row["unknown_ingredients_n"] in [nil, 0]
  end

  # Preserve the wording supplied by the source. A generic name is a
  # description, not an ingredient panel or a vegan certification.
  def put_sales_name(f, value) when is_binary(value) do
    case String.trim(value) do
      "" -> f
      text -> Map.put(f, "sales_name", text)
    end
  end

  def put_sales_name(f, _), do: f

  def from_off(f, raw) do
    original = put_sales_name(f, raw["generic_name"])
    localized = put_sales_name(original, raw["generic_name_it"])
    # Selecting the local translation for display must not hide an animal
    # ingredient or a non-food destination in the other language.
    if original["sales_name"] != localized["sales_name"] and
         issue(original) in [:animal, :destination] do
      Map.put(localized, "sales_name_conflict", true)
    else
      localized
    end
  end

  @compound ~r/\b(?:con|gusto|aromatizzat\w*|ripien\w*|farcit\w*|mix|miscel\w*|preparat\w*|biscott\w*|barrett\w*|crema|dessert|snack|bevanda|sciroppo|caramell\w*|tort\w*|gelato|filato|sostitut\w*|integrator\w*|surgelat\w*)\b/u
  @other_use ~r/\b(?:per (?:cani|gatti)|mangim\w*|integrator\w*|cosmetic\w*|omogeneizzat\w*|prima infanzia|bevanda energetica|energy drink|alcolic\w*)\b/iu

  def issue(%{"sales_name_conflict" => true}), do: :description

  def issue(%{"sales_name" => sale} = f) when is_binary(sale) and sale != "" do
    # A size such as “CALIBRO: >CM 55” on a fresh produce card is not a
    # truncated ingredient list. Preserve the exact source wording.
    checked = String.replace(sale, ~r/\bcalibro\s*:\s*[<>]\s*(?:cm|mm)\s*\d+/iu, "calibro")

    cond do
      ArchiveRecovery.animal?(sale) or sale =~ ~r/\bnon\s+vegan\w*/iu ->
        :animal

      sale =~ @other_use ->
        :destination

      String.length(sale) > 500 or Dispensa.Discovery.Screen.incomplete_ingredients?(checked) ->
        :description

      conflicting?(f) ->
        :description

      true ->
        nil
    end
  end

  def issue(%{"sales_name" => sale}) when not is_nil(sale) and not is_binary(sale),
    do: :description

  def issue(_), do: nil

  defp conflicting?(%{"name" => n, "unit" => u} = f) when is_binary(n) do
    main = clean(title(f))
    sale = clean(name(f["sales_name"]))
    a = form(main, u)
    b = form(sale, u)

    cond do
      # "Tortiglioni" share a prefix with "torta". Exact dry shapes with
      # matching semolina, department and sales name resolve that ambiguity.
      (f["retail_declared"] == true or f["retail_reference"] == "pasta") and
        f["public_label"] == true and not is_nil(Dispensa.Discovery.RetailPasta.identify(f)) ->
        false

      main == sale ->
        false

      a != nil and b != nil ->
        elem(a, 0) != elem(b, 0) or inconsistent_food?(main, sale) or
          inconsistent_food?(sale, main)

      match?({:cakes, _}, b) and grain_cakes?(main, sale, panel(f["ingredients"] || "")) ->
        # "Snack" describes the occasion when both descriptions and the panel agree.
        String.replace(main, ~r/\bsnack\b/u, "") =~ @compound or inconsistent_food?(main, sale)

      b != nil ->
        main =~ @compound or inconsistent_food?(main, sale)

      a != nil ->
        sale =~ @compound or inconsistent_food?(sale, main)

      true ->
        false
    end
  end

  defp conflicting?(_), do: false

  defp grain_cakes?(title, sale, panel) do
    title =~ ~r/\b(?:risette|gallette)\b/u and
      sale =~
        ~r/^gallette (?:di )?(?:riso|mais|farro|grano saraceno)(?: integral[ei]| senza sale)*$/u and
      Enum.any?(["riso", "mais", "farro", "grano saraceno"], fn grain ->
        String.contains?(sale, grain) and String.starts_with?(panel, grain)
      end) and
      not Regex.match?(
        ~r/\b(?:ricopert\w*|cioccolat\w*|cacao|farcit\w*|zucchero|caramell\w*)\b/u,
        title <> " " <> panel
      )
  end

  @foods ~w(zucchero farina avena grano riso mais orzo ceci fagioli lenticchie cacao cioccolato caffè mandorle nocciole pistacchi arachidi cocco pane pasta tofu)
  defp inconsistent_food?(n, sale) do
    tokens = String.split(n)
    Enum.any?(@foods, &(&1 in tokens and not String.contains?(sale, &1)))
  end

  defp clean(n) do
    n
    |> String.replace(~r/["«»]/u, "")
    |> String.replace(~r/\s+/u, " ")
    |> String.replace(~r/^(?:100\s*%\s*)|(?:\s*100\s*%)$|\.$/u, "")
    |> String.trim()
  end

  # Nutrition estimates do not certify a recipe. Even on reloading a public
  # card, check its current name, department, edible form and ingredient panel.
  # Mixed salads and soffritto still require the normal multi-ingredient path.
  @estimated_forms %{
    "mela" => {:fresh_fruit, "mela"},
    "banana" => {:fresh_fruit, "banana"},
    "lamponi" => {:fresh_fruit, "lamponi"},
    "pomodorini" => {:tomato, "pomodori"},
    "carote" => {:carrot, "carote"},
    "patate" => {:potatoes, "patate"},
    "mandorle" => {:nuts, "mandorle"},
    "nocciole" => {:nuts, "nocciole"},
    "olio" => {:oil, "olio di oliva"},
    "sciroppo" => {:syrup, "sciroppo d’acero"},
    "riso" => {:rice, "riso basmati"}
  }

  def denomination(%{"retail_declared" => true} = f) do
    if issue(f) == nil, do: Dispensa.Discovery.RetailReference.form(f)
  end

  def denomination(%{"retail_reference" => _} = f) do
    if issue(f) == nil, do: Dispensa.Discovery.RetailReference.form(f)
  end

  def denomination(%{"nutrition_source" => id} = f) when is_map_key(@estimated_forms, id) do
    if f["public_label"] == true and f["estimated"] == true and f["weight_basis"] == "edible" and
         f["personal"] != true and f["receipt_confirmation"] != true and
         not match?("my-" <> _, f["id"]) and is_nil(f["duplicate_of"]) and
         f["ingredients_checked"] != false and is_nil(f["staple_type"]) and
         issue(f) == nil and RetailStaples.identify(f) == id do
      @estimated_forms[id]
    end
  end

  # Match a whole denomination. Never infer a single ingredient from a
  # flavour, a serving suggestion, a partial percentage or an aisle.
  def denomination(%{"unit" => unit, "name" => n} = f)
      when unit in ["g", "ml"] and is_binary(n) do
    main = clean(title(f))
    sale = if is_binary(f["sales_name"]), do: clean(name(f["sales_name"])), else: ""
    t = clean(panel(f["ingredients"] || ""))

    if f["ingredients_checked"] != false and issue(f) == nil and
         (t in [main, sale] or t =~ ~r/^[\s.;,]*$/u) do
      cond do
        f["staple_type"] ->
          if t == "" and sale in ["", main], do: typed_form(f["staple_type"], main, unit)

        olive_label?(main, sale) ->
          {:oil, "olio di oliva"}

        true ->
          form(sale, unit) || form(main, unit)
      end
    end
  end

  def denomination(_), do: nil

  # The legal description is stronger than a mention of oil in a recipe or flavour.
  defp olive_label?(title, sale) do
    title =~ ~r/\bolio (?:extra ?vergine|evo|ev)\b/u and
      not (title =~ @compound or
             title =~
               ~r/\b(?:spray|condimento|al|all|alla|aroma|semi|sugo|pesto|aceto|tonno|sottolio|in|sott)\b/u) and
      sale =~
        ~r/^(?:olio extra ?vergine d(?:i)? oliva(?: 100% italiano| italiano| biologico)?\.? )?olio d(?:i)? oliva di categoria superiore ottenuto direttamente dalle olive e unicamente mediante procedimenti meccanici$/u
  end

  # A precise food type from a public source can complete a short name.
  # Never take an aisle or the macronutrients alone as a list of ingredients.
  @shape ~r/^(?:pasta |bio )?(?:pasta(?: di (?:gragnano(?: igp)?|semola))?|spaghett(?:i|ini|oni)|fusilli|fusilloni|penne|pennette|pennoni|mezze penne|mezze maniche|mezzi rigatoni|rigatoni|mezzi paccheri|paccheri|linguine|bavette|farfalle|farfalline|tortiglioni|elicoidali|calamarata|bucatini|pipe|sedani|sedanini|conchiglie|conchiglioni|maccheroni|millerighe|mafaldine|ziti|casarecce|orecchiette|cavatelli|trofie|cortecce|busiate|trenette|vermicelli|capellini|reginette|radiatori|mezze zite|ruote|gemelli|pennine|gigli|farfalloni|gnocchetti sardi)(?: rigat[ei]| lisc[ei])?(?: n\.? ?\d{1,3})?(?: integrale| integrali| di semola di grano duro| di gragnano(?: igp)?)?(?: bio)?$/u
  @olive ~r/^(?:olio (?:evo|(?:extra ?vergine |vergine )?(?:di |d )?oliva(?: extra ?vergine)?|extra ?vergine)|extra virgin olive oil|huile d olive)(?: 100% italiano| italiano| biologico| bio| estratto a freddo| classico)*$/u
  @variety ~r/^(?:riso )?(?:carnaroli|vialone nano|basmati|arborio|baldo|venere|jasmine?|integrale venere|lungo b|a chicco lungo|chicchi lunghi|per risotti)(?: integrale| parboiled| italiano| bio)*$/u

  defp typed_form("dry_durum_pasta", n, "g") do
    if n =~ @shape, do: {:pasta, "pasta di grano duro"}
  end

  defp typed_form("olive_oil", n, u) when u in ["ml", "g"] do
    if n =~ @olive, do: {:oil, "olio di oliva"}
  end

  defp typed_form("rice", n, "g") do
    cond do
      not Regex.match?(@variety, n) -> nil
      n =~ ~r/integrale|venere/ -> {:slow_grain, "riso integrale"}
      true -> {:rice, "riso"}
    end
  end

  defp typed_form(type, n, u), do: Dispensa.Culinary.PantryStaples.form(type, n, u)

  defp consistent_type?(%{"staple_type" => type} = f) do
    if Enum.all?(~w(protein carbs fat kcal), &is_number(f[&1])) do
      energy = 4 * (f["protein"] + f["carbs"]) + 9 * f["fat"]
      energy = if is_number(f["fiber"]), do: energy + 2 * f["fiber"], else: energy
      abs(energy - f["kcal"]) <= energy * 0.05 and consistent_macros?(type, f)
    else
      false
    end
  end

  defp consistent_type?(_), do: true

  defp consistent_macros?(type, f) do
    p = f["protein"]
    c = f["carbs"]
    fat = f["fat"]
    salt = f["salt"]

    case type do
      "dry_durum_pasta" ->
        p >= 9 and p <= 18 and fat <= 2.5 and c >= 58 and (is_nil(salt) or salt <= 0.15) and
          (is_nil(f["sugars"]) or f["sugars"] <= 6)

      "rice" ->
        p >= 5 and p <= 12 and fat <= 4 and c >= 65 and (is_nil(salt) or salt <= 0.15)

      "olive_oil" ->
        p == 0 and c == 0 and (is_nil(salt) or salt <= 0.1) and
          Enum.all?(~w(sugars fiber), &(f[&1] in [nil, 0, 0.0])) and
          ((f["unit"] == "g" and fat >= 99 and fat <= 100) or
             (f["unit"] == "ml" and fat >= 90 and fat <= 93))

      _ ->
        Dispensa.Culinary.PantryStaples.consistent?(type, f)
    end
  end

  defp form("", _), do: nil

  defp form(n, unit) do
    cond do
      unit == "g" and
          n =~
            ~r/^(?:bio )?(?:farina (?:integrale )?di (?:grano (?:tenero|duro|saraceno)|frumento|riso|avena|segale|farro)|semola (?:rimacinata )?(?:di )?grano duro)(?: (?:tipo (?:00?|1|2|manitoba)|integrale|bio|rimacinata|manitoba))*$/u ->
        {:flour, "farina di cereali"}

      unit == "g" and n =~ ~r/^(?:bio )?farina di ceci(?: bio)?$/u ->
        {:chickpea_flour, "farina di ceci"}

      unit == "g" and
          n =~ ~r/^(?:bio )?farina (?:bramata )?di mais(?: bramata| fioretto| per polenta)?$/u ->
        {:cornmeal, "farina di mais"}

      unit == "g" and
          n =~
            ~r/^(?:bio )?zucchero(?: semolato| bianco| finissimo| di (?:pura )?canna| grezzo| integrale| bio| demerara| moscovado)*$/u ->
        {:sugar, "zucchero"}

      true ->
        ArchiveForms.single(%{"name" => n, "unit" => unit, "ingredients" => ""}) ||
          Dispensa.Culinary.Staples.form(n, unit)
    end
  end

  # Keep a recognizable denomination even if the table still needs checking.
  def staple(%{"retail_declared" => true} = f), do: List.wrap(denomination(f))
  def staple(%{"retail_reference" => _} = f), do: List.wrap(denomination(f))

  def staple(%{"kcal" => e, "fat" => fat, "carbs" => c} = f)
      when is_number(e) and is_number(fat) and is_number(c) do
    protein = f["protein"]

    case consistent_type?(f) && denomination(f) do
      {role, _} = form when role in [:fresh_fruit, :carrot, :potatoes, :tomato, :syrup] ->
        if Screen.valid_macros?(f) and @estimated_forms[f["nutrition_source"]] == form do
          if form == {:fresh_fruit, "banana"}, do: [form, {:banana, "banana"}], else: [form]
        else
          []
        end

      {:flour, _} = form when e >= 275 and e <= 410 and c >= 45 and fat < 12 ->
        [form]

      {:chickpea_flour, _} = form
      when e >= 280 and e <= 425 and is_number(protein) and protein >= 15 ->
        [form]

      {:cornmeal, _} = form when c >= 55 and e >= 275 and e <= 410 ->
        [form]

      {:sugar, _} = form when c >= 90 and e >= 355 and e <= 420 and fat <= 1 ->
        [form]

      {:oil, _} = form when e >= 790 and fat >= 85 ->
        [form]

      {role, _} = form
      when role in [
             :puffed,
             :dry_grain,
             :rice,
             :slow_grain,
             :split_lentils,
             :dry_lentils,
             :dry_split_pulses,
             :oats
           ] and e >= 270 and e <= 440 ->
        [form]

      {role, _} = form
      when role in [:nuts, :seeds, :pistachios, :cashews] and e >= 400 and fat >= 20 ->
        [form]

      {role, _} = form when role in [:dates, :dried_fruit] and e >= 180 and e <= 410 ->
        [form]

      {:cocoa, _} = form when e >= 200 and e <= 490 ->
        [form]

      {role, _} = form
      when is_map_key(f, "staple_type") and role in [:savory_nuts, :frozen_vegetable, :couscous] ->
        [form]

      other ->
        Dispensa.Culinary.Staples.checked(other, f)
    end
  end

  def staple(_), do: []

  def independent(%{"unit" => "g"} = f) do
    n = title(f)
    t = panel(f["ingredients"] || "")
    e = f["kcal"]

    cond do
      grain_cakes?(n, clean(name(f["sales_name"] || "")), t) ->
        Dispensa.Culinary.Staples.checked({:cakes, "gallette di cereali"}, f)

      # Weigh a dry soup mix, including its own seasoning. The panel of a
      # reconstituted bowl cannot be used for the packet of dry noodles.
      is_number(e) and e >= 270 and n =~ ~r/\bnoodles?\b/u and
        t =~ ~r/^noodles? istantane[io]\b/u and t =~ ~r/\bbrodo\b/u and
          not Regex.match?(
            ~r/\b(?:yakisoba|salsa|sauce|saltat[ie]|asciutt[io])\b/u,
            n <> " " <> t
          ) ->
        [noodle_soup: "noodles istantanei in brodo"]

      is_number(e) and e >= 270 and n =~ ~r/\b(?:minestra|minestrina|zuppa)\b/u and
        t =~ ~r/^(?:pasta|pastina)\b.*\b(?:semola|farina)\b/u and
        t =~ ~r/\b(?:brodo|sale)\b/u and t =~ ~r/\b(?:sedano|cipolla|carote|verdure|ortaggi)\b/u and
          not Regex.match?(~r/\b(?:acqua|salsa|sugo)\b/u, t) ->
        [pasta_soup: "minestra di pasta disidratata"]

      n =~ ~r/\b(?:misto|mix|miscela)\b.*\bper insalat[ae]\b/u and
        t =~ ~r/\bsemi di (?:zucca|girasole|lino|sesamo)\b/u and t =~ ~r/\bsale\b/u and
        t =~ ~r/\b(?:sgusciat[ei]|pelat[ei]|decorticat[io])\b/u and
          not Regex.match?(~r/\b(?:acqua|olio|salsa|in guscio|con guscio|zucchero)\b/u, t) ->
        [savory_seeds: "misto di semi per insalata"]

      (f["sales_name"] || "") =~ ~r/\b(?:snack|cornetti|prodotto) (?:di mais|estrus[oi])\b/iu and
        t =~ ~r/^(?:farina di )?mais\b/u and t =~ ~r/\bsale\b/u and e >= 300 ->
        [chips: "snack di mais"]

      n =~ ~r/^oliv[ae] (?:taggiasc(?:a|he) )?denocciolat[ae]\b/u and
        t =~ ~r/^oliv[ae]\b/u and t =~ ~r/\bacqua\b/u and t =~ ~r/\bsale\b/u and
          not (n =~ ~r/crema|pat[eèé]|battuto|trito/u) ->
        [olives: "olive denocciolate"]

      n =~ ~r/^panin[oi] soffiat[oi]\b/u and t =~ ~r/^farina di (?:grano|frumento)/u and e >= 180 and
          e <= 350 ->
        [bread: "pane"]

      n =~ ~r/^passata di frutta\b/u and t =~ ~r/pectin/u and t =~ ~r/zucchero/u and e >= 100 ->
        [jam: "preparazione di frutta"]

      n =~ ~r/^(orzo|farro) per (?:zuppe|insalate)/u and
        t =~ ~r/^(?:ingredienti )?(?:orzo|farro) perlato\b/u and
          e >= 280 ->
        [dry_grain: hd(String.split(n))]

      n == "gazpacho" and e <= 120 and t =~ ~r/pomodoro/ and t =~ ~r/cetriol/ ->
        [gazpacho: "gazpacho"]

      n =~ ~r/\b(?:crema spalmabile|spread)\b/u and t =~ ~r/^mandorl/ and
        t =~ ~r/cacao/ and e >= 350 ->
        [sweet_spread: "crema di mandorle e cacao"]

      n =~ ~r/^piatto pronto precotto con riso\b/u and t =~ ~r/\briso\b/u and
        t =~ ~r/proteine di (?:pisell|soia)/ and e >= 60 and e <= 220 ->
        [ready_meal: "riso con proteine vegetali"]

      n =~ ~r/^(?:bio )?(?:silken tofu|tofu (?:vellutato|setoso|silken))\b/u and
        t =~ ~r/^(?:acqua|soia|water|soybeans)\b/u and t =~ ~r/soia|soy/u and
        e < 160 and not Regex.match?(~r/\b(?:salsa|ripieno|dessert|cacao|burger)\b/u, n) ->
        [silken: "tofu vellutato"]

      n =~
        ~r/\b(?:cavatelli|orecchiette|trofie|strozzapreti|pici|strascinati|fettuccelle|fusilloni)\b/u and
        t =~ ~r/^semola (?:di )?grano duro(?: italiano| integrale)?(?:,?\s*(?:e )?acqua)?[., ]*$/u and
          not Regex.match?(~r/ripien|rag[uù]|sugo|condit|pront|istantane/u, n) ->
        cond do
          e >= 300 and e <= 400 -> [pasta: "pasta secca"]
          e >= 200 and e < 300 and t =~ ~r/\bacqua\b/u -> [fresh_pasta: "pasta fresca"]
          true -> []
        end

      n =~ ~r/\b(?:monoporzion\w*|pront[ao])\b.*\b(?:crema|vellutata|passato)\b/u and
        t =~ ~r/\bacqua\b/u and t =~ ~r/zucca|carot|pisell|fagiol|porr[oi]|patate|zucchin/u and
          e <= 120 ->
        [ready_soup: "crema di verdure"]

      true ->
        staple(f)
    end
  end

  def independent(f), do: staple(f)
end
