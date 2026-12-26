# MIX_ENV=test mix run --no-start scripts/verify_off.exs tmp/off-meals.jsonl [--valutati | --all | --spesaveg | --ids FILE | --refresh PRIOR IDS] [--strict-store]
# The same replacement request for each product. No user data, Repo or network.
defmodule VerifyOff do
  alias Dispensa.{Bands, Breakfasts, Kitchen, Kitchens, Menu, MenuForms, Planner, Plates, Stores}

  @today ~D[2027-01-11]
  @week "2027-01-11"

  def run([path | opts]) do
    strict_store = "--strict-store" in opts
    opts = List.delete(opts, "--strict-store")

    {prior, forced, opts} =
      case opts do
        ["--refresh", previous, changed] when not strict_store ->
          true = Path.expand(path) != Path.expand(previous)
          rows = File.stream!(previous) |> Enum.map(&Jason.decode!/1)
          true = Enum.all?(rows, &(&1["strict_store"] == nil and Map.has_key?(&1, "dish")))
          by_id = Map.new(rows, &{&1["id"], &1})
          true = map_size(by_id) == length(rows)
          {by_id, MapSet.new(Jason.decode!(File.read!(changed))), ["--all"]}

        _ ->
          {nil, MapSet.new(), opts}
      end

    selection =
      case opts do
        ["--ids", file] ->
          file |> File.read!() |> Jason.decode!() |> MapSet.new()

        _ ->
          nil
      end

    opts = if selection, do: ["--all"], else: opts
    true = opts in [[], ["--valutati"], ["--all"], ["--spesaveg"]]
    supplement = opts == ["--spesaveg"]
    opts = if supplement, do: ["--all"], else: opts
    Application.put_env(:dispensa, Menu, [])
    Bands.start()
    foods = Kitchen.catalog("catalog")
    index = Bands.index(foods)
    recipes = Kitchen.catalog("recipes")
    base = Kitchens.planned(Kitchen.initial(), %{"stores" => [], "favour" => []}, @today)

    store_bases =
      if strict_store do
        Map.new(Stores.retailers(), fn shop ->
          {shop,
           Kitchens.planned(
             Kitchen.initial(),
             %{"stores" => [shop], "only_stores" => true, "favour" => []},
             @today
           )}
        end)
      else
        %{}
      end

    reviewed = opts == ["--valutati"]
    file = if reviewed, do: "off_valutati", else: "off_auto"
    generated = Jason.decode!(File.read!("priv/products/#{file}.json"))
    new = MapSet.new(Jason.decode!(File.read!("priv/products/off_valutati.json")), & &1["id"])
    selected = MapSet.new(generated, & &1["id"])

    codes =
      if reviewed do
        MapSet.new(generated, &String.replace_prefix(&1["id"], "off-", ""))
      else
        %{"items" => archive} =
          "priv/discovery/off-20261222.json.gz"
          |> File.read!()
          |> :zlib.gunzip()
          |> Jason.decode!()

        MapSet.new(archive, & &1["code"])
      end

    for %{"id" => "off-" <> code = id} = food <- generated do
      if opts != ["--all"], do: true = MenuForms.apply_to(food) == Map.fetch!(foods, id)
      barcode = if reviewed and code == "80417927", do: "8076809546478", else: code
      true = code in codes and food["barcode"] == Dispensa.Barcode.normalize(barcode)
      true = index[id].eligible == (foods[id]["manual_only"] != true)
    end

    ids =
      for {id, f} <- foods,
          code <- [
            if(id in selected, do: String.replace_prefix(id, "off-", ""), else: f["barcode"])
          ],
          opts == ["--all"] or code in codes,
          do: {id, code}

    if opts == ["--all"], do: true = length(ids) == map_size(foods)

    ids =
      if supplement,
        do: Enum.filter(ids, fn {id, _} -> foods[id]["evidence"] == "spesaveg" end),
        else: ids

    ids =
      if selection do
        true = MapSet.subset?(selection, MapSet.new(ids, &elem(&1, 0)))
        Enum.filter(ids, fn {id, _} -> MapSet.member?(selection, id) end)
      else
        ids
      end

    ids =
      if strict_store do
        Enum.filter(ids, fn {id, _} ->
          Enum.any?(Stores.outlets(foods[id]), &(&1 in Stores.retailers()))
        end)
      else
        ids
      end

    # Explicit incremental run only. Include dependencies, not just the
    # product that the previous kitchen request was required to contain.
    changed =
      if prior do
        true = MapSet.subset?(forced, MapSet.new(Map.keys(foods)))

        for {id, code} <- ids,
            f = foods[id],
            i = index[id],
            row = prior[id] || %{},
            row["code"] != code or row["manual"] != (f["manual_only"] == true) or
              row["eligible"] != i.eligible or row["role"] != if(i.role, do: to_string(i.role)) or
              (i.eligible and is_nil(row["dish"])) or
              row["extended"] != (f["menu_form"] == true),
            into: forced,
            do: id
      else
        MapSet.new()
      end

    retained =
      if prior do
        for {id, _} <- ids,
            id not in changed,
            dish = prior[id]["dish"],
            is_number(dish["items"][id]) and dish["items"][id] > 0,
            Enum.all?(dish["items"], fn {item, q} ->
              item not in changed and Map.has_key?(foods, item) and
                Planner.suggestible_food?(item, foods[item]) and is_number(q) and
                sensible?(foods[item], q)
            end),
            totals = Planner.totals(foods, dish["items"]),
            totals.kcal == dish["kcal"] and totals.protein == dish["protein"],
            into: %{},
            do: {id, dish}
      else
        %{}
      end

    if prior, do: IO.inspect(map_size(retained), label: "Prove conservate")
    IO.inspect(length(ids), label: "Schede")
    # Keep a pool of workers alive instead of copying the entire catalogue
    # and its index to a new process for each single query.
    File.open!(path, [:write], fn out ->
      ids
      |> Enum.sort()
      |> Enum.chunk_every(100)
      |> Task.async_stream(
        fn chunk ->
          for {id, code} <- chunk do
            f = foods[id]
            i = index[id]
            raw = Map.delete(f, "manual_only")
            shop = if strict_store, do: Enum.find(Stores.outlets(f), &(&1 in Stores.retailers()))
            chosen_base = if strict_store, do: store_bases[shop], else: base

            dish =
              cond do
                retained[id] ->
                  retained[id]

                chosen_base && Planner.suggestible_food?(id, f) ->
                  trial(chosen_base, foods, recipes, id, i, shop)

                true ->
                  nil
              end

            %{
              id: id,
              code: code,
              generated: id in selected,
              new: id in new,
              eligible: i.eligible,
              manual: f["manual_only"] == true,
              role: i.role,
              role_without_flag: if(i.eligible, do: i.role, else: Bands.info(raw).role),
              ingredients_pass: i.eligible or Dispensa.DynamicRecipes.Ingredients.eligible?(raw),
              dish: dish,
              reused: Map.has_key?(retained, id),
              extended: f["menu_form"] == true,
              strict_store: shop
            }
          end
        end,
        max_concurrency: 6,
        timeout: :infinity
      )
      |> Enum.each(fn {:ok, rows} ->
        IO.binwrite(out, Enum.map(rows, &[Jason.encode!(&1), "\n"]))
      end)
    end)

    results = File.stream!(path) |> Enum.map(&Jason.decode!/1)
    true = length(results) == length(ids)

    for {group, rows} <-
          Enum.group_by(results, & &1[if(opts == ["--all"], do: "new", else: "generated")]) do
      IO.inspect(
        {group, length(rows), Enum.count(rows, & &1["eligible"]), Enum.count(rows, & &1["dish"])},
        label: "Gruppo, prodotti, idonei, con pasto"
      )

      IO.inspect(Enum.frequencies_by(Enum.reject(rows, & &1["dish"]), & &1["role"]),
        label: "Senza pasto"
      )
    end

    if reviewed, do: true = Enum.all?(results, &(&1["eligible"] == not is_nil(&1["dish"])))
  end

  defp trial(base, foods, recipes, id, i, shop) do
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
  defp sensible?(f, q) do
    role = Bands.info(f).role
    {low, high} = Map.get(@bounds, role, {1, 650})
    size = if f["whole_pieces"] == true or role == :rice_paper, do: Dispensa.Packs.piece(f)

    {low, high} =
      if role == :dressed_salad do
        if f["fat"] >= 20, do: {50, 100}, else: {90, 180}
      else
        {low, high}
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
          (Bands.info(f).role not in [:bake_bread, :topped_pizza] or text =~ ~r/forno/iu) and
          (not Dispensa.Discovery.Screen.requires_cooking?(f) or
             text =~ ~r/cuoc|cottura|lessa|bollire|forno/iu)
      end)
  end
end

VerifyOff.run(System.argv())
