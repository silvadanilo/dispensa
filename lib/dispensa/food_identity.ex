defmodule Dispensa.FoodIdentity do
  @moduledoc """
  A culinary identity is a role and its preparation or flavour. Unlike a
  pairing family it distinguishes, for example, seitan from other strips.
  Unlike a commercial reference it has no barcode, brand, price or macros.

  Exact descriptions of familiar foods supply roles before the wider form
  classifiers run. The same roles drive the recipe, method and serving rules.
  A recognised name never certifies the label or permits a cold preparation.
  """

  alias Dispensa.FoodIdentity.{Simple, Table}

  @forms %{
    tofu: [tofu: "tofu"],
    smoked: [tofu: "tofu affumicato", smoked_tofu: "tofu affumicato"],
    silken: [silken: "tofu vellutato"],
    basil: [herb_tofu: "tofu al basilico"],
    herbs: [herb_tofu: "tofu alle erbe"],
    tempeh: [tempeh: "tempeh"],
    seitan: [strips: "seitan"],
    burger: [patty: "burger vegetale"],
    soy_burger: [patty: "burger vegetale", soy_burger: "burger di soia"],
    fennel: [raw_vegetable: "finocchi"],
    fresh_rosemary: [spice: "rosmarino fresco"],
    dried_rosemary: [spice: "rosmarino essiccato"],
    white_sugar: [syrup: "zucchero"],
    olive_oil: [oil: "olio di oliva"],
    extra_virgin_olive_oil: [oil: "olio extravergine di oliva"]
  }

  @protein ~r/\b(?:tofu|tempeh|seitan|hamburger|burger)\b/iu
  @simple_words for {key, profile} <- Table.profiles(),
                    is_binary(key),
                    profile.form == "fruit",
                    name <- profile.names,
                    do: Regex.escape(hd(String.split(name)))
  @simple Regex.compile!(
            "\\b(?:" <>
              Enum.join(
                Enum.uniq(
                  ~w(finocchio finocchi rosmarino zucchero saccarosio olio limone limoni) ++
                    @simple_words
                ),
                "|"
              ) <>
              ")\\b",
            "iu"
          )
  @pack ~r/[, -]*\(?(?:\d+\s*[x×]\s*)?\d+(?:[.,]\d+)?\s*(?:kg|gr?|ml|cl|l)\)?$/u
  @soy ~r/\b(?:so[yi]a|soy|soybeans?|soja|tofu)\b/u
  @flavoured ~r/\b(?:cacao|cioccolat\w*|vaniglia|dolce|caffe|pomodor\w*|basil\w*|erbe|olive|curry|peperon\w*|marinat\w*)\b/u

  # Strip only a declared brand at the edge and a retail amount. In
  # particular, never search the ingredients of a dish for its identity.
  def name(food) do
    name =
      food["name"]
      |> to_string()
      |> String.downcase()
      |> String.trim()
      |> String.replace(@pack, "")

    brand = food["brand"] |> to_string() |> String.downcase() |> String.trim()

    if brand == "" do
      name
    else
      name
      |> String.replace_prefix(brand <> " ", "")
      |> String.replace_suffix(" " <> brand, "")
      |> String.trim("-")
      |> String.trim()
    end
  end

  def roles(%{"name" => name} = food) when is_binary(name) do
    cond do
      food["unit"] == "g" and name =~ @protein ->
        Map.get(@forms, protein(food))

      name =~ @simple ->
        case Simple.identity(food) do
          :lemon ->
            if food["weight_basis"] == "juice", do: [lemon: "succo di limone fresco"]

          # Nutritional enrichment does not lift a previous manual restriction.
          key when is_binary(key) ->
            if Table.form(key) == "fruit" and food["manual_only"] != true and
                 food["ingredients"] not in [nil, ""] do
              Table.roles(key)
            end

          key ->
            @forms[key]
        end

      true ->
        nil
    end
  end

  def roles(_), do: nil

  @doc "Role of a confirmed single food, on the edible basis of its shared profile."
  def simple_role("orzo perlato"), do: {:slow_grain, "orzo perlato"}
  def simple_role("albicocche secche"), do: {:dried_fruit, "albicocche secche"}
  def simple_role("fagioli secchi"), do: {:dry_beans, "fagioli secchi"}

  def simple_role(key) do
    case @forms[key] || Table.roles(key) do
      [role | _] ->
        role

      nil ->
        case Table.form(key) do
          "nut" -> {:nuts, "frutta a guscio"}
          "herb" -> {:spice, key}
          "spice" -> {:spice, key}
          _ -> nil
        end
    end
  end

  defp protein(f) do
    n =
      f
      |> name()
      |> String.replace(~r/\b(?:bio|biologico|organic|vegan[oa]?)\b/u, "")
      |> String.replace(~r/[\s-]+/u, " ")
      |> String.trim()

    t = String.downcase(f["ingredients"] || "") |> String.replace("_", " ")

    cond do
      n <> " " <> t =~
          ~r/\b(?:surgelat\w*|congelat\w*|disidratat\w*|polvere|preparato|liofilizzat\w*)\b/u ->
        nil

      n =~ ~r/\btofu\b/ and t =~ ~r/\b(?:cacao|cioccolat\w*|vaniglia|caffe|dessert)\b/u ->
        nil

      n =~ ~r/^(?:silken tofu|tofu (?:vellutato|silken|setoso|morbido))$/u and t =~ @soy and
          not (t =~ @flavoured) ->
        :silken

      n =~ ~r/^(?:smoked tofu|tofu (?:affumicato|smoked|fum[eèé]))$/u and t =~ @soy ->
        :smoked

      n =~
        ~r/^(?:(?:natural|plain|firm) tofu|tofu(?: al naturale| naturale| bianco| classico| classic| plain| compatto| firm| di soia)?)$/u and
        t =~ @soy and not (t =~ @flavoured) and not (t =~ ~r/affumicat|smoked|vellutat|silken/) ->
        :tofu

      n =~ ~r/^tofu (?:al basilico|basil)$/u and t =~ @soy and t =~ ~r/basil/ ->
        :basil

      n == "tofu alle erbe" and t =~ @soy and t =~ ~r/erbe/ ->
        :herbs

      n =~
        ~r/^tempeh(?: di (?:soia|ceci|lenticchie|piselli|fagioli))?(?: al naturale| naturale| classico| affumicato)?$/u and
        t =~ ~r/\b(?:soia|soja|soy|ceci|lenticchie|piselli|fagioli|tempeh)\b/u and
          not (t =~ @flavoured) ->
        :tempeh

      n =~
        ~r/^seitan(?: al naturale| naturale| classico| rustico| affumicato| fum[eèé]| alla piastra)?$/u and
          t =~ ~r/\b(?:seitan|frumento|glutine|grano|wheat)\b/u ->
        :seitan

      n =~
        ~r/^(?:hamburger|burger)(?: vegetal[ei])?(?: (?:di |a base di )?(?:soia|ceci|lenticchie|piselli|fagioli|tofu|seitan|verdure))?$/u and
          t =~ ~r/\b(?:soia|ceci|lenticchie|piselli|fagioli|tofu|seitan|verdure|glutine)\b/u ->
        if n =~ ~r/\bsoia$/u and t =~ ~r/\bsoia\b/u, do: :soy_burger, else: :burger

      true ->
        nil
    end
  end

  @doc "Role and variant, without the commercial pack or measurement basis."
  def key(nil, _, _), do: nil
  def key(role, label, food), do: {role, flavour(role, label, food)}

  defp flavour(role, label, food)
       when role in [:tofu, :ready_tofu, :herb_tofu, :smoked_tofu, :silken] do
    name = name(food)

    cond do
      role == :silken or name =~ ~r/vellutat|silken|setoso|morbido/u ->
        :silken

      role == :smoked_tofu or name =~ ~r/affumicat|smoked|fum[eèé]/u or label =~ "affumicat" ->
        :smoked

      name =~ "basil" ->
        :basil

      name =~ "erbe" ->
        :herbs

      name =~ ~r/marinat|speziat|piastra|olive|pepe|ross[oia]|curry|pomodor/u ->
        name

      true ->
        label
    end
  end

  defp flavour(role, label, food) when role in [:tempeh, :strips, :patty] do
    n = name(food)

    cond do
      role == :strips and n =~ ~r/^(?:bio )?seitan\b/u -> {:seitan, seasoning(n)}
      role == :tempeh -> {base(n, food), seasoning(n)}
      role == :patty and label =~ "burger" -> {:burger, base(n, food)}
      true -> label
    end
  end

  defp flavour(role, label, food) when role in [:oil, :spice, :syrup] do
    Simple.identity(food) || label
  end

  defp flavour(role, label, food) when role in [:hummus, :legume, :pulse, :falafel],
    do: flavour_name(role, label, name(food))

  defp flavour(_, label, _), do: label

  defp base(name, food) do
    case Regex.run(
           ~r/\b(ceci|lenticchie|piselli|fagioli|tofu|seitan|soia|verdure)\b/u,
           name <> " " <> String.downcase(food["ingredients"] || "")
         ) do
      [_, base] -> base
      _ -> nil
    end
  end

  defp seasoning(name) do
    cond do
      name =~ ~r/affumicat|smoked|fum[eèé]/u -> :smoked
      name =~ ~r/marinat|speziat|piastra|grigliat|pepe|gusto|curry|pomodor/u -> name
      true -> :plain
    end
  end

  defp flavour_name(:hummus, label, name) do
    cond do
      name =~ ~r/guacamole|avocado/u ->
        :avocado

      name =~ ~r/barbabiet|rapa rossa/u ->
        :beet

      name =~ ~r/piccante|peperoncino/u ->
        :hot

      name =~ ~r/^hummus(?: cremoso)?(?: classico| di ceci)?(?: bio| gourmet| senza glutine)*$/u ->
        :classic

      true ->
        {label, name}
    end
  end

  defp flavour_name(role, label, name) when role in [:legume, :pulse] do
    if name =~ ~r/olio|condit|aromat|sugo|pomodor/u, do: {label, name}, else: label
  end

  defp flavour_name(:falafel, label, name) do
    cond do
      name =~ ~r/spinac|spinat/u -> :spinach
      name =~ ~r/lenticch|lentil/u -> :lentils
      name =~ ~r/barbabiet|beetroot/u -> :beet
      true -> label
    end
  end
end
