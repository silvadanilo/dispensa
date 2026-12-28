defmodule Dispensa.Bands do
  @moduledoc """
  The place of a product on the plate: a protein, a vegetable, a base, a
  finishing touch. Screens show one coloured band per piece, the planner picks
  pieces by band, the pantry and the shopping list are grouped the same way.

  Everything is derived from the culinary role of the product, so a new
  catalogue entry needs no extra data. Foods without a recognised
  role fall back to their name and macros: this only decides where they are
  shown, never whether they can be suggested.
  """
  alias Dispensa.DynamicRecipes.Ingredients
  alias Dispensa.{FoodIdentity, Packs}

  @bands [
    {"P", "Proteina", "Proteine"},
    {"V", "Verdura", "Verdure e frutta"},
    {"B", "Base", "Basi"},
    {"T", "Tocco", "Tocchi"},
    {"U", "Piatto pronto", "Zuppe e piatti pronti"},
    {"C", "Colazione", "Colazione e spuntini"},
    {"D", "Dolce", "Dolci"}
  ]
  @order Map.new(Enum.with_index(@bands), fn {{key, _, _}, i} -> {key, i} end)

  @roles %{
    "P" =>
      ~w(frittata_mix egg_mix plant_mince patty_mix tofu smoked_tofu herb_tofu ready_tofu tempeh strips patty soy_burger microwave_burger
         falafel slices dry_ragu textured_protein dry_chunks legume pulse edamame cooked_edamame lupini
         stewed_legume curry split_lentils dry_lentils dry_split_pulses dry_beans chickpea_flour silken protein_powder
         crispies)a,
    "V" =>
      ~w(squash roasted_squash stew_fruit cook_veg vegetable fresh_vegetable raw_vegetable frozen_vegetable breaded_vegetable frozen_spinach frozen_mushrooms seasoned_mushrooms
         ready_vegetable seasoned_vegetable vegetable_stew green_beans artichokes salad leaves
         tomato carrot corn pickled kimchi banana fruit fresh_fruit puree)a,
    "B" =>
      ~w(lasagne fresh_lasagne cannelloni dry_noodles udon rice_paper taco_shell konjac noodle_soup bake_bread pizza_base bun flour batter cornmeal pastry_dough pizza_dough risotto grill_polenta pasta fresh_pasta small_pasta filled_pasta gnocchi rice slow_grain warm_rice curry_rice grain farro
         warm_grain dry_grain buckwheat quinoa_mix couscous polenta mash potatoes warm_potatoes
         oven_potatoes bread sweet_bread pan_bread wrap flatbread frisella oats flakes porridge_mix cereal
         puffed rusks)a,
    "T" =>
      ~w(sugar sweetener_blend crispy_onion baking_yeast baking_starter erythritol cinnamon vanilla glaze melting_slice soft_cheese margarine miso broth cold_oil crumbs sandwich_slice ketchup mustard vinegar capers dip syrup meal starch stock_cube salt saffron oil_preserve drained_preserve hot_relish spice bran yeast oil lemon citrus_pulp pesto hummus hummus_powder tahini soy_sauce olives sundried_tomato
         ready_sauce rich_sauce sauce tomato_paste mayo savory_spread cooking_cream
         dried_mushrooms salsa soffritto seeds savory_seeds nuts cashews pistachios peanut
         nut_spread powder sweet_spread jam compote cocoa maple dates dried_fruit crunchy_fruit
          fruit_powder avocado grated recipe_only)a,
    "U" =>
      ~w(dressed_salad dry_soup soak_soup pasta_soup ready_soup soup soup_mix gazpacho ready_meal topped_pizza oven_meal spring_rolls sandwich steamed_dumplings marinara)a,
    "C" =>
      ~w(hot_cocoa coconut popping coffee infusion water beverage soluble yogurt coffee_yogurt drink choc_drink orange_juice fruit_juice chestnuts raw_chestnuts bar cakes crackers chips trail_mix savory_nuts roasted_chickpeas
         roasted_broad_beans roasted_soy roasted_pulses shake)a,
    "D" =>
      ~w(bake_sweet plant_dessert biscuit cookies choc_cakes chocolate mini_cake ice_cream pastry candy)a
  }
  @by_role for {band, roles} <- @roles, role <- roles, into: %{}, do: {role, band}
  @spelled Map.new(@by_role, fn {role, _} -> {Atom.to_string(role), role} end)
  # When a product has several roles the most specific one decides the band.
  @priority @roles
            |> Enum.sort_by(fn {band, _} -> @order[band] end)
            |> Enum.flat_map(&elem(&1, 1))
            |> Enum.with_index()
            |> Map.new()

  # Fresh or opened food that does not wait for another week. Frozen bags,
  # dry goods and jars closed by themselves do.
  @perishable ~w(dressed_salad fresh_lasagne udon soft_cheese melting_slice plant_mince tofu smoked_tofu herb_tofu ready_tofu silken tempeh strips patty soy_burger
                 microwave_burger falafel slices legume pulse edamame lupini stewed_legume curry
                 corn green_beans vegetable_stew seasoned_vegetable seasoned_mushrooms
                 ready_vegetable vegetable fresh_vegetable raw_vegetable salad leaves tomato carrot
                 artichokes grain farro
                 warm_grain warm_rice curry_rice quinoa_mix warm_potatoes potatoes gnocchi
                 fresh_pasta filled_pasta bread sweet_bread wrap flatbread ready_soup soup ready_meal sandwich steamed_dumplings
                 ready_sauce sauce pesto hummus savory_spread cooking_cream salsa banana fruit
                 fresh_fruit puree yogurt coffee_yogurt drink choc_drink orange_juice fruit_juice chestnuts
                  plant_dessert avocado gazpacho grated mini_cake grill_polenta)a
  @frozen ~r/\b(surgelat\w*|congelat\w*)\b/iu
  @fruit ~w(banana fruit fresh_fruit puree)a

  @names [
    # Match the product itself, not just a flavour ("pane all'aglio",
    # "proteine al caffè"). Dry powder macros rarely reflect a serving.
    {~r/^(?:crema (?:di |all['’])?)?aglio\b/iu, "T"},
    {~r/^cacao(?:$|\s+(?:zuccherato|amaro|magro|solubile|in polvere|in scaglie|crudo|100)\b)/iu,
     "T"},
    {~r/^(?:orzo (?:e|&) )?(?:caff[eèé]|coffee|kaffee)\b/iu, "C"},
    {~r/^(?:lotus )?biscoff (?:creamy|crunchy|spread)\b/iu, "T"},
    {~r/^(?:lotus )?biscoff\b/iu, "C"},
    {~r/\b(latte|yogurt|kefir|budino|birra|vino|succo|bibita|gelato|biscott|merend|cornett|snack|barrett|cracker)/iu,
     "C"},
    {~r/\b(pollo|tacchino|manzo|vitello|maiale|prosciutto|bresaola|tonno|salmone|merluzzo|pesce|gamber|uov[ao]|formaggi|mozzarella|ricotta|parmigiano|grana|skyr)/iu,
     "P"},
    {~r/\b(burro|olio|salsa|ketchup|senape|aceto|miele|marmellata|zucchero|maionese)/iu, "T"},
    {~r/\b(pizza|lasagn|risotto|zuppa|minestr|vellutata)/iu, "U"},
    {~r/\b(mela|mele|pera|pere|aranci|uva|frutt|insalata|verdur|zucchin|pomodor|carot|broccol|spinac|funghi)/iu,
     "V"},
    {~r/\b(pane|pasta|riso|patat|farin|cereal|fiocchi|avena|focaccia|piadin)/iu, "B"}
  ]

  @doc "The bands in the order they appear on a plate, as `{key, one, many}`."
  def all, do: @bands
  def order(band), do: Map.get(@order, band, 9)
  def many(band), do: List.keyfind(@bands, band, 0, {nil, nil, "Altro"}) |> elem(2)

  @doc "A role as written in the product files, nil when there is no such role."
  def roles, do: Map.keys(@spelled) |> Enum.sort()
  def role(name), do: @spelled[name]

  @doc "The word shown above a piece. Fruit is a vegetable only in the kitchen's drawers."
  def one(%{role: role}) when role in @fruit, do: "Frutta"
  def one(%{band: band}), do: List.keyfind(@bands, band, 0) |> elem(1)

  @doc "Bands, roles and packs of many products at once. Unchanged products are read from memory."
  def index(foods) do
    {base_foods, base_idx} = base_index()

    if foods === base_foods do
      base_idx
    else
      Map.new(foods, fn {id, food} ->
        case Map.fetch(base_foods, id) do
          {:ok, ^food} -> {id, Map.fetch!(base_idx, id)}
          _ -> {id, cached_info(food)}
        end
      end)
    end
  end

  @doc """
  What the kitchen knows about one product:

  * `band`, `role`, `label`: the piece it can be, `role` is nil when unknown;
  * `roles`: every culinary role, with its label;
  * `identity`: primary role and variant across brands and package sizes;
  * `family`: the word used to look up pairings, such as "tofu affumicato";
  * `eligible`: the label is complete enough to use it in a proposal;
  * `perishable`: once opened it has to be used within a few days;
  * `piece`: grams or millilitres of the smallest sealed part of the pack.
  """
  def info(%{"id" => id} = food) do
    {base_foods, base_idx} = base_index()

    case Map.fetch(base_foods, id) do
      {:ok, ^food} -> Map.fetch!(base_idx, id)
      _ -> cached_info(food)
    end
  end

  def info(food), do: cached_info(food)

  defp cached_info(food) do
    key = {:erlang.phash2(food), food["id"]}

    case lookup(key) do
      nil -> tap(build(food), &store(key, &1))
      info -> info
    end
  end

  defp base_index do
    Dispensa.Kitchen.catalog_index({__MODULE__, :base_index}, fn foods ->
      Map.new(foods, fn {id, food} -> {id, build(food)} end)
    end)
  end

  # Created by the application. Scripts and unit tests can do without it.
  @table __MODULE__
  def start, do: :ets.new(@table, [:named_table, :public, read_concurrency: true])

  defp lookup(key) do
    case :ets.whereis(@table) != :undefined && :ets.lookup(@table, key) do
      [{_, info}] -> info
      _ -> nil
    end
  end

  defp store(key, info) do
    if :ets.whereis(@table) != :undefined, do: :ets.insert(@table, {key, info})
  end

  defp build(food) do
    roles = roles(food)

    case Enum.min_by(roles, fn {role, _} -> Map.get(@priority, role, 999) end, fn -> nil end) do
      nil ->
        %{
          band: chosen(food) || guess(food),
          role: nil,
          identity: nil,
          label: nil,
          roles: [],
          family: nil,
          eligible: false,
          perishable: false,
          piece: piece(food)
        }

      {role, label} ->
        frozen = Regex.match?(@frozen, "#{food["name"]} #{food["ingredients"]}")

        %{
          band: chosen(food) || Map.get(@by_role, role, "C"),
          role: role,
          identity: FoodIdentity.key(role, label, food),
          label: label,
          roles: roles,
          family: family(role, label),
          eligible: Ingredients.eligible?(food),
          perishable: role in @perishable and not frozen and Dispensa.Storage.of(food) != :frozen,
          piece: piece(food)
        }
    end
  end

  # A personal food is classified like the others to know where to show it.
  defp roles(%{"archive" => true, "manual_only" => true}), do: []

  # Menu forms have already been checked on the actual panel. In
  # particular, do not turn a certified product name into an ingredient
  # list when the list is absent.
  defp roles(%{"menu_form" => true, "roles" => roles} = food) do
    if Ingredients.eligible?(food),
      do: for([name, label] <- roles, role = role(name), do: {role, label}),
      else: []
  end

  defp roles(%{"name" => name} = food) when is_binary(name) do
    plain =
      food
      |> Map.drop(["manual_only", "duplicate_of"])
      |> Map.merge(%{"id" => "x", "source" => food["source"] || "etichetta"})
      |> Map.update("ingredients", name, &if(&1 in [nil, ""], do: name, else: &1))

    for {role, [{_, label}]} <- Ingredients.group(%{"x" => plain}, %{}, true),
        do: {role, label}
  end

  defp roles(_), do: []

  defp chosen(%{"band" => band}) when is_map_key(@order, band), do: band
  defp chosen(_), do: nil

  defp piece(food) do
    pack = food["pack"]
    Packs.piece(food) || if(is_number(pack) and pack > 0, do: pack)
  end

  defp guess(food) do
    Enum.find_value(@names, fn {words, band} -> to_string(food["name"]) =~ words && band end) ||
      by_macros(food)
  end

  defp by_macros(%{"kcal" => kcal, "protein" => protein, "carbs" => carbs, "fat" => fat})
       when is_number(kcal) and kcal > 0 and is_number(protein) and is_number(carbs) and
              is_number(fat) do
    cond do
      protein * 4 / kcal >= 0.25 and protein >= 8 -> "P"
      kcal < 60 -> "V"
      fat * 9 / kcal > 0.7 -> "T"
      carbs >= 12 -> "B"
      true -> "C"
    end
  end

  defp by_macros(_), do: "C"

  @doc """
  The word that stands for a product when judging what goes with what. Two
  brands of smoked tofu, or three shapes of durum wheat pasta, are one choice.
  """
  def family(:pasta, label) do
    if label =~ ~r/\b(ceci|lenticchi\w*|pisell\w*|fagiol\w*)\b/u,
      do: "pasta di legumi",
      else: "pasta"
  end

  def family(role, label)
      when role in [:legume, :pulse, :split_lentils, :dry_lentils, :dry_split_pulses, :dry_beans] do
    cond do
      label =~ "lenticchi" -> "lenticchie"
      label == "fagioli neri" -> "fagioli neri"
      label in ~w(ceci piselli fave) -> label
      true -> "fagioli"
    end
  end

  def family(:pesto, label) do
    cond do
      label =~ ~r/basilico|pistacch|finocchietto/u -> "pesto verde"
      true -> "pesto rosso"
    end
  end

  def family(:patty, label) do
    cond do
      label =~ "burger" -> "burger"
      label =~ "polpett" -> "polpette"
      true -> "impanati"
    end
  end

  def family(:textured_protein, label) do
    cond do
      label =~ "straccett" -> "straccetti"
      label =~ "granular" -> "ragù"
      true -> "bocconcini"
    end
  end

  def family(role, label)
      when role in [
             :frozen_vegetable,
             :ready_vegetable,
             :vegetable,
             :fresh_vegetable,
             :raw_vegetable
           ] do
    cond do
      label =~ "purea" ->
        "zucca"

      label == "cavolfiori" ->
        "cavolfiore"

      label in [
        "verdure miste grigliate",
        "verdure grigliate con patate",
        "verdure da cuocere",
        "verdure miste con cereali da cuocere"
      ] ->
        "verdure miste"

      label in ["cavolo nero", "cime di rapa", "sedano rapa", "pak choi"] ->
        label

      # White or red, it goes in the same dishes.
      label =~ ~r/^cavolo cappuccio/u ->
        "cavolo cappuccio"

      label =~ ~r/^(verdure miste|piselli e carote)/u ->
        label

      true ->
        label |> String.split() |> hd()
    end
  end

  def family(:breaded_vegetable, "anelli di cipolla panati"), do: "verdure pastellate"

  def family(:seasoned_vegetable, "verdure condite"), do: "verdure miste"

  def family(:seasoned_vegetable, label) do
    Enum.find(
      ~w(carciofi zucchine melanzane peperoni funghi germogli taccole),
      "verdure miste",
      &(label =~ &1)
    )
  end

  def family(:stewed_legume, "ceci pronti"), do: "ceci"
  def family(:stewed_legume, "fagioli pronti"), do: "fagioli"
  def family(:stewed_legume, "lenticchie pronte"), do: "lenticchie"

  # Sweet: they go with other foods than the potatoes do.
  def family(:potatoes, "patate dolci"), do: "patate dolci"

  # Fresh, with its own words in the directions, and the same fruit.
  def family(:fruit, "ananas fresco"), do: "ananas"

  def family(:savory_spread, label) do
    if label =~ "mango", do: "crema al curry", else: "crema salata"
  end

  @families %{
    # The label describes the variant in instructions. Pairings and the
    # second seasoning slot use one culinary family per condiment.
    vinegar: "aceto",
    capers: "capperi",
    mustard: "senape",
    ketchup: "ketchup",
    sandwich: "tramezzini",
    smoked_tofu: "tofu affumicato",
    herb_tofu: "tofu alle erbe",
    ready_tofu: "tofu alle erbe",
    soy_burger: "burger",
    microwave_burger: "burger",
    strips: "straccetti",
    slices: "affettato",
    dry_ragu: "ragù",
    dry_chunks: "bocconcini",
    stewed_legume: "legumi al pomodoro",
    curry: "ceci al curry",
    chickpea_flour: "farina di ceci",
    frozen_spinach: "spinaci",
    frozen_mushrooms: "funghi",
    seasoned_mushrooms: "funghi",
    vegetable_stew: "ratatouille",
    green_beans: "fagiolini",
    artichokes: "carciofi",
    salad: "insalata",
    leaves: "insalata",
    tomato: "pomodorini",
    carrot: "carote",
    corn: "mais",
    pickled: "sottaceti",
    kimchi: "sottaceti",
    fresh_pasta: "pasta",
    small_pasta: "pasta",
    filled_pasta: "pasta ripiena",
    gnocchi: "gnocchi",
    rice: "riso",
    warm_rice: "riso",
    curry_rice: "riso al curry",
    grain: "cereali",
    farro: "cereali",
    warm_grain: "cereali",
    dry_grain: "cereali",
    buckwheat: "cereali",
    quinoa_mix: "cereali",
    couscous: "cous cous",
    polenta: "polenta",
    grill_polenta: "polenta",
    mash: "purè",
    potatoes: "patate",
    warm_potatoes: "patate",
    oven_potatoes: "patate",
    bread: "pane",
    pan_bread: "pane",
    puffed: "cereali soffiati",
    wrap: "piadina",
    flatbread: "focaccia",
    frisella: "friselle",
    yeast: "lievito",
    oil: "olio",
    lemon: "limone",
    hummus: "hummus",
    hummus_powder: "hummus",
    tahini: "tahina",
    soy_sauce: "salsa di soia",
    olives: "olive",
    sundried_tomato: "pomodori secchi",
    ready_sauce: "sugo",
    rich_sauce: "sugo",
    sauce: "sugo",
    tomato_paste: "sugo",
    mayo: "maionese",
    salsa: "salsa messicana",
    seeds: "semi",
    savory_seeds: "semi",
    savory_nuts: "frutta secca",
    nuts: "frutta secca",
    ready_soup: "zuppa",
    soup: "zuppa",
    soup_mix: "zuppa"
  }
  def family(role, label) when role in [:tofu, :tempeh, :falafel, :edamame, :lupini],
    do: if(label =~ "affumicat", do: "tofu affumicato", else: to_string(role_word(role)))

  def family(:slow_grain, label), do: if(label =~ "riso", do: "riso", else: "cereali")
  def family(:drink, label), do: "bevanda di " <> label
  def family(role, label), do: Map.get(@families, role, label)

  defp role_word(:edamame), do: "edamame"
  defp role_word(role), do: role

  @doc "A name a person would use: the kind of product, or its short commercial name."
  def name(food, info) do
    label = said(info)

    if is_binary(info.label) and String.length(info.label) in 3..34,
      do: String.upcase(String.first(label)) <> String.slice(label, 1..-1//1),
      else: short(food)
  end

  # «Riso» on a shopping list is the cereal: a drink says that it is one.
  defp said(%{role: :drink, label: label}) when is_binary(label),
    do: if(label =~ ~r/bevanda|latte|drink/i, do: label, else: "bevanda di #{label}")

  defp said(info), do: info.label

  @doc "The product name without the pack details that follow a comma or a bracket."
  def short(food, limit \\ 34) do
    name = food["name"] |> to_string() |> String.split([",", " ("], parts: 2) |> hd()
    name = if String.length(name) < 4, do: food["name"], else: name
    if String.length(name) > limit, do: String.slice(name, 0, limit - 1) <> "…", else: name
  end

  @shapes %{
    panetto: ~w(tofu smoked_tofu herb_tofu ready_tofu tempeh)a,
    vaschetta:
      ~w(strips patty soy_burger microwave_burger falafel slices salad leaves seasoned_vegetable
          warm_potatoes gnocchi filled_pasta ready_meal sandwich steamed_dumplings hummus frozen_spinach green_beans
         vegetable fresh_vegetable olives lupini artichokes)a,
    lattina: ~w(legume pulse edamame stewed_legume curry corn vegetable_stew ready_vegetable sauce
         ready_soup soup)a,
    busta: ~w(frozen_vegetable frozen_mushrooms seasoned_mushrooms oven_potatoes grain farro
         warm_grain warm_rice curry_rice quinoa_mix mash dry_ragu textured_protein dry_chunks
         soup_mix crispies seeds savory_seeds nuts cashews pistachios savory_nuts chips
         trail_mix dates chestnuts dried_fruit crunchy_fruit roasted_chickpeas roasted_broad_beans
         roasted_soy roasted_pulses crispy_onion wrap crackers powder dried_mushrooms)a,
    pacco:
      ~w(pasta fresh_pasta small_pasta rice slow_grain dry_grain buckwheat couscous polenta split_lentils
          dry_lentils dry_split_pulses dry_beans chickpea_flour pan_bread oats flakes porridge_mix cereal puffed rusks cakes
         choc_cakes cookies biscuit cocoa)a,
    barattolo: ~w(yeast protein_powder peanut nut_spread sweet_spread jam compote pesto tahini
         savory_spread ready_sauce rich_sauce mayo sundried_tomato salsa pickled kimchi
         hummus_powder tomato_paste fruit_powder silken shake)a,
    bottiglia:
      ~w(water beverage ketchup vinegar cold_oil oil lemon soy_sauce drink choc_drink orange_juice fruit_juice maple cooking_cream)a,
    vasetto: ~w(yogurt coffee_yogurt plant_dessert ice_cream)a,
    pane: ~w(bun bread sweet_bread flatbread frisella marinara)a,
    frutto: ~w(banana fruit fresh_fruit raw_vegetable tomato carrot potatoes puree)a,
    barretta: ~w(bar chocolate)a
  }
  @shape for {shape, roles} <- @shapes, role <- roles, into: %{}, do: {role, shape}
  @band_shape %{
    "P" => :vaschetta,
    "V" => :frutto,
    "B" => :pacco,
    "T" => :barattolo,
    "U" => :lattina,
    "C" => :busta,
    "D" => :pacco
  }

  @doc "The drawing used for the pack: a tin, a tub, a bag, a jar."
  def shape(%{role: nil, band: band}), do: @band_shape[band]
  def shape(%{role: role, band: band}), do: Map.get(@shape, role, @band_shape[band])
end
