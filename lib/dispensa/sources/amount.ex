defmodule Dispensa.Sources.Amount do
  @moduledoc """
  The amount of an ingredient line, Italian or English, as `[number, unit]`, and
  its grams for a form. Only numbers and normalised units come out, never text.

  `[0, "qb"]` is an amount too small to count («q.b.», a pinch, the oil to fry
  in); nil is an amount that is not said. A unit ends with «secco» or
  «cotto» when the line says so. Grams follow the list of `Dispensa.Cookbook`:
  pasta and grains dry, pulses cooked and drained, fruit and vegetables raw.
  What cannot be weighed is nil, never a guess.
  """

  # ------------------------------------------------------------------ reading

  @number "\\d+(?:\\.\\d+)?"
  @weights %{
    "g" => {"g", 1},
    "gr" => {"g", 1},
    "grammo" => {"g", 1},
    "grammi" => {"g", 1},
    "gram" => {"g", 1},
    "grams" => {"g", 1},
    "kg" => {"g", 1000},
    "chilo" => {"g", 1000},
    "chili" => {"g", 1000},
    "etto" => {"g", 100},
    "etti" => {"g", 100},
    "oz" => {"g", 28.35},
    "ounce" => {"g", 28.35},
    "ounces" => {"g", 28.35},
    "lb" => {"g", 453.6},
    "lbs" => {"g", 453.6},
    "pound" => {"g", 453.6},
    "pounds" => {"g", 453.6},
    "ml" => {"ml", 1},
    "cl" => {"ml", 10},
    "dl" => {"ml", 100},
    "l" => {"ml", 1000},
    "lt" => {"ml", 1000},
    "litro" => {"ml", 1000},
    "litri" => {"ml", 1000}
  }
  @weight_words @weights |> Map.keys() |> Enum.sort_by(&(-byte_size(&1))) |> Enum.join("|")
  @weight Regex.compile!(
            "(?<![\\p{L}\\d.])(#{@number})\\s*(#{@weight_words})(?![\\p{L}'])\\.?",
            "u"
          )
  # «farina g 200».
  @weight_first Regex.compile!("(?<!\\p{L})(g|gr|ml|kg)\\.?\\s*(#{@number})(?![\\d\\p{L}])", "u")

  @units [
    {"cucchiaino",
     "cucchiain[oi](?:\\s+da\\s+(?:t[eè]|caff[eè]))?|cucchiaio\\s+da\\s+t[eè]|cc\\b|teaspoons?|tsps?"},
    {"cucchiaio", "cucchia(?:io|i|iata|iate)|cucch\\.|cucc\\.|tablespoons?|tbsps?|tbs"},
    {"tazzina", "tazzin[ae]"},
    {"tazza", "tazz[ae]|cups?"},
    {"bicchierino", "bicchierin[oi]"},
    {"bicchiere", "bicchier[ei]|glass(?:es)?"},
    {"spicchio", "spicchi[o]?|cloves?"},
    {"foglia", "fogli[ae]|fogliolin[ae]|leaf|leaves"},
    {"gambo", "gamb[oi]|cost[ae](?!\\s+di\\s+biet)|stalks?"},
    {"fetta", "fett[ae]|fettin[ae]|slices?"},
    {"vasetto", "vasett[oi]|jars?"},
    {"barattolo", "barattol[oi]"},
    {"lattina", "lattin[ae]|cans?|tins?"},
    {"scatola", "scatol[ae]|scatolett[ae]"},
    {"panetto", "panett[oi]|blocks?"},
    {"confezione",
     "confezion[ei]|rotol[oi]|busta|buste|pacc[oh]i?|pacchett[oi]|packages?|packs?"},
    {"manciata", "manciat[ae]|manciatin[ae]|handfuls?|pugn[oi]"},
    {"mazzetto", "mazzett[oi]|mazz[oi]|bunch(?:es)?"},
    {"pizzico", "pizzic(?:o|hi)|prese?|pinch(?:es)?|punt(?:a|ina)|goccio|goccia|gocce|dash"}
  ]
  @size "(?:abbondant[ei]|ras[oiae]|colm[oiae]|scars[oiae]|generos[oiae]|piccol[oiae]|grand[ei]|gross[oiae]|medi[oaei]?|bel(?:lo|la|li|le)?|buon[oiae]?|heaping|level|small|medium|large|big)"
  @unit_word Regex.compile!(
               "(?<![\\p{L}\\d])(?:(#{@number})\\s*)?((?:#{@size}\\s+)*)(?:" <>
                 Enum.map_join(@units, "|", fn {_, words} -> "(#{words})(?!\\p{L})" end) <>
                 ")((?:\\s+(?:#{@size})(?!\\p{L}))*)(?:\\s+e\\s+(0\\.5|0\\.25))?",
               "u"
             )

  # What may come before the count of pieces.
  @lead "^\\W*(?:(?:circa|ca\\.|about|approximately|la|il|lo|un po'|succo|scorza|buccia|polpa|juice|of|di|de|d'|e|and|grattugiat\\w+|q\\.?\\s?b\\.?|n\\.?°?|nr\\.?)(?!\\p{L})\\W*)*"
  @count Regex.compile!(
           @lead <> "(#{@number})(?![\\d\\p{L}%°/])\\s*((?:#{@size}\\s+)*)(\\p{L}[^,;]*)",
           "u"
         )
  # «Avocado: 1».
  @count_after Regex.compile!(
                 ":\\s*(#{@number})\\s*((?:#{@size})?)\\s*$",
                 "u"
               )

  @words %{
    "un" => "1",
    "uno" => "1",
    "una" => "1",
    "one" => "1",
    "a" => nil,
    "due" => "2",
    "two" => "2",
    "tre" => "3",
    "three" => "3",
    "quattro" => "4",
    "four" => "4",
    "cinque" => "5",
    "five" => "5",
    "sei" => "6",
    "sette" => "7",
    "otto" => "8",
    "nove" => "9",
    "dieci" => "10",
    "dodici" => "12"
  }

  @fractions %{
    "½" => " 1/2",
    "¼" => " 1/4",
    "¾" => " 3/4",
    "⅓" => " 1/3",
    "⅔" => " 2/3",
    "⅛" => " 1/8"
  }

  @cooked ~r/\bcott[oiae]\b|lessat|bollit|sgocciolat|\bcooked\b|drained/u
  # Weighed before cooking: pulses are then dry ones, fresh peas and broad beans not.
  @raw ~r/(?:\bda|\ba)\s+crud[oiae]\b/u
  @per_person ~r/\b(?:a\s+testa|a\s+persona|per\s+persona|per\s+porzione|a\s+porzione|per\s+serving)\b/u
  @frying ~r/\b(?:per\s+(?:la\s+)?(?:friggere|frittura)|for\s+(?:deep[- ])?frying)\b/u
  @little ~r/\bq\.?\s?b\b\.?|\bqb\b|quanto\s+basta|a\s+piacere|a\s+piacimento|\bto\s+taste\b|\bun\s+(?:filo|po'|ciuffo|rametto|goccio|pizzico)\b|\buna\s+(?:spruzzata|spolverata|grattata|punta|presa)\b|\bper\s+(?:guarnire|decorare|servire|spennellare|ungere|la\s+teglia|lo\s+stampo|la\s+padella|il\s+piano|la\s+spianatoia)\b|\bfor\s+(?:serving|garnish|greasing)\b/u
  # A bracket that gives another food or another way, not this amount.
  @aside ~r/\A\s*(?:o|oppure|or|in\s+alternativa|sostituibil\w+|se|per\s+\d)\b/u

  @doc "`[number, unit]` of a line, or nil."
  def read(line) do
    text = normalise(line)
    {out, inside} = brackets(text)
    inside = Enum.reject(inside, &(&1 =~ @aside))
    first = out |> String.split(~r/\s(?:oppure|o|or|in\s+alternativa)\s/u) |> hd()
    # «porro o 1 spicchio d'aglio»: a figure after «or» belongs to the other food.
    own = if out =~ ~r/\s(?:oppure|o|or|in\s+alternativa)\s+\d/u, do: first, else: out
    text = Enum.join([own | inside], " ")

    cond do
      line =~ @per_person ->
        nil

      line =~ @frying ->
        [0, "qb"]

      found = raw_weight(own, inside) ->
        result(found, text)

      # «una lattina da 400 g (240 g sgocciolati)».
      found = drained(own) || Enum.find_value(inside, &drained/1) ->
        result(times(found, first, text), text)

      # «200 g di riso crudo (500 g cotto)»: the note is of its own weight.
      found = weight(first) || weight(own) ->
        notes = Enum.reject(inside, &weight/1)
        result(times(found, first, text), Enum.join([own | notes], " "))

      found = Enum.find_value(inside, &weight/1) ->
        result(times(found, first, text), text)

      found = household(first) || household(own) ->
        result(found, text)

      found = pieces(first) ->
        result(found, text)

      found = Enum.find_value(inside, &household/1) ->
        result(found, text)

      out =~ @little ->
        [0, "qb"]

      true ->
        nil
    end
  end

  # «160 g di zucca cotta (circa 200 g da cruda)»: the raw one.
  defp raw_weight(own, inside) do
    if own =~ @cooked, do: Enum.find_value(inside, &(&1 =~ @raw && weight(&1)))
  end

  defp normalise(line) do
    text =
      line
      |> String.downcase()
      |> String.replace(["’", "‘", "`"], "'")
      |> String.replace(Map.keys(@fractions), &Map.fetch!(@fractions, &1))
      |> String.replace(~r/[\x{200B}\x{FEFF}*]/u, " ")
      |> String.replace(~r/[\s\x{A0}]+/u, " ")
      # «1.200 g» is a thousand, «1,5» and «1.5» are decimals.
      |> String.replace(~r/(?<![\d.,])([1-9])\.(\d{3})(?![\d.,])/u, "\\1\\2")
      |> String.replace(~r/(\d),(\d)/u, "\\1.\\2")
      # Figures that are no amount.
      |> String.replace(~r/\d+(?:\.\d+)?\s*%/u, " ")
      |> String.replace(
        ~r/(?:\d+(?:\.\d+)?\s*[x×]\s*)?\d+(?:\.\d+)?\s*(?:cm|mm|°\s?c?|gradi|min(?:ut[oi])?|ore|persone|porzioni)(?!\p{L})/u,
        " "
      )
      |> String.replace(~r/(?<!\p{L})(?:cm|diametro)\.?\s*\d+(?:\s*[x×]\s*\d+)?/u, " ")
      |> String.replace(~r/(?<!\p{L})tipo\s*["']?\d+["']?|(?<![\d.])00(?![\d.])/u, " ")
      |> String.replace(~r/(?<=farina)\s+[012](?![\d.\/])(?!\s*(?:g|gr|kg)\b)/u, " ")

    text |> words() |> fractions() |> ranges()
  end

  defp words(text) do
    text =
      text
      |> String.replace(~r/(?<!\p{L})un\s+quarto(?:\s+di)?(?!\p{L})/u, "0.25")
      |> several()
      |> String.replace(~r/(?<!\p{L})tre\s+quarti(?:\s+di)?(?!\p{L})/u, "0.75")
      |> String.replace(~r/(?<!\p{L})(?:un\s+paio\s+di|a\s+couple\s+of)(?!\p{L})/u, "2")
      |> String.replace(
        ~r/(?<!\p{L})(?:metà|mezz[oaie](?:\s+a)?|half(?:\s+an?)?)(?!\p{L})/u,
        "0.5"
      )
      |> String.replace(~r/(?<!\p{L})un'(?=\p{L})/u, "1 ")

    Regex.replace(~r/(?<![\p{L}'])(\p{L}+)(?![\p{L}'])/u, text, fn word ->
      @words[word] || word
    end)
  end

  @tens %{
    "decina" => "10",
    "dozzina" => "12",
    "quindicina" => "15",
    "ventina" => "20",
    "trentina" => "30"
  }

  # «una decina di olive».
  defp several(text) do
    Regex.replace(~r/(?<![\p{L}\d])(?:(?:una|1)\s+)?(\p{L}+ina)(?:\s+di)?(?!\p{L})/u, text, fn
      whole, word -> @tens[word] || whole
    end)
  end

  defp fractions(text) do
    text =
      Regex.replace(
        ~r/(?<![\d.\/])(?:(\d+)\s*(?:e\s+|and\s+|&\s*)?)?(\d)\/(\d)(?![\d\/])/u,
        text,
        fn whole, int, a, b ->
          {a, b} = {String.to_integer(a), String.to_integer(b)}

          if a > 0 and a < b and b in [2, 3, 4, 8],
            do: format(number(int) + a / b),
            else: whole
        end
      )

    # «1 e 0.5» after «un cucchiaio e mezzo» is read with its unit.
    Regex.replace(~r/(?<![\d.])(\d+)\s+(?:e\s+|and\s+)?(0\.(?:5|25|75))(?![\d])/u, text, fn
      _, int, part -> format(number(int) + number(part))
    end)
  end

  # «2-3», «5 o 6», «150 - 200 g»: the middle.
  defp ranges(text) do
    Regex.replace(
      ~r/(?<![\d.\/])(\d+(?:\.\d+)?)\s*(?:[-–\/]|\so\s|\sa\s|\sor\s|\sto\s)\s*(\d+(?:\.\d+)?)(?![\d.\/])/u,
      text,
      fn whole, a, b ->
        {x, y} = {number(a), number(b)}
        if x < y and y <= x * 3, do: format((x + y) / 2), else: whole
      end
    )
  end

  defp number(""), do: 0

  defp number(text) do
    {value, _} = Float.parse(text)
    value
  end

  defp format(value) do
    value = Float.round(value / 1, 3)
    if value == trunc(value), do: "#{trunc(value)}", else: "#{value}"
  end

  # What is outside the brackets, and each text inside them.
  defp brackets(text) do
    {out, inside, _} =
      text
      |> String.graphemes()
      |> Enum.reduce({[], [], 0}, fn
        "(", {out, inside, 0} -> {[" " | out], [[] | inside], 1}
        "(", {out, inside, depth} -> {out, inside, depth + 1}
        ")", {out, inside, depth} -> {out, inside, max(depth - 1, 0)}
        char, {out, inside, 0} -> {[char | out], inside, 0}
        char, {out, [last | inside], depth} -> {out, [[char | last] | inside], depth}
      end)

    join = &(&1 |> Enum.reverse() |> Enum.join())
    {join.(out), inside |> Enum.reverse() |> Enum.map(join)}
  end

  @drained_after Regex.compile!(
                   "(#{@number})\\s*(g|gr|grammi)\\.?\\s*(?:(?:di\\s+)?peso\\s+|di\\s+)?(?:da\\s+)?(?:sgocciolat|drained)",
                   "u"
                 )
  @drained_before Regex.compile!(
                    "sgocciolat\\w*\\W+(?:di\\s+|circa\\s+)?(#{@number})\\s*(g|gr)\\b",
                    "u"
                  )

  defp drained(text) do
    with [_, value, unit] <- Regex.run(@drained_after, text) || Regex.run(@drained_before, text),
         do: weighed(value, unit)
  end

  defp weight(text) do
    case Regex.run(@weight, text) do
      [_, value, unit] ->
        weighed(value, unit)

      nil ->
        case Regex.run(@weight_first, text) do
          [_, unit, value] -> weighed(value, unit)
          nil -> nil
        end
    end
  end

  defp weighed(value, unit) do
    {unit, factor} = @weights[unit]
    [number(value) * factor, unit]
  end

  # «2 panetti di tofu da 200 g», «3 … da 80 g l'uno»: the weight of each.
  defp times([value, unit], first, text) do
    count =
      case Regex.run(@count, first) do
        [_, count, _, rest] ->
          if not (rest =~ ~r/\A(?:#{@weight_words})(?!\p{L})/u), do: number(count)

        nil ->
          nil
      end

    each? =
      text =~ ~r/\bl'un[oa]\b|\bcad\b|\bciascun|\bognun|\bcadaun|\beach\b/u or
        first =~ Regex.compile!("\\sda\\s+(?:circa\\s+)?#{@number}\\s*(?:g|gr|kg|ml)\\b", "u") or
        (count && count >= 2 && value / count < 150 && value >= 100 &&
           first =~ ~r/lattin|scatol|barattol|\bcans?\b/u)

    if count && each?, do: [value * count, unit], else: [value, unit]
  end

  defp household(text) do
    case Regex.run(@unit_word, text) do
      nil ->
        nil

      [whole, count, before | groups] ->
        {units, rest} = Enum.split(groups ++ List.duplicate("", length(@units)), length(@units))
        [after_ | rest] = rest ++ [""]
        half = List.first(rest, "")
        unit = @units |> Enum.zip(units) |> Enum.find_value(fn {{u, _}, w} -> w != "" && u end)

        cond do
          unit == "pizzico" ->
            [0, "qb"]

          count == "" and not opens?(text, whole) ->
            nil

          true ->
            count = if count == "", do: 1, else: number(count)
            count = count + number(half || "")
            [count * sized(before <> " " <> after_, unit), unit]
        end
    end
  end

  # A unit without a count is one only where it opens the line, in the singular:
  # not «qualche cucchiaio», «cucchiai di olio» or «compreso il gambo».
  defp opens?(text, whole) do
    [before | _] = String.split(text, whole, parts: 2)
    before =~ ~r/\A[^\p{L}\d]*\z/u and not (whole =~ ~r/(?:ai|ini|[ie]|s)\s*$/u)
  end

  defp sized(words, unit) do
    cond do
      words =~ ~r/abbondant|colm|generos|heaping/u -> 1.3
      words =~ ~r/\bras|scars|level/u -> 0.8
      unit in ~w(cucchiaio cucchiaino tazza) -> 1
      words =~ ~r/piccol|small/u -> 0.7
      words =~ ~r/grand|gross|large|big/u -> 1.3
      true -> 1
    end
  end

  defp pieces(text) do
    case Regex.run(@count, text) do
      [_, count, size, rest] ->
        counted(count, size <> " " <> rest)

      nil ->
        case Regex.run(@count_after, text) do
          [_, count, size] -> counted(count, size)
          nil -> nil
        end
    end
  end

  # «una decina di cimette» counts parts, not broccoli.
  @parts ~r/\A\s*(?:(?:piccol|gross)\w+\s+)?(?:cimett|ciuff|pezz|cubett|quadratin|rondell|rametti|cuor[ei]|chicch|porzion|strisc)/u

  # More than thirty pieces, or a «00», are no count.
  defp counted(count, words) do
    value = number(count)

    if value > 0 and value <= 30 and not String.starts_with?(count, "00") and
         not (words =~ @parts),
       do: [value * sized(words, "pezzo"), "pezzo"]
  end

  defp result([0, "qb"], _), do: [0, "qb"]

  defp result([value, unit], text) do
    state =
      cond do
        unit == "ml" ->
          ""

        # «una tazza di fagioli cotti, o quelli secchi…»: the first word is its state.
        unit != "g" and
            text =~ ~r/\A(?:(?!\bsecc[hoa]|\bdried\b).)*\b(?:cott[oiae]|cooked)\b/u ->
          " cotto"

        text =~
            ~r/(?:da|a)\s+secc|(?<!frutta )(?<!pomodori )\bsecc(?:hi|he|o|a)\b|essiccat|\bdried\b/u ->
          " secco"

        text =~ @raw ->
          " crudo"

        text =~ @cooked ->
          " cotto"

        true ->
          ""
      end

    [tidy(value), unit <> state]
  end

  defp tidy(value) do
    value = Float.round(value / 1, 2)
    if value == trunc(value), do: trunc(value), else: value
  end

  # ------------------------------------------------------------------- grams

  @flours ~w(pangrattato semola semolino)
  @drinks ["bevanda", "generico:bevanda", "latte di cocco", "succo", "vino"]
  @yogurts ["soia fermentata bianca", "generico:yogurt vegetale", "yogurt di cocco"]
  @nut_creams [
    "tahina",
    "crema di arachidi",
    "crema di mandorle",
    "crema di anacardi",
    "crema di nocciole",
    "generico:crema di frutta secca",
    "crema spalmabile al cacao"
  ]
  @syrups ["sciroppo d’acero", "sciroppo di riso"]
  @creams [
    "panna vegetale",
    "generico:panna vegetale",
    "panna da montare",
    "crema di riso da cucina",
    "crema di cocco",
    "besciamella"
  ]
  @pulses [
    "ceci",
    "lenticchie",
    "fagioli",
    "fagioli neri",
    "generico:fagioli",
    "generico:legumi",
    "lupini",
    "fave",
    "piselli"
  ]
  @grains ["pasta", "riso", "cereali", "cous cous"]

  # Grams in a tablespoon; a teaspoon is a third.
  @spoon %{
    "olio" => 10,
    "margarina vegetale" => 10,
    "lievito" => 5,
    "salsa di soia" => 15,
    "cacao amaro" => 6,
    "semi" => 10,
    "sugo" => 15,
    "confettura" => 20,
    "purea di mela" => 18,
    "maionese" => 15,
    "ketchup" => 15,
    "salsa barbecue" => 15,
    "guacamole" => 15,
    "hummus" => 15,
    "pesto verde" => 15,
    "pesto rosso" => 15,
    "uvetta" => 10,
    "frutta secca" => 10,
    "generico:frutta secca" => 10,
    "anacardi" => 10,
    "pangrattato" => 8,
    "avena" => 6,
    "granola" => 8,
    "cocco grattugiato" => 6,
    "cioccolato fondente" => 10,
    "riso" => 12,
    "cereali" => 12,
    "mais" => 15,
    "olive" => 10,
    "pomodori secchi" => 10,
    "formaggio spalmabile" => 20,
    "ricotta vegetale" => 20,
    "grattugiato vegetale" => 6,
    "tofu vellutato" => 15,
    "limone" => 15,
    "caffè solubile" => 3,
    "caffè" => 15,
    "bacche di goji" => 8,
    "mirtilli rossi essiccati" => 10,
    "crauti" => 15,
    "feta vegetale" => 10
  }

  # Grams in a cup of 240 ml, for what is not a liquid or a flour.
  @cup %{
    "olio" => 220,
    "margarina vegetale" => 220,
    "cacao amaro" => 100,
    "lievito" => 80,
    "riso" => 190,
    "cereali" => 180,
    "cous cous" => 175,
    "pasta" => 100,
    "avena" => 90,
    "granola" => 110,
    "corn flakes" => 30,
    "cereali soffiati" => 25,
    "frutta secca" => 140,
    "generico:frutta secca" => 140,
    "anacardi" => 140,
    "semi" => 150,
    "uvetta" => 150,
    "datteri" => 150,
    "cioccolato fondente" => 170,
    "cocco grattugiato" => 90,
    "pangrattato" => 110,
    "spinaci" => 30,
    "insalata" => 50,
    "cavolo nero" => 65,
    "funghi" => 80,
    "pomodorini" => 150,
    "broccoli" => 90,
    "cavolfiore" => 100,
    "carote" => 130,
    "zucchine" => 125,
    "zucca" => 140,
    "peperoni" => 150,
    "verza" => 90,
    "cavolo cappuccio" => 90,
    "mais" => 150,
    "olive" => 135,
    "fragole" => 150,
    "mirtilli" => 150,
    "lamponi freschi" => 125,
    "mango" => 165,
    "ananas" => 165,
    "mela" => 120,
    "sugo" => 245,
    "purea di mela" => 250,
    "hummus" => 250,
    "formaggio spalmabile" => 240,
    "tofu vellutato" => 250
  }

  # One piece, edible part. Fruit as in `priv/common_foods.json`, where it says.
  @piece %{
    "carote" => 80,
    "zucchine" => 200,
    "melanzane" => 300,
    "peperoni" => 180,
    "patate" => 150,
    "patate dolci" => 250,
    "porri" => 150,
    "cetrioli" => 200,
    "finocchi" => 250,
    "barbabietole" => 150,
    "sedano" => 50,
    "sedano rapa" => 500,
    "cavolfiore" => 800,
    "broccoli" => 350,
    "verza" => 900,
    "cavolo cappuccio" => 900,
    "insalata" => 250,
    "carciofi" => 80,
    "cavolini" => 15,
    "funghi" => 20,
    "zucca" => 1200,
    "limone" => 40,
    "banana" => 120,
    "mela" => 180,
    "pera" => 170,
    "arancia" => 150,
    "succo di arancia" => 80,
    "mandarini" => 70,
    "kiwi" => 80,
    "pesca" => 150,
    "avocado" => 160,
    "mango" => 250,
    "pompelmo" => 250,
    "melagrana" => 180,
    "cachi" => 150,
    "albicocche" => 40,
    "albicocche secche" => 8,
    "prugne" => 60,
    "prugne secche" => 10,
    "fichi freschi" => 50,
    "fichi secchi" => 20,
    "datteri" => 10,
    "fragole" => 15,
    "castagne" => 10,
    "olive" => 4,
    "biscotti" => 10,
    "friselle" => 60,
    "piadina" => 80,
    "burger" => 90,
    "polpette" => 25,
    "pasta sfoglia" => 230,
    "pasta brisée" => 230,
    "pomodori secchi" => 5,
    "alga nori" => 3,
    "carta di riso" => 10,
    "ciliegie" => 7,
    "asparagi" => 20,
    "ravanelli" => 10
  }

  @tins %{"sugo" => 400, "latte di cocco" => 400, "mais" => 140}
  @packs %{
    "tofu" => 180,
    "tofu affumicato" => 180,
    "tofu alle erbe" => 180,
    "tofu vellutato" => 300,
    "tempeh" => 200,
    "pasta sfoglia" => 230,
    "pasta brisée" => 230,
    "formaggio spalmabile" => 150,
    "gnocchi" => 500
  }
  @handful %{
    "frutta secca" => 30,
    "generico:frutta secca" => 30,
    "anacardi" => 30,
    "semi" => 15,
    "uvetta" => 25,
    "olive" => 30,
    "spinaci" => 30,
    "insalata" => 30,
    "generico:verdura a foglia" => 30,
    "pomodorini" => 80
  }
  @leaf %{
    "cavolo nero" => 10,
    "cavolo cappuccio" => 30,
    "verza" => 30,
    "insalata" => 10,
    "bieta" => 20
  }
  @bunch %{"agretti" => 250, "asparagi" => 400, "ravanelli" => 150, "cime di rapa" => 500}

  @doc "The grams of a measure for a form, `0` for a little, nil when unknown."
  def grams(nil, _, _), do: nil
  def grams([_, "qb"], _, _), do: 0

  def grams([value, unit], form, name) when is_number(value) do
    form = form |> String.split("|") |> hd()
    name = name |> String.downcase() |> String.replace("’", "'")
    [unit | state] = String.split(unit, " ")
    state = List.first(state) || state(name)

    with each when is_number(each) <- each(unit, form, name) do
      tidy(value * each * cooking(form, name, state, unit))
    end
  end

  defp state(name) do
    cond do
      name =~
          ~r/\bcott[oiae]\b|lessat|bollit|precott|in\s+(?:scatola|lattina|barattolo|vetro)|al\s+naturale|sgocciolat|\bcooked\b|canned|drained/u ->
        "cotto"

      name =~ ~r/\bsecc(?:hi|he|o|a)\b|essiccat|\bdried\b|\bdry\b/u ->
        "secco"

      true ->
        nil
    end
  end

  # Pasta and grains are counted dry, pulses cooked. Lentils and mung beans are
  # written dry unless the line says otherwise.
  defp cooking(form, name, state, unit) do
    cond do
      form in @grains and state == "cotto" -> 0.4
      # As `Doses.told/3` turns the dry flour into the ready one.
      form == "polenta" and state == "cotto" -> 1 / 3.5
      form not in @pulses or unit not in ["g", "tazza", "bicchiere", "cucchiaio"] -> 1
      state == "cotto" -> 1
      state == "crudo" and form not in ["piselli", "fave"] -> 2.3
      state == "secco" or dry_by_nature?(form, name) -> 2.3
      true -> 1
    end
  end

  # So are the peas split in two.
  defp dry_by_nature?(form, name),
    do:
      form == "lenticchie" or name =~ ~r/\bmung\b/u or
        (form == "piselli" and name =~ ~r/spezzat|decorticat|split/u)

  defp each("g", _, _), do: 1

  defp each("ml", "olio", _), do: 0.92
  defp each("ml", form, _) when form in @syrups, do: 1.35
  defp each("ml", _, _), do: 1

  defp each("cucchiaio", form, _), do: spoon(form)

  defp each("cucchiaino", form, _) do
    with grams when is_number(grams) <- spoon(form), do: grams / 3
  end

  defp each("tazza", form, _), do: cup(form)
  defp each("tazzina", form, _), do: part_of_cup(form, 80)
  defp each("bicchiere", form, _), do: part_of_cup(form, 200)
  defp each("bicchierino", form, _), do: part_of_cup(form, 40)

  defp each(unit, form, _) when unit in ["lattina", "scatola", "barattolo"] do
    cond do
      form in @pulses -> 240
      unit == "barattolo" and form in @yogurts -> nil
      true -> @tins[form]
    end
  end

  defp each("vasetto", form, _) do
    cond do
      form in @yogurts -> 125
      form in @pulses -> 240
      true -> nil
    end
  end

  defp each("confezione", form, name) do
    cond do
      form in @creams -> 200
      form in @yogurts -> if name =~ ~r/yogh?urt/u, do: 125
      form in @pulses -> 240
      true -> @packs[form]
    end
  end

  defp each("panetto", form, _), do: @packs[form]
  defp each("manciata", form, _), do: @handful[form]
  defp each("foglia", form, _), do: @leaf[form]
  defp each("mazzetto", form, _), do: @bunch[form]
  defp each("gambo", "sedano", _), do: 50

  defp each("fetta", "pane", _), do: 40
  defp each("fetta", "affettato" <> _, _), do: 20
  defp each("fetta", "melone", _), do: 200

  defp each("pezzo", form, name), do: piece(form, name)
  defp each(_, _, _), do: nil

  defp spoon("farina" <> _), do: 10
  defp spoon(form) when form in @flours, do: @spoon[form] || 10
  defp spoon(form) when form in @nut_creams, do: 15
  defp spoon(form) when form in @syrups, do: 20
  defp spoon(form) when form in @creams or form in @yogurts or form in @pulses, do: 15
  defp spoon(form), do: @spoon[form] || if(drink?(form), do: 15)

  defp cup("farina" <> _), do: 130
  defp cup(form) when form in ["semola", "semolino"], do: 170
  defp cup(form) when form in @nut_creams, do: 250
  defp cup(form) when form in @syrups, do: 320
  defp cup(form) when form in @creams or form in @yogurts, do: 240
  defp cup(form) when form in @pulses, do: 170
  defp cup(form), do: @cup[form] || if(drink?(form), do: 240)

  defp part_of_cup(form, ml) do
    with grams when is_number(grams) <- cup(form), do: grams * ml / 240
  end

  defp drink?(form), do: Enum.any?(@drinks, &String.starts_with?(form, &1))

  # A form holds foods of very different size.
  defp piece("pomodorini", name) do
    cond do
      name =~ ~r/pomodorin|ciliegin|datterin|pachino|cherry|piccadilly/u -> 15
      name =~ ~r/cuore\s+di\s+bue|beefsteak/u -> 250
      name =~ ~r/pomodor|tomato/u -> 120
      true -> nil
    end
  end

  defp piece("peperoni", name) do
    if name =~ ~r/friggitell/u, do: 30, else: @piece["peperoni"]
  end

  defp piece("funghi", name) do
    if name =~ ~r/portobello/u, do: 80, else: @piece["funghi"]
  end

  # Pickled ones are small.
  defp piece("cetrioli", name),
    do: if(name =~ ~r/cetriolin|sott'?\s*aceto|gherkin/u, do: 15, else: @piece["cetrioli"])

  defp piece("carciofi", name),
    do: if(name =~ ~r/carciofin/u, do: 15, else: @piece["carciofi"])

  defp piece("datteri", name) do
    if name =~ ~r/medjo+ul|medjool/u, do: 20, else: @piece["datteri"]
  end

  defp piece("frutta secca", name) do
    cond do
      name =~ ~r/\bnoci\b|\bnoce\b|walnut/u -> 5
      name =~ ~r/mandorl|nocciol|almond|hazelnut/u -> 1.2
      name =~ ~r/arachid|peanut/u -> 1
      true -> nil
    end
  end

  defp piece("pane", name), do: if(name =~ ~r/panin|rosett|bagel|bun/u, do: 80)
  defp piece(form, _), do: @piece[form]
end
