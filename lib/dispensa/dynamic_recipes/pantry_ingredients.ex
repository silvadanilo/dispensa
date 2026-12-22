defmodule Dispensa.DynamicRecipes.PantryIngredients do
  @moduledoc """
  Additional culinary forms for the stock-only techniques. These roles go
  through the same product, unit, source and dietary gates as regular roles.
  Ready mixes are not interchangeable with their dry ingredients.
  """
  alias Dispensa.DynamicRecipes.PantryStaples
  @dessert ~r/\b(cacao|cioccolat\w*|vaniglia|caramello|caff[eè]|dolce)\b/u
  @savoury ~r/\b(peperoncino|aglio|cipoll[ae]|salat[ei]|pomodor\w*|rosmarino|basilico|curry|origano|pesto|olive)\b/u

  # Never reuse these roles in a cold dish or as a cooked vegetable.
  def frozen("spinaci millefoglie surgelati", "spinaci", %{
        "unit" => "g",
        "brand" => "Bonduelle",
        "pack" => 750
      }),
      do: [frozen_spinach: "spinaci"]

  def frozen("fantasia di funghi surgelati", "prataioli, geloni, boleti e porcini", %{
        "unit" => "g",
        "brand" => "Valle degli Orti",
        "pack" => 300
      }),
      do: [frozen_mushrooms: "funghi"]

  def frozen(_, _, _), do: []

  def classify(name, ingredients, %{"unit" => "ml"}) do
    cond do
      name == "spremuta di arancia" and ingredients == "arance spremute" ->
        [orange_juice: "spremuta di arancia"]

      name =~ ~r/^(?:bevanda di )?soia(?: protein)? al (?:cioccolato|cacao)$/u and
        ingredients =~ ~r/\bsoia\b/u and ingredients =~ ~r/\bcacao\b/u and
          not Regex.match?(@savoury, ingredients) ->
        [choc_drink: "bevanda di soia al cacao"]

      name in ["avena drink", "avena senza zucchero da 500 ml"] and
        ingredients =~ ~r/\bavena\b/u and ingredients =~ ~r/\bacqua\b/u and
        not Regex.match?(@dessert, ingredients) and
          not Regex.match?(@savoury, ingredients) ->
        [drink: "avena"]

      true ->
        PantryStaples.drinks(name, ingredients)
    end
  end

  def classify(name, ingredients, %{"unit" => "g", "kcal" => kcal} = product)
      when is_number(kcal) do
    cond do
      name in ["gnocchi freschi di patate", "gnocchi di patate fresche"] and
        ingredients =~ ~r/^patate\b/u and ingredients =~ ~r/\b(frumento|fecola|farina)\b/u and
        not Regex.match?(~r/\b(ripien\w*|sugo|condit\w*|pesto|cacao)\b/u, ingredients) and
        kcal >= 100 and kcal < 240 ->
        [gnocchi: "gnocchi di patate"]

      name == "kimchi vegan" and product["brand"] == "KoRo" and product["pack"] == 350 and
          ingredients == "cavolo cinese, salsa di soia senza glutine, spezie e ortaggi" ->
        [kimchi: "kimchi vegano"]

      name == "fave tostate, limone e pepe" and product["brand"] == "KoRo" and
          ingredients == "fave, olio di girasole, sale, limone e pepe" ->
        [roasted_broad_beans: "fave tostate al limone e pepe"]

      name == "i pronti, zuppa di legumi con cereali" and product["barcode"] == "8008703162225" and
        product["pack"] == 300 and product["brand"] == "Pedon" and
        ingredients =~ ~r/^acqua, legumi\b.+\borzo e farro\b/u and kcal < 160 ->
        [soup: "zuppa di legumi con cereali"]

      name == "banane bio, parte edibile" and
          ingredients =~ ~r/^banane(?: biologiche)? senza buccia$/u ->
        [fruit: "banana", banana: "banana"]

      name == "bifidus al limone" and ingredients =~ ~r/\bsoia\b/u and
        ingredients =~ ~r/\bfermenti\b/u and ingredients =~ ~r/\blimone\b/u ->
        [yogurt: "soia fermentata al limone"]

      name == "yosoi al caffè" and ingredients =~ ~r/\bsoia\b/u and
        ingredients =~ ~r/\bfermenti\b/u and ingredients =~ ~r/\bcaffè\b/u ->
        [coffee_yogurt: "soia fermentata al caffè"]

      name =~ ~r/^crispies di soia al cacao(?: \d+%)?$/u and
        ingredients =~ ~r/\bsoia\b/u and ingredients =~ ~r/\bcacao\b/u ->
        [crispies: "crispies di soia al cacao"]

      name == "biscoff originali" and product["brand"] == "Lotus" and
        ingredients =~ ~r/\bfrumento\b/u and ingredients =~ ~r/\bcannella\b/u ->
        [biscuit: "biscotti speziati"]

      name == "bbmix proteico" and
          ingredients == "arachidi, semi di zucca, mandorle e mirtilli essiccati" ->
        [trail_mix: "frutta secca, semi e mirtilli"]

      name == "cioccorito mandorle e banana" and
          ingredients == "ceci e soia al fondente, mandorle, banana, uvetta" ->
        [trail_mix: "mandorle e legumi al fondente"]

      name in ["edamame tostati e salati", "fagioli neri di soia tostati e salati"] and
          ingredients =~ ~r/^soia(?: nera)?, sale e carbonato di sodio$/u ->
        [roasted_soy: name]

      name in ["arachidi in polvere", "burro di arachidi in polvere"] and
          ingredients =~ ~r/^(?:100% )?arachidi(?: tostate)?$/u ->
        [powder: "arachidi in polvere"]

      name in ["cacao amaro in polvere", "cacao amaro"] and
          ingredients =~ ~r/^cacao amaro(?: in polvere)?$/u ->
        [cocoa: "cacao amaro"]

      name == "cacao in polvere fortemente sgrassato fairtrade" and ingredients == "fave di cacao" ->
        [cocoa: "cacao amaro"]

      name == "bottoni di cioccolato fondente" and
          ingredients == "zucchero, pasta e burro di cacao, lecitina di soia e vaniglia" ->
        [chocolate: "cioccolato fondente"]

      name in ["grano saraceno in chicchi", "grano saraceno in chicchi bio"] and
        ingredients =~ ~r/^grano saraceno\b/u and kcal >= 270 ->
        [buckwheat: "grano saraceno"]

      name =~ ~r/^tofu vellutato(?: bio)?$/u and ingredients =~ ~r/\bsoia\b/u and
          not Regex.match?(@savoury, ingredients) ->
        [silken: "tofu vellutato"]

      name =~ ~r/^(?:cioccolato )?fondente (?:excellence )?(?:7\d|8\d|90)%$/u and
        ingredients =~ ~r/\bcacao\b/u and not Regex.match?(@savoury, ingredients) ->
        [chocolate: "cioccolato fondente"]

      ingredients =~ @dessert ->
        []

      name == "la numero uno marinara" and product["brand"] == "Italpizza" and
        product["pack"] == 375 and
          ingredients == "impasto di frumento, pomodoro, origano, aglio e olio" ->
        [marinara: "pizza marinara"]

      product["brand"] == "Kioene" and product["pack"] == 200 and
        name == "mini burger con broccoli, zucchine e carote (4 pezzi)" and
        ingredients =~ ~r/\bbroccoli\b/u and ingredients =~ ~r/\bcarote\b/u ->
        [microwave_burger: "mini burger di verdure"]

      product["brand"] == "Kioene" and product["pack"] == 200 and
        name == "burger alle melanzane" and ingredients =~ ~r/\bmelanzane\b/u ->
        [microwave_burger: name]

      name == "ceci al curry con ortaggi" and ingredients =~ ~r/\bceci\b/u and
        ingredients =~ ~r/\bcocco\b/u and kcal < 160 ->
        [curry: "ceci al curry"]

      name == "insalata di quinoa e piselli" and product["brand"] == "Pedon" and
        ingredients =~ ~r/^quinoa, piselli, mais, carote\b/u and
          kcal < 200 ->
        [quinoa_mix: "quinoa con piselli e mais"]

      name == "tofu rosso bio" and product["brand"] == "KoRo" and product["pack"] == 200 and
        ingredients =~ ~r/\bsoia\b/u and ingredients =~ ~r/\bpomodori\b/u ->
        [herb_tofu: "tofu rosso", ready_tofu: "tofu rosso"]

      name in ["tofu al basilico", "tofu bio alle erbe", "tofu rosso bio"] and
        ingredients =~ ~r/\bsoia\b/u and ingredients =~ ~r/\b(basilico|erbe|pomodori)\b/u ->
        [herb_tofu: String.replace(name, " bio", "")]

      name in [
        "piadina vegan con olio",
        "piadina bio con farina integrale",
        "piadina romagnola riminese all'olio extravergine di oliva"
      ] and
        ingredients =~ ~r/\bfarina\b/u and ingredients =~ ~r/\b(frumento|grano)\b/u ->
        [wrap: "piadina"]

      name in ["falafel con ceci", "falafel con ceci e spinaci", "falafel di ceci"] and
          ingredients =~ ~r/\bceci\b/u ->
        [falafel: "falafel"]

      name == "carciofi grigliati conditi" and ingredients =~ ~r/^carciofi grigliati\b/u ->
        [artichokes: "carciofi grigliati"]

      name == "lievito alimentare in scaglie" and ingredients =~ ~r/\blievito disattivato\b/u ->
        [yeast: "lievito alimentare"]

      name == "preparato secco per ragù" and ingredients =~ ~r/\bpiselli\b/u and
        ingredients =~ ~r/\blenticchie\b/u and kcal >= 270 ->
        [dry_ragu: "preparato per ragù di legumi"]

      name == "spezzatino di piselli secco" and ingredients =~ ~r/^proteine di piselli\b/u and
          kcal >= 270 ->
        [dry_chunks: "bocconcini di piselli"]

      name =~ ~r/^cous cous (?:integrale secco|di mais senza glutine bio|perlato)$/u and
        ingredients =~ ~r/\b(semola|farina|mais|grano)\b/u and kcal >= 270 ->
        [
          couscous:
            name |> String.replace_suffix(" secco", "") |> String.replace_suffix(" bio", "")
        ]

      name =~
        ~r/^(?:zuppa alla toscana(?: con cannellini| con cavolo nero| monoporzione)?|zuppa di lenticchie e fagioli|pasta e fagioli pronta)$/u and
        ingredients =~ ~r/\b(cannellini|lenticchie|borlotti|legumi)\b/u and kcal < 160 ->
        [soup: String.replace_suffix(name, " monoporzione", "")]

      true ->
        PantryStaples.foods(name, ingredients, kcal)
    end
  end

  def classify(_, _, _), do: []
end
