# MIX_ENV=test mix run --no-start scripts/verify_off.exs tmp/off-meals.jsonl [--valutati | --all | --spesaveg | --ids FILE | --refresh PRIOR CHANGED [--ids FILE]] [--strict-store | --store=Esselunga] [--tool=frullatore]
# The same replacement request for each product. No user data, Repo or network.
Code.require_file("culinary_trial.exs", __DIR__)

defmodule VerifyOff do
  alias Dispensa.{Bands, Kitchen, Kitchens, Menu, MenuForms, Planner, Stores}

  @today ~D[2027-01-11]

  def run([path | opts]) do
    {tools, opts} = Enum.split_with(opts, &String.starts_with?(&1, "--tool="))
    tools = Enum.map(tools, &String.replace_prefix(&1, "--tool=", ""))
    true = Enum.all?(tools, &(&1 in Enum.map(Dispensa.Tools.all(), fn {id, _, _} -> id end)))
    initial = Enum.reduce(tools, Kitchen.initial(), &Dispensa.Tools.put(&2, &1, true))
    {shops, opts} = Enum.split_with(opts, &String.starts_with?(&1, "--store="))

    store =
      case shops do
        [] ->
          nil

        ["--store=" <> name] ->
          true = name in Stores.retailers()
          name
      end

    strict_store = store != nil or "--strict-store" in opts
    opts = List.delete(opts, "--strict-store")

    {prior, forced, opts} =
      case opts do
        ["--refresh", previous, changed | scope] when not strict_store and tools == [] ->
          true = scope == [] or match?(["--ids", _], scope)
          true = Path.expand(path) != Path.expand(previous)
          rows = File.stream!(previous) |> Enum.map(&Jason.decode!/1)

          true =
            Enum.all?(
              rows,
              &(&1["strict_store"] == nil and &1["confirmed_tools"] in [nil, []] and
                  Map.has_key?(&1, "dish"))
            )

          by_id = Map.new(rows, &{&1["id"], &1})
          true = map_size(by_id) == length(rows)

          {by_id, MapSet.new(Jason.decode!(File.read!(changed))),
           if(scope == [], do: ["--all"], else: scope)}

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
    base = Kitchens.planned(initial, %{"stores" => [], "favour" => []}, @today)

    store_bases =
      if strict_store do
        Map.new(if(store, do: [store], else: Stores.retailers()), fn shop ->
          {shop,
           Kitchens.planned(
             initial,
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
      if opts != ["--all"],
        do: true = Dispensa.Catalog.enriched(MenuForms.apply_to(food)) == Map.fetch!(foods, id)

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
          Enum.any?(Stores.outlets(foods[id]), &Map.has_key?(store_bases, &1))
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
                CulinaryTrial.sensible?(foods[item], q)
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

            shop =
              if strict_store, do: Enum.find(Stores.outlets(f), &Map.has_key?(store_bases, &1))

            chosen_base = if strict_store, do: store_bases[shop], else: base

            dish =
              cond do
                retained[id] ->
                  retained[id]

                chosen_base && Planner.suggestible_food?(id, f) ->
                  CulinaryTrial.trial(chosen_base, foods, recipes, id, i, shop)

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
              confirmed_tools: tools,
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
end

VerifyOff.run(System.argv())
