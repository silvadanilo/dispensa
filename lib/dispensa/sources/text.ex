defmodule Dispensa.Sources.Text do
  @moduledoc """
  The reading of a page without recipe data: the lines under a heading
  «Ingredienti…», in the shape of a schema.org Recipe. What comes out is only
  used to name the foods, so lines are cleaned of everything that is not one.
  """
  alias Dispensa.Sources.{Mapping, Page}

  @heading ~r/\A\W*(?:gli\s+)?ingredienti\b/iu
  @method ~r/\A\W*(?:procedimento|preparazione|preparare\b|come\s+(?:si\s+)?(?:prepar|fa\b)|esecuzione|istruzioni|metodo|method\b)/iu
  # What comes after a recipe: notes, nutrition, greetings and other links.
  @after_it ~r/\A\W*(?:commenti\b|lascia\s+un\s+commento|articoli\s+correlati|ti\s+potrebbe|condividi|seguimi\b|iscriviti\b|conclusion|prima\s+di\s+andar|leggi\s+prima|e,?\s+per\s+finire|note\b|vai\s+alla\s+sezione|chi\s+sono|scopri\s|scarica\s|se\s+il\s+post|alcuni\s+fra\s+i\s+link|tempo\s+di\b|macronutrienti|valori\s+per|suggerimenti|varianti|faq\b|come\s+(?:rendere|conservare))/iu
  # With no method heading a section is short; with one it may hold a few parts.
  @most_open 45
  @most_closed 70

  @doc "A recipe map read from the text of the page, or nil when there is none."
  def recipe(html) do
    html = utf8(html)

    with true <- html =~ ~r/ingredienti/iu,
         category = Page.section(html),
         # A review lists what a product is made of.
         false <- category =~ ~r/recension/iu,
         [_ | _] = lines <- lines(html),
         {[_, _ | _] = foods, method} <- sections(lines),
         title when title != "" <- title(html) do
      %{
        "name" => title,
        "recipeIngredient" => Enum.map(foods, &elem(&1, 0)),
        "amountLines" => Enum.map(foods, &elem(&1, 1)),
        "recipeCategory" => category,
        "recipeInstructions" => method,
        "several" => title =~ ~r/\A\d+\s+(?!ingredient)\p{L}/iu
      }
    else
      _ -> nil
    end
  end

  defp utf8(html) do
    if String.valid?(html), do: html, else: :unicode.characters_to_binary(html, :latin1)
  end

  # ---------------------------------------------------------------- the page

  defp title(html) do
    site = letters(meta(html, "og:site_name"))

    raw =
      case meta(html, "og:title") do
        "" -> first(~r/<h1\b[^>]*>(.*?)<\/h1>/is, html)
        found -> found
      end

    raw
    |> plain()
    |> String.split(~r/\s+[-–—|]\s+/u)
    |> Enum.reverse()
    |> Enum.drop_while(&site?(letters(&1), site))
    |> Enum.reverse()
    |> Enum.join(" - ")
    |> String.replace(~r/\Aricetta\s*:\s*/iu, "")
    |> String.trim()
  end

  defp site?(part, site),
    do:
      String.length(part) >= 4 and site != "" and
        (String.contains?(site, part) or String.contains?(part, site))

  defp letters(text), do: text |> String.downcase() |> String.replace(~r/[^\p{L}]/u, "")

  defp meta(html, property) do
    case Regex.run(~r/<meta\b[^>]*property=["']#{property}["'][^>]*>/i, html) do
      [tag] -> first(~r/content="([^"]*)"|content='([^']*)'/i, tag) |> Page.unescape()
      nil -> ""
    end
  end

  defp first(regex, text) do
    case Regex.run(regex, text, capture: :all_but_first) do
      nil -> ""
      found -> Enum.find(found, "", &(&1 != ""))
    end
  end

  defp plain(html),
    do: html |> String.replace(~r/<[^>]*>/, "") |> Page.unescape() |> squeeze()

  defp squeeze(text), do: text |> String.replace(~r/[\s\x{200B}\x{FEFF}]+/u, " ") |> String.trim()

  @doc "The visible lines of a page, without menus and the like."
  def lines(html) do
    html
    |> utf8()
    |> String.replace(~r/<!--.*?-->/s, "")
    |> String.replace(
      ~r/<(script|style|noscript|nav|header|footer|form|svg)\b[^>]*>.*?<\/\1\s*>/is,
      "\n"
    )
    # A menu entry that is only the word «Ingredienti» is no heading.
    |> String.replace(~r/<a\b[^>]*>\s*(?:gli\s+)?ingredienti\s*<\/a>/iu, "")
    |> String.replace(
      ~r/<br\b[^>]*>|<\/?(?:p|li|h\d|div|ul|ol|td|tr|section|article|figure)\b[^>]*>/i,
      "\n"
    )
    |> String.replace(~r/<[^>]*>/, "")
    |> String.split("\n")
    |> Enum.map(&(&1 |> Page.unescape() |> squeeze()))
    |> Enum.reject(&(&1 == ""))
  end

  # ------------------------------------------------------------ ingredients

  # Every «Ingredienti» section joined, and the text of the method. Each food comes
  # with the lines that name it, as written, for the amounts.
  defp sections(lines), do: sections(lines, [], "")

  defp sections([], found, method),
    do: {found |> Enum.reverse() |> Enum.concat() |> gathered(), method}

  defp sections([line | rest], found, method) do
    if heading?(line) do
      {block, tail} = block(rest)
      names = Enum.flat_map(block, &names/1)
      method = if method == "", do: method(tail), else: method
      sections(tail, [names | found], method)
    else
      sections(rest, found, method)
    end
  end

  defp gathered(pairs) do
    written = Enum.group_by(pairs, &elem(&1, 0), &elem(&1, 1))
    pairs |> Enum.map(&elem(&1, 0)) |> Enum.uniq() |> Enum.map(&{&1, written[&1]})
  end

  # A note in brackets does not make a heading long; a sentence is no heading.
  defp heading?(line) do
    bare = line |> Mapping.unbracket() |> squeeze()

    String.length(bare) <= 70 and bare =~ @heading and
      not (String.ends_with?(bare, ".") and length(String.split(bare)) >= 7)
  end

  defp ends?(line),
    do: heading?(line) or (String.length(line) <= 80 and line =~ @method) or line =~ @after_it

  # `{the lines of a section, what follows}`.
  defp block(lines) do
    {block, tail} = lines |> Enum.take(@most_closed + 1) |> Enum.split_while(&(not ends?(&1)))

    block =
      if tail == [],
        do: block |> Enum.take(@most_open) |> Enum.take_while(&(not sentence?(&1, 5))),
        else: block

    {block, Enum.drop(lines, length(block))}
  end

  defp method([line | rest]) do
    if line =~ @method, do: rest |> Enum.take(40) |> Enum.join(" "), else: ""
  end

  defp method([]), do: ""

  # Too long for a food, or `words` of them closed like a sentence.
  defp sentence?(line, words \\ 8) do
    bare = line |> Mapping.unbracket() |> squeeze()

    not footnote?(line) and
      (String.length(bare) > 100 or
         (bare =~ ~r/[.!?]\z/u and length(String.split(bare)) >= words))
  end

  defp footnote?(line), do: line =~ ~r/\A\s*(?:[❋❢✱*]|\(\d\))/u

  # A line that speaks to the reader, or says the nutrition, names no ingredient.
  @talk ~r/[!?]\z|\A(?:ecco\b|dos[ei]\b|puoi\b|possiamo\b|sostituisci\b|in\s+(?:questa\s+)?foto|oppure\z|strumenti\z|equipment\z)|\bkcal\b|\bcalorie\b|\bcal\s*\d|\b(?:proteine|carboidrati|grassi)\s*:/iu

  # The foods of one line, none for a footnote, a title or a sentence.
  defp names(line) do
    bare = line |> Mapping.unbracket() |> squeeze()

    if footnote?(line) or sentence?(line) or title_line?(bare) or bare =~ @talk,
      do: [],
      else: line |> clean() |> split() |> written(line)
  end

  # The amount of a line of several foods belongs to the first alone.
  defp written([first | others], line) do
    for {food, source} <- [{first, line} | Enum.map(others, &{&1, nil})],
        food =~ ~r/\p{L}{2}/u,
        do: {food, source}
  end

  @parts ~w(base crema farcitura ripieno impasto condimento decorazione topping copertura salsa
            cotolette glassa extra facoltativi)

  defp title_line?(line) do
    word = line |> String.downcase() |> String.trim_trailing(":")

    word in @parts or line =~ ~r/\Aper\s[^,]{0,60}\z/iu or
      (String.ends_with?(line, ":") and not (line =~ ~r/\d/)) or
      (not (line =~ ~r/\d/) and line == String.upcase(line) and line =~ ~r/\p{Lu}{3}/u)
  end

  @measures "pizzic[oh]i?|manciat(?:a|e|ina|ine)|mazzetto|rametto|rametti|spicchio|spicchi|" <>
              "foglia|foglie|fogliolin[ae]|fetta|fette|fettin[ae]|bicchiere|tazzina|vasetto|" <>
              "rotolo|gambo|punta|puntina|pezzo|pezzetto|cubetto|cubetti|gherigli"
  @sizes "(?:(?:piccol|gross|abbondant|scars|generos|ras|colm|medi)\\w*\\s+)*"
  @measure Regex.compile!(
             "\\b(?:(?:un|uno|una|qualche)\\s+|un')?#{@sizes}(?:#{@measures})\\s+#{@sizes}(?:di\\s+|d['’]\\s*)",
             "iu"
           )

  defp clean(line) do
    line
    |> Mapping.unbracket()
    |> String.replace(~r/[❋❢✱*]|\(\d\)/u, " ")
    |> String.replace(~r/\A[^\p{L}\p{N}(]+/u, "")
    |> String.replace(~r/\A(?:facoltativ\w+|extra|per\s+\p{L}+(?:\s+\p{L}+)?)\s*:\s*/iu, "")
    |> String.replace(~r/\bq\.?\s?b\b\.?/iu, " ")
    |> String.replace(~r/\be\s+mezz[oa]\b|\bmezz[oa]\b|\bcirca\b|\bca\./iu, " ")
    |> String.replace(@measure, " ")
    |> squeeze()
    |> String.replace(~r/\A[\s,;:.\-–]+|[\s,;:\-–]+\z/u, "")
  end

  # A word that starts a note after a comma, not another food.
  @note ~r/\A(?:il|lo|la|i|gli|le|l['’].*|già|ben|non|a|al|alla|in|da|di|del|per|se|o|oppure|e|ma|con|senza|tipo|meglio|anche|poi|solo|quell\w*|quanto|come|più|cioè|\p{L}+(?:at|it|ut)[oaie]|cott[oaie]|fresc\w*|secc\w*|piccant\w*|dolc\w*|piccol\w*|grand\w*|medi[oaie]?|gross\w*|matur\w*|morbid\w*|fredd\w*|cald\w*|tiepid\w*|integral\w*|natural\w*|bio|ross[oaie]|bianc\w*|ner[oaie]|verd[ei]|scegliete|facoltativ\w*)\z/iu

  # «lattuga, pomodoro, cetriolo» and «a / b» are several foods; «ceci, già cotti» is one.
  defp split(line) do
    case String.split(line, ~r/\s*,\s*|\s+\/\s+|(?<=\p{L})\/(?=\p{L})/u, trim: true) do
      [_, _ | _] = [_ | rest] = parts ->
        if Enum.all?(rest, &food?/1), do: parts, else: [line]

      _ ->
        [line]
    end
  end

  defp food?(part) do
    words = String.split(part)

    length(words) <= 5 and not (part =~ ~r/\d/) and words != [] and
      not Regex.match?(@note, hd(words))
  end
end
