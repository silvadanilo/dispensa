defmodule Dispensa.Kitchen do
  @moduledoc """
  One document per authenticated kitchen. A version includes the diary and inventory, so
  checking off a dish and using its ingredients is an atomic operation.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Dispensa.{
    Costs,
    DynamicRecipes,
    Menu,
    Pairings,
    Plan,
    Planner,
    Product,
    Repo,
    Stock,
    Stores,
    Taste,
    Times
  }

  @primary_key {:key, :string, autogenerate: false}
  schema "kitchen_documents" do
    field :body, :map
    field :version, :integer, default: 1
    timestamps(type: :utc_datetime)
  end

  @slots ~w(breakfast lunch snack dinner)
  @keys for day <- 0..6, slot <- @slots, do: {day, slot}
  @modes Times.values()
  # The effort of a recipe: it only narrows a search in the pantry.
  @efforts ~w(any instant express cook)
  @targets %{
    "kcal" => 2400,
    "protein" => 130,
    "carbs" => 290,
    "fat" => 80,
    "set" => false
  }
  def slots, do: @slots

  def initial(scope \\ :home),
    do: %{
      "targets" => Map.merge(@targets, %{"pizza" => scope == :home, "gluten" => scope == :home}),
      "stores" => Stores.defaults(scope),
      "ratings" => %{},
      "recipe_ratings" => %{},
      "stock" => %{},
      "weeks" => %{},
      "foods" => %{},
      "recipes" => %{}
    }

  # Scopes come only from the server's authentication boundary, never the form.
  def load(:home), do: get_or_create(:home, "home")

  def load({:user, id} = scope) when is_integer(id) and id > 0,
    do: get_or_create(scope, "user:#{id}")

  defp get_or_create(scope, key) do
    doc = Repo.get(__MODULE__, key) || begin_kitchen(scope, key)
    # Existing documents may predate preferences. Preserve explicit empty lists.
    %{doc | body: Map.put_new(doc.body, "stores", Stores.defaults(scope))}
  end

  defp begin_kitchen(scope, key) do
    Repo.insert!(%__MODULE__{key: key, body: initial(scope)}, on_conflict: :nothing)
    Repo.get!(__MODULE__, key)
  end

  def save(doc, body) do
    doc |> change(body: body) |> optimistic_lock(:version) |> Repo.update()
  rescue
    Ecto.StaleEntryError -> :stale
  end

  # Never rewrite the historic recipe IDs when the product index grows.
  def catalog("catalog") do
    paths = [
      Application.app_dir(:dispensa, "priv/catalog.json")
      | Path.wildcard(Application.app_dir(:dispensa, "priv/products/*.json"))
    ]

    for path <- paths, f <- Jason.decode!(File.read!(path)), into: %{} do
      if Path.basename(path) == "catalog.json" do
        {f["id"], f}
      else
        {f["id"], Map.put_new(f, "added_at", DateTime.to_unix(~U[2026-12-19 00:00:00Z]))}
      end
    end
  end

  def catalog("recipes" = name) do
    Application.app_dir(:dispensa, "priv/#{name}.json")
    |> File.read!()
    |> Jason.decode!()
    |> Map.new(&{&1["id"], &1})
  end

  def week_id(date), do: date |> Date.beginning_of_week() |> Date.to_iso8601()
  def key({day, slot}), do: "#{day}-#{slot}"
  def meals(body, week), do: get_in(body, ["weeks", week, "meals"]) || %{}

  defp weekly_mode(body, k) do
    Times.normalize(body["weekly_modes"][key(k)] || body["targets"]["mode"])
  end

  def weekly_modes(body), do: Map.new(@keys, &{&1, weekly_mode(body, &1)})

  # Older kitchens already stored individual choices within a dated week.
  # Keep those choices local, even when they happen to match the routine.
  def exceptions(body, week) do
    saved = body["weeks"][week]["modes"] || %{}
    for k <- @keys, mode = saved[key(k)], into: %{}, do: {k, Times.normalize(mode)}
  end

  @doc "The time available for one meal, from this week's exception or the usual week."
  def meal_mode(body, week, k) do
    case body["weeks"][week]["modes"][key(k)] do
      nil -> weekly_mode(body, k)
      mode -> Times.normalize(mode)
    end
  end

  def meal_modes(body, week), do: Map.new(@keys, &{&1, meal_mode(body, week, &1)})

  def day_modes(body, week) do
    for day <- 0..6, into: %{} do
      case Enum.uniq(Enum.map(@slots, &meal_mode(body, week, {day, &1}))) do
        [mode] -> {day, mode}
        _ -> {day, "mixed"}
      end
    end
  end

  @doc """
  Edit the recurring timetable and the exceptions for one week together.
  Keys are {weekday, slot}. Only an explicit "inherit" removes an exception.
  A subsequent save persists the entire result under one optimistic lock.
  """
  def schedule(body, week, foods, recipes, weekly_changes, exception_changes, today) do
    recurring = body["weekly_modes"] || %{}
    weekly = change_modes(recurring, weekly_changes, %{})
    saved = body["weeks"][week]["modes"] || %{}
    dated = change_modes(saved, exception_changes, meals(body, week))

    {next, weeks} =
      if recurring == weekly do
        {body, []}
      else
        first = week_id(today)
        future = for {id, _} <- body["weeks"], id >= first, do: id
        {Map.put(body, "weekly_modes", weekly), future}
      end

    {next, weeks} =
      if saved == dated do
        {next, weeks}
      else
        plan = body["weeks"][week] || empty_week(week)
        {put_in(next, ["weeks", week], Map.put(plan, "modes", dated)), [week | weeks]}
      end

    # Compare final effective modes once. A holiday can be entered in the
    # same save as the routine, without first generating the ordinary meal.
    weeks
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.reduce_while({:ok, next}, fn id, {:ok, acc} ->
      first_day = if today, do: Date.diff(today, Date.from_iso8601!(id)), else: 0
      old = meals(body, id)

      requested =
        for {day, _} = k <- @keys,
            day >= first_day or (id == week and saved[key(k)] != dated[key(k)]),
            editable?(old[key(k)]),
            meal_mode(body, id, k) != meal_mode(acc, id, k),
            do: k

      cond do
        !body["weeks"][id] -> plan(acc, id, foods, recipes, :all, today)
        requested == [] -> {:ok, acc}
        true -> plan(acc, id, foods, recipes, {:meals, requested}, today)
      end
      |> case do
        {:ok, _} = result -> {:cont, result}
        {:error, {:unavailable, k}} -> {:halt, {:error, {:unavailable, id, k}}}
      end
    end)
  end

  defp editable?(meal), do: !meal["done"] and !meal["pin"]

  defp change_modes(saved, changes, meals) do
    Enum.reduce(@keys, saved, fn k, modes ->
      id = key(k)

      case editable?(meals[id]) && changes[k] do
        "inherit" -> Map.delete(modes, id)
        mode when mode in @modes -> Map.put(modes, id, mode)
        _ -> modes
      end
    end)
  end

  # A swap or bulk regeneration receives a mode, not a request to freeze
  # the inherited setting. Preserve any pre-existing, unchanged override.
  defp select_mode(body, saved, k, mode) do
    id = key(k)

    cond do
      saved[id] == mode -> saved
      weekly_mode(body, k) == mode -> Map.delete(saved, id)
      true -> Map.put(saved, id, mode)
    end
  end

  defp empty_week(week) do
    %{
      "seed" => Date.diff(Date.from_iso8601!(week), ~D[2026-01-05]),
      "meals" => %{},
      "modes" => %{}
    }
  end

  @doc "Retry empty slots in a saved week, keeping every existing meal and all previous days."
  def fill_missing(body, week, foods, recipes, today) do
    old = meals(body, week)
    first_day = Date.diff(today, Date.from_iso8601!(week))

    missing =
      for {day, _} = k <- @keys,
          day >= first_day,
          not Map.has_key?(old, key(k)),
          not Times.closed?(meal_mode(body, week, k)),
          do: k

    if missing == [] or is_nil(body["weeks"][week]) do
      body
    else
      # Only absent keys are requested, so no existing dish can become unavailable.
      {:ok, next} = plan(body, week, foods, recipes, {:meals, missing}, today)
      # A failed retry must not advance the seed or trigger a database write.
      if meals(next, week) == old, do: body, else: next
    end
  end

  def generate(body, week, foods, recipes, change \\ :all, today \\ nil)

  # A bulk edit can cover unchanged or frozen cells. Keep inherited times
  # implicit and leave the seed alone when no meal actually needs replanning.
  def generate(body, week, foods, recipes, {:meals, changes}, today) do
    edits =
      for k <- @keys,
          mode = changes[k],
          mode in @modes,
          mode != meal_mode(body, week, k),
          into: %{},
          do: {k, if(mode == weekly_mode(body, k), do: "inherit", else: mode)}

    case schedule(body, week, foods, recipes, %{}, edits, today) do
      {:error, {:unavailable, ^week, k}} -> {:error, {:unavailable, k}}
      result -> result
    end
  end

  def generate(body, week, foods, recipes, {:swap, k, mode, true}, %Date{} = today) do
    skip = List.wrap(meals(body, week)[key(k)]["id"])
    limit = Times.limit(mode)
    request = %{key: k, mode: "any", skip: skip, food: nil, max_total: limit}

    case stock_meal(body, week, foods, recipes, request, today) do
      {:ok, _, draft} -> {:ok, draft}
      _ -> {:error, "Nessuna alternativa con le scorte disponibili per questo pasto."}
    end
  end

  def generate(body, week, foods, recipes, change, today),
    do: plan(body, week, foods, recipes, change, today)

  @doc """
  A single-meal preview, with no writes. The caller can exclude previously
  shown recipes and must verify the same offer again before saving the draft.
  """
  def stock_meal(body, week, foods, recipes, {k, mode, skip}, today),
    do: stock_meal(body, week, foods, recipes, {k, mode, skip, nil}, today)

  def stock_meal(body, week, foods, recipes, {k, mode, skip, food}, today) do
    request = %{key: k, mode: mode, skip: skip, food: food, max_total: nil}
    stock_meal(body, week, foods, recipes, request, today)
  end

  def stock_meal(
        body,
        week,
        foods,
        recipes,
        %{key: {day, _} = k, mode: mode, skip: skip, food: food, max_total: limit} = request,
        %Date{} = today
      )
      when k in @keys and mode in @efforts and is_list(skip) and (is_nil(food) or is_binary(food)) and
             (is_nil(limit) or (is_integer(limit) and limit > 0)) do
    date = Date.add(Date.from_iso8601!(week), day)
    current = meals(body, week)[key(k)]

    cond do
      Date.before?(date, today) ->
        {:error, :past}

      !editable?(current) ->
        {:error, :locked}

      not Enum.any?(body["stock"], fn {_, q} -> q > 0 end) ->
        {:error, :empty}

      true ->
        hints = Costs.planning(body, foods, week, today)

        filters = [
          avoid: skip,
          use_food: food,
          max_total: limit,
          seen: request[:seen],
          effort: mode,
          hints: hints
        ]

        case plan(body, week, foods, recipes, {:swap, k, nil, true}, today, filters) do
          {:ok, draft} ->
            meal = meals(draft, week)[key(k)]
            all = recipes |> Map.merge(body["recipes"]) |> Map.merge(draft["recipes"])
            recipe = recipe(meal, all)
            amounts = meal["items"] || recipe["items"]
            expires = Map.take(hints.expiries, Map.keys(amounts))
            shared = shared_stock(body, week, k, all, amounts, hints)

            offer = %{
              recipe: recipe,
              items: amounts,
              products: Map.take(foods, Map.keys(amounts)),
              expires: expires,
              shared: shared,
              replaces: recipe(current, all)["name"]
            }

            {:ok, offer, draft}

          {:error, _} ->
            {:error, :unavailable}
        end
    end
  end

  def stock_meal(_, _, _, _, _, _), do: {:error, :invalid}

  # A single serving is checked against today's real stock. Show when
  # using it leaves less than the other unlogged meals would need.
  defp shared_stock(body, week, selected, recipes, amounts, hints) do
    meals = meals(body, week)

    left =
      for {day, _} = k <- @keys,
          k != selected and day >= hints.first_day,
          m = meals[key(k)],
          !m["done"],
          reduce: Stock.new(body["stock"]) do
        balance -> Stock.reserve(balance, items(m, recipes) || %{}, day, hints)
      end

    for {id, q} <- amounts, Stock.quantity(left.left[id] || 0) < q, do: id
  end

  defp plan(body, week, foods, recipes, change, today, filters \\ []) do
    prev = body["weeks"][week] || empty_week(week)

    seed = prev["seed"] + 1
    old = prev["meals"]

    saved = prev["modes"] || %{}

    first_day =
      if today && body["weeks"][week] && (change == :all or match?({:week, _}, change)),
        do: Date.diff(today, Date.from_iso8601!(week)),
        else: 0

    # Locks protect saved meals. A missing past meal has no lock and
    # must also stay outside the set the planner can fill.
    active_keys = for {day, _} = k <- @keys, day >= first_day, do: k

    {requested, modes, stock_only, avoid} =
      case change do
        :all ->
          {active_keys, saved, false, %{}}

        {:week, mode} ->
          {active_keys, Enum.reduce(active_keys, saved, &select_mode(body, &2, &1, mode)), false,
           %{}}

        {:days, changes} ->
          keys = for {day, _} = k <- @keys, Map.has_key?(changes, day), do: k

          modes =
            Enum.reduce(keys, saved, fn {day, _} = k, acc ->
              select_mode(body, acc, k, changes[day])
            end)

          {keys, modes, false, %{}}

        {:meals, keys} ->
          {keys, saved, false, %{}}

        {:swap, k, m, home} ->
          avoid = filters[:avoid] || List.wrap(get_in(old, [key(k), "id"]))
          modes = if m, do: select_mode(body, saved, k, m), else: saved
          {[k], modes, home, %{k => avoid}}
      end

    times = Map.new(@keys, &{&1, Times.normalize(modes[key(&1)] || weekly_mode(body, &1))})
    closed = for {k, time} <- times, Times.closed?(time), into: %{}, do: {k, time}

    locked =
      for {day, _} = k <- @keys,
          meal = old[key(k)],
          meal["done"] || meal["pin"] || day < first_day || k not in requested,
          # Nothing to cook when the person eats out: the planned dish goes.
          !(k in requested && closed[k] && editable?(meal)),
          do: {k, meal}

    # A locked dish can have its own portions. Give each such occurrence its
    # own ID during optimisation, preserving the original ID in the diary.
    {locks, snapshots} =
      Enum.reduce(locked, {%{}, []}, fn {k, m}, {ls, rs} ->
        if m["items"] do
          id = "snapshot-" <> key(k)

          original = body["recipes"][m["id"]] || recipes[m["id"]] || %{}

          r =
            Map.merge(original, %{
              "id" => id,
              "original_id" => m["id"],
              "slots" => [],
              "items" => m["items"]
            })

          {Map.put(ls, k, id), [r | rs]}
        else
          {Map.put(ls, k, m["id"]), rs}
        end
      end)

    hints = filters[:hints] || if today, do: Costs.planning(body, foods, week, today), else: %{}
    t = body["targets"]

    opts = %{
      kcal: t["kcal"],
      protein: t["protein"],
      carbs: t["carbs"],
      fat: t["fat"],
      salt: t["salt"],
      fiber: t["fiber"],
      gluten: Map.get(t, "gluten", true),
      adaptive: t["set"] == true,
      pizza: t["pizza"],
      ratings: body["ratings"],
      recipe_ratings: body["recipe_ratings"],
      use_whole: body["use_whole"] || %{},
      taste: Taste.build(body, recipes, foods, week),
      stock: body["stock"],
      stores: body["stores"],
      requested: Enum.reject(requested, &is_map_key(closed, &1)),
      closed: closed,
      locks: locks,
      seed: seed,
      avoid: avoid,
      consumed_keys: for({k, m} <- locked, m["done"], do: k)
    }

    opts = Map.merge(opts, hints)

    {plan, recipes} =
      if stock_only,
        do: from_pantry(body, foods, recipes, snapshots, opts, filters),
        else: from_menu(body, week, foods, recipes, snapshots, times, opts)

    with :ok <- check_plan(change, plan, opts, old) do
      # A missing historical product can keep a lock out of the optimiser.
      # Always preserve the saved meal in that case, including on a swap.
      retained = Map.new(locked, fn {k, meal} -> {key(k), meal} end)

      next =
        for {k, serving} <- plan, not Map.has_key?(locks, k), into: retained do
          {key(k), planned_meal(recipes[serving.id], serving, stock_only)}
        end

      week_plan = Map.merge(prev, %{"meals" => next, "modes" => modes, "seed" => seed})

      body =
        Enum.reduce(next, body, fn {_, meal}, acc ->
          DynamicRecipes.remember(acc, recipes[meal["id"]])
        end)

      body =
        body
        |> put_in(["weeks", week], week_plan)
        |> prune_dynamic_recipes()

      {:ok, body}
    end
  end

  # Only what is at home, for one meal: the pantry generator also knows how to
  # use remainders and to adapt the directions to them.
  defp from_pantry(body, foods, recipes, snapshots, opts, filters) do
    opts =
      Map.merge(opts, %{
        stock_only: true,
        use_food: filters[:use_food],
        max_total: filters[:max_total],
        seen: filters[:seen],
        modes: Map.new(opts.requested, &{&1, filters[:effort] || "any"})
      })

    recipes = DynamicRecipes.expand(recipes, foods, body, true, opts)
    {Planner.portion_plan(foods, Map.values(recipes) ++ snapshots, opts), recipes}
  end

  # The usual proposal: few packs that combine, following the plan.
  defp from_menu(body, week, foods, recipes, snapshots, times, opts) do
    opts =
      opts
      |> Map.merge(Plan.options(body, foods))
      |> Map.merge(%{
        minutes: Map.new(times, fn {k, time} -> {k, Times.limit(time)} end),
        modes: Map.new(@keys, &{&1, "any"}),
        pairings: Pairings.table(),
        familiar: familiar(body, week, recipes),
        use_soon: body["use_soon"] || %{},
        month: Date.from_iso8601!(week).month
      })

    recipes = DynamicRecipes.expand(recipes, foods, body, false, opts)
    result = Menu.plan(foods, Map.values(recipes) ++ snapshots, opts)
    {result.meals, Map.merge(recipes, result.recipes)}
  end

  # What was on the table in the previous week needs no new choice at the shop.
  defp familiar(body, week, recipes) do
    before = week |> Date.from_iso8601!() |> Date.add(-7) |> Date.to_iso8601()
    known = Map.merge(recipes, body["recipes"] || %{})

    for {_, meal} <- meals(body, before),
        {id, _} <- items(meal, known),
        into: MapSet.new(),
        do: id
  end

  @doc "Keep the serving and any pantry-specific directions with this occurrence only."
  def planned_meal(recipe, serving, stock_only) do
    meal =
      if is_nil(recipe["template"]) and serving.items == recipe["items"],
        do: %{"id" => serving.id},
        else: %{"id" => serving.id, "items" => serving.items}

    override = recipe["pantry"]

    if stock_only && is_map(override) && map_size(override) > 0,
      do: Map.put(meal, "pantry", Map.take(override, ~w(name steps))),
      else: meal
  end

  @doc "Retain generated recipes used by a meal or vote, along with all private recipes."
  def prune_dynamic_recipes(body) do
    used =
      for {_, w} <- body["weeks"] || %{},
          {_, m} <- w["meals"] || %{},
          id = m["id"],
          into: MapSet.new(Map.keys(body["recipe_ratings"] || %{})),
          do: id

    update_in(body["recipes"], fn saved ->
      Map.reject(saved || %{}, fn {id, r} ->
        r["template"] != nil and not MapSet.member?(used, id)
      end)
    end)
  end

  defp check_plan({:swap, k, _, _}, plan, opts, _old) do
    if !plan[k] || opts.locks[k] do
      {:error,
       "Nessuna alternativa con questi filtri. Prova a cambiare modalità o a comporre il pasto."}
    else
      :ok
    end
  end

  # A stricter time limit must never silently erase an existing dish.
  defp check_plan({scope, _}, plan, opts, old) when scope in [:days, :meals] do
    case Enum.find(opts.requested, &(Map.has_key?(old, key(&1)) and not Map.has_key?(plan, &1))) do
      nil -> :ok
      k -> {:error, {:unavailable, k}}
    end
  end

  defp check_plan(_, _, _, _), do: :ok

  def recipe(%{"id" => id, "pantry" => override}, recipes) when is_map(override),
    do: Map.merge(recipes[id] || %{}, Map.take(override, ~w(name steps)))

  def recipe(m, recipes), do: recipes[m["id"]]

  def items(m, recipes), do: m["items"] || get_in(recipes, [m["id"], "items"]) || %{}

  def add(a, b) when is_map(b),
    do: Map.merge(a, b, fn _, x, y -> Product.round_qty(x + y) end)

  def add(a, _), do: a

  def sum(meals, recipes),
    do: Enum.reduce(meals, %{}, fn {_, m}, acc -> add(acc, items(m, recipes)) end)

  # A meal left unrecorded on a past day no longer needs shopping, and must not
  # reserve stock that later meals can use.
  def upcoming(meals, hints) do
    first = hints[:first_day] || 0
    Map.filter(meals, fn {k, _} -> String.to_integer(String.first(k)) >= first end)
  end

  def shopping(meals, recipes, foods, stock, choices \\ [], hints \\ %{}) do
    balance =
      for {key, m} <- meals, !m["done"], reduce: Stock.new(stock) do
        current ->
          day = key |> String.first() |> String.to_integer()
          Stock.reserve(current, items(m, recipes), day, hints)
      end

    for {id, q} <- balance.needed, remaining = Product.round_qty(q), remaining > 0 do
      f = foods[id]
      packs = Stock.packs(remaining, f["pack"])

      %{
        id: id,
        food: f,
        shop: Stores.shop(f, choices),
        need: remaining,
        packs: packs,
        buy: if(packs, do: Product.round_qty(packs * f["pack"]), else: remaining)
      }
    end
    |> Enum.sort_by(&{Stores.order(&1.shop, choices), &1.shop, &1.food["name"]})
  end

  def toggle_done(body, week, k, recipes) do
    m = meals(body, week)[k]

    {next, stock} =
      if m["done"] do
        {Map.drop(m, ["done", "used", "trial"]), add(body["stock"], m["used"] || %{})}
      else
        used =
          for {id, q} <- items(m, recipes),
              qty = Product.round_qty(min(Map.get(body["stock"], id, 0), q)),
              qty > 0,
              into: %{},
              do: {id, qty}

        stock = Map.merge(body["stock"], used, fn _, a, b -> Product.round_qty(a - b) end)
        {Map.merge(m, %{"done" => true, "used" => used}), stock}
      end

    body |> put_in(["weeks", week, "meals", k], next) |> Map.put("stock", stock)
  end

  # The same restrictions apply both when displaying a choice and when
  # accepting a click from a potentially stale browser panel.
  def available?(body, recipe, foods) do
    prefs = body["stores"]

    (not prefs["strict"] or Stores.outside_items(recipe["items"], foods, prefs["preferred"]) == []) and
      body["recipe_ratings"][recipe["id"]] != 1 and
      not Enum.any?(recipe["items"], fn {id, _} -> body["ratings"][id] == 1 end)
  end

  @doc "Always use up a whole pack of this product in new proposals. Saved meals do not change."
  def use_whole(body, id, true),
    do: Map.put(body, "use_whole", Map.put(body["use_whole"] || %{}, id, true))

  def use_whole(body, id, false),
    do: Map.put(body, "use_whole", Map.delete(body["use_whole"] || %{}, id))

  @doc "Save a vote. One star also drops the dish from pending meals, never from days before today."
  def rating(body, field, id, value, recipes, today \\ nil) do
    votes = if value == 0, do: Map.delete(body[field], id), else: Map.put(body[field], id, value)
    body = Map.put(body, field, votes)

    if value == 1 do
      # Invalidate affected suggestions in all open weeks, preserving the past.
      weeks =
        Map.new(body["weeks"], fn {week, w} ->
          first_day = if today, do: Date.diff(today, Date.from_iso8601!(week)), else: 0
          past = for {day, _} = k <- @keys, day < first_day, do: key(k)

          rest =
            Map.reject(w["meals"], fn {k, m} ->
              k not in past && !m["done"] && !m["pin"] &&
                if(field == "ratings",
                  do: Map.has_key?(items(m, recipes), id),
                  else: m["id"] == id
                )
            end)

          {week, Map.put(w, "meals", rest)}
        end)

      Map.put(body, "weeks", weeks)
    else
      body
    end
  end
end
