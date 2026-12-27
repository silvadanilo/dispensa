defmodule Dispensa.DynamicRecipes.Templates do
  @moduledoc """
  A technique fixes the roles, base serving, active time and compatible
  products. The order of the roles is part of the persisted variant ID.
  """
  alias Dispensa.DynamicRecipes.{Components, PantryInstructions}

  @main ~w(lunch dinner)
  @templates [
    # The weekly planner uses these complete. Only a pantry request
    # may omit optional roles or choose the reviewed alternatives.
    %{
      id: "insalata-patate",
      slots: @main,
      mode: "instant",
      minutes: 5,
      total: 10,
      roles: [warm_potatoes: 250, legume: 150, green_beans: 130, lemon: 12],
      required: [
        :warm_potatoes,
        [:legume, :edamame],
        [:green_beans, :tomato, :lemon, :tahini, :pesto, :hummus]
      ],
      flexible: true
    },
    %{
      id: "panino-burger",
      slots: @main,
      mode: "express",
      minutes: 5,
      total: 15,
      roles: [bread: 110, soy_burger: 110, hummus: 50, tomato: 90, leaves: 35],
      required: [:bread, :soy_burger, [:hummus, :tomato, :leaves]],
      flexible: true
    },
    %{
      id: "patate-legumi",
      slots: @main,
      mode: "cook",
      minutes: 12,
      total: 40,
      roles: [potatoes: 300, legume: 160, sauce: 150, soffritto: 35, oil: 8],
      required: [:potatoes, [:legume, :dry_chunks], [:sauce, :oil, :soffritto]],
      flexible: true
    },
    %{
      id: "panino-hummus",
      slots: @main,
      mode: "instant",
      minutes: 5,
      total: 5,
      roles: [bread: 125, hummus: 100, tomato: 90, carrot: 75, leaves: 25],
      required: [:bread, :hummus],
      flexible: true
    },
    %{
      id: "pasta-hummus",
      slots: @main,
      mode: "express",
      minutes: 5,
      total: 20,
      roles: [pasta: 95, hummus: 75, tomato: 90, lemon: 8],
      required: [:pasta, :hummus],
      flexible: true
    },
    %{
      id: "riso-legumi",
      slots: @main,
      mode: "cook",
      minutes: 10,
      total: 30,
      roles: [rice: 85, legume: 150, vegetable: 140, sauce: 120, soffritto: 35, oil: 8],
      required: [:rice, :legume],
      flexible: true
    },
    %{
      id: "mele-calde",
      slots: ["snack"],
      mode: "cook",
      minutes: 7,
      total: 12,
      roles: [fruit: 160, nuts: 18, drink: 90],
      required: [:fruit, :nuts],
      flexible: true
    },
    %{
      id: "riso-mais",
      slots: @main,
      mode: "instant",
      minutes: 5,
      total: 7,
      roles: [warm_rice: 200, legume: 150, corn: 100, tahini: 20, lemon: 12]
    },
    %{
      id: "gallette",
      slots: ["snack"],
      mode: "instant",
      minutes: 3,
      total: 3,
      roles: [cakes: 40, peanut: 22, jam: 25]
    },
    %{
      id: "yogurt",
      slots: ["breakfast"],
      mode: "instant",
      minutes: 3,
      total: 3,
      roles: [yogurt: 200, cereal: 65, fruit: 100]
    },
    %{
      id: "bowl",
      slots: @main,
      mode: "instant",
      minutes: 5,
      total: 5,
      roles: [grain: 160, pulse: 140, tomato: 100, hummus: 50]
    },
    %{
      id: "pane-frutta",
      slots: ["breakfast"],
      mode: "instant",
      minutes: 4,
      total: 4,
      roles: [sweet_bread: 90, peanut: 25, fruit: 100, drink: 200]
    },
    %{
      id: "insalata-cereali",
      slots: @main,
      mode: "instant",
      minutes: 5,
      total: 5,
      roles: [grain: 240, legume: 160, tomato: 120, lemon: 12, oil: 7]
    },
    %{
      id: "insalata-farro",
      slots: @main,
      mode: "instant",
      minutes: 5,
      total: 5,
      roles: [farro: 250, legume: 150, green_beans: 100, olives: 25, lemon: 12, oil: 7]
    },
    %{
      id: "panino-edamame",
      slots: @main,
      mode: "instant",
      minutes: 5,
      total: 5,
      roles: [bread: 130, edamame: 130, leaves: 30, tomato: 100, lemon: 12, oil: 10]
    },
    %{
      id: "crema-legumi",
      slots: ["snack"],
      mode: "instant",
      minutes: 5,
      total: 5,
      roles: [legume: 125, carrot: 80, lemon: 10, oil: 4, bread: 45]
    },
    %{
      id: "tartine",
      slots: ["snack"],
      mode: "instant",
      minutes: 4,
      total: 4,
      roles: [bread: 60, hummus: 65, tomato: 80]
    },
    %{
      id: "porridge",
      slots: ["breakfast"],
      mode: "cook",
      minutes: 8,
      total: 15,
      roles: [oats: 65, drink: 240, fruit: 110, peanut: 18]
    },
    %{
      id: "tofu-strapazzato",
      slots: ["breakfast"],
      mode: "cook",
      minutes: 8,
      total: 15,
      roles: [tofu: 150, bread: 100, tomato: 100, oil: 7]
    },
    %{
      id: "biscotti",
      slots: ["snack"],
      mode: "cook",
      minutes: 8,
      total: 30,
      roles: [oats: 40, banana: 80, nuts: 14]
    },
    %{
      id: "french-toast",
      slots: ["snack"],
      mode: "cook",
      minutes: 8,
      total: 12,
      roles: [sweet_bread: 65, banana: 60, drink: 35, nuts: 10, oil: 4]
    },
    %{
      id: "pastina-legumi",
      slots: @main,
      mode: "express",
      minutes: 5,
      total: 20,
      roles: [small_pasta: 60, legume: 170, oil: 8],
      required: [:small_pasta, :legume],
      flexible: true
    },
    %{
      id: "pasta-cremosa",
      slots: @main,
      mode: "express",
      minutes: 5,
      total: 20,
      roles: [pasta: 90, vegetable: 150, cooking_cream: 50],
      required: [:pasta, :vegetable, :cooking_cream],
      flexible: true
    },
    %{
      id: "pasta-legumi",
      slots: @main,
      mode: "cook",
      minutes: 10,
      total: 25,
      roles: [pasta: 90, legume: 140, sauce: 150, soffritto: 40, oil: 8]
    },
    %{
      id: "pasta-ragu",
      slots: @main,
      mode: "cook",
      minutes: 12,
      total: 30,
      roles: [pasta: 90, tofu: 130, sauce: 160, soffritto: 45, oil: 8]
    },
    %{
      id: "pasta-pesto",
      slots: @main,
      mode: "express",
      minutes: 5,
      total: 20,
      roles: [pasta: 100, pesto: 40, tomato: 125]
    },
    %{
      id: "riso-tofu",
      slots: @main,
      mode: "cook",
      minutes: 12,
      total: 30,
      roles: [rice: 85, tofu: 150, vegetable: 160, peanut: 20, soy_sauce: 10, lemon: 10]
    }
  ]

  def all, do: @templates ++ Dispensa.DynamicRecipes.Preparations.all()

  # Compatibility classes are kept separate until after the candidate cap.
  @flavour_roles [:yogurt, :cereal, :trail_mix, :pasta, :grain]

  def flavour(role, %{"id" => id} = f) when role in @flavour_roles do
    {base_foods, base_flavours} = base_flavours()

    case Map.fetch(base_foods, id) do
      {:ok, ^f} ->
        case Map.fetch(base_flavours, {role, id}) do
          {:ok, val} -> val
          :error -> compute_flavour(role, f)
        end

      _ ->
        compute_flavour(role, f)
    end
  end

  def flavour(role, f) when role in @flavour_roles, do: compute_flavour(role, f)
  def flavour(_, _), do: :plain

  defp base_flavours do
    Dispensa.Kitchen.catalog_index({__MODULE__, :base_flavours}, fn foods ->
      groups = Dispensa.DynamicRecipes.Ingredients.group(foods, %{}, true)

      for role <- @flavour_roles,
          {f, _} <- Map.get(groups, role, []),
          into: %{},
          do: {{role, f["id"]}, compute_flavour(role, f)}
    end)
  end

  defp compute_flavour(:yogurt, f) do
    if Regex.match?(
         ~r/\b(mango|frutti di bosco|pesca|maracuja)\b/iu,
         f["name"] <> " " <> f["ingredients"]
       ),
       do: :fruit,
       else: :plain
  end

  defp compute_flavour(role, f) when role in [:cereal, :trail_mix] do
    if Regex.match?(
         ~r/\b(cacao|cioccolat\w*|caff[eè]|fondente)\b/iu,
         f["name"] <> " " <> f["ingredients"]
       ),
       do: :cocoa_or_coffee,
       else: :plain
  end

  defp compute_flavour(:pasta, f) do
    description = String.downcase(f["name"] <> " " <> f["ingredients"])

    Enum.filter(
      ~w(ceci lenticchie cannellini borlotti piselli fave) ++ ["fagioli neri", "fagioli rossi"],
      &String.contains?(description, &1)
    )
  end

  # "Pronto" alone can still mean a precooked pouch to reheat. Keep
  # it distinct from steamed grains where cold use has been checked.
  defp compute_flavour(:grain, f) do
    case String.downcase(f["name"]) do
      "bontà pronte, tre cereali" -> :reheat
      "avena pronta da gustare" -> :plain
      "orzo pronto da gustare" -> :plain
      name -> if Regex.match?(~r/\bpront[oa]\b/u, name), do: :reheat, else: :plain
    end
  end

  # Apply constraints on a single role before shortlisting products.
  def accepts?(id, :cooking_cream, label) when id in ["lasagne-legumi", "lasagne-zucca"],
    do: not String.contains?(label, "cocco")

  def accepts?(id, :patty, label) when id in ["bun-burger", "burger-cipolle-croccanti"],
    do: label =~ "burger"

  def accepts?("c-" <> _, :vegetable, label), do: label == "broccoli"
  def accepts?("c-" <> _, :tofu, label), do: label == "tofu"

  def accepts?("crema-cacao", :fruit, fruit),
    do: fruit in ["banana", "lamponi freschi", "fragole", "mirtilli"]

  def accepts?("legumi-sugo", :ready_sauce, label), do: label != "ragù alla bolognese vegan"
  def accepts?("insalata-pesto", :legume, label), do: label not in ["fagioli neri", "piselli"]
  def accepts?("tacos-croccanti", :legume, label), do: label not in ["piselli", "fave"]
  def accepts?("bowl-kimchi", :grain, grain), do: grain in ["basmati", "quinoa"]
  def accepts?("zuppa", :nuts, nuts), do: nuts in ["mandorle", "nocciole", "noci"]
  def accepts?("pasta-tofu", :tofu, label), do: label == "tofu"
  def accepts?("pane-pomodoro", :bread, bread), do: not String.contains?(bread, "morbido")

  def accepts?("porridge", :fruit, fruit),
    do: fruit not in ["uva", "ananas", "ananas fresco", "kiwi", "anguria"]

  def accepts?("mele-calde", :fruit, fruit), do: fruit == "mela"
  def accepts?("pane-caldo", :fruit, fruit), do: fruit in ["mela", "banana", "pere"]

  def accepts?(id, :fruit, fruit) when id in ["frullato", "frullato-avena"],
    do: fruit != "banana"

  def accepts?(id, :vegetable, label)
      when id in [
             "tempeh-contorno",
             "burger-contorno",
             "pasta-limone",
             "pasta-cremosa",
             "cereali-verdure"
           ],
      do: label == "broccoli"

  # Their directions speak of potatoes, and sweet ones want other company.
  def accepts?(_, :potatoes, label), do: label != "patate dolci"
  def accepts?("crema-legumi", :legume, pulse), do: pulse in ["ceci", "cannellini"]
  def accepts?("french-toast", :sweet_bread, bread), do: not String.contains?(bread, "morbido")
  def accepts?(_, _, _), do: true

  def compatible?("yogurt", [%{flavour: :fruit}, %{flavour: :cocoa_or_coffee} | _]), do: false

  def compatible?("frutta-croccante", [
        %{label: "lamponi freschi"},
        %{flavour: :cocoa_or_coffee} | _
      ]),
      do: false

  def compatible?("pasta-legumi", [pasta, pulse | _]), do: pulse.label not in pasta.flavour
  def compatible?("pasta-hummus", [pasta | _]), do: "ceci" not in pasta.flavour

  def compatible?("coppa-frutta", [%{role: :coffee_yogurt}, fruit | _]),
    do: fruit.label == "banana"

  def compatible?("insalata-cereali", [%{role: :quinoa_mix}, %{label: "piselli"} | _]),
    do: false

  def compatible?(_, _), do: true

  def version(%{id: family}, [_, %{role: :fruit} | _])
      when family in ["coppa-frutta", "saraceno"] do
    2
  end

  def version(%{structure: _}, _), do: 1
  def version(template, [%{flavour: :reheat} | _]), do: Map.get(template, :version, 1) + 1
  def version(template, _), do: Map.get(template, :version, 1)

  # In these dishes one waits for the pasta, so one that boils in less time is
  # worth as much on the total. A ragù takes longer than any pasta.
  @pasta_waits ~w(pasta-carciofi pasta-cremosa pasta-hummus pasta-legumi pasta-limone pasta-pesto
    pasta-pomodoro pasta-tofu)

  @doc "Minutes of the dish made with these foods."
  def total(%{id: "legumi-sugo"}, [_, %{role: :sauce} | _]), do: 25

  def total(%{id: id} = template, [%{role: :pasta} = pasta | _]) when id in @pasta_waits,
    do: template.total + timing(pasta).minutes - Components.fetch!(:pasta).total

  def total(%{structure: _} = template, parts),
    do: parts |> Enum.map(&timing/1) |> Components.together() |> max(template.minutes)

  def total(template, [%{flavour: :reheat} | _]), do: template.total + 2
  def total(template, _), do: template.total

  # The label can be more generic than the product: "verdure miste" for green
  # beans. The name decides how long it cooks.
  defp timing(%{role: role, label: label, name: name} = part) do
    %{
      minutes: part[:minutes] || Components.minutes(role, "#{name} #{label}"),
      cut: Components.fetch!(role).cut
    }
  end

  @doc "The least a dish of this kind can take, before its foods are chosen."
  def least(%{id: id} = template) when id in @pasta_waits,
    do: template.total + Components.least(:pasta) - Components.fetch!(:pasta).total

  def least(template), do: template.total

  def build(template, id, parts) do
    {name, steps} =
      cond do
        template[:directions] ->
          template.directions

        template[:flexible] ->
          labels = Map.new(parts, &{&1.role, &1.label})
          PantryInstructions.build(template, labels)

        true ->
          instructions(template.id, Enum.map(parts, & &1.label))
      end

    steps =
      if hd(parts).flavour == :reheat and not is_map_key(template, :structure) do
        [
          "Scalda il cereale precotto secondo le istruzioni della confezione prima di comporre il piatto."
          | steps
        ]
      else
        steps
      end

    %{
      "id" => id,
      "template" => template.id,
      "name" => name,
      "slots" => template.slots,
      "items" => Map.new(parts, &{&1.id, &1.amount}),
      "mode" => template.mode,
      "minutes" => template.minutes,
      "total" => total(template, parts),
      "steps" => steps,
      "pizza" => template.id in ["marinara", "marinara-orto", "piadipizza"]
    }
    |> then(&if(template[:structure], do: Map.put(&1, "composed", true), else: &1))
    |> Map.merge(details(template))
    |> Dispensa.Portions.link_products(parts)
    |> Dispensa.DynamicRecipes.Remainders.attach(parts)
  end

  @doc "What a technique says of its work beyond the minutes, as a recipe writes it."
  def details(template),
    do: for(key <- [:hands, :chill, :tools], v = template[key], into: %{}, do: {"#{key}", v})

  defp instructions("insalata-cereali", [grain, pulse, _, _, _]) do
    {"Insalata di #{grain} e #{pulse} con pomodorini al limone",
     [
       "Usa #{grain} e legumi già cotti e pronti da mangiare. Sgocciola i legumi e sgrana il cereale.",
       "Lava i pomodorini e tagliali in quarti. Schiacciane alcuni nella ciotola, poi emulsiona il loro succo con olio e succo di limone.",
       "Mescola i legumi nel condimento, aggiungi il cereale e completa con gli spicchi rimasti."
     ]}
  end

  defp instructions("riso-mais", [rice, pulse, _, tahini, _]) do
    {"#{String.capitalize(rice)} con #{pulse}, mais e #{tahini} al limone",
     [
       "Scalda il riso già precotto seguendo le istruzioni della confezione. Sgranalo con una forchetta.",
       "Sgocciola il mais e i legumi già pronti. Lavora la tahina con il succo di limone, poi diluiscila con poca acqua tiepida fino a ottenere una crema liscia.",
       "Distribuisci il mais e i legumi sul riso caldo e condisci a filo con la crema di sesamo."
     ]}
  end

  defp instructions("gallette", [cakes, _, jam]) do
    {"#{String.capitalize(cakes)} con crema di arachidi e #{jam}",
     [
       "Mescola la crema di arachidi fino a renderla omogenea. Stendila sulle gallette in uno strato sottile.",
       "Distribuisci la confettura a piccole cucchiaiate sullo strato di crema. Servi subito, prima che le gallette perdano croccantezza."
     ]}
  end

  defp instructions("yogurt", [base, cereal, fruit]) do
    {"#{String.capitalize(base)}, #{cereal} e #{fruit}",
     [
       PantryInstructions.fruit(fruit),
       "Versa la base di soia in una ciotola, distribuisci la frutta e aggiungi i cereali solo al momento di servire."
     ]}
  end

  defp instructions("bowl", [grain, pulse, _, hummus | extra]) do
    legumes = if extra == [], do: pulse, else: "#{pulse}, edamame"

    {"Bowl di #{grain}, #{legumes} e #{hummus}",
     [
       "Usa #{grain} e legumi già cotti. Sgocciola i legumi e sgrana il cereale con una forchetta.",
       "Lava e taglia i pomodorini. Ammorbidisci l’hummus con poca acqua e mescolalo ai legumi. Servi sul cereale con i pomodorini."
     ]}
  end

  defp instructions("pane-frutta", [bread, _, fruit, drink]) do
    prep =
      case fruit do
        "banana" -> "Sbuccia la banana e ricava delle fette sottili in diagonale."
        "mela" -> "Lava la mela, togli il torsolo e affettala finemente con la buccia."
        "lamponi freschi" -> "Sciacqua i lamponi e asciugali senza schiacciarli."
        _ -> PantryInstructions.fruit(fruit)
      end

    {"#{String.capitalize(bread)} con crema di arachidi, #{fruit} e bevanda di #{drink}",
     [
       prep,
       "Mescola la crema di arachidi e stendila sul pane fino ai bordi. Disponi la frutta in uno strato uniforme, premendo appena per farla aderire.",
       "Taglia le fette a metà e servile con un bicchiere di bevanda di #{drink}."
     ]}
  end

  defp instructions("tartine", [bread, hummus, _]) do
    {"Tartine di #{bread} con #{hummus} e pomodorini",
     [
       "Lava i pomodorini, tagliali a spicchi e lasciali scolare. Riduci il pane in piccoli triangoli.",
       "Distribuisci l’hummus sulle tartine formando un incavo con il dorso di un cucchiaino. Aggiungi i pomodorini solo al momento di servire per mantenere il pane asciutto."
     ]}
  end

  defp instructions("crema-legumi", [pulse, _, _, _, bread]) do
    {"Crema di #{pulse} al limone con carote e #{bread}",
     [
       "Sgocciola i #{pulse} già cotti. Schiacciali con la forchetta insieme al succo di limone, lasciando qualche pezzetto intero.",
       "Incorpora l’olio e poca acqua alla volta fino a ottenere una crema densa. Lava e spunta le carote, tagliale a bastoncini e servile con strisce di pane da intingere nella crema."
     ]}
  end

  defp instructions("panino-edamame", [bread, _, leaves, _, _, _]) do
    {"Panino con edamame al limone, pomodorini e #{leaves} (#{bread})",
     [
       "Sgocciola gli edamame già cotti e sgusciati. Schiacciali grossolanamente con una forchetta, poi condiscili con olio e succo di limone.",
       "Lava i pomodorini, tagliali a fettine e scolali. Fodera il pane con #{leaves} già pronta da mangiare, che trattiene i succhi.",
       "Distribuisci il composto di edamame sul pane, premilo leggermente e aggiungi i pomodorini. Chiudi il panino e taglialo in due."
     ]}
  end

  defp instructions("insalata-farro", [_, pulse, _, _, _, _]) do
    {"Insalata di farro e #{pulse} con fagiolini e olive al limone",
     [
       "Usa farro, legumi e fagiolini già cotti e pronti da mangiare. Sgocciola le verdure e i legumi e taglia i fagiolini in pezzi corti.",
       "Trita grossolanamente le olive denocciolate. In un’insalatiera emulsiona l’olio con il succo di limone, unisci le olive e fai insaporire i legumi nel condimento.",
       "Sgrana il farro e incorporalo insieme ai fagiolini, mescolando dal basso per mantenere interi i legumi."
     ]}
  end

  defp instructions("porridge", [_, drink, fruit, _]) do
    {"Porridge con bevanda di #{drink}, #{fruit} e crema di arachidi",
     [
       PantryInstructions.warm_fruit(fruit),
       "Tosta brevemente i fiocchi in un pentolino. Versa la bevanda di #{drink} e cuoci a fuoco dolce per il tempo indicato sulla confezione. Mescola finché i fiocchi sono morbidi e aggiungi acqua se serve.",
       "Stempera la crema di arachidi con un cucchiaio di porridge caldo. Distribuiscila in superficie e completa con la frutta."
     ]}
  end

  defp instructions("tofu-strapazzato", [tofu, bread, _, _]) do
    {"#{String.capitalize(tofu)} strapazzato con pomodorini e #{bread}",
     [
       "Lava i pomodorini, tagliali a metà e falli appassire con l’olio in padella. Schiacciane alcuni per ricavare un fondo di cottura.",
       "Tampona il tofu, sbriciolalo grossolanamente e fallo insaporire nel fondo mescolando. Segui i tempi della confezione e lascia dorare i bordi.",
       "Tosta il pane e distribuisci sopra il tofu e i pomodorini appena prima di servire."
     ]}
  end

  defp instructions("biscotti", [_, _, nuts]) do
    {"Biscotti morbidi di banana, avena e #{nuts}",
     [
       "Scalda il forno statico a 180 °C. Trita le #{nuts}. Pesa la polpa di banana matura e schiacciala con una forchetta.",
       "Mescola la polpa con i fiocchi e metà delle #{nuts}. Lascia idratare per 5 minuti, poi forma piccoli dischi sottili su carta forno.",
       "Premi le #{nuts} rimaste sulla superficie. Cuoci per circa 15 minuti, finché i bordi sono dorati, e lascia intiepidire."
     ]}
  end

  defp instructions("french-toast", [bread, _, drink, nuts, _]) do
    {"French toast di #{bread} con banana, bevanda di #{drink} e #{nuts}",
     [
       "Trita le #{nuts}. Sbuccia una banana matura e pesa la polpa. Tagliane metà a fettine e schiaccia il resto fino a ottenere una purea.",
       "Mescola la purea con la bevanda di #{drink}. Passa rapidamente le fette di pane nel composto sui due lati senza inzupparle.",
       "Ungi una padella antiaderente con l’olio. A fuoco medio fai dorare le fette su entrambi i lati. Scalda accanto al pane la banana a fettine con l’eventuale crema rimasta e completa con le #{nuts}."
     ]}
  end

  defp instructions("pasta-ragu", [pasta, tofu, _, aromatic, _]) do
    start =
      if aromatic == "pasta aromatica",
        do:
          "Sciogli la pasta aromatica con l’olio e un cucchiaio d’acqua in padella a fuoco dolce.",
        else:
          "Trita gli ortaggi del soffritto se sono interi, poi falli appassire in una padella larga con l’olio secondo la confezione."

    {"#{String.capitalize(pasta)} al ragù di #{tofu}",
     [
       "Tampona il tofu e sbriciolalo finemente. #{start}",
       "Sposta il soffritto ai bordi e rosola il tofu al centro, lasciandolo dorare prima di muoverlo. Unisci il pomodoro e lascia sobbollire finché il ragù si addensa, rispettando la cottura indicata per il tofu.",
       "Pesa la pasta a secco e cuocila a parte secondo la confezione. Scolala al dente e saltala nel ragù con poca acqua di cottura."
     ]}
  end

  defp instructions("pasta-legumi", [pasta, pulse, _, aromatic, _]) do
    start =
      if aromatic == "pasta aromatica",
        do:
          "Sciogli la pasta aromatica con l’olio e un cucchiaio d’acqua in padella a fuoco dolce.",
        else:
          "Trita gli ortaggi del soffritto se sono interi e falli appassire nell’olio seguendo le istruzioni della confezione."

    {"#{String.capitalize(pasta)} con crema di #{pulse} al pomodoro",
     [
       "Pesa la pasta a secco e i legumi già cotti dopo averli sgocciolati. #{start}",
       "Unisci il pomodoro e i legumi. Schiacciane circa metà con una forchetta. Fai restringere a fuoco dolce per una decina di minuti.",
       "Cuoci la pasta a parte secondo la confezione. Scolala al dente e mescola delicatamente nel sugo, aggiungendo poca acqua di cottura per legarlo."
     ]}
  end

  defp instructions("pasta-pesto", [pasta, pesto, _]) do
    {"#{String.capitalize(pasta)} con #{pesto} e pomodorini",
     [
       "Pesa la pasta a secco e cuocila secondo le indicazioni della confezione. Intanto lava i pomodorini e tagliali a metà.",
       "In una ciotola diluisci il pesto con poca acqua di cottura. Scola la pasta e condiscila fuori dal fuoco. Unisci i pomodorini alla fine."
     ]}
  end

  defp instructions("riso-tofu", [rice, tofu, vegetable, _, sauce, _]) do
    prep =
      case vegetable do
        "carote" ->
          "Lava le carote, tagliale a nastri con un pelapatate e saltale con poca acqua finché si piegano ma restano croccanti."

        "broccoli" ->
          "Dividi i broccoli già cotti in cimette e scaldali in padella con poca acqua."
      end

    {"#{String.capitalize(rice)} con #{tofu}, #{vegetable} e salsa di arachidi",
     [
       "Pesa il #{rice} a secco. Cuocilo secondo la confezione e sgranalo.",
       "Asciuga il tofu, taglialo a cubetti e doralo in una padella antiaderente seguendo le indicazioni della confezione. Mettilo da parte.",
       prep,
       "Mescola crema di arachidi, #{sauce} e succo di limone, aggiungendo acqua calda a filo fino a ottenere una salsa. Riunisci verdure e tofu, servi sul riso e condisci."
     ]}
  end
end
