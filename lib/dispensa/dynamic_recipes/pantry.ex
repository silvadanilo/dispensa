defmodule Dispensa.DynamicRecipes.Pantry do
  @moduledoc """
  Adapt a technique to the pantry before combining actual products. Each
  requirement is an essential role, a choice, or a minimum number of
  distinct groups. Other roles contribute when available.
  """
  alias Dispensa.{Portions, Stock, Substitutions, Tools}
  alias Dispensa.DynamicRecipes.{Remainders, Templates}

  @main ~w(lunch dinner)
  @extras [
    {"legumi-sugo", @main, "express", 5, 15,
     [legume: 235, ready_sauce: 130, soffritto: 35, bread: 70],
     [:legume, [:ready_sauce, :sauce], [:ready_sauce, :soffritto]]},
    {"insalata-pesto", @main, "instant", 5, 5,
     [legume: 230, pesto: 30, tomato: 115, leaves: 45, bread: 65],
     [:legume, [:pesto, :savory_spread]]},
    {"crema-cacao", ["snack"], "cook", 10, 35, [silken: 170, cocoa: 8, maple: 14, fruit: 85],
     [:silken, :cocoa, :maple]},
    {"frutta-croccante", ["breakfast"], "instant", 5, 5, [fruit: 135, cereal: 55, nuts: 16],
     [[:fruit, :puree], [:cereal, :biscuit], [:cereal, :nuts, :cashews]]},
    {"pasta-tofu", @main, "cook", 8, 25, [pasta: 95, tofu: 120, olives: 25, yeast: 10, nuts: 15],
     [
       :pasta,
       [:tofu, :silken, :smoked_tofu, :herb_tofu],
       [:smoked_tofu, :herb_tofu, :olives, :pesto, :yeast]
     ]},
    {"pane-pomodoro", @main, "instant", 5, 10,
     [bread: 120, tomato: 170, oil: 10, olives: 25, leaves: 35],
     [:bread, :tomato, [:oil, :pesto]]},
    {"gnocchi", @main, "express", 5, 15, [gnocchi: 250, sauce: 170, yeast: 10],
     [:gnocchi, [:sauce, :ready_sauce, :tomato, :pesto]]},
    {"bowl-kimchi", @main, "instant", 5, 7,
     [warm_rice: 220, kimchi: 55, edamame: 130, carrot: 90, powder: 16],
     [[:warm_rice, :grain], :kimchi, [:edamame, :powder]]},
    {"datteri-ripieni", ["snack"], "instant", 4, 4,
     [dates: 45, nut_spread: 16, chocolate: 10, nuts: 14],
     [:dates, [:nut_spread, :peanut, :nuts, :cashews]]},
    {"mix-frutta", ["snack"], "instant", 2, 2, [nuts: 22, dried_fruit: 25, chocolate: 15],
     [[:nuts, :cashews, :roasted_soy], [:dried_fruit, :chocolate]]},
    {"pasta-limone", @main, "cook", 8, 25,
     [pasta: 95, lemon: 12, oil: 10, yeast: 12, vegetable: 160],
     [:pasta, :lemon, [:oil, :tahini]]},
    {"cereali-verdure", @main, "instant", 5, 8,
     [grain: 240, vegetable: 200, oil: 8, lemon: 12, yeast: 10],
     [
       [:grain, :quinoa_mix, :farro, :warm_rice],
       [:vegetable, :green_beans, :tomato, :leaves],
       [:oil, :tahini, :hummus],
       [:hummus, :tahini, :tomato, :lemon, :yeast]
     ]},
    {"secondo-hummus", @main, "express", 5, 15,
     [falafel: 110, hummus: 65, leaves: 55, edamame: 130, lemon: 10],
     [[:falafel, :soy_burger], :hummus, [:leaves, :tomato, :edamame]]},
    {"coppa-croccante", ["breakfast"], "instant", 3, 3,
     [yogurt: 240, cereal: 50, crispies: 20, nuts: 18],
     [
       [:yogurt, :coffee_yogurt, :drink],
       [:cereal, :biscuit, :puffed],
       [:crispies, :nuts, :trail_mix, :dried_fruit]
     ]},
    {"padellata", @main, "cook", 12, 35,
     [rice: 85, frozen_spinach: 180, tofu: 145, oil: 7, soffritto: 36, yeast: 10],
     [
       [:frozen_spinach, :frozen_mushrooms],
       {:at_least, 2, [[:rice, :pasta, :potatoes], [:tofu, :tempeh], :oil]}
     ]},
    {"piadipizza", @main, "express", 5, 18,
     [wrap: 100, sauce: 95, tofu: 90, artichokes: 75, yeast: 10, oil: 5],
     [:wrap, :sauce, [:tofu, :artichokes, :olives]]},
    {"marinara", @main, "express", 5, 25, [marinara: 375, leaves: 50, lemon: 10, yeast: 10],
     [:marinara, :leaves]},
    {"marinara-orto", @main, "cook", 10, 30,
     [marinara: 375, frozen_mushrooms: 150, oil: 6, yeast: 10],
     [:marinara, :frozen_mushrooms, :oil]},
    {"frullato-avena", ["breakfast"], "instant", 5, 5,
     [banana: 110, drink: 260, oats: 50, peanut: 20, cocoa: 5],
     [[:banana, :fruit], [:drink, :choc_drink], [:oats, :peanut, :powder, :nuts]]},
    {"spuntino-croccante", ["snack"], "instant", 2, 2,
     [roasted_soy: 32, nuts: 17, orange_juice: 180],
     [
       {:at_least, 2,
        [
          [:roasted_soy, :roasted_chickpeas, :roasted_broad_beans],
          [:nuts, :cashews],
          :orange_juice
        ]}
     ]},
    {"coppa-frutta", ["breakfast"], "instant", 4, 4,
     [yogurt: 220, fruit: 110, crispies: 20, nuts: 18],
     [[:yogurt, :coffee_yogurt], :fruit, [:crispies, :nuts, :cereal, :trail_mix, :puffed]]},
    {"pane-caldo", ["breakfast"], "cook", 8, 15,
     [sweet_bread: 90, fruit: 140, yogurt: 190, nuts: 18],
     [:sweet_bread, :fruit, [:yogurt, :nuts]]},
    {"curry-pronto", @main, "instant", 4, 7, [warm_rice: 220, curry: 215, lemon: 12],
     [[:warm_rice, :grain], :curry]},
    {"curry-basmati", @main, "cook", 10, 30,
     [rice: 85, curry: 215, dry_chunks: 40, oil: 8, lemon: 12], [:rice, :curry]},
    {"burger-contorno", @main, "instant", 5, 12,
     [microwave_burger: 200, legume: 125, leaves: 55, tomato: 115, lemon: 10, oil: 7],
     [:microwave_burger, [:legume, :warm_potatoes, :tomato, :vegetable]]},
    {"pasta-ragu-secco", @main, "cook", 10, 30,
     [
       pasta: 85,
       dry_ragu: 30,
       sauce: 300,
       soffritto: 38,
       oil: 8,
       frozen_mushrooms: 150,
       yeast: 10
     ], [:pasta, :dry_ragu, :sauce]},
    {"cereali-bevanda", ["breakfast"], "instant", 2, 2, [cereal: 70, drink: 220, fruit: 100],
     [:cereal, [:drink, :choc_drink]]},
    {"frutta-crema", ["snack"], "instant", 3, 3, [fruit: 120, peanut: 20, nuts: 10],
     [:fruit, [:peanut, :powder, :nuts, :chocolate, :trail_mix, :nut_spread]]},
    {"frutta-yogurt", ["snack"], "instant", 3, 3, [yogurt: 150, fruit: 110, nuts: 15],
     [:yogurt, :fruit]},
    {"pane-legumi", @main, "instant", 5, 5,
     [bread: 120, legume: 160, tomato: 110, olives: 25, lemon: 10, oil: 7],
     [:bread, :legume, [:tomato, :olives, :lemon, :oil, :pesto, :savory_spread]]},
    {"pasta-pomodoro", @main, "express", 5, 20, [pasta: 100, sauce: 170, oil: 8, olives: 25],
     [:pasta, [:sauce, :tomato, :ready_sauce]]},
    {"fiocchi-freddi", ["breakfast"], "instant", 4, 480,
     [oats: 60, drink: 205, fruit: 100, nuts: 16, cocoa: 5],
     [:oats, [:drink, :yogurt, :choc_drink], [:fruit, :nuts, :choc_drink, :cocoa]]},
    {"saraceno", ["breakfast"], "cook", 10, 30,
     [buckwheat: 70, fruit: 120, drink: 180, nuts: 20, cocoa: 7],
     [:buckwheat, {:at_least, 2, [:fruit, :drink, :nuts, :cocoa]}]},
    {"frullato", ["snack"], "instant", 4, 4, [banana: 110, drink: 230, peanut: 14, cocoa: 5],
     [[:banana, :fruit], [:drink, :choc_drink]]},
    {"crema-fondente", ["snack"], "cook", 10, 40,
     [silken: 180, chocolate: 24, cocoa: 6, fruit: 80], [:silken, :chocolate]},
    {"coppa", ["snack"], "instant", 3, 3, [yogurt: 165, crispies: 18, chocolate: 10, nuts: 14],
     [[:yogurt, :coffee_yogurt], [:crispies, :chocolate, :nuts, :biscuit]]},
    {"insalata-cremosa", @main, "instant", 5, 5,
     [legume: 210, leaves: 45, tomato: 115, tahini: 20, lemon: 12, yeast: 10],
     [
       [:legume, :edamame],
       [:leaves, :tomato, :carrot, :artichokes, :yeast],
       [:tahini, :hummus, :lemon]
     ]},
    {"piadina", @main, "instant", 5, 7,
     [wrap: 100, legume: 145, hummus: 62, leaves: 35, tomato: 90, lemon: 10],
     [
       :wrap,
       [:legume, :edamame, :ready_tofu, :hummus],
       [:hummus, :leaves, :tomato, :lemon, :carrot]
     ]},
    {"piadina-falafel", @main, "express", 5, 15,
     [wrap: 100, falafel: 100, hummus: 55, leaves: 35, tomato: 80, lemon: 10],
     [:wrap, :falafel, [:hummus, :tahini, :lemon, :tomato]]},
    {"zuppa", @main, "express", 5, 15, [soup: 330, bread: 90, legume: 115, yeast: 10],
     [:soup, [:bread, :legume, :roasted_broad_beans, :roasted_chickpeas, :nuts, :pesto]]},
    {"pasta-carciofi", @main, "express", 5, 20,
     [pasta: 100, artichokes: 150, yeast: 10, lemon: 10], [:pasta, :artichokes]},
    {"couscous", @main, "cook", 8, 15,
     [couscous: 85, legume: 150, vegetable: 130, tomato: 110, lemon: 12, oil: 8],
     [:couscous, :legume, [:vegetable, :tomato, :lemon, :oil]]},
    {"patate-tofu", @main, "cook", 12, 40,
     [potatoes: 340, tofu: 155, vegetable: 170, oil: 10, lemon: 12],
     [:potatoes, [:tofu, :tempeh, :herb_tofu], [:oil, :lemon]]},
    {"tempeh-contorno", @main, "express", 5, 15,
     [tempeh: 145, warm_potatoes: 240, green_beans: 140, oil: 6, lemon: 12],
     [
       [:tempeh, :herb_tofu, :tofu],
       {:at_least, 2, [[:warm_potatoes, :quinoa_mix], [:green_beans, :vegetable], [:lemon, :oil]]}
     ]}
  ]

  # What a technique needs beyond its foods: a tool, and time in the fridge that
  # is no work at all. Only the work counts against the time of the meal.
  @details %{
    "crema-cacao" => %{hands: 10, chill: 25, tools: ["frullatore"]},
    "crema-fondente" => %{hands: 10, chill: 30, tools: ["frullatore"]},
    "pasta-tofu" => %{tools: ["frullatore"]}
  }

  # Alternative roles carry their own dose and preparation. A spread
  # cannot replace an equal weight of whole fruit, nor fresh tomatoes
  # an identical amount of concentrated sauce.
  @alternatives %{
    {"legumi-sugo", :ready_sauce} => [sauce: 175],
    {"insalata-pesto", :pesto} => [savory_spread: 35],
    {"cereali-bevanda", :drink} => [choc_drink: 220],
    {"frutta-croccante", :fruit} => [puree: 105],
    {"frutta-croccante", :cereal} => [biscuit: 35],
    {"frutta-croccante", :nuts} => [cashews: 16],
    {"pasta-tofu", :tofu} => [silken: 135, herb_tofu: 120, smoked_tofu: 120],
    {"pasta-tofu", :olives} => [pesto: 25],
    {"pane-legumi", :oil} => [pesto: 25, savory_spread: 30],
    {"pane-pomodoro", :oil} => [pesto: 32],
    {"gnocchi", :sauce} => [ready_sauce: 130, tomato: 180, pesto: 38],
    {"bowl-kimchi", :warm_rice} => [grain: 220],
    {"zuppa", :bread} => [roasted_broad_beans: 25, roasted_chickpeas: 32, nuts: 22, pesto: 20],
    {"insalata-patate", :legume} => [edamame: 130],
    {"insalata-patate", :green_beans} => [tomato: 120],
    {"insalata-patate", :lemon} => [tahini: 22, pesto: 25, hummus: 62],
    {"datteri-ripieni", :nut_spread} => [peanut: 16],
    {"datteri-ripieni", :nuts} => [cashews: 14],
    {"mix-frutta", :nuts} => [cashews: 22, roasted_soy: 30],
    {"spuntino-croccante", :roasted_soy} => [roasted_chickpeas: 35, roasted_broad_beans: 30],
    {"spuntino-croccante", :nuts} => [cashews: 17],
    {"tartine", :bread} => [cakes: 38],
    {"tartine", :hummus} => [savory_spread: 32],
    {"pasta-limone", :oil} => [tahini: 22],
    {"cereali-verdure", :grain} => [quinoa_mix: 220, warm_rice: 220, farro: 240],
    {"cereali-verdure", :vegetable} => [green_beans: 160, tomato: 140, leaves: 60],
    {"cereali-verdure", :oil} => [tahini: 20, hummus: 72],
    {"secondo-hummus", :falafel} => [soy_burger: 110],
    {"secondo-hummus", :leaves} => [tomato: 120],
    {"coppa-croccante", :yogurt} => [coffee_yogurt: 240, drink: 225],
    {"coppa-croccante", :cereal} => [biscuit: 34, puffed: 35],
    {"coppa-croccante", :nuts} => [trail_mix: 20, dried_fruit: 24],
    {"padellata", :rice} => [pasta: 95, potatoes: 330],
    {"padellata", :frozen_spinach} => [frozen_mushrooms: 160],
    {"padellata", :tofu} => [tempeh: 135],
    {"piadipizza", :artichokes} => [olives: 30],
    {"frullato-avena", :drink} => [choc_drink: 250],
    {"frullato-avena", :banana} => [fruit: 110],
    {"frullato-avena", :oats} => [nuts: 20],
    {"frullato-avena", :peanut} => [powder: 18],
    {"coppa-frutta", :crispies} => [cereal: 42, puffed: 30],
    {"coppa-frutta", :nuts} => [trail_mix: 18],
    {"coppa", :crispies} => [biscuit: 23],
    {"frutta-crema", :nuts} => [trail_mix: 22],
    {"coppa-frutta", :yogurt} => [coffee_yogurt: 220],
    {"curry-pronto", :warm_rice} => [grain: 225],
    {"burger-contorno", :legume} => [warm_potatoes: 170],
    {"burger-contorno", :tomato} => [vegetable: 180],
    {"patate-legumi", :legume} => [dry_chunks: 48],
    {"fiocchi-freddi", :drink} => [yogurt: 220, choc_drink: 230],
    {"frullato", :drink} => [choc_drink: 230],
    {"frullato", :banana} => [fruit: 120],
    {"frullato", :peanut} => [powder: 16],
    {"coppa", :yogurt} => [coffee_yogurt: 165],
    {"pane-frutta", :sweet_bread} => [rusks: 60],
    {"pane-frutta", :peanut} => [powder: 22, nut_spread: 25],
    {"frutta-crema", :peanut} => [powder: 18, chocolate: 20, nut_spread: 20],
    {"insalata-cremosa", :legume} => [edamame: 195],
    {"insalata-cremosa", :tomato} => [carrot: 90, artichokes: 110],
    {"insalata-cremosa", :tahini} => [hummus: 68],
    {"piadina", :legume} => [edamame: 135, ready_tofu: 120],
    {"piadina", :tomato} => [carrot: 70],
    {"piadina-falafel", :hummus} => [tahini: 22],
    {"patate-tofu", :tofu} => [tempeh: 135, herb_tofu: 145],
    {"tempeh-contorno", :tempeh} => [herb_tofu: 160, tofu: 170],
    {"tempeh-contorno", :warm_potatoes} => [quinoa_mix: 220],
    {"tempeh-contorno", :green_beans} => [vegetable: 160],
    {"insalata-cereali", :grain} => [quinoa_mix: 220],
    {"insalata-cereali", :legume} => [edamame: 155, ready_tofu: 120],
    {"yogurt", :fruit} => [puree: 90],
    {"pane-frutta", :fruit} => [jam: 25, compote: 25],
    {"porridge", :fruit} => [puree: 100, dates: 35],
    {"porridge", :peanut} => [nut_spread: 18, nuts: 20],
    {"gallette", :cakes} => [rusks: 42],
    {"gallette", :peanut} => [nut_spread: 22],
    {"gallette", :jam} => [banana: 80, compote: 25],
    {"insalata-cereali", :tomato} => [corn: 100, carrot: 85],
    {"insalata-farro", :green_beans} => [tomato: 120, corn: 100],
    {"bowl", :hummus} => [tahini: 22],
    {"pasta-pomodoro", :sauce} => [tomato: 180, ready_sauce: 130],
    {"riso-tofu", :tofu} => [tempeh: 125],
    {"riso-tofu", :peanut} => [tahini: 20]
  }

  @doc "The technique of the catalogue with this id, or nil."
  def technique(id), do: Enum.find(Templates.all() ++ extras(), &(&1.id == id))

  @doc "The roles a technique can have: its own and then the alternatives."
  def roles(%{id: id, roles: roles}) do
    others =
      for {{^id, _}, options} <- @alternatives, {role, _} <- options, do: role

    Enum.uniq(Keyword.keys(roles) ++ others)
  end

  @doc "`{role, alternative roles}` of a technique, for the roles that have some."
  def alternatives(id),
    do: for({{^id, role}, options} <- @alternatives, do: {role, Keyword.keys(options)})

  @doc "Whether this role takes the place of another in `template` and asks for proof."
  def swapped?(template, role) do
    Substitutions.guarded?(role) and not Keyword.has_key?(template.roles, role) and
      not written?(template.id, role)
  end

  def extras do
    for {id, slots, mode, minutes, total, roles, required} <- @extras do
      Map.merge(
        %{
          id: id,
          slots: slots,
          mode: mode,
          minutes: minutes,
          total: total,
          roles: roles,
          required: required
        },
        Map.get(@details, id, %{})
      )
    end
  end

  # Techniques of silken tofu that can also start from the shop, each with the
  # foods it cannot do without and then with one more. The pasta gives the
  # rest of the pack something to do.
  @to_buy [
    {"crema-cacao", [silken: 170, cocoa: 8, maple: 14]},
    {"crema-cacao", [silken: 170, cocoa: 8, maple: 14, fruit: 85]},
    {"crema-fondente", [silken: 180, chocolate: 24]},
    {"crema-fondente", [silken: 180, chocolate: 24, fruit: 80]},
    {"pasta-tofu", [pasta: 95, silken: 135, olives: 25]},
    {"pasta-tofu", [pasta: 95, silken: 135, pesto: 25]}
  ]
  @to_buy_ids @to_buy |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

  @doc "Whether a technique is written with this role, to buy, with its own doses."
  def written?(id, role),
    do: Enum.any?(@to_buy, fn {other, roles} -> other == id and Keyword.has_key?(roles, role) end)

  @doc """
  The techniques to propose with something to buy, for a kitchen with a blender.
  `:ask` also takes one that never said if it has it, for a search that can ask.
  """
  def to_buy(body, ask? \\ false) do
    known = Map.new(extras(), &{&1.id, &1})

    for {id, roles} <- @to_buy,
        extra = known[id],
        recipe = %{"tools" => extra.tools},
        Tools.missing(body, recipe) == [],
        ask? or Tools.unknown(body, recipe) == [],
        do: Map.merge(extra, %{roles: roles, flexible: true, to_buy: true})
  end

  @doc "Whether the main foods of a recipe keep their proportions when its pack is finished."
  def tied?(%{"template" => id}), do: id in @to_buy_ids
  def tied?(_), do: false

  @plain_chocolate ~r/nocciol|mandorl|pistacch|granella|goji|scorz|aranc|ripien|menta|peperoncin|sale\b|salat|caff|lampon|senza zucchero|\b(?:9\d|100) ?%/iu
  @with_chocolate ["banana", "fragole", "mirtilli", "lamponi freschi", "pera", "pere"] ++
                    ["arancia", "ciliegie"]

  # At home one makes do with the chocolate that is there. To buy, one that melts
  # and brings its own sugar, and a fruit that everybody has with chocolate.
  defp worth_buying?("crema-fondente", :chocolate, food, _),
    do: not Regex.match?(@plain_chocolate, food["name"])

  defp worth_buying?("crema-fondente", :fruit, _, label), do: label in @with_chocolate
  defp worth_buying?(_, _, _, _), do: true

  # Techniques that also belong in the menu with shopping. They need only
  # staples sold everywhere, so they keep a week possible in a retailer with
  # few catalogued products. The dish is the same one offered from the pantry.
  @weekly %{
    "pasta-pomodoro" => [:pasta, :sauce, :oil],
    "pasta-ragu-secco" => [:pasta, :dry_ragu, :sauce, :soffritto, :oil],
    "zuppa" => [:soup, :bread],
    "frutta-crema" => [:fruit, :peanut, :nuts]
  }

  def weekly do
    for %{id: id} = extra <- extras(), kept = @weekly[id] do
      extra
      |> Map.update!(:roles, &Keyword.take(&1, kept))
      |> Map.put(:flexible, true)
    end
  end

  @requirements %{
    "riso-mais" => [:warm_rice, :legume],
    "gallette" => [[:cakes, :rusks], [:peanut, :nut_spread, :jam, :compote]],
    "yogurt" => [:yogurt, :cereal],
    "pane-frutta" => [[:sweet_bread, :rusks], [:peanut, :powder, :nut_spread]],
    "porridge" => [:oats, [:fruit, :puree, :dates, :peanut, :nut_spread, :nuts, :drink]],
    "biscotti" => [:oats, :banana],
    "french-toast" => [:sweet_bread, :banana, :drink],
    "tofu-strapazzato" => [:tofu, :bread, :tomato],
    "bowl" => [:grain, :pulse, [:hummus, :tahini]],
    "insalata-farro" => [:farro, :legume, [:green_beans, :olives, :lemon, :oil, :tomato, :corn]],
    "insalata-cereali" => [[:grain, :quinoa_mix], [:legume, :edamame, :ready_tofu]],
    "panino-edamame" => [:bread, :edamame, [:tomato, :lemon, :oil]],
    "tartine" => [[:bread, :cakes], [:hummus, :savory_spread]],
    "crema-legumi" => [:legume, [:carrot, :bread], [:lemon, :oil]],
    "pasta-pesto" => [:pasta, :pesto],
    "pasta-legumi" => [:pasta, :legume],
    "pasta-ragu" => [:pasta, :tofu, :sauce],
    "riso-tofu" => [:rice, [:tofu, :tempeh], [:soy_sauce, :peanut, :tahini, :lemon]]
  }

  @doc "What a dish of a technique cannot be without, as `adapt/3` reads it."
  def requirements(template), do: template[:required] || Map.get(@requirements, template.id, [])

  def options(template, groups, role, amount, context) do
    valid =
      Map.get(groups, role, [])
      |> Enum.filter(fn {_, label} -> Templates.accepts?(template.id, role, label) end)

    if context.stock_only do
      valid
      |> Enum.split_with(fn {f, _} ->
        base = Portions.base(role, f, amount)
        Stock.quantity(context.stock[f["id"]]) >= Portions.minimum(role, f["id"], base)
      end)
      |> Remainders.choices(role, Portions.minimum(amount), context)
    else
      if template[:to_buy] do
        Enum.filter(valid, fn {f, label} ->
          f["id"] not in context.avoid_ids and worth_buying?(template.id, role, f, label)
        end)
      else
        valid
      end
    end
  end

  # Resolve at most a few compatible role combinations, never the power
  # set of the pantry. A missing or vetoed garnish disappears. If the
  # only choices have two stars, keep them only when the core needs them.
  def adapt(%{directions: _} = t, _, _), do: [t]

  def adapt(template, groups, context) do
    requirements = template[:required] || Map.fetch!(@requirements, template.id)

    combinations =
      Enum.reduce(template.roles, [[]], fn {role, _} = original, acc ->
        options = [original | Map.get(@alternatives, {template.id, role}, [])]

        choices =
          for {key, amount} = option <- options,
              viable = options(template, groups, key, amount, context),
              viable != [] do
            fallback =
              Enum.all?(viable, fn {f, _} ->
                f["id"] != context.use_food and Remainders.vote(f, context) == 2
              end)

            {option, fallback}
          end

        if choices == [],
          do: acc,
          else: for(combo <- acc, choice <- choices, do: [choice | combo])
      end)

    for combo <- combinations,
        roles = choose_roles(Enum.reverse(combo), requirements),
        complete?(roles, requirements),
        uniq: true do
      if roles == template.roles and not Map.has_key?(template, :required) do
        template
      else
        Map.merge(template, %{roles: roles, flexible: true, swapped: swapped(template, roles)})
      end
    end
  end

  # The roles that took the place of another and ask for proof.
  defp swapped(template, roles),
    do: for({role, _} <- roles, swapped?(template, role), do: role)

  defp choose_roles(choices, requirements) do
    for {{role, _}, true} <- choices, reduce: Enum.map(choices, &elem(&1, 0)) do
      roles ->
        without = Keyword.delete(roles, role)
        if complete?(without, requirements), do: without, else: roles
    end
  end

  # Resolve conflicts that depend on the actual product, once flavours
  # are known. Reject only a garnish when the rest is still a full dish.
  def finish(%{id: "legumi-sugo"}, parts) do
    if Enum.any?(parts, &(&1.role == :ready_sauce)),
      do: Enum.reject(parts, &(&1.role == :soffritto)),
      else: parts
  end

  def finish(%{id: "cereali-bevanda"}, [cereal, %{role: :choc_drink} = drink | rest]) do
    unless String.contains?(cereal.label, "frutti rossi"),
      do: [cereal, drink | Enum.filter(rest, &(&1.label == "banana"))]
  end

  def finish(%{id: "insalata-cereali"}, [%{role: :quinoa_mix} | _] = parts) do
    Enum.reject(parts, &(&1.role == :corn))
  end

  def finish(%{id: id, required: required}, parts)
      when id in ["fiocchi-freddi", "coppa-frutta", "coppa", "coppa-croccante"] do
    if Enum.any?(parts, &(&1.role == :yogurt and &1.flavour == :fruit)) do
      plain =
        Enum.reject(
          parts,
          &(&1.role in [:cocoa, :chocolate, :crispies] or &1.flavour == :cocoa_or_coffee)
        )

      if complete?(Enum.map(plain, &{&1.role, &1.amount}), required), do: plain
    else
      parts
    end
  end

  def finish(%{id: "padellata"}, parts) do
    roles = Enum.map(parts, & &1.role)
    if :frozen_mushrooms not in roles or :oil in roles, do: parts
  end

  def finish(%{id: "pasta-pomodoro"}, parts) do
    if Enum.any?(parts, &(&1.role == :ready_sauce)),
      do: Enum.reject(parts, &(&1.role in [:oil, :olives])),
      else: parts
  end

  def finish(%{id: id}, parts) when id in ["frullato", "frullato-avena"] do
    apple = Enum.any?(parts, &(&1.label == "mela"))
    chocolate = Enum.any?(parts, &(&1.role == :choc_drink))

    cond do
      apple and chocolate -> nil
      apple or chocolate -> Enum.reject(parts, &(&1.role == :cocoa))
      true -> parts
    end
  end

  def finish(_, parts), do: parts

  # Count distinct groups, not individual seasonings. Oil and lemon
  # together cannot substitute for a vegetable or a starchy side.
  defp complete?(roles, requirements), do: Enum.all?(requirements, &present?(roles, &1))

  defp present?(roles, {:at_least, minimum, groups}),
    do: Enum.count(groups, &present?(roles, &1)) >= minimum

  defp present?(roles, choices), do: Enum.any?(List.wrap(choices), &Keyword.has_key?(roles, &1))
end
