defmodule Dispensa.Storage do
  @moduledoc """
  How a product is kept: frozen, in the fridge or at room temperature. Unknown
  stays unknown: neither the brand nor the shop says it.

  An explicit value on the card wins. Then the words of the card, then the
  categories of Open Food Facts, its own or the ones in `priv/storage.json`
  (`off_storage`). When words and categories disagree the answer is unknown,
  unless the name says that the product is frozen.
  """
  @values %{"frozen" => :frozen, "fridge" => :fridge, "ambient" => :ambient, "pantry" => :ambient}
  @labels %{
    frozen: "Surgelato",
    fridge: "Si conserva in frigo",
    ambient: "Si conserva in dispensa"
  }

  @frozen ~r/(?<!non )\b(surgelat\w*|congelat\w*|surgel[ée]\w*)/iu
  @sold_frozen ~r/(?<!non )\bsurgel(at|é)\w*/iu
  @possible ~r/\b(può|puo'|possono|possibile|potete|puoi|adatt[oiae])\b/iu
  @containers ~r/\bfuori[\s_-]frigo\b|\bin[\s_-](lattina|vetro|scatola)\b|\blattine\b|\bbarattolo\b|\bvaso[\s_-]vetro\b|\bpouch\b/iu
  # A jar of yogurt or a fresh product in glass waits in the fridge.
  @chilled_name ~r/yogurt|\btofu\b|\bfresc[oaie]\b|gelato/iu

  # A sentence about the pack as it is sold, not about what to do afterwards.
  @keeping ~r/\bconserv|-\s?18\s?°.*\bentro\b/iu
  @afterwards ~r/apert|aprire|scongel|cottur|\b(può|puo'|possibile|potete)\s+(\S+\s+){0,2}(conserv|congel)/iu
  @said_frozen ~r/-\s?18\s?°/u
  @said_ambient ~r/temperatura ambiente|luogo (fresco(,| e)? )?(ed? )?asciutto/iu
  @said_fridge ~r/\b(in|nel) frigo(rifero)?\b|\b0\s?(°\s?c?)?\s?(e|a|\/|-)\s?\+?\s?[4-8]\s?°/iu
  # Their directions speak of the dish to make, not of the box.
  @mix ~r/\bpreparato\b|\bmix\b/iu

  # What a category says of the pack, only where it has one reading.
  @chilled ~r/^en:(refrigerated-.+|fresh-vegetables|fresh-soups|leaf-salads)$/
  @shelf ~r/^en:((.+-)?(canned|dry|dried)(-.+)?|(.+-)?flours|vegetable-oils|olive-oils|spices|salts|sugars|honeys|vinegars|jams|fruit-preserves|breakfast-cereals|biscuits|crackers|chocolates|candies|carbonated-drinks)$/
  @ices ~r/^en:(frozen-desserts|ice-creams.*|sorbets|ice-pops)$/
  # Found beside "frozen" on cards that are not: the two cancel out.
  @unfrozen ~r/^en:(beverages|sauces|compotes|baby-foods|bars|hamburger-buns)$/

  # Chilled soups and burgers are often filed as "canned" there.
  @dishes ~r/^en:(soups|meals|meat-alternatives|meat-analogues)$/
  @dish_name ~r/\bzupp|minestr|vellutat|\bpassato\b|crema di verdur|burger|polpett|spinacios/iu

  @not_frozen ~r/\bpurea (di )?(mel|per|frutt)|essiccat|concentrat|concentré|passata|\bpolpa\b|pelati|\bsucco\b|bevanda|^olio\b|sott.?olio|congeler|da congelare|da gelare/iu
  @not_shelf ~r/\bfresc[aohi]|gelato|sorbetto|ghiacciol|yogurt|\btofu\b|tempeh|seitan|\bgnocchi\b|burger|^insalata\b|farinata/iu

  # Dry, salted, roasted or bottled by what they are, whoever makes them.
  @dry ~w(pasta small_pasta crackers chips trail_mix nuts cashews pistachios savory_nuts seeds
    savory_seeds chocolate cocoa coffee soluble infusion dried_fruit crunchy_fruit dates cereal
    flakes oats bran puffed rusks cookies bar rice slow_grain dry_grain couscous buckwheat
    dry_beans dry_lentils split_lentils dry_split_pulses textured_protein dry_chunks flour
    chickpea_flour cornmeal starch crumbs oil cold_oil vinegar soy_sauce spice salt powder
    protein_powder dry_soup soak_soup jam syrup maple peanut nut_spread tahini sauce tomato_paste
    candy fruit_powder dried_mushrooms sundried_tomato roasted_soy roasted_chickpeas
    roasted_broad_beans)a
  # Drained of the liquid of a tin or a jar.
  @drained ~w(legume pulse corn)a

  @doc """
  Like `of/1`, and where the card says nothing the culinary role of
  `Dispensa.Bands` can: dry pasta is on the shelf whatever its label leaves out.
  """
  def of(food, role) do
    cond do
      value = of(food) -> value
      not silent?(food) -> nil
      role in @dry and not Regex.match?(@not_shelf, to_string(food["name"])) -> :ambient
      role in @drained and drained?(food) -> :ambient
      true -> nil
    end
  end

  # Two sources that disagree are not a card that says nothing.
  defp silent?(food),
    do: is_nil(said(food)) and is_nil(container(food)) and is_nil(categorised(food))

  defp drained?(food),
    do:
      food["weight_basis"] == "drained" or is_number(food["drained_g"]) or
        to_string(food["name"]) =~ ~r/sgocciolat/iu

  @doc "`:frozen`, `:fridge`, `:ambient`, or nil when nobody says."
  def of(food) do
    cond do
      value = @values[food["storage"]] -> value
      named_frozen?(food) -> :frozen
      true -> agree(said(food) || container(food), categorised(food))
    end
  end

  @doc "The line for the product sheet, nil when unknown."
  def label(food, role \\ nil), do: @labels[of(food, role)]

  @doc "What one response of Open Food Facts says, as written on a card."
  def from_off(product) when is_map(product) do
    name = "#{product["product_name_it"] || product["product_name"]}"

    text =
      ~w(conservation_conditions_it conservation_conditions packaging_text_it)
      |> Enum.map(&product[&1])
      |> Enum.filter(&is_binary/1)
      |> Enum.join("\n")

    tags = List.wrap(product["categories_tags"])

    tags =
      if Enum.any?(List.wrap(product["packaging_tags"]), &(&1 in ~w(en:can en:food-can))),
        do: ["en:canned-foods" | tags],
        else: tags

    value =
      if Regex.match?(@frozen, name),
        do: :frozen,
        else: agree(statement(text), of_tags(tags, name))

    value && Atom.to_string(value)
  end

  def from_off(_), do: nil

  defp agree(nil, :conflict), do: nil
  defp agree(nil, categories), do: categories
  defp agree(words, categories) when categories in [nil, words], do: words
  defp agree(_, _), do: nil

  defp named_frozen?(food) do
    name = to_string(food["name"])

    (Regex.match?(@frozen, name) or sold_frozen?(food)) and not Regex.match?(@not_frozen, name)
  end

  # In a note only «surgelato» speaks of the product as it is sold: «può essere
  # congelato» is for later, and a pack kept in the fridge is not frozen.
  defp sold_frozen?(food) do
    text = Enum.map_join(~w(nutrition_note label_instructions), "\n", &to_string(food[&1]))

    statement(text) != :fridge and
      Enum.any?(sentences(text), fn sentence ->
        Regex.match?(@sold_frozen, sentence) and not Regex.match?(@possible, sentence)
      end)
  end

  defp sentences(text), do: String.split(text, ~r/\.(?!\d)|[;!\n]/u)

  defp said(food) do
    value =
      ~w(ingredients nutrition_note label_instructions)
      |> Enum.map(&to_string(food[&1]))
      |> Enum.join("\n")
      |> statement()

    if value == :fridge and Regex.match?(@mix, to_string(food["name"])), do: nil, else: value
  end

  # A conservation text. "Room temperature or fridge" is a shelf product.
  # Only read instructions for the unopened pack. Avoid treating permission
  # to keep fresh fruit out briefly as its long-term storage temperature.
  def retail_instruction(text) when is_binary(text) do
    [before | _] =
      String.split(
        text,
        ~r/\b(?:una volta apert\w*|dopo (?:l['’]apertura|aver aperto)|a confezione aperta|dopo lo scongelamento)\b/iu,
        parts: 2
      )

    cond do
      before =~
          ~r/\bconsumo immediato\b.*\btemperatura ambiente\b.*\b(?:altrimenti|diversamente)\b.*\bfrigorifero\b/iu ->
        "fridge"

      before =~
        ~r/\bconservare (?:in (?:un )?luogo (?:fresco,? (?:ed? )?)?asciutto|lontano da luce, umidità e fonti di calore)\b/iu and
          not (before =~ ~r/\b(?:frig\w*|congel\w*|surgel\w*)\b|°/iu) ->
        "pantry"

      true ->
        nil
    end
  end

  defp statement(text) do
    found =
      for sentence <- sentences(text),
          Regex.match?(@keeping, sentence),
          not Regex.match?(@afterwards, sentence) do
        cond do
          Regex.match?(@said_frozen, sentence) -> :frozen
          Regex.match?(@said_ambient, sentence) -> :ambient
          Regex.match?(@said_fridge, sentence) -> :fridge
          true -> nil
        end
      end

    Enum.find([:frozen, :ambient, :fridge], &(&1 in found))
  end

  defp container(food) do
    name = to_string(food["name"])
    page = food["source"] |> to_string() |> String.split("/") |> List.last()

    if Regex.match?(@containers, "#{name} #{page}") and not Regex.match?(@chilled_name, name),
      do: :ambient
  end

  defp categorised(food) do
    name = to_string(food["name"])
    own = of_tags(List.wrap(food["off_categories"]), name)

    case allowed(@values[food["off_storage"]], name) do
      nil -> own
      stored when own in [nil, stored] -> stored
      _ -> :conflict
    end
  end

  defp of_tags(tags, name) do
    ices? = Enum.any?(tags, &Regex.match?(@ices, &1))
    frozen? = ices? or Enum.any?(tags, &String.starts_with?(&1, "en:frozen-"))
    chilled? = Enum.any?(tags, &chilled?(&1, name))
    # An ice cream is also chocolate or biscuit.
    dish? = name =~ @dish_name or Enum.any?(tags, &Regex.match?(@dishes, &1))
    shelf? = not ices? and Enum.any?(tags, &shelf?(&1, dish?))
    doubt? = frozen? and not ices? and Enum.any?(tags, &Regex.match?(@unfrozen, &1))

    case for({value, true} <- [frozen: frozen?, fridge: chilled?, ambient: shelf?], do: value) do
      [] -> nil
      [value] when not doubt? -> allowed(value, name)
      _ -> :conflict
    end
  end

  # "Fresh pasta" is often dry pasta on Open Food Facts.
  defp chilled?("en:fresh-pasta", name), do: name =~ ~r/\bfresc/iu
  defp chilled?(tag, _), do: Regex.match?(@chilled, tag)

  defp shelf?(tag, dish?),
    do: Regex.match?(@shelf, tag) and not (dish? and String.contains?(tag, "canned"))

  # A category does not override a name that clearly says otherwise.
  defp allowed(:frozen, name), do: if(not Regex.match?(@not_frozen, name), do: :frozen)
  defp allowed(:ambient, name), do: if(not Regex.match?(@not_shelf, name), do: :ambient)
  defp allowed(value, _), do: value
end
