defmodule Dispensa.Invention.Checks do
  @moduledoc """
  What a dish of the model has to respect before anyone sees it. `problem/3` gives
  the first reason to drop it, or nil:

  * `:time`: longer than the person has, or too short for its own cooking;
  * `:amount`: a quantity that nobody would eat, or that breaks a whole piece;
  * `:missing`: the steps use a food that is not among the ingredients.

  Nothing is repaired, and nothing is asked again: a second request costs money.
  A good dish dropped by mistake was paid for as well, so each rule stays on the
  safe side: a doubtful case passes.
  """
  alias Dispensa.{Bands, Barcode, Breakfasts, Finder, Plates, Portions, Product}
  alias Dispensa.Discovery.Screen

  # Without a known role there is no usual serving to compare with.
  @most 1500

  @doc """
  `dish` has `"name"`, `"style"`, `"items"`, `"seasoning"`, `"steps"` and
  `"minutes"`, `offered` holds the products of the request, `limit` the minutes of
  the person or nil.
  """
  def problem(dish, offered, limit) do
    foods = Map.take(offered, Map.keys(dish["items"]))

    cond do
      is_integer(limit) and dish["minutes"] > limit -> :time
      not Enum.all?(foods, fn {_, food} -> cooked?(food, dish) end) -> :time
      written_minutes(dish["steps"]) > dish["minutes"] -> :time
      not Enum.all?(dish["items"], fn {id, qty} -> amount?(foods[id], qty) end) -> :amount
      unlisted(dish, offered) != nil -> :missing
      true -> nil
    end
  end

  # A breakfast with soy yogurt says «versa lo yogurt»: nothing else can be meant
  # when the only products of the list are vegan ones.
  @own [
    {~w(yogurt coffee_yogurt)a, ~r/\byogh?urt\b/iu},
    {~w(drink choc_drink)a,
     ~r/(?<!al )\blatte\b(?! (?:di (?:mucca|capra|pecora)|vaccino|intero|scremato|parzialmente|in polvere|condensato))/iu},
    {~w(cooking_cream)a, ~r/\bpanna\b/iu}
  ]

  @doc "Whether a text of the model names an animal food that these products do not explain."
  def animal?(text, foods) do
    roles = for {_, food} <- foods, uniq: true, do: Bands.info(food).role

    @own
    |> Enum.filter(fn {own, _} -> Enum.any?(own, &(&1 in roles)) end)
    |> Enum.reduce(text, fn {_, words}, text -> String.replace(text, words, "vegetale") end)
    |> Barcode.blocked?()
  end

  # ------------------------------------------------------------------- time

  @sentence ~r/[.;](?:\s|$)/u

  # Raw or half cooked food that the usual cut cannot explain: half of its time
  # is not enough for any cook. Diced, these are faster than the others.
  @slow 20
  @diced %{potatoes: 15, oven_potatoes: 15, chickpea_flour: 8}
  # A pepper is also a raw stick, and a spoon of flour thickens a sauce: the time
  # of these counts only when a step boils or bakes them.
  @any_way ~w(fresh_vegetable frozen_vegetable pan_bread)a
  @long ~r/\b(?:forno|inforn|less|boll|arrost|stuf|brasa)/

  defp cooked?(food, dish) do
    info = Bands.info(food)
    needed = cooking_time(food)

    cond do
      info.role == :raw_chestnuts ->
        dish["style"] != "da assemblare" and dish["minutes"] >= needed and
          Enum.any?(dish["steps"], &Regex.match?(~r/less|boll/iu, &1))

      info.role == :taco_shell ->
        dish["style"] != "da assemblare" and dish["minutes"] >= needed and
          Enum.any?(dish["steps"], &Regex.match?(~r/forno/iu, &1))

      Screen.requires_cooking?(food) ->
        dish["style"] != "da assemblare" and dish["minutes"] >= needed

      needed < @slow or (info.role in @any_way and not long?(info, dish["steps"])) ->
        true

      true ->
        dish["minutes"] >= Map.get(@diced, info.role, div(needed, 2))
    end
  end

  defp long?(info, steps) do
    name = info.label |> Finder.words() |> List.first()

    Enum.any?(steps, fn step ->
      step
      |> Finder.plain()
      |> String.split(@sentence)
      |> Enum.any?(&(&1 =~ @long and Finder.has?(&1, name)))
    end)
  end

  @doc "The usual minutes of a product, from the fridge to the table."
  def cooking_time(food) do
    info = Bands.info(food)

    cond do
      info.role == :mini_cake -> 10
      info.role == :raw_chestnuts -> 35
      info.role == :taco_shell -> 15
      Plates.role?(info.role) -> Plates.minutes(food, info)
      true -> 0
    end
  end

  # «10-12 minuti» counts as 10, «1/2 ora» as 30. How long something keeps is not
  # time to cook, and neither is a wait that the person can skip.
  @time ~r/(?<![\d.,\/])(\d+(?:[.,]\d+)?)(?:\s*(-|–|o|a|\/)\s*(\d+))?\s*(minut[oi]\b|min\b|or[ae]\b)/u
  @night ~r/\b(tutta la notte|una notte|la sera prima|dalla sera)\b/u
  @keeping ~r/\b(entro|conserv\w*|si mantien\w*|dura|durano|meno di|fino a|massimo|consum\w*)\b/u
  @skip ~S"\b(?:puoi|volendo|facoltativ\w*|meglio se|se (?:hai (?:più )?tempo|vuoi|puoi|preferisci|ti (?:va|piace)))\b"
  # «Se hai tempo, lascia in frigo 1 ora», «lascia in frigo 1 ora, se vuoi»: from
  # there on in the first case, all of it in the second.
  @optional ~r/#{@skip}.*$/su
  @at_will ~r/^.*#{@skip}(?: (?:un|una|il|la|più|che)\b[^,;:]*)?\W*$/su
  defp written_minutes(steps) do
    for step <- steps,
        sentence <- String.split(String.downcase(step), @sentence),
        not (sentence =~ @keeping or sentence =~ @at_will) do
      sentence
      |> String.replace(@optional, "")
      |> String.split(~r/\boppure\b/u)
      |> Enum.map(&longest/1)
      |> Enum.reject(&(&1 == 0))
      |> Enum.min(fn -> 0 end)
    end
    |> Enum.max(fn -> 0 end)
  end

  defp longest(text) do
    night = if text =~ @night, do: 8 * 60, else: 0
    times = for found <- Regex.scan(@time, text, capture: :all_but_first), do: minutes(found)
    Enum.max([night | times])
  end

  defp minutes([n, sep, m, unit]) do
    n = Product.number(n, 0, 10_000) || 0

    cond do
      String.starts_with?(unit, "min") -> n
      sep == "/" and n < String.to_integer(m) -> 60 * n / String.to_integer(m)
      true -> 60 * n
    end
  end

  # ---------------------------------------------------------------- amounts

  # The combined quantity counts, even when the answer names a product twice.
  # These limits are for proposed dishes: a diary entry is always editable.
  defp amount?(food, qty) do
    qty > 0 and
      case portion(food) do
        %{massimo: max} -> qty <= max
        %{dosi: sizes} -> qty in sizes
        nil -> qty <= most(food)
      end
  end

  @doc "The servings that the model has to respect, as they are sent to it, or nil."
  def portion(food) do
    info = Bands.info(food)

    cond do
      food["roles"] == [["candy", "caramelle senza zucchero"]] ->
        %{massimo: 8}

      info.role == :saffron ->
        %{massimo: 0.1}

      info.role == :hot_relish ->
        %{massimo: 8}

      info.role in [:oil_preserve, :drained_preserve] ->
        %{massimo: 50}

      info.role == :sweetener_blend ->
        %{massimo: 5}

      info.role == :crispy_onion ->
        %{massimo: 15}

      info.role == :citrus_pulp ->
        %{massimo: 20}

      info.role == :taco_shell and is_number(info.piece) ->
        %{dosi: Enum.map(2..6, &round(&1 * info.piece))}

      cap = Plates.salt_cap(food) ->
        %{massimo: cap}

      info.role == :mini_cake ->
        %{dosi: [food["serving_g"]]}

      info.role in [:gazpacho, :grated] or Portions.fixed_serving?(food) ->
        %{dosi: Plates.sizes(food, info)}

      true ->
        nil
    end
  end

  # More than anyone would put on one plate. The model does not read it: it is
  # far above the usual serving, and never below a fresh pack to finish.
  @more %{silken: 400, maple: 45, cocoa: 25, avocado: 200, flakes: 120, porridge_mix: 120}

  @doc "The most of a product that makes sense in one dish."
  def most(food) do
    info = Bands.info(food)
    usual = max(Plates.most(info.role) || 0, Breakfasts.most(info.role) || 0)

    limit =
      cond do
        most = @more[info.role] -> most
        usual == 0 -> @most
        usual <= 40 -> 3 * usual
        info.band == "B" -> 1.7 * usual
        info.band == "U" -> 1.5 * usual
        true -> 2 * usual
      end

    fresh? = info.perishable or info.band in ["U", "V"]
    max(limit, (fresh? && Portions.whole_pack(food)) || 0)
  end

  # ------------------------------------------------------------ ingredients

  # Foods with a plain name: what the steps can call them, and the words of the
  # products that explain it. Generic words, such as «crema», «salsa»,
  # «insalata», «verdure» or «pasta», say how a dish is made: they are not here.
  @foods [
    {"ceci", ~r/\bceci\b/, ~r/\b(ceci|cece|hummus|falafel|chickpea)/},
    {"fagioli", ~r/\b(fagioli|cannellini|borlotti)\b/, ~r/fagiol|cannellin|borlott|edamame/},
    {"lenticchie", ~r/\blenticchie\b/, ~r/lenticch|lentil/},
    {"piselli", ~r/\bpiselli\b/, ~r/pisell/},
    {"edamame", ~r/\bedamame\b/, ~r/edamame|soia/},
    {"lupini", ~r/\blupini\b/, ~r/lupin/},
    {"tofu", ~r/\btofu\b/, ~r/tofu/},
    {"tempeh", ~r/\btempeh\b/, ~r/tempeh/},
    {"seitan", ~r/\bseitan\b/, ~r/seitan|glutine/},
    {"falafel", ~r/\bfalafel\b/, ~r/falafel/},
    {"hummus", ~r/\bhummus\b/, ~r/hummus|ceci/},
    {"tahina", ~r/\btahin[ai]?\b/, ~r/tahin|sesamo/},
    {"avocado", ~r/\b(avocado|guacamole)\b/, ~r/avocado|guacamole/},
    {"pane", ~r/\bpane\b/,
     ~r/\bpan[ei]|panin|panc|pinsa|focacc|piad|pita|bread|toast|tost|bun|ciabatt|bruschett|crost|frisell|baguette|carasau|fette|burger|gallett/},
    {"pasta", ~r/\b(sedanini|fusilli|penne|spaghetti|rigatoni|tortiglioni|farfalle)\b/,
     ~r/pasta|sedan|fusill|penne|spaghett|rigaton|tortiglion|farfall|semola/},
    {"gnocchi", ~r/\bgnocchi\b/, ~r/gnocc/},
    {"piadina", ~r/\bpiadin[ae]\b/, ~r/piad|wrap|tortill|sfogli/},
    {"cotolette", ~r/\bcotolett[ae]\b/, ~r/cotolett|impanat|schnitzel|nugget|filett/},
    {"ratatouille", ~r/\bratatouille\b/, ~r/ratatouille|caponata|peperonat|verdur/},
    {"riso", ~r/\briso\b/, ~r/\bris[oi]|rice|basmati|carnaroli/},
    {"quinoa", ~r/\bquinoa\b/, ~r/quinoa/},
    {"cous cous", ~r/\bcous ?cous\b/, ~r/cous ?cous/},
    {"patate", ~r/\bpatate\b/, ~r/patat|gnocc|pure|chips/},
    {"mais", ~r/\bmais\b/, ~r/\bmais|corn|polenta|nacho|tortill/},
    {"pomodori", ~r/\b(pomodori|pomodorini)\b/, ~r/pomodor|datterin|cilieg/},
    {"zucchine", ~r/\bzucchin[ae]\b/, ~r/zucchin|ratatouille|verdur/},
    {"melanzane", ~r/\bmelanzan[ae]\b/, ~r/melanzan|ratatouille|caponata|verdur/},
    {"peperoni", ~r/\bpeperon[ei]\b/, ~r/peperon|ratatouille|caponata|verdur/},
    {"carote", ~r/\bcarot[ae]\b/, ~r/carot|verdur/},
    {"spinaci", ~r/\bspinac[ei]\b/, ~r/spinac|verdur|foglie/},
    {"broccoli", ~r/\bbroccol[io]\b/, ~r/broccol|verdur/},
    {"funghi", ~r/\bfunghi\b/, ~r/fung|porcin|champignon/},
    {"carciofi", ~r/\bcarciofi\b/, ~r/carciof/},
    {"zucca", ~r/\bzucca\b/, ~r/zucc/},
    {"olive", ~r/\bolive\b/, ~r/oliv/},
    {"maionese", ~r/\bmaionese\b/, ~r/maionese|mayo|veganese/},
    {"pesto", ~r/\bpesto\b/, ~r/pesto/},
    {"salsa di soia", ~r/\bsalsa di soia\b/, ~r/soia|tamari|shoyu/},
    {"yogurt", ~r/\byogh?urt\b/, ~r/yogh?urt|fermentat|gurt|skyr|greco/},
    {"avena", ~r/\bavena\b/, ~r/aven|oat|porridge|muesli|granola|cruesli/},
    {"banana", ~r/\bbanan[ae]\b/, ~r/banan/},
    {"mela", ~r/\bmel[ae]\b/, ~r/\bmel[ae]|frutta/},
    {"pera", ~r/\bpere\b/, ~r/\bper[ae]\b|frutta/},
    {"kiwi", ~r/\bkiwi\b/, ~r/kiwi/},
    {"fragole", ~r/\bfragol[ae]\b/, ~r/fragol|frutti|bosco/},
    {"mirtilli", ~r/\bmirtilli\b/, ~r/mirtill|frutti|bosco/},
    {"lamponi", ~r/\blamponi\b/, ~r/lampon|frutti|bosco/},
    {"datteri", ~r/\bdatteri\b/, ~r/datter/},
    {"noci", ~r/\bnoci\b/, ~r/\bnoc[ie]\b|frutta secca/},
    {"nocciole", ~r/\bnocciole\b/, ~r/nocciol|gianduia/},
    {"mandorle", ~r/\bmandorle\b/, ~r/mandorl|almond/},
    {"pistacchi", ~r/\bpistacchi\b/, ~r/pistacch/},
    {"arachidi", ~r/\barachidi\b/, ~r/arachid|peanut|noccioline/},
    {"cacao", ~r/\bcacao\b/, ~r/caca|cioccolat|fondente|choco/},
    {"cioccolato", ~r/\bcioccolato\b/, ~r/caca|cioccolat|fondente|choco/},
    {"cocco", ~r/\bcocco\b/, ~r/\bcocc?o/},
    {"marmellata", ~r/\b(marmellata|confettura)\b/, ~r/marmellat|confettur|composta|frutta/}
  ]
  # They have a weight in the energy of the dish, and a cook adds them without
  # thinking. Counted here even when no product of the list has that name.
  @implicit [
    {"olio", ~r/\bolio\b/, ~r/\boli[oi]\b/},
    {"zucchero", ~r/\bzucchero\b/, ~r/zuccher|sciropp/},
    {"farina", ~r/\bfarina\b/, ~r/farin|aven|preparat/},
    {"sciroppo", ~r/\bsciroppo\b/, ~r/scirop|acero|agave/}
  ]
  # «Senza olio», «al posto del pane», «se hai delle noci», «l’olio delle patate».
  @unless ~r/\b(senza|niente|non|al posto|invece|come|tipo|sapore|gusto|profumo|oppure|se (hai|vuoi|ti)|scorza|succo|aceto)\b[^,;:]{0,28}$/
  @its_own ~r/^\s*(del|dell|della|delle|dei|degli|di (conservazione|vegetazione))\b/

  @doc "The first food that the steps use and the ingredients do not have, or nil."
  def unlisted(dish, offered) do
    {used, others} = Map.split(offered, Map.keys(dish["items"]))
    known = Enum.map_join(used, " ", fn {_, food} -> words(food, true) end)
    seasoning = Finder.plain(Enum.join(dish["seasoning"], " , "))
    steps = Enum.map(dish["steps"], &Finder.plain/1)

    implicit(steps, seasoning, used) || listed(steps, seasoning <> " " <> known, others)
  end

  # What a jar is preserved in does not come from the bottle.
  defp implicit(steps, seasoning, used) do
    names = Enum.map_join(used, " ", fn {_, food} -> words(food, false) end)

    Enum.find_value(@implicit, fn {name, said, same} ->
      if not (names =~ same) and (seasoning =~ said or Enum.any?(steps, &used?(&1, said))),
        do: name
    end)
  end

  defp listed(steps, known, others) do
    missing =
      for {name, said, same} <- @foods,
          not (known =~ same),
          Enum.any?(steps, &used?(&1, said)),
          do: {name, said}

    if missing != [] do
      Enum.find_value(missing, fn {name, said} ->
        if Enum.any?(others, fn {_, food} -> words(food, false) =~ said end), do: name
      end)
    end
  end

  defp used?(step, said) do
    said
    |> Regex.scan(step, return: :index)
    |> Enum.any?(fn [{at, size} | _] ->
      before = binary_part(step, 0, at)
      rest = binary_part(step, at + size, byte_size(step) - at - size)
      not (last_sentence(before) =~ @unless) and not (rest =~ @its_own)
    end)
  end

  defp last_sentence(text), do: text |> String.split(~r/[.;:]\s/) |> List.last()

  # What a product can be called. Its ingredients explain a word of the steps:
  # the carrots of a soup are in the soup.
  defp words(food, ingredients?) do
    info = Bands.info(food)

    Finder.plain(
      "#{food["name"]} #{info.label} #{info.family} #{if ingredients?, do: food["ingredients"]}"
    )
  end
end
