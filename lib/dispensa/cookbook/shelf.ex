defmodule Dispensa.Cookbook.Shelf do
  @moduledoc """
  The products that can stand for an ingredient of a real recipe.

  A record of the cookbook names families of foods, as `Dispensa.Bands` calls them.
  A family is broad: carrots are raw, steamed or dressed, seeds are chia or pumpkin.
  Here an ingredient becomes a need, `{form, kind}`, and only plain products fill
  it: the vegetable raw or frozen, the yogurt without fruit, the tofu without
  herbs. `kind` comes from the title, when it says which seeds or which grain.
  """
  alias Dispensa.{Bands, Corpus, Finder, Kitchen, Planner}

  @generics Corpus.generics()
  @raw ~w(fresh_vegetable raw_vegetable vegetable frozen_vegetable)a
  @drink ~w(drink)a

  # The roles that are the plain food, the best one to buy first. A family that is
  # not here has only plain roles.
  @roles %{
    "broccoli" => @raw,
    "carote" => @raw,
    "cavolfiore" => @raw,
    "peperoni" => @raw,
    "melanzane" => @raw,
    "zucca" => @raw,
    "zucchine" => @raw,
    "spinaci" => [:frozen_spinach | @raw],
    "funghi" => ~w(fresh_vegetable vegetable frozen_mushrooms frozen_vegetable)a,
    "bieta" => @raw,
    "fagiolini" => @raw ++ [:green_beans],
    # Hardly anybody cleans them at home, and the plain ones are only cooked.
    "carciofi" => @raw ++ [:ready_vegetable],
    "barbabietole" => @raw ++ [:ready_vegetable],
    "piselli" => ~w(legume frozen_vegetable fresh_vegetable vegetable dry_split_pulses)a,
    "ceci" => ~w(legume pulse dry_beans)a,
    "fagioli" => ~w(legume pulse dry_beans)a,
    "fagioli neri" => ~w(legume pulse dry_beans)a,
    "lenticchie" => ~w(legume pulse split_lentils dry_lentils)a,
    "patate" => ~w(potatoes)a,
    "pasta" => ~w(pasta small_pasta fresh_pasta)a,
    "pasta di legumi" => ~w(pasta)a,
    "riso" => ~w(rice slow_grain)a,
    "cereali" => ~w(dry_grain slow_grain buckwheat grain farro)a,
    "sugo" => ~w(sauce)a,
    "tofu" => ~w(tofu)a,
    "tofu affumicato" => ~w(smoked_tofu tofu)a,
    "farina di ceci" => ~w(chickpea_flour flour)a,
    "crema di arachidi" => ~w(peanut)a,
    "frutta secca" => ~w(nuts)a,
    "hummus" => ~w(hummus)a,
    "verdure miste" => @raw,
    "albicocche" => [:fruit],
    "succo di arancia" => ~w(orange_juice fruit_juice)a
  }

  # Lentil pasta is pasta, sliced meat of plants goes by two names, and one fruit of the wood stands for the others.
  @also %{
    "pasta" => ["pasta di legumi"],
    "frutti di bosco" => ["mirtilli", "lamponi freschi"],
    "lamponi freschi" => ["frutti di bosco"],
    "affettato vegetale" => ["affettato"],
    "zucca" => ["zucca da cuocere"]
  }

  # Sheets of lasagne are not pasta to the menus, only to a recipe that names them.
  @kind_families %{"lasagne" => ["sfoglia secca", "sfoglia fresca"]}

  # What the title says of a broad family: words of the title, words of the product,
  # name in Italian. The first list has to match, the second one is a preference.
  @kinds %{
    "cereali" => [
      {~r/quinoa/, ~r/quinoa/, "quinoa"},
      {~r/bul?gh?ur/, ~r/bulgur/, "bulgur"},
      {~r/farro|spelt/, ~r/farro/, "farro"},
      {~r/\borzo\b|barley/, ~r/\borzo\b/, "orzo"},
      {~r/miglio|millet/, ~r/miglio/, "miglio"},
      {~r/amarant/, ~r/amarant/, "amaranto"},
      {~r/saracen|buckwheat/, ~r/saracen/, "grano saraceno"}
    ],
    "semi" => [
      {~r/\bchia\b/, ~r/\bchia\b/, "semi di chia"},
      {~r/\blino\b|\bflax/, ~r/\blino\b/, "semi di lino"},
      {~r/canapa|\bhemp\b/, ~r/canapa/, "semi di canapa"},
      {~r/sesam/, ~r/sesamo/, "sesamo"},
      {~r/girasole|sunflower/, ~r/girasole/, "semi di girasole"},
      {~r/semi di zucca|pumpkin seed|pepita/, ~r/zucca/, "semi di zucca"}
    ],
    "pasta" => [{~r/lasagn/, ~r/lasagn(?!ett)|sfogli/, "lasagne"}],
    "straccetti" => [{~r/seitan/, ~r/seitan/, "seitan"}],
    "lamponi freschi" => [{~r//, ~r/lampon/, "lamponi"}]
  }
  @rather [
    {~r/integral|whole ?wheat|brown rice/, ~r/integral/},
    {~r/risott/, ~r/arborio|carnaroli|vialone|risott|\broma\b/},
    {~r/basmati|biryani|pilaf|curry/, ~r/basmati/},
    {~r/cannellini|white bean|fagioli bianchi/, ~r/cannellini/},
    {~r/borlott/, ~r/borlott/},
    {~r/kidney|chili|fagioli rossi/, ~r/rossi|kidney/},
    {~r/\bnoci\b|walnut/, ~r/\bnoci\b/},
    {~r/mandorl|almond/, ~r/mandorl/},
    {~r/nocciol|hazelnut/, ~r/nocciol/},
    {~r/pistacch|pistachio/, ~r/pistacch/},
    {~r/arachid|peanut/, ~r/arachid/},
    {~r/spaghett/, ~r/spaghett/},
    {~r/\bpenne\b/, ~r/\bpenne\b/},
    {~r/fusilli/, ~r/fusilli/},
    {~r/rigatoni/, ~r/rigatoni/},
    {~r/orecchiett/, ~r/orecchiett/}
  ]

  # These words are of a plain product too.
  @harmless ~r/\b(al vapore|al naturale|in scatola|con calcio|con vitamine|con nocciolo|con buccia|con sale marino|(?:a|con) ridotto (?:contenuto|tenore) di \w+|all acqua|con olio(?: extravergine)?(?: di \w+)?|d oliva|sott olio|a (?:cubetti|dadini|fette|rondelle|pezzi))\b/
  # These are of a food already dressed, cooked for the table or made of others.
  @dressed ~r/\b(a[ild]?|alla|allo|all|agli|ai|alle|con|e|gusto|mix\w*|mist[oaie]|snack|piccant\w*|grigliat\w*|griglia|fritt\w*|prefritt\w*|arrost\w*|condit\w*|marinat\w*|trifolat\w*|ripien\w*|aromatizzat\w*|speziat\w*|salat[aei]|tostat[oaie] salat\w*|caramellat\w*|glassat\w*|zuccherat\w*|insalata per|contorn\w*|burger|crocchett\w*|tuttifritti|tamarindo|lime|yuzu|aglio)\b/
  # A drink, a yogurt or a cream with a flavour is another food.
  @flavoured ~r/cacao|ciocc|choc|vanigl|vanill|fragol|mirtill|pesca|cocco|banana|mango|ciliegi|limon|caff|frutt|lampon|albicocc|\bpera\b|biscott|croccant|proteic|protein|caramel|matcha|curcuma|coco|peach|strawb|\bcups\b/
  @no_flavours ~w(drink yogurt cooking_cream peanut nut_spread tahini)a

  # Foods that a family or a name puts beside others.
  @never %{
    "straccetti" => ~r/salsicc|sausage|frankfurt|parky|peperoni|seaweed|tofu|sughi/,
    "farina" =>
      ~r/avena|\briso\b|saracen|farro|quinoa|miglio|amarant|lenticch|piselli|\bsoia\b|\bfave\b|lupin|canapa|\bteff\b|sorgo|manioca|legumi|segale|granoturco|fioretto|senza glutine/,
    "tofu" => ~r/oliv|saor|pomodor|basilic|curry|erbe|affumicat|fum[eè]|smoked|vellutat/,
    "maionese" => ~r/lemon|garlic|curcuma|yuzu|lime|chili|wasabi/,
    "lievito" => ~r/smoked|rosemary|birra/,
    "fagioli" => ~r/ceci|soia|\bneri\b|lenticchi|piselli|edamame|zuppa/,
    "riso" => ~r/soffiat|latte|venere e/,
    "cereali" => ~r/basmati|\briso\b|soffiat|fiocchi|muesli|crusca|semola/,
    "sugo" =>
      ~r/basilico|arrabbiat|ragu|olive|funghi|verdur|pizz|concentrat|aromat|cipoll|soffritt/,
    "farina di ceci" => ~r/pastella|preparat/,
    "frutta secca" => ~r/cocco|castagn|farina|granella di cacao|semi/,
    "semi" =>
      ~r/farina|olio|finocch|sciacciatin|sfoglie|snack|snak|croccantin|crema|bar\b|apple|cereal/,
    "pane" => ~r/grattugiat|dolce|latte|uvett|ciocc|hamburger|tramezzin/,
    "insalata" => ~r/\bcon\b|russa|pasta|riso/,
    "cioccolato fondente" =>
      ~r/noccio|mandorl|arancia|menta|cocco|lampon|sale|ripien|cialde|praline|caff|limon|zenzero|latte/,
    "olio" => ~r/tartuf|peperoncin|spray|limon|aglio|basilic|sesamo|coco/,
    "purea di mela" => ~r/pesca|pera|banana|fragol|mirtill|mango/,
    "salsa di soia" => ~r/teriyaki|sushi|dolce|sucree/,
    "hummus" => ~r/chips|tris|barbabiet|peperon|piccant/,
    "confettura" => ~r/peperon|cipoll|senza frutta/,
    "granola" => ~r/ciocc|choc|schoko|cocoa|cacao/
  }

  # Names for the page, where the family is not what a person would say.
  @spoken %{
    "soia fermentata bianca" => "yogurt bianco di soia",
    "sugo" => "passata o polpa di pomodoro",
    "pomodorini" => "pomodori",
    "lievito" => "lievito alimentare",
    "cereali" => "cereali in chicchi",
    "insalata" => "insalata",
    "olio" => "olio extravergine di oliva",
    "piadina" => "piadine",
    "pane" => "pane",
    "avena" => "fiocchi d’avena",
    "limone" => "succo di limone",
    "bevanda di soia fermentata" => "yogurt di soia",
    "lamponi freschi" => "lamponi",
    "generico:yogurt vegetale" => "yogurt vegetale bianco",
    "generico:crema di frutta secca" => "crema di frutta secca"
  }

  @doc "What a recipe asks for with one of its `forms`: `{form, kind}`."
  def need(form, title) do
    title = Finder.plain(title)

    kind =
      Enum.find_value(@kinds[form] || [], fn {asked, _, name} ->
        if Regex.match?(asked, title), do: name
      end)

    {form, kind}
  end

  @doc "The name of an ingredient on the page, in Italian."
  def name({_, kind}) when is_binary(kind), do: kind

  def name({form, _}) do
    @spoken[form] ||
      form
      |> String.split("|")
      |> Enum.map_join(" o ", &(@spoken[&1] || String.replace_prefix(&1, "generico:", "")))
      |> String.replace(" o bevanda di ", " o di ")
  end

  @doc "The families that can fill an ingredient, the one written first."
  def families(form) do
    form
    |> String.split("|")
    |> Enum.flat_map(&(@generics[&1] || [&1 | @also[&1] || []]))
    |> Enum.uniq()
  end

  # On a salad or a soup nobody expects chia or flax, unless the title says so.
  @doc "How well a product suits the title of a recipe among the plain ones: 0 or 1."
  def rather(title, food) do
    name = said(food)

    case Enum.filter(@rather, fn {asked, _} -> Regex.match?(asked, title) end) do
      [] -> if(name =~ ~r/\b(chia|lino)\b/, do: 1, else: 0)
      asked -> if Enum.any?(asked, fn {_, words} -> Regex.match?(words, name) end), do: 0, else: 1
    end
  end

  @doc """
  The products of each need, by id, with `extra` for what a kitchen adds to the
  shared catalogue. `needs` are all those of the cookbook.
  """
  def index(foods, needs) do
    {base, table} = Kitchen.catalog_index({__MODULE__, :erlang.phash2(needs)}, &group(&1, needs))

    if foods === base do
      table
    else
      changed = for {id, food} <- foods, base[id] !== food, into: %{}, do: {id, food}
      gone = Map.keys(changed)

      # A product that changed may not be there any more, or be another food.
      kept = Map.new(table, fn {need, ids} -> {need, ids -- gone} end)
      Map.merge(kept, group(changed, needs), fn _, known, new -> known ++ new end)
    end
  end

  defp group(foods, needs) do
    wanted =
      for {form, kind} = need <- needs,
          family <- families(form) ++ Map.get(@kind_families, kind, []),
          reduce: %{} do
        acc -> Map.update(acc, family, [need], &[need | &1])
      end

    for {id, food} <- foods,
        info = Bands.info(food),
        need <- wanted_by(food, info, wanted),
        info.eligible,
        is_nil(food["duplicate_of"]),
        kind?(need, food),
        Planner.suggestible_food?(id, food),
        reduce: %{} do
      acc -> Map.update(acc, need, [id], &[id | &1])
    end
  end

  # Flours and coconut milk share a family with other foods: there the form that the
  # recipes were read with tells them apart, and their name is not a flavour.
  defp wanted_by(food, info, wanted) do
    form = Corpus.form(food)
    named = if form != info.family, do: wanted[form] || [], else: []
    plain = if plain?(food, info), do: wanted[info.family] || [], else: []
    Enum.uniq(named ++ plain)
  end

  @doc "Whether a product is the food itself, and not one dressed, flavoured or ready."
  def plain?(food, info) do
    # Who is only for recipes was named by hand, whatever words the name has.
    info.role == :recipe_only or dressed_as_itself?(food, info)
  end

  defp dressed_as_itself?(food, info) do
    name = Regex.replace(@harmless, said(food), " ")
    # A burger is ready by what it is.
    name = if info.family == "burger", do: String.replace(name, "burger", " "), else: name
    never = @never[info.family]
    roles = @roles[info.family]

    (is_nil(roles) or info.role in roles) and
      (info.role in @drink or not Regex.match?(@dressed, name)) and
      not (info.role in @no_flavours and Regex.match?(@flavoured, name)) and
      (is_nil(never) or not Regex.match?(never, name))
  end

  @doc "The place of a product among those to buy, by its role."
  def order(info), do: Enum.find_index(@roles[info.family] || [], &(&1 == info.role)) || 0

  defp kind?({_, nil}, _), do: true

  defp kind?({form, kind}, food) do
    {_, words, _} = List.keyfind(@kinds[form], kind, 2)
    Regex.match?(words, said(food))
  end

  defp said(food), do: food["name"] |> Finder.plain() |> String.replace(~r/['’]/u, " ")
end
