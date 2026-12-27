defmodule Dispensa.FoodIdentity.Simple do
  @moduledoc "Single foods whose form and unit allow a generic nutrition estimate."
  alias Dispensa.Finder
  alias Dispensa.FoodIdentity.Table

  @olive_oils [:olive_oil, :extra_virgin_olive_oil]
  @names %{
    lemon: [
      "limone",
      "limoni",
      "limoni freschi",
      "limone fresco",
      "limoni naturali foglia",
      "limone di siracusa igp",
      "limoni di siracusa igp"
    ],
    peppers: ["peperone", "peperoni", "peperoni rossi e gialli", "peperoni gialli e rossi"],
    fennel: ["finocchio", "finocchi", "finocchi puliti", "finocchi freschi", "finocchi crudi"],
    fresh_rosemary: ["rosmarino fresco", "rosmarino fresco in rametti"],
    dried_rosemary: ["rosmarino secco", "rosmarino essiccato", "rosmarino disidratato"],
    white_sugar: [
      "zucchero",
      "saccarosio",
      "zucchero bianco",
      "zucchero semolato",
      "zucchero bianco semolato",
      "zucchero bianco raffinato"
    ],
    olive_oil: ["olio di oliva", "olio d oliva"],
    extra_virgin_olive_oil: [
      "olio extravergine di oliva",
      "olio extra vergine di oliva",
      "olio extra vergine d oliva",
      "olio extravergine d oliva",
      "olio di oliva extra vergine"
    ]
  }

  @by_name for {key, names} <- @names, name <- names, into: %{}, do: {name, key}
  @fresh_category ~r/\b(?:frutta e verdura|ortofrutta|erbe aromatiche fresche|fresh fruits|fresh vegetables)\b/
  @produce_metadata ~r/^(?:(?:(?:origine|provenienza) [a-z]+|categoria (?:extra|i{1,2}|[12]|n c)|calibro (?:n ?c|[0-9]+(?: [0-9]+)?(?: cm| mm)?))(?: |$))+$/
  @prepared ~r/\b(?:processed|prepared|juices|scatolame|in barattolo|in lattina|sottolio|condit[aeio]|pomodori pelati|al vapore|al forno|arrostit[aeio]|pront[aeio] al consumo|in salamoia|sciroppo|candit[aeio]|estratti|spremute|sughi|salse pronte|passate|sottacet[io]|sottaceti|snacks|candied fruit|fruit juices|fruit purees|purees|compotes|concentrates|dried fruits mixes|candies|sweetened|precott\w*|conserve|in scatola|sottoli|bevande|succhi|infusi|tisane|dolciumi|caramelle|candied|cooked|ready meals|piatti pronti|preparati|conditi|macedonie|confetture|puree|smoothies|sciroppat\w*|zuppe|minestroni|canned|pickled|grigliat\w*|fritt\w*|spuntini salati|salted|salat[ei]|pet food|baby foods)\b/
  @dry ~r/\b(?:frutta secca|essiccat\w*|disidratat\w*|dried|polver[ei]|powders|liofilizzat\w*|secchi|secche|farine)\b/
  @frozen ~r/\b(?:surgelat\w*|congelat\w*|frozen)\b/
  @spices ~r/\b(?:spezie|spices)\b/
  @fresh ~w(fruit produce herb)

  @doc "Identifies a plain food on a compatible weight or volume basis."
  def identity(food) do
    with name when is_binary(name) <- food["name"],
         true <- food["unit"] in ["g", "ml"] and food["unit_inferred"] != true,
         true <- food["nutrition_basis"] in [nil, ""],
         name = plain(Dispensa.FoodIdentity.name(food)),
         categories = categories(food),
         key when not is_nil(key) <- kind(name, categories),
         true <- food["unit"] == "g" or key in @olive_oils or Table.form(key) == "oil",
         false <- food["unit"] == "ml" and food["fat"] == 100,
         true <-
           food["weight_basis"] in [nil, ""] or
             (key == :lemon and food["weight_basis"] == "juice") or
             (food["weight_basis"] == "pulp" and Table.form(key) in ["fruit", "produce"]),
         true <- category_matches?(key, categories),
         true <- compatible?(key, food["ingredients"], categories),
         true <- compatible?(key, food["market_denomination"], categories) do
      key
    else
      _ -> nil
    end
  end

  @doc "Loose produce is measured as edible mass only when the department confirms the form."
  def produce?(food) do
    categories = categories(food)
    categories =~ @fresh_category and Table.form(identity(food)) in ["fruit", "produce"]
  end

  # Metadata like "origine Italia" can support a produce name, but it is
  # not an ingredient list and cannot supply evidence for automatic menus.
  def single_ingredient?(%{"ingredients" => text} = food) when is_binary(text) and text != "" do
    not is_nil(identity(food)) and not (plain(text) =~ @produce_metadata)
  end

  def single_ingredient?(_), do: false

  defp categories(food) do
    [
      food["category"],
      food["market_categories"],
      food["off_categories"],
      food["storage"],
      food["off_storage"]
    ]
    |> List.flatten()
    |> Enum.filter(&is_binary/1)
    |> Enum.join(" ")
    |> plain()
    # The retailer has both states under the same parent department.
    |> String.replace("funghi freschi e secchi funghi freschi", "funghi freschi")
    |> String.replace(
      "verdure cotte e pronte da cuocere verdure pronte da cuocere",
      "verdure pronte da cuocere"
    )
  end

  defp fresh?(key),
    do: key in [:lemon, :fennel, :peppers, :fresh_rosemary] or Table.form(key) in @fresh

  defp category_matches?(key, categories) do
    cond do
      categories =~ @prepared or
          categories =~ ~r/\b(?:cott[aeio]|lessat[aeio]|boiled)\b/ ->
        false

      categories =~ ~r/\b(?:tostat[aeio]|roasted)\b/ and Table.form(key) != "roasted" ->
        false

      Table.form(key) == "frozen" ->
        not (categories =~ @dry)

      categories =~ @frozen ->
        false

      fresh?(key) ->
        not (categories =~ @dry or categories =~ @spices or categories =~ ~r/\bsemi\b/)

      key == :dried_rosemary or Table.form(key) == "spice" ->
        not (categories =~ @fresh_category)

      true ->
        true
    end
  end

  defp lookup(name), do: @by_name[name] || Table.key(name)

  defp kind(name, categories) do
    cond do
      categories =~ ~r/\b(?:frutta disidratata|dried fruits)\b/ ->
        # "Albicocche" among dried fruit cannot inherit the fresh profile.
        Table.key(name <> " secche") || Table.key(name <> " secchi") || lookup(name)

      categories =~ ~r/\blegumi secchi\b/ ->
        Table.key(name <> " secchi") || Table.key(name <> " secche") || lookup(name)

      true ->
        lookup(name) || fresh_name(name) || in_department(name, categories)
    end
  end

  defp fresh_name(name) do
    base = String.replace(name, ~r/ (?:fresc[oa]|fresch[ei]|crud[aeio])$/, "")

    if name != base do
      key = lookup(base)
      if fresh?(key), do: key
    end
  end

  defp in_department(name, categories) do
    cond do
      categories =~ @fresh_category and not (categories =~ @spices) ->
        if name == "rosmarino",
          do: :fresh_rosemary,
          else: Table.key(name <> " fresco") || Table.key(name <> " fresca")

      categories =~ @spices and name in ["rosmarino foglie", "rosmarino foglie vasetto"] ->
        :dried_rosemary

      categories =~ @spices ->
        base = String.replace(name, ~r/ (?:foglie|foglie vasetto|vasetto|mini pet)$/, "")

        candidate =
          Table.key(base <> " essiccato") || Table.key(base <> " essiccata") || Table.key(base)

        if Table.form(candidate) == "spice", do: candidate

      true ->
        nil
    end
  end

  defp compatible?(_, text, _) when text in [nil, ""], do: true

  defp compatible?(key, text, categories) when is_binary(text) do
    value = plain(text)
    form = Table.form(key)

    cond do
      key in [:fresh_rosemary, :dried_rosemary] and value == "rosmarino" ->
        true

      fresh?(key) and categories =~ @fresh_category and value =~ @produce_metadata ->
        true

      key == :extra_virgin_olive_oil and
          value in [
            "olio di oliva di categoria superiore ottenuto direttamente dalle olive e unicamente mediante procedimenti meccanici",
            "olio d oliva di categoria superiore ottenuto direttamente dalle olive unicamente mediante procedimenti meccanici"
          ] ->
        true

      kind(value, categories) == key ->
        true

      form == "roasted" ->
        String.split(key, " ") |> hd() == value

      form in ["frozen", "herb", "pulse", "dried", "spice"] ->
        base =
          String.replace(
            key,
            ~r/ (?:surgelat[ieo]|fresc[ao]|essiccat[ao]|secch[ei]|in polvere|macinat[ao])$/,
            ""
          )

        base == value and base != key

      true ->
        false
    end
  end

  defp compatible?(_, _, _), do: false

  defp plain(text) do
    text
    |> Finder.words()
    |> Enum.join(" ")
    |> String.replace(~r/ da agricoltura biologica\z/, "")
    |> String.replace(~r/\A100 ?% +| +100 ?%\z/, "")
    |> String.replace(~r/\A(?:bio|biologic[oaie]) +| +(?:bio|biologic[oaie])\z/, "")
  end
end
