defmodule Dispensa.Plates do
  @moduledoc """
  A plate in pieces: a protein, a vegetable, a base and a finishing touch.
  A second protein can sit beside the first: a small serving of legumes, such
  as edamame next to a cutlet, in the place a side dish would take. A second
  vegetable or a second condiment, such as seeds after soy sauce, can join too.

  This module knows how much of each piece makes a serving and how to turn the
  chosen pieces into a readable dish with a name, a time and its steps. Which
  pieces go together, and on which day, is decided by `Dispensa.Menu`.

  Fresh food is served in halves, thirds or whole packs, because that is how it
  is bought and finished. Dry food is weighed.
  """
  alias Dispensa.{Bands, Packs, Pairings, Portions}
  alias Dispensa.DynamicRecipes.{Components, Composer}

  @main ~w(lunch dinner)

  # Grams or millilitres that make sense for one adult eating about 2,100 kcal.
  @doses %{
    tofu: {120, 200},
    smoked_tofu: {90, 200},
    herb_tofu: {90, 200},
    ready_tofu: {90, 200},
    tempeh: {87, 200},
    patty: {75, 200},
    falafel: {90, 200},
    strips: {80, 175},
    slices: {45, 100},
    soy_burger: {110, 110},
    microwave_burger: {100, 200},
    textured_protein: {40, 60},
    dry_ragu: {45, 90},
    dry_chunks: {45, 60},
    legume: {115, 270},
    pulse: {115, 270},
    edamame: {100, 200},
    lupini: {70, 140},
    stewed_legume: {200, 350},
    curry: {200, 240},
    split_lentils: {60, 85},
    dry_lentils: {60, 85},
    dry_split_pulses: {60, 80},
    dry_beans: {60, 80},
    chickpea_flour: {70, 90},
    vegetable: {150, 300},
    fresh_vegetable: {150, 300},
    raw_vegetable: {100, 200},
    carrot: {80, 150},
    frozen_vegetable: {150, 300},
    breaded_vegetable: {80, 150},
    frozen_spinach: {150, 300},
    frozen_mushrooms: {150, 300},
    seasoned_mushrooms: {150, 300},
    ready_vegetable: {130, 300},
    seasoned_vegetable: {90, 200},
    vegetable_stew: {180, 375},
    green_beans: {110, 250},
    artichokes: {100, 200},
    salad: {50, 100},
    leaves: {50, 100},
    tomato: {100, 250},
    corn: {80, 140},
    pickled: {60, 120},
    kimchi: {40, 90},
    pasta: {50, 100},
    fresh_pasta: {80, 125},
    rice: {50, 90},
    slow_grain: {50, 90},
    dry_grain: {50, 85},
    buckwheat: {50, 85},
    couscous: {50, 85},
    polenta: {50, 80},
    grill_polenta: {120, 200},
    mash: {40, 80},
    gnocchi: {165, 250},
    filled_pasta: {125, 125},
    grain: {105, 250},
    farro: {105, 250},
    warm_rice: {100, 250},
    warm_grain: {105, 250},
    curry_rice: {125, 250},
    quinoa_mix: {110, 220},
    potatoes: {200, 350},
    warm_potatoes: {125, 250},
    oven_potatoes: {150, 250},
    bread: {50, 110},
    pan_bread: {55, 85},
    wrap: {100, 120},
    flatbread: {75, 125},
    frisella: {45, 90},
    yeast: {5, 10},
    grated: {5, 10},
    avocado: {50, 80},
    soffritto: {25, 45},
    oil: {5, 10},
    lemon: {10, 15},
    pesto: {20, 30},
    hummus: {40, 70},
    tahini: {12, 20},
    soy_sauce: {10, 10},
    olives: {25, 40},
    sundried_tomato: {20, 30},
    ready_sauce: {90, 150},
    rich_sauce: {40, 60},
    sauce: {100, 150},
    mayo: {12, 20},
    savory_spread: {20, 30},
    salsa: {40, 65},
    seeds: {10, 15},
    savory_seeds: {10, 15},
    savory_nuts: {15, 25},
    ready_soup: {300, 500},
    soup: {300, 500},
    soup_mix: {250, 500},
    gazpacho: {100, 150},
    ready_meal: {200, 260},
    oven_meal: {150, 220},
    spring_rolls: {150, 220},
    sandwich: {150, 150},
    steamed_dumplings: {150, 150},
    marinara: {375, 375}
  }

  # Legumes as a side are served in about half the quantity of a main protein.
  @side_doses %{
    edamame: {60, 130},
    legume: {60, 140},
    pulse: {60, 140},
    lupini: {40, 90}
  }

  # These only come as a second condiment: alone, ketchup or vinegar dress nothing.
  @finish_only %{capers: {5, 10}, mustard: {5, 10}, ketchup: {10, 20}, vinegar: {5, 10}}
  @all_doses Map.merge(@doses, @finish_only)
  @finish_roles ~w(lemon seeds savory_seeds yeast olives)a ++ Map.keys(@finish_only)
  @finish_families ~w(limone semi lievito olive capperi senape ketchup aceto)
  # Soy sauce finishes only an avocado, as in a poke bowl, and only where the avocado
  # sits on rice, grains or salad: not in a wrap or on bread.
  @follows %{soy_sauce: :avocado}
  @bowls ~w(riso cereali insalata)
  @not_bowls ~w(pane friselle focaccia piadina)
  # Beside a first condiment, half of the olives are enough, and of the salty soy sauce.
  @finish_doses %{olives: {12.5, 20}, soy_sauce: {5, 5}}

  # The proteins that leave room for legumes beside them.
  @with_side ~w(tofu smoked_tofu herb_tofu ready_tofu tempeh strips patty soy_burger
                microwave_burger falafel slices textured_protein dry_chunks)a

  @fractions [{2, 1}, {1, 1}, {2, 3}, {1, 2}, {1, 3}, {1, 4}, {1, 5}, {1, 6}]

  @doc "Whether this role can be the legumes beside another protein."
  def side_role?(role), do: is_map_key(@side_doses, role)

  @doc """
  Whether `side` can sit beside the protein `main`, both given by their
  `Bands.info/1`. Chickpeas beside falafel would be the same food twice.
  """
  def side_of?(side, main) do
    side_role?(side.role) and main.role in @with_side and
      not (main.role == :falafel and side.family == "ceci")
  end

  @doc """
  Whether a second vegetable goes on the plate of the first, both given by their
  `Bands.info/1`. Only two that somebody judged good together: cucumbers and tomatoes,
  mushrooms and spinach. A mix, a stew or a jar of pickles already has its own.
  """
  def second_of?(second, first, table) do
    second_role?(second.role) and second_role?(first.role) and
      Pairings.score(table, second.family, first.family) >= 1
  end

  @mixable ~w(fresh_vegetable raw_vegetable vegetable frozen_vegetable frozen_spinach
              frozen_mushrooms ready_vegetable green_beans salad leaves tomato carrot corn)a
  @doc "Whether this role can share a plate with another vegetable."
  def second_role?(role), do: role in @mixable

  @doc "Whether this role can be the second condiment of a plate."
  def finish_role?(role), do: role in @finish_roles

  @doc "Whether this role can follow the condiment of role `first`, and only some can."
  def follows?(role, first), do: finish_role?(role) or (first != nil and @follows[role] == first)

  @doc "Whether this role can be the second condiment after at least one other."
  def follower?(role), do: finish_role?(role) or is_map_key(@follows, role)

  @doc "Whether this role is never the only condiment of a composed plate."
  def finish_only?(role), do: is_map_key(@finish_only, role)

  @doc """
  Whether `second` can be added after the condiment `first`, both given by their
  `Bands.info/1`: two that somebody judged good together, such as lemon on tahini.
  """
  def finish_of?(second, first, table) do
    follows?(second.role, first.role) and first.band == "T" and
      is_map_key(@doses, first.role) and
      second.family != first.family and Pairings.score(table, second.family, first.family) >= 1
  end

  @doc """
  Whether a second condiment suits the rest of the plate, given by its families: it
  goes well with one food at least and badly with none. Ketchup follows mayonnaise
  on a burger, not on leeks.
  """
  def finish_suits?(%{family: "salsa di soia"} = second, families, table) do
    Enum.any?(families, &(&1 in @bowls)) and not Enum.any?(families, &(&1 in @not_bowls)) and
      Enum.all?(families, &(Pairings.score(table, second.family, &1) >= 0))
  end

  def finish_suits?(second, families, table) do
    scores = for f <- families, is_binary(f), do: Pairings.score(table, second.family, f)
    Enum.any?(scores, &(&1 >= 1)) and Enum.all?(scores, &(&1 >= 0))
  end

  @doc "Whether there is any second condiment for a plate of `families` that has this one."
  def takes_finish?(info, families, table) do
    followers = if info.role == :avocado, do: ["salsa di soia"], else: []

    is_map_key(@doses, info.role) and
      Enum.any?(
        followers ++ @finish_families,
        &(&1 != info.family and Pairings.score(table, info.family, &1) >= 1 and
            finish_suits?(%{family: &1}, families, table))
      )
  end

  @doc """
  The order of two condiments: first the one that dresses the dish and gives it
  its name, then what only finishes it.
  """
  def touch_rank(%{role: role, family: family}) do
    {finish_role?(role), -(most(role) || 0), family}
  end

  @doc "Whether one composed plate can hold both foods, given by their `Bands.info/1`."
  def together?(a, b, table) do
    room? =
      cond do
        not (role?(a.role) and role?(b.role)) -> false
        a.band != b.band -> true
        a.band == "V" -> second_of?(a, b, table)
        a.band == "P" -> side_of?(a, b) or side_of?(b, a)
        a.band == "T" -> finish_of?(a, b, table) or finish_of?(b, a, table)
        true -> false
      end

    room? and Pairings.score(table, a.family, b.family) > -2
  end

  @doc "Roles that can be a piece of a lunch or dinner, by band."
  def roles, do: Map.keys(@all_doses)
  def role?(role), do: is_map_key(@all_doses, role)

  @doc "The largest usual serving of a role for one adult, nil for an unknown one."
  def most(role), do: with({_, high} <- @all_doses[role], do: high)

  # At 1.65 g of salt per 100 g even 150 g accounts for about half
  # the daily reference. Leave room for the rest of the plate.
  def salt_cap(%{"barcode" => "4056289451893"}), do: 150
  def salt_cap(_), do: nil

  @doc "A single serving that takes precedence over the pack size, if any."
  def fixed_size(food, :wrap), do: Portions.base(:wrap, food, 100)

  def fixed_size(_, role) do
    case @all_doses[role] do
      {size, size} -> size
      _ -> nil
    end
  end

  @doc """
  The servings to choose from, smallest first. `scale` follows the energy of
  the person's meals: bases move the most, vegetables do not move. An `info`
  with `side: true` asks for the smaller servings of a second protein, one with
  `second: true` or `finish: true` for those of a second vegetable or condiment.
  """
  def sizes(food, info, scale \\ 1.0, whole \\ false) do
    {low, high} = range(food, info, scale)
    pack = info.piece

    cond do
      info.role == :soffritto and food["roles"] == [["soffritto", "pasta aromatica"]] ->
        [5, 10, 15]

      info.role == :lupini and is_number(food["salt"]) and food["salt"] >= 4 ->
        [25, 30, 35]

      info.role == :sundried_tomato and is_number(food["salt"]) and food["salt"] >= 10 ->
        [8]

      info.role == :gazpacho ->
        [100, 150]

      info.role == :grated ->
        [5, 10]

      cap = salt_cap(food) ->
        steps(low, min(high, cap), 5, 5)

      food["barcode"] == "4335619145306" ->
        if whole, do: [160], else: [80, 160]

      size = !info[:finish] && fixed_size(food, info.role) ->
        [size]

      whole && Portions.whole_pack(food) ->
        [Portions.whole_pack(food)]

      # A small breaded bite is a piece, not a whole main course. Use
      # integer multiples within the serving range, just as for a cutlet.
      info.role == :patty and food["whole_pieces"] == true and
        is_number(Packs.piece(food)) and Packs.piece(food) < low ->
        one = Packs.piece(food)
        first = ceil(low / one)
        last = max(first, floor(high / one))
        for count <- first..last//max(1, ceil((last - first) / 8)), do: count * one

      # Counted whole, such as a cutlet: one, or two when there is room for them.
      food["whole_pieces"] && Packs.piece(food) ->
        one = Packs.piece(food)
        [one | for(two <- [2 * one], two <= high, do: two)]

      is_number(pack) and (info.perishable or info.band in ["U", "V"]) ->
        case for {a, b} <- @fractions, q = pack * a / b, q >= low and q <= high, do: tidy(q) do
          [] -> steps(low, high, 3, if(info.role == :fresh_pasta, do: 5, else: 10))
          found -> found |> Enum.uniq() |> Enum.sort()
        end

      info.band in ["B", "P"] ->
        steps(low, high, 5, 5)

      true ->
        steps(low, high, 2, if(high <= 30, do: 1, else: 5))
    end
  end

  # What becomes smaller or larger in a dish: all of it, its protein, its base.
  @changes [
    %{},
    %{"P" => 0.8, "U" => 0.8, "B" => 0.8, "V" => 0.8},
    %{"P" => 1.25, "U" => 1.25, "B" => 1.25, "V" => 1.25},
    %{"P" => 1.3},
    %{"B" => 0.7},
    %{"B" => 1.3}
  ]

  @doc """
  The servings of a dish with its own quantities, such as an invented one: as it
  is, and with the pieces in the nearest sizes that make sense for each product.
  Dressings keep their quantity, and nothing becomes another dish.
  """
  def servings(items, foods, infos, scale, use_whole) do
    for change <- @changes, uniq: true do
      Map.new(items, fn {id, qty} ->
        food = foods[id]
        info = infos[id]
        whole = is_map_key(use_whole, id)
        factor = change[info.band]

        if (factor || whole) && role?(info.role) do
          target = qty * (factor || 1)

          sizes =
            for size <- sizes(food, info, scale, whole),
                whole or (size >= 0.6 * qty and size <= 1.5 * qty),
                do: size

          {id,
           Enum.min_by(if(whole, do: sizes, else: [qty | sizes]), &abs(&1 - target), fn -> qty end)}
        else
          {id, qty}
        end
      end)
    end
  end

  # Eaten by the piece: half a wrap is not a small wrap.
  @units ~w(wrap soy_burger marinara sandwich steamed_dumplings)a

  @doc """
  The servings among `sizes` that a quantity at home allows. What is left of a
  pack is a serving as well, when it is about enough for someone: half a pack of
  potatoes is a side dish even for those who usually eat more of them. A product
  to use whole finishes the open pack before the next one.
  """
  def at_home(sizes, food, info, home, whole \\ false) do
    if Portions.fixed_serving?(food) or info.role in [:gazpacho, :grated] do
      Enum.filter(sizes, &(&1 <= home))
    else
      available_sizes(sizes, food, info, home, whole)
    end
  end

  defp available_sizes(sizes, food, info, home, whole) do
    if whole && Portions.whole_pack(food) do
      List.wrap(Portions.whole_amount(Portions.whole_pack(food), Enum.min(sizes), home))
    else
      rest = floor(home)
      fitting = Enum.filter(sizes, &(&1 <= home))
      {low, _} = range(food, info, 1.0)

      if info.role in @units or rest < 0.8 * low or rest > Enum.max(sizes),
        do: fitting,
        else: Enum.uniq(fitting ++ [rest])
    end
  end

  # A second protein takes about half the room. What is eaten by the piece stays
  # whole.
  defp side_dose(role) do
    Map.get_lazy(@side_doses, role, fn ->
      {low, high} = Map.get(@all_doses, role, {50, 150})
      if role in @units, do: {low, high}, else: {low / 2, high / 2}
    end)
  end

  # Carrots by the plateful, or a pack of salad per person, are arithmetic and
  # not a dish.
  defp range(food, %{band: band} = info, scale) do
    {low, high} =
      cond do
        info[:side] -> side_dose(info.role)
        info[:second] -> second_dose(info)
        info[:finish] -> Map.get(@finish_doses, info.role) || @all_doses[info.role]
        info.label == "carote" -> @doses.carrot
        true -> Map.get(@all_doses, info.role, {50, 150})
      end

    factor =
      case band do
        "B" -> scale |> :math.pow(1.3) |> min(1.7) |> max(0.7)
        "P" -> scale |> :math.pow(0.6) |> min(1.4) |> max(0.85)
        "U" -> scale |> min(1.3) |> max(0.8)
        _ -> 1.0
      end

    range = if low == high, do: {low, high}, else: {low * min(factor, 1.15), high * factor}
    if band == "B", do: dry(food, info, range), else: range
  end

  # Half of the usual vegetables: the two together make a full portion.
  defp second_dose(info) do
    {low, high} = vegetable_dose(info)
    {low / 2, high / 2}
  end

  defp vegetable_dose(%{label: "carote"}), do: @doses.carrot
  defp vegetable_dose(info), do: Map.get(@all_doses, info.role, {50, 150})

  @doc "How much of its usual serving a vegetable has on a plate: 1 is the middle one."
  def share(info, qty) do
    {low, high} = vegetable_dose(info)
    2 * qty / (low + high)
  end

  # Breads come soft or dry. Half a pack of carasau has the energy of two
  # plates of pasta: what counts is the flour, not the weight.
  @soft 285
  defp dry(%{"kcal" => kcal}, %{role: role}, {low, high})
       when role in [:bread, :flatbread, :wrap] and kcal > @soft,
       do: {low * @soft / kcal, high * @soft / kcal}

  defp dry(_, _, range), do: range

  defp steps(low, high, count, unit) do
    for i <- 0..(count - 1) do
      round((low + (high - low) * i / (count - 1)) / unit) * unit
    end
    |> Enum.map(&max(&1, unit))
    |> Enum.uniq()
  end

  # Whole grams, rounded down: three thirds never ask for a second pack.
  defp tidy(q), do: floor(q)

  @doc """
  Whether a ready dish takes a base beside it. Bread goes with a soup, nothing
  goes with a pizza or with a ready meal that already has its own.
  """
  def base_fits?(nil, _), do: true
  def base_fits?(_, nil), do: true

  def base_fits?(%{role: role}, _)
      when role in [
             :marinara,
             :ready_meal,
             :oven_meal,
             :spring_rolls,
             :sandwich,
             :steamed_dumplings
           ] do
    false
  end

  def base_fits?(_, base), do: base.family in ~w(pane friselle focaccia)

  def cold_pulse?(role), do: role in [:legume, :pulse, :edamame]

  @doc "Check the accompaniments both when building a plate and when changing a piece."
  def accompaniments_fit?(pieces) do
    seasoning_fits?(pieces) and
      base_fits?(pieces["U"] && elem(pieces["U"], 0), pieces["B"] && elem(pieces["B"], 0))
  end

  defp seasoning_fits?(%{"T" => {%{role: :soffritto}, _}} = pieces) do
    not is_map_key(pieces, "U") and
      match?(
        {%{role: role}, _}
        when role in [
               :legume,
               :pulse,
               :dry_lentils,
               :split_lentils,
               :dry_beans,
               :tofu,
               :tempeh,
               :textured_protein,
               :dry_chunks
             ],
        pieces["P"]
      ) and
      match?(
        {%{role: role}, _}
        when role in [:pasta, :rice, :dry_grain, :potatoes, :slow_grain, :gnocchi],
        pieces["B"]
      )
  end

  defp seasoning_fits?(%{"U" => {%{role: role}, _}} = pieces)
       when role in [:spring_rolls, :steamed_dumplings] do
    case pieces["T"] do
      nil -> true
      {%{role: role}, _} -> role in [:soy_sauce, :lemon, :oil, :seeds]
    end
  end

  defp seasoning_fits?(%{"U" => {%{role: :ready_meal, family: family}, _}} = pieces)
       when family in ["noodles precotti con salsa", "riso con proteine vegetali"] do
    match?(nil, pieces["T"]) or
      match?(
        {%{role: role}, _} when role in [:oil, :lemon, :spice, :seeds, :savory_seeds],
        pieces["T"]
      )
  end

  # A composed, already seasoned first course can take a side or a small
  # finishing ingredient. Another full pasta sauce changes the dish itself.
  defp seasoning_fits?(%{"U" => {%{role: role, family: label}, _}} = pieces)
       when role in [:ready_meal, :oven_meal] and
              label in [
                "tabulè mediterraneo",
                "spaghetti di soia con verdure",
                "cereali e legumi pronti",
                "pasta pronta da scaldare",
                "lasagne al ragù vegetale"
              ] do
    case pieces["T"] do
      nil ->
        true

      {%{role: condiment}, _} ->
        condiment in [
          :oil,
          :cold_oil,
          :lemon,
          :vinegar,
          :spice,
          :seeds,
          :savory_seeds,
          :olives,
          :capers
        ] or
          (label in ["pasta pronta da scaldare", "lasagne al ragù vegetale"] and
             condiment == :grated) or
          (label == "spaghetti di soia con verdure" and condiment == :soy_sauce)
    end
  end

  defp seasoning_fits?(%{"U" => {%{role: :gazpacho}, _}} = pieces) do
    not is_map_key(pieces, "T") and not is_map_key(pieces, "L") and
      is_map_key(pieces, "P") and cold_pulse?(elem(pieces["P"], 0).role)
  end

  defp seasoning_fits?(%{"T" => {%{role: :avocado}, _}} = pieces) do
    not is_map_key(pieces, "U") and
      match?(
        {%{role: r}, _} when r in [:tomato, :leaves, :salad, :raw_vegetable, :corn],
        pieces["V"]
      ) and
      (not is_map_key(pieces, "B") or
         elem(pieces["B"], 0).family in [
           "pane",
           "piadina",
           "cereali",
           "riso",
           "cous cous",
           "friselle",
           "patate dolci"
         ])
  end

  defp seasoning_fits?(%{"T" => {%{role: :grated}, _}} = pieces) do
    match?({%{role: r}, _} when r in [:ready_soup, :soup, :soup_mix], pieces["U"]) or
      match?(
        {%{family: f}, _} when f in ["pasta", "pasta di legumi", "gnocchi", "riso", "polenta"],
        pieces["B"]
      )
  end

  defp seasoning_fits?(_), do: true

  # How usual a base is on an Italian table, in the points of the planner:
  # pasta and rice are for every week, carasau bread is for once in a while.
  @usual %{
    "pasta" => -2.0,
    "pasta di legumi" => -1.5,
    "riso" => -1.5,
    "pane" => -0.5,
    "cereali" => -0.5,
    "patate" => -0.5,
    "cous cous" => 0.0,
    "piadina" => 0.0,
    "gnocchi" => 0.5,
    "purè" => 0.5,
    "patate dolci" => 0.5,
    "polenta" => 0.5,
    "pasta ripiena" => 1.0,
    "friselle" => 1.0,
    "focaccia" => 1.0,
    "riso al curry" => 1.0
  }
  def usual(family), do: Map.get(@usual, family, 0.0)

  @doc """
  Estimated minutes from the fridge to the table for one piece. The food counts
  and not only its role: red lentil pasta is ready before durum wheat pasta. A
  product checked on its label can state its own time.
  """
  def minutes(%{"minutes" => minutes}, _) when is_integer(minutes) and minutes > 0, do: minutes

  def minutes(food, info),
    do: Components.minutes(known(info.role), "#{food["name"]} #{info.label}")

  @doc "The minutes of a whole plate, from the `timing/2` of its pieces."
  defdelegate together(pieces), to: Components

  @doc "The minutes of a plate that count against the time of the meal, from its `timing/2`."
  defdelegate hands(pieces), to: Components

  @doc "What `together/1` and `hands/1` need to know of a piece."
  def timing(food, info) do
    minutes = minutes(food, info)

    %{
      minutes: minutes,
      cut: cut?(info.role),
      effort: effort(info.role),
      easy: Components.easy?(known(info.role), minutes)
    }
  end

  def cut?(role), do: Components.fetch!(known(role)).cut
  def effort(role), do: Components.fetch!(known(role)).effort
  def taste(role), do: Components.fetch!(known(role)).taste
  def cuisine(role), do: Components.fetch!(known(role)).cuisine

  # Some catalogue roles have no component of their own.
  @alias %{
    pulse: :legume,
    dry_chunks: :textured_protein,
    ready_tofu: :herb_tofu,
    buckwheat: :dry_grain,
    kimchi: :pickled,
    marinara: :flatbread
  }
  defp known(role), do: Map.get(@alias, role, role)

  @doc "The component that describes how a role is prepared."
  def component(role), do: known(role)

  @doc """
  A complete recipe from the chosen pieces, `[{food, info, quantity}]`. The ID
  depends on the products only: the same dish in a larger serving keeps its
  votes and its history.
  """
  def recipe(pieces) do
    pieces = Enum.sort_by(pieces, fn {food, info, _} -> {Bands.order(info.band), food["id"]} end)
    ids = for {food, _, _} <- pieces, do: food["id"]
    known = Enum.filter(pieces, fn {_, info, _} -> role?(info.role) end)
    efforts = for {_, info, _} <- known, do: effort(info.role)
    timing = for {food, info, _} <- known, do: timing(food, info)
    total = together(timing)

    effort =
      if Enum.count(efforts, &(&1 == 1)) > 2, do: 2, else: Enum.max(efforts, fn -> 0 end)

    %{
      "id" => id(ids),
      "template" => "piatto",
      "name" => title(pieces),
      "slots" => @main,
      "mode" => Enum.at(~w(instant express cook), effort),
      "minutes" => min(total, Enum.at([5, 5, 12], effort)),
      "total" => total,
      "hands" => hands(timing),
      "items" => Map.new(pieces, fn {food, _, q} -> {food["id"], q} end),
      "steps" => Dispensa.Packs.preparation_steps(steps_for(known), Enum.map(known, &elem(&1, 0)))
    }
  end

  @doc """
  The saved plates with the words of today. A kitchen keeps the plates it uses:
  their name and steps follow the products and not the day they were composed.
  """
  def reword(recipes, foods) do
    Map.new(recipes, fn
      {id, %{"template" => "piatto", "items" => items} = recipe} ->
        if Enum.all?(items, fn {food, _} -> is_map_key(foods, food) end) do
          pieces = for {food, q} <- items, f = foods[food], do: {f, Bands.info(f), q}
          words = pieces |> recipe() |> Map.take(~w(name steps minutes total hands mode))
          {id, Map.merge(recipe, words)}
        else
          {id, recipe}
        end

      other ->
        other
    end)
  end

  def id(ids) do
    digest = :crypto.hash(:sha256, Enum.join(Enum.sort(ids), "|"))
    "piatto-" <> (digest |> binary_part(0, 12) |> Base.url_encode64(padding: false))
  end

  @doc """
  The name a person would give the plate: "Tortiglioni al ragù di legumi con
  funghi", "Tempeh con broccoli e riso", "Piadina con falafel e insalata".
  """
  def title(pieces) do
    # Of two condiments only the first one is named.
    by =
      pieces
      |> Enum.sort_by(fn {_, info, _} -> info.band == "T" && touch_rank(info) end, :desc)
      |> Map.new(fn {food, info, _} -> {info.band, {info.family, word(food, info)}} end)

    # Of two vegetables the larger serving comes first.
    vegetables =
      for({food, %{band: "V"} = info, q} <- pieces, do: {-q, info.family, word(food, info)})
      |> Enum.sort()
      |> Enum.map(fn {_, family, word} -> {family, word} end)

    # With two proteins one gives the dish its name and the other goes with the
    # vegetable: legumes are the side when there is something else.
    proteins = for {food, %{band: "P"} = info, _} <- pieces, do: {food, info}

    first =
      Enum.find(proteins, List.first(proteins), fn {_, info} -> not side_role?(info.role) end)

    others = for {food, info} <- List.delete(proteins, first), do: word(food, info)

    protein =
      case first do
        {food, info} -> {info.family, word(food, info)}
        nil -> by["C"]
      end

    greens = List.first(vegetables)
    others = others ++ for({_, word} <- Enum.drop(vegetables, 1), do: word)
    touch = by["T"]

    names =
      case by["B"] do
        base
        when not is_map_key(by, "U") and is_tuple(protein) and elem(touch, 0) == "avocado" and
               is_tuple(greens) ->
          if first && side_role?(elem(first, 1).role) do
            tomato = if elem(greens, 0) != "insalata", do: name(greens)
            salad = join([name(protein), "avocado", tomato] ++ others)
            with_side("insalata di " <> salad, [name(base)])
          else
            with_side(name(protein), [name(greens), "avocado" | others] ++ [name(base)])
          end

        _ when is_map_key(by, "U") ->
          with_side(
            name(by["U"]),
            [name(protein), name(greens)] ++ others ++ [name(by["B"]), name(touch)]
          )

        {family, base}
        when family in ["pasta", "pasta di legumi", "gnocchi", "polenta", "pasta ripiena"] ->
          dressed(base, protein, [name(greens) | others], touch)

        {family, base} when family in ["piadina", "focaccia", "friselle"] ->
          with_side(base, [name(protein), name(greens)] ++ others)

        {"pane", bread} ->
          if match?({family, _} when family in ["burger", "affettato", "impanati"], protein),
            do: with_side("panino", [name(protein), name(greens)] ++ others),
            else: with_side(join([name(protein), name(greens)] ++ others), [bread])

        base ->
          # A plate can be left without its protein: the vegetable leads then.
          main = name(protein) || name(greens)
          sides = Enum.reject([name(greens)] ++ others ++ [name(base)], &(&1 in [nil, main]))
          with_side(main, if(sides == [], do: [name(touch)], else: sides))
      end

    capitalize(names || "Pasto")
  end

  defp dressed(base, protein, sides, touch) do
    {sauce, rest} =
      case {protein, touch} do
        {{"ragù", _}, _} -> {" al ragù di legumi", nil}
        {_, {"pesto" <> _, _}} -> {" al pesto", protein}
        _ -> {"", protein}
      end

    with_side(base <> sauce, [name(rest) | sides])
  end

  defp with_side(nil, names), do: join(names)

  defp with_side(main, names) do
    case join(names) do
      nil -> main
      sides -> main <> " con " <> sides
    end
  end

  defp join(names) do
    case names |> Enum.reject(&is_nil/1) |> Enum.uniq() do
      [] -> nil
      [one] -> one
      many -> Enum.join(Enum.drop(many, -1), ", ") <> " e " <> List.last(many)
    end
  end

  defp name(nil), do: nil
  defp name({_, word}), do: word

  @noise ~r/\s*\b(bio|biologic[oaie]|vegan[oaie]?|100%|senza glutine|al naturale|surgelat[oaie]|n\. ?\d+)\b/iu
  # The family says it better than a commercial name: "funghi", "insalata". It
  # does not when it groups different foods that go with the same things: kimchi
  # is judged as pickles, a caponata as a ratatouille.
  @doc "What a dish calls one of its products: \"tofu affumicato\", \"ragù di legumi\"."
  def word(food, info) do
    text =
      cond do
        info.role in [:kimchi, :vegetable_stew, :tomato] or info.label == "crauti" ->
          info.label

        info.role == :patty and (food["name"] || "") =~ ~r/\bnuggets? di soia\b/iu ->
          "nuggets di soia"

        info.family == "cavolfiore" and (food["name"] || "") =~ ~r/\bromanesc[ohi]+\b/iu ->
          "cavolo romanesco"

        info.family == "cavolini" ->
          "cavolini di Bruxelles"

        info.band == "V" and info.family == "funghi" ->
          mushroom_name(Dispensa.FoodIdentity.name(food))

        info.family == "bieta" and (food["name"] || "") =~ ~r/\bcoste\b/iu ->
          "coste"

        info.family == "bieta" and (food["name"] || "") =~ ~r/\berbette\b/iu ->
          "erbette"

        info.band == "V" and is_binary(info.family) ->
          info.family

        info.role == :dry_ragu ->
          "ragù di legumi"

        info.role == :mash ->
          "purè"

        info.role == :chickpea_flour ->
          "frittata di ceci"

        true ->
          info.label || Bands.short(food)
      end

    clean =
      text |> String.split(",") |> List.last() |> String.replace(@noise, "") |> String.trim()

    clean = if String.length(clean) < 3, do: text, else: clean
    String.downcase(String.first(clean)) <> String.slice(clean, 1..-1//1)
  end

  # Keep the species in the title, without changing the shared pairing family.
  # A mix containing porcini must not be presented as pure porcini.
  defp mushroom_name(name) do
    cond do
      name =~ ~r/\b(?:mist[oaie]|mix|e|con)\b/u -> "funghi"
      name =~ ~r/^(?:fung(?:hi|o) )?prataiol[oi]\b/u -> "prataioli"
      name =~ ~r/^(?:fung(?:hi|o) )?porcin[oi]\b/u -> "porcini"
      true -> "funghi"
    end
  end

  @doc "How to prepare each product of a dish, `[{food, info}]`, whatever takes longest first."
  def preparations(pieces) do
    for {food, info} <- longest_first(pieces), uniq: true do
      Components.prep(known(info.role), info.label || Bands.short(food))
    end
  end

  # Whatever takes longest goes first, so that everything is ready together. In
  # a tie the base does: its water has to boil while the rest is sliced. Of two
  # condiments, the one that dresses the dish comes before the one that finishes it.
  defp longest_first(pieces) do
    Enum.sort_by(pieces, fn {food, info} ->
      minutes = minutes(food, info)

      {info.band == "T" and minutes < 6, -minutes, info.band != "B",
       info.band == "T" && touch_rank(info)}
    end)
  end

  defp steps_for([]), do: ["Prepara gli ingredienti seguendo le confezioni e componi il piatto."]

  defp steps_for(pieces) do
    ordered = longest_first(for {food, info, _} <- pieces, do: {food, info})
    labels = Map.new(ordered, fn {_, info} -> {known(info.role), info.label} end)
    roles = ordered |> Enum.map(fn {_, info} -> known(info.role) end) |> Enum.uniq()

    # A pizza and a ready salad are served like any plate, a soup in its bowl.
    structure =
      cond do
        Enum.any?(roles, &(&1 in [:ready_soup, :soup, :soup_mix])) -> "zuppa"
        :chickpea_flour in roles -> "frittata-ceci"
        true -> "piatto"
      end

    {_, steps} =
      Composer.directions(%{structure: structure, roles: Enum.map(roles, &{&1, 0})}, labels)

    # Two foods of one role, such as peppers and courgettes, have a step each.
    more =
      for {_, info} <- ordered,
          known(info.role) in roles,
          labels[known(info.role)] != info.label,
          do: Components.prep(known(info.role), info.label)

    Enum.uniq(more ++ steps)
  end

  defp capitalize(<<first::utf8, rest::binary>>), do: String.upcase(<<first::utf8>>) <> rest
end
