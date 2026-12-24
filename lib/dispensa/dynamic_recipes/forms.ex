defmodule Dispensa.DynamicRecipes.Forms do
  @moduledoc """
  Knowledge base of culinary forms, separate from commercial products.

  Each entry describes a form a cook would recognise ("dry quick grain",
  "vegetable patty", "frozen vegetable") through the Italian name, the
  ingredients, the unit and a plausible nutritional range. A new product that
  matches an entry inherits its roles without editing a recipe or this file.

  `Ingredients` and `PantryIngredients` run first. This module only speaks for
  products they leave without a role. All product gates (vegan rule, source,
  unit, complete ingredients, macros) still apply afterwards.

  An entry needs at least one of its `words` in the name, then every other
  condition. When a form is ambiguous, leave it out: dry pulses that need
  soaking, stoned olives and flours without a verified use have no role.
  """

  @seasoned ~r/\b(aglio|cipoll\w*|spezi\w*|pepe\w*|peperon\w*|pomodor\w*|rosmarino|basilico|curry|origano|pesto|paprika|cumino|tamari|tartufo|senape)\b/u
  @dessert ~r/\b(cacao|cioccolat\w*|vaniglia|caramello)\b/u
  @sweet_roles [
    :bar,
    :choc_cakes,
    :chocolate,
    :compote,
    :cookies,
    :crunchy_fruit,
    :dried_fruit,
    :drink,
    :flakes,
    :fresh_fruit,
    :fruit_powder,
    :nut_spread,
    :nuts,
    :oats,
    :orange_juice,
    :pistachios,
    :plant_dessert,
    :porridge_mix,
    :protein_powder,
    :puffed,
    :puree,
    :sweet_spread,
    :trail_mix,
    :yogurt
  ]
  @sweetened ~r/\b(zuccher\w*|sciropp\w*|agave|cacao|cioccolat\w*|vaniglia|caramello|malto|destrosio|dolcific\w*|sucralosio)\b/u
  @wheat ~r/\b(frumento|grano|semola|segale)\b/u
  @pulses ~r/\b(ceci|soia|lenticchi\w*|pisell\w*|fagiol\w*|cannellini|borlotti|fav[ae]|tofu)\b/u
  @frozen ~r/\b(surgelat\w*|congelat\w*)\b/u
  # Leaves are sold raw too: heating is enough only when the label says so.
  @cooked ~r/\b(al vapore|cott[aeio]|precott[aeio]|lessat[aeio]|al naturale|conservat[aeio]|in scatola|in vetro)\b/u
  # Declared raw, it is never served after a simple warm-up.
  @raw ~r/\b(crud[aeio]|da (cuocere|cucinare|cottura)|preparato per)\b/u
  @heat_only [
    :curry_rice,
    :legume,
    :ready_meal,
    :ready_soup,
    :ready_vegetable,
    :seasoned_vegetable,
    :stewed_legume,
    :vegetable_stew,
    :warm_grain
  ]
  # These labels sell frozen food only, and the name does not always say so.
  @frozen_brands ["Findus", "Orogel", "FRoSTA", "Valle degli Orti"]

  @forms [
    # --- Bread and other starches ready to serve
    %{
      words: ~w(bauletto tramezzino cassetta carré cuor),
      name: ~r/^(pan bauletto|gran tramezzino|pan carr[eé]|pane (in cassetta|cuor di))\b/u,
      with: @wheat,
      without: @seasoned,
      kcal: {220, 320},
      roles: [:bread, :sweet_bread],
      label: "pane morbido in cassetta",
      weekly: true
    },
    %{
      words: ~w(filone pagnotta casereccio semola rustico pugliese),
      name:
        ~r/^(filone (rustico|casereccio)|pagnotta|pane (casereccio|rustico|pugliese|di semola))\b/u,
      with: @wheat,
      without: @seasoned,
      kcal: {220, 330},
      roles: [:bread, :sweet_bread],
      label: "pane rustico",
      weekly: true
    },
    %{
      words: ~w(pane),
      name: ~r/^pane (di|ai) semi\b/u,
      with: ~r/\b(semi|girasole|lino)\b/u,
      without: @seasoned,
      kcal: {220, 400},
      roles: [:bread],
      label: "pane di semi"
    },
    %{
      words: ~w(pita),
      name: ~r/^(pane )?pita\b/u,
      with: @wheat,
      kcal: {220, 320},
      roles: [:bread],
      label: "pane pita"
    },
    %{
      words: ~w(piadina piadine),
      name: ~r/^piadin[ae]\b/u,
      with: @wheat,
      without: @sweetened,
      kcal: {260, 350},
      pack: {180, 400},
      roles: [:wrap],
      label: "piadina"
    },
    %{
      words: ~w(frisella friselle frise),
      name: ~r/^(frisell[ae]|frise)\b/u,
      with: @wheat,
      kcal: {330, 420},
      roles: [:frisella],
      label: "friselle"
    },
    %{
      words: ~w(focaccia pinsa farinata),
      name: ~r/^(focaccia|pinsa|farinata)\b/u,
      with: ~r/\b(frumento|grano|ceci)\b/u,
      kcal: {200, 340},
      roles: [:flatbread],
      label: :first_word
    },
    %{
      words: ~w(cracker crackers grissini grissinetti tarallini taralli schiacciatine),
      name: ~r/\b(cracker|crackers|grissini|grissinetti|tarallini|taralli|schiacciatine)\b/u,
      with: @wheat,
      without: ~r/\b(zucchero|cacao|cioccolat\w*)\b/u,
      kcal: {380, 500},
      roles: [:crackers],
      label: :crackers
    },
    %{
      words: ~w(gallette),
      name: ~r/^gallette\b.*\b(cereali|farro|avena)\b/u,
      with: ~r/\b(riso|mais|farro|avena)\b/u,
      without: ~r/\b(zucchero|cacao|cioccolat\w*|curcuma)\b/u,
      kcal: {340, 420},
      roles: [:cakes],
      label: "gallette ai cereali"
    },
    %{
      words: ~w(gallette),
      name: ~r/^gallette\b.*\b(lenticchie|legumi|ceci|patate|salate|pop)\b/u,
      without: ~r/\b(cacao|cioccolat\w*)\b/u,
      kcal: {330, 420},
      roles: [:crackers],
      label: "gallette salate"
    },
    %{
      words: ~w(gallette),
      name: ~r/^gallette\b.*\b(cioccolato|fondente)\b/u,
      with: ~r/\bcacao\b/u,
      kcal: {430, 540},
      roles: [:choc_cakes],
      label: "gallette al cioccolato"
    },
    %{
      words: ~w(chips cornetti triangolini croccanti snack ceciri cecirì),
      name:
        ~r/^(chips di (lenticchie|ceci|legumi|piselli)|cornetti di (lenticchie|piselli|ceci)|triangolini\b.*legumi|legumi croccanti|cecir[iì]\b|.*\bceci croccanti)/u,
      with: @pulses,
      kcal: {380, 510},
      roles: [:chips],
      label: "sfogliatine di legumi"
    },
    %{
      words: ~w(biscotti),
      name: ~r/^biscotti\b/u,
      with: @wheat,
      kcal: {400, 520},
      roles: [:cookies],
      label: "biscotti"
    },

    # --- Dry starches. The energy range separates them from cooked forms.
    %{
      words:
        ~w(anelli trofie tortiglioni orecchiette conchiglie linguine bucatini tagliatelle casarecce caserecce cavatappi fettuccine bavette ziti paccheri eliche lumache gnocchetti gnocchi strozzapreti cavatelli maccheroni mezze penne fusilli spaghetti rigatoni pasta farfalle sedani sedanini tubetti reginette mafaldine vermicelli),
      name:
        ~r/^(?!.*\b(fresc\w*|ripien\w*|pront\w*|verdur\w*|patate|sugo|e (fagioli|ceci|lenticchie))\b)/u,
      with:
        ~r/^(semola (integrale )?di grano (duro|saraceno)( biologic[oa])?[, e]*(acqua)?\.?$|(farina|semola) (integrale )?di (grano|frumento|lenticchi\w*|ceci|pisell\w*)|grano (duro|saraceno))/u,
      without: ~r/\b(uov\w*|patate|pomodor\w*)\b/u,
      kcal: {325, 385},
      roles: [:pasta],
      label: :clean,
      weekly: true
    },
    %{
      words: ~w(corallini acini stelline ditalini risoni tempestina quadrucci filini),
      with: ~r/\b(semola|grano duro)\b/u,
      kcal: {325, 385},
      roles: [:small_pasta],
      weekly: true,
      label: "pastina"
    },
    %{
      words: ~w(tortelloni tortellini ravioli tortelli),
      with: ~r/\b(grano|semola|frumento)\b/u,
      kcal: {180, 330},
      roles: [:filled_pasta],
      label: :first_word
    },
    %{
      words: ~w(bulgur quinoa miglio),
      name: ~r/^(bulgur|quinoa|miglio)\b(?!.*\b(soffiat\w*|pront\w*|vapore|e quinoa)\b)/u,
      without: @seasoned,
      kcal: {320, 410},
      roles: [:dry_grain],
      label: :first_word
    },
    %{
      words: ~w(farro orzo riso),
      name:
        ~r/^(farro (perlato|semiperlato)|orzo perlato|riso (per sushi|arborio|carnaroli|parboiled|originario|ribe|roma|thai|jasmine))\b/u,
      without: @seasoned,
      kcal: {320, 390},
      roles: [:dry_grain],
      label: :first_word
    },
    %{
      words: ~w(cereali),
      name: ~r/\bcereali e legumi\b/u,
      with: ~r/\b(orzo|farro)\b.*\blenticchie\b/u,
      without: @seasoned,
      kcal: {320, 390},
      roles: [:dry_grain],
      label: "cereali e legumi misti"
    },
    %{
      words: ~w(integrale integrali),
      name: ~r/^riso\b.*\bintegrale\b/u,
      with: ~r/\briso\b/u,
      without: @seasoned,
      kcal: {320, 390},
      roles: [:slow_grain],
      label: "riso integrale"
    },
    %{
      words: ~w(polenta),
      name: ~r/^polenta\b/u,
      with: ~r/\bmais\b/u,
      without: @seasoned,
      kcal: {320, 390},
      roles: [:polenta],
      label: "polenta"
    },
    %{
      words: ~w(bulgur),
      name: ~r/^bulgur e quinoa$/u,
      with: ~r/\bacqua\b/u,
      without: @seasoned,
      kcal: {110, 220},
      roles: [:warm_grain],
      label: "bulgur e quinoa"
    },
    %{
      words: ~w(riso),
      name: ~r/\briso al curry$/u,
      with: ~r/\bacqua\b/u,
      kcal: {110, 220},
      roles: [:curry_rice],
      label: "riso al curry"
    },
    %{
      words: ~w(patate),
      name: ~r/^patate\b.*\bprefritte\b/u,
      with: ~r/^patate\b/u,
      kcal: {70, 190},
      frozen: :any,
      roles: [:oven_potatoes],
      label: "patate al forno"
    },

    # --- Pulses. A dry weight never enters a role meant for drained ones.
    %{
      words: ~w(ceci),
      name: ~r/^ceci (reidratati|lessati|precotti)\b/u,
      with: ~r/\bceci\b.*\b(acqua|sale)\b/u,
      without: @seasoned,
      kcal: {70, 190},
      roles: [:pulse, :legume],
      label: "ceci",
      weekly: true
    },
    %{
      words: ~w(cannellini),
      name: ~r/^(fagioli )?cannellini\b(?!.*\bsecch\w*)/u,
      with: ~r/\b(acqua|sale)\b/u,
      without: @seasoned,
      kcal: {60, 170},
      roles: [:legume],
      label: "cannellini",
      weekly: true
    },
    %{
      words: ~w(borlotti),
      name: ~r/^(fagioli )?borlotti\b(?!.*\bsecch\w*)/u,
      with: ~r/\b(acqua|sale)\b/u,
      without: @seasoned,
      kcal: {60, 170},
      roles: [:legume],
      label: "borlotti",
      weekly: true
    },
    %{
      words: ~w(spagna),
      name: ~r/^fagioli (bianchi )?di spagna\b(?!.*\bsecch\w*)/u,
      with: ~r/\b(acqua|sale)\b/u,
      without: @seasoned,
      kcal: {60, 170},
      roles: [:legume],
      label: "fagioli bianchi",
      weekly: true
    },
    %{
      words: ~w(lupini),
      with: ~r/\blupini\b/u,
      without: @seasoned,
      kcal: {70, 170},
      roles: [:lupini],
      label: "lupini"
    },
    %{
      words: ~w(fagioli lenticchie frijoles ceci),
      name: ~r/^(fagioli|lenticchie|frijoles|ceci)\b(?!.*\bsecch\w*)/u,
      with: ~r/\b(fagioli|lenticchie|ceci)\b.*\bpomodor\w*/u,
      kcal: {60, 150},
      roles: [:stewed_legume],
      label: :stewed
    },
    %{
      words: ~w(lenticchie),
      name: ~r/^lenticchie (gialle|rosse)\b/u,
      without: @seasoned,
      kcal: {300, 380},
      roles: [:split_lentils],
      label: "lenticchie decorticate"
    },
    %{
      words: ~w(lenticchie),
      name: ~r/^lenticchie (marroni|nere|verdi|secche)\b/u,
      without: @seasoned,
      kcal: {290, 380},
      roles: [:dry_lentils],
      label: "lenticchie"
    },
    %{
      words: ~w(farina),
      name: ~r/^farina di ceci\b/u,
      with: ~r/\bceci\b/u,
      kcal: {320, 400},
      roles: [:chickpea_flour],
      label: "farina di ceci"
    },

    # --- Vegetable proteins
    %{
      words:
        ~w(burger cotolette cotoletta minicotolette polpette polpettine crocchette hamburger medaglioni),
      name:
        ~r/\b(burger|hamburger|cotolett[ae]|minicotolette|polpett\w*|crocchette|medaglioni)\b/u,
      with: @pulses,
      kcal: {140, 310},
      pack: {120, 300},
      frozen: :any,
      roles: [:patty],
      label: :patty
    },
    %{
      words: ~w(straccetti scaglie bocconcini sfilacci),
      with: @pulses,
      kcal: {110, 270},
      protein: 12,
      roles: [:strips],
      label: "straccetti vegetali"
    },
    %{
      words: ~w(affettato fettine),
      name: ~r/^(affettato|fettine) (vegan\w*|vegetal\w*)/u,
      kcal: {110, 280},
      protein: 12,
      roles: [:slices],
      label: "affettato vegetale"
    },
    %{
      words: ~w(bocconcini straccetti spezzatino granulare ragù),
      name: ~r/^(bocconcini|straccetti|spezzatino|granulare|ragù)\b/u,
      with: @pulses,
      kcal: {310, 420},
      protein: 45,
      roles: [:textured_protein],
      label: :textured
    },
    %{
      words: ~w(proteine),
      name: ~r/^proteine\b/u,
      with: ~r/\bproteine\b/u,
      kcal: {320, 430},
      protein: 65,
      roles: [:protein_powder],
      label: :protein_powder
    },

    # --- Vegetables: ready, preserved and frozen do not share a method.
    %{
      words: ~w(spinaci bieta bietole coste cicoria),
      name: ~r/^(spinaci|bieta|bietole|coste|cicoria)\b/u,
      cooked: true,
      kcal: {10, 100},
      roles: [:ready_vegetable],
      label: :first_word
    },
    %{
      words: ~w(misto mix ortaggi verdure),
      name: ~r/^((misto|mix) (di )?)?(ortaggi|verdure)\b/u,
      with:
        ~r/\b(carot\w*|zucchin\w*|fagiolin\w*|broccol\w*|cavolfior\w*|peperon\w*|melanzan\w*)\b/u,
      without: ~r/\b(aceto|grano|semola|riso)\b/u,
      cooked: true,
      kcal: {10, 100},
      roles: [:ready_vegetable],
      label: "verdure miste"
    },
    %{
      words: ~w(funghi),
      name: ~r/\bfunghi (trifolati|conditi)\b/u,
      with: ~r/\bolio?\b|\boli\b/u,
      kcal: {20, 130},
      frozen: true,
      roles: [:seasoned_mushrooms],
      label: "funghi conditi"
    },
    %{
      words: ~w(funghi),
      name: ~r/^misto funghi\b/u,
      with: ~r/\b(champignon|porcini|prataiol\w*)\b/u,
      without: ~r/\b(oli|olio|aglio)\b/u,
      kcal: {10, 60},
      frozen: true,
      roles: [:frozen_mushrooms],
      label: "funghi"
    },
    %{
      words: ~w(purè pure),
      name: ~r/^preparato per pur[eè]\b/u,
      with: ~r/\b(patat\w*|legumi)\b/u,
      without: ~r/\b(latte|burro)\b/u,
      kcal: {300, 400},
      roles: [:mash],
      label: "purè"
    },
    %{
      words: ~w(zucca),
      name: ~r/^purea di zucca\b/u,
      with: ~r/^zucca\b/u,
      kcal: {15, 70},
      roles: [:ready_vegetable],
      label: "purea di zucca"
    },
    %{
      words: ~w(champignon champignons carciofi funghi trifolati grigliate grigliati),
      name:
        ~r/^(champignons?|carciofi|funghi|zucchine|melanzane|peperoni) (trifolat[ei]|grigliat[ei])\b/u,
      kcal: {20, 200},
      roles: [:seasoned_vegetable],
      label: :clean
    },
    %{
      words: ~w(ratatouille caponata peperonata),
      name: ~r/^(ratatouille|caponata|peperonata)\b/u,
      kcal: {25, 160},
      roles: [:vegetable_stew],
      label: :first_word
    },
    %{
      words: ~w(crauti),
      name: ~r/^crauti\b/u,
      with: ~r/\bcavolo\b/u,
      kcal: {10, 60},
      roles: [:pickled],
      label: "crauti"
    },
    %{
      words: ~w(peperoni giardiniera insalata),
      name: ~r/^(peperoni\b.*\baceto|giardiniera|.*\bper insalata di riso)\b/u,
      with: ~r/\baceto\b/u,
      kcal: {10, 80},
      roles: [:pickled],
      label: "verdure all’aceto"
    },
    %{
      words:
        ~w(iceberg lattuga lattughino songino valeriana rucola insalata armonioso misticanza),
      name:
        ~r/^(cuori di iceberg|iceberg|lattug\w*|songino|valeriana|rucola|misticanza|.*\bmix armonioso)\b/u,
      with: ~r/^(lattug\w*|songino|valeriana|rucola|insalat\w*|misticanza)/u,
      kcal: {5, 40},
      roles: [:salad],
      label: "insalata"
    },
    %{
      words:
        ~w(broccoli champignon carciofo carciofi zucca zucchine fagiolini piselli contorno tris misto spinaci cavolfiore peperoni
           fantasia),
      name:
        ~r/^(broccoli|champignon|cuori di carciofo|carciofi|zucca|zucchine|fagiolini|piselli|contorno|tris|misto|spinaci|cavolfiore|peperoni|fantasia di funghi)\b/u,
      frozen: true,
      with:
        ~r/\b(spinac\w*|broccol\w*|champignon\w*|prataiol\w*|funghi|carciof\w*|zucc\w*|fagiolin\w*|pisell\w*|carot\w*|peperon\w*|melanzan\w*|cavol\w*)\b/u,
      kcal: {10, 130},
      roles: [:frozen_vegetable],
      label: :frozen_vegetable
    },

    # --- Soups. A frozen or raw mix simmers in water, a fresh one is heated.
    %{
      words: ~w(minestrone minestra zuppa passato vellutata crema pasta pomodorata ribollita),
      name:
        ~r/^(minestr\w+|zuppa|passato di verdure|vellutata|ribollita|pomodorata|crema di (zucca|ceci|legumi|verdure|lenticchie|piselli)|pasta e (fagioli|ceci|lenticchie))\b/u,
      # Salt alone does not tell a soup from a seasoned raw mix.
      with: ~r/\b(acqua|olio|passata|brodo)\b/u,
      kcal: {15, 130},
      roles: [:ready_soup],
      label: :clean
    },
    %{
      words: ~w(minestrone zuppa vellutata minestra),
      name: ~r/^(minestr\w+|zuppa|vellutata)\b/u,
      kcal: {15, 130},
      frozen: :any,
      roles: [:soup_mix],
      label: :clean
    },

    # --- Meals sold ready to eat or to heat
    %{
      words: ~w(lunch insalata couscous cous mix bulgur),
      name:
        ~r/^(lunch box|insalata (con|di) (ceci|lenticchie|riso|farro|cous|quinoa)|i pronti, insalata|cous ?cous con|mix\b.*\b(fagioli|legumi|quinoa)|bulgur\b.*\bolive)/u,
      with: ~r/\b(couscous|cous cous|bulgur|riso|quinoa|farro|semola|lenticchie|linsen)\b/u,
      kcal: {110, 270},
      pack: {180, 320},
      roles: [:ready_meal],
      label: :ready_meal
    },

    # --- Sauces and seasonings
    %{
      words: ~w(pelati polpa polposissimo pomodorini),
      name: ~r/\b(pelati|polpa finissima di pomodoro|pomodorini\b.*\bsucco)\b/u,
      with: ~r/^pomodor\w*/u,
      without: ~r/\b(aglio|cipoll\w*|olio|zucchero)\b/u,
      kcal: {12, 50},
      roles: [:sauce],
      label: "pomodoro",
      weekly: true
    },
    %{
      words: ~w(concentrato),
      name: ~r/\bconcentrato di pomodoro\b/u,
      with: ~r/^pomodoro concentrato\b/u,
      kcal: {60, 130},
      roles: [:tomato_paste],
      label: "concentrato di pomodoro"
    },
    %{
      words: ~w(sugo),
      name: ~r/\bsugo\b/u,
      with: ~r/\bpomodor\w*/u,
      kcal: {120, 450},
      roles: [:rich_sauce],
      label: :sauce_name
    },
    %{
      words: ~w(messicana),
      name: ~r/^salsa messicana\b/u,
      kcal: {30, 120},
      roles: [:salsa],
      label: "salsa messicana"
    },
    %{
      words: ~w(pesto),
      name: ~r/^pesto\b/u,
      with: ~r/\b(oli[ov]\w*|girasole)\b/u,
      kcal: {150, 750},
      roles: [:pesto],
      label: :pesto
    },
    %{
      words: ~w(olive barbabietola mango paté patè funghi spalmabile),
      name: ~r/^(crema (di olive|spalmabile)|pat[eéè] di (funghi|olive|carciofi)|spalmabile)\b/u,
      without: ~r/\b(zucchero|cacao)\b/u,
      kcal: {150, 520},
      roles: [:savory_spread],
      label: :spread
    },
    %{
      words: ~w(maionese),
      name: ~r/^maionese (vegan\w*|vegetal\w*)/u,
      with: ~r/\bolio\b/u,
      kcal: {200, 750},
      roles: [:mayo],
      label: "maionese vegetale"
    },
    %{
      words: ~w(soia),
      unit: "ml",
      name: ~r/^salsa di soia\b/u,
      with: ~r/\bsoia\b/u,
      roles: [:soy_sauce],
      label: "salsa di soia",
      weekly: true
    },
    %{
      words: ~w(crema panna),
      unit: "ml",
      name: ~r/^(crema da cucina|panna (vegetale|da cucina))\b/u,
      with: ~r/\b(soia|avena|riso)\b/u,
      kcal: {90, 300},
      roles: [:cooking_cream],
      weekly: true,
      label: "crema da cucina vegetale"
    },
    %{
      words: ~w(secchi),
      name: ~r/^pomodori secchi\b/u,
      with: ~r/\bpomodori secchi\b/u,
      kcal: {120, 600},
      roles: [:sundried_tomato],
      label: "pomodori secchi"
    },
    %{
      words: ~w(porcini),
      name: ~r/\bporcini secchi\b/u,
      with: ~r/\bporcini\b/u,
      kcal: {200, 380},
      roles: [:dried_mushrooms],
      label: "porcini"
    },
    %{
      words: ~w(hummus),
      name: ~r/^hummus in polvere\b/u,
      with: ~r/\bceci\b/u,
      kcal: {320, 480},
      roles: [:hummus_powder],
      label: "hummus in polvere"
    },

    # --- Nuts, seeds and sweet spreads
    %{
      words: ~w(mandorle noci nocciole arachidi),
      name: ~r/^(maxi scorta, )?(mandorle|noci|nocciole|arachidi)\b(?!.*\b(salat\w*|polvere)\b)/u,
      with: ~r/^(mandorle|gherigli di noce|noci( del brasile)?|nocciole|arachidi)\.?$/u,
      kcal: {540, 740},
      roles: [:nuts],
      label: :nut
    },
    %{
      words: ~w(pistacchi pistacchio),
      name: ~r/^(pistacchi|granella di pistacchio)\b/u,
      with: ~r/^pistacchi$/u,
      kcal: {540, 680},
      roles: [:pistachios],
      label: "pistacchi"
    },
    %{
      words: ~w(anacardi mandorle noci arachidi mix protein),
      name: ~r/^(anacardi con|(mandorle|noci|arachidi)\b.*\bsalat\w*|mix proteico|protein mix)/u,
      with: ~r/\b(anacardi|mandorle|noci|arachidi)\b/u,
      kcal: {480, 740},
      roles: [:savory_nuts],
      label: "frutta secca salata"
    },
    %{
      words: ~w(mix),
      name: ~r/\bmix di frutta secca ed essiccata$/u,
      kcal: {400, 680},
      roles: [:trail_mix],
      label: "frutta secca ed essiccata"
    },
    %{
      words: ~w(semi sesamo),
      name:
        ~r/^(semi (di (zucca|girasole|canapa|chia|lino|sesamo)|macinati)|sesamo|mix di semi( bio)?$|mix di semi per topping$)\b/u,
      without: ~r/\b(sale|pomodoro|aglio|salsa|cocco)\b/u,
      kcal: {440, 700},
      roles: [:seeds],
      label: :seeds
    },
    %{
      words: ~w(semi),
      name:
        ~r/^(semi di (zucca|girasole)\b.*\bsalati|mix di semi per (insalate|topping al pomodoro))/u,
      kcal: {440, 700},
      roles: [:savory_seeds],
      label: "semi salati"
    },
    %{
      words: ~w(crema amandino),
      name:
        ~r/^(crema (pura )?(di )?(mandorle|nocciole|arachidi|semi di girasole|canapa|anacardi|pistacchi\w*)|amandino)\b/u,
      without: ~r/\b(zuccher\w*|sciropp\w*|cacao|vaniglia|olio)\b/u,
      kcal: {540, 710},
      roles: [:nut_spread],
      label: :nut_spread
    },
    %{
      words: ~w(crema cremanovi nutella spalmabile),
      name:
        ~r/^(crema (fondente|di datteri|alle nocciole|spalmabile al cacao)|cremanovi|nutella)\b/u,
      with: ~r/\b(cacao|datteri)\b/u,
      kcal: {350, 580},
      roles: [:sweet_spread],
      label: :sweet_spread
    },
    %{
      words: ~w(fiordifrutta confettura marmellata composta poesie frutta),
      name:
        ~r/^(fiordifrutta|confettura|marmellata|composta|poesie di frutta|crema di frutta)\b/u,
      with: ~r/\b(pectina|zucchero|succo)\b/u,
      without: @seasoned,
      kcal: {90, 290},
      roles: [:compote],
      label: "confettura"
    },

    # --- Fruit
    %{
      words:
        ~w(kiwi arance arancia pera pere pesche fragole uva mirtilli mandarini clementine ananas),
      name:
        ~r/^(kiwi|aranc[ea]|per[ae]|pesche|fragole|uva|mirtilli|mandarini|clementine|ananas)\b(?!.*\b(secc\w*|liofilizzat\w*|essiccat\w*|soffiat\w*|sciroppat\w*|polvere|purea)\b)/u,
      without: ~r/\b(zucchero|acqua|olio|sciropp\w*|polvere)\b/u,
      kcal: {25, 80},
      weekly: true,
      roles: [:fresh_fruit],
      label: :first_word
    },
    %{
      words: ~w(frullata mango mirtilli),
      name: ~r/^(frutta frullata|purea di (mango|mirtilli|frutta))\b/u,
      without: ~r/\b(zucchero|sciropp\w*)\b/u,
      kcal: {35, 100},
      roles: [:puree],
      label: :puree
    },
    %{
      words: ~w(prugne prugna ananas albicocche uvetta fichi datteri mirtilli banana),
      name:
        ~r/^(prugne|viva la prugna|ananas morbido|albicocche|uvetta|fichi|datteri tritati|snack ai mirtilli|chips di banana)\b/u,
      kcal: {200, 540},
      roles: [:dried_fruit],
      label: :dried_fruit
    },
    %{
      words: ~w(liofilizzato liofilizzata liofilizzati liofilizzate soffiato),
      name:
        ~r/^(ananas|amarene|mela|mele|lamponi|fragole|mango|pesche|frutti di bosco|mirtilli)\b(?!.*\bpolvere\b).*\b(liofilizzat\w*|soffiat\w*)\b/u,
      without: ~r/\b(zucchero|olio)\b/u,
      kcal: {270, 410},
      roles: [:crunchy_fruit],
      label: :crunchy_fruit
    },
    %{
      words: ~w(polvere),
      name: ~r/^(fragole|lamponi|mango|mirtilli)\b.*\bpolvere\b/u,
      without: ~r/\b(zucchero|olio)\b/u,
      kcal: {270, 410},
      roles: [:fruit_powder],
      label: :fruit_powder
    },

    # --- Breakfast bases
    %{
      words: ~w(yosoi yogurt soia),
      name: ~r/^(yosoi|yogurt (di |alla )?soia|soia fermentata)\b(?!.*\bcaff)/u,
      with: ~r/\bsoia\b.*\bfermenti\b/u,
      without: ~r/\b(cacao|cioccolat\w*|caff[eè])\b/u,
      kcal: {35, 120},
      roles: [:yogurt],
      label: :yogurt
    },
    %{
      words: ~w(dessert cocco vaniglia crème yogurt),
      name: ~r/^(dessert|la crème|alternativa allo yogurt|cocco e)\b/u,
      with: ~r/\b(cocco|soia)\b/u,
      kcal: {60, 160},
      roles: [:plant_dessert],
      label: :plant_dessert
    },
    %{
      words: ~w(mandorla soia avena barista bevanda drink vegetale),
      unit: "ml",
      name:
        ~r/^(mandorla|soia drink|barista|bevanda|questo è vegetale)\b(?!.*\b(cacao|cioccolat\w*|vaniglia|melagrana)\b)/u,
      with: ~r/^acqua\b.*\b(mandorle|soia|avena|riso)\b/u,
      without: ~r/\b(cacao|cioccolat\w*|vaniglia|caff[eè])\b/u,
      kcal: {10, 75},
      roles: [:drink],
      label: :drink
    },
    %{
      words: ~w(arancia),
      unit: "ml",
      name: ~r/^(le spremute, )?succo (di |d')arancia\b/u,
      with: ~r/^succo di arancia( puro)?$/u,
      roles: [:orange_juice],
      label: "succo di arancia"
    },
    %{
      words: ~w(fiocchi),
      name: ~r/\bfiocchi (di |d')avena\b/u,
      with: ~r/^(avena in fiocchi|fiocchi (di |d')avena|avena)$/u,
      kcal: {330, 410},
      roles: [:oats],
      label: "avena",
      weekly: true
    },
    %{
      words: ~w(fiocchi),
      name: ~r/^fiocchi di (grano saraceno|riso|soia|farro|orzo)\b/u,
      without: @sweetened,
      kcal: {320, 430},
      roles: [:flakes],
      label: :flakes
    },
    %{
      words: ~w(porridge),
      name: ~r/^porridge\b/u,
      with: ~r/\bavena\b/u,
      kcal: {320, 430},
      roles: [:porridge_mix],
      label: "preparato per porridge"
    },
    %{
      words: ~w(soffiato soffiata),
      name: ~r/\b(amaranto|miglio|grano saraceno|riso|farro|quinoa) soffiat[oa]\b/u,
      without: @sweetened,
      kcal: {340, 410},
      roles: [:puffed],
      label: :puffed
    },
    %{
      words: ~w(cereali),
      name: ~r/^cereali proteici\b/u,
      with: ~r/^proteine di (soia|piselli)\b/u,
      kcal: {340, 420},
      roles: [:puffed],
      label: "cereali proteici"
    },
    %{
      words: ~w(barretta bar),
      name: ~r/^(barretta|.*\bprotein bar)\b/u,
      kcal: {330, 520},
      pack: {25, 70},
      roles: [:bar],
      label: "barretta"
    },
    %{
      words: ~w(cioccolato fondente gocce),
      name: ~r/\b(cioccolato fondente|fondente (100|9\d|8\d|7\d)%|gocce di fondente)/u,
      with: ~r/\b(cacao)\b/u,
      without: ~r/\b(riso|soia)\b(?<!lecitina di soia)/u,
      kcal: {480, 640},
      roles: [:chocolate],
      label: "cioccolato fondente"
    }
  ]

  @indexed @forms
           |> Enum.with_index()
           |> Enum.flat_map(fn {form, i} -> Enum.map(form.words, &{&1, i}) end)
           |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  @by_index @forms |> Enum.with_index() |> Map.new(fn {form, i} -> {i, form} end)

  @doc "The described forms, for tests and documentation."
  def all, do: @forms

  @doc """
  Roles for a normalized (lower case, trimmed) name and ingredient list.
  `weekly` keeps only the forms verified for the menu that includes shopping.
  """
  def classify(name, ingredients, food, weekly \\ false) do
    case find(name, ingredients, food) do
      nil -> []
      form when weekly and not is_map_key(form, :weekly) -> []
      form -> for role <- form.roles, do: {role, label(form.label, name, ingredients)}
    end
  end

  # Look only at the entries sharing a word with the name: the cost does not
  # grow with the size of the knowledge base.
  defp find(name, ingredients, food) do
    ~r/[^\p{L}\d]+/u
    |> Regex.split(name, trim: true)
    |> Enum.flat_map(&Map.get(@indexed, &1, []))
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.find_value(fn i ->
      form = @by_index[i]
      if matches?(form, name, ingredients, food), do: form
    end)
  end

  defp matches?(form, name, ingredients, food) do
    frozen = food["brand"] in @frozen_brands or Regex.match?(@frozen, name <> " " <> ingredients)

    food["unit"] == Map.get(form, :unit, "g") and
      matches?(form[:name], name) and matches?(form[:with], ingredients) and
      not (form[:without] != nil and Regex.match?(form.without, ingredients)) and
      ready?(form, name <> " " <> ingredients) and
      Map.get(form, :frozen, false) in [frozen, :any] and flavour_fits?(form, ingredients) and
      within?(food["kcal"], form[:kcal]) and within?(food["pack"], form[:pack]) and
      (is_nil(form[:protein]) or
         (is_number(food["protein"]) and food["protein"] >= form.protein))
  end

  defp ready?(form, text) do
    (not Map.get(form, :cooked, false) or Regex.match?(@cooked, text)) and
      not (Enum.any?(form.roles, &(&1 in @heat_only)) and Regex.match?(@raw, text))
  end

  # The ingredients can contradict the form on the front: garlic in an almond
  # cream or cocoa in a pasta. A bar is eaten on its own, whatever its recipe.
  defp flavour_fits?(%{roles: [:bar]}, _), do: true

  defp flavour_fits?(%{roles: [role | _]}, ingredients) do
    if role in @sweet_roles,
      do: not Regex.match?(@seasoned, ingredients),
      else: not Regex.match?(@dessert, ingredients)
  end

  defp matches?(nil, _), do: true
  defp matches?(regex, text), do: Regex.match?(regex, text)

  defp within?(_, nil), do: true
  defp within?(value, {low, high}), do: is_number(value) and value >= low and value <= high

  # Labels end up in titles and steps, so they name the food and not the brand.
  defp label(text, _, _) when is_binary(text), do: text

  defp label(:clean, name, _) do
    name
    |> String.replace(~r/^(dedicato|top|al bronzo), /u, "")
    |> String.replace(" del casale", "")
    |> String.replace(~r/\s*[,(].*$/u, "")
    |> String.replace(
      ~r/\s+(bio|biologic[oaie]|surgelat[oaie]|n[.°] ?\d+|n°\d+|dedicato)(?=\s|$)/u,
      ""
    )
    |> String.trim()
  end

  defp label(:first_word, name, _), do: name |> String.split(~r/[\s,]+/u) |> hd()

  defp label(:crackers, name, _) do
    cond do
      name =~ "tarall" -> "tarallini"
      name =~ "griss" -> "grissini"
      true -> "cracker"
    end
  end

  defp label(:stewed, name, _) do
    cond do
      name =~ "lenticchie" -> "lenticchie al pomodoro"
      name =~ "ceci" -> "ceci al pomodoro"
      name =~ ~r/neri|messican/u -> "fagioli neri al pomodoro"
      true -> "fagioli al pomodoro"
    end
  end

  defp label(:patty, name, _) do
    cond do
      name =~ "cotolett" -> "cotolette vegetali"
      name =~ "polpett" -> "polpette vegetali"
      name =~ "crocchett" -> "crocchette vegetali"
      true -> "burger vegetale"
    end
  end

  defp label(:textured, name, _) do
    case name |> String.split() |> hd() do
      word when word in ~w(bocconcini straccetti) -> word <> " vegetali reidratati"
      "spezzatino" -> "spezzatino vegetale"
      _ -> "granulare vegetale"
    end
  end

  defp label(:protein_powder, name, _) do
    cond do
      name =~ ~r/cioccolat|cacao/u -> "proteine al cioccolato"
      name =~ "vaniglia" -> "proteine alla vaniglia"
      true -> "proteine vegetali"
    end
  end

  defp label(:frozen_vegetable, name, _) do
    cond do
      name =~ "broccoli" -> "broccoli"
      name =~ ~r/champignon|funghi/u -> "funghi"
      name =~ "carciof" -> "carciofi"
      name =~ "zucchine" -> "zucchine"
      name =~ "zucca" -> "zucca"
      name =~ "piselli e carote" -> "piselli e carote"
      name =~ "piselli" -> "piselli"
      name =~ "spinaci" -> "spinaci"
      true -> "verdure miste"
    end
  end

  defp label(:ready_meal, name, _) do
    cond do
      name =~ "insalata di riso" -> "insalata di riso e verdure"
      name =~ ~r/cous ?cous/u -> "cous cous con verdure e legumi"
      name =~ "bulgur" -> "insalata di bulgur"
      name =~ "quinoa" -> "quinoa con legumi"
      name =~ "lenticchie" -> "insalata di lenticchie"
      true -> "insalata di cereali e legumi"
    end
  end

  defp label(:sauce_name, name, _) do
    cond do
      name =~ ~r/porcini|funghi/u -> "sugo ai funghi"
      name =~ "basilico" -> "sugo al basilico"
      true -> "sugo di pomodoro"
    end
  end

  defp label(:pesto, name, _) do
    cond do
      name =~ "pistacchi" -> "pesto di pistacchi"
      name =~ "finocchietto" -> "pesto di finocchietto"
      name =~ "calabrese" -> "pesto alla calabrese"
      name =~ "rosso" -> "pesto rosso"
      true -> "pesto"
    end
  end

  # The steps refer to the spread with a feminine article.
  defp label(:spread, name, _) do
    cond do
      name =~ "olive" -> "crema di olive"
      name =~ "barbabietola" -> "crema di barbabietola"
      name =~ "mango" -> "crema al mango e curry"
      name =~ "funghi" -> "crema di funghi"
      name =~ "mandorle" -> "crema spalmabile di mandorle"
      true -> "crema salata"
    end
  end

  defp label(:nut, name, _) do
    cond do
      name =~ "brasile" -> "noci del Brasile"
      name =~ "mandorle" -> "mandorle"
      name =~ "nocciole" -> "nocciole"
      name =~ "arachidi" -> "arachidi"
      true -> "noci"
    end
  end

  defp label(:seeds, name, _) do
    case Regex.run(~r/(zucca|girasole|canapa|chia|lino|sesamo)/u, name) do
      [_, "sesamo"] -> "sesamo"
      [_, seed] -> if name =~ "macinati bio con", do: "semi misti", else: "semi di " <> seed
      nil -> "semi misti"
    end
  end

  defp label(:nut_spread, name, _) do
    cond do
      name =~ "arachidi" -> "crema di arachidi salata"
      name =~ "girasole" -> "crema di semi di girasole"
      name =~ "canapa" -> "crema di canapa"
      name =~ "mango" -> "crema di mandorle e mango"
      name =~ "nocciole" -> "crema di nocciole"
      true -> "crema di mandorle"
    end
  end

  defp label(:sweet_spread, name, _),
    do: if(name =~ "datteri", do: "crema di datteri", else: "crema al cacao")

  defp label(:puree, name, _) do
    cond do
      name =~ "mango" -> "purea di mango"
      name =~ "mirtill" -> "purea di mela e mirtilli"
      name =~ "mela" -> "purea di mela"
      true -> "purea di frutta"
    end
  end

  defp label(:dried_fruit, name, _) do
    cond do
      name =~ "prugn" -> "prugne secche"
      name =~ "ananas" -> "ananas essiccato"
      name =~ "mirtilli" -> "mirtilli rossi essiccati"
      name =~ "banana" -> "banana croccante"
      name =~ "datteri" -> "datteri a pezzetti"
      true -> name |> String.split() |> hd()
    end
  end

  defp label(:crunchy_fruit, name, _) do
    if name =~ "frutti di bosco",
      do: "frutti di bosco croccanti",
      else: (name |> String.split() |> hd()) <> " in pezzi croccanti"
  end

  defp label(:fruit_powder, name, _), do: (name |> String.split() |> hd()) <> " in polvere"

  defp label(:yogurt, name, _) do
    cond do
      name =~ "mirtill" -> "soia fermentata ai mirtilli"
      name =~ "pesca" -> "soia fermentata alla pesca"
      name =~ "mango" -> "soia fermentata al mango"
      true -> "soia fermentata bianca"
    end
  end

  defp label(:plant_dessert, name, ingredients) do
    cond do
      name =~ ~r/cioccolato|stracciatella/u -> "dessert vegetale al cioccolato"
      name =~ "caramello" -> "dessert vegetale al caramello"
      name =~ "vaniglia" -> "dessert vegetale alla vaniglia"
      ingredients =~ "cocco" -> "dessert vegetale al cocco"
      true -> "dessert vegetale"
    end
  end

  defp label(:drink, _, ingredients) do
    cond do
      ingredients =~ "mandorle" -> "mandorla"
      ingredients =~ "cocco" -> "cocco e riso"
      ingredients =~ "avena" -> "avena"
      ingredients =~ "soia" -> "soia"
      true -> "riso"
    end
  end

  defp label(:flakes, name, _) do
    [flakes] = Regex.run(~r/^fiocchi di (?:grano saraceno|riso|soia|farro|orzo)/u, name)
    flakes
  end

  defp label(:puffed, name, _) do
    [puffed] =
      Regex.run(~r/(?:amaranto|miglio|grano saraceno|riso|farro|quinoa) soffiat[oa]/u, name)

    puffed
  end
end
