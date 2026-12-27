defmodule Dispensa.Cookbook.Title do
  @moduledoc """
  The course that an Italian title says. The first word that names a dish counts: a
  food said after «con», «e» or «al» is only what goes with it.
  """
  alias Dispensa.Finder

  # Said of an ingredient, «dolce» makes no dish sweet.
  # A sweet potato says nothing of the dish, not even that it is a savoury one.
  @sweet_potato ~r/\b(?:patat[ae](?:\s+americane)?\s+dolc[ei]|patat[ae]\s+americane)\b/u
  @adjective ~r/\b((?:batat|peperon|peperoncin|pomodor|pomodorin|cipoll|carot|zucc)\w*(?:\s+americane)?|paprika|senape|mais|soia)\s+dolc[ei]\b/u
  # These name a food that the dish is only made with.
  @made_with ~r/\b(?:carta|farina|latte|fiocchi|olio)\s+(?:di|d['’])\s*\w+/u
  # What follows one of these goes with the dish.
  @goes_with ~r/\b(?:con|e|al|alla|allo|alle|ai|agli|in)\b|\ball['’]|&|\+/u

  @drink_first ~r/\A(?:latte\s+(?:di|d['’]|vegetale)|sciroppo|cocktail|frappe|frullato|smoothie|milkshake|centrifug\w+|estratto|succo|tisana|infuso|liquore|bevanda|bibita|cioccolata\s+calda|sangria|limonata|orzata|horchata|golden\s+milk|bubble\s+(?:milk|tea)|pumpkin\s+spice\s+latte|preparato\s+per\s+cioccolata)\b/u
  @drink ~r/\b(?:frappe|frullato|smoothie|milkshake|cocktail|bevanda)\b/u

  @breakfast ~r/\b(?:colazione|porridge|overnight|granola|pancakes?|waffles?)\b/u

  @savoury_word ~r/\bsalat[aeio]\b/u
  @both ~r/\bdolci\s+e\s+salat/u
  @sweet_word ~r/\bdolc[ei]\b|\bcioccolat|\bcacao\b|\bvaniglia|marmellat|confettur|caramell|pasticc?i?er|amaren|ciliegi|fragol|lampon|mirtill|\bbanan|\bcaffe\b|\bzuccher|carnevale|datteri/u
  @savoury_food ~r/cipoll|\baglio\b|spinac|carciof|radicchio|peperon[ei]|melanzan|broccol|zucchin|\bcavol|\bfungh|\bporr[oi]\b|asparag|pomodor|\bolive\b|capperi|senape|\bcurry\b|verdur|ortaggi|pisell|\bceci\b|lenticch|fagiol|\bpatat|erbett|erbazzone|friariell|cime di rapa|scarola|bietol|seitan|tempeh|fiori di zucc|\bpesto\b|\bfeta\b|rucola|finocch|salsicc|polenta|formaggi|fontina|mozzarella/u
  @savoury_forms ~w(asparagi bieta broccoli carciofi cavolfiore cavolini fagiolini finocchi funghi
                    melanzane peperoni pomodorini porri spinaci sugo olive patate ceci fagioli
                    lenticchie piselli) ++ ["pomodori secchi", "salsa di soia"]

  # Always a dough or a bowl of sweets, savoury only when the title says «salato».
  @sweet ~r/\b(?:panettone|pandoro|colomba|bombolon\w*|crema\s+(?:pasticc?i?era|catalana|chantilly|al\s+caramello)|biancomangiare|panna\s?cotta|pannacotta|macedonia|marmellat\w*|confettur\w*|composta|gelat[oi]|gelatin[io]|gelo|sorbett\w*|semifreddo|ghiacciol\w*|pralin\w+|magnum|merendine|frozen\s+yogurt|(?:pasta\s+)?frolla|budin[oi]|tiramisu|cheese\s?cake|ciscake|brownies?|blondies?|cookies?|bavarese|chiacchiere|zeppole|pasticciott\w*|savoiardi|madeleines?|baklava|lokum|croccante\s+(?:al|di)|caramelle|ghiaccia|frosting|cioccolatini|cioccolat[oa]|torrone|struffoli|donuts?|krapfen|cinnamon|castagnaccio|veneziana|gubana|linzer|creme\s+caramel|kanten|fudge|bounty|anko|lamington|bignole|dessert|dolc[ei]|dolcetti|riso\s?latte|french\s+toast|pan\s+(?:di\s+(?:spagna|zenzero|limone)|d['’]arancio|brioche)|banana\s+bread|apple\s+pie|pecan\s+pie|pumpkin\s+pie|fette\s+biscottate|miele|burro\s+di\s+(?:mele|pere|zucca)|latte\s+condensato|nutella|lemon\s+curd|mango\s+curd|baci\s+di\s+dama|canestrelli|grisbi|girelle|mou|pastiera)\b/u
  # These are savoury too: the title or the foods say which.
  @dough ~r/\b(?:tort[ae]|tortin[aei]|tortell[ei]tte|muffins?|pancakes?|plum\s?cake|cake|ciambell\w*|crostat\w*|biscott\w*|cornett\w*|croissants?|brioches?|strudel|crumble|cobbler|clafoutis|sbriciolata|sbrisolona|frittell[ae]|crepes?|crespelle|scones?|cantucci|meringhe|bigne|cannoli|cannoncini|tarte?\s+tatin|tartelette|tartellette|(?:mini\s?)?pie|pasticcini|galette|millefoglie|barrett[ae]|tartuf\w+|palline|bocconcini\s+al\s+cioccolato|mousse|mug\s+cake|sfogli\w+\s+dolc\w+)\b/u

  @spread_first ~r/\A\W*(?:(?:come\s+(?:fare|preparare)\s+)?(?:(?:il|la|lo|i|le|un|uno|una)\s+)?)(?:'?nduja|grana|vegorino|formaggi[oe]|formaggella|stracchino|stacchino|ricotta|mozzarella|philadelphia|yogurt|panna(?!\s?cotta)|margarina|burro|senape|tahin\w*|dado|grattugiato|parmigiano|jocca|feta|crema\s+di\s+(?:mandorle|anacardi|arachidi|nocciole|pistacchi|semi|sesamo|noci))\b/u
  @sauce ~r/\b(?:pesto|pesti|salsa|salse|hummus|humus|maionese|mayo|guacamole|besciamella|ketchup|vinaigrette|condimento|tapenade|chutney|ragu|sugo|babaganoush|muhammara|tzatziki|gravy|dressing|pate|spalmabile|melassa)\b/u

  @soup ~r/\b(?:zupp\w+|minestr\w+|vellutat[ae]|soup|chowder|gazpacho|ribollita|shorba)\b/u
  # These win wherever they are.
  @always_soup ~r/\b(?:zupp\w+|minestr\w+|vellutat[ae])\b/u

  # A dish that its own name says, whatever the site files it under.
  @named [
    {"panino",
     ~r/\b(?:piadin[ae]|piada|burgers?|hamburger|panin[oi]|wraps?|toasts?|sandwich(?:es)?|tramezzin[oi]|tacos?|burritos?|bagel|onigirazu)\b/u},
    {"pane",
     ~r/\b(?:pane|panfocaccia|bread|focacc\w+|grissini|crackers?|taralli|pizz(?:a|e|etta|ette)|pinsa|flat\s?bread|gnocco\s+fritto|pasta\s+brise|arepas|pao\s+de\s+queijo)\b/u},
    {"antipasto",
     ~r/\b(?:antipast\w+|bruschett\w+|crostin[oi]|croston[ei]|tartine|vol\s+au\s+vent|stuzzichini|salatini|patatine|bastoncini\s+di\s+mozzarella|salvia\s+fritta|faux\s+gras|summer\s+rolls|fataya)\b/u},
    {"insalata", ~r/\b(?:insalat\w+|salad|coleslaw|panzanella)\b/u},
    {"primo",
     ~r/\b(?:risott\w+|risoni|lasagn\w+|pasta(?!\s+(?:frolla|brise|sfoglia|fillo|matta|choux|madre|di\s+))|spaghett\w+|gnocch\w+|tagliatelle|tagliolini|tajarin|penne|pennette|mezze\s+(?:maniche|penne)|mezzi\s+paccheri|paccheri|linguine|fettuccine|tortiglioni|orzotto|pappardelle|orecchiette|trofie|bucatini|cannelloni|ravioli|tortell[io]\w*|agnolotti|fusilli|farfalle|rigatoni|sedanini|conchiglie|conchiglioni|caserecce|casarecce|cavatelli|strozzapreti|busiate|pici|maltagliati|malloreddus|pizzoccheri|spatzle|noodles?|udon|soba|aneletti|ramen|carbonara|amatriciana|calamarata|pierogi)\b/u},
    {"secondo", ~r/\b(?:piadifrittata|pulled\s+pork|cordon\s+bleu|wellington|tagliata\s+di)\b/u}
  ]

  # A food or a way of cooking: the site knows better, when it says.
  @hinted [
    {"secondo",
     ~r/\b(?:polpett\w+|cotolett\w+|spezzatino|scaloppin\w+|seitan|tofu|tempeh|falafel|frittat\w+|farifrittata|farinata|nuggets|quiche|arrosto\s+di|burger|medaglioni|bistecc\w+|straccetti|stufato)\b/u},
    {"primo", ~r/\b(?:riso|polenta|cous\s?cous|fregola|orzo|farro|quinoa|bulgur|avena)\b/u},
    {"zuppa", ~r/\bmacco\b/u},
    {"antipasto", ~r/\b(?:involtini|fagottini|cuori\s+di\s+pasta|roselline)\b/u},
    {"contorno", ~r/\A(?:patate|topinambur)\b/u}
  ]

  @doc """
  `{:sure, course}` when the dish is named, `{:hint, course}` when only a food is, else nil.
  `forms` tell a savoury dough from a sweet one.
  """
  def course(title, forms) do
    title = plain(title)
    text = String.replace(title, @made_with, " ")

    cond do
      title =~ @drink_first or head?(title, @drink) ->
        {:sure, "bevanda"}

      title =~ @breakfast and not (title =~ @savoury_word) ->
        {:sure, "colazione"}

      text =~
          ~r/\b(?:torta|crostata|strudel)\b[^,]*\bsalat[ao]\b|\btorta\s+(?:rustica\s+)?di\s+verdure/u ->
        {:sure, "secondo"}

      true ->
        first(text, forms)
    end
  end

  @doc "The title without the accents, and without the «dolce» of an ingredient."
  def plain(title) do
    title
    |> Finder.plain()
    |> String.replace(@sweet_potato, "batate")
    |> String.replace(@adjective, "\\1")
  end

  # The earliest word of a dish, among all the kinds.
  defp first(text, forms) do
    spread = if text =~ @spread_first, do: [{0, {:sure, "salsa"}}], else: []

    found =
      for {kind, words} <-
            [sweet: @sweet, dough: @dough, sauce: @sauce, soup: @soup] ++
              Enum.map(@named, fn {course, words} -> {{:sure, course}, words} end) ++
              Enum.map(@hinted, fn {course, words} -> {{:hint, course}, words} end),
          at = position(text, words) do
        {at, kind}
      end

    soup? = position(text, @always_soup) != nil

    case Enum.min_by(spread ++ found, &elem(&1, 0), fn -> nil end) do
      nil ->
        if sweet_only?(text, forms), do: {:sure, "dolce"}

      {at, :sauce} ->
        # «Ripieni di salsa»: the sauce is only the filling.
        if binary_part(text, 0, at) =~ ~r/ripien/u,
          do: {:hint, "antipasto"},
          else: {:sure, sauce(text)}

      _ when soup? ->
        {:sure, "zuppa"}

      {_, :soup} ->
        {:sure, "zuppa"}

      {_, :sweet} ->
        {:sure, sweet(text)}

      {_, :dough} ->
        {:sure, dough(text, forms)}

      {_, {:hint, _} = found} ->
        if (sweet_only?(text, forms) or said_sweet?(text)) and not (text =~ ~r/seitan|tofu/u),
          do: {:sure, "dolce"},
          else: found

      # «Ravioli dolci», «sandwich dolci»; bread stays bread.
      {_, {_, course} = found} when course in ~w(primo panino antipasto) ->
        if said_sweet?(text), do: {:sure, "dolce"}, else: found

      {_, found} ->
        found
    end
  end

  defp said_sweet?(text),
    do: text =~ ~r/\bdolc[ei]\b/u and not (text =~ @savoury_word) and not (text =~ @both)

  # No dish is named: chocolate or berries, and nothing savoury.
  defp sweet_only?(text, forms) do
    text =~ @sweet_word and not (text =~ @savoury_word) and not (text =~ @savoury_food) and
      not Enum.any?(forms, &(&1 in @savoury_forms or &1 == "tempeh"))
  end

  defp head?(text, words), do: position(text, words) != nil

  @doc "Whether the title only names a sauce beside the dish, as in «ceci con salsa»."
  def sauce_beside?(title) do
    title = plain(title)
    title =~ @sauce and position(title, @sauce) == nil
  end

  # Where the word of a dish is, when nothing before it says that it goes with another.
  defp position(text, words) do
    with [{at, _} | _] <- Regex.run(words, text, return: :index),
         false <- binary_part(text, 0, at) =~ @goes_with do
      at
    else
      _ -> nil
    end
  end

  # A cream of chocolate to spread is a sweet.
  defp sauce(text),
    do: if(text =~ ~r/spalmabile.*(?:cioccolat|cacao)/u, do: "dolce", else: "salsa")

  defp sweet(text) do
    cond do
      not (text =~ @savoury_word) or text =~ @both -> "dolce"
      text =~ ~r/\bpane?\b|french/u -> "pane"
      true -> "antipasto"
    end
  end

  defp dough(text, forms) do
    savoury? =
      text =~ @savoury_word or
        (not (text =~ @sweet_word) and
           (text =~ @savoury_food or Enum.any?(forms, &(&1 in @savoury_forms))))

    cond do
      not savoury? or text =~ @both ->
        "dolce"

      text =~
          ~r/\A\W*(?:\w+\s+)?(?:muffin|cornett|croissant|brioche|biscott|tartuf|palline|barrett|cannol|bigne|mousse|scone|cantucci|pasticcini)/u ->
        "antipasto"

      true ->
        "secondo"
    end
  end
end
