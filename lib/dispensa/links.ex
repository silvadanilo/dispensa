defmodule Dispensa.Links do
  @moduledoc """
  A product from the address of its page: Open Food Facts, a shop, a producer.

  The page gives what it declares in a form a program can read (schema.org),
  then what is written in clear under «Ingredienti» and «Valori nutrizionali».
  When a barcode is found, Open Food Facts fills only what is missing. The
  result is a draft that the person checks before saving: nothing is guessed,
  and an unread value stays empty.
  """
  alias Dispensa.{Barcode, Nutrients}
  alias Dispensa.Links.Page

  @macros ~w(kcal protein carbs fat)
  @tracking ~r/\A(?:utm_\w+|gclid|fbclid|srsltid|gad_source|gbraid|wbraid|msclkid|_gl)\z/

  @shops %{
    "esselunga.it" => "Esselunga",
    "tigros.it" => "Tigros",
    "lidl.it" => "Lidl",
    "koro-shop.it" => "KoRo",
    "koro.com" => "KoRo",
    "carrefour.it" => "Carrefour",
    "bennet.com" => "Bennet",
    "eurospin.it" => "Eurospin",
    "conad.it" => "Conad",
    "aldi.it" => "Aldi",
    "naturasi.it" => "NaturaSì",
    "iper.it" => "Iper"
  }

  @doc """
  The first web address in a text, or nil. Sharing from a phone often sends the
  title of the page together with its address.
  """
  def find(text) when is_binary(text) do
    with [found] <- Regex.run(~r{https?://[^\s<>"]+}i, String.slice(text, 0, 4000)),
         {:ok, uri} <- found |> String.replace(~r/[.,;:!)\]]+\z/, "") |> Page.allowed() do
      query =
        (uri.query || "")
        |> String.split("&", trim: true)
        |> Enum.reject(&Regex.match?(@tracking, &1 |> String.split("=") |> hd()))
        |> Enum.join("&")

      URI.to_string(%{uri | query: if(query != "", do: query)})
    else
      _ -> nil
    end
  end

  def find(_), do: nil

  @doc "The barcode in an address: always on Open Food Facts, sometimes in a shop."
  def barcode(url) do
    uri = URI.parse(url)

    if under?(uri.host, "openfoodfacts.org") do
      case Regex.run(~r"\A/[^/]+/(\d{8,14})(?:/|\z)", uri.path || "") do
        [_, code] -> Barcode.normalize(code)
        _ -> nil
      end
    else
      ~r/(?<!\d)\d{13}(?!\d)/
      |> Regex.scan(uri.path || "")
      |> List.flatten()
      |> Enum.find_value(&Barcode.normalize/1)
    end
  end

  @doc "The product already known by this address, if any."
  def known(foods, url) do
    code = barcode(url)
    page = page_key(url)

    Enum.find_value(foods, fn {id, food} ->
      official = for {_, evidence} <- food["official_stores"] || %{}, do: evidence["url"]

      pages =
        [food["source"], food["off_source"] | Map.values(food["also_at"] || %{})] ++ official

      if is_nil(food["duplicate_of"]) and
           ((code && food["barcode"] == code) || Enum.any?(pages, &(page_key(&1) == page))),
         do: id
    end)
  end

  # Shops change the words of an address and keep the number of the product.
  defp page_key("http" <> _ = url) do
    uri = URI.parse(url)
    path = uri.path || ""

    case under?(uri.host, "esselunga.it") && Regex.run(~r{/prodotto/(\d+)}, path) do
      [_, number] ->
        {:esselunga, number}

      _ ->
        {String.replace_prefix(uri.host || "", "www.", ""), String.trim_trailing(path, "/"),
         uri.query}
    end
  end

  defp page_key(_), do: nil

  @doc "The shop of the address, when it is one the app knows."
  def store(url) do
    host = URI.parse(url).host
    Enum.find_value(@shops, fn {domain, name} -> if under?(host, domain), do: name end)
  end

  defp under?(nil, _), do: false
  defp under?(host, domain), do: host == domain or String.ends_with?(host, "." <> domain)

  @doc "Read the address and return a draft to check, or why it was not possible."
  def lookup(url, get \\ &Page.get/1, off \\ &Barcode.lookup/1) do
    if under?(URI.parse(url).host, "openfoodfacts.org") do
      case barcode(url) do
        nil ->
          {:error, "Questo link non porta a un prodotto di Open Food Facts."}

        code ->
          with {:ok, draft} <- off.(code),
               do: {:ok, Map.merge(draft, %{"missing" => missing(draft), "structured" => true})}
      end
    else
      page(url, get, off)
    end
  end

  defp page(url, get, off) do
    case get.(url) do
      {:ok, html, final} ->
        with {:error, message} <- html |> read(final) |> Map.put("source", url) |> complete(off),
             do: named(url, message)

      {:error, reason} ->
        # The code in the address is enough for Open Food Facts.
        with code when is_binary(code) <- barcode(url),
             {:ok, _} = found <-
               complete(
                 %{"barcode" => code, "source" => url, "store" => store(url), "closed" => true},
                 off
               ) do
          found
        else
          _ ->
            if reason == :missing,
              do: {:error, refusal(reason)},
              else: named(url, refusal(reason))
        end
    end
  end

  # Many shops close their pages to programs but write the name in the address.
  defp named(url, message) do
    words =
      (URI.parse(url).path || "")
      |> String.split("/", trim: true)
      |> Enum.map(&(&1 |> URI.decode() |> String.replace(~r/\.\w{2,5}\z/, "")))
      |> Enum.reverse()
      |> Enum.find(&(String.valid?(&1) and &1 =~ ~r/\p{L}{3,}[-_ +]+.*\p{L}{2,}/u))

    if words && store(url) do
      name =
        words
        |> String.replace(~r/[-_ +]+/, " ")
        |> String.replace(~r/ ?\b\d{5,}\b/, "")
        |> String.trim()
        |> String.capitalize()
        |> String.slice(0, 90)

      draft = %{"name" => name, "source" => url, "store" => store(url), "brand" => ""}

      {:ok,
       Map.merge(draft, %{
         "ingredients" => "",
         "partial" => message,
         "verdict" => "review",
         "missing" => missing(draft)
       })}
    else
      {:error, message}
    end
  end

  defp refusal(:closed),
    do:
      "Il sito non permette all’app di leggere la pagina. Cerca il codice a barre o scrivi i valori."

  defp refusal(:missing), do: "La pagina non esiste più. Controlla il link."

  defp refusal(:refused),
    do: "Questo link non si può aprire. Incolla l’indirizzo della pagina del prodotto."

  defp refusal(:not_a_page),
    do: "Il link non porta a una pagina. Incolla quello della scheda del prodotto."

  defp refusal(_), do: "La pagina non risponde. Riprova, oppure cerca il codice a barre."

  # The label read on the page counts first. The four macros come from one
  # source only: mixing them could describe a product that does not exist.
  defp complete(draft, off) do
    found =
      with code when is_binary(code) <- draft["barcode"], {:ok, found} <- off.(code) do
        found
      else
        _ -> %{}
      end

    # A code found somewhere in the page can be the one of a suggested product.
    {draft, found} =
      cond do
        is_nil(draft["guessed"]) -> {draft, found}
        akin?(draft["name"], found["name"]) -> {draft, found}
        true -> {Map.delete(draft, "barcode"), %{}}
      end

    # The text of a page can be cut or speak of another product: it never proves
    # by itself that something is vegan. Only a person who compares it can.
    from_text? = draft["ingredients"] not in [nil, ""] or draft["guessed"] == true
    structured? = draft["closed"] == true and found != %{}
    label = one_label(draft, found)

    draft =
      found |> Map.merge(Map.reject(draft, fn {_, v} -> v in [nil, ""] end)) |> Map.merge(label)

    if draft["name"] in [nil, ""] do
      {:error,
       "In questa pagina non ho trovato un prodotto. Cerca il codice a barre o scrivi i valori."}
    else
      {verdict, reason} = Barcode.classify(draft["ingredients"])

      {verdict, reason} =
        if verdict != "blocked" and found["verdict"] in ["blocked", "review"],
          do: {found["verdict"], found["reason"]},
          else: {verdict, reason}

      {verdict, reason} =
        if verdict == "compatible" and from_text?,
          do:
            {"review",
             "Ho letto gli ingredienti dal testo della pagina: confrontali con la confezione."},
          else: {verdict, reason}

      missing = missing(draft)
      # Its licence asks for the name of the source beside the data.
      draft = if found == %{}, do: draft, else: Map.put(draft, "off_source", found["source"])

      {:ok,
       draft
       |> Map.put_new("brand", "")
       |> Map.put_new("ingredients", "")
       |> Map.merge(%{
         "verdict" => verdict,
         "reason" => reason,
         "missing" => missing,
         "structured" => structured?
       })}
    end
  end

  @doc """
  The draft before the search of a barcode typed by the person. A different code
  is a different product, so nothing of the first one may remain.
  """
  def searching(draft, code) do
    draft =
      if draft["barcode"] in [nil, code],
        do: draft,
        else: Map.take(draft, ~w(link source store))

    Map.put(draft, "barcode", code)
  end

  @doc "Add to a draft what the page, or a later search by barcode, has found."
  def merge(before, found) do
    found = Map.reject(found, fn {_, value} -> value in [nil, ""] end)
    # Everything comes from Open Food Facts if the page had given only a name.
    structured? =
      Map.get_lazy(found, "structured", fn ->
        is_binary(before["partial"]) or is_nil(before["name"]) or before["structured"] == true
      end)

    # The page of the shop stays the source, Open Food Facts gave the values.
    found =
      if before["partial"],
        do:
          found
          |> Map.merge(%{"off_source" => found["source"], "closed" => true})
          |> Map.drop(["source", "store"]),
        else: found

    draft =
      before |> Map.delete("partial") |> Map.merge(found) |> Map.merge(one_label(found, before))

    Map.merge(draft, %{"missing" => missing(draft), "structured" => structured?})
  end

  # At least half of the words of the shorter name.
  defp akin?(a, b) when is_binary(a) and is_binary(b) do
    [short, long] =
      [a, b]
      |> Enum.map(fn name ->
        ~r/[\p{L}\d]{3,}/u |> Regex.scan(String.downcase(name)) |> List.flatten() |> MapSet.new()
      end)
      |> Enum.sort_by(&MapSet.size/1)

    MapSet.size(short) > 0 and
      2 * MapSet.size(MapSet.intersection(short, long)) >= MapSet.size(short)
  end

  defp akin?(_, _), do: false

  # All the values from one source: the first when its macros are complete, then
  # the second. Two halves could describe a product that does not exist. Every
  # key is present, so that a merge also clears what the other source said.
  defp one_label(first, second) do
    whole? = fn draft -> Enum.all?(@macros, &is_number(draft[&1])) end
    any? = fn draft -> Enum.any?(@macros, &is_number(draft[&1])) end

    chosen =
      Enum.find([first, second], whole?) || Enum.find([first, second], any?) || %{}

    Map.new(["unit" | @macros] ++ Nutrients.keys(), &{&1, chosen[&1]})
  end

  defp missing(draft) do
    for {key, name} <- [
          {"kcal", "calorie"},
          {"protein", "proteine"},
          {"carbs", "carboidrati"},
          {"fat", "grassi"},
          {"ingredients", "ingredienti"}
        ],
        draft[key] in [nil, ""],
        do: name
  end

  # ------------------------------------------------------------------ page

  @doc "What a page says of its product. Missing values are absent or nil."
  def read(html, url) do
    product = main_product(html)
    text = text(html)
    title = first([product["name"], meta(html, "og:title"), heading(html), title(html)])
    # A page that declares no product is trusted only for its written label.
    label = nutrition(text)
    name = tidy(title)

    list = ingredients(text)
    declared? = product != %{} or label != %{} or list != nil

    if declared? do
      %{
        "name" => name && String.slice(name, 0, 90),
        "brand" => product["brand"] |> brand() |> own_brand(store(url)) |> String.slice(0, 80),
        "store" => store(url),
        "pack" => pack([product["weight"], name, heading(html), title(html)]),
        "ingredients" => list
      }
      |> Map.merge(label)
      |> Map.merge(code(product, html, url))
      |> gluten()
    else
      %{} |> code(html, url) |> Map.put("store", store(url))
    end
  end

  defp gluten(draft) do
    if draft["ingredients"] do
      text = String.downcase(draft["ingredients"])

      Map.put(
        draft,
        "gluten",
        Regex.match?(
          ~r/\b(?:seitan|frumento|grano(?! saraceno)|farro|orzo|segale|kamut|glutine di)\b/u,
          String.replace(text, ~r/\b(?:pu[oò] contenere|tracce di)\b[^.;\n)]*/u, "")
        )
      )
    else
      draft
    end
  end

  # schema.org blocks, flattened: a page can nest the product in a graph.
  defp data(html) do
    ~r{<script[^>]*type=["']application/ld\+json["'][^>]*>(.*?)</script>}is
    |> Regex.scan(html, capture: :all_but_first)
    |> List.flatten()
    |> Enum.flat_map(fn raw ->
      case Jason.decode(String.trim(raw)) do
        {:ok, value} -> flatten(value, 0)
        _ -> []
      end
    end)
  end

  defp flatten(_, 5), do: []
  defp flatten(list, depth) when is_list(list), do: Enum.flat_map(list, &flatten(&1, depth + 1))

  defp flatten(%{} = map, depth) do
    nested = for key <- ~w(@graph mainEntity itemOffered), map[key], do: map[key]
    [map | Enum.flat_map(nested, &flatten(&1, depth + 1))]
  end

  defp flatten(_, _), do: []

  # With several products declared, the one that the page itself is named after.
  defp main_product(html) do
    products = html |> data() |> Enum.filter(&product?/1)

    case Enum.uniq_by(products, &(is_binary(&1["name"]) && tidy(&1["name"]))) do
      [] -> %{}
      [_] -> hd(products)
      _ -> Enum.find(products, %{}, &akin?(&1["name"], heading(html) || title(html)))
    end
  end

  defp product?(%{"@type" => type}),
    do:
      type |> List.wrap() |> Enum.any?(&(&1 in ["Product", "ProductGroup", "IndividualProduct"]))

  defp product?(_), do: false

  defp brand(%{"name" => name}), do: brand(name)
  defp brand([first | _]), do: brand(first)
  defp brand(name) when is_binary(name), do: tidy(name) || ""
  defp brand(_), do: ""

  # This shop sells only its own products.
  defp own_brand("", "KoRo"), do: "KoRo"
  defp own_brand(brand, _), do: brand

  # A code found by its field name counts only when it is the only one: the
  # page may also list other products.
  defp code(product, html, url) do
    declared = for key <- ~w(gtin13 gtin gtin14 gtin12 gtin8 ean), do: to_text(product[key])

    named =
      ~r/["']?\b(?:gtin(?:8|12|13|14)?|ean(?:_?code|13)?|bar_?code)["']?\s*(?:"\s+content=|[:=])\s*["']?(\d{8,14})\b/i
      |> Regex.scan(html, capture: :all_but_first)
      |> List.flatten()
      |> Enum.map(&Barcode.normalize/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    written =
      case Regex.run(
             ~r/\b(?:EAN|GTIN|codice a barre)(?:\/GTIN)?\W{0,12}(\d{8,14})\b/iu,
             text(html)
           ) do
        [_, code] -> Barcode.normalize(code)
        _ -> nil
      end

    sure = Enum.find_value(declared, &Barcode.normalize/1) || barcode(url)
    guess = if(match?([_], named), do: hd(named)) || written

    cond do
      sure -> %{"barcode" => sure}
      guess -> %{"barcode" => guess, "guessed" => true}
      true -> %{"barcode" => nil}
    end
  end

  defp to_text(value) when is_integer(value), do: Integer.to_string(value)
  defp to_text(value) when is_binary(value), do: String.trim(value)
  defp to_text(_), do: ""

  # One size only: «3 x 140 g» or two sizes leave the field empty.
  defp pack(sources) do
    Enum.find_value(sources, fn source ->
      source = weight(source)

      sizes =
        ~r/(?<![\d,.x×])\s*(\d{1,5}(?:[.,]\d{1,3})?)\s*(kg|gr|g|ml|cl|l|lt)\b/iu
        |> Regex.scan(source, capture: :all_but_first)
        |> Enum.uniq()

      with false <- Regex.match?(~r/\d\s*(?:x|×|pz|pezzi)\s*\d|\bx\s*\d/iu, source),
           [[number, unit]] <- sizes,
           size when size >= 1 and size <= 50_000 <- decimal(number) * factor(unit) do
        rounded(size)
      else
        _ -> nil
      end
    end)
  end

  defp weight(%{"value" => value} = weight),
    do: "#{value} #{weight["unitText"] || weight["unitCode"]}" |> String.replace(~r/GRM/i, "g")

  defp weight(text) when is_binary(text), do: text
  defp weight(_), do: ""

  defp factor(unit) do
    case String.downcase(unit) do
      u when u in ~w(kg l lt) -> 1000
      "cl" -> 10
      _ -> 1
    end
  end

  # ------------------------------------------------------------------ text

  @stop ~r/\A(?:valori nutrizionali|dichiarazione nutrizionale|informazioni|tabella nutrizionale|valori medi|allergeni|contaminazione|pu[oò] contenere|modalit[àa] d|conservazione|modo d|istruzioni|preparazione|produttore|prodotto da|avvertenze|descrizione|recensioni|condizioni|origine|peso netto|dettagli|caratteristiche|denominazione|consigli|numero di prodotto)/iu

  # The heading stands alone or before a colon: «Ingredienti per ricette» is a
  # menu entry. The first list is the one of the product.
  @doc false
  def ingredients(text) do
    text
    |> String.split("\n")
    |> lists([])
    |> Enum.find(&(String.length(&1) in 3..3000 and Regex.match?(~r/\p{L}{3}/u, &1)))
  end

  defp lists([], found), do: Enum.reverse(found)

  defp lists([line | rest], found) do
    heading = ~r/\A\s*(?:lista |elenco )?(?:degli )?ingredienti\s*(?::\s*(.*))?\z/isu
    # Inside a list of links «Ingredienti» alone is a menu entry.
    inline = String.replace(line, ~r/\A•\s*(?=.*:\s*\S)/u, "")

    case Regex.run(heading, inline) do
      nil -> lists(rest, found)
      [_, list] when list != "" -> lists(rest, [follow(list, rest) | found])
      _ -> lists(rest, [follow("", rest) | found])
    end
  end

  defp follow(list, []), do: list

  defp follow(list, [next | rest]) do
    next = String.trim(next)
    item = String.replace(next, ~r/\A•\s*/u, "")

    cond do
      item == "" -> follow(list, rest)
      # «Preparazione a base di latte» in a list is an ingredient.
      item == next and Regex.match?(@stop, item) -> list
      String.length(list) > 3000 -> list
      list == "" -> follow(item, rest)
      open?(list) or item =~ ~r/\A(?:[,;().]|contiene\b)/iu -> follow(list <> " " <> item, rest)
      item != next -> follow(list <> ", " <> item, rest)
      true -> list
    end
  end

  defp open?(list) do
    list =~ ~r/[,;:(]\s*\z/ or
      length(String.split(list, "(")) > length(String.split(list, ")"))
  end

  @labels [
    {"fat", ~r/\A(?:di cui )?grassi(?: totali)?\b(?!.*\bsatur)/iu},
    {"saturated", ~r/\bsatur[oi]\b/iu},
    {"carbs", ~r/\Acarboidrati\b/iu},
    {"sugars", ~r/\bzuccheri\b/iu},
    {"fiber", ~r/\Afibr[ae]\b/iu},
    {"protein", ~r/\Aprotein[ea]\b/iu},
    {"salt", ~r/\Asale\b/iu}
  ]

  @doc """
  The values for 100 g or ml, only when the page says so and the energy agrees
  with the macros. A column for one serving before that one is refused.
  """
  def nutrition(text) do
    # «22 g per 100 g» in a description comes before the table: try each one.
    ~r/\b(?:per|su|x)?\s*100\s*(g|gr|grammi|ml|millilitri)\b/iu
    |> Regex.scan(text, return: :index)
    |> Enum.take(12)
    |> Enum.map(fn [{start, size}, {at, length}] ->
      unit = text |> binary_part(at, length) |> String.downcase()
      before = binary_part(text, 0, start)
      after_heading = binary_part(text, start + size, byte_size(text) - start - size)

      after_heading = String.slice(after_heading, 0, 2500)

      if not serving_first?(before) and heading?(before, after_heading),
        do: table(after_heading, unit)
    end)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq_by(&Map.take(&1, @macros))
    |> case do
      [only] -> only
      # No table, or also the one of another product.
      _ -> %{}
    end
  end

  defp table(text, unit) do
    lines = text |> lines() |> one_table()

    with kcal when is_number(kcal) <- energy(Enum.join(lines, "\n")),
         %{"protein" => protein, "carbs" => carbs, "fat" => fat} = rows <- rows(lines),
         true <- plausible?(kcal, protein, carbs, fat, rows["fiber"] || 0) do
      rows
      |> Enum.reject(fn {key, value} ->
        (key == "saturated" and value > fat) or (key == "sugars" and value > carbs)
      end)
      |> Map.new()
      |> Map.merge(%{
        "kcal" => kcal,
        "unit" => if(String.starts_with?(unit, "m"), do: "ml", else: "g")
      })
    else
      _ -> nil
    end
  end

  @serving ~r/porzion|\bserving\b|(?:\A|\n)\s*(?:per\s*)?(?!100\b)\d{1,3}\s*(?:g|gr|ml)\s*(?=\n|\z)/iu

  # Just before the heading: the rows of an earlier table also hold weights.
  defp serving_first?(before) do
    before
    |> String.slice(-120, 120)
    |> String.split("\n")
    |> Enum.take(-4)
    |> Enum.join("\n")
    |> then(
      &Regex.match?(
        ~r/porzion|\bserving\b|(?:\A|\n)\s*(?:per\s*)?\d{1,3}\s*(?:g|gr|ml)\s*\z/iu,
        &1
      )
    )
  end

  defp serving?(text), do: Regex.match?(@serving, text)

  # The heading must be the one of the numbers: the last «100 g» before the
  # energy. With a column for a serving it must also be a heading, not a
  # sentence such as «22 g per 100 g». In doubt the values stay unknown.
  defp heading?(before, after_heading) do
    between =
      case Regex.run(~r/\A(.*?)(?:kcal|calor|energ)/isu, after_heading) do
        [_, between] -> between
        _ -> after_heading
      end

    line = before |> String.split("\n") |> List.last()

    not Regex.match?(~r/\b100\s*(?:g|gr|ml)\b/iu, between) and
      (not serving?(between) or
         (String.length(line) <= 40 and not Regex.match?(~r/\d/, line) and
            String.starts_with?(String.trim_leading(after_heading, " "), "\n")))
  end

  defp energy(text) do
    number = "(\\d{1,4}(?:[.,]\\d{1,2})?)"

    [
      # «kJ/kcal» in the label, then the two numbers in the same order.
      ~r"kj\s*/\s*kcal\W{0,6}\d[\d.,]*\s*(?:kj)?\s*/\s*#{number}"iu,
      ~r/#{number}\s*k?cal\b/iu,
      ~r/\bkcal\)?\s*:?\s*#{number}\b/iu
    ]
    |> Enum.find_value(fn re ->
      case Regex.run(re, text) do
        [_, n] -> bounded(n, 950)
        _ -> nil
      end
    end)
  end

  defp lines(text) do
    text
    |> String.split(~r/\n|\t|\|/u)
    |> Enum.map(&String.replace(&1, ~r/\A[•\s]+|\s+\z/u, ""))
    |> Enum.reject(&(&1 == ""))
  end

  # From the first value on, a line that is neither a nutrient nor a number ends
  # the table. What comes later may belong to another product.
  defp one_table(lines) do
    {heading, rows} = Enum.split_while(lines, &(not nutrient?(&1)))
    heading ++ rows_only(rows)
  end

  defp rows_only([]), do: []

  defp rows_only([line | rest]) do
    if nutrient?(line) or number?(line), do: [line | rows_only(rest)], else: []
  end

  defp nutrient?(line) do
    line =~
      ~r/\A[-–*\s]*(?:di cui|dei quali|(?:acidi )?grassi|polioli|amido|colesterolo|omega|vitamin|sodio|calcio|ferro|potassio|magnesio|fosforo|zinco|iodio|valore energetico|energia|calorie|kcal|kj)/iu or
      Enum.any?(@labels, fn {_, re} -> Regex.match?(re, line) end)
  end

  defp number?(line), do: line =~ ~r/\A(?:[<≤]?\s*\d|\(?(?:g|gr|mg|mcg|[µμ]g|kcal|kj|%)\)?\z)/iu

  # A label, then the first number in grams, on the same line or the next ones.
  defp rows(lines) do
    lines
    |> Enum.with_index()
    |> Enum.reduce(%{}, fn {line, i}, rows ->
      line = String.replace(line, ~r/\A[-–•*\s]+/u, "")

      with {key, _} <- Enum.find(@labels, fn {_, re} -> Regex.match?(re, line) end),
           false <- is_map_key(rows, key),
           # «Sale (mg)»: the number below is not in grams.
           false <- Regex.match?(~r/\(\s*(?:mg|mcg|[µμ]g)\s*\)/iu, line),
           value when is_number(value) <- grams(line) || grams_after(Enum.slice(lines, i + 1, 2)) do
        Map.put(rows, key, value)
      else
        _ -> rows
      end
    end)
  end

  # The number can be on the next line, and its unit on the one after.
  defp grams_after([]), do: nil

  defp grams_after([line | rest]) do
    cond do
      Regex.match?(~r/\A\(?(?:g|gr)\)?\z/iu, line) -> grams_after(rest)
      Regex.match?(~r/\A[<≤]?\s*\d+(?:[.,]\d+)?\z/u, line) -> grams("#{line} #{unit_alone(rest)}")
      Regex.match?(~r/\A[<≤]?\s*\d/u, line) -> grams(line)
      true -> nil
    end
  end

  defp unit_alone([next | _]),
    do: if(next =~ ~r/\A(?:g|gr|mg|mcg|[µμ]g|%)\z/iu, do: next, else: "")

  defp unit_alone([]), do: ""

  defp grams(line) do
    ~r/(?<![\d.,])(\d{1,5}+(?:[.,]\d{1,3}+)?+)(?!\d)\s*+(%|\p{L}*+)/u
    |> Regex.scan(line, capture: :all_but_first)
    |> Enum.reject(fn [_, unit] -> unit == "%" end)
    |> case do
      [[n, unit] | _] -> weighed(n, String.downcase(unit))
      [] -> nil
    end
  end

  # An unknown unit leaves the value unknown.
  defp weighed(n, unit) when unit in ["", "g", "gr", "grammi"], do: bounded(n, 100)
  defp weighed(n, "mg"), do: Float.round(decimal(n) / 1000, 3)
  defp weighed(_, _), do: nil

  defp plausible?(kcal, protein, carbs, fat, fiber) do
    expected = 4 * protein + 4 * carbs + 9 * fat + 2 * fiber
    protein + carbs + fat <= 101 and abs(kcal - expected) <= max(25, 0.2 * expected)
  end

  defp bounded(text, max) do
    n = decimal(text)
    if n <= max, do: rounded(n)
  end

  defp decimal(text) do
    {n, _} = text |> String.replace(",", ".") |> Float.parse()
    n
  end

  defp rounded(n) when n == round(n), do: round(n)
  defp rounded(n), do: Float.round(n, 2)

  @doc false
  def text(html) do
    html
    |> String.replace(~r{<(script|style|noscript|svg|template)\b.*?</\1\s*>}is, " ")
    |> String.replace(~r/<!--.*?-->/s, " ")
    |> String.replace(~r/[ \t\r\n]+/, " ")
    |> String.replace(
      ~r{<br\s*/?>|</?(?:p|div|li|ul|ol|tr|td|th|table|h[1-6]|dt|dd|dl|section|article|summary|details|button|a|header|footer)\b[^>]*>}i,
      &if(&1 =~ ~r/\A<li\b/i, do: "\n• ", else: "\n")
    )
    |> String.replace(~r/<[^>]*>/, "")
    |> entities()
    |> String.replace(~r/[^\S\n]+/u, " ")
    |> String.replace(~r/ ?\n[ \n]*/, "\n")
    |> String.replace(~r/•\s+/u, "• ")
  end

  @entities %{
    "amp" => "&",
    "lt" => "<",
    "gt" => ">",
    "quot" => "\"",
    "apos" => "'",
    "nbsp" => " ",
    "rsquo" => "’",
    "lsquo" => "‘",
    "ldquo" => "“",
    "rdquo" => "”",
    "ndash" => "–",
    "mdash" => "—",
    "times" => "×",
    "deg" => "°",
    "reg" => "®",
    "agrave" => "à",
    "egrave" => "è",
    "eacute" => "é",
    "igrave" => "ì",
    "ograve" => "ò",
    "ugrave" => "ù",
    "Agrave" => "À",
    "Egrave" => "È"
  }

  defp entities(text) do
    Regex.replace(~r/&(#x[0-9a-f]{1,6}|#\d{1,7}|\w{2,8});/i, text, fn whole, name ->
      case name do
        "#" <> digits -> character(digits) || whole
        name -> @entities[name] || whole
      end
    end)
  end

  defp character(digits) do
    n =
      case digits do
        <<x, hex::binary>> when x in ~c"xX" -> String.to_integer(hex, 16)
        digits -> String.to_integer(digits)
      end

    if n in 32..0xD7FF or n in 0xE000..0x10FFFF, do: <<n::utf8>>
  end

  defp meta(html, name) do
    ~r/<meta\b[^>]*>/i
    |> Regex.scan(html)
    |> Enum.find_value(fn [tag] ->
      if Regex.match?(~r/(?:property|name)=["']#{Regex.escape(name)}["']/i, tag),
        do: capture(tag, ~r/content="([^"]*)"|content='([^']*)'/i)
    end)
  end

  defp heading(html), do: capture(html, ~r{<h1\b[^>]*>(.*?)</h1>}is)
  defp title(html), do: capture(html, ~r{<title\b[^>]*>(.*?)</title>}is)

  defp capture(text, re) do
    case Regex.run(re, text, capture: :all_but_first) do
      [_ | _] = groups -> List.last(groups)
      _ -> nil
    end
  end

  defp first(values), do: Enum.find(values, &(is_binary(&1) and String.trim(&1) != ""))

  # The name without the name of the site after a bar.
  defp tidy(nil), do: nil

  defp tidy(name) do
    clean =
      name
      |> String.replace(~r/<[^>]*>/, " ")
      |> entities()
      |> String.replace(~r/\s+/u, " ")
      |> String.split(~r/ [|•] /u)
      |> hd()
      |> String.trim()

    if clean != "", do: clean
  end
end
