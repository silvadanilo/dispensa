defmodule Dispensa.DynamicRecipes.Composer do
  @moduledoc """
  Compose a dish from culinary groups when no tailored technique fits.

  A structure lists the pairs that make sense together: rice with tofu, a
  soup with bread, yogurt with nuts. The pair is the core of the dish. Extras
  are added from what is at home, one per group, only when they agree with
  the rest. A pair that is not listed is never proposed, whatever its macros.

  The rules that keep a combination credible:

  * a lunch or dinner needs taste, from a seasoned component or a dressing;
  * strong cuisines (soy sauce, curry, pesto, salsa) are never mixed;
  * an extra never makes the dish slower or harder than its core;
  * nothing but water is assumed. Directions name only selected products.

  The planner proposes a composition after the tailored techniques.
  """
  alias Dispensa.DynamicRecipes.{Components, Pantry}

  @main ~w(lunch dinner)
  @layouts 16

  @pulses [
    :legume,
    :edamame,
    :lupini,
    :stewed_legume,
    :split_lentils,
    :dry_lentils,
    :dry_split_pulses,
    :dry_beans
  ]
  @tofu [:tofu, :smoked_tofu, :herb_tofu, :tempeh]
  @seconds [:patty, :soy_burger, :microwave_burger, :falafel, :strips]
  @grains [
    :grain,
    :farro,
    :warm_rice,
    :warm_grain,
    :rice,
    :dry_grain,
    :slow_grain,
    :couscous
  ]
  @potatoes [:warm_potatoes, :oven_potatoes, :potatoes]
  @soups [:ready_soup, :soup_mix, :soup]
  @proteins @pulses ++ @tofu ++ @seconds ++ [:curry, :textured_protein, :slices]
  @pasta [:pasta, :fresh_pasta, :small_pasta, :filled_pasta, :gnocchi, :polenta]
  @starches @grains ++
              @potatoes ++
              @pasta ++
              [
                :mash,
                :bread,
                :pan_bread,
                :flatbread,
                :frisella,
                :wrap,
                :crackers,
                :curry_rice,
                :quinoa_mix
              ]
  @vegetables [
    :green_beans,
    :vegetable,
    :fresh_vegetable,
    :raw_vegetable,
    :ready_vegetable,
    :seasoned_vegetable,
    :vegetable_stew,
    :artichokes,
    :frozen_vegetable,
    :frozen_spinach,
    :frozen_mushrooms,
    :seasoned_mushrooms,
    :salad,
    :leaves,
    :tomato,
    :carrot,
    :pickled
  ]
  @dressings [
    :hummus,
    :pesto,
    :ready_sauce,
    :savory_spread,
    :olives,
    :sundried_tomato,
    :soy_sauce,
    :mayo,
    :rich_sauce,
    :salsa,
    :hummus_powder,
    :tahini,
    :tomato_paste,
    :sauce
  ]
  @rich [
    :pesto,
    :ready_sauce,
    :savory_spread,
    :sundried_tomato,
    :mayo,
    :rich_sauce,
    :salsa,
    :sauce,
    :cooking_cream
  ]
  @off_pasta [
    :pickled,
    :leaves,
    :salad,
    :raw_vegetable,
    :carrot,
    :mayo,
    :soy_sauce,
    :salsa,
    :lemon,
    :seeds,
    :savory_seeds
  ]
  @breads [:bread, :pan_bread, :flatbread, :frisella, :wrap]
  # What goes on a dish already served, in the structures that have such a moment.
  @served ~w(piatto completo primo secondo pronto zuppa zuppa-sola)
  @last [
    :oil,
    :lemon,
    :yeast,
    :grated,
    :soy_sauce,
    :seeds,
    :savory_seeds,
    :savory_nuts,
    :mayo,
    :salsa,
    :mustard,
    :ketchup,
    :vinegar,
    :capers
  ]
  @with_soy_sauce @grains ++ @tofu ++ [:edamame, :strips, :textured_protein]
  @nuts [:nuts, :cashews, :pistachios]
  @fruit [:fruit, :fresh_fruit]
  @soup_with_starch ~r/\b(pasta|farro|orzo|cereali|riso|quinoa)\b/u
  @meal_extras [@vegetables, @dressings, [:oil], [:lemon], [:yeast, :savory_seeds, :seeds]]

  # Lunch and dinner structures exist in one variant per effort, so that
  # each keeps a fixed cooking mode as every other technique does.
  @meals [
    %{
      id: "completo",
      cores: [
        {@grains, @pulses ++ @tofu ++ @seconds ++ [:curry, :textured_protein]},
        {[:curry_rice], [:legume, :edamame, :tofu, :tempeh, :strips]},
        {[:quinoa_mix], @tofu ++ @seconds},
        {[:bread, :pan_bread], @pulses ++ @tofu ++ @seconds ++ [:slices, :curry]},
        {[:flatbread], [:legume, :slices, :strips, :herb_tofu, :smoked_tofu, :stewed_legume]},
        {[:frisella], [:legume, :edamame, :lupini, :stewed_legume, :smoked_tofu, :herb_tofu]},
        {[:wrap], [:legume, :edamame, :stewed_legume, :slices] ++ @tofu ++ @seconds},
        {@potatoes, @tofu ++ @seconds ++ [:legume, :stewed_legume]},
        {[:polenta],
         [:legume, :stewed_legume, :tempeh, :strips, :textured_protein, :dry_lentils]},
        {[:pasta, :fresh_pasta],
         @tofu ++
           [:legume, :edamame, :split_lentils, :dry_lentils, :textured_protein, :strips]},
        {[:mash], @tofu ++ @seconds ++ [:legume, :stewed_legume]},
        {[:gnocchi], [:legume, :strips, :smoked_tofu]}
      ],
      extras: @meal_extras,
      # Next to a protein and vegetables the starch is a side, not the dish.
      doses: %{pasta: 80, warm_potatoes: 175}
    },
    %{
      id: "primo",
      cores: [
        {@grains ++
           [:pasta, :fresh_pasta, :gnocchi, :filled_pasta, :polenta, :curry_rice, :quinoa_mix],
         [
           :green_beans,
           :vegetable,
           :ready_vegetable,
           :seasoned_vegetable,
           :vegetable_stew,
           :artichokes,
           :frozen_vegetable,
           :frozen_spinach,
           :frozen_mushrooms,
           :tomato
         ]},
        {[:filled_pasta], [:ready_sauce, :sauce, :pesto, :rich_sauce, :cooking_cream, :oil]},
        {[:pasta, :fresh_pasta],
         [:rich_sauce, :savory_spread, :sundried_tomato, :dried_mushrooms]},
        {[:gnocchi], [:rich_sauce, :savory_spread, :dried_mushrooms]},
        {[:rice, :dry_grain, :slow_grain, :polenta],
         [:ready_sauce, :rich_sauce, :dried_mushrooms, :pesto]},
        {[:frisella, :flatbread, :bread],
         [:seasoned_vegetable, :vegetable_stew, :artichokes, :sundried_tomato]},
        {[:frisella, :flatbread], [:tomato, :hummus, :savory_spread]},
        {[:warm_potatoes, :oven_potatoes, :potatoes],
         [
           :green_beans,
           :vegetable,
           :ready_vegetable,
           :seasoned_vegetable,
           :vegetable_stew,
           :pickled
         ]},
        {[:quinoa_mix], [:tahini, :hummus]}
      ],
      extras: @meal_extras,
      # Without a protein dish the pasta keeps its full serving.
      doses: %{pasta: 100}
    },
    %{
      id: "secondo",
      cores: [{@pulses ++ @tofu ++ @seconds ++ [:textured_protein], @vegetables}],
      extras: [@dressings, [:oil], [:lemon], [:yeast, :savory_seeds, :seeds]]
    },
    %{
      id: "zuppa",
      cores: [
        {@soups,
         [
           :bread,
           :legume,
           :edamame,
           :small_pasta,
           :flatbread,
           :frisella,
           :grain,
           :farro,
           :warm_grain,
           :warm_rice,
           :rice,
           :dry_grain,
           :slow_grain,
           :couscous,
           :split_lentils,
           :tofu,
           :smoked_tofu,
           :crackers
         ]}
      ],
      extras: [
        {[:legume, :edamame], @proteins},
        {[:bread, :crackers], @starches},
        [:savory_seeds, :seeds],
        [:oil],
        [:yeast]
      ],
      # The soup is already a full bowl: starches and proteins complete it.
      doses: %{
        bread: 70,
        flatbread: 80,
        frisella: 60,
        legume: 120,
        edamame: 100,
        grain: 120,
        farro: 120,
        warm_grain: 120,
        warm_rice: 120,
        rice: 45,
        dry_grain: 45,
        slow_grain: 45,
        couscous: 45,
        split_lentils: 50,
        tofu: 120,
        smoked_tofu: 120
      }
    },
    # A large bowl of soup is a meal by itself, although a light one.
    %{
      id: "zuppa-sola",
      efforts: [0, 1],
      cores: [{@soups, [nil]}],
      extras: [[:yeast], [:savory_seeds, :seeds], [:oil]],
      doses: %{ready_soup: 450, soup: 450, soup_mix: 450}
    },
    %{
      id: "pronto",
      efforts: [0, 1],
      cores: [
        {[:ready_meal, :sandwich, :steamed_dumplings],
         [
           nil,
           :legume,
           :edamame,
           :lupini,
           :tofu,
           :smoked_tofu,
           :herb_tofu,
           :salad,
           :leaves,
           :tomato,
           :green_beans
         ]}
      ],
      extras: [
        {[:legume, :edamame], @proteins},
        [:salad, :leaves, :tomato],
        [:savory_seeds, :seeds]
      ]
    },
    %{
      id: "frittata-ceci",
      efforts: [2],
      cores: [
        {[:chickpea_flour],
         [
           :oil,
           :green_beans,
           :vegetable,
           :ready_vegetable,
           :seasoned_vegetable,
           :artichokes,
           :frozen_vegetable,
           :frozen_spinach,
           :frozen_mushrooms,
           :tomato,
           :sundried_tomato
         ]}
      ],
      extras: [[:oil], [:salad, :leaves], [:yeast]]
    }
  ]

  # Sweet dishes and snacks. Doses that differ from a meal are explicit.
  @others [
    %{
      id: "tazza",
      slots: ["breakfast"],
      efforts: [0],
      cores: [
        {[:yogurt], [:fruit, :fresh_fruit, :dried_fruit, :dates, :trail_mix] ++ @nuts},
        {[:yogurt, :coffee_yogurt], [:cookies, :biscuit, :puffed, :crispies]},
        {[:drink, :choc_drink], [:cookies, :biscuit, :puffed]}
      ],
      extras: [
        @fruit ++ [:puree],
        @nuts ++ [:seeds],
        [:crunchy_fruit, :compote, :jam, :fruit_powder]
      ]
    },
    %{
      id: "pane-dolce",
      slots: ["breakfast"],
      efforts: [0],
      cores: [
        {[:sweet_bread, :rusks, :cakes], [:jam, :compote, :sweet_spread, :nut_spread, :peanut]},
        {[:bread], [:nut_spread, :peanut]}
      ],
      extras: [@fruit, [:drink, :orange_juice]]
    },
    %{
      id: "porridge-misto",
      slots: ["breakfast"],
      efforts: [1],
      cores: [
        {[:porridge_mix],
         [:drink, :choc_drink, :yogurt, :puree, :nut_spread, :peanut, :dried_fruit, :seeds] ++
           @fruit ++ @nuts},
        {[:flakes], [:drink, :choc_drink]},
        {[:oats],
         [
           :seeds,
           :pistachios,
           :cashews,
           :dried_fruit,
           :compote,
           :jam,
           :fresh_fruit,
           :choc_drink,
           :crunchy_fruit,
           :fruit_powder
         ]}
      ],
      extras: [
        [:drink],
        @fruit ++ [:puree, :crunchy_fruit, :dried_fruit],
        @nuts ++ [:seeds, :nut_spread, :peanut]
      ],
      doses: %{yogurt: 125}
    },
    %{
      id: "frullato-proteico",
      slots: ["breakfast", "snack"],
      efforts: [0],
      preparation: 10,
      cores: [{[:protein_powder], [:drink, :choc_drink, :yogurt]}],
      extras: [@fruit ++ [:puree, :fruit_powder], [:peanut, :nut_spread, :seeds]],
      doses: %{drink: 250, choc_drink: 250, fruit: 100, peanut: 12, nut_spread: 12}
    },
    %{
      id: "merenda-dolce",
      slots: ["snack"],
      efforts: [0],
      cores: [
        {[:yogurt, :plant_dessert],
         [
           :fruit,
           :fresh_fruit,
           :puree,
           :seeds,
           :trail_mix,
           :dried_fruit,
           :dates,
           :crunchy_fruit,
           :chocolate,
           :cookies,
           :biscuit,
           :puffed,
           :crispies,
           :compote,
           :jam
         ] ++ @nuts},
        {[:coffee_yogurt], [:cookies, :biscuit, :chocolate, :crispies, :puffed] ++ @nuts},
        {@fruit, [:seeds, :choc_cakes, :bar, :sweet_spread, :nut_spread, :peanut] ++ @nuts},
        {[:puree], [:seeds, :trail_mix, :cookies, :biscuit, :puffed, :cereal] ++ @nuts},
        {@nuts, [:dried_fruit, :dates, :crunchy_fruit, :chocolate, :chestnuts, :fruit_juice]},
        {[:cakes, :rusks], [:jam, :compote, :sweet_spread, :nut_spread, :peanut]},
        {[:sweet_bread], [:jam, :compote, :sweet_spread, :nut_spread, :peanut, :chocolate]},
        {[:cookies, :biscuit, :bar], [:drink, :choc_drink, :orange_juice]},
        {[:cookies, :biscuit, :choc_cakes], [:fruit, :fresh_fruit]},
        {[:choc_cakes, :trail_mix], [:drink, :orange_juice]},
        {[:trail_mix], [:fruit, :fresh_fruit]}
      ],
      extras: [@fruit],
      doses: %{yogurt: 150, coffee_yogurt: 150, sweet_bread: 50, cereal: 30, cookies: 30}
    },
    %{
      id: "merenda-salata",
      slots: ["snack"],
      efforts: [0],
      cores: [
        {[:crackers, :cakes, :bread, :frisella], [:hummus, :savory_spread, :hummus_powder]},
        {[:crackers, :bread, :frisella],
         [:lupini, :sundried_tomato, :seasoned_vegetable, :slices, :olives]},
        {[:chips], [:hummus, :hummus_powder, :savory_spread, :salsa]},
        {[:hummus, :hummus_powder], [:carrot, :pickled]},
        {[:lupini], [:olives, :tomato, :carrot, :pickled, :savory_nuts]},
        {[:edamame], [:lemon, :soy_sauce, :savory_seeds]},
        {[:savory_nuts], [:orange_juice, :carrot, :tomato]}
      ],
      extras: [[:tomato, :carrot]],
      doses: %{
        bread: 50,
        frisella: 45,
        lupini: 70,
        edamame: 100,
        tomato: 80,
        seasoned_vegetable: 60,
        slices: 35
      }
    }
  ]

  @efforts [{0, "pronto", "instant", 5}, {1, "veloce", "express", 5}, {2, "calma", "cook", 12}]

  @templates (for {spec, efforts} <-
                    Enum.map(@meals, &{Map.put(&1, :slots, @main), &1[:efforts] || [0, 1, 2]}) ++
                      Enum.map(@others, &{&1, &1.efforts}),
                  {effort, suffix, mode, minutes} <- @efforts,
                  effort in efforts do
                spec
                |> Map.merge(%{
                  id: "c-#{spec.id}-#{suffix}",
                  structure: spec.id,
                  effort: effort,
                  mode: if(spec[:preparation], do: "cook", else: mode),
                  minutes: spec[:preparation] || minutes,
                  total: spec[:preparation] || 5,
                  roles: [],
                  flexible: true
                })
                |> Map.put_new(:doses, %{})
              end)

  def all, do: @templates

  @doc "Every core pair written in the grammar, for tests and documentation."
  def cores do
    for %{structure: id, cores: cores} <- @templates,
        {left, right} <- cores,
        a <- left,
        b <- right,
        uniq: true,
        do: {id, a, b}
  end

  @doc """
  The combinations of roles this pantry supports. Each keeps the actual time
  of its components. Products are then chosen by the shared generator.
  """
  def layouts(template, groups, context) do
    viable = viable(template, groups, context)
    use_roles = if context.use_food, do: context.use_roles

    found =
      for {left, right} <- template.cores,
          a <- left,
          is_map_key(viable, a),
          b <- right,
          is_nil(b) or is_map_key(viable, b),
          core = Enum.reject([a, b], &is_nil/1),
          effort(core) == template.effort,
          agree?(core),
          garnish =
            &garnish(core, template, Map.drop(viable, &1), use_roles, context.max_total),
          attempts = attempts(core, garnish, template),
          roles <- Enum.take(attempts, 1),
          is_nil(use_roles) or Enum.any?(roles, &(&1 in use_roles)) do
        {core, roles, attempts}
      end

    found
    |> Enum.uniq_by(fn {_, roles, _} -> Enum.sort(roles) end)
    |> Enum.sort_by(fn {_, roles, _} -> -Enum.count(roles, &viable[&1].urgent) end)
    |> Enum.take(@layouts)
    |> Enum.map(fn {core, roles, attempts} ->
      template
      |> Map.drop([:cores, :extras])
      |> Map.merge(%{
        roles: doses(template, roles),
        fallbacks: attempts |> Enum.drop(1) |> Enum.map(&doses(template, &1)),
        core: core,
        total: total(roles, template.minutes)
      })
    end)
  end

  defp doses(template, roles), do: Enum.map(roles, &{&1, dose(template, &1)})

  # The product filling an extra can clash with the core, such as a mango and
  # curry spread on pasta. One more product at home must not lose the dish:
  # choose the extras again without the one that clashes.
  # Lazy, because most dishes work with the first choice.
  defp attempts(core, garnish, template) do
    [:first, :without_one, :without_all]
    |> Stream.flat_map(fn step ->
      first = garnish.([])
      extras = first -- core

      case step do
        :first -> [first]
        :without_one -> Enum.map(extras, &garnish.([&1]))
        :without_all -> [garnish.(extras)]
      end
    end)
    |> Stream.uniq()
    |> Stream.reject(&(template.slots == @main and taste(&1) < 2))
  end

  # One entry per role available in a sufficient quantity. A poorly rated
  # garnish is not worth adding, a poorly rated core remains possible.
  defp viable(template, groups, context) do
    roles =
      template.cores
      |> Enum.flat_map(fn {left, right} -> left ++ right end)
      |> Kernel.++(Enum.flat_map(template.extras, &elem(extra(&1), 0)))
      |> Enum.uniq()

    for role <- roles,
        is_map_key(groups, role),
        options = Pantry.options(template, groups, role, dose(template, role), context),
        options != [],
        into: %{} do
      liked =
        Enum.any?(options, fn {f, _} ->
          f["id"] == context.use_food or context.ratings[f["id"]] != 2
        end)

      urgent =
        Enum.any?(options, fn {f, _} ->
          expiry = context.expiries[f["id"]]
          is_integer(expiry) and expiry in context.day..(context.day + 2)
        end)

      {role, %{liked: liked, urgent: urgent}}
    end
  end

  defp garnish(core, template, viable, use_roles, limit) do
    allowed = max(Enum.max(Enum.map(core, &Components.fetch!(&1).total)), 6)

    Enum.reduce(template.extras, core, fn entry, roles ->
      {group, covered_by} = extra(entry)

      # A dish already covering the group needs no second item of it.
      if Enum.any?(roles, &(&1 in covered_by)) do
        roles
      else
        group
        |> Enum.filter(fn role ->
          c = Components.fetch!(role)

          is_map_key(viable, role) and viable[role].liked and c.effort <= template.effort and
            c.total <= allowed and (is_nil(limit) or c.total <= limit) and
            agree?([role | roles]) and not redundant?(role, roles)
        end)
        |> Enum.min_by(&{use_roles == nil or &1 not in use_roles, not viable[&1].urgent}, fn ->
          nil
        end)
        |> case do
          nil -> roles
          role -> roles ++ [role]
        end
      end
    end)
  end

  defp extra({_, _} = group), do: group
  defp extra(group), do: {group, group}

  # Boiling pasta while browning tofu is more than a quick dish.
  defp effort(core) do
    efforts = Enum.map(core, &Components.fetch!(&1).effort)
    if Enum.count(efforts, &(&1 == 1)) > 1, do: 2, else: Enum.max(efforts)
  end

  defp total(roles, minutes) do
    longest = roles |> Enum.map(&Components.fetch!(&1).total) |> Enum.max()
    max(longest, minutes)
  end

  defp agree?(roles) do
    roles
    |> Enum.map(&Components.fetch!(&1).cuisine)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> length() <= 1
  end

  # A saucy dish needs no second sauce, a rich dressing needs no oil. Raw
  # leaves, pickles or mayonnaise do not belong on hot pasta. Soy sauce goes
  # with rice, tofu and pulses eaten like edamame, not on bread.
  defp redundant?(role, roles) do
    (role in @dressings and
       Enum.any?(roles, &(Components.fetch!(&1).saucy or &1 in @dressings))) or
      (role in [:oil, :lemon] and Enum.any?(roles, &(&1 in @rich))) or
      (role in @off_pasta and Enum.any?(roles, &(&1 in @pasta))) or
      (role == :soy_sauce and
         (Enum.any?(roles, &(&1 in @breads)) or not Enum.any?(roles, &(&1 in @with_soy_sauce))))
  end

  defp taste(roles), do: roles |> Enum.map(&Components.fetch!(&1).taste) |> Enum.sum()
  defp dose(template, role), do: template.doses[role] || Components.fetch!(role).dose

  @doc "Reject conflicts that depend on the product rather than on its role."
  def compatible?(parts) do
    labels = Map.new(parts, &{&1.role, &1.label})
    flavours = Map.new(parts, &{&1.role, &1.flavour})
    cocoa = Enum.any?(parts, &cocoa?/1)

    not (flavours[:yogurt] == :fruit and cocoa) and
      not (cocoa and (labels[:orange_juice] != nil or labels[:fruit_juice] != nil)) and
      not (Enum.count(parts, &cocoa?/1) > 1) and
      labels[:legume] not in List.wrap(flavours[:pasta]) and
      not (Enum.any?(parts, &(&1.role in @soups and &1.label =~ @soup_with_starch)) and
             Enum.any?(parts, &(&1.role in (@grains ++ @pasta)))) and
      not (is_map_key(labels, :savory_spread) and
             (is_map_key(labels, :curry_rice) or is_map_key(labels, :curry))) and
      not (labels[:savory_spread] == "crema al mango e curry" and
             Enum.any?(
               parts,
               &(&1.role in [:pasta, :fresh_pasta, :gnocchi, :polenta, :filled_pasta, :tomato])
             )) and
      Enum.uniq_by(parts, & &1.label) == parts
  end

  defp cocoa?(%{role: role}) when role in [:chocolate, :choc_drink, :choc_cakes, :cocoa], do: true
  defp cocoa?(%{flavour: :cocoa_or_coffee}), do: true
  defp cocoa?(%{label: label}), do: label =~ ~r/cioccolato|cacao/u

  @doc "Title and directions from the selected products, in order."
  def directions(template, labels) do
    roles = Keyword.keys(template.roles)
    [main | rest] = roles
    shown = Enum.reject(rest, &(&1 in [:oil, :lemon, :yeast]))
    names = Enum.map(shown, &Components.title(&1, labels[&1]))
    title = Components.main_title(main, labels[main])
    link = if title =~ " con ", do: ", più ", else: " con "
    name = if names == [], do: title, else: title <> link <> join(names)

    {last, first} = Enum.split_with(roles, &(&1 in @last and template.structure in @served))
    prepare = &Components.prep(&1, labels[&1])
    # Overnight soaking must come before cooking any of the accompaniments.
    first = Enum.sort_by(first, &(&1 != :dry_beans))
    steps = Enum.map(first, prepare) ++ finish(template, roles, labels) ++ Enum.map(last, prepare)
    {capitalize(name), steps}
  end

  # The closing sentence names what is in the dish and nothing else.
  defp finish(%{structure: structure}, roles, labels) do
    cond do
      match?([_], roles) and structure != "zuppa-sola" ->
        ["Servi subito."]

      :gazpacho in roles ->
        ["Servi il gazpacho freddo con il resto a parte."]

      :avocado in roles and :wrap not in roles ->
        ["Aggiungi i cubetti di avocado solo al momento di servire."]

      :wrap in roles ->
        ["Farcisci la piadina con gli ingredienti preparati, arrotolala e servi subito."]

      structure in ["zuppa", "zuppa-sola"] ->
        [soup(roles, labels)]

      structure == "frittata-ceci" ->
        [
          "Incorpora il resto alla pastella, versala in una padella antiaderente o in una teglia con carta forno e cuoci bene su entrambi i lati, finché è soda e dorata."
        ]

      structure == "frullato-proteico" ->
        ["Frulla o mescola tutto fino a ottenere un composto liscio e bevilo subito."]

      structure == "porridge-misto" ->
        ["Trasferisci in una ciotola e completa con gli ingredienti rimasti."]

      structure in ["tazza", "pane-dolce", "merenda-dolce", "merenda-salata"] ->
        ["Componi al momento di servire, così ogni ingrediente mantiene la sua consistenza."]

      Enum.any?(roles, &(&1 in [:pasta, :fresh_pasta, :gnocchi, :filled_pasta])) ->
        ["Riunisci tutto in padella o in una ciotola, mescola e servi subito."]

      :bread in roles or :pan_bread in roles ->
        ["Farcisci il pane con il resto, oppure servilo accanto."]

      base = Enum.find(roles, &(&1 in [:flatbread, :frisella])) ->
        ["Distribuisci il resto sulla base (#{labels[base]}) e servi subito."]

      true ->
        ["Riunisci tutto nel piatto e servi."]
    end
  end

  # Bread stays beside the bowl, the rest goes in it.
  defp soup(roles, labels) do
    {side, inside} =
      (roles -- (@soups ++ @last))
      |> Enum.split_with(&(&1 in (@breads ++ [:crackers])))

    names = fn roles -> join(Enum.map(roles, &Components.title(&1, labels[&1]))) end

    case {inside, side} do
      {[], []} -> "Versa la zuppa calda in una ciotola."
      {[], side} -> "Versa la zuppa calda in una ciotola e accompagnala con #{names.(side)}."
      {inside, []} -> "Unisci alla zuppa calda #{names.(inside)}."
      _ -> "Unisci alla zuppa calda #{names.(inside)} e accompagna con #{names.(side)}."
    end
  end

  defp join([one]), do: one

  defp join(many) do
    {last, rest} = List.pop_at(many, -1)
    Enum.join(rest, ", ") <> " e " <> last
  end

  defp capitalize(<<first::utf8, rest::binary>>), do: String.upcase(<<first::utf8>>) <> rest
end
