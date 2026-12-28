defmodule Dispensa.Vegetables do
  @moduledoc """
  What a product known only as "ortaggi" really is. That generic role has no
  place in any composed plate, so green beans or champignons were never
  proposed.

  The name says which vegetable it is, the ingredients, salt and fat say in
  which state it is sold, and the state decides the role. Anything that is not
  a plain vegetable gets its own role or none. When in doubt the product stays
  generic: a missing vegetable is better than a wrong one.

  Used by `Dispensa.MenuForms` while loading the shipped catalogue. Ids and
  names never change.
  """

  alias Dispensa.FoodIdentity.{Simple, Table}

  # Each vegetable with the words that name it on a pack.
  @vegetables [
    {"friarielli", ~r/friar(?:i)?ell/u},
    {"cime di rapa", ~r/cim(?:e|ette) di rapa/u},
    {"cavolo nero", ~r/cavolo nero/u},
    {"cavolo cappuccio", ~r/cappuccio|cavolo bianco/u},
    {"cavolfiore", ~r/cavolfior/u},
    {"broccoli", ~r/bro(?:c|cc)ol/u},
    {"fagiolini", ~r/fagiolin|fagioli verdi|haricots? verts?|green beans/u},
    {"funghi", ~r/fungh|champign|prataiol|portobello|porcin/u},
    {"spinaci", ~r/spinac/u},
    {"carciofi", ~r/carciof|artichok/u},
    {"carote", ~r/carot/u},
    {"asparagi", ~r/asparag/u},
    {"bieta", ~r/\bbiet(?:a|e|ol)|^erbette da cuocere\b/u},
    {"melanzane", ~r/melanzan/u},
    {"peperoni", ~r/\bpeperon[ei]/u},
    {"zucchine", ~r/zucchin/u},
    {"cicoria", ~r/cicori|catalogna/u},
    {"piselli", ~r/\bpis(?:ell\w*)?\b/u},
    # Only told apart from the others: their presence makes a mix.
    {"patate", ~r/patat/u},
    {"barbabietole", ~r/barbabietol/u},
    {"pastinaca", ~r/pastinac/u},
    {"finocchi", ~r/finocch/u},
    {"zucca", ~r/\bzucca\b/u},
    {"porri", ~r/\bporr[oi]\b/u}
  ]

  @doc "Vegetables named on the label of a prepared dish."
  def named_in?(name) do
    text = String.downcase(name)

    text =~
      ~r/verdure|ortaggi|pomodor|minestrone|cavol|sedano|radicchio|rucola|scarola|indivia|lattuga|cetriol|verza/u or
      Enum.any?(@vegetables, fn {_, pattern} -> Regex.match?(pattern, text) end)
  end

  # Not a vegetable to put on a plate. None of these gets a role.
  @not_a_vegetable [
    # Drinks, fruit blends and baby food.
    ~r/\bace\b|\b(?:succo|frullato|smoothie|centrifug\w*|passion fruit|mango|pesca|arancia)\b|omogeneizzat/u,
    # Pasta, rice and other dishes that only mention their vegetables.
    ~r/gnocch|girasoli|fregola|paella|saikebon|noodle|\brisi\b|\briso\b|\bpasta|couscous|lasagn/u,
    # Shaped, breaded or minced, cold cuts, sauces, mash and porridge.
    ~r/margherite|formine|burge|fritt[eio]\b|gyoza|raviol|buger|polpett|pastell|panat[aei]\b|tempura|panzerott|coccole|tondino|salsi ?amo|\bsalsa\b|\bsauce\b|\bsauve\b|\bpur[eèé]\b|porr?idge|porrige/u
  ]

  # Dishes of their own that a list of vegetables cannot describe.
  @dish ~r/chili|chakchouka|messican|tex mex|marrakech|mediterranea\b/u
  @legumes ~r/\bceci\b|fagioli (?:rossi|di soia|secchi)/u
  @beans ~r/borlott|cannellin|\bceci\b|\bfave\b|edamame/u
  @mix ~r/\b(?:mix|misto|mista|miste|contorno|fantasia|ortolan[ao]|macedonia|verdure)\b/u
  @frozen ~r/\b(?:surgel|congel|frozen)/u
  @cooked ~r/al vapore|vapeur|\bcott[aeio]\b|lessat|arrostit|al forno/u
  @grilled ~r/grigliat|griglia\b|grill/u
  @vinegar ~r/aceto|acetico|vinaigre|vinegar/u
  @water ~r/\b(?:acqua|water|eau)\b/u

  @doc """
  The roles of a product classified as generic vegetables. `n` is its name and
  `t` its ingredients, both lower case. Any other classification is kept.
  """
  def refine([{:cook_veg, _} | _] = generic, f, n, t) do
    case classify(f, n, t, frozen?(f, n, t)) do
      :unsure -> generic
      roles -> roles
    end
  end

  # Everything frozen used to be a mix, peas and spinach too. A mix is still the
  # answer when nothing else is clear, but not for beans or fried food.
  def refine([frozen_vegetable: label] = mix, f, n, t)
      when label in ["verdure miste", "verdure da cuocere"] do
    # The department can be the only evidence of freezing. A more precise
    # identity must not turn these products into fresh or uncooked sides.
    case classify(f, n, t, true) do
      :unsure -> if n =~ @beans or (f["fat"] || 0) > 12, do: [], else: mix
      roles -> roles
    end
  end

  def refine(roles, _, _, _), do: roles

  @doc "Sold in its own liquid: the weight on the label is not what gets eaten."
  def in_water?(f) do
    name = String.downcase(f["name"] || "")
    text = String.downcase(f["ingredients"] || "")
    name =~ "al naturale" or (text =~ @water and text =~ ~r/\b(?:sale|salt|zucchero|sugar)\b/u)
  end

  defp classify(f, n, t, frozen) do
    salt = f["salt"] || 0
    fat = f["fat"] || 0

    cond do
      # Seasoned salt and stock powder.
      salt > 5 ->
        if n =~ ~r/granulare|dado|brodo/u, do: [stock_cube: "brodo vegetale"], else: []

      n =~ ~r/babaganoush|crema di melanzane/u ->
        [savory_spread: "crema di verdure"]

      t =~ ~r/^olive/u and n =~ ~r/oliv/u ->
        [olives: "olive"]

      Enum.any?(@not_a_vegetable, &(n =~ &1)) ->
        []

      n =~ "kimchi" ->
        [kimchi: "kimchi vegano"]

      n =~ ~r/\bpassato\b|vel+u(?:ta|at)ta|velluata|velluta\b/u ->
        soup(n, f["kcal"])

      n =~ "ratatouille" ->
        [vegetable_stew: "ratatouille"]

      # Pickles are a side. Plain onions use the small, cooked portion from
      # the same reference as the rest of the fresh catalogue.
      n =~ ~r/^cipoll/u ->
        cond do
          n =~ ~r/agrodolc|perline|borettan/u and t =~ @vinegar ->
            [pickled: "verdure in conserva"]

          salt <= 0.3 and fat < 3 and Simple.identity(f) == "cipolla" ->
            Table.roles("cipolla")

          true ->
            :unsure
        end

      # Too salty or too oily to be counted as a serving of vegetables, and
      # flour or a tomato base make a recipe of it.
      salt > 2.5 or fat > 12 or t =~ ~r/farina|pangrattato/u or n =~ @dish ->
        :unsure

      not frozen and t =~ ~r/radicchio|indivia|iceberg|lattuga/u and n =~ ~r/insalat|julienne/u ->
        [salad: "insalata"]

      true ->
        vegetable(named(n), n, t, fat, salt, frozen)
    end
  end

  defp soup(n, kcal) do
    cond do
      not is_number(kcal) or kcal >= 160 -> :unsure
      n =~ ~r/passato.*verdur/u -> [ready_soup: "passato di verdure"]
      true -> [ready_soup: "zuppa"]
    end
  end

  defp frozen?(f, n, t) do
    f["storage"] == "frozen" or "en:frozen-foods" in (f["off_categories"] || []) or
      n =~ @frozen or t =~ @frozen or String.downcase(f["sales_name"] || "") =~ @frozen
  end

  # Which vegetable the name speaks of: one, peas with carrots, or a mix.
  defp named(n) do
    found = for {name, words} <- @vegetables, n =~ words, do: name
    # "Broccoli friarielli" are friarielli.
    found = if "friarielli" in found, do: found -- ["broccoli"], else: found

    case Enum.sort(found) do
      [one] -> one
      ["carote", "piselli"] -> "piselli e carote"
      [] -> if n =~ @mix, do: :mix
      _ -> :mix
    end
  end

  defp vegetable(nil, _, _, _, _, _), do: :unsure
  defp vegetable(kind, _, _, _, _, _) when kind in ["patate", "pastinaca", "porri"], do: :unsure

  # A mix needs its list of ingredients, to know what it holds and how.
  defp vegetable(:mix, n, t, fat, salt, frozen) do
    words = n <> " " <> t
    grilled = if words =~ @grilled, do: "verdure miste grigliate", else: "verdure miste"

    cond do
      t == "" or t =~ @legumes or fat > 5 ->
        :unsure

      t =~ @vinegar ->
        [pickled: "verdure in conserva"]

      t =~ ~r/pomodoro|concentrato/u and t =~ ~r/polpa|passata|concentrato/u ->
        :unsure

      frozen ->
        [frozen_vegetable: grilled]

      words =~ @grilled and t =~ ~r/^patate/u ->
        [ready_vegetable: "verdure grigliate con patate"]

      n =~ @cooked or words =~ @grilled or t =~ @water ->
        [ready_vegetable: grilled]

      salt > 0.3 ->
        :unsure

      true ->
        [fresh_vegetable: "verdure miste"]
    end
  end

  defp vegetable(kind, n, t, fat, salt, frozen) do
    words = n <> " " <> t
    wet = in_water?(%{"name" => n, "ingredients" => t})

    cond do
      # A tomato sauce around it, or half-fried to be cooked further.
      t =~ ~r/pomodor/u or words =~ ~r/prefritt|pre-fritt/u ->
        :unsure

      fat >= 3 and not frozen ->
        oiled(kind, words)

      fat >= 3 and kind == "funghi" ->
        [seasoned_mushrooms: "funghi conditi"]

      # Frozen with a little oil: cooked in the pan like the plain one.
      fat >= 3 ->
        frozen(kind, words)

      t =~ @vinegar ->
        [pickled: "verdure in conserva"]

      frozen ->
        frozen(kind, words)

      words =~ @cooked or (words =~ @grilled and fat < 2) ->
        cooked(kind)

      wet ->
        cooked(kind)

      # Salted, with nothing that says how: probably preserved, not sure.
      salt > 0.3 ->
        :unsure

      kind == "cavolo cappuccio" ->
        [raw_vegetable: kind]

      true ->
        [fresh_vegetable: kind]
    end
  end

  defp oiled("funghi", _), do: [seasoned_mushrooms: "funghi trifolati"]

  defp oiled("carciofi", words) do
    if words =~ @grilled,
      do: [artichokes: "carciofi grigliati"],
      else: [seasoned_vegetable: "carciofi"]
  end

  defp oiled(kind, _) when kind in ["melanzane", "zucchine", "peperoni"],
    do: [seasoned_vegetable: kind]

  # The other seasoned vegetables have no family of their own: only the cooked ones.
  defp oiled(kind, words), do: if(words =~ @cooked, do: cooked(kind), else: :unsure)

  defp frozen("spinaci", _), do: [frozen_spinach: "spinaci"]

  defp frozen("funghi", words),
    do: [frozen_mushrooms: if(words =~ "porcin", do: "funghi porcini", else: "funghi")]

  defp frozen(kind, _), do: [frozen_vegetable: kind]

  defp cooked("fagiolini"), do: [green_beans: "fagiolini"]
  # Peas are a legume on the plate, like the other tinned ones.
  defp cooked("piselli"), do: [legume: "piselli"]
  defp cooked(kind), do: [ready_vegetable: kind]
end
