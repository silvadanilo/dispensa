defmodule Dispensa.Sources.Mapping do
  @moduledoc """
  Ingredient lines, Italian or English, to the forms `Dispensa.Corpus.form/1`
  gives to the products of the catalogue. A line is a form, `:ignore` (water,
  salt, spices and the like, which are no form) or `:unknown`. It is better to
  leave a line unknown than to give it the form of another food.
  """

  # Read before the forms: foods that carry the name of another one.
  @not_a_form ~r/\b(
    coconut\s+(?:milk|cream|yogurt|oil\s+spray) | latte\s+di\s+cocco |
    (?:chickpea|burmese)\s+tofu | tofu\s+(?:shirataki|bacon|crumbles|feta) | soft(?<!silken\ssoft)\s+tofu |
    cacao\s+nibs | granella |
    (?:coconut|vanilla|strawberry)[\w\s-]*yogh?urt | yogurt\s+(?:di\s+cocco|greco) |
    panna(?!\s+(?:vegetale|di\s+soia)) |
    (?:almond|oat|rice|coconut|corn|flax)\s+(?:flour|meal) |
    farina(?!\s+di\s+ceci) | flour(?<!chickpea\sflour)(?<!gram\sflour) |
    malto | crema\s+(?:spalmabile|d[i']\s*(?:cacao|nocciol\w*)|al\s+cacao) | (?:chocolate|hazelnut)\s+spread |
    (?:vegan\s+)?butter(?<!peanut\sbutter)(?<!almond\sbutter)(?<!cashew\sbutter) |
    burro(?!\s+di\s+(?:arachidi|mandorl|anacardi|nocciol)) | cocoa\s+butter |
    sweet\s+potato(?:es)? | patat[ae]\s+(?:dolc[ei]|american[ae]) | white\s+chocolate |
    cioccolato\s+bianco | rice\s+paper | carta\s+di\s+riso | butternut | lemongrass |
    (?:cashew|hemp|flax)\s+milk | (?<!maple\s)syrup | sciroppo(?!\s+d[\W_]*acero) |
    juice(?<!lemon\sjuice)(?<!orange\sjuice)(?<!lime\sjuice) | succo(?!\s+di\s+(?:limone|arancia)) | ketchup | sprouts | germogli |
    vanilla\s+beans? | coffee\s+beans? | cream\s+cheese | cheese | formaggio | mozzarella | sausage | salsiccia
  )\b/iux

  # Read before the forms: a seasoning, a thickener or a tool named after a food.
  @ignored_first ~r/\b(
    extract | estratto | vinegar | aceto | broth | stock | brodo | \w*starch | amido | fecola |
    arrowroot | agar | zest | scorza | seasoning | pie\s+spice | lemon\s+pepper |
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
    liquid\s+smoke | cloves? | chiodi | cayenne | cardamom | cardamomo | fennel\s+seeds |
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
    {"bevanda di soia", ~r/soy\s*milk|(?:latte|bevanda)\s+(?:vegetale\s+)?di\s+soia/iu},
    {"bevanda di avena", ~r/oat\s*milk|(?:latte|bevanda)\s+(?:vegetale\s+)?d[i']\s*avena/iu},
    {"bevanda di mandorla", ~r/almond\s*milk|(?:latte|bevanda)\s+di\s+mandorl/iu},
    {"bevanda di riso", ~r/rice\s*milk|(?:latte|bevanda)\s+di\s+riso/iu},
    {"soia fermentata bianca",
     ~r/\bso[yi]a?\b[\w -]*yogh?urt|yogurt\s+(?:(?:bianco|naturale)\s+)?(?:di\s+soia|soy)/iu},
    {"crema di arachidi", ~r/peanut\s+butter|(?:burro|crema)\s+d[i']\s*arachidi/iu},
    {"crema di mandorle", ~r/almond\s+butter|(?:burro|crema)\s+di\s+mandorl/iu},
    {"crema di anacardi", ~r/cashew\s+butter|(?:burro|crema)\s+di\s+anacardi/iu},
    {"tahina", ~r/tahin(?:[ia]|\b)/iu},
    {"cacao amaro", ~r/\b(?:cocoa|cacao)\b/iu},
    {"cioccolato fondente",
     ~r/(?:dark|semi[- ]?sweet|bittersweet|vegan)\s+chocolate|chocolate\s+(?:chips|chunks)|cioccolato\s+fondente|gocce\s+di\s+cioccolato/iu},
    {"sciroppo d’acero", ~r/maple\s+syrup|sciroppo\s+d[\W_]*acero/iu},
    {"lievito", ~r/nutritional\s+yeast|lievito\s+(?:alimentare|in\s+scaglie)/iu},
    {"salsa di soia", ~r/soy\s*sauce|tamari|salsa\s+di\s+soia/iu},
    {"farina di ceci", ~r/chickpea\s+flour|gram\s+flour|besan|farina\s+di\s+ceci/iu},
    {"avena", ~r/\boats\b|rolled\s+oat|oatmeal|fiocchi\s+d[i']\s*avena/iu},
    {"granola", ~r/\b(?:granola|muesli)\b/iu},
    {"banana", ~r/\bbanan[ae]s?\b/iu},
    {"fragole", ~r/strawberr|fragol/iu},
    {"mirtilli", ~r/blueberr|mirtill/iu},
    {"lamponi freschi", ~r/raspberr|lampon/iu},
    {"mela", ~r/\bapples?\b(?!\s*sauce)|\bmel[ae]\b/iu},
    {"mango essiccato", ~r/dried\s+mango|mango\s+essiccat/iu},
    {"datteri", ~r/\bdates\b|medjool|datter[oi]\b/iu},
    {"frutta secca",
     ~r/\b(?:walnuts?|almonds?|hazelnuts?|pecans?|pine\s+nuts?|pistachios?|mandorle|nocciole|noci|pinoli|nuts)\b/iu},
    {"anacardi", ~r/cashews?|anacardi/iu},
    {"olio",
     ~r/\bolio\s+di\s+semi|(?:sunflower|sesame|flax\w*|hemp|pumpkin)[\s-]+(?:seed[\s-]+)?oil/iu},
    {"semi",
     ~r/\b(?:chia|flax\w*|hemp|sesame\s+seeds|pumpkin\s+seeds|sunflower\s+seeds|semi)\b/iu},
    {"olio", ~r/\b(?:olive|sesame|vegetable|canola|avocado|coconut|neutral)?\s*oil\b|\bolio\b/iu},
    {"succo di arancia", ~r/orange\s+juice|succo\s+d[i']\s*arancia/iu},
    {"uvetta", ~r/raisins|uvetta|uva\s+passa/iu},
    {"cetrioli", ~r/cucumbers?|cetriol/iu},
    {"porri", ~r/\bleeks?\b|\bporri?\b/iu},
    {"cavolo nero", ~r/\bkale\b|cavolo\s+nero/iu},
    {"cavolo cappuccio", ~r/cabbage|cavolo\s+cappuccio/iu},
    {"asparagi", ~r/asparag/iu},
    {"maionese", ~r/mayo(?:nnaise)?\b|maionese/iu},
    {"panna vegetale",
     ~r/panna\s+(?:vegetale|di\s+soia)|(?:vegan|soy|oat|dairy[- ]free)\s+(?:\w+\s+)?cream\b(?!\s+cheese)/iu},
    {"limone", ~r/\b(?:lemons?|limon[ei])\b/iu},
    {"pasta di legumi",
     ~r/(?:chickpea|lentil|bean)\s+pasta|pasta\s+di\s+(?:ceci|lenticchie|legumi|piselli)/iu},
    {"pasta",
     ~r/\b(?:pasta|spaghetti|penne|fusilli|linguine|rigatoni|fettuccine|noodles|tagliatelle|orecchiette|lasagn[ae])\b(?!\s+(?:sauce|di\s+(?:curry|miso)))/iu},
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
    {"fagioli", ~r/\bbeans?\b|cannellini|borlotti|fagioli/iu},
    {"piselli", ~r/\bpeas\b|pisell/iu},
    {"hummus", ~r/hummus/iu},
    {"sugo",
     ~r/passata|marinara|pasta\s+sauce|tomato\s+(?:paste|sauce|puree)|(?:crushed|diced|canned|peeled)\s+tomato|sugo|concentrato\s+di\s+pomodoro|polpa\s+di\s+pomodoro|pelati/iu},
    {"pomodorini", ~r/tomato|pomodor/iu},
    {"spinaci", ~r/spinach|spinaci/iu},
    {"broccoli", ~r/broccoli/iu},
    {"cavolfiore", ~r/cauliflower|cavolfiore/iu},
    {"carote", ~r/carrots?|carot[ae]/iu},
    {"zucchine", ~r/zucchin|courgette/iu},
    {"zucca", ~r/pumpkin|\bsquash\b|\bzucca\b/iu},
    {"melanzane", ~r/eggplant|aubergine|melanzan/iu},
    {"peperoni", ~r/bell\s+peppers?|peperon[ei]\b/iu},
    {"funghi", ~r/mushrooms?|funghi/iu},
    {"carciofi", ~r/artichoke|carciof/iu},
    {"avocado", ~r/avocado/iu},
    {"mais", ~r/\b(?:sweet\s*corn|corn|mais)\b(?!\s*starch)/iu},
    {"olive", ~r/\bolives?\b/iu},
    {"insalata", ~r/lettuce|arugula|rocket|insalata|rucola|salad\s+greens|radicchio/iu},
    {"patate", ~r/potato|patat/iu},
    {"pane", ~r/\b(?:bread(?!\s*crumbs)|pane(?!\s*grattugiato)|baguette|toast)\b/iu},
    {"piadina", ~r/tortillas?|\bwraps?\b|piadin/iu}
  ]

  @doc "The forms a line can be mapped to."
  def forms, do: @forms |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

  @doc "A form, `:ignore` or `:unknown`. Alternatives after «or» are left aside."
  def line(text) do
    text =
      text
      |> unbracket()
      |> String.replace(~r/[*()]/u, " ")

    first = text |> String.split(~r/\s(?:or|oppure)\s/iu) |> hd()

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

    %{
      forms: found |> Enum.uniq() |> Enum.sort(),
      mapped: length(found),
      unknown: Enum.count(read, &(&1 == :unknown)),
      ignored: Enum.count(read, &(&1 == :ignore))
    }
  end

  @doc "At least two forms and 70% of the lines that name a food."
  def enough?(%{forms: forms, mapped: mapped, unknown: unknown}),
    do: length(forms) >= 2 and mapped >= 0.7 * (mapped + unknown)
end
