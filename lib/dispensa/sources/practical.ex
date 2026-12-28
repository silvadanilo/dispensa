defmodule Dispensa.Sources.Practical do
  @moduledoc """
  The practical facts of a recipe page: minutes of work and in all, how many it
  serves, the tools it cannot do without and how long the finished dish keeps.
  Only these facts come out, never a sentence of the page. A doubt gives nothing.
  """
  alias Dispensa.Sources.{Mapping, Page, Text}
  alias Dispensa.Tools

  @most_minutes 10_000
  @most_serves 100
  # A longer preparation holds a rise or a soak: it is no work of the cook.
  @most_active 240
  @most_days 180

  @doc """
  `"minutes"`, `"serves"`, `"tools"` and `"keeps"` of a page, each only when the
  page says it. `savoury?` allows a yield that is a bare number.
  """
  def facts(recipe, html, savoury?) do
    lines = Text.lines(html)
    # A page read from its text has no data: the same facts are in its lines.
    text? = is_list(recipe["amountLines"])
    title = recipe["name"] |> to_string() |> Page.unescape()

    %{
      "minutes" => if(text?, do: written_minutes(lines), else: minutes(recipe)),
      "serves" =>
        if(text?, do: written_serves(lines), else: serves(recipe["recipeYield"], savoury?)),
      "tools" => tools(recipe, title),
      "keeps" => keeps(recipe, lines, title, text?)
    }
    |> Map.reject(fn {_, value} -> value in [nil, [], %{}] end)
  end

  # ---------------------------------------------------------------- minutes

  # A part that is there and cannot be read leaves no sum to trust.
  defp minutes(recipe) do
    [prep, cook, total] =
      Enum.map(~w(prepTime cookTime totalTime), fn key ->
        case {recipe[key], duration(recipe[key])} do
          {value, nil} when value in [nil, "", "PT", "PT0M", "PT0S"] -> nil
          {_, nil} -> :broken
          {_, minutes} -> minutes
        end
      end)

    cond do
      is_integer(total) -> times(number_of(prep), number_of(cook), total)
      :broken in [prep, cook] -> nil
      true -> times(prep, cook, nil)
    end
  end

  defp number_of(:broken), do: nil
  defp number_of(minutes), do: minutes

  @iso ~r/\AP(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?\z/

  # A broken date of a site gives a negative duration, which matches nothing.
  defp duration(text) when is_binary(text) do
    case Regex.run(@iso, String.trim(text), capture: :all_but_first) do
      nil ->
        nil

      found ->
        [days, hours, minutes, seconds] =
          Enum.map(0..3, fn i -> found |> Enum.at(i, "") |> number() end)

        within(days * 1440 + hours * 60 + minutes + div(seconds, 60))
    end
  end

  defp duration(_), do: nil

  defp number(""), do: 0
  defp number(digits), do: String.to_integer(digits)

  defp within(minutes) when minutes in 1..@most_minutes, do: minutes
  defp within(_), do: nil

  # A total shorter than one of its parts is wrong: the parts are added instead.
  defp times(prep, cook, total) do
    sum = within((prep || 0) + (cook || 0))
    total = if total && total >= max(prep || 0, cook || 0), do: total, else: sum

    active = if prep && prep <= @most_active, do: prep

    if total,
      do: Map.reject(%{"active" => active, "total" => total}, fn {_, v} -> is_nil(v) end)
  end

  @labels %{
    prep: ~r/\A\W*(?:tempo\s+(?:di\s+)?preparazione|preparazione\s*:|prep\.\s*:)\s*:?\s*/iu,
    cook: ~r/\A\W*(?:tempo\s+(?:di\s+)?cottura|cottura\s*:)\s*:?\s*/iu,
    total: ~r/\A\W*(?:tempo\s+totale|tempo\s+tot\.)\s*:?\s*/iu
  }
  @hours ~r/\A(?:circa\s+|di\s+)?(\d{1,2}|un['’]?|una)\s*(?:ora\b|ore\b|h\b)(?:\s*h\b)?(?:\s*(?:e\s+)?(\d{1,2})\s*(?:min|['’]))?/iu
  @mins ~r/\A(?:circa\s+|meno\s+di\s+|di\s+)?(\d{1,3})(?:\s*(?:-|–|\/|o)\s*(\d{1,3}))?\s*(?:min|['’])/iu

  # «Tempo di preparazione: 20 minuti», the value also on the line below.
  defp written_minutes(lines) do
    pairs = Enum.zip(lines, tl(lines ++ [""]))

    found =
      Map.new(@labels, fn {key, label} ->
        {key,
         Enum.find_value(pairs, fn {line, below} ->
           if line =~ label do
             case String.replace(line, label, "") do
               "" -> spent(below)
               rest -> spent(rest)
             end
           end
         end)}
      end)

    times(found.prep, found.cook, found.total)
  end

  defp spent(text) do
    cond do
      found = Regex.run(@hours, text) ->
        [_, hours | rest] = found
        hours = if hours =~ ~r/\d/, do: String.to_integer(hours), else: 1
        within(hours * 60 + number(Enum.at(rest, 0, "")))

      found = Regex.run(@mins, text) ->
        within(mean(tl(found)))

      true ->
        nil
    end
  end

  defp mean(numbers) do
    numbers = for n <- numbers, n != "", do: String.to_integer(n)
    round(Enum.sum(numbers) / length(numbers))
  end

  # ---------------------------------------------------------------- servings

  @people "(?:persone|persona|porzioni|porzione|porciones|raciones|commensali|servings)"
  @count "(\\d{1,3})(?:\\s*(?:-|–|\\/|o|a)\\s*(\\d{1,3}))?"
  @served Regex.compile!("(?<![\\d.,])#{@count}\\s*#{@people}(?!\\p{L})", "iu")
  @bare Regex.compile!("\\A\\s*#{@count}\\s*\\z", "u")

  # «4-6 persone» is 5; «15 biscotti» and «1 teglia» are no people.
  defp serves(yield, savoury?) do
    texts = for y <- List.wrap(yield), is_binary(y) or is_integer(y), do: to_string(y)
    {bare, said} = Enum.split_with(texts, &(&1 =~ @bare))

    cond do
      found = Enum.find_value(said, &Regex.run(@served, &1)) ->
        people(tl(found), @most_serves)

      said == [] and savoury? and bare != [] ->
        people(tl(Regex.run(@bare, hd(bare))), 12)

      true ->
        nil
    end
  end

  defp people(numbers, most) do
    n = mean(numbers)
    if n >= 1 and n <= most, do: n
  end

  @heading_of_doses ~r/\A[^\p{L}\p{N}]*(?:(?:gli\s+)?ingredienti|dos[ei]|porzioni|per|x)(?!\p{L})/iu
  @portions ~r/\A[^\p{L}\p{N}]*porzioni\s*:?\s*(\d{1,2})\s*\z/iu

  # «INGREDIENTI x 2 persone», «Per 4 persone», «Porzioni: 6».
  defp written_serves(lines) do
    Enum.find_value(lines, fn line ->
      cond do
        String.length(line) > 90 or not (line =~ @heading_of_doses) -> nil
        found = Regex.run(@portions, line) -> people(tl(found), @most_serves)
        found = Regex.run(@served, line) -> people(tl(found), @most_serves)
        true -> nil
      end
    end)
  end

  # ------------------------------------------------------------------ tools

  # Where the recipe is over and notes, greetings or other recipes begin.
  @over ~r/(?:(?i:prova anche|ti potrebbe|potrebbero interessar|altre ricette|articoli correlati|lascia un (?:commento|risposta)|conservazione\s*(?::|->|❄))|CONSERVAZIONE).*\z/su
  # A way to do it that nobody must follow.
  @optional ~r/\A\W*(?:in alternativa|in caso|nel\s+caso(?!\s+di\b)|qualora|se\s+dovess|oppure|se\s+(?:preferi|vuoi|vol|non|desider|hai\b|avete\b|ti\s|vi\s)|volendo|è possibile|potete|puoi|si\s+(?:può|possono)|possiamo\b[^.]*\b(?:anche|invece))|\bse\s+(?:avete|hai)\b[^.]*\b(?:potete|puoi)\b|\bper\s+cuocer\p{L}+\s+invece\b|\b(?:potete|puoi)\b[^.]*\b(?:anche|invece|se\s+preferi\p{L}+)\b|\bse\s+preferi\p{L}+,\s+(?:potete|puoi)\b|\bper\s+(?:un|una)\s[^.]{0,40}\b(?:potete|puoi)\b/iu
  # A note of the cook's own way.
  @aside ~r/\((?:io|ok|o)\s[^)]*\)/iu
  # A microwave that melts or warms can be a pan: it is needed when it cooks, and nothing else would do.
  @cooks_in_it ~r/(?:cuoc|cott)\p{L}*[^.]{0,80}microond|microond[^.]{0,60}(?:cuoc|cott)/iu
  @or_else ~r/oppure|\bo\b|\/|a scelta|sciogl|sciolt|lievit|\bio\b/iu
  @pan_instead ~r/cottura\s+in\s+padella/iu
  # What names an oven and asks for none.
  @no_oven ~r/\bsenza\s+(?:(?:usare|accendere|cottura|l['’]uso|del|il|in)\s+)*(?:forno|frullatore|microonde)|\bgià\s+(?:\p{L}+\s+)?(?:al|in|nel)\s+forno|\bcarta\s+(?:da\s+)?forno|\bda\s+forno\b/iu
  @whisked ~r/\bfrull(?:iamo|ate(?=\s+(?:il|lo|la|i|gli|le|l['’]|tutt|con|per|bene|fino|insieme|quindi|poi)\b)|ate(?=l[oaie]\b|ne\b))/iu
  @baked ~r/\binforn(?:iamo|ate(?:l[oaie]|ne)?)\b/iu
  # A list of ingredients that names the tools too.
  @tool_line ~r/\A(?:(?:1|un[ao]?)\s+)?(?:frullatore|mixer|minipimer|robot a immersione|friggitrice|forno|microonde|(?:placca|placche|teglia|leccarda|pirofila|tappetino)\s+(?:da|del)\s+forno)\b/iu

  # «forno o friggitrice» needs the first, unless the title says the other.
  defp tools(recipe, title) do
    method =
      recipe["recipeInstructions"]
      |> Page.text()
      |> Page.unescape()
      |> String.replace(~r/<[^>]*>/, " ")
      |> String.replace(@over, "")

    listed =
      for line <- List.wrap(recipe["recipeIngredient"]),
          is_binary(line),
          line = Page.unescape(line),
          line =~ @tool_line,
          do: line |> String.replace(~r/\bda\s+forno\b/iu, "forno") |> normal()

    steps =
      for sentence <-
            String.split(method, ~r/(?<=[.!?;])\s*(?=[\p{Lu}\s])|\n|\s{2,}/u, trim: true),
          not (sentence =~ @optional),
          not (sentence =~ ~r/microond/iu) or
            (sentence =~ @cooks_in_it and not (sentence =~ @or_else)),
          do:
            sentence
            |> String.replace(@aside, " ")
            |> String.replace(@no_oven, " ")
            |> normal()

    air? = title =~ ~r/friggitrice\s+ad\s+aria/iu

    named =
      if(air?, do: ["friggitrice ad aria"], else: []) ++
        if title =~ ~r/microonde/iu, do: ["cuocete nel microonde"], else: []

    needs = Tools.needed(%{"steps" => named ++ steps ++ listed})

    found =
      for need <- needs, uniq: true do
        if air? and "friggitrice" in need, do: "friggitrice", else: hd(need)
      end

    pan? = not air? and method =~ @pan_instead
    for {id, _, _} <- Tools.all(), id in found, not (pan? and id == "friggitrice"), do: id
  end

  # The conjugations that the steps of Dispensa never use.
  defp normal(text),
    do: text |> String.replace(@whisked, "frulla") |> String.replace(@baked, "inforna")

  # ------------------------------------------------------------------ keeps

  # The end of the recipe in the lines of a page, looked for after its ingredients.
  @page_end ~r/\A\W*(?:\d+\s+)?(?:commenti\b|lascia\s+un[a]?\s+(?:commento|risposta)|articoli\s+correlati|ti\s+potrebb|potrebbero\s+interessar|altre\s+ricette|cerca\s+per\s+ingrediente|da\s+non\s+perdere|ultime\s+ricette)/iu
  @section ~r/\A[^\p{L}]*(?:(?:come\s+(?:si\s+conserva\p{L}*|conservar\p{L}*)|conservazione)(?!\p{L}))/iu

  @pasta ~r/(?<!\p{L})(?:spaghett|penne|bucatini|rigatoni|fusilli|fettuccine|tagliatelle|pappardelle|linguine|maltagliati|reginette|casarecce|farfalle|orecchiette|paccheri|trofie|conchigli|lasagn|gnocch|cannelloni|tagliolini|mezze\s+maniche|sedani|vermicelli|noodles)/iu

  # `keeps` of the finished dish, from the sentences that speak of it.
  defp keeps(recipe, lines, title, text?) do
    data =
      if text?,
        do: [],
        else: [
          Page.text(recipe["description"]),
          Page.text(recipe["recipeInstructions"])
        ]

    data = Enum.map(data, &(&1 |> Page.unescape() |> String.replace(~r/<[^>]*>/, " ")))
    {body, kept} = body(lines)

    sentences =
      for {text, section?} <- Enum.map(data ++ body, &{&1, false}) ++ Enum.map(kept, &{&1, true}),
          text = String.replace(text, ~r/(?:ALTRE RICETTE|Ti potrebbero).*\z/su, ""),
          sentence <- sentences(text),
          do: {sentence, section?}

    stems = stems(title)
    # What a title adds after «con» may be served aside, and keep on its own.
    [head | aside] = String.split(title, ~r/\s+con\s+/iu, parts: 2)
    aside = aside |> Enum.flat_map(&stems/1) |> Kernel.--(stems(head))
    # «Questa pasta» of a dish of penne is the dish.
    own? = &(own?(&1, stems, title =~ @pasta) and not aside?(&1, stems(head), aside))

    days =
      for {s, section?} <- sentences, d = fridge(s, section?), own?.(s), do: d

    frozen = for {s, _} <- sentences, f = freezer(s), f == :no or own?.(s), do: f

    %{}
    |> Map.merge(if days == [], do: %{}, else: %{"fridge" => Enum.min(days)})
    |> Map.merge(if :yes in frozen and :no not in frozen, do: %{"freezer" => true}, else: %{})
  end

  # `{the lines of the recipe, those under «Conservazione»}`.
  defp body(lines) do
    {head, rest} = Enum.split_while(lines, &(not (&1 =~ ~r/\A\W*(?:gli\s+)?ingredienti\b/iu)))
    body = head ++ Enum.take_while(rest, &(not (&1 =~ @page_end)))

    kept =
      body
      |> Enum.with_index()
      |> Enum.filter(fn {line, _} -> line =~ @section end)
      |> Enum.flat_map(fn {line, i} ->
        # The heading may hold the sentence; else it is in the lines below.
        below =
          body |> Enum.drop(i + 1) |> Enum.take(if(String.length(line) > 60, do: 0, else: 2))

        [line | below]
      end)

    {body -- kept, kept}
  end

  defp sentences(text) do
    text
    |> String.replace(~r/[❄\x{FE0F}❋✱]+|->/u, " ")
    |> String.split(~r/(?<=[.!?])\s*(?=[\p{Lu}\-–•])|(?<=[.!?])\s+|\n|\s+[-–•]\s+(?=\p{Lu})/u,
      trim: true
    )
    |> Enum.map(&(&1 |> String.replace(~r/\s+/u, " ") |> String.trim() |> String.downcase()))
    |> Enum.reject(&(String.ends_with?(&1, "?") or String.length(&1) > 400))
  end

  @components ~w(impasto composto pastella frolla brodo acqua aquafaba ripieno farcitura salsa
                 salsina sugo crema condimento pesto besciamella glassa marinata base panetto
                 liquido panna sfoglia buccia gambo scarto
                 frutta)
  # A sentence about what is left of an ingredient, or about a step.
  @not_the_dish ~r/\b(?:restante|rimanente|in\s+eccesso|che\s+(?:vi\s+|ti\s+)?(?:avanza|rimane)\b|in\s+anticipo|impasto|composto|pastella)/iu
  @subject ~r/(?<!\p{L})(?:il|lo|la|i|gli|le|l['’]|questo|questa|questi|queste|quest['’])\s*(?:(?:vostr|tu|nostr)[oaie]i?\s+)?(\p{L}+)/u
  @verb ~r/\b(?:conserv|congel|surgel|manten|mantien|tener|tenet|tieni|tienil|dura\b|durano)/u
  @object ~r/\b(?:conserv\w+|congel\w+|surgel\w+|mantenere|tenere|tenete|tieni)\s+(?:anche\s+)?(?:il|lo|la|i|gli|le|l['’]|un[ao]?\s|quest[oaie]\s|quest['’])\s*(?:(?:vostr|tu|nostr)[oaie]i?\s+)?(\p{L}+)/u

  # Not of a part or of an ingredient that the title does not name.
  defp own?(sentence, stems, pasta?) do
    nouns = for noun <- subjects(sentence), not (noun == "pasta" and pasta?), do: noun

    not (sentence =~ @not_the_dish) and
      Enum.all?(nouns, fn noun ->
        # «i burger» of an «hamburger».
        Enum.any?(stems, &String.ends_with?(&1, stem(noun))) or
          (not component?(noun) and not is_binary(Mapping.line(noun)))
      end)
  end

  # «La maionese invece…»: of what is aside, and not of the dish.
  defp aside?(sentence, head, aside) do
    words = stems(sentence)

    Enum.any?(subjects(sentence), &(stem(&1) in aside)) and
      not Enum.any?(head, &(String.length(&1) > 3 and &1 in words))
  end

  defp subjects(sentence) do
    before = sentence |> String.split(@verb, parts: 2) |> hd()
    for [_, noun] <- Regex.scan(@subject, before) ++ Regex.scan(@object, sentence), do: noun
  end

  # «Le creme» as «la crema».
  defp component?(noun), do: stem(noun) in Enum.map(@components, &stem/1)

  defp stems(title),
    do:
      title |> String.downcase() |> String.split(~r/[^\p{L}]+/u, trim: true) |> Enum.map(&stem/1)

  defp stem(word),
    do:
      if(String.length(word) > 3, do: String.replace(word, ~r/[aeiouàèéìòù]+\z/u, ""), else: word)

  @keep_verb ~r/\b(?:conserv|manten|mantien|tener|tenet|tenut|tien|dura\b|durano|consumat|consumar)/u
  @step ~r/ripos|marina|ammoll|ferment|lievit|rassod|solidific|stagion|insapor|prima\s+di\s+(?:consum|gust|serv|utilizz|usar|cuocer|infornar)/u
  @elsewhere ~r/temperatura\s+ambiente|fuori\s+(?:dal\s+)?frigo|dispensa|freezer|congel/u
  @cold ~r/(?<!fuori )(?<!fuori dal )frigo/u
  @clause ~r/;|\(|\)|,?\s+\b(?:oppure|mentre|ma)\b|,\s*(?=(?:a|fuori)\s)|\s+e\s+(?=(?:in|nel)\s+(?:freezer|congelatore))/u

  @words %{
    "un" => 1,
    "uno" => 1,
    "una" => 1,
    "due" => 2,
    "tre" => 3,
    "quattro" => 4,
    "cinque" => 5,
    "sei" => 6,
    "sette" => 7,
    "dieci" => 10
  }
  @n "(\\d{1,2}|un[oa]?|due|tre|quattro|cinque|sei|sette|dieci)"
  # «3 giorni prima» is when to cook, not how long it lasts.
  @span Regex.compile!(
          "(?<![\\p{L}\\d])(?:#{@n}\\s*(?:-|–|\\/|o|a)\\s*)?(?:#{@n}|(un\\s+paio\\s+di))\\s*(giorn[oi]|gg\\b|settiman[ae])(?!\\s+prima)",
          "u"
        )

  # The days in the fridge that a sentence gives, the lower of a range.
  defp fridge(sentence, section?) do
    if sentence =~ @cold and (section? or sentence =~ @keep_verb) and not (sentence =~ @step) do
      cold = sentence |> String.split(@clause) |> Enum.filter(&(&1 =~ @cold))

      case Enum.flat_map(cold, &days/1) do
        [] -> if sentence =~ @elsewhere, do: nil, else: sentence |> days() |> lowest()
        found -> lowest(found)
      end
    end
  end

  defp lowest([]), do: nil
  defp lowest(days), do: Enum.min(days)

  defp days(text) do
    spans =
      for [_, low, high, pair, unit] <-
            Enum.map(Regex.scan(@span, text), &(&1 ++ List.duplicate("", 5 - length(&1)))),
          n = if(pair != "", do: 2, else: value(if(low != "", do: low, else: high))),
          days = n * if(String.starts_with?(unit, "settiman"), do: 7, else: 1),
          days in 1..@most_days,
          do: days

    next_day =
      if text =~ ~r/fino\s+al\s+giorno\s+(?:dopo|successivo|seguente)/u, do: [1], else: []

    hours = for [_, h] <- Regex.scan(~r/\b(24|48|72)\s*ore\b/u, text), do: div(number(h), 24)

    spans ++ next_day ++ hours
  end

  defp value(word), do: @words[word] || number(word)

  @no_freezing ~r/(?:sconsigl\p{L}*|meglio\s+non|\bevita\p{L}*)[^.;,]{0,40}(?<!\p{L})(?:congel|surgel)|\bnon\s+(?:(?:si|è|lo|la|li|le|vi|ti)\s+)*(?:(?:può|possono|consigli\p{L}*|conviene|va|vanno|andrebbe\p{L}*|adatt\p{L}+|indicat\p{L}+|garantisco|possibile)(?!\p{L})[^.;,]{0,40}(?<!\p{L}))?(?:congel|surgel)|(?:congel|surgel)\p{L}*[^.;]{0,30}(?:sconsigliat|non\s+(?:è|e['’])\s+(?:consigliat|adatt|indicat))/u
  # «Potete usare anche quelli surgelati» says nothing: a past participle counts after «essere».
  @may_freeze ~r/(?:si\s+(?:può|possono|potrà|potranno)|potete|puoi|possiamo|è\s+possibile|(?:può|possono)\s+(?:anche\s+)?essere|si\s+prest\p{L}+)(?!\p{L})[^.;:]{0,90}?(?<!\p{L})(?:(?:congel|surgel)(?:ar[ei]?(?!\p{L})|arl\p{L}|arn[ei]|arsi)|in\s+(?:freezer|congelatore))|(?:essere|venire)\s+(?:anche\s+)?(?:congelat|surgelat)[oaie]|(?:conserv|manten|mantien)\p{L}*[^.;]{0,90}?(?:in|nel)\s+(?:freezer|congelatore)|\bmesi\s+in\s+(?:freezer|congelatore)/u
  @raw ~r/prima\s+(?:della\s+cottura|di\s+(?:cuocer|infornar))|\bcrud[oaie]\b/u
  @also_cooked ~r/prima\s+che\s+dopo|che\s+cott|già\s+cott/u

  defp freezer(sentence) do
    cond do
      sentence =~ @no_freezing -> :no
      not (sentence =~ @may_freeze) -> nil
      sentence =~ @raw and not (sentence =~ @also_cooked) -> nil
      true -> :yes
    end
  end
end
