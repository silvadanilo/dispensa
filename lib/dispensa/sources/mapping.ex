defmodule Dispensa.Sources.Mapping do
  @moduledoc """
  Ingredient lines, Italian or English, to the forms `Dispensa.Corpus.form/1`
  gives to the products of the catalogue. A line is a form, `:ignore` (water,
  salt, spices and the like, which are no form) or `:unknown`. It is better to
  leave a line unknown than to give it the form of another food.

  A generic name («latte vegetale», «mixed nuts») is read as one of the generic
  forms of `Dispensa.Corpus.generics/0`: the cook chooses the product.
  """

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
    burro(?!\s+(?:vegetale|(?:di\s+)?(?:arachidi|mandorl|anacardi|nocciol|frutta\s+secca))) | cocoa\s+butter |
    sweet\s+potato(?:es)? | patat[ae]\s+(?:dolc[ei]|american[ae]) | white\s+chocolate |
    cioccolato\s+bianco | rice\s+paper | carta\s+di\s+riso | butternut | lemongrass |
    (?:cashew|hemp|flax|quinoa)\s+milk | (?<!maple\s)(?<!agave\s)syrup |
    sciroppo(?!\s+(?:d[\W_]*)?(?:acero|agave)) |
    juice(?<!lemon\sjuice)(?<!orange\sjuice)(?<!lime\sjuice) | succo(?!\s+(?:di\s+)?(?:mezz[oa]\s+)?(?:limone|arancia)) | ketchup | (?<!brussels\s)(?<!brussel\s)sprouts | germogli |
    vanilla\s+beans? | coffee\s+beans? | cream\s+cheese | pesto | frozen\s+dessert | cashew\s+sauce |
    pasta\s+(?:sfoglia|frolla|brise|bris[èé]|fillo|phyllo|madre) | tortilla\s+chips | mirtilli\s+rossi |
    (?:chocolate|cioccolato)[\w\s-]*(?:cookies|biscott\w*) | black\s+bean[\w\s]*sauce |
    beet(?:\s*root)?\s+powder | barbabietol\w+\s+in\s+polvere | chocolate\s+hazelnut |
    chutney | fette\s+biscottate | arance\s+candite | candied\s+orange | crema\s+(?:al|alla|di)\s+(?:nocciol|pistacch)\w* |
    panna\s+(?:vegetale\s+)?d[i']\s*(?:avena|mandorl\w*) | cheese | formaggio | mozzarella | sausage | salsiccia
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
    gochujang | curry\s+paste | miso
  )\b/iux

  # Read after the forms: «tofu al basilico» is tofu, «basilico» alone a herb.
  @ignored ~r/\b(
    water | acqua | salt | sale | pepper(?!s) | pepe(?!ron) | spices? | spezie | erbe |
    baking\s+(?:powder|soda) | bicarbonato | cremor | lievito\s+(?:per\s+dolci|di\s+birra|istantaneo|secco) |
    instant\s+yeast | active\s+dry\s+yeast | vanilla | vaniglia |
    cinnamon | cannella | turmeric | curcuma | paprika | cumin | cumino | oregano | origano |
    basil | basilico | parsley | prezzemolo | rosemary | rosmarino | thyme | timo | sage |
    salvia | mint | menta | cilantro | coriander | coriandolo | dill | aneto | nutmeg |
    noce\s+moscata | ginger | zenzero | chil[il]i?\s+(?:powder|flakes) | peperoncino |
    garlic | aglio | onion | cipoll[ae] | scallions? | shallots? | scalogno | sugar | zucchero |
    sweetener | dolcificante | masala | curry\s+powder | ice\s+cubes | ghiaccio | kala\s+namak |
    liquid\s+smoke | cloves? | chiodi | cayenne | allspice | marjoram | maggiorana | alloro |
    zafferano | saffron | sumac | za.atar | fenugreek | as[ao]f[oe]+tida | cream\s+(?:of\s+)?tartar |
    herbs? | curry | chill?(?:i|e)(?:s|es)? | jalape\w+ | serrano | gochugaru | matcha |
    lievito\s+in\s+polvere | molasses | melassa | cardamom | cardamomo | fennel\s+seeds |
    bay\s+lea(?:f|ves) | chives | erba\s+cipollina | green\s+onions? | cipollotto | capers |
    capperi | bouillon | agave | (?:eritrit|xilit|stevi)\w*
  )\b/iux

  # The first expression that matches gives the form, so the narrow come first.
  @forms [
    {"pomodori secchi", ~r/sun[- ]?dried\s+tomato|pomodori\s+secchi/iu},
    {"tofu", ~r/(?:firm|compatto)\s+(?:or|oppure)\s+silken/iu},
    {"tofu vellutato",
     ~r/silken[\w\s-]*\btofu|tofu[\w\s-]*\b(?:vellutato|morbido|seta|silken)\b/iu},
    {"tofu affumicato", ~r/smoked[\w\s-]*\btofu|tofu[\w\s-]*\baffumicato/iu},
    {"tofu alle erbe", ~r/tofu\s+(?:al\s+basilico|alle\s+(?:erbe|olive|verdure))/iu},
    {"tofu", ~r/\btofu\b/iu},
    {"tempeh", ~r/\btempeh\b/iu},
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
     ~r/(?:plant(?:[- ]based)?|non[- ]?dairy|dairy[- ]free|vegan)\s+(?:(?:plain|unsweetened|natural|dairy[- ]free)[\s,]+){0,2}(?:cream\/)?milk\b|\bmilk\s+of\s+(?:your\s+)?choice|\b(?:any|favou?rite)\s+(?:\w+\s+)?milk\b|latte\s+(?:vegetale(?!\s+(?:di\b|d['’]|a\s+base))|a\s+(?:scelta|piacere))|bevanda\s+vegetale(?!\s+(?:di\b|d['’]|a\s+base))|plant[- ]based\s+cream\/milk/iu},
    {"soia fermentata bianca",
     ~r/\bso[yi]a?\b[\w -]*yogh?urt|yogurt\s+(?:(?:vegetale|bianco|naturale)\s+){0,2}(?:di\s+soia|soy)/iu},
    {"generico:yogurt vegetale",
     ~r/(?:(?:plant(?:[- ]based)?|non[- ]?dairy|dairy[- ]free|vegan)\s+(?:(?:plain|unsweetened|natural|thick|dairy[- ]free)[\s,-]+){0,2}|\bplain\s+(?:unsweetened\s+)?)yogh?urt(?![\s-]*(?:sauce|dressing|covered|starter|culture))|yogurt\s+vegetale(?!\s+(?:di\b|d['’]|a\s+base))/iu},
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
     ~r/(?:dark|semi[- ]?sweet|bittersweet|vegan)\s+chocolate|chocolate\s+(?:chips|chunks)|cioccolato\s+fondente|gocce\s+di\s+cioccolato/iu},
    {"sciroppo d’acero", ~r/maple\s+syrup|sciroppo\s+d[\W_]*acero/iu},
    {"lievito", ~r/nutritional\s+yeast|lievito\s+(?:alimentare|in\s+scaglie)/iu},
    {"salsa di soia", ~r/soy\s*sauce|tamari\b|salsa\s+di\s+soia/iu},
    {"farina di ceci", ~r/chickpea\s+flour|gram\s+flour|besan|farina\s+di\s+ceci/iu},
    {"pangrattato",
     ~r/bread\s*crumbs|pangrattato|pan[e]?\s+(?:grattugiato|grattato)|\bpanko\b/iu},
    {"corn flakes", ~r/corn\s*flakes/iu},
    {"cereali soffiati", ~r/rice\s+(?:krispies|crisp)|crispy\s+rice|(?:riso|farro)\s+soffiato/iu},
    {"avena", ~r/\boats\b|rolled\s+oat|oatmeal|fiocchi\s+d[i']\s*avena/iu},
    {"granola", ~r/\b(?:granola|muesli)\b/iu},
    {"banana", ~r/\bbanan[ae]s?\b/iu},
    {"uva", ~r/\buva\s+fragola|\bgrapes\b|\buva\b(?!\s+(?:passa|sultanina))/iu},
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
    {"semi",
     ~r/\b(?:chia|flax\w*|hemp|sesame\s+seeds|pumpkin\s+seeds|sunflower\s+seeds|squash\s+seeds|poppy\s+seeds|pepitas|semi)\b/iu},
    {"olio", ~r/\b(?:olive|sesame|vegetable|canola|avocado|coconut|neutral)?\s*oil\b|\bolio\b/iu},
    {"succo di arancia", ~r/orange\s+juice|succo\s+d[i']\s*arancia/iu},
    {"uvetta", ~r/raisins|uvetta|uva\s+passa/iu},
    {"cetrioli", ~r/cucumbers?|cetriol/iu},
    {"porri", ~r/\bleeks?\b|\bporr[oi]\b/iu},
    {"cavolo nero", ~r/\bkale\b|cavolo\s+nero/iu},
    {"cavolo cappuccio", ~r/cabbage|cavolo\s+cappuccio/iu},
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
    {"pasta",
     ~r/\b(?:pasta|spaghetti|penne|fusilli|linguine|rigatoni|fettuccine|noodles|tagliatelle|orecchiette|farfalle|macaroni|maccheroni|rotini|paccheri|conchiglie|vermicelli|soba|lasagn[ae])\b(?!\s+(?:sauce|di\s+(?:curry|miso)))/iu},
    {"gnocchi", ~r/gnocchi/iu},
    {"cous cous", ~r/couscous|cous\s+cous/iu},
    {"riso", ~r/\b(?:rice|riso|basmati)\b/iu},
    {"cereali",
     ~r/quinoa|bulgur|\bfarro\b|\borzo\b|barley|buckwheat|millet|miglio|grano\s+saraceno/iu},
    {"ceci", ~r/chickpeas?|garbanzo|\bceci\b/iu},
    {"lenticchie", ~r/lentils?|lenticchi/iu},
    {"fagioli neri", ~r/black\s+beans?|fagioli\s+neri/iu},
    {"edamame", ~r/edamame/iu},
    {"fagiolini", ~r/green\s+beans?|fagiolini/iu},
    {"generico:fagioli",
     ~r/beans\s+of\s+(?:your\s+)?choice|\bany\s+beans\b|fagioli\s+a\s+scelta/iu},
    {"fagioli", ~r/\bbeans?\b|cannellini|borlotti|fagioli/iu},
    {"generico:legumi", ~r/\blegumes?\b|\blegumi\b/iu},
    {"piselli", ~r/\bpeas\b|pisell/iu},
    {"hummus", ~r/hummus/iu},
    {"sugo",
     ~r/passata|marinara|pasta\s+sauce|tomato\s+(?:paste|sauce|puree)|(?:crushed|diced|canned|peeled)\s+tomato|sugo|concentrato\s+di\s+pomodoro|polpa\s+di\s+pomodoro|pelati/iu},
    {"pomodorini", ~r/tomato|pomodor/iu},
    {"spinaci", ~r/spinach|spinaci/iu},
    {"broccoli", ~r/broccol[oi]/iu},
    {"cavolfiore", ~r/cauliflower|cavolfiore/iu},
    {"carote", ~r/carrots?|carot[ae]/iu},
    {"zucchine", ~r/zucchin|courgette/iu},
    {"zucca", ~r/pumpkin|\bsquash\b|\bzucca\b/iu},
    {"melanzane", ~r/eggplant|aubergine|melanzan/iu},
    {"peperoni", ~r/bell\s+peppers?|peperon[ei]\b/iu},
    {"funghi", ~r/mushrooms?|funghi/iu},
    {"carciofi", ~r/artichoke|carciof/iu},
    {"avocado", ~r/avocado/iu},
    {"mais", ~r/\b(?:sweet\s*corn|corn|mais)\b(?!\s*(?:starch|tortilla))/iu},
    {"olive", ~r/\bolives?\b/iu},
    {"insalata",
     ~r/lettuce|arugula|rocket|insalata|rucola|salad\s+greens|radicchio|misticanza/iu},
    {"bieta", ~r/\bchard\b|\bbiet(?:a|e|ol[ae])\b/iu},
    {"generico:verdura a foglia",
     ~r/(?:leafy|mixed(?:\s+baby)?|baby)\s+greens|greens\s+(?:of\s+)?(?:your\s+)?choice|^\W*(?:(?:fresh|handful|of)\W+)*greens\W*$|verdur[ae]\s+a\s+foglia/iu},
    {"cavolini", ~r/brussels?\s+sprouts|cavol(?:ini|etti)\s+di\s+bruxelles/iu},
    {"finocchi", ~r/\bfennel\b(?!\s*(?:seeds?|powder|pollen))|\bfinocch(?:io|i)\b/iu},
    {"barbabietole", ~r/\bbeets?\b|beetroot|barbabietol/iu},
    {"patate", ~r/potato|patat/iu},
    {"arancia",
     ~r/\boranges?\b(?!\s+(?:blossom|flower|liqueur|or\s+\w+\s+bell))|\baranc(?:ia|e)\b/iu},
    {"pera", ~r/\bpears?\b|\bper[ae]\b/iu},
    {"pesca", ~r/\bpeach(?:es)?\b|\bpesc(?:a|he)\b/iu},
    {"mango", ~r/\bmango\b/iu},
    {"ananas", ~r/pineapple|\bananas\b/iu},
    {"kiwi", ~r/\bkiwis?\b/iu},
    {"melagrana", ~r/pomegranate\s+(?:seeds|arils)|melagran|melograno/iu},
    {"fichi secchi", ~r/dried\s+figs?|fichi\s+secchi/iu},
    {"fichi", ~r/\bfigs?\b|\bfichi\b/iu},
    {"frutti di bosco", ~r/(?:mixed|frozen)\s+berries|^\W*berries|frutti\s+(?:di\s+)?bosco/iu},
    {"pane", ~r/\b(?:bread(?!\s*crumbs)|pane(?!\s*grattugiato)|baguette|toast)\b/iu},
    {"piadina", ~r/tortillas?|\bwraps?\b|piadin/iu}
  ]

  @doc "The forms a line can be mapped to."
  def forms, do: @forms |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

  # «almond or soy milk», «peanut or almond butter»: the noun belongs to both, so
  # the first is read with it and not as almonds or peanuts.
  @first "almond|soy|oat|rice|cashew|coconut|hazelnut|pumpkin|sunflower|sesame|corn|peanut|walnut|pecan|pistachio|olive|avocado|canola|vegetable"
  @more "almond|soy|oat|rice|cashew|coconut|sunflower|pumpkin|sesame|flour|peanut|hazelnut|walnut|pecan|pistachio|olive|avocado|canola|vegetable|seed"
  @shared Regex.compile!(
            "\\b(#{@first})(?:\\s*,\\s*(?:#{@more}))*,?\\s+or\\s+" <>
              "(?:(?:light|lite)\\s+)?(?:#{@more})\\s+(milk|seeds|tortillas|butter|oil|flour|sauce)\\b",
            "iu"
          )

  # Flour of wheat, the only one that says nothing more than «farina».
  @wheat ~r/^\W*(?:(?:all[- ]purpose|all|purpose|plain|wheat|whole|whole[- ]wheat|bread|pastry|self[- ]rising|unbleached|white|regular|organic|sifted)\W+)*flour\b(?!\s*tortilla)|^\W*(?:di\s+)?farina(?:\s+(?:di\s+)?(?:grano|tenero|tipo|o|integrale|bianca|manitoba|semintegrale|q\.?b\.?))*\W*$/iu

  @doc "A form, `:ignore` or `:unknown`. Alternatives after «or» are left aside."
  def line(text) do
    text =
      text
      |> unbracket()
      |> String.replace("’", "'")
      |> String.replace(~r/[*()]/u, " ")
      |> String.replace(@shared, "\\1 \\2")

    first = text |> String.split(~r/\s(?:or|oppure|o\s+altr[oaie])\s/iu) |> hd()

    case classify(first) do
      :unknown -> classify(text)
      found -> found
    end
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
      Regex.match?(@ignored_first, text) -> :ignore
      Regex.match?(@wheat, text) -> "farina"
      Regex.match?(@not_a_form, text) -> :unknown
      found = form(text) -> found
      Regex.match?(@ignored, text) -> :ignore
      true -> :unknown
    end
  end

  defp form(text), do: Enum.find_value(@forms, fn {form, words} -> text =~ words && form end)

  @doc """
  `%{forms, mapped, unknown, ignored}` of the lines of a recipe: the distinct
  forms and how many lines fell in each case.
  """
  def lines(lines) do
    read = Enum.map(lines, &line/1)
    found = Enum.filter(read, &is_binary/1)

    chosen =
      for {text, form} <- Enum.zip(lines, read), is_binary(form), do: choice(text, form)

    %{
      forms: chosen |> Enum.uniq() |> Enum.sort(),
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
