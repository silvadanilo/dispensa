defmodule Dispensa.FoodProfile do
  @moduledoc """
  Version 1. Public recipe and nutrition estimates are derived from the current
  card. Prices and votes stay in the kitchen.
  """
  alias Dispensa.{Breakfasts, Costs, Nutrients, Packs, Pairings, Plates}
  alias Dispensa.DynamicRecipes.{Pantry, Templates}

  @weights %{
    active: 1,
    total: 1,
    advance: 2,
    steps: 1,
    equipment: 1,
    cleaning: 1,
    storage: 1,
    spontaneity: 1,
    batch: 1
  }
  # Active and elapsed minutes, advance hours, operations, tools, cleaning
  # (0..2), storage effort (0..2), spontaneous, batch preferable.
  @methods %{
    ready: {"pronto", 0, 0, 0, 1, [], 0, 0, true, false},
    air: {"friggitrice ad aria", 1, 5, 0, 1, ["friggitrice ad aria"], 0, 0, true, false},
    drain: {"sgocciolare", 2, 2, 0, 2, ["colino"], 1, 0, true, false},
    heat: {"riscaldare", 1, 5, 0, 2, ["microonde"], 1, 0, true, false},
    blend: {"frullare", 3, 3, 0, 2, ["frullatore"], 1, 1, true, false},
    slice: {"tagliare", 3, 3, 0, 2, ["coltello", "tagliere"], 1, 1, true, false},
    brew: {"infusione", 2, 8, 0, 2, ["bollitore"], 1, 0, true, false},
    oven: {"al forno", 8, 45, 0, 3, ["forno"], 1, 0, false, true},
    pan: {"in padella", 5, 10, 0, 3, ["padella", "spatola"], 1, 1, true, false},
    boil: {"bollire", 5, 15, 0, 3, ["pentola", "colino"], 2, 0, true, false},
    boil_chestnuts:
      {"sbucciare e lessare", 12, 45, 0, 3, ["pentola", "colino"], 2, 0, false, true},
    heat_shells: {"scaldare al forno", 3, 25, 0, 2, ["forno"], 1, 0, true, false},
    rise: {"impastare e lievitare", 18, 110, 0, 4, ["ciotola", "padella"], 1, 0, false, true},
    rise_slow:
      {"impastare e lievitare", 18, 140, 0, 4, ["ciotola", "padella"], 1, 0, false, true},
    hydrate: {"ammorbidire in acqua", 5, 5, 0, 2, ["ciotola"], 0, 0, true, false},
    soak:
      {"ammollo e cottura", 6, 810, 12, 4, ["ciotola", "pentola", "colino"], 1, 0, false, true}
  }
  @pilot %{
    "cotolette-vemondo" => {:air, 100},
    "tg-valfrutta-ceci-reidratati" => {:drain, 150},
    "off-8717163885772" => {:heat, 250},
    "off-8012609013277" => {:pan, 100},
    "off-8017596000613" => {:soak, 70},
    "off-80417927" => {:ready, 33}
  }
  @dry ~w(dry_noodles noodle_soup pasta_soup lasagne cannelloni soak_soup dry_soup risotto cornmeal dry_beans dry_grain pasta rice dry_lentils split_lentils dry_split_pulses)a
  @snacks %{
    sugar: 5,
    sweetener_blend: 3,
    crispy_onion: 8,
    roasted_pulses: 30,
    baking_yeast: 1,
    baking_starter: 4,
    rice_paper: 40,
    taco_shell: 45,
    citrus_pulp: 12,
    raw_chestnuts: 80,
    soffritto: 35,
    erythritol: 5,
    cinnamon: 1,
    vanilla: 1,
    saffron: 0.1,
    dressed_salad: 130,
    pastry: 50,
    silken: 150,
    powder: 20,
    maple: 10,
    coffee: 40,
    infusion: 220,
    soluble: 5,
    water: 250,
    beverage: 150,
    fruit_juice: 150,
    trail_mix: 30,
    ketchup: 15,
    mustard: 10,
    dip: 15,
    vinegar: 8,
    bun: 85,
    syrup: 8,
    capers: 8,
    sandwich_slice: 40,
    cookies: 30,
    crackers: 30,
    cereal: 40,
    oats: 40,
    nuts: 30,
    chocolate: 20,
    drink: 200,
    yogurt: 125,
    compote: 20,
    rusks: 30,
    chips: 25,
    seeds: 15
  }

  def practice(method, weights \\ %{})
  def practice(nil, _), do: nil

  def practice(method, weights) do
    {label, a, t, h, s, tools, c, k, now, batch} = Map.fetch!(@methods, method)

    costs = %{
      active: min(max(a - 2, 0) / 8, 1),
      total: min(max(t - 5, 0) / 40, 1),
      advance: min(h / 8, 1),
      steps: min((s - 1) / 3, 1),
      equipment: min(max(length(tools) - 1, 0) / 2, 1),
      cleaning: c / 2,
      storage: k / 2,
      spontaneity: if(now, do: 0, else: 1),
      batch: if(batch, do: 1, else: 0)
    }

    weights = Map.merge(@weights, Map.take(weights, Map.keys(@weights)))
    sum = Enum.sum(Map.values(weights))
    penalty = Enum.sum(for {key, w} <- weights, do: w * costs[key])

    %{
      method: label,
      active: a,
      total: t,
      advance: h,
      steps: s,
      equipment: tools,
      cleaning: c,
      storage: k,
      spontaneous: now,
      batch: batch,
      score: if(sum > 0, do: round(10 - 10 * penalty / sum))
    }
  end

  # A small secondary preference. Meal budgets, stock, votes and bans are
  # evaluated by Menu before comparing the remaining alternatives.
  def bonus(food, role) do
    m =
      case @pilot[food["id"]] do
        {m, _} -> m
        nil -> method(role)
      end

    ease =
      case practice(m) do
        nil -> 0
        p -> (p.score - 5) / 25
      end

    sat = food["saturated"]
    ease + if(is_number(sat), do: (2 - min(sat, 4)) / 25, else: 0)
  end

  defp method(role) do
    cond do
      role == :baking_starter ->
        :rise_slow

      role == :baking_yeast ->
        :rise

      role == :rice_paper ->
        :hydrate

      role == :taco_shell ->
        :heat_shells

      role == :raw_chestnuts ->
        :boil_chestnuts

      role == :citrus_pulp ->
        :slice

      role == :soffritto ->
        :pan

      role in [:infusion, :coffee, :soluble] ->
        :brew

      role in [
        :lasagne,
        :fresh_lasagne,
        :cannelloni,
        :bake_bread,
        :topped_pizza,
        :pizza_base,
        :pizza_dough,
        :pastry_dough,
        :bake_sweet,
        :oven_potatoes
      ] ->
        :oven

      role in [:dry_beans, :soak_soup] ->
        :soak

      role in [:udon, :squash, :cooked_edamame] ->
        :boil

      role == :roasted_squash ->
        :heat

      role == :raw_vegetable ->
        :slice

      role == :silken ->
        :blend

      role in [:glaze, :oil, :lemon, :spice, :ready_tofu] ->
        :ready

      role in @dry ->
        :boil

      role in [:oil_preserve, :hot_relish] ->
        :ready

      role in [:legume, :pulse, :seasoned_vegetable, :drained_preserve] ->
        :drain

      role in [:ready_soup, :warm_rice, :melting_slice, :miso] ->
        :heat

      role in [
        :plant_mince,
        :frittata_mix,
        :egg_mix,
        :tempeh,
        :soy_burger,
        :patty,
        :strips,
        :tofu,
        :smoked_tofu,
        :herb_tofu,
        :flour,
        :cook_veg,
        :patty_mix
      ] ->
        :pan

      role in [:bread, :fresh_fruit, :tomato, :soft_cheese, :margarine, :grated] or
          is_map_key(@snacks, role) ->
        :ready

      true ->
        nil
    end
  end

  defp serving(f, info) do
    cond do
      info.role == :dressed_salad ->
        Dispensa.Portions.base(:dressed_salad, f, @snacks.dressed_salad)

      f["roles"] == [["candy", "caramelle senza zucchero"]] ->
        4

      f["roles"] == [["soluble", "concentrato per bibita"]] ->
        15

      f["roles"] in [[["soluble", "cacao solubile"]], [["soluble", "orzo solubile al cacao"]]] ->
        12

      f["whole_pieces"] && Packs.piece(f) ->
        Packs.piece(f)

      Plates.role?(info.role) ->
        sizes = Plates.sizes(f, info)
        Enum.at(sizes, div(length(sizes), 2))

      true ->
        @snacks[info.role] || Enum.find_value(Templates.all(), & &1.roles[info.role]) ||
          Enum.find_value(Breakfasts.uses(info.role, f), &elem(&1, 1))
    end
  end

  def scale(_, nil), do: nil

  def scale(f, qty) do
    for k <- ~w(kcal protein carbs fat) ++ Nutrients.keys(),
        is_number(f[k]),
        into: %{},
        do: {k, f[k] * qty / 100}
  end

  @doc "Contribution of a serving to the agreed day, including the salt ceiling."
  def shares(%{"set" => true} = targets, portion) when is_map(portion) do
    for k <- ~w(kcal protein carbs fat fiber salt),
        is_number(portion[k]),
        is_number(targets[k]) and targets[k] > 0,
        into: %{},
        do: {k, Float.round(100 * portion[k] / targets[k], 1)}
  end

  def shares(_, _), do: %{}

  defp source(f, role) do
    cond do
      role in [:tofu, :silken, :herb_tofu, :smoked_tofu, :ready_tofu, :edamame] or
        (role == :tempeh and (f["ingredients"] || "") =~ ~r/\b(?:soia|soja|soy)\b/iu) or
          f["id"] == "off-8012609013277" ->
        :soy

      role in [:legume, :pulse, :dry_beans, :dry_lentils, :split_lentils] or
          f["id"] == "tg-valfrutta-ceci-reidratati" ->
        :pulse

      role in [:bread, :pasta, :rice, :oats, :dry_grain] ->
        :grain

      true ->
        nil
    end
  end

  defp prices(f, q, price) do
    %{
      hundred: Costs.total(price, 100),
      serving: q && Costs.total(price, q),
      protein:
        if(is_number(f["protein"]) and f["protein"] > 0 and f["estimated"] != true,
          do: Costs.total(price, 2000 / f["protein"])
        )
    }
  end

  # Estimate a comparison serving for a few packaged foods even when
  # no recipe accepts them. This never grants a role in the planner.
  defp comparison(%{"off_categories" => cats, "unit" => unit, "name" => name} = f)
       when is_list(cats) do
    cond do
      name =~ ~r/surgel|congel|preparat|impasto|crudo|cuocere|polvere|concentrat/iu -> {nil, nil}
      unit == "ml" and "en:juices-and-nectars" in cats -> {nil, 150}
      unit == "g" and "en:chocolates" in cats -> {nil, 20}
      unit == "g" and "en:biscuits-and-crackers" in cats -> {nil, 30}
      unit == "g" and "en:breads" in cats and name =~ ~r/^pane\b/iu -> {nil, 50}
      unit == "g" and "en:breakfast-cereals" in cats and f["kcal"] >= 300 -> {nil, 40}
      true -> {nil, nil}
    end
  end

  defp comparison(_), do: {nil, nil}

  def describe(f, info, price \\ nil) do
    {m, q} =
      Map.get_lazy(@pilot, f["id"], fn ->
        if is_nil(info.role), do: comparison(f), else: {method(info.role), serving(f, info)}
      end)

    recipes =
      for r <- Templates.all() ++ Pantry.extras(),
          {role, label} <- info.roles,
          Keyword.has_key?(r.roles, role) or Pantry.written?(r.id, role),
          Templates.accepts?(r.id, role, label),
          uniq: true,
          do: r.id

    recipes = recipes ++ for {id, _} <- Breakfasts.uses(info.role, f), do: id

    matches =
      for {{a, b}, n} <- Pairings.table(%{}),
          n >= 2,
          info.family in [a, b],
          do: if(a == info.family, do: b, else: a)

    %{
      identity: info[:identity],
      portion: q,
      per_portion: scale(f, q),
      per_energy: if(is_number(f["kcal"]) and f["kcal"] > 0, do: scale(f, 10000 / f["kcal"])),
      basis:
        cond do
          info.role in [:frittata_mix, :egg_mix, :starch] or info.role in @dry -> "a secco"
          f["weight_basis"] == "drained" or is_number(f["drained_g"]) -> "sgocciolato"
          f["weight_basis"] == "juice" -> "succo spremuto"
          f["weight_basis"] == "pulp" -> "polpa"
          f["weight_basis"] == "edible" -> "parte edibile"
          m in [:ready, :heat] -> "pronto"
          true -> "come venduto"
        end,
      protein: source(f, info.role),
      practice: practice(m),
      prices: prices(f, q, price),
      recipes: recipes,
      pairs: Enum.sort(matches),
      added:
        Regex.match?(
          ~r/\b(zucchero|saccarosio|sciroppo di glucosio|sugar)\b/iu,
          f["ingredients"] || ""
        ),
      functions:
        Regex.scan(
          ~r/\b(emulsionant[ei]|addensant[ei]|conservant[ei]|antiossidant[ei]|stabilizzant[ei]|colorant[ei]|acidificant[ei])\b/iu,
          f["ingredients"] || ""
        )
        |> Enum.map(&hd/1)
        |> Enum.uniq()
    }
  end
end
