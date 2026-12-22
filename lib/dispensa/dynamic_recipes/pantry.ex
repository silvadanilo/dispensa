defmodule Dispensa.DynamicRecipes.Pantry do
  @moduledoc """
  Adapt a technique to the pantry before combining actual products. Each
  requirement is one essential role or a choice of roles. All other roles
  contribute when available. Skip an entire technique if its core is missing.
  """
  alias Dispensa.{Portions, Stock}
  alias Dispensa.DynamicRecipes.{Remainders, Templates}

  @main ~w(lunch dinner)
  @extras [
    {"padellata", @main, "cook", 12, 35,
     [rice: 85, frozen_spinach: 180, tofu: 145, oil: 7, soffritto: 36, yeast: 10],
     [[:rice, :pasta, :potatoes], [:frozen_spinach, :frozen_mushrooms], [:oil, :tofu, :tempeh]]},
    {"panino-burger", @main, "express", 5, 15,
     [bread: 110, soy_burger: 110, hummus: 50, tomato: 90, leaves: 35],
     [:bread, :soy_burger, [:hummus, :tomato, :leaves]]},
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
     [:banana, [:drink, :choc_drink], [:oats, :peanut, :powder]]},
    {"spuntino-croccante", ["snack"], "instant", 2, 2,
     [roasted_soy: 32, nuts: 17, orange_juice: 180],
     [[:roasted_soy, :nuts], [:roasted_soy, :orange_juice], [:nuts, :orange_juice]]},
    {"coppa-frutta", ["breakfast"], "instant", 4, 4,
     [yogurt: 220, fruit: 110, crispies: 20, nuts: 18],
     [[:yogurt, :coffee_yogurt], :fruit, [:crispies, :nuts, :cereal, :trail_mix]]},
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
     [pasta: 95, dry_ragu: 30, sauce: 300, soffritto: 38, oil: 8], [:pasta, :dry_ragu, :sauce]},
    {"patate-legumi", @main, "cook", 12, 40,
     [potatoes: 300, legume: 160, sauce: 150, soffritto: 35, oil: 8],
     [:potatoes, [:legume, :dry_chunks], [:sauce, :oil, :soffritto]]},
    {"cereali-bevanda", ["breakfast"], "instant", 2, 2, [cereal: 70, drink: 220, fruit: 100],
     [:cereal, :drink]},
    {"frutta-crema", ["snack"], "instant", 3, 3, [fruit: 120, peanut: 20, nuts: 10],
     [:fruit, [:peanut, :powder, :nuts, :chocolate, :trail_mix]]},
    {"frutta-yogurt", ["snack"], "instant", 3, 3, [yogurt: 150, fruit: 110, nuts: 15],
     [:yogurt, :fruit]},
    {"panino-hummus", @main, "instant", 5, 5,
     [bread: 125, hummus: 100, tomato: 90, carrot: 75, leaves: 25], [:bread, :hummus]},
    {"pane-legumi", @main, "instant", 5, 5,
     [bread: 120, legume: 160, tomato: 110, olives: 25, lemon: 10, oil: 7],
     [:bread, :legume, [:tomato, :olives, :lemon, :oil]]},
    {"pasta-pomodoro", @main, "express", 5, 25, [pasta: 100, sauce: 170, oil: 8, olives: 25],
     [:pasta, [:sauce, :tomato]]},
    {"pasta-hummus", @main, "express", 5, 20, [pasta: 95, hummus: 75, tomato: 90, lemon: 8],
     [:pasta, :hummus]},
    {"riso-legumi", @main, "cook", 10, 30,
     [rice: 85, legume: 150, vegetable: 140, sauce: 120, soffritto: 35, oil: 8],
     [:rice, :legume]},
    {"fiocchi-freddi", ["breakfast"], "instant", 4, 480,
     [oats: 60, drink: 205, fruit: 100, nuts: 16, cocoa: 5],
     [:oats, [:drink, :yogurt, :choc_drink], [:fruit, :nuts, :choc_drink]]},
    {"saraceno", ["breakfast"], "cook", 10, 30,
     [buckwheat: 70, fruit: 120, drink: 180, nuts: 20, cocoa: 7],
     [:buckwheat, :fruit, [:drink, :nuts, :cocoa]]},
    {"frullato", ["snack"], "instant", 4, 4, [banana: 110, drink: 230, peanut: 14, cocoa: 5],
     [:banana, [:drink, :choc_drink]]},
    {"mele-calde", ["snack"], "cook", 7, 12, [fruit: 160, nuts: 18, drink: 90], [:fruit, :nuts]},
    {"crema-fondente", ["snack"], "cook", 8, 40,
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
    {"piadina-falafel", @main, "express", 5, 25,
     [wrap: 100, falafel: 100, hummus: 55, leaves: 35, tomato: 80, lemon: 10],
     [:wrap, :falafel, [:hummus, :tahini, :lemon, :tomato]]},
    {"zuppa", @main, "express", 5, 15, [soup: 330, bread: 90, legume: 115, yeast: 10],
     [:soup, [:bread, :legume]]},
    {"pasta-carciofi", @main, "express", 5, 20,
     [pasta: 100, artichokes: 150, yeast: 10, lemon: 10], [:pasta, :artichokes]},
    {"couscous", @main, "cook", 8, 25,
     [couscous: 85, legume: 150, vegetable: 130, tomato: 110, lemon: 12, oil: 8],
     [:couscous, :legume, [:vegetable, :tomato, :lemon, :oil]]},
    {"patate-tofu", @main, "cook", 12, 40,
     [potatoes: 340, tofu: 155, vegetable: 170, oil: 10, lemon: 12],
     [:potatoes, [:tofu, :tempeh, :herb_tofu], [:oil, :lemon]]},
    {"tempeh-contorno", @main, "express", 5, 20,
     [tempeh: 145, warm_potatoes: 240, green_beans: 140, oil: 6, lemon: 12],
     [
       [:tempeh, :herb_tofu],
       [:warm_potatoes, :quinoa_mix],
       [:green_beans, :vegetable, :lemon, :oil]
     ]}
  ]

  def extras do
    for {id, slots, mode, minutes, total, roles, required} <- @extras do
      %{
        id: id,
        slots: slots,
        mode: mode,
        minutes: minutes,
        total: total,
        roles: roles,
        required: required
      }
    end
  end

  # Alternative roles carry their own dose and preparation. A spread
  # cannot replace an equal weight of whole fruit, nor fresh tomatoes
  # an identical amount of concentrated sauce.
  @alternatives %{
    {"padellata", :rice} => [pasta: 95, potatoes: 330],
    {"padellata", :frozen_spinach} => [frozen_mushrooms: 160],
    {"padellata", :tofu} => [tempeh: 135],
    {"piadipizza", :artichokes} => [olives: 30],
    {"frullato-avena", :drink} => [choc_drink: 250],
    {"frullato-avena", :peanut} => [powder: 18],
    {"coppa-frutta", :crispies} => [cereal: 42],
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
    {"frullato", :peanut} => [powder: 16],
    {"coppa", :yogurt} => [coffee_yogurt: 165],
    {"pane-frutta", :peanut} => [powder: 22],
    {"frutta-crema", :peanut} => [powder: 18, chocolate: 20],
    {"insalata-cremosa", :legume} => [edamame: 195],
    {"insalata-cremosa", :tomato} => [carrot: 90, artichokes: 110],
    {"insalata-cremosa", :tahini} => [hummus: 68],
    {"piadina", :legume} => [edamame: 135, ready_tofu: 120],
    {"piadina", :tomato} => [carrot: 70],
    {"piadina-falafel", :hummus} => [tahini: 22],
    {"patate-tofu", :tofu} => [tempeh: 135, herb_tofu: 145],
    {"tempeh-contorno", :tempeh} => [herb_tofu: 160],
    {"tempeh-contorno", :warm_potatoes} => [quinoa_mix: 220],
    {"tempeh-contorno", :green_beans} => [vegetable: 160],
    {"insalata-cereali", :grain} => [quinoa_mix: 220],
    {"insalata-cereali", :legume} => [edamame: 155, ready_tofu: 120],
    {"yogurt", :fruit} => [puree: 90],
    {"pane-frutta", :fruit} => [jam: 25],
    {"porridge", :fruit} => [puree: 100],
    {"gallette", :jam} => [banana: 80],
    {"insalata-cereali", :tomato} => [corn: 100, carrot: 85],
    {"insalata-farro", :green_beans} => [tomato: 120, corn: 100],
    {"bowl", :hummus} => [tahini: 22],
    {"pasta-pomodoro", :sauce} => [tomato: 180],
    {"riso-tofu", :tofu} => [tempeh: 125],
    {"riso-tofu", :peanut} => [tahini: 20]
  }

  @requirements %{
    "riso-mais" => [:warm_rice, :legume],
    "gallette" => [:cakes, [:peanut, :jam]],
    "yogurt" => [:yogurt, :cereal],
    "pane-frutta" => [:sweet_bread, [:peanut, :powder]],
    "porridge" => [:oats, [:fruit, :puree, :peanut, :drink]],
    "biscotti" => [:oats, :banana],
    "french-toast" => [:sweet_bread, :banana, :drink],
    "tofu-strapazzato" => [:tofu, :bread, :tomato],
    "bowl" => [:grain, :pulse, [:hummus, :tahini]],
    "insalata-farro" => [:farro, :legume, [:green_beans, :olives, :lemon, :oil, :tomato, :corn]],
    "insalata-cereali" => [[:grain, :quinoa_mix], [:legume, :edamame, :ready_tofu]],
    "panino-edamame" => [:bread, :edamame, [:tomato, :lemon, :oil]],
    "tartine" => [:bread, :hummus],
    "crema-legumi" => [:legume, [:carrot, :bread], [:lemon, :oil]],
    "pasta-pesto" => [:pasta, :pesto],
    "pasta-legumi" => [:pasta, :legume],
    "pasta-ragu" => [:pasta, :tofu, :sauce],
    "riso-tofu" => [:rice, [:tofu, :tempeh], [:soy_sauce, :peanut, :tahini, :lemon]]
  }

  def options(template, groups, role, amount, context) do
    valid =
      Map.get(groups, role, [])
      |> Enum.filter(fn {_, label} -> Templates.accepts?(template.id, role, label) end)

    if context.stock_only do
      valid
      |> Enum.split_with(fn {f, _} ->
        Stock.quantity(context.stock[f["id"]]) >= Portions.minimum(role, f["id"], amount)
      end)
      |> Remainders.choices(role, Portions.minimum(amount), context)
    else
      valid
    end
  end

  # Resolve at most a few compatible role combinations, never the power
  # set of the pantry. A missing or vetoed garnish disappears. If the
  # only choices have two stars, keep them only when the core needs them.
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
        Map.merge(template, %{roles: roles, flexible: true})
      end
    end
  end

  defp choose_roles(choices, requirements) do
    for {{role, _}, true} <- choices, reduce: Enum.map(choices, &elem(&1, 0)) do
      roles ->
        without = Keyword.delete(roles, role)
        if complete?(without, requirements), do: without, else: roles
    end
  end

  # Resolve conflicts that depend on the actual product, once flavours
  # are known. Reject only a garnish when the rest is still a full dish.
  def finish(%{id: "insalata-cereali"}, [%{role: :quinoa_mix} | _] = parts) do
    Enum.reject(parts, &(&1.role == :corn))
  end

  def finish(%{id: id, required: required}, parts)
      when id in ["fiocchi-freddi", "coppa-frutta", "coppa"] do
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

  def finish(%{id: "frullato-avena"}, parts) do
    if Enum.any?(parts, &(&1.role == :choc_drink)),
      do: Enum.reject(parts, &(&1.role == :cocoa)),
      else: parts
  end

  def finish(_, parts), do: parts

  defp complete?(roles, requirements) do
    Enum.all?(requirements, fn choice ->
      Enum.any?(List.wrap(choice), &Keyword.has_key?(roles, &1))
    end)
  end
end
