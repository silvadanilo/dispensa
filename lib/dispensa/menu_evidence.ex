defmodule Dispensa.MenuEvidence do
  @moduledoc """
  Public OFF categories are hints about the form of a food, never proof
  of vegan suitability. Bind the December extract to the exact card.
  """

  def enrich(%{"archive" => true, "barcode" => code, "name" => name} = f) when is_binary(code) do
    case tags()[code] do
      [^name, vegan, categories] ->
        f
        |> Map.put("off_vegan_tag", vegan)
        |> Map.put("off_categories", Enum.uniq(categories ++ (f["off_categories"] || [])))

      _ ->
        f
    end
  end

  def enrich(f), do: f

  # As in ArchiveChoices, a filtered drink is measured after preparation.
  # The dry label is retained on the card; the prepared estimate uses the
  # existing, explicitly identified USDA reference for cereal coffee substitutes.
  def prepared_brew(%{"archive" => true, "unit" => "g", "kcal" => kcal} = f)
      when kcal > 200 do
    name = String.downcase(f["name"])
    text = String.downcase(f["ingredients"] || "")

    cond do
      name =~ ~r/\bcicoria\b.*\bmoka\b/u and
        not (name =~ ~r/solubil|istantane|instant/) and
          text =~ ~r/^(?:radic[ei] di )?cicoria(?: biologica| tostata| macinata)*[. ]*$/u ->
        # USDA FNDDS Chicory beverage (2710487), 240 g per cup of 8 fl oz.
        # For a water-based brew use the reference per 100 g as an approximate
        # 100 ml. The package yield still needs evidence.
        prepared_coffee(
          f,
          %{
            "values" => %{
              "kcal" => 7,
              "protein" => 0.22,
              "carbs" => 1.42,
              "fat" => 0,
              "fiber" => 0,
              "sugars" => 0,
              "salt" => 0.01
            },
            "url" => "https://fdc.nal.usda.gov/food-details/2710487/nutrients"
          },
          "chicory",
          " Stima della bevanda di cicoria filtrata senza aggiunte, USDA FNDDS 2710487 (100 g approssimati a 100 ml)."
        )

      (name =~ ~r/\borzo\b.*(?:moka|tostat\w* (?:e macinat\w*|a legna))/u or
         (name =~ ~r/\b(?:orzoro|orzo)\b/u and text =~ ~r/^orzo tostato (?:e )?macinato[. ]*$/u)) and
        not (name =~ ~r/solubil|istantane|instant|cacao|zucchero/) and
          text =~
            ~r/^(?:prodotto ottenuto con solo )?orzo(?: mondo)?(?: puro| biologico| tostato| (?:e )?macinato)*[., ]*(?:(?:il prodotto )?contiene glutine[. ,]*)?(?:non contiene coloranti e aromi artificiali[. ]*)?$/u ->
        ref = Dispensa.Discovery.ArchiveChoices.references()["usda:174139"]

        prepared_coffee(
          f,
          ref,
          true,
          " Stima della bevanda d’orzo filtrata, senza aggiunte, dalla tabella USDA per il surrogato di caffè ai cereali."
        )

      true ->
        f
    end
  end

  # Pure peppermint sold as an herbal infusion has a separate dry panel.
  def prepared_brew(%{"archive" => true, "unit" => "g", "kcal" => kcal} = f)
      when kcal > 10 and kcal <= 200 do
    if String.downcase(f["name"]) =~ ~r/^menta piperita$/u and
         String.downcase(f["ingredients"] || "") =~ ~r/^menta piperita(?: 100%)?\.?$/u and
         "en:herbal-teas" in (f["off_categories"] || []) do
      ref = Dispensa.Discovery.ArchiveChoices.references()["usda:173232"]

      prepared_coffee(
        f,
        ref,
        "infusion",
        " Stima USDA per l’infuso di erbe filtrato senza aggiunte."
      )
    else
      f
    end
  end

  # Dry packages of herbs occasionally carry the table of the infused cup,
  # but have grams recorded as the consumption unit. Use the existing
  # reference for herbal tea and leave the unknown dry-to-liquid yield open.
  def prepared_brew(%{"archive" => true, "unit" => "g", "kcal" => kcal} = f)
      when kcal >= 0 and kcal <= 10 do
    name = String.downcase(f["name"])
    text = String.downcase(f["ingredients"] || "")

    if ((text =~ ~r/^(?:infuso naturale|infuso bio|miscela per infuso|tisana|miscela di erbe)/u and
           text =~ ~r/ibisco|camomilla|rooibos|foglie|erbe|fiori|scorza/u) or
          (text =~ ~r/^th?[eèé] (?:nero|verde|bianco)\b/u and
             name =~ ~r/\b(?:t[eèé]|th[eèé])\b|earl grey|filtri|bustine/u) or
          (text =~ ~r/^camomilla \(\d+%\)/u and name =~ ~r/\bcamomilla\b/u and
             text =~ ~r/rosa canina|scorza/u)) and
         not (name =~ ~r/freddo|pront|solubil|bevanda|istantane|sciropp/ or
                text =~ ~r/zucchero|sciroppo|acqua come primo ingrediente/ or
                (text =~ ~r/succo/u and
                   not (text =~ ~r/succo di \w+ concentrato in polvere \d+%/u))) do
      key =
        cond do
          text =~ ~r/^th?[eèé] nero/ -> "usda:173227"
          text =~ ~r/^th?[eèé] verde/ -> "usda:171917"
          true -> "usda:173232"
        end

      ref = Dispensa.Discovery.ArchiveChoices.references()[key]
      dry = Map.take(f, ~w(kcal protein carbs fat fiber salt sugars saturated pack unit))

      f
      |> Map.drop(~w(kcal protein carbs fat fiber salt sugars saturated off_micro))
      |> Map.merge(ref["values"])
      |> Map.merge(%{
        "unit" => "ml",
        "pack" => nil,
        "as_sold_nutrition" => dry,
        "estimated" => true,
        "nutrition_source" => ref["url"],
        "nutrition_note" =>
          String.trim(
            (f["nutrition_note"] || "") <>
              " Stima USDA per la bevanda filtrata senza aggiunte. Registrare i ml della bevanda, la resa del prodotto secco resta sconosciuta."
          ),
        "prepared_brew" => "infusion"
      })
    else
      f
    end
  end

  def prepared_brew(f), do: f

  defp prepared_coffee(f, ref, kind, note) do
    dry = Map.take(f, ~w(kcal protein carbs fat fiber salt sugars saturated pack unit))

    f
    |> Map.drop(~w(kcal protein carbs fat fiber salt sugars saturated off_micro))
    |> Map.merge(ref["values"])
    |> Map.merge(%{
      "unit" => "ml",
      "pack" => nil,
      "as_sold_nutrition" => dry,
      "estimated" => true,
      "nutrition_source" => ref["url"],
      "nutrition_note" =>
        String.trim(
          (f["nutrition_note"] || "") <>
            note <>
            " La tabella originale del prodotto secco resta conservata. Misurare i ml della bevanda; la resa della confezione non è dichiarata."
        ),
      "prepared_brew" => kind
    })
  end

  # Only an exact mineral-water panel and recorded zero macronutrients
  # justify reconciling an inconsistent energy value. Salt stays as recorded.
  def normalized_water(%{"archive" => true, "unit" => "ml"} = f) do
    panel = String.downcase(f["ingredients"] || "")

    if Enum.all?(~w(protein carbs fat), &(f[&1] == 0)) and
         panel =~
           ~r/^acqua (?:minerale|oligominerale)(?: naturale| oligominerale| minerale| frizzante| gassata)*(?:[., ]+(?:anidride carbonica|anidride carbonica aggiunta|co2))?[. ]*$/u do
      if f["kcal"] == 0 do
        Map.put(f, "pure_water", true)
      else
        f
        |> Map.put(
          "as_sold_nutrition",
          Map.take(f, ~w(kcal protein carbs fat salt fiber sugars saturated))
        )
        |> Map.put("kcal", 0)
        |> Map.put("estimated", true)
        |> Map.put("pure_water", true)
        |> Map.put(
          "nutrition_note",
          String.trim(
            (f["nutrition_note"] || "") <>
              " Energia ricondotta a zero dalla composizione di sola acqua minerale e dai macro dichiarati a zero."
          )
        )
      end
    else
      f
    end
  end

  def normalized_water(f), do: f

  defp tags do
    key = {__MODULE__, :tags}

    :persistent_term.get(key, nil) ||
      (
        data =
          Application.app_dir(:dispensa, "priv/discovery/menu_tags.json")
          |> File.read!()
          |> Jason.decode!()

        :persistent_term.put(key, data)
        data
      )
  end

  defp has?(tags, names), do: Enum.any?(names, &MapSet.member?(tags, "en:" <> &1))

  # OFF hierarchies include broad parents (e.g. dough under pastries).
  # Recheck the specific form before offering a ready-to-eat serving.
  def refine(roles, f, n, t, tags)
      when is_map_key(f, "off_vegan_tag") or is_map_key(f, "public_label") do
    role =
      case roles do
        [{r, _} | _] -> r
        [] -> nil
      end

    cond do
      role in [:pasta, :fresh_pasta, :dry_noodles] and
          n <> " " <> t =~ ~r/\bnoodles? (?:istantane\w*|gusto)\b|\byakisoba\b/u ->
        []

      role == :small_pasta and n =~ ~r/\b(?:minestra|zuppa)\b/u and t =~ ~r/\b(?:sale|brodo)\b/u ->
        []

      role in [:nuts, :savory_nuts, :trail_mix, :seeds] and n =~ ~r/\bconfett[oi]\b/u ->
        []

      role == :cocoa and n =~ ~r/\b(?:preparato|miscela|bevanda|zuccherato)\b/u ->
        []

      has?(tags, ~w(energy-drinks alcoholic-beverages)) or
        (has?(tags, ~w(baby-foods)) and
           not (role == :puree and Dispensa.MenuPanel.plain_fruit_puree?(f, n, t, tags))) or
        (has?(tags, ~w(dietary-supplements)) and
           not ((role in [:drink, :choc_drink] and Dispensa.MenuPanel.plant_milk?(f, tags)) or
                    (role == :cereal and fortified_cereal?(f, n, t, tags)))) or
          n =~ ~r/\d+ mois|energy drink|monster energy/ ->
        []

      role not in [:lasagne, :fresh_lasagne] and
        not (role == :crackers and "en:pane-carasau" in tags and n =~ ~r/\bguttiau\b.*croccante/u and
                 t =~ ~r/^pane di semolat/u) and
        not (role == :bake_bread and Dispensa.Culinary.Savoury.saltimbocca?(n, t)) and
        not (role == :pastry_dough and Dispensa.Culinary.Savoury.pastry_sheet?(n, t, tags)) and
        not (role == :pastry_dough and
               n =~
                 ~r/pasta sfoglia|sfoglia rettangolare|sfoglia rotonda|pâte feuilletée|puff pastry|pasta bris|^bris[èé]e rotonda/ and
               t =~ ~r/farin|flour|farine/ and t =~ ~r/acqua|water|eau/) and
        not (role == :pizza_dough and
               n =~ ~r/base per pizza|impasto per pizza|pasta per pizza|pizza dough|pâte à pizza/ and
                 t =~ ~r/lievito|yeast|levure/) and
        not (role == :bread and n =~ ~r/\b(?:saltimbocca|tigelle)\b/u and
               t =~ ~r/farina|fanina|semola/u and t =~ ~r/acqua/u and t =~ ~r/lievito|levito/u) and
        not (role == :wrap and
                 (n =~ ~r/\b(?:piadin\w*|piadell\w*|piad[ae])\b/u or has?(tags, ~w(piadina)))) and
          n =~
            ~r/\b(?:bris[eè]|sfoglia\b|sfogliata\b|sfogliatissima|vol au vent|bougatsa|cheescake|pasta fillo|pizza classica|saltimbocca|tigelle)/ ->
        []

      role == :pastry and n =~ ~r/preparato|impasto|basi per/ ->
        []

      role == :ice_cream and
          not (n =~ ~r/\bgelat[oi]\b|helado|sorbett|ice cream|ghiacciol/ or
                   has?(tags, ~w(ice-creams sorbets ice-pops))) ->
        []

      role == :ready_soup and (n =~ ~r/surgel/ or has?(tags, ~w(frozen-foods))) ->
        []

      role == :bread and has?(tags, ~w(wholemeal-rye-crispbreads rye-crispbreads)) ->
        [crackers: "sfoglie di segale"]

      role == :bread and n =~ ~r/semmelbrösel|pan ?grattato/ ->
        [crumbs: "pangrattato"]

      role == :bread and n =~ ~r/tramezzin.*tofu|farcit|con hummus/ ->
        []

      role == :bread and n =~ ~r/freselle|friselle/ ->
        [frisella: "friselle"]

      role == :bread and
          n =~
            ~r/griss|gressin|knusper|tostadas|croutons|torinesi|guttiau|tyčinky|kritsini|pangrì/ ->
        [crackers: "salatini"]

      role == :bread and n =~ ~r/gran ?fett/ ->
        [rusks: "fette biscottate"]

      role == :bread and f["kcal"] > 370 ->
        []

      role == :legume and n =~ ~r/\b(?:polpa|purea|crema) di avocado\b/ and
          t =~ ~r/^avocado/ ->
        [savory_spread: "guacamole"]

      role == :legume and has?(tags, ~w(beetroot)) and t =~ ~r/^barbabietol/ ->
        [fresh_vegetable: "barbabietole"]

      role == :legume and (n =~ ~r/germogli/ or has?(tags, ~w(sprouts))) and
          t =~ ~r/germogli/ ->
        [fresh_vegetable: "germogli"]

      role == :legume and n =~ ~r/edamame/ and t =~ ~r/soia/ ->
        [edamame: "edamame"]

      role == :legume and n =~ ~r/lupin/ and t =~ ~r/lupin/ ->
        [lupini: "lupini"]

      role == :patty and has?(tags, ~w(cheese-substitutes)) and
          n =~ ~r/block|blocchetto/ ->
        [savory_spread: "formaggio vegetale a cubetti"]

      role == :patty and
          (n =~ ~r/\b(?:vegan presciutto|affettat\w*)\b/ or
             MapSet.member?(tags, "it:affettato vegetale")) ->
        [sandwich_slice: "affettato vegetale"]

      role == :patty and n =~ ~r/\bmince\b/ ->
        [plant_mince: "macinato vegetale"]

      role == :patty and roles == [patty: "salsicce vegetali"] ->
        roles

      role == :patty and
          n =~ ~r/salsicc|sausage|wurst|párky|sticks|fillet|streifen|döner|pulled|cubett/ ->
        [strips: "secondo vegetale a pezzi"]

      role == :sandwich_slice and n =~ ~r/dried|essiccat/ ->
        [dried_fruit: "frutta essiccata"]

      role == :candy and n =~ ~r/palmine|ventagli|sfogliatine|fregolotta|mostaccioli|margheritine/ ->
        [cookies: "biscotti"]

      role == :candy and n =~ ~r/puffs/ ->
        [chips: "snack croccante"]

      role == :candy and
          (n =~ ~r/variegato|soia e cacao|assortiment/ or has?(tags, ~w(frozen-foods))) ->
        []

      role == :candy and n =~ ~r/zenzero|scorzette/ ->
        [dried_fruit: "frutta candita"]

      role in [:pasta, :dry_grain] and n =~ ~r/лазан|nudeln|soba|scoppiati/ ->
        []

      role == :dry_grain and n =~ ~r/sesam/ ->
        [seeds: "sesamo"]

      role == :pasta and n =~ ~r/puntine|stellin|tubetti/ ->
        [small_pasta: "pastina"]

      role == :crackers and n =~ ~r/polvere|farina di arachidi/ ->
        []

      role == :crackers and n =~ ~r/pestki dyni/ ->
        [seeds: "semi di zucca"]

      role == :crackers and f["fat"] > 36 ->
        [savory_nuts: "snack salato"]

      role == :sauce and n =~ ~r/ke[t]?chup/ ->
        [ketchup: "ketchup"]

      role == :sauce and n =~ ~r/pappa al pomodoro/ ->
        []

      role == :seasoned_vegetable and
          (n =~ ~r/tomate|dattorino|pizzutello|pelato|polpa fine/ or
             has?(tags, ~w(canned-tomatoes tomato-purees))) ->
        [sauce: "pomodoro"]

      role == :seasoned_vegetable and n =~ ~r/mais|sweetcorn/ ->
        [corn: "mais"]

      role == :pickled and n =~ ~r/oliv/ ->
        [olives: "olive"]

      role == :nuts and n =~ ~r/croccante/ ->
        [trail_mix: "croccante"]

      role == nil and n =~ ~r/insalata mista|insalata.*fantasia|julienne|insalat.*orto/ and
        t =~ ~r/radicchio|indivia|cicoria/ and f["unit"] == "g" ->
        [salad: "insalata"]

      role == nil and n =~ ~r/^bevanda.*miglio/ and f["unit"] == "ml" and f["kcal"] < 100 ->
        [drink: "miglio"]

      role == nil and n =~ ~r/peperoncini.*macinati/ and f["unit"] == "g" ->
        [spice: "peperoncino"]

      f["weight_basis"] != "as_sold" and n =~ ~r/^(pesche|ananas|mango|albicocche)/ and
        t =~ ~r/sciropp|acqua.*zucchero/ and not (n =~ ~r/essiccat/) and f["unit"] == "g" ->
        [fruit: "frutta sgocciolata"]

      true ->
        roles
    end
  end

  def refine(roles, _, _, _, _), do: roles

  # Breakfast cereals can have both tags. Require the food itself, including
  # its cereal flours, and reject active supplement ingredients.
  defp fortified_cereal?(f, n, t, tags) do
    f["unit"] == "g" and has?(tags, ~w(breakfast-cereals)) and
      t =~ ~r/^(?:proteína de arroz|proteine di riso)/u and
      t =~ ~r/harina de maíz|farina di mais/u and t =~ ~r/harina de arroz|farina di riso/u and
      t =~ ~r/cacao/u and t =~ ~r/gasificante|agente lievitante/u and
      not Regex.match?(
        ~r/polvere|polvo|integrator|suplement|cafe[ií]na|caffeina|taurin|creatin|guaran|vitamin|amino[aá]cid|bcaa/u,
        n <> " " <> t
      )
  end

  def classify(%{"unit" => "ml", "kcal" => e}, n, t, tags) do
    cond do
      n =~ ~r/sciropp|estratto|concentrato|energ|integra|sport|diluire|alcool|aperitiv|polvere/ ->
        []

      has?(tags, ~w(fruit-juices fruit-nectars smoothies orange-juices multi-fruit-juices)) and
          e <= 110 ->
        [fruit_juice: "succo di frutta"]

      has?(tags, ~w(soft-drinks carbonated-drinks sodas colas sweetened-beverages iced-teas)) and
          e < 90 ->
        [beverage: "bibita"]

      has?(
        tags,
        ~w(plant-milks oat-based-drinks soy-milks milk-substitutes plant-based-milk-alternatives almond-milks rice-milks)
      ) and e < 100 and
          t =~ ~r/avena|mandorl|soia|soja|oat|rice|riso|cocco|noccio/ ->
        [drink: "origine vegetale"]

      has?(tags, ~w(olive-oils extra-virgin-olive-oils sunflower-oils)) and e > 650 ->
        [oil: "olio"]

      has?(tags, ~w(vinegars balsamic-vinegars)) ->
        [vinegar: "aceto"]

      true ->
        []
    end
  end

  def classify(%{"unit" => "g", "kcal" => e}, n, t, tags) do
    cond do
      n =~
          ~r/baby|infanzia|omogeneizz|primi mesi|integrator|lievito|lassativ|gomma da masticare|chewing|da diluire|microonde/ ->
        []

      has?(tags, ~w(baby-foods dietary-supplements chewing-gum alcoholic-beverages)) ->
        []

      has?(tags, ~w(frozen-potato-fries frozen-fried-potatoes)) and
        n =~ ~r/forno|fries/ and t =~ ~r/^p(?:atate|otatoes)/ ->
        [oven_potatoes: "patate da forno"]

      has?(tags, ~w(frozen-foods)) and
        n =~ ~r/edamame|piselli|fagiolini|carote|zucchin|broccoli|spinaci/ and e < 150 ->
        [frozen_vegetable: "verdure miste"]

      has?(tags, ~w(frozen-foods)) ->
        []

      has?(tags, ~w(dry-pastas)) and n =~ ~r/^lasagnette\b/ and
        t =~ ~r/semol/ and e >= 300 ->
        [pasta: "lasagnette"]

      has?(tags, ~w(boiled-chestnuts)) and t =~ ~r/^castagne/ ->
        [chestnuts: "castagne"]

      has?(tags, ~w(fruit-soy-yogurts)) and t =~ ~r/soia/ and e < 150 ->
        [yogurt: "yogurt di soia alla frutta"]

      has?(tags, ~w(fruits seedless-grapes mandarins)) and e < 110 and
        n =~ ~r/^(uva|mandarini|mirtillo)( senza semi)?$/ and t =~ ~r/^(uva|mandarini|mirtilli)/ ->
        [fruit: String.replace_suffix(n, " senza semi", "")]

      n =~ ~r/^mandarino sfuso$/ and t == "mandarino" ->
        [fruit: "mandarino"]

      n =~ ~r/medjool dates/ and t =~ ~r/^(whole )?(organic )?medjool dates$/ and e > 200 ->
        [dried_fruit: "datteri da denocciolare"]

      n =~ ~r/\bsnack\b/ and
        t =~ ~r/^(?:estruso di riso|fiocchi di patata|fave, olio|ceci tostati)/ and e >= 300 ->
        [chips: "snack salato"]

      has?(tags, ~w(biscuits cookies chocolate-biscuits shortbread small-biscuits)) and e >= 250 ->
        [cookies: "biscotti"]

      has?(tags, ~w(dark-chocolates chocolates chocolate-candies)) and e > 350 and
          not (n =~ ~r/crema|bevanda|spalmabil|preparato/) ->
        [chocolate: "cioccolato"]

      has?(tags, ~w(cakes viennoiseries sweet-pastries-and-pies muffins)) and e >= 200 and
          not (n =~ ~r/preparato|impasto|basi|mix/) ->
        [pastry: "dolce da forno"]

      has?(tags, ~w(candies gummi-candies lollipops confectioneries)) and e > 120 and
          not (n =~ ~r/gum|confettura|sciropp|cioccolato/) ->
        [candy: "caramelle"]

      has?(tags, ~w(vegetal-yogurts plant-based-yogurts soy-yogurts)) and e < 185 ->
        [yogurt: "yogurt vegetale"]

      has?(tags, ~w(soy-desserts plant-based-desserts)) and e < 200 ->
        [plant_dessert: "dessert vegetale"]

      has?(tags, ~w(potato-crisps crisps potato-chips tortilla-chips puffed-snacks)) and e > 300 ->
        [chips: "snack croccante"]

      has?(tags, ~w(popcorn)) and e > 375 and t =~ ~r/olio|grasso/ ->
        [chips: "popcorn"]

      has?(
        tags,
        ~w(breadsticks crackers-appetizers crackers salty-snacks pretzels rusks crispbreads)
      ) and e > 275 ->
        [crackers: "salatini"]

      has?(tags, ~w(rice-cakes puffed-corn-cakes puffed-rice-cakes puffed-cereal-cakes)) ->
        [cakes: "gallette"]

      has?(tags, ~w(breads sliced-breads sandwich-breads)) and e > 145 and
          not (n =~ ~r/preparato|mix|impasto|pane gratt|precott|cuocere|tortilla|tramezzino con/) ->
        [bread: "pane"]

      has?(tags, ~w(jams fruit-spreads marmalades)) ->
        [jam: "confettura"]

      has?(tags, ~w(peanut-butters nut-butters hazelnut-butters)) and e > 390 ->
        [nut_spread: "crema di frutta a guscio"]

      has?(tags, ~w(breakfast-cereals mueslis granolas)) and e > 220 and
          not (n =~ ~r/preparato|porridge|farina/) ->
        [cereal: "cereali"]

      has?(tags, ~w(cereal-bars fruit-bars protein-bars)) and e > 200 ->
        [bar: "barretta"]

      has?(tags, ~w(dried-fruits dried-apricots raisins dried-figs prunes)) and e > 140 and
          not (n =~ ~r/farin|polvere|mix|guscio/) ->
        [dried_fruit: "frutta essiccata"]

      has?(tags, ~w(fresh-fruits apples oranges pears kiwis clementines)) and e < 120 and
          not (n =~ ~r/sciropp|succo|purea|frullato|limon|cocco/) ->
        [fruit: "frutta fresca"]

      has?(tags, ~w(leaf-salads lettuces lamb-s-lettuces)) and e < 40 ->
        [salad: "insalata"]

      has?(tags, ~w(canned-mushrooms canned-vegetables)) and e < 135 and
          not (n =~ ~r/legum|fagiol|ceci|lenticch|pomodor|olive/) ->
        [seasoned_vegetable: "verdure in conserva"]

      has?(tags, ~w(tomato-pastes)) ->
        [tomato_paste: "concentrato di pomodoro"]

      has?(tags, ~w(tomato-sauces canned-tomatoes tomato-purees tomatoes-and-their-products)) and
        e < 100 and not (n =~ ~r/secc|concentrat|polvere|pizza|zupp|succo/) ->
        [sauce: "pomodoro"]

      has?(tags, ~w(pickles pickled-vegetables)) ->
        [pickled: "sottaceti"]

      has?(tags, ~w(vegetarian-sausages vegan-patties meat-alternatives meat-analogues)) and
        e < 320 and
          not (n =~
                   ~r/affettat|salsa|ragu|ragù|preparato|mix|spezi|polvere|bresaol|mortadell|prosciutt|salame|tofu|seitan|tempeh/) ->
        [patty: "secondo vegetale"]

      has?(tags, ~w(dry-pastas pastas)) and e >= 285 and e < 410 and
          not (n =~ ~r/lasagn|cannellon|noodle|precott|pront|ripiena|sfoglia|brodo|istant|mix/) ->
        [pasta: "pasta"]

      (has?(tags, ~w(canned-legumes canned-lentils canned-chickpeas canned-beans)) or
         (has?(tags, ~w(pulses legume-seeds legumes)) and not (t =~ ~r/\bolio\b/))) and
        e < 180 and not (n =~ ~r/farin|polvere|zupp|crema|minestr|hummus|salsa/) ->
        [legume: "legumi cotti"]

      has?(tags, ~w(hummus houmous)) ->
        [hummus: "hummus"]

      has?(tags, ~w(plant-based-pates vegetable-spreads)) and
          not (n =~ ~r/dolc|cacao|tartufo|pesto/) ->
        [savory_spread: "crema vegetale"]

      true ->
        []
    end
  end

  def classify(_, _, _, _), do: []
end
