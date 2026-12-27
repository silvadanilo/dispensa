defmodule Dispensa.FoodIdentity.Simple do
  @moduledoc "Single foods whose form and unit allow a generic nutrition estimate."
  alias Dispensa.Finder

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
  @rosemary_names ["rosmarino", "rosmarino foglie", "rosmarino foglie vasetto"]
  @fresh_category ~r/\b(?:frutta e verdura|ortofrutta|erbe aromatiche fresche)\b/
  @produce_metadata ~r/^(?:(?:(?:origine|provenienza) [a-z]+|categoria (?:extra|i{1,2}|[12]|n c)|calibro [0-9]+(?: [0-9]+)?)(?: |$))+$/
  @incompatible_category ~r/\b(?:processed|juices|candies|sweetened|powders|precotti|surgelat\w*|frozen|conserve|bevande|succhi|infusi|tisane|dolciumi|caramelle)\b/

  @doc "Identifies a plain food on a compatible weight or volume basis."
  def identity(food) do
    with name when is_binary(name) <- food["name"],
         true <- food["unit"] in ["g", "ml"] and food["unit_inferred"] != true,
         true <- food["nutrition_basis"] in [nil, ""],
         name = plain(Dispensa.FoodIdentity.name(food)),
         true <- Map.has_key?(@by_name, name) or name in @rosemary_names,
         categories = categories(food),
         false <- categories =~ @incompatible_category,
         key when not is_nil(key) <- kind(name, categories),
         true <- food["unit"] == "g" or key in @olive_oils,
         # A panel with 100 g of fat is for the mass of the oil. Do not
         # reinterpret it as a panel for 100 ml just by changing the unit.
         false <- food["unit"] == "ml" and food["fat"] == 100,
         true <-
           food["weight_basis"] in [nil, ""] or
             (key == :lemon and food["weight_basis"] == "juice"),
         true <- category_matches?(key, categories),
         true <- compatible?(key, food["ingredients"], categories),
         true <- compatible?(key, food["market_denomination"], categories) do
      key
    else
      _ -> nil
    end
  end

  defp categories(food) do
    [food["category"], food["market_categories"], food["off_categories"], food["storage"]]
    |> List.flatten()
    |> Enum.filter(&is_binary/1)
    |> Enum.join(" ")
    |> plain()
  end

  defp category_matches?(key, categories) when key in [:lemon, :fennel, :fresh_rosemary],
    do:
      not Regex.match?(
        ~r/\b(?:semi|spezie|essiccat\w*|disidratat\w*|spices|dried|candied|cooked)\b/,
        categories
      )

  defp category_matches?(:dried_rosemary, categories), do: not (categories =~ @fresh_category)
  defp category_matches?(_, _), do: true

  defp kind(name, categories) when name in @rosemary_names do
    cond do
      categories =~ @fresh_category and not String.contains?(categories, "spezie") ->
        :fresh_rosemary

      String.contains?(categories, "spezie") and name != "rosmarino" and
          not (categories =~ @fresh_category) ->
        :dried_rosemary

      true ->
        nil
    end
  end

  defp kind(name, _), do: @by_name[name]

  defp compatible?(_, text, _) when text in [nil, ""], do: true

  defp compatible?(key, text, categories) when is_binary(text) do
    value = plain(text)

    cond do
      key in [:fresh_rosemary, :dried_rosemary] and value == "rosmarino" ->
        true

      key in [:lemon, :fennel] and categories =~ @fresh_category and
          value =~ @produce_metadata ->
        true

      key == :extra_virgin_olive_oil and
          value in [
            "olio di oliva di categoria superiore ottenuto direttamente dalle olive e unicamente mediante procedimenti meccanici",
            "olio d oliva di categoria superiore ottenuto direttamente dalle olive unicamente mediante procedimenti meccanici"
          ] ->
        true

      true ->
        kind(value, categories) == key
    end
  end

  defp compatible?(_, _, _), do: false

  defp plain(text) do
    text
    |> Finder.words()
    |> Enum.join(" ")
    |> String.replace(~r/\A100%\s+|\s+100%\z/, "")
    |> String.replace(~r/\s+(?:bio|biologic[oaie])\z/, "")
  end
end
