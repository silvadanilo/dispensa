defmodule Dispensa.Sources.Record do
  @moduledoc """
  The facts kept of one recipe: where it is, its title, kind, sweet or savoury,
  forms, the forms certainly blended, a hash of what was read and the date. No
  text or image is kept; of an amount only the number and the unit are cached
  (`Dispensa.Sources.Amount`), and instructions are only looked at to know whether
  something is blended and for the facts of `Dispensa.Sources.Practical`.
  """
  alias Dispensa.Sources.{Amount, Mapping, Page, Practical, Vegan}

  @kinds [
    {"crema dolce", ~r/mousse|pudding|budino|custard|crema\s+(?:al|di)\s+(?:cacao|cioccolato)/iu},
    {"frullato", ~r/smoothie|shake\b|frullat|frapp[eè]|milkshake/iu},
    {"colazione",
     ~r/breakfast|colazione|porridge|oatmeal|overnight|granola|pancake|waffle|scramble/iu},
    {"dolce",
     ~r/dessert|\bdolc[ei]|cake|cookie|brownie|torta|biscott|muffin|crostata|ice\s*cream|gelato|tiramis|cheesecake|sweets?\b/iu},
    {"zuppa", ~r/soup|zuppa|vellutata|minestr|stew/iu},
    {"insalata", ~r/salad|insalata/iu},
    {"salsa", ~r/sauce|dressing|dip\b|salsa|pesto|condimento|hummus/iu}
  ]
  @savoury ~r/scramble|strapazzat|salat[oaei]\b|savou?ry|garlic|aglio|onion|cipoll|cream\s+cheese|pasta|curry|burger|soup|zuppa/iu
  @savoury_forms ["salsa di soia", "hummus", "lievito", "sugo", "olive", "funghi"]
  @sweet_forms ["cacao amaro", "cioccolato fondente", "sciroppo d’acero", "datteri"]
  # Said of an ingredient, «dolce» makes no dish sweet.
  @adjective ~r/\b((?:patat|batat|peperon|peperoncin|pomodor|pomodorin|cipoll)\w*(?:\s+americane)?|paprika|senape|mais|soia)\s+dolc[ei]\b/iu
  @sugar ~r/\bzucchero\b|\bsciroppo\b|\bmalto\b/iu
  @sweet_base ~r/\bfarina\b|\bcioccolat|\bcacao\b|\bmel[ae]\b|\bper[ae]\b|fragol|banan|pesch|albicocch|cilieg|lampon|mirtill|\bfichi\b|\buva\b|arance?\b|limon/iu
  @savoury_name ~r/\baglio\b|cipoll|porr[oi]\b|\bceci\b|lenticch|fagioli|piselli|spinaci|zucchin|melanzan|peperon|pomodor|broccol|cavol|fungh|carciof|asparag|radicchio|insalata|\bolive\b|capperi|senape|curry|cumino|\bsalsa di soia\b|aceto/iu
  @blend ~r/\b(?:blend\w*|frull\w*|food\s+processor|mixer)\b/iu
  # What is surely blended when the dish is a cream or a shake that is blended.
  @creamed %{
    "crema dolce" => ["tofu vellutato", "tofu", "tofu affumicato"],
    "frullato" => [
      "tofu vellutato",
      "banana",
      "bevanda di soia",
      "bevanda di avena",
      "bevanda di mandorla",
      "bevanda di riso",
      "bevanda di nocciola",
      "bevanda di farro",
      "generico:bevanda vegetale"
    ]
  }

  @doc "`{record or nil, mapping}` of the Recipe JSON-LD found at a URL of a source."
  def build(recipe, source, url, date), do: from(facts(recipe, url), source, date)

  @doc """
  What may be cached of a page, outside the repository: the address, title and
  category, the names of the foods without amounts, the measure of each name, whether
  something is blended, a hash of what was read and, with the HTML of the page, the
  facts of `Dispensa.Sources.Practical`.
  """
  def facts(recipe, url, html \\ "") do
    lines = for line <- recipe["recipeIngredient"], is_binary(line), do: Page.unescape(line)
    title = recipe["name"] |> to_string() |> Page.unescape() |> String.trim()

    # A page read from its text has lines already without some words of the amount.
    raw = recipe["amountLines"] || Enum.map(lines, &[&1])

    method = Page.text(recipe["recipeInstructions"])

    foods =
      for {line, written} <- Enum.zip(lines, raw), name = name(line), name != "" do
        {name, written |> measure() |> soaked(name, method)}
      end

    facts = %{
      "url" => url,
      "title" => title,
      "category" => recipe["recipeCategory"] |> Page.text() |> String.slice(0, 80),
      "names" => Enum.map(foods, &elem(&1, 0)),
      "measures" => Enum.map(foods, &elem(&1, 1)),
      "blends" => method =~ @blend,
      "revision" => hash(Enum.join([title | lines], "\n"))
    }

    # «Latte (vaccino)»: the note says it, and it is not kept in the name.
    animal = lines |> Enum.map(&noted/1) |> Vegan.culprit()
    facts = if animal, do: Map.put(facts, "animal", String.slice(animal, 0, 90)), else: facts

    # A page with several recipes, whose foods are all joined.
    if recipe["several"] == true,
      do: Map.put(facts, "several", true),
      else: Map.merge(facts, Practical.facts(recipe, html, savoury?(facts)))
  end

  defp savoury?(%{"title" => title, "category" => category, "names" => names}),
    do: taste(kind(title, category), title, Mapping.lines(names).forms, names) == "savoury"

  # The same food written in several places: the amounts add up, if they can.
  defp measure(written) do
    case written |> Enum.uniq() |> Enum.map(&(&1 && Amount.read(&1))) do
      [one] ->
        one

      [[_, unit] | _] = all ->
        if Enum.all?(all, &match?([_, ^unit], &1)),
          do: [all |> Enum.map(&hd/1) |> Enum.sum(), unit]

      _ ->
        nil
    end
  end

  # Chickpeas and beans that the method soaks are weighed dry.
  defp soaked([value, "g"], name, method) do
    with [_, pulse] <- Regex.run(~r/\b(cec|fagiol|lupin)/iu, name),
         words = "#{pulse}\\w*[^.]{0,40}ammoll|ammoll[^.]{0,40}#{pulse}",
         true <- method =~ Regex.compile!(words, "iu"),
         false <- method =~ ~r/(?:senza|non\s+(?:serve|occorre))[^.]{0,20}ammoll/iu do
      [value, "g secco"]
    else
      _ -> [value, "g"]
    end
  end

  defp soaked(measure, _, _), do: measure

  @amounts ~r/[\d¼½¾⅓⅔⅛]+(?:[.,\/]\d+)?|\b(?:cups?|tbsps?|tsps?|tablespoons?|teaspoons?|ounces?|oz|lbs?|pounds?|grams?|kg|ml|cl|g|gr|cucchiai[oi]?|cucchiaini?o?|tazz[ae]|grammi)\b\.?/iu
  # A later part of a line stays only when it says which food it is.
  @says ~r/tofu|silken|vellutato|smoked|affumicato|milk|yogh?urt|latte|\bor\b|oppure/iu

  # Words of the amount that stay before the name once the figures are gone.
  @before ~r/\A(?:(?:q\.?\s?b\.?|o\s+di|a\s+testa\s+di|abbondante\s+di|abbondanti\s+di|ras[oi]\s+di|da\s+minestra\s+di|qualche)(?!\p{L})\s*)+/iu

  # A food with its notes in brackets, before the first comma that is not in one.
  defp noted(line) do
    [head | _] = Regex.split(~r/,(?![^()]*\))/u, line)
    head |> String.replace(~r/[()]/u, " ") |> String.replace(~r/\s+/u, " ") |> String.trim()
  end

  # The food of a line: no amounts, no notes in brackets or after a comma.
  defp name(line) do
    [head | rest] = line |> Mapping.unbracket() |> String.split(",")

    [head | Enum.filter(rest, &(&1 =~ @says))]
    |> Enum.join(",")
    |> String.replace(@amounts, " ")
    |> String.replace(~r/\(\s*\)/u, " ")
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
    |> String.replace(@before, "")
    # What is left where a bullet or an amount was.
    |> String.replace(~r/\A(?:[-–+•]\s*)*(?:di\s+|d['’]\s*)?/iu, "")
    |> String.slice(0, 90)
  end

  @doc "`{record or nil, mapping}` of the cached facts of a page."
  def from(facts, source, date) do
    mapping = Mapping.lines(facts["names"])

    record =
      if facts["title"] != "" and Mapping.enough?(mapping),
        do: record(facts, mapping, source, date)

    {record, mapping}
  end

  @doc "The record of a page whatever was recognised of it."
  def record(%{"url" => url, "title" => title} = facts, mapping, source, date) do
    kind = kind(title, facts["category"])

    %{
      "id" => "ext:#{source["id"]}:#{hash(url)}",
      "source" => source["id"],
      "url" => url,
      "title" => title,
      "kind" => kind,
      "taste" => taste(kind, title, mapping.forms, facts["names"]),
      "forms" => mapping.forms,
      "blended" => blended(kind, mapping.forms, facts["blends"]),
      "revision" => facts["revision"],
      "date" => date,
      "status" => "da rivedere"
    }
  end

  defp kind(title, category) do
    of = fn text ->
      text = String.replace(text, @adjective, "\\1")

      Enum.find_value(@kinds, fn {kind, words} ->
        (text =~ words and not (kind == "dolce" and text =~ ~r/\bsalat[aeio]\b/iu)) && kind
      end)
    end

    of.(title) || of.(category) || "piatto"
  end

  @doc "`\"sweet\"` or `\"savoury\"`, from the kind, the title and the forms."
  def taste(kind, title, forms, names \\ []) do
    title = String.replace(title, @adjective, "\\1")

    sweet =
      cond do
        title =~ @savoury -> false
        sweet_dough?(names) -> true
        kind in ["crema dolce", "frullato", "dolce"] -> true
        Enum.any?(forms, &(&1 in @savoury_forms)) -> false
        kind == "colazione" -> true
        true -> Enum.any?(forms, &(&1 in @sweet_forms))
      end

    if sweet, do: "sweet", else: "savoury"
  end

  # Sugar with flour, fruit or chocolate, and nothing of a savoury dish.
  defp sweet_dough?(names) do
    any? = fn words -> Enum.any?(names, &(&1 =~ words)) end
    any?.(@sugar) and any?.(@sweet_base) and not any?.(@savoury_name)
  end

  defp blended(kind, forms, blends?) do
    if blends?,
      do:
        forms
        |> Enum.flat_map(&String.split(&1, "|"))
        |> Enum.uniq()
        |> Enum.filter(&(&1 in Map.get(@creamed, kind, []))),
      else: []
  end

  defp hash(text),
    do: :crypto.hash(:sha256, text) |> binary_part(0, 9) |> Base.url_encode64()
end
