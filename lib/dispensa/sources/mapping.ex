defmodule Dispensa.Sources.Mapping do
  @moduledoc """
  Ingredient lines, Italian or English, to the forms `Dispensa.Corpus.form/1`
  gives to the products of the catalogue. A line is a form, `:ignore` (water,
  salt, spices and the like, which are no form) or `:unknown`. It is better to
  leave a line unknown than to give it the form of another food.

  A generic name («latte vegetale», «mixed nuts») is read as one of the generic
  forms of `Dispensa.Corpus.generics/0`: the cook chooses the product.
  """

  # What may come before the name of a food in a line, so that a name is only read
  # when the line is about it.
  @lead "^\\W*(?:(?:q\\.?\\s?b\\.?|o|di|d'|del|un[oa]?|qualche|mezz[oa]|circa|noce|cubett[oi]|litr[oi]|bicchier[ei]|abbondant[ei]|ras[oi])(?!\\p{L})\\W*)*"

  # Read before the expressions below, which leave out the kinds these name: a form,
  # its words and, where they are needed, the words of the foods that are not it.
  @named [
    {"pasta fillo",
     ~r/\b(?:pasta|fogli[oe]?(?:\s+di)?(?:\s+pasta)?)\s+(?:fillo|phyllo)\b|\b(?:fillo|phyllo|filo)\s+(?:dough|pastry|sheets?)\b/iu,
     nil},
    {"carta di riso",
     ~r/\brice\s+paper\b|\b(?:carta|fogli[oe]?(?:\s+di\s+carta)?)\s+di\s+riso\b/iu, nil},
    {"alga nori", ~r/\bnori\b/iu, ~r/chips|snack|furikake|condimento|seasoning/iu},
    {"fiori di zucca",
     ~r/\bfiori\s+di\s+zucca\b|\b(?:squash|zucchini|courgette|pumpkin)\s+(?:blossoms?|flowers?)\b/iu,
     nil},
    {"yogurt di cocco",
     ~r/\bcoconut(?:\s+milk)?\s+yogh?urt\b|\byogurt\s+(?:(?:vegetale|bianco|naturale)\s+)?(?:di|al)\s+cocco\b/iu,
     ~r/vanill|vaniglia|frozen/iu},
    {"crema di cocco", ~r/\bcoconut\s+cream\b/iu, ~r/whip|yogh?urt|cheese|powder|\bice\b/iu},
    # The tin for cooking, not the drink in a carton.
    {"latte di cocco", ~r/\bcoconut\s+milk\b|\blatte\s+di\s+cocco\b/iu,
     ~r/condensed|evaporated|(?<!un)sweetened|carton|beverage|drink|powder|polvere|vanilla|chocolate|yogh?urt|whip|\bice\b|bevanda|\bnon[- ]?dairy\s+milk/iu},
    {"cocco grattugiato",
     ~r/\b(?:shredded|desiccated|flaked|grated)\b[\w\s-]*\bcoconut\b|\bcoconut\s+flakes?\b|\bcocco\s+(?:grattugiato|rap[eéè]|disidratato)|(?:scaglie|fiocchi)\s+di\s+cocco/iu,
     ~r/(?<!un)sweetened|\bmilk|cream|\boil\b|sugar|flour|yogh?urt|chocolate|\bcacao\b/iu},
    {"farina di mandorle", ~r/\balmond\s+(?:flour|meal)\b|\bfarina\s+di\s+mandorle/iu,
     ~r/tortilla|cracker/iu},
    {"formaggio spalmabile",
     ~r/#{@lead}(?:(?:formaggio\s+)?spalmabile|philadelphia|formaggio\s+(?:veg\w*\.?\s+)?spalmabile|formaggio\s+(?:veg\w*\s+)?cremoso|(?:vegan|dairy[- ]free|plant[- ]based)\s+cream\s+cheese)(?!\p{L})/iu,
     ~r/crema|cacao|cioccolat|nocciol|arachid|tofu|olive|ceci|pomodor|verdur|melanzan|fatt[oa]\s+in\s+casa|frosting|icing|sauce|dressing/iu},
    {"ricotta vegetale",
     ~r/#{@lead}(?:vegan\s+)?ricotta(?:\s+(?:di\s+soia|veg\w*))?\W*$|#{@lead}ricotta\s+(?:di\s+(?:soia|mandorle)|veg\w*)/iu,
     ~r/salata|tofu/iu},
    {"feta vegetale", ~r/#{@lead}(?:vegan\s+)?feta(?:\s+veg\w*)?(?!\p{L})/iu, ~r/tofu/iu},
    {"stracchino vegetale", ~r/#{@lead}(?:vegan\s+)?(?:stracchino|strachicco)(?!\p{L})/iu, nil},
    {"besciamella", ~r/#{@lead}besciamella(?!\p{L})(?!\s+di\b)/iu, nil},
    {"salsiccia vegetale", ~r/#{@lead}salsicc(?:ia|e)(?!\p{L})/iu, nil},
    {"crema spalmabile al cacao",
     ~r/\bcioccolata\s+spalmabile\b|\bcrema\s+spalmabile\s+(?:al|alle|di)\s+(?:cacao|cioccolato|nocciol\w+)|\bcrema\s+(?:di\s+(?:cacao|cioccolato)\s+e\s+nocciole|di\s+nocciole\s+e\s+(?:cacao|cioccolato))\b|#{@lead}nocciolata(?!\p{L})/iu,
     ~r/salat|formaggio|pistacch|arachid/iu},
    {"crema di nocciole", ~r/\bcrema\s+(?:di|alla)\s+nocciol[ae]\b/iu,
     ~r/cacao|ciocc|wafer|biscott|marmellata|confettura/iu},
    {"generico:panna vegetale",
     ~r/#{@lead}panna(?:\s+(?:da\s+cucina|veg|vegan[ao]|a\s+scelta))*\W*$/iu, nil},
    {"pangrattato", ~r/\bfarina\s+di\s+pane\b/iu, nil},
    {"farina di castagne", ~r/\bfarina\s+(?:di\s+)?castagne\b/iu, nil},
    {"farina di nocciole", ~r/\bfarina\s+(?:di\s+)?nocciole\b/iu, nil},
    {"farina di cocco", ~r/\bfarina\s+(?:di\s+)?cocco\b/iu, nil},
    {"farina di quinoa", ~r/\bfarina\s+(?:(?:integrale|di)\s+)*quinoa\b/iu, nil},
    {"farina di miglio", ~r/\bfarina\s+(?:(?:integrale|di)\s+)*miglio\b/iu, nil},
    {"farina di amaranto", ~r/\bfarina\s+(?:(?:integrale|di)\s+)*amaranto\b/iu, nil},
    {"farina di lenticchie", ~r/\bfarina\s+(?:di\s+)?lenticchie\b/iu, nil},
    {"farina di piselli", ~r/\bfarina\s+(?:di\s+)?piselli\b/iu, nil},
    {"farina di soia", ~r/\bfarina\s+(?:di\s+)?soia\b/iu, nil},
    {"farina di semi di lino", ~r/\bfarina\s+di\s+semi\s+di\s+lino\b/iu, nil},
    {"farina senza glutine", ~r/\b(?:(?:mix|misto)\s+(?:di\s+)?)?farin[ae]\s+senza\s+glutine\b/iu,
     nil},
    {"semola", ~r/#{@lead}(?:farina\s+(?:di\s+)?)?(?:semola(?!\p{L})|grano\s+duro\b)/iu, nil},
    {"semolino", ~r/#{@lead}semolino(?!\p{L})/iu, nil},
    {"crauti", ~r/#{@lead}crauti(?!\p{L})/iu, nil},
    {"bacche di goji", ~r/\b(?:bacche\s+di\s+goji|goji\s+berries)\b/iu,
     ~r/confettura|marmellata|cioccolat/iu},
    {"albicocche secche", ~r/\balbicocche\s+(?:secche|disidratate|essiccate)/iu,
     ~r/confettura|marmellata/iu},
    {"succo di ananas", ~r/\bsucco\s+d(?:i\s+|'\s*)ananas\b/iu, nil},
    {"succo di pompelmo", ~r/\bsucco\s+di\s+pompelmo\b/iu, nil},
    {"farina di avena", ~r/\boats?\s+flour\b|\bfarina\s+(?:integrale\s+)?d(?:i\s+|'\s*)avena/iu,
     nil},
    {"farina di riso", ~r/\brice\s+flour\b|\bfarina\s+(?:integrale\s+)?di\s+riso\b/iu,
     ~r/noodle|glutin(?:ous|oso)|\bsweet\s+rice|sticky|tortilla|paper|wrapper|cracker/iu},
    {"farina di grano saraceno",
     ~r/\bbuckwheat\s+flour\b|\bfarina\s+(?:integrale\s+)?(?:di\s+)?(?:grano\s+)?saraceno/iu,
     ~r/noodle/iu},
    {"farina di farro", ~r/\bspelt\s+flour\b|\bfarina\s+(?:(?:integrale|o|di)\s+)*farro\b/iu,
     nil},
    {"farina di mais", ~r/\bcornmeal\b|\bfarina\s+(?:di\s+)?mais\b/iu, ~r/tortilla/iu},
    # Potatoes first when either will do.
    {"patate",
     ~r/\b(?:russet|yukon|gold|white|red|yellow|regular)(?:\s+potato(?:es)?)?\s+(?:or|and)\s+sweet\s+potato/iu,
     nil},
    {"patate dolci",
     ~r/\bsweet\s+potato(?:es)?\b|\bpatat[ae]\s+(?:dolc[ei]|american[ae])|\bbatat[ae]\b/iu,
     ~r/fries|wedges|noodle|vermicelli|starch|chips?\b|flour|glass|leaves|bread|\bfor\s+(?:the\s+)?sweet|serving|gnocchi|vine/iu},
    {"grattugiato vegetale",
     ~r/\b(?:vegan|plant[- ]based|dairy[- ]free)\s+(?:grated\s+)?parm(?:esan)?\b|\bgrattugiato\s+(?:di\s+)?veg|\b(?:formaggio|parmigiano)\s+(?:grattugiato\s+)?veg\w+\s+grattugiat|formaggio\s+grattugiato\s+veg/iu,
     nil},
    {"filante vegetale",
     ~r/\bvegan\s+(?:shredded\s+)?mozzarella|mozzarell[ae][- ](?:style\s+vegan|veg\w+)|(?:shredded|grated)\s+vegan\s+mozzarella|formaggio\s+veg\w+\s+filante|(?:shredded|slices)\s+vegan\s+cheese|vegan\s+(?:shredded\s+cheese|cheese\s+(?:shreds|slices))/iu,
     ~r/sauce|parmesan/iu},
    {"panna da montare",
     ~r/\bpanna\s+(?:veg\w*\s+)?(?:da\s+montare|montata)|\b(?:vegan|non[- ]?dairy|dairy[- ]free|plant[- ]based)\s+whipp(?:ed|ing)\s+cream\b/iu,
     ~r/coconut|cocco|\briso\b|gelato|ice\s+cream|topping/iu},
    {"germogli", ~r/\bbean\s*sprouts\b|\bgermogli\s+di\s+soia/iu, nil},
    {"ketchup", ~r/\bketchup\b/iu, nil},
    {"salsa barbecue", ~r/\b(?:bbq|barbe(?:cue|que))[\s-]*sauce\b|\bsalsa\s+(?:barbecue|bbq)\b/iu,
     nil},
    {"guacamole", ~r/\bguacamole\b/iu, ~r/dressing/iu},
    {"kimchi", ~r/\bkimchi\b/iu, ~r/juice|brine|sauce/iu},
    {"pesto rosso", ~r/\bpesto\s+rosso\b|\bred\s+pesto\b/iu, nil},
    {"pesto verde",
     ~r/\b(?:basil|green)\s+pesto\b|\bpesto\s+(?:vegano\s+)?(?:al|di)\s+(?:basilico|pistacch)/iu,
     nil},
    {"vino bianco", ~r/\bwhite\s+wine\b|\bvino\s+bianco\b/iu, nil},
    {"caffè solubile",
     ~r/\binstant\s+(?:ground\s+)?(?:espresso|coffee)|\bespresso\s+powder|\bcaff[eè]\s+(?:\w+\s+)?solubile/iu,
     nil},
    {"caffè",
     ~r/\bespresso\b|\b(?:brewed|strong|hot|cooled|ground)\s+coffee\b|^\W*coffee\W*$|(?<!da\s)\bcaff[eèé](?!\p{L})/iu,
     ~r/beans?\b|chicchi|liqu|chocolate|syrup|\bmilk\b|cream\b|yogh?urt|\borzo\b|frosting|gelato/iu},
    {"mirtilli rossi essiccati",
     ~r/\bdried\s+(?:sweetened\s+)?cranberr|\bmirtilli\s+rossi\s+(?:essiccati|secchi|disidratati)/iu,
     nil},
    {"anacardi", ~r/\bgranella\s+di\s+anacardi/iu, nil},
    {"generico:frutta secca", ~r/\bgranella\s+di\s+frutta\s+secca/iu, nil},
    {"frutta secca", ~r/\bgranella\s+di\s+(?:mandorl|nocciol|pistacch|noci\b)/iu, nil},
    {"sciroppo di riso", ~r/\brice\s+syrup\b|\b(?:malto|sciroppo)\s+di\s+riso\b/iu, nil},
    {"pasta sfoglia", ~r/\bpuff\s+pastry\b|\bpasta\s+sfoglia\b/iu, nil},
    {"pasta brisée", ~r/\b(?:pasta|confezione\s+di)\s+bris[eéè]/iu, nil},
    {"limone",
     ~r/\bjuice\s+(?:of|from)\s+(?:[^\w\s]*\s*\w*\s+){0,3}lemons?\b|\bsucco\s+di\s+(?:\w+\s+){0,3}limon[ei]\b/iu,
     ~r/\blimes?\b/iu},
    {"succo di mela", ~r/\bapple\s+juice\b|\bsucco\s+di\s+mel[ae]\b/iu, ~r/pineapple/iu},
    {"succo di arancia", ~r/\bsucco\s+d(?:i\s+(?:(?:\w+\s+|un')){0,2}|'\s*)aranc/iu, nil},
    {"biscotti",
     ~r/^\W*(?:di\s+)?(?:biscotti|frollini)(?:\W+(?:secchi|vegan\w*|veg|a\s+scelta|da\s+sbriciolare|senza\s+glutine|integrali|biologici|digestive))*\W*$/iu,
     nil}
  ]

  # Read before the forms: foods that carry the name of another one.
  @not_a_form ~r/\b(
    coconut\s+(?:milk|cream|yogurt|oil\s+spray) |
    (?:latte|bevanda)\s+(?:vegetale\s+)?(?:a\s+base\s+)?di\s+(?:cocco|quinoa|canapa|anacardi|castagne) |
    (?:chickpea(?:\s+flour)?|burmese)\s+tofu | tofu\s+(?:shirataki|bacon|crumbles|feta) | soft(?<!silken\ssoft)\s+tofu |
    cacao\s+nibs | granella |
    (?:coconut|vanilla|strawberry)[\w\s-]*yogh?urt | yogurt\s+(?:di\s+cocco|greco) |
    panna(?!\s+(?:vegetale|di\s+soia|di\s+riso|da\s+cucina\s+vegetale)) |
    sour\s+cream | ice[\s-]?cream | gelato | whipp\w+\s+(?:\w+\s+)?(?:cream|topping) |
    da\s+montare | panna[\w\s]*montata | oat\s+cream |
    (?:condensed|evaporated|powdered)\s+(?:\w+[\s-]+)?milk | milk\s+(?:powder|chocolate) |
    latte\s+(?:condensato|in\s+polvere) | (?:chocolate|cacao|cocoa)\s+(?:[\w-]+\s+)?milk |
    (?:almond|oat|rice|coconut|corn|flax)\s+(?:flour|meal) | pulp |
    farina(?!\s+di\s+ceci) | flour(?<!chickpea\sflour)(?<!gram\sflour)(?!\s+tortilla) |
    (?:latte|bevanda|yogh?urt)(?:\s+(?:vegetale|bianco|di\s+\w+))*\s+(?:al(?!\s+naturale)|alla|alle|agli|ai|all['’]|gusto|aromatizzat\w+) |
    (?:vanilla|strawberry|blueberry|raspberry|berry|peach|cherry|mango|lemon(?!\s+juice)|fruit|coffee|flavou?red)\s+(?:[\w-]+\s+){0,2}(?:milk|yogh?urt) |
    (?:almond|oat|cashew|rice|hemp|pea|hazelnut)(?:[\s-]+milk)?\s+yogh?urt |
    yogurt\s+(?:vegetale\s+)?(?:(?:di|a\s+base\s+di)\s+|d['’]\s*)(?:cocco|mandorl\w*|avena|anacardi|riso) | malto | crema\s+(?:spalmabile|d[i']\s*(?:cacao|nocciol\w*)|al\s+cacao) | (?:chocolate|hazelnut)\s+spread |
    butter(?<!vegan\sbutter)(?<!based\sbutter)(?<!dairy.free\sbutter)(?<!non.dairy\sbutter)(?<!peanut\sbutter)(?<!almond\sbutter)(?<!cashew\sbutter)(?<!\bnut\sbutter)(?<!\bseed\sbutter)(?<!hazelnut\sbutter)(?!\s+(?:beans?|lettuce)) |
    burro(?!\s+(?:vegetale|(?:d[i']\s*)?(?:arachidi|mandorl|anacardi|nocciol|frutta\s+secca))) | cocoa\s+butter |
    sweet\s+potato(?:es)? | patat[ae]\s+(?:dolc[ei]|american[ae]) | white\s+chocolate |
    cioccolato\s+bianco | rice\s+paper | carta\s+di\s+riso | lemongrass |
    mostarda | okara | centrifugat\w+ | pan\s+di\s+(?:spagna|zenzero) | preparato\s+per |
    fiori\s+di\s+zucc\w+ | fagioli\s+di\s+soia\s+(?:gialla|secc\w+) | besciamella\s+di |
    proteine\s+(?:\w+\s+)?di\s+patat\w+ |
    pasta\s+(?:per\s+(?:la\s+)?pizza|di\s+(?:mandorl\w+|pistacch\w+|nocciol\w+|arachidi|zucchero|olive|miso|curry|sesamo)) |
    (?:cashew|hemp|flax|quinoa)\s+milk | (?<!maple\s)(?<!agave\s)syrup |
    sciroppo(?!\s+(?:d[i\W_]*)?(?:acero|agave)) |
    juice(?<!lemon\sjuice)(?<!orange\sjuice)(?<!lime\sjuice) | succo(?!\s+(?:di\s+)?(?:mezz[oa]\s+)?(?:limone|arancia)) | ketchup | (?<!brussels\s)(?<!brussel\s)sprouts | germogli |
    vanilla\s+beans? | coffee\s+beans? | cream\s+cheese | pesto | frozen\s+dessert | cashew\s+sauce |
    pasta\s+(?:sfoglia|frolla|brise|bris[èé]|fillo|phyllo|madre) | tortilla\s+chips | mirtilli\s+rossi |
    (?:chocolate|cioccolato)[\w\s-]*(?:cookies|biscott\w*) | black\s+bean[\w\s]*sauce |
    beet(?:\s*root)?\s+powder | barbabietol\w+\s+in\s+polvere | chocolate\s+hazelnut |
    chutney | fette\s+biscottate | arance\s+candite | candied\s+orange | crema\s+(?:al|alla|di)\s+(?:nocciol|pistacch)\w* |
    panna\s+(?:vegetale\s+)?d[i']\s*(?:avena|mandorl\w*) | cheese | formaggio | mozzarella | sausage | salsiccia |
    pickled\s+(?:\w+\s+)?onions?
  )\b/iux

  # Read before the forms: a seasoning, a thickener or a tool named after a food.
  @ignored_first ~r/\b(
    extract | estratto | vinegar | aceto | broth | stock | brodo | \w*starch | amido | fecola |
    arrowroot | agar | zest | scorza | seasoning | pie\s+spice | lemon\s+pepper |
    pumpkin\s+(?:pie\s+)?spice | spezie\s+per | spice\s+mix | amchoor | psyllium | guar\s+gum | cmc |
    pasta\s+water | acqua\s+(?:di\s+)?(?:cottura|conservazione|olive) | tomato\s+oil |
    (?<!including\sthe\s)(?<!including\sthe\sliquid\s)(?:brine|liquid|water|oil)\s+(?:drained\s+)?from | (?:chickpea|olive|artichoke)\s+brine |
    soaking\s+(?:liquid|water) | always\s+use | always\s+recommend |
    orange\s+peel | ^\W*(?:if\s+you|this\s+recipe|you\s+don't|you\s+do\s+not) | schiumarola | fruste | spiralizer | robot\s+da\s+cucina | friggitrice | cedar\s+plank |
    ^\W*(?:la\s+)?(?:buccia\s+grattugiata|padella|grattugia|colino) |
    frullatore | mixer | tortier[ae] | mortaio | matterello | pentol[ae] | ciotole | pellicola |
    tappetino | sac\s+[àa]\s+poche | stampi | stampin[oi] | bicchierin[oi] | schiacciapatate |
    riga[\s-]*gnocchi | ragno\s+per |
    semi\s+di\s+(?:cardamomo|finocchio|cumino|coriandolo|senape) | frusta | coppapasta | teglia | stampo | tritatutto | placca |
    i\s+use\s+this | lime | mustard | senape | sriracha | sambal | hot\s+sauce | xanthan |
    gochujang | curry\s+paste | miso | limes |
    celery\s+(?:seeds?|salt) | (?:pizzico|bustina)\s+di\s+lievito(?!\s+(?:alimentare|in\s+scaglie)) |
    fecole | acqua\s+(?:di\s+(?:governo|ceci)|salata) | ^\W*(?:q\.?b\.?\s+)?acqua[\w\s]*fino\s+a\s+coprire |
    olio\s+(?:di\s+conserva|delle?\s+olive|dei\s+pomodori) | del\s+(?:loro|suo)\s+olio | di\s+conserva\s+dei |
    polvere\s+di\s+peperon\w* | orzo\s+solubile | cicoria\s+solubile | semi\s+di\s+(?:bacca\s+di\s+)?vaniglia |
    tonka | mix\s+(?:di\s+spezie|per\s+golden) | lievit\w+\s+madre | gom[m]?a\s+(?:di\s+)?(?:guar|tara|xant\w+) |
    gomasio | fumo\s+liquido | acidulato | alg[ah]e?\s+kombu | colorant[ei] | dado\s+(?:vegetale|da\s+brodo) |
    destrosio | lecitina | carbone\s+(?:vegetale|attivo) | acido\s+citrico | marmite |
    fiori\s+(?:edibili|eduli|di\s+(?:lavanda|sambuco)) | petali | rose\s+essiccate |
    vaporiera | mandolina | gelatiera | leccarda | sbattitore | pirofila | formine | pirottini |
    carta\s+(?:da\s+)?forno | spago | cocotte | ramequin | sacc?a\s+da\s+pasticc\w+ | pennell(?:o|ino) |
    stecch(?:i|ini) | taglia[\s-]*biscotti | contenitore | frigorifero | polistirolo | wok |
    robot\s+ad?\s+immersione | mattarello | spremiaglio | spremiagrumi | schiacciapate | canovacci\w* |
    ^\W*(?:un[oa]?\s+)?(?:gratell[ae] | grigli[ae] | (?:vasett[oi]|barattol[oi]|bottigli[ae])(?=\s+(?:di\s+vetro|da)\b|\W*$) | ciotol[ae] | ciotolin[ae] |
      casseruol[ae] | setacci[oa]? | taglier[ei] | spianatoi[ae] | impastatrice | rotell[ae] | dosatore | caffettiera |
      cannucc(?:ia|e) | cestello | centrifuga | coltell[oi] | cannello | telo | spallinatore |
      bicchieri\W*$) |
    sommacco | ^\W*bacc(?:a|he)\s+di\s+ginepro | bucce?\s+di\s+psilli\w+ | aglione |
    (?:sweet|red|rice|cooking)\s+wine | vino\s+di\s+riso |
    ^\W*(?:(?:o|di|ml|un|mestoli|q\.?b\.?)\W+)*ac?quafaba | wasabi\s+in\s+pasta
  )\b/iux

  # Wine, beer and spirits: a glass to cook with never stops a recipe. White wine
  # is the one the pages name (`Dispensa.Cookbook`).
  @drunk ~r/#{@lead}(?:(?:da|di|caff[eèé]|tazz\w+|bustin[ae]|infuso)\s+){0,4}?(?:vino(?!\s+bianco)|red\s+wine|birra|beer|marsala|prosecco|brandy|rum|grappa|t[èé]|tisan[ae]|infuso)(?!\p{L})/iu

  # Sweeteners and syrups other than those of maple and rice, as sugar is.
  @sweetening ~r/#{@lead}(?:sciroppo(?!\s+d\W*(?:i\W+)?(?:riso|acero))|malto(?!\s+(?:di\s+)?riso)|miele|succo\s+d\W*(?:i\s+)?agave)(?!\p{L})/iu

  # Text of the page, not a food.
  @page ~r/^\W*(?:benefici\b|come\s+cucinare|conservazione\b|congelazione\b|refrigerazione\b|dove\s+acquistare|produzione\s+di|processo\s+di|ricette\s+con|valore\s+nutrizionale|variet[aà]\s+di|vedi\s+tutte|tecniche\s+di|dieta\b|le\s+differenze|veganismo\b|latto[- ]|flexitariani|controllo\s+del|salute\s+del|vitamine\s+e|fibre\s+e|altre\s+diete|antipasti\W*$|contorni(?:\s+completi)?\W*$|piatti\s+principali|digestione\W*$|online\W*$|negozio\s+di|marinature\s+e|il\s+resto\s+degli|per\s+la\s+panure|x\s+persone|oppure\W*$|(?:o|oppure)\s+(?:in|su|sui|ancora|ci)\b|possiamo\b|o\s+possiamo\b)/iu

  # Read after the forms: «tofu al basilico» is tofu, «basilico» alone a herb.
  @ignored ~r/\b(
    water | acqua | salt | sale | pepper(?!s) | pepe(?!ron) | spices? | spezie | erbe |
    baking\s+(?:powder|soda) | bicarbonato | cremor | lievito\s+(?:per\s+dolci|di\s+birra|istantaneo|secco) |
    instant\s+yeast | active\s+dry\s+yeast | vanilla | vaniglia |
    cinnamon | cannella | turmeric | curcuma | paprika | cumin | cumino | oregano | origano |
    basil | basilico | parsley | prezzemolo | rosemary | rosmarino | thyme | timo | sage |
    salvia | mint | menta | cilantro | coriander | coriandolo | dill | aneto | nutmeg |
    noce\s+moscata | ginger | zenzero | chil[il]i?\s+(?:powder|flakes) | peperoncino |
    garlic | aglio | onions? | cipoll[ae] | scallions? | shallots? | scalogn[oi] | sugar | zucchero |
    sweetener | dolcificante | masala | curry\s+powder | ice\s+cubes | ghiaccio | kala\s+namak |
    liquid\s+smoke | cloves? | chiodi | cayenne | allspice | marjoram | maggiorana | alloro |
    zafferano | saffron | sumac | za.atar | fenugreek | as[ao]f[oe]+tida | cream\s+(?:of\s+)?tartar |
    herbs? | curry | chill?(?:i|e)(?:s|es)? | jalape\w+ | serrano | gochugaru | matcha |
    lievito\s+in\s+polvere | molasses | melassa | cardamom | cardamomo | fennel\s+seeds |
    bay\s+lea(?:f|ves) | chives | erba\s+cipollina | green\s+onions? | cipollott[oi] | capers |
    capperi | bouillon | agave | (?:er[iy]thrit|eritrit|x[iy]lit|stevi)\w* |
    aromi | maizena | peppercorns? | (?:quick[\s-]rise|rapid[\s-]rise|active)\s+yeast |
    lievito\s+per\s+torte | tarr?agon | star\s+anise | anise\s+seeds? | anice\s+stellato |
    herbes | chiodo | wasabi | horseradish | cooking\s+spray | lievito | lievitant[ei] | finocchietto |
    cipollin[ae] | garam\s+\w+ | curucuma | canela | peppe | fleur\s+de\s+sel | edulcorante | zuccherini
  )\b/iux

  # The first expression that matches gives the form, so the narrow come first.
  @forms [
    {"pomodori secchi",
     ~r/sun[- ]?dried\s+tomato|pomodor(?:i|ini)\s+(?:secchi|sott\W*o?\W*olio)/iu},
    {"tofu", ~r/(?:firm|compatto)\s+(?:or|oppure)\s+silken/iu},
    {"tofu vellutato",
     ~r/silken[\w\s-]*\btofu|tofu[\w\s-]*\b(?:vellutato|morbido|seta|silken)\b/iu},
    {"tofu affumicato", ~r/smoked[\w\s-]*\btofu|tofu[\w\s-]*\baffumicato/iu},
    {"tofu alle erbe", ~r/tofu\s+(?:al\s+basilico|alle\s+(?:erbe|olive|verdure))/iu},
    {"tofu", ~r/\btofu\b/iu},
    {"topinambur", ~r/\btopinambur\b|\bjerusalem\s+artichokes?\b|\bsunchokes?\b/iu},
    {"jackfruit", ~r/\bjackfruit\b/iu},
    {"agretti", ~r/\bagretti\b|\bbarba\s+di\s+frate\b/iu},
    {"tempeh", ~r/\btempeh\b/iu},
    # Bread and what is made of seitan or soy, before the seeds or herbs they carry.
    {"friselle", ~r/\b(?:frisell[ae]|fris[ae]|fresell[ae]|friseddh?[ae])\b/iu},
    {"pane",
     ~r/#{@lead}(?:(?:fett\w+|piccol\w+)\s+(?:di\s+)?)?(?:pane|panin[io]|paninett[io])(?!\p{L})(?!\s+(?:grattugiat|grattato))|\b(?:mollica|crostini|crostoni|pancarr[eè]|bagels?|rosett[ae]|ciabatt\w+|puccia|burger\s+buns?)\b/iu},
    {"affettato vegetale", ~r/\baffettato\s+veg\w+/iu},
    {"affettato", ~r/\baffettato\s+di\s+(?:seitan|muscolo)/iu},
    {"burger",
     ~r/#{@lead}(?:(?:grossi|vegan|veggie|plant[- ]based)\s+)*burgers?(?:\s+(?:vegetal[ei]|vegan[oi]|veg|di\s+(?:soia|seitan|finta\s+carne)))?\W*$/iu},
    {"polpette", ~r/\bpolpett(?:e|ine)\s+(?:veg\w+|di\s+(?:soia|seitan))/iu},
    {"straccetti",
     ~r/^(?!.*\b(?:arrosto|preparato|brodo)\b).*\b(?:seitan|muscolo\s+di\s+grano|straccetti)\b/iu},
    {"ragù",
     ~r/\bfiocchi\s+di\s+soia\s+disidratat|\b(?:macinato|granulare)\s+di\s+soia|\brag[uù]\s+veg\w+/iu},
    {"bocconcini", ~r/\bspezzatino\s+di\s+soia|\bsoia\s+disidrata(?:ta)?\b/iu},
    {"proteine vegetali",
     ~r/^(?!.*(?:chocolate|vanilla|vaniglia|cacao)).*(?:\bprotein\s+powder|\bproteine\s+(?:isolate(?!\s+di\s+patat)|in\s+polvere|di\s+(?:soia|pisell)))/iu},
    # Examples after a generic name leave the choice open.
    {"generico:bevanda vegetale",
     ~r/(?:plant|dairy)(?:[- ](?:based|free))?\s+milk\s+(?:such\s+as|like|e\.g)/iu},
    {"bevanda di soia",
     ~r/soy\s*milk|(?:latte|bevanda)\s+(?:vegetale\s+)?(?:a\s+base\s+)?di\s+soia/iu},
    {"bevanda di avena",
     ~r/oat\s*milk|(?:latte|bevanda)\s+(?:vegetale\s+)?(?:a\s+base\s+)?d[i']\s*avena/iu},
    {"bevanda di mandorla",
     ~r/almond\s*milk|(?:latte|bevanda)\s+(?:vegetale\s+)?(?:a\s+base\s+)?di\s+mandorl/iu},
    {"bevanda di riso",
     ~r/rice\s*milk|(?:latte|bevanda)\s+(?:vegetale\s+)?(?:a\s+base\s+)?di\s+riso/iu},
    {"bevanda di nocciola", ~r/hazelnut\s*milk|(?:latte|bevanda)\s+di\s+nocciol/iu},
    {"bevanda di farro", ~r/(?:latte|bevanda)\s+di\s+farro/iu},
    {"generico:bevanda vegetale",
     ~r/(?:plant(?:[- ]based)?|non[- ]?dairy|dairy[- ]free|vegan)\s+(?:(?:plain|unsweetened|natural|dairy[- ]free)[\s,]+){0,2}(?:cream\/)?milk\b|\bmilk\s+of\s+(?:your\s+)?choice|\b(?:any|favou?rite)\s+(?:\w+\s+)?milk\b|latte\s+(?:vegetale(?!\s+(?:di\b|d['’]|a\s+base))|a\s+(?:scelta|piacere))|bevanda\s+vegetale(?!\s+(?:di\b|d['’]|a\s+base))|plant[- ]based\s+cream\/milk|#{@lead}latte(?:\s+veg\.?)?(?:\s+non\s+zuccherato)?\W*$/iu},
    {"soia fermentata bianca",
     ~r/\bso[yi]a?\b[\w -]*yogh?urt|yogurt\s+(?:(?:vegetale|bianco|naturale)\s+){0,2}(?:(?:di\s+)?soia|soy)/iu},
    {"generico:yogurt vegetale",
     ~r/(?:(?:plant(?:[- ]based)?|non[- ]?dairy|dairy[- ]free|vegan)\s+(?:(?:plain|unsweetened|natural|thick|dairy[- ]free)[\s,-]+){0,2}|\bplain\s+(?:unsweetened\s+)?)yogh?urt(?![\s-]*(?:sauce|dressing|covered|starter|culture))|yogurt\s+vegetale(?!\s+(?:di\b|d['’]|a\s+base))|#{@lead}yogh?urt(?:\s+(?:bianco|naturale|senza\s+zuccher[oi]))*\W*$/iu},
    {"crema di arachidi", ~r/peanut\s+butter\b|(?:burro|crema)\s+d[i']\s*arachidi/iu},
    {"crema di mandorle", ~r/almond\s+butter\b|(?:burro|crema)\s+di\s+mandorl/iu},
    {"crema di anacardi", ~r/cashew\s+butter\b|(?:burro|crema)\s+di\s+anacardi/iu},
    {"crema di nocciole", ~r/hazelnut\s+butter\b|burro\s+di\s+nocciol/iu},
    {"generico:crema di frutta secca",
     ~r/\bnut(?:\s*\/\s*seed|\s+or\s+seed)?\s+butter\b|(?:burro|crema)\s+(?:di\s+)?frutta\s+secca/iu},
    {"margarina vegetale",
     ~r/(?:vegan|plant[- ]based|dairy[- ]free|non[- ]?dairy)\s+butter\b|burro\s+vegetale|margarin[ae]/iu},
    {"confettura", ~r/\bjam\b|\bpreserves?\b(?!\s+lemon)|marmellata|confettura/iu},
    {"purea di mela", ~r/apple\s*sauce|(?:purea|mousse)\s+di\s+mel[ae]/iu},
    {"tahina", ~r/tahin(?:[ia]|\b)/iu},
    {"cacao amaro", ~r/\b(?:cocoa|cacao)\b/iu},
    {"cioccolato fondente",
     ~r/(?:dark|semi[- ]?sweet|bittersweet|vegan)\s+chocolate|chocolate\s+(?:chips|chunks)|cioccolato\s+fondente|gocce\s+di\s+cioccolato|#{@lead}cioccolato(?:\s+(?:in\s+(?:scaglie|pezzi)|a\s+(?:scaglie|pezzi)))?\W*$/iu},
    {"sciroppo d’acero", ~r/maple\s+syrup|sciroppo\s+d[i\W_]*acero/iu},
    {"lievito", ~r/nutritional\s+yeast|lievito\s+(?:alimentare|nutrizionale|in\s+scaglie)/iu},
    {"salsa di soia", ~r/soy\s*sauce|tamari\b|shoyu\b|salsa\s+di\s+soia/iu},
    {"farina di ceci", ~r/chickpea\s+flour|gram\s+flour|besan|farina\s+di\s+ceci/iu},
    {"pangrattato",
     ~r/bread\s*crumbs|pangrattato|pan[e]?\s+(?:grattugiato|grattato)|\bpanko\b/iu},
    {"corn flakes", ~r/corn\s*flakes/iu},
    {"cereali soffiati", ~r/rice\s+(?:krispies|crisp)|crispy\s+rice|(?:riso|farro)\s+soffiato/iu},
    {"avena", ~r/\boats\b|rolled\s+oat|oatmeal|fiocchi\s+d[i']\s*avena|\A\W*avena\W*\z/iu},
    {"granola", ~r/\b(?:granola|muesli)\b/iu},
    {"banana", ~r/\bbanan[ae]s?\b/iu},
    {"uva", ~r/\buva\s+fragola|\bgrapes\b|\buva\b(?!\s+(?:passa|sultanina))/iu},
    {"mandarini", ~r/\bmandarin[oi]\b|\bmandarin\s+oranges?\b/iu},
    {"fragole", ~r/strawberr|fragol/iu},
    {"mirtilli", ~r/blueberr|mirtill/iu},
    {"lamponi freschi", ~r/raspberr|lampon/iu},
    {"mela", ~r/\bapples?\b(?!\s*(?:sauce|cider))|\bmel[ae]\b/iu},
    {"mango essiccato", ~r/dried\s+mango|mango\s+essiccat/iu},
    {"datteri", ~r/\bdates\b|medjool|datter[oi]\b/iu},
    {"frutta secca",
     ~r/\b(?!(?:walnut|almond|hazelnut|pecan|pistachio)s?\s+oil\b)(?:walnuts?|almonds?|hazelnuts?|pecans?|pine\s+nuts?|pistachios?|peanuts?(?!\s+(?:oil|sauce|flour|powder|butter))|(?<!olio\sdi\s)(?:arachidi|mandorl[ae]|nocciol[ae])|pistacchi|pinoli|(?<!pesca\s)noce(?!\s+(?:moscata|di))|(?<!pesche\s)noci)\b/iu},
    {"anacardi", ~r/cashews?|anacardi/iu},
    {"generico:frutta secca", ~r/\bnuts\b|frutta\s+secca/iu},
    {"olio",
     ~r/\bolio\s+di\s+semi|(?:sunflower|sesame|flax\w*|hemp|pumpkin)[\s-]+(?:seed[\s-]+)?oil/iu},
    {"cereali", ~r/\bsemi\s+di\s+miglio\b/iu},
    {"semi",
     ~r/\b(?:chia|flax\w*|hemp|sesame\s+seeds|pumpkin\s+seeds|sunflower\s+seeds|squash\s+seeds|poppy\s+seeds|pepitas|semi)\b/iu},
    {"olio",
     ~r/\b(?:olive|sesame|vegetable|canola|avocado|coconut|neutral)?\s*oil\b|\bolio\b|\bevoo\b/iu},
    {"semi", ~r/\bsesamo\b|\bsesame\s+seed\b|\bpepita\b|\bsunflower\s+kernels\b/iu},
    {"succo di arancia", ~r/orange\s+juice|succo\s+d[i']\s*arancia/iu},
    {"uvetta", ~r/raisins|uvett[ae]|uva\s+passa/iu},
    {"cetrioli", ~r/cucumbers?|cetriol/iu},
    {"porri", ~r/\bleeks?\b|\bporr[oi]\b/iu},
    {"cavolo nero", ~r/\bkale\b|cavolo\s+nero/iu},
    {"verza", ~r/\bsavoy\b|\bverza\b/iu},
    {"cavolo cappuccio", ~r/cabbage|cavolo\s+(?:cappuccio|viola|rosso)/iu},
    {"asparagi", ~r/asparag/iu},
    {"maionese", ~r/mayo(?:nnaise)?\b|maionese/iu},
    {"panna vegetale",
     ~r/panna\s+(?:vegetale\s+)?di\s+soia|\bsoy\s+(?:cooking\s+)?cream\b(?!\s+cheese)/iu},
    {"crema di riso da cucina",
     ~r/panna\s+(?:vegetale\s+)?di\s+riso|\brice\s+cream\b(?!\s+cheese)/iu},
    {"generico:panna vegetale",
     ~r/panna\s+(?:da\s+cucina\s+)?vegetale(?!\s+(?:da\s+cucina\s+)?(?:di\b|d['’]|a\s+base|al(?:la)?\b))|(?:vegan|plant(?:[- ]based)?|non[- ]?dairy|dairy[- ]free|vegetable)\s+(?:(?:cooking|heavy|single|double|pouring)\s+)?cream\b(?!\s+(?:cheese|of))/iu},
    {"limone", ~r/\b(?:lemons?|limon[ei])\b/iu},
    {"pasta di legumi",
     ~r/(?:chickpea|lentil|bean)\s+pasta|pasta\s+di\s+(?:ceci|lenticchie|legumi|piselli)/iu},
    {"pasta ripiena", ~r/\b(?:ravioli|tortellini|tortelli)\b/iu},
    {"pasta",
     ~r/\b(?:fregola|ditaloni|ditalini|sedanini|malloreddus|spaghettoni|risoni|pastina|busiate|trofie|casarecce|caserecce|mezze\s+maniche|maltagliati|pici|strozzapreti|cavatelli|anelletti|ziti|tubetti|gemelli|troccoli|conchiglioni|pappardelle|udon|aneletti|calamarata|cellentani|reginette|mafalde|scialatielli)\b/iu},
    {"pasta",
     ~r/\b(?:pasta|spaghetti|penne|pennette|bucatini|tortiglioni|pipe\s+rigate|fusilli|linguine|rigatoni|fettuccine|noodles|tagliatelle|orecchiette|farfalle|macaroni|maccheroni|rotini|paccheri|conchiglie|vermicelli|soba|lasagn[ae])\b(?!\s+(?:sauce|di\s+(?:curry|miso)))/iu},
    {"gnocchi", ~r/gnocchi/iu},
    {"cous cous", ~r/couscous|cous\s+cous/iu},
    {"riso", ~r/\b(?:rice|riso|basmati)\b/iu},
    {"cereali",
     ~r/quinoa|bulgur|\bfarro\b|\borzo\b|barley|buckwheat|millet|miglio|grano\s+saraceno|\bsorgo\b|khor\p{L}san|amarant/iu},
    {"ceci", ~r/chickpeas?|garbanzo|\bceci\b/iu},
    {"lenticchie", ~r/lentils?|lenticchi/iu},
    {"fagioli neri", ~r/black\s+beans?|fagioli\s+neri/iu},
    {"edamame", ~r/edamame/iu},
    {"fagiolini", ~r/green\s+beans?|fagiolini/iu},
    {"generico:fagioli",
     ~r/beans\s+of\s+(?:your\s+)?choice|\bany\s+beans\b|fagioli\s+a\s+scelta/iu},
    {"fagioli", ~r/\bbeans?\b|cannellini|borlotti|fagioli|\bazuki\b/iu},
    {"generico:legumi", ~r/\blegumes?\b|\blegumi\b/iu},
    {"taccole", ~r/\b(?:snow|snap)\s*peas?\b|\btaccol[ae]\b/iu},
    {"piselli", ~r/\bpeas\b|pisell/iu},
    {"fave", ~r/\bfave\b(?!\s+di\s+(?:cacao|tonka))/iu},
    {"lupini", ~r/\blupini\b/iu},
    {"hummus", ~r/hummus/iu},
    {"sugo",
     ~r/passata|salsa\s+di\s+pomodoro|marinara|pasta\s+sauce|tomato\s+(?:paste|sauce|puree)|(?:crushed|diced|canned|peeled)\s+tomato|sugo|concentrato\s+di\s+pomodoro|polpa\s+di\s+pomodoro|pelati/iu},
    {"pomodorini", ~r/tomato|pomodor/iu},
    {"spinaci", ~r/spinach|spinaci/iu},
    {"cime di rapa", ~r/\brapini\b|broccoli\s+(?:rabe|raab)|cime\s+di\s+rapa/iu},
    {"friarielli", ~r/\bfriariell[io]\b/iu},
    {"broccoli", ~r/broccol[oi]|cavolo\s+romanesco/iu},
    {"cavolfiore", ~r/cauliflower|cavolfior[ei]/iu},
    {"carote", ~r/carrots?|carot[ae]/iu},
    {"zucchine", ~r/zucchin|courgette/iu},
    {"zucca", ~r/pumpkin|\bsquash\b|\bzucca\b|\bbutternut\b|#{@lead}mantovana\b/iu},
    {"melanzane", ~r/eggplant|aubergine|melanzan/iu},
    {"peperoni", ~r/bell\s+peppers?|peperon[ei]\b|\bfriggitell[io]\b/iu},
    {"funghi secchi",
     ~r/\bdried\s+[\w\s]*(?:mushrooms?|porcini|shiitake)|\b(?:funghi|porcini|fungo|porcino)\b[\w\s]*\bsecc(?:hi|o)\b/iu},
    {"funghi",
     ~r/mushrooms?|funghi|\bchampignons?\b|\bcr[ie]mini\b|\bbaby\s+bella|\bshiitake\b/iu},
    {"carciofi", ~r/artichoke|carciof/iu},
    {"avocado", ~r/avocado/iu},
    {"mais", ~r/\b(?:sweet\s*corn|corn|mais)\b(?!\s*(?:starch|tortilla))|\bpannocchi[ae]\b/iu},
    {"olive", ~r/\bolives?\b|#{@lead}oliva\b/iu},
    {"insalata",
     ~r/lettuce|\blattug|\bromaine\b|\bspring\s+(?:salad\s+)?mix\b|\bfield\s+greens\b|\bvalerian|\btrevisana\b|\brughetta\b|arugula|rocket|insalata|rucola|salad\s+greens|radicchio|misticanza|scarola|songino|\bindivia\b/iu},
    {"cicoria", ~r/\bcicori[ae]\b/iu},
    {"bieta",
     ~r/\bchard\b|\bbiet(?:a|e|ol[ae]|olin[ae])\b|\bbete\b|\berbette\b(?!\s+(?:aromatic|provenzal|fin))/iu},
    {"generico:verdura a foglia",
     ~r/(?:leafy|mixed(?:\s+baby)?|baby)\s+greens|greens\s+(?:of\s+)?(?:your\s+)?choice|^\W*(?:(?:fresh|handful|of)\W+)*greens\W*$|verdur[ae]\s+a\s+foglia/iu},
    {"cavolini", ~r/brussels?\s+sprouts|cavol(?:ini|etti)\s+di\s+bruxelles/iu},
    {"finocchi", ~r/\bfennel\b(?!\s*(?:seeds?|powder|pollen))|\bfinocch(?:io|i)\b/iu},
    {"barbabietole", ~r/\bbeets?\b|beetroot|barbabietol|\brap[ae]\s+ross[ae]/iu},
    {"sedano rapa", ~r/\bceleriac\b|\bcelery\s+root\b|\bsedano\s+rapa\b/iu},
    {"sedano", ~r/^(?!.*\bcelery\s+(?:powder|juice|ranch)).*(?:\bcelery\b|\bsedano\b)/iu},
    {"ravanelli", ~r/(?<!daikon\s)(?<!watermelon\s)\bradish(?:es)?\b|\bra[vp]anell[oi]\b/iu},
    {"patate", ~r/potato|patat/iu},
    {"arancia",
     ~r/\boranges?\b(?!\s+(?:blossom|flower|liqueur|or\s+\w+\s+bell))|\baranc(?:ia|e)\b/iu},
    {"pera", ~r/\bpears?\b|\bper[ae]\b/iu},
    {"pesca", ~r/\bpeach(?:es)?\b|\bpesc(?:a|he)\b/iu},
    {"mango", ~r/\bmango(?:e?s)?\b/iu},
    {"ananas", ~r/pineapple|\bananas\b/iu},
    {"kiwi", ~r/\bkiwis?\b/iu},
    {"melagrana",
     ~r/\bpomegranate\b(?!\s+(?:molasses|syrup|powder|dressing))|melagran|melograno/iu},
    {"fichi secchi", ~r/dried\s+figs?|fichi\s+secchi/iu},
    {"fichi freschi", ~r/\bfigs?\b|\bfichi\b/iu},
    {"ciliegie",
     ~r/^(?!.*\b(?:dried|maraschino|candied|secche|candite|tomato\w*)\b).*\b(?:cherry|cherries|cilieg[ie]e?)\b/iu},
    {"prugne secche",
     ~r/\bprunes?\b|\bdried\s+plums?\b|\bprugne\s+(?:secche|disidratate|essiccate)/iu},
    {"prugne", ~r/^(?!.*\bplum\s+(?:sauce|vinegar|wine)).*\b(?:plums?|prugn[ae])\b/iu},
    {"albicocche", ~r/\balbicocch[ae]\b/iu},
    {"melone", ~r/\bcantaloupe\b|\bhoneydew\b|\bmelon[ei]?\b/iu},
    {"anguria", ~r/\bwatermelon\b(?!\s+radish)|\banguria\b|\bcocomero\b/iu},
    {"cachi", ~r/\bpersimmons?\b|\bcachi\b/iu},
    {"pompelmo", ~r/\bgrapefruits?\b|\bpompelm[oi]\b/iu},
    {"castagne",
     ~r/^(?!.*\b(?:flour|farina|crema|pur[ée]e|water\s+chestnuts?)\b).*\b(?:chestnuts?|castagne)\b/iu},
    {"polenta", ~r/\bpolenta\b/iu},
    {"falafel", ~r/\bfalafel\b/iu},
    {"ragù", ~r/\bTVP\b|\btextured\s+(?:soy|vegetable)\s+protein|\bgranulare\s+di\s+soia/iu},
    {"bocconcini", ~r/\bbocconcini\s+di\s+soia/iu},
    {"frutti di bosco",
     ~r/(?:mixed|frozen|fresh)\s+berries|^\W*berries|frutti\s+(?:(?:di\s+)?bosco|rossi(?!\s+(?:secchi|essiccati)))|#{@lead}more(?:\s+(?:fresche|surgelate|di\s+rovo))?(?:\s+q\.?b\.?)?\W*$/iu},
    {"pane", ~r/\b(?:bread(?!\s*crumbs)|pane(?!\s*grattugiato)|baguette|toast)\b/iu},
    {"piadina", ~r/tortillas?|\bwraps?\b|piadin/iu},
    {"verdure miste",
     ~r/#{@lead}verdur[ae](?:\s+(?:mist[ae]|di\s+stagione|a\s+piacere|a\s+scelta|già\s+cott[ae]|cott[ae]|crud[ae]|fresch[ea]|dell'orto))*\W*$/iu}
  ]

  @doc "The forms a line can be mapped to."
  def forms, do: (@named ++ @forms) |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

  # «almond or soy milk», «peanut or almond butter»: the noun belongs to both, so
  # the first is read with it and not as almonds or peanuts.
  @first "almond|soy|oat|rice|cashew|coconut|hazelnut|pumpkin|sunflower|sesame|corn|peanut|walnut|pecan|pistachio|olive|avocado|canola|vegetable"
  @more "almond|soy|oat|rice|cashew|coconut|sunflower|pumpkin|sesame|flour|peanut|hazelnut|walnut|pecan|pistachio|olive|avocado|canola|vegetable|seed"
  @shared Regex.compile!(
            "\\b(#{@first})(?:\\s*,\\s*(?:#{@more}))*,?\\s+or\\s+" <>
              "(?:(?:light|lite)\\s+)?(?:#{@more})\\s+(milk|seeds|tortillas|butter|oil|flour|sauce)\\b",
            "iu"
          )

  # «All-purpose or spelt flour»: the first flour, and not the second.
  @flours ~r/\b(all[- ]purpose|whole[- ]wheat|spelt|oat|buckwheat)\s+or\s+(?:[a-z]+[- ]){1,3}flour\b/iu
  # Coconut milk «or any milk» is a drink, unless it comes from a tin.
  @any_milk ~r/\bcoconut\s+milk\b\W+or\b.*\bmilk/iu
  @tin ~r/\b(?:cans?|canned|tins?|full|lite|light|thick)\b/iu

  # Flour of wheat, the only one that says nothing more than «farina».
  @wheat ~r/^\W*(?:(?:all[- ]purpose|all|purpose|plain|wheat|whole|whole[- ]wheat|bread|pastry|self[- ]rising|unbleached|white|regular|organic|sifted)\W+)*flour\b(?!\s*tortilla)|^\W*(?:(?:q\.?b\.?|circa|qualche|raso|di)\W+)*farina(?:\s+(?:(?:di|de)\s+)?(?:farina|grano|tenero|tipo|o|integrale|bianca|manitoba|khorasan|frumento|semi|semintegrale|biologica|bio|q\.?b\.?))*\W*(?:\+.*)?$/iu

  @doc "A form, `:ignore` or `:unknown`. Alternatives after «or» are left aside."
  def line(text) do
    any_milk? = text =~ @any_milk and not (text =~ @tin)

    text =
      text
      |> unbracket()
      |> String.replace("’", "'")
      |> plain()
      |> String.replace(~r/[*()]/u, " ")
      |> String.replace(@shared, "\\1 \\2")
      |> String.replace(@flours, "\\1 flour")
      |> String.replace(~r/\bcherry\s+or\s+(?=grape\s+tomato)/iu, "")

    first = text |> String.split(~r/\s(?:or|oppure|o\s+altr[oaie])\s/iu) |> hd()

    case classify(first) do
      :unknown -> classify(text)
      "latte di cocco" when any_milk? -> :unknown
      found -> found
    end
  end

  # Words that name another food than the one of the line.
  @asides [
    {~r/\x{200B}/u, ""},
    {~r/(?<!pomodori)(?<!pomodorini)\s+(?:sott[o'\s]*olio|all'olio(?:\s+d'oliva)?)\b/iu, ""},
    # Yellow-fleshed potatoes.
    {~r/\ba\s+pasta\s+(?:gialla|bianca|viola|rossa|soda|farinosa)\b|\bpasta\s+gialla\b/iu, ""},
    {~r/\bsemi[\s-]+integrale\b/iu, "semintegrale"},
    {~r/\bsenza\s+(?:burro|latte|uova)(?:\s+(?:o|e)\s+(?:burro|latte|uova))*\b/iu, ""},
    {~r/\bolio\s+di\s+semi\s+di\s+arachid[ei]\b/iu, "olio di semi"},
    # «crema % nocciole», where the figure was.
    {~r/\bcrema\s+(?:al\s+)?%\s*(?:di\s+)?/iu, "crema di "}
  ]

  defp plain(text) do
    Enum.reduce(@asides, text, fn {words, other}, text -> String.replace(text, words, other) end)
  end

  @kind_of_tofu ~r/silken|smoked|affumicat|vellutat|\bseta\b/iu
  @unsure ~r/\b(?:not|non|no|or|oppure)\b/iu

  @doc """
  A line without its notes in brackets. A note that says which tofu it is
  stays, before the word it names; one that leaves a choice does not.
  """
  def unbracket(text) do
    kinds =
      ~r/\(([^()]*)\)/u
      |> Regex.scan(text, capture: :all_but_first)
      |> List.flatten()
      |> Enum.filter(&(&1 =~ @kind_of_tofu and not (&1 =~ @unsure)))

    text = String.replace(text, ~r/\([^()]*\)/u, " ")

    if kinds != [] and text =~ ~r/\btofu\b/iu,
      do:
        String.replace(text, ~r/\btofu\b/iu, fn tofu -> Enum.join(kinds ++ [tofu], " ") end,
          global: false
        ),
      else: text
  end

  defp classify(text) do
    cond do
      Enum.any?([@page, @ignored_first, @drunk, @sweetening], &Regex.match?(&1, text)) -> :ignore
      found = named(text) -> found
      Regex.match?(@wheat, text) -> "farina"
      Regex.match?(@not_a_form, text) -> :unknown
      found = form(text) -> found
      Regex.match?(@ignored, text) -> :ignore
      true -> :unknown
    end
  end

  defp named(text) do
    Enum.find_value(@named, fn {form, words, others} ->
      (text =~ words and not (others != nil and text =~ others)) && form
    end)
  end

  defp form(text), do: Enum.find_value(@forms, fn {form, words} -> text =~ words && form end)

  @doc """
  `%{forms, by_line, mapped, unknown, ignored}` of the lines of a recipe: the
  distinct forms, the form of each line (nil without one) and how many lines fell
  in each case.
  """
  def lines(lines) do
    read = Enum.map(lines, &line/1)
    found = Enum.filter(read, &is_binary/1)

    by_line =
      for {text, form} <- Enum.zip(lines, read), do: is_binary(form) && choice(text, form)

    chosen = Enum.filter(by_line, &is_binary/1)

    %{
      forms: chosen |> Enum.uniq() |> Enum.sort(),
      by_line: Enum.map(by_line, &(&1 || nil)),
      mapped: length(found),
      unknown: Enum.count(read, &(&1 == :unknown)),
      ignored: Enum.count(read, &(&1 == :ignore))
    }
  end

  @drink "(?:soy|soia|oat|avena|almond|mandorl[ae]|rice|riso|hazelnut|nocciol[ae])"
  # The noun is shared («almond or soy milk») or said twice: «soy milk or
  # almond butter» names one drink only.
  @english "\\b#{@drink}(?:\\s+milk)?(?:\\s*,\\s*#{@drink})*,?\\s+or\\s+#{@drink}\\s+milk\\b"
  @italian "\\b(?:latte|bevanda)\\s+(?:vegetale\\s+)?di\\s+#{@drink}\\s+(?:o|oppure)\\s+(?:di\\s+)?#{@drink}(?=\\s*(?:$|[,;.]|q\\.?b))"
  @either "(?:#{@english}|#{@italian})"
  @drinks [
    {"bevanda di soia", ~r/soy|soia/iu},
    {"bevanda di avena", ~r/oat|avena/iu},
    {"bevanda di mandorla", ~r/almond|mandorl/iu},
    {"bevanda di riso", ~r/rice|riso/iu},
    {"bevanda di nocciola", ~r/hazelnut|nocciol/iu}
  ]

  # «Almond or soy milk»: one ingredient, the drink whoever cooks picks, never
  # both in the same dish. Written as the drinks with `|` between them.
  defp choice(text, form) do
    with true <- List.keymember?(@drinks, form, 0),
         [named] <- Regex.run(Regex.compile!(@either, "iu"), text) do
      for({drink, words} <- @drinks, named =~ words, do: drink) |> Enum.join("|")
    else
      _ -> form
    end
  end

  @doc "At least two forms and 70% of the lines that name a food."
  def enough?(%{forms: forms, mapped: mapped, unknown: unknown}),
    do: length(forms) >= 2 and mapped >= 0.7 * (mapped + unknown)
end
