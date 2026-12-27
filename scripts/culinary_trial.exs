defmodule CulinaryTrial do
  @moduledoc "In-memory request for a real meal containing one specific public product."
  alias Dispensa.{Bands, Breakfasts, Kitchen, Planner, Plates, Stores}

  @today ~D[2027-01-11]
  @week "2027-01-11"

  def trial(base, foods, recipes, id, i, shop) do
    slots =
      cond do
        Plates.role?(i.role) -> ~w(dinner lunch snack breakfast)
        i.role in Breakfasts.roles() and i.band in ~w(C D) -> ~w(snack breakfast dinner lunch)
        i.role in Breakfasts.roles() -> ~w(breakfast snack dinner lunch)
        true -> ~w(dinner lunch breakfast snack)
      end

    Enum.find_value(slots, fn slot ->
      Kitchen.ideas(base, @week, Kitchen.key({0, slot}), foods, recipes, @today,
        with: [MapSet.new([id])],
        same: true,
        minutes: :any,
        count: 18
      )
      |> Enum.find_value(fn idea ->
        r = idea.recipe
        items = Kitchen.items(idea.meal, %{r["id"] => r})

        if is_number(items[id]) and items[id] > 0 and valid?(r, items, foods, slot) and
             (is_nil(shop) or Stores.outside_items(items, foods, [shop]) == []) do
          totals = Planner.totals(foods, items)

          %{
            kcal: totals.kcal,
            protein: totals.protein,
            kind: Dispensa.MealKind.of(slot, totals),
            slot: slot,
            name: r["name"],
            amount: items[id],
            unit: foods[id]["unit"],
            active: Dispensa.Times.needed(r),
            minutes: r["total"],
            steps: r["steps"],
            items: items,
            template: r["template"]
          }
        end
      end)
    end)
  end

  # Sanity bounds cover several uses of a role (e.g. topping or snack),
  # independently of the quantity the recipe generator suggests.
  @bounds %{
    chips: {10, 45},
    chocolate: {5, 35},
    ketchup: {5, 25},
    mustard: {3, 20},
    dip: {3, 35},
    oil: {1, 25},
    cold_oil: {2, 15},
    vinegar: {2, 20},
    capers: {2, 20},
    salt: {0.5, 2},
    spice: {0.5, 3},
    saffron: {0.1, 0.1},
    oil_preserve: {15, 50},
    drained_preserve: {15, 50},
    hot_relish: {2, 8},
    cooked_edamame: {65, 150},
    dry_noodles: {50, 115},
    dressed_salad: {50, 180},
    stock_cube: {1, 6},
    tomato_paste: {5, 40},
    olives: {8, 55},
    sundried_tomato: {8, 45},
    steamed_dumplings: {120, 220},
    fruit_juice: {60, 260},
    coffee: {15, 75},
    infusion: {100, 330},
    beverage: {60, 250},
    gnocchi: {100, 330},
    tofu: {50, 280},
    bun: {40, 150},
    bake_bread: {80, 180},
    topped_pizza: {145, 315},
    wrap: {45, 180},
    dry_soup: {45, 105},
    soak_soup: {50, 110},
    dry_beans: {30, 115},
    dry_grain: {30, 130},
    ready_soup: {130, 620},
    breaded_vegetable: {80, 150},
    # The reference plate is 150–220 g at 2,100 kcal. The verifier
    # uses the default 2,450 kcal plan and can offer a whole 230 g
    # package or a sensible half of a 500 g package.
    oven_meal: {120, 280},
    spring_rolls: {120, 280},
    candy: {2, 20},
    bar: {10, 90},
    sugar: {1, 10},
    sweetener_blend: {1, 5},
    crispy_onion: {3, 15},
    roasted_pulses: {10, 60},
    baking_yeast: {1, 3},
    baking_starter: {2, 10},
    rice_paper: {20, 70},
    taco_shell: {20, 70},
    citrus_pulp: {3, 20},
    raw_chestnuts: {40, 130},
    erythritol: {2, 8},
    cinnamon: {1, 2},
    vanilla: {1, 3},
    soffritto: {15, 65},
    broth: {180, 450},
    frittata_mix: {40, 85},
    glaze: {4, 14},
    lasagne: {45, 120},
    fresh_lasagne: {80, 180},
    cannelloni: {50, 115},
    udon: {100, 250},
    squash: {100, 320},
    roasted_squash: {90, 260},
    grated: {4, 25},
    egg_mix: {15, 60},
    margarine: {3, 25},
    pastry: {15, 120},
    melting_slice: {15, 95},
    miso: {3, 25},
    popping: {12, 40}
  }
  def sensible?(f, q) do
    role = Bands.info(f).role
    {low, high} = Map.get(@bounds, role, {1, 650})
    size = if f["whole_pieces"] == true or role == :rice_paper, do: Dispensa.Packs.piece(f)

    {low, high} =
      cond do
        f["roles"] == [["soffritto", "pasta aromatica"]] -> {5, 15}
        role == :lupini and is_number(f["salt"]) and f["salt"] >= 4 -> {20, 40}
        role == :dressed_salad -> if f["fat"] >= 20, do: {50, 100}, else: {90, 180}
        true -> {low, high}
      end

    q >= low and q <= high and (!size or abs(q - round(q / size) * size) <= 0.5)
  end

  defp valid?(r, items, foods, slot) do
    text = Enum.join(r["steps"] || [], " ")
    totals = Planner.totals(foods, items)

    map_size(items) > 1 and Dispensa.MealKind.enough?(slot, totals) and
      not Regex.match?(~r/\b(nil|undefined)\b|%\{/u, text) and
      is_binary(r["name"]) and r["name"] != "" and slot in r["slots"] and
      is_integer(r["total"]) and r["total"] > 0 and is_integer(r["minutes"]) and
      r["total"] >= r["minutes"] and match?([_ | _], r["steps"]) and
      Enum.all?(r["steps"], &(is_binary(&1) and String.trim(&1) != "")) and
      Enum.all?(items, fn {id, q} ->
        f = Map.fetch!(foods, id)

        Planner.suggestible_food?(id, f) and is_number(q) and sensible?(f, q) and
          (Bands.info(f).role not in [:bake_bread, :topped_pizza, :pizza_dough, :pizza_base] or
             text =~ ~r/forno/iu) and
          (not Dispensa.Discovery.Screen.requires_cooking?(f) or
             text =~ ~r/cuoc|cottura|lessa|bollire|forno/iu)
      end)
  end
end
