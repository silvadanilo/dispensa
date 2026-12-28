defmodule Dispensa.Kitchen do
  @moduledoc """
  One document per authenticated kitchen. A version includes the diary and inventory, so
  checking off a dish and using its ingredients is an atomic operation.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Dispensa.{
    Breakfasts,
    Cookbook,
    Costs,
    DynamicRecipes,
    Extras,
    Ideas,
    Invention,
    Menu,
    Novelty,
    Pairings,
    Plan,
    Planner,
    Product,
    Repo,
    Rules,
    Stock,
    Stores,
    Sweets,
    Taste,
    Times,
    Tools,
    Trials,
    Substitutions,
    WeeklyDishes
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
      "targets" => Map.put(@targets, "gluten", scope == :home),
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
    %{
      doc
      | body: doc.body |> Map.put_new("stores", Stores.defaults(scope)) |> WeeklyDishes.migrate()
    }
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
    cached_catalog("catalog", &Dispensa.Catalog.load/0)
  end

  def catalog("recipes" = name) do
    cached_catalog(name, fn ->
      Application.app_dir(:dispensa, "priv/#{name}.json")
      |> File.read!()
      |> Jason.decode!()
      |> Map.new(&{&1["id"], &1})
    end)
  end

  # A separate persistent term copies the catalogue. Store only the derived
  # index and pair it with the original at read time for exact card comparisons.
  @doc false
  def catalog_index(key, build) do
    foods = catalog("catalog")

    index =
      case :persistent_term.get(key, nil) do
        nil -> tap(Dispensa.Catalog.index(key, foods, build), &:persistent_term.put(key, &1))
        cached -> cached
      end

    {foods, index}
  end

  defp cached_catalog(name, loader) do
    key = {__MODULE__, :catalog, name}

    case :persistent_term.get(key, nil) do
      nil ->
        :persistent_term.put(key, loader.())
        :persistent_term.get(key)

      data ->
        data
    end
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

  @doc """
  Edit the recurring timetable and the exceptions for one week together.
  Keys are {weekday, slot}. Only an explicit "inherit" removes an exception.
  A dish that is already quick enough for the new time stays where it is.
  A subsequent save persists the entire result under one optimistic lock.
  """
  def schedule(body, week, foods, recipes, weekly_changes, exception_changes, today) do
    recurring = body["weekly_modes"] || %{}
    weekly = change_modes(recurring, weekly_changes, %{})

    {next, weeks} =
      if recurring == weekly do
        {body, []}
      else
        first = week_id(today)
        future = for {id, _} <- body["weeks"], id >= first, do: id
        {body |> Map.put("weekly_modes", weekly) |> keep_past_times(body, today), future}
      end

    # «Ogni giorno» clears the exceptions of the days to come, not of those gone.
    gone = if today, do: Date.diff(today, Date.from_iso8601!(week)), else: 0

    exception_changes =
      Map.reject(exception_changes, fn {{day, _}, mode} -> mode == "inherit" and day < gone end)

    saved = next["weeks"][week]["modes"] || %{}
    dated = change_modes(saved, exception_changes, meals(body, week))

    {next, weeks} =
      if saved == dated do
        {next, weeks}
      else
        plan = next["weeks"][week] || empty_week(week)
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
            Map.has_key?(WeeklyDishes.all(acc), key(k)) or
              not quick_enough?(old[key(k)], meal_mode(acc, id, k), recipes),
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

  @doc """
  The usual week holds from today on. A lunch that becomes «Salto» was not
  skipped last month too: the days already gone keep what was true in `before`,
  because the averages of the diary depend on it.
  """
  def keep_past_times(body, _, nil), do: body

  def keep_past_times(body, before, today) do
    weeks =
      Map.new(body["weeks"], fn {id, plan} ->
        gone = Date.diff(today, Date.from_iso8601!(id))

        modes =
          for {day, _} = k <- @keys,
              day < gone,
              mode = meal_mode(before, id, k),
              now = meal_mode(body, id, k),
              mode != now and (Times.closed?(mode) or Times.closed?(now)),
              into: plan["modes"] || %{},
              do: {key(k), mode}

        {id, if(modes == (plan["modes"] || %{}), do: plan, else: Map.put(plan, "modes", modes))}
      end)

    Map.put(body, "weeks", weeks)
  end

  @doc """
  Say afterwards that a meal of a day gone by was skipped or eaten out. Its dish
  goes, and nothing else is composed. What was logged does not change.
  """
  def missed(body, date, slot, value) when value in ~w(out skip) do
    {week, k} = place({date, slot})

    cond do
      is_nil(body["weeks"][week]) ->
        {:error, "Di quel giorno non ho il menù."}

      meals(body, week)[k]["done"] ->
        {:error, "Quel pasto è già segnato: prima togli la spunta."}

      true ->
        plan = body["weeks"][week]
        modes = Map.put(plan["modes"] || %{}, k, value)
        plan = plan |> keep_meals(Map.delete(plan["meals"], k)) |> Map.put("modes", modes)
        {:ok, put_in(body, ["weeks", week], plan)}
    end
  end

  defp editable?(meal), do: !meal["done"] and !meal["pin"]

  defp quick_enough?(nil, _, _), do: false

  defp quick_enough?(meal, mode, recipes) do
    limit = Times.limit(mode)
    needed = Times.needed(recipe(meal, recipes))

    cond do
      Times.closed?(mode) -> false
      is_nil(limit) -> true
      is_binary(meal["ready"]) -> true
      true -> is_number(needed) and needed <= limit
    end
  end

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

  @doc """
  Forget the dishes still to be eaten, so that the weeks are composed again,
  for instance on a new plan. What was eaten or pinned stays, and so does a
  portion already cooked. With a week, only that one is touched.
  """
  def restart(body, today, only \\ nil) do
    weeks =
      for {id, plan} <- body["weeks"],
          plan =
            if(id >= week_id(today) and only in [nil, id],
              do: reset(plan, id, body, today, only),
              else: plan
            ),
          into: %{},
          do: {id, plan}

    Map.put(body, "weeks", weeks)
  end

  defp reset(plan, id, body, today, only) do
    first_day = Date.diff(today, Date.from_iso8601!(id))

    kept =
      Map.filter(plan["meals"], fn {key, meal} ->
        String.to_integer(String.first(key)) < first_day or meal["done"] == true or
          if(is_binary(meal["ready"]),
            do: stays?(body, meal["ready"], today, only),
            else: not editable?(meal)
          )
      end)

    plan
    |> keep_meals(kept)
    |> Map.put("seed", (plan["seed"] || 0) + 1)
    |> Map.delete("tried")
  end

  # The place after dinner belongs to the day, and stays with the next dish too:
  # the week remembers it while there is no dish.
  defp keep_meals(plan, kept) do
    known = Map.keys(plan["meals"]) ++ (plan["late"] || [])
    waiting = for key <- Enum.uniq(known), moved?(plan, key), not is_map_key(kept, key), do: key
    plan = Map.put(plan, "meals", kept)
    if waiting == [], do: Map.delete(plan, "late"), else: Map.put(plan, "late", waiting)
  end

  # A second portion follows the meal it is cooked with: eaten, pinned, of a day
  # already gone or of another week, that one is not composed again.
  defp stays?(body, source, today, only) do
    {date, meal} = source(body, source)

    is_map(meal) and
      (not editable?(meal) or Date.before?(date, today) or only not in [nil, week_id(date)])
  end

  defp source(body, source) do
    [week, key] = String.split(source, "/", parts: 2)
    day = String.to_integer(String.first(key))
    {Date.add(Date.from_iso8601!(week), day), meals(body, week)[key]}
  end

  @doc """
  Keep the second portions true. When the meal they were to be cooked with has
  another dish, they follow it. When nobody cooks it any more, because the person
  eats out or had a pizza, the lunch gets back the dish it had, or stays empty
  to be composed. A lunch already eaten, or of a day before today, does not change.
  """
  def follow_doubles(body, recipes, today) do
    for {week, plan} <- body["weeks"] || %{},
        {key, %{"ready" => source} = lunch} when is_binary(source) <- plan["meals"] || %{},
        lunch["done"] != true,
        not Date.before?(elem(source(body, "#{week}/#{key}"), 0), today),
        reduce: body do
      body ->
        {_, meal} = source(body, source)
        path = ["weeks", week, "meals"]

        cond do
          is_map(meal) and meal["id"] == lunch["id"] ->
            body

          is_map(meal) and not Extras.free?(meal) ->
            second = Map.merge(lunch, %{"id" => meal["id"], "items" => items(meal, recipes)})
            put_in(body, path ++ [key], second)

          map_size(lunch["was"] || %{}) > 0 ->
            put_in(body, path ++ [key], lunch["was"])

          true ->
            update_in(body, path, &Map.delete(&1, key))
        end
    end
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

  @doc """
  Compose a week the kitchen has not seen yet, or complete it. Days already
  gone stay empty: nobody ate those dishes.
  """
  def compose(body, week, foods, recipes, today) do
    body
    |> Map.update!("weeks", &Map.put_new(&1, week, empty_week(week)))
    |> fill_missing(week, foods, recipes, today)
  end

  @doc """
  Compose again what is still to eat on a day, so that it closes near the plan
  after a pizza at lunch or a meal left halfway. What was logged, pinned or eaten
  outside the menu stays, and so do the other days. `:error` when no other dish
  brings the day closer.
  """
  def adjust(body, date, foods, recipes, today) do
    week = week_id(date)
    day = Date.day_of_week(date) - 1

    open =
      for {^day, _} = k <- @keys,
          meal = meals(body, week)[key(k)],
          editable?(meal) and not Extras.free?(meal) and is_nil(meal["ready"]),
          do: k

    goal = Enum.at(body["plan"]["days"] || [], day) || body["targets"]["kcal"]

    gap = fn body ->
      known = Map.merge(recipes, body["recipes"])

      planned =
        for {^day, _} = k <- @keys, meal = meals(body, week)[key(k)], reduce: 0 do
          sum -> sum + Planner.totals(foods, Map.take(items(meal, known), Map.keys(foods))).kcal
        end

      abs(planned + Extras.totals(body, date).kcal - goal)
    end

    with true <- open != [],
         {:ok, next} <- plan(body, week, foods, recipes, {:meals, open}, today),
         true <- gap.(next) < gap.(body) - 50 do
      {:ok, next}
    else
      _ -> :error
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
  Other dishes for one meal, best first, each different from the ones before.
  Nothing is written. Asked for by the person, so a pinned dish can change too.

  * `:count`: how many at most;
  * `:same`: the dish of now is an answer too, as when it is looked for by name;
  * `:home`: only with what is at home now, in quantities that are there;
  * `:with`: sets of products, the dish has at least one of each;
  * `:minutes`: `:any` for no limit instead of the time of the meal;
  * `:ask_tools`: also the techniques that wait for a tool nobody spoke about;
  * `:at_most`: the largest quantity of some products;
  * `:count` as `:all`: every dish, whatever two of them have in common;
  * `:only`: a function that accepts or refuses `%{name, parts, hands}`, where
    `parts` are `{id, quantity}` and a plate composed here has no name yet.
  """
  def ideas(body, week, key, foods, recipes, today, asked \\ []) do
    {day, slot} = k = Enum.find(@keys, &(key(&1) == key))
    count = asked[:count] || 5
    home = asked[:home] == true
    meal = meals(body, week)[key]

    body =
      if meal["pin"],
        do: put_in(body, ["weeks", week, "meals", key, "pin"], false),
        else: body

    now = body["recipes"][meal["id"]] || recipes[meal["id"]] || %{}
    same = asked[:same] == true
    filters = if same, do: [avoid: []], else: []
    request = request(body, week, foods, recipes, {:swap, k, nil, false}, today, filters)

    must = asked[:with] || []

    opts =
      Map.merge(request.opts, %{
        must: must,
        ask_tools: asked[:ask_tools] == true,
        at_most: asked[:at_most] || %{}
      })

    opts =
      if home do
        date = Date.add(Date.from_iso8601!(week), day)

        # What is there now, not what will be after the shopping.
        Map.merge(opts, %{
          home: true,
          stock: body["stock"] |> Stock.with_staples() |> Stock.on_day(day, opts),
          reserved: reserved(body, recipes, today, [{date, slot}])
        })
      else
        opts
      end

    times = if asked[:minutes] == :any, do: Map.put(request.times, k, "free"), else: request.times
    {opts, recipes} = proposals(body, week, foods, recipes, %{opts: opts, times: times}, today)

    only = asked[:only] || (&has_all?(&1, must))
    only = fn dish -> only.(Map.put(dish, :name, recipes[dish.id]["name"])) end

    foods
    |> Menu.choices(
      Map.values(recipes) ++ request.snapshots,
      Map.put(opts, :only, only),
      if(count == :all, do: :all, else: 2 * count)
    )
    |> Enum.map(fn %{meals: %{^k => serving}, recipes: composed} ->
      recipe = Trials.timed(composed, body)[serving.id] || recipes[serving.id]
      %{meal: planned_meal(recipe, serving, home), recipe: recipe}
    end)
    # Two products of the same kind make two dishes with the same name.
    |> Enum.reject(&(not same and &1.recipe["name"] == now["name"]))
    |> Enum.uniq_by(& &1.recipe["name"])
    |> then(&if(count == :all, do: &1, else: Enum.take(&1, count)))
  end

  defp has_all?(%{parts: parts}, groups),
    do: Enum.all?(groups, fn group -> Enum.any?(parts, fn {id, _} -> id in group end) end)

  @doc "What the next two weeks count on, excluding the meals being replaced."
  def reserved(body, recipes, today, selected) do
    known = Map.merge(recipes, body["recipes"])

    for {date, slot, meal} <- window(body, today, 14),
        {date, slot} not in selected and !meal["done"],
        reduce: %{} do
      sum -> add(sum, items(meal, known))
    end
  end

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

  # What the engine has to know for a change: which meals to fill, with how
  # much time, around which dishes that must stay.
  defp request(body, week, foods, recipes, change, today, filters) do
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

    # A deliberate one-off search must still offer alternatives. Otherwise
    # the planner accounts for weekly servings exactly like dated locks.
    weekly =
      if match?({:swap, _, _, _}, change) or WeeklyDishes.all(body) == %{} do
        []
      else
        WeeklyDishes.locks(body, week, requested, times, Map.new(locked), foods, recipes, today)
        |> Enum.map(fn {k, rule} ->
          {k, if(moved?(prev, key(k)), do: Map.put(rule, "after_dinner", true), else: rule)}
        end)
      end

    locked = locked ++ weekly
    requested = requested -- Enum.map(weekly, &elem(&1, 0))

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
      targets: t,
      kcal: t["kcal"],
      protein: t["protein"],
      carbs: t["carbs"],
      fat: t["fat"],
      salt: t["salt"],
      fiber: t["fiber"],
      gluten: Map.get(t, "gluten", true),
      adaptive: t["set"] == true,
      ratings: body["ratings"],
      recipe_ratings: body["recipe_ratings"],
      use_whole: body["use_whole"] || %{},
      taste: Taste.build(body, recipes, foods, week),
      stock: projected_stock(body, week, foods, recipes, today),
      stores: body["stores"],
      extras: Extras.week(body, week),
      requested: Enum.reject(requested, &is_map_key(closed, &1)),
      # The person looks for another dish, instead of the app filling a gap.
      search: match?({:swap, _, _, _}, change),
      closed: closed,
      locks: locks,
      seed: seed,
      avoid: avoid,
      consumed_keys: for({k, m} <- locked, m["done"], do: k)
    }

    %{
      opts: Map.merge(opts, hints),
      prev: prev,
      modes: modes,
      times: times,
      locked: locked,
      snapshots: snapshots,
      stock_only: stock_only
    }
  end

  defp plan(body, week, foods, recipes, change, today, filters \\ []) do
    Dispensa.Performance.measure(:menu, fn ->
      do_menu(body, week, foods, recipes, change, today, filters)
    end)
  end

  defp do_menu(body, week, foods, recipes, change, today, filters) do
    request = request(body, week, foods, recipes, change, today, filters)
    %{opts: opts, prev: prev, modes: modes, locked: locked, stock_only: stock_only} = request

    {plan, recipes} =
      if stock_only,
        do: from_pantry(body, week, foods, recipes, request, filters),
        else: from_menu(body, week, foods, recipes, request, today)

    with :ok <- check_plan(change, plan, opts, prev["meals"]) do
      # A missing historical product can keep a lock out of the optimiser.
      # Always preserve the saved meal in that case, including on a swap.
      retained = Map.new(locked, fn {k, meal} -> {key(k), meal} end)

      cooked = if stock_only, do: %{}, else: Map.new(mirror(body, opts.requested), &swap/1)

      next =
        for {k, serving} <- plan, not Map.has_key?(opts.locks, k), into: retained do
          meal = planned_meal(recipes[serving.id], serving, stock_only)
          from = cooked[k]
          meal = if from, do: Map.put(meal, "ready", "#{week}/#{key(from)}"), else: meal
          {key(k), if(moved?(prev, key(k)), do: Map.put(meal, "after_dinner", true), else: meal)}
        end

      next = sweets_after_dinner(next, retained, prev, body, foods, recipes)

      week_plan =
        prev |> keep_meals(next) |> Map.merge(%{"modes" => modes, "seed" => opts.seed})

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

  defp swap({a, b}), do: {b, a}

  # Who likes a sweet after dinner finds the new ones there. The place a person gave
  # to the snack of a day counts more, before dinner as after it.
  defp sweets_after_dinner(meals, retained, plan, body, foods, recipes) do
    if Sweets.after_dinner?(body) do
      Map.new(meals, fn {key, meal} ->
        new? =
          String.ends_with?(key, "-snack") and not is_map_key(retained, key) and
            not after_dinner?(meal) and key not in (plan["early"] || [])

        if new? and Sweets.sweet?(recipe(meal, recipes), items(meal, recipes), foods),
          do: {key, Map.merge(meal, %{"after_dinner" => true, "by_taste" => true})},
          else: {key, meal}
      end)
    else
      meals
    end
  end

  # Only what is at home, for one meal: the pantry generator also knows how to
  # use remainders and to adapt the directions to them.
  defp from_pantry(body, week, foods, recipes, %{opts: opts, snapshots: snapshots}, filters) do
    # Apply the plan before selecting recipes and combining leftovers.
    # The original stock stays intact, including for previously locked meals.
    stocked = Map.take(foods, Map.keys(body["stock"]))
    excluded = stocked |> Plan.excluded(body["plan"]) |> MapSet.to_list()
    pantry = Map.drop(body["stock"], excluded)

    [{day, slot}] = opts.requested
    date = Date.add(Date.from_iso8601!(week), day)

    opts =
      Map.merge(opts, %{
        stock_only: true,
        stock: Map.drop(opts.stock, excluded),
        use_food: filters[:use_food],
        max_total: filters[:max_total],
        seen: filters[:seen],
        tastes: for(r <- Rules.active(body, date), r["slot"] in [nil, slot], do: r),
        modes: Map.new(opts.requested, &{&1, filters[:effort] || "any"})
      })

    recipes =
      recipes
      |> DynamicRecipes.expand(foods, %{body | "stock" => pantry}, true, opts)
      |> Trials.timed(body)
      |> Tools.usable(body, true)
      |> Rules.usable(body, {date, slot}, foods)

    {Planner.portion_plan(foods, on_time(recipes, opts) ++ snapshots, opts), recipes}
  end

  # The usual proposal: few packs that combine, following the plan.
  defp from_menu(body, week, foods, recipes, request, today) do
    {opts, recipes} = proposals(body, week, foods, recipes, request, today)
    result = Menu.plan(foods, on_time(recipes, opts) ++ request.snapshots, opts)
    # The plates put together here take the minutes they took, as the others.
    {result.meals, Map.merge(recipes, Trials.timed(result.recipes, body))}
  end

  # A dish to start long before is not taken by a menu, unless a meal has it already.
  defp on_time(recipes, opts) do
    kept = Map.values(opts.locks)
    for {id, r} <- recipes, id in kept or not Cookbook.ahead?(r), do: r
  end

  # The wishes of the plan, and the whole dishes that can be cooked.
  defp proposals(body, week, foods, recipes, %{opts: opts, times: times}, today) do
    monday = Date.from_iso8601!(week)
    # What was eaten since Monday is known as well.
    now = if today && Date.after?(today, monday), do: today, else: monday

    index = Dispensa.Bands.index(foods)

    opts =
      opts
      |> Map.merge(Plan.options(body, foods, index))
      |> Map.put(:food_index, index)
      |> Map.merge(%{
        minutes: Map.new(times, fn {k, time} -> {k, Times.limit(time)} end),
        modes: Map.new(@keys, &{&1, "any"}),
        pairings: Pairings.table(),
        familiar: familiar(body, week, recipes),
        use_soon: body["use_soon"] || %{},
        unusable: Tools.unusable_roles(body),
        rules: Rules.week(body, week),
        sweets: Sweets.get(body),
        novelty: Novelty.prepare(body, recipes, foods, now),
        mirror: mirror(body, opts.requested),
        month: monday.month
      })

    # With the pantry alone more techniques apply: remainders, salads, soups.
    home = opts[:home] == true

    usable =
      if home, do: Map.filter(foods, fn {id, _} -> (opts.stock[id] || 0) > 0 end), else: foods

    # A requested dessert is added after the main dish has been selected.
    must = Enum.reject(opts[:must] || [], &Dispensa.Desserts.requested?(usable, [&1]))
    expand = Map.merge(opts, %{skip: Breakfasts.replaces(), use_food: single(must)})

    recipes =
      recipes
      |> DynamicRecipes.expand(foods, body, home, expand)
      |> Breakfasts.complete(usable, opts)

    # The dishes invented with the assistant that the person wants again.
    {invented, votes} = Invention.liked(body)
    # A vote is no proof: a saved swap is checked again before it comes back.
    invented =
      Map.filter(invented, fn {_, r} -> Substitutions.still_proven?(r, foods, opts[:corpus]) end)

    {ideas, idea_votes} = Ideas.candidates(body, usable, opts)
    votes = Map.merge(votes, idea_votes)

    {Map.put(opts, :recipe_ratings, Map.merge(opts[:recipe_ratings] || %{}, votes)),
     recipes
     |> Map.merge(invented)
     |> Map.merge(ideas, fn _, r, idea -> Map.merge(idea, Map.take(r, ["saved"])) end)
     |> Trials.timed(body)
     |> Tools.usable(body, home or opts[:ask_tools] == true)}
  end

  defp single(groups),
    do: Enum.find_value(groups || [], &(MapSet.size(&1) == 1 && hd(MapSet.to_list(&1))))

  # The plan can ask to cook on weekday evenings for the next lunch as well.
  defp mirror(body, requested) do
    if body["plan"]["double_dinner"] == true do
      for day <- 0..3,
          {day, "dinner"} in requested and {day + 1, "lunch"} in requested,
          into: %{},
          do: {{day, "dinner"}, {day + 1, "lunch"}}
    else
      %{}
    end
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

    meal = Map.merge(meal, Map.take(recipe, ["proof"]))
    override = recipe["pantry"]

    if stock_only && is_map(override) && map_size(override) > 0,
      do: Map.put(meal, "pantry", Map.take(override, ~w(name steps))),
      else: meal
  end

  @doc "Retain generated recipes saved, used by a meal or voted, and all private recipes."
  def prune_dynamic_recipes(body) do
    used =
      for {_, w} <- body["weeks"] || %{},
          {_, m} <- w["meals"] || %{},
          id <- dishes(m),
          into: MapSet.new(Map.keys(body["recipe_ratings"] || %{})),
          do: id

    used =
      Enum.reduce(WeeklyDishes.all(body), used, fn {_, rule}, ids ->
        MapSet.put(ids, rule["id"])
      end)

    update_in(body["recipes"], fn saved ->
      Map.reject(saved || %{}, fn {id, r} ->
        r["template"] != nil and is_nil(r["saved"]) and not MapSet.member?(used, id)
      end)
    end)
  end

  # A dish set aside, as by «Cucino doppio» or by a meal out, can still come back.
  defp dishes(%{"was" => %{} = meal} = m), do: dishes(Map.delete(m, "was")) ++ dishes(meal)
  defp dishes(%{"id" => id}) when is_binary(id), do: [id]
  defp dishes(_), do: []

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

    to_buy(balance.needed, foods, choices)
  end

  @doc """
  The packs to buy for the next `days` days, starting from what is at home. The
  window can cross into the following week: packs are rounded once, over the
  whole period. Also returns the products already covered by the pantry.
  """
  def basket(body, foods, recipes, today, days) do
    monday = Date.beginning_of_week(today)
    hints = Costs.planning(body, foods, week_id(today), today)

    balance =
      for {date, _, meal} <- window(body, today, days),
          !meal["done"],
          reduce: Stock.new(body["stock"]) do
        acc -> Stock.reserve(acc, items(meal, recipes), Date.diff(date, monday), hints)
      end

    covered =
      for {id, before} <- body["stock"],
          foods[id],
          left = balance.left[id] || 0,
          before > left,
          into: %{},
          do: {id, %{used: Product.round_qty(before - left), left: left}}

    %{
      rows: to_buy(balance.needed, foods, body["stores"]["preferred"]),
      covered: covered,
      from: today,
      to: Date.add(today, days - 1)
    }
  end

  @doc "The saved meals of some consecutive days, as `{date, slot, meal}`."
  def window(body, from, days) do
    for i <- 0..(days - 1)//1,
        date = Date.add(from, i),
        meals = meals(body, week_id(date)),
        slot <- @slots,
        meal = meals[key({Date.day_of_week(date) - 1, slot})],
        do: {date, slot, meal}
  end

  @doc """
  What will be at home when a future week begins: the stock, plus the packs
  still to buy for the days in between, minus what those days need. The new
  week can then use up the open packs of the previous one.
  """
  def projected_stock(body, week, foods, recipes, today) do
    if is_nil(today) or week <= week_id(today) do
      body["stock"]
    else
      known = Map.merge(recipes, body["recipes"] || %{})
      days = Date.diff(Date.from_iso8601!(week), today)

      for({_, _, meal} <- window(body, today, days), !meal["done"], do: items(meal, known))
      |> Enum.reduce(%{}, &add(&2, &1))
      |> Enum.reduce(body["stock"], fn {id, need}, stock ->
        left = (stock[id] || 0) - need
        packs = if left < 0, do: Stock.packs(-left, foods[id]["pack"])

        left =
          if left < 0, do: if(packs, do: packs * foods[id]["pack"] + left, else: 0), else: left

        Map.put(stock, id, Product.round_qty(left))
      end)
    end
  end

  defp to_buy(needed, foods, choices) do
    for {id, q} <- needed, f = foods[id], remaining = Product.round_qty(q), remaining > 0 do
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

  # ------------------------------------------------------- cooking twice

  @doc "The meal that receives the second portion: lunch on the following day."
  def follower(%Date{} = date), do: {Date.add(date, 1), "lunch"}

  defp place({date, slot}), do: {week_id(date), key({Date.day_of_week(date) - 1, slot})}

  @doc "Whether the next lunch is the second portion of this meal."
  def doubled?(body, date, slot) do
    {week, k} = place({date, slot})
    {next_week, next} = place(follower(date))
    meal = meals(body, week)[k]
    lunch = meals(body, next_week)[next]

    slot in ~w(lunch dinner) and is_map(meal) and is_map(lunch) and
      lunch["ready"] == "#{week}/#{k}" and lunch["id"] == meal["id"]
  end

  @doc "Whether changing this meal will also replace tomorrow's lunch."
  def replaces_lunch?(body, date, slot) do
    {week, key} = place(follower(date))
    doubled?(body, date, slot) and meals(body, week)[key]["done"] != true
  end

  @doc """
  Cook twice as much, or stop doing it. The next lunch becomes the same dish,
  already cooked. The dish it replaces is remembered and comes back.
  """
  def double(body, date, slot, recipes, on?) when slot in ~w(lunch dinner) do
    {week, k} = place({date, slot})
    {next_week, next} = place(follower(date))
    meal = meals(body, week)[k]
    lunch = meals(body, next_week)[next]

    cond do
      is_nil(meal) or is_nil(body["weeks"][next_week]) or lunch["done"] ->
        {:error, "Il pranzo di domani è già registrato o non è ancora nel menù."}

      on? ->
        second = %{
          "id" => meal["id"],
          "items" => items(meal, recipes),
          "pin" => true,
          "ready" => "#{week}/#{k}",
          "was" => Map.drop(lunch || %{}, ["was"])
        }

        {:ok, put_in(body, ["weeks", next_week, "meals", next], second)}

      lunch["ready"] == nil ->
        {:ok, body}

      map_size(lunch["was"] || %{}) > 0 ->
        {:ok, put_in(body, ["weeks", next_week, "meals", next], lunch["was"])}

      true ->
        {:ok, update_in(body, ["weeks", next_week, "meals"], &Map.delete(&1, next))}
    end
  end

  # -------------------------------------------------------- moving meals

  @doc "Whether a planned dish can go to another day: not eaten, not already cooked."
  def movable?(body, date, slot) do
    {week, k} = place({date, slot})
    meal = meals(body, week)[k]

    is_map(meal) and meal["done"] != true and is_nil(meal["ready"]) and
      not doubled?(body, date, slot)
  end

  @doc """
  Exchange two planned dishes. Lunch and dinner can swap with each other,
  breakfast and snack only with their own kind. Both stay where they are put.
  A snack after dinner is one of its day: the dishes change, the places do not.
  """
  def exchange(body, {date, slot} = from, {other_date, other} = to) do
    {week, k} = place(from)
    {other_week, l} = place(to)
    main = ~w(lunch dinner)

    cond do
      slot != other and not (slot in main and other in main) ->
        {:error, "Si scambiano pranzi e cene tra loro, oppure due colazioni o due merende."}

      not (movable?(body, date, slot) and movable?(body, other_date, other)) ->
        {:error, "Uno dei due pasti è già mangiato, già cotto o cucinato doppio."}

      true ->
        a = placed(meals(body, week)[k], slot, late?(body["weeks"][other_week], l))
        b = placed(meals(body, other_week)[l], other, late?(body["weeks"][week], k))

        {:ok,
         body
         |> put_in(["weeks", week, "meals", k], b)
         |> put_in(["weeks", other_week, "meals", l], a)}
    end
  end

  defp placed(meal, slot, late?) do
    chosen = if slot == "snack" and meal["pin"] != true, do: %{"chosen" => true}, else: %{}
    place = if late?, do: %{"after_dinner" => true}, else: %{}

    meal
    |> Map.drop(~w(after_dinner by_taste))
    |> Map.put("pin", true)
    |> Map.merge(chosen)
    |> Map.merge(place)
  end

  @doc """
  «Fissa» on the dish of a meal, or not any more. A dish kept by hand is kept with
  its place too, even one that had a pin because the person chose it.
  """
  def pin(body, week, key, on?) when is_boolean(on?) do
    update_in(body, ["weeks", week, "meals", key], fn meal ->
      meal |> Map.put("pin", on?) |> Map.delete("chosen")
    end)
  end

  @doc """
  Save a dish in a slot. The portion cooked for the next lunch follows it.
  What was already eaten, there or at that lunch, stays as it was logged. A snack
  for after dinner stays there with another dish.
  """
  def put_meal(body, date, slot, meal, recipes) do
    {week, k} = place({date, slot})
    {next_week, next} = place(follower(date))

    meal =
      if slot == "snack",
        do: same_place(meal, meals(body, week)[k], late?(body["weeks"][week], k)),
        else: meal

    cond do
      meals(body, week)[k]["done"] ->
        body

      replaces_lunch?(body, date, slot) ->
        body
        |> put_in(["weeks", week, "meals", k], meal)
        |> update_in(["weeks", next_week, "meals", next], fn lunch ->
          lunch
          |> Map.delete("proof")
          |> Map.merge(Map.take(meal, ["proof"]))
          |> Map.merge(%{"id" => meal["id"], "items" => items(meal, recipes)})
        end)

      true ->
        put_in(body, ["weeks", week, "meals", k], meal)
    end
  end

  # A pin that comes together with a dish is the person choosing it. The one of
  # «Fissa» comes later, on a dish that is already there.
  defp same_place(meal, old, late?) do
    chosen? = meal["pin"] == true and (old["pin"] != true or old["id"] != meal["id"])
    meal = if chosen?, do: Map.put(meal, "chosen", true), else: meal
    if late?, do: Map.put_new(meal, "after_dinner", true), else: meal
  end

  # ------------------------------------------------------ snack after dinner

  @doc "Whether this snack is for after dinner."
  def after_dinner?(meal), do: is_map(meal) and meal["after_dinner"] == true

  defp late?(plan, key) do
    case plan["meals"][key] do
      nil -> key in (plan["late"] || [])
      meal -> after_dinner?(meal)
    end
  end

  # Only a place chosen by the person stays with the next dish. The one of a sweet for who
  # likes them after dinner goes away with it.
  defp moved?(plan, key),
    do: late?(plan, key) and get_in(plan, ["meals", key, "by_taste"]) != true

  @doc """
  Have the snack of a day after dinner, or in the afternoon again. It is still the
  same meal under the same key, so that it counts once in the totals, in the
  shopping list and in the diary, and it stays there when its dish changes.

  What was logged does not move, and neither does a snack kept with «Fissa». One
  that is pinned because the person chose its dish can: the dish stays the same.
  """
  def after_dinner(body, week, key, on?, today) when is_boolean(on?) do
    meal = meals(body, week)[key]
    {day, slot} = Enum.find(@keys, {nil, nil}, &(key(&1) == key))

    cond do
      slot != "snack" or not is_map(meal) ->
        {:error, "In quel giorno non c’è uno spuntino da spostare."}

      meal["done"] ->
        {:error, "Lo spuntino è già segnato: prima togli la spunta."}

      Date.before?(Date.add(Date.from_iso8601!(week), day), today) ->
        {:error, "Quel giorno è già passato."}

      Times.closed?(meal_mode(body, week, {day, slot})) ->
        {:error, "Quel giorno non hai previsto lo spuntino."}

      after_dinner?(meal) == on? ->
        {:ok, body}

      meal["pin"] == true and meal["chosen"] != true ->
        {:error, "Lo spuntino è fissato: togli prima «Fissa»."}

      on? ->
        {:ok,
         body
         |> put_in(["weeks", week, "meals", key, "after_dinner"], true)
         |> early(week, key, false)}

      true ->
        {:ok,
         body
         |> update_in(["weeks", week, "meals", key], &Map.drop(&1, ~w(after_dinner by_taste)))
         |> early(week, key, true)}
    end
  end

  # A sweet taken back to the afternoon stays there, whatever the usual place is.
  defp early(body, week, key, on?) do
    update_in(body, ["weeks", week], fn plan ->
      others = List.delete(plan["early"] || [], key)
      keys = if on? and Sweets.after_dinner?(body), do: [key | others], else: others
      if keys == [], do: Map.delete(plan, "early"), else: Map.put(plan, "early", keys)
    end)
  end

  @doc "The meals of a day in the order they are eaten, as `{slot, place}`, where `place` is `:after_dinner` or nil."
  def day_slots(body, week, day) do
    if late?(body["weeks"][week], key({day, "snack"})),
      do: for(slot <- ~w(breakfast lunch dinner), do: {slot, nil}) ++ [{"snack", :after_dinner}],
      else: for(slot <- @slots, do: {slot, nil})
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

    body = body |> put_in(["weeks", week, "meals", k], next) |> Map.put("stock", stock)

    if m["done"], do: Trials.taken_back(body, week, k), else: body
  end

  # The same restrictions apply both when displaying a choice and when
  # accepting a click from a potentially stale browser panel.
  def available?(body, recipe, foods, place \\ nil) do
    prefs = body["stores"]
    items = recipe["items"]

    free = recipe["mode"] == "manual"

    (not prefs["strict"] or Stores.outside_items(items, foods, prefs["preferred"]) == []) and
      body["recipe_ratings"][recipe["id"]] != 1 and
      not Ideas.refused?(body, recipe) and
      Tools.missing(body, recipe) == [] and
      not Enum.any?(items, fn {id, _} -> body["ratings"][id] == 1 end) and
      (free or is_nil(place) or not Rules.refuses?(body, recipe, items, place, foods)) and
      (free or
         MapSet.size(Plan.excluded(Map.take(foods, Map.keys(items)), body["plan"])) ==
           0)
  end

  @doc "Always use up a whole pack of this product in new proposals. Saved meals do not change."
  def use_whole(body, id, true),
    do: Map.put(body, "use_whole", Map.put(body["use_whole"] || %{}, id, true))

  def use_whole(body, id, false),
    do: Map.put(body, "use_whole", Map.delete(body["use_whole"] || %{}, id))

  @doc """
  Take away the meals still to eat that need a tool this kitchen does not have,
  to be composed again, as after a «Mai». Days before today, logged and pinned
  meals stay. A second portion follows the meal it is cooked with.
  """
  def drop_unusable(body, recipes, today) do
    drop(body, today, fn _, meal ->
      is_nil(meal["ready"]) and Tools.missing(body, recipe(meal, recipes)) != []
    end)
  end

  @doc """
  Take away the meals still to eat that a taste of `Dispensa.Rules` excludes on
  their day, with the same care. A second portion goes only when its dinner is not
  cooked yet, and takes that dinner with it: it was planned to be eaten twice.
  """
  def drop_refused(body, recipes, foods, today) do
    known = Map.merge(recipes, body["recipes"] || %{})

    refused? = fn place, meal ->
      Rules.refuses?(body, recipe(meal, known), items(meal, known), place, foods)
    end

    seconds =
      for {date, slot, %{"ready" => source} = meal} when is_binary(source) <- coming(body, today),
          refused?.({date, slot}, meal),
          {day, first} = source(body, source),
          editable?(first) and not Date.before?(day, today),
          into: MapSet.new(),
          do: source

    drop(body, today, fn {date, slot} = place, meal ->
      {week, key} = place(place)

      if meal["ready"],
        do: meal["ready"] in seconds,
        else: "#{week}/#{key}" in seconds or refused?.({date, slot}, meal)
    end)
  end

  defp coming(body, today) do
    for {week, plan} <- body["weeks"],
        {key, meal} <- plan["meals"],
        [day, slot] = String.split(key, "-", parts: 2),
        date = Date.add(Date.from_iso8601!(week), String.to_integer(day)),
        not Date.before?(date, today),
        editable?(meal) and not Extras.free?(meal),
        do: {date, slot, meal}
  end

  defp drop(body, today, gone?) do
    dropped =
      for {date, slot, meal} <- coming(body, today),
          gone?.({date, slot}, meal),
          into: MapSet.new(),
          do: place({date, slot})

    weeks =
      Map.new(body["weeks"], fn {week, plan} ->
        kept = Map.reject(plan["meals"], fn {key, _} -> {week, key} in dropped end)
        {week, if(kept == plan["meals"], do: plan, else: keep_meals(plan, kept))}
      end)

    Map.put(body, "weeks", weeks)
  end

  @doc "Save a vote. One star also drops the dish from pending meals, never from days before today."
  def rating(body, field, id, value, recipes, today \\ nil) do
    known = &(body["recipes"][&1] || recipes[&1])
    votes = if value == 0, do: Map.delete(body[field], id), else: Map.put(body[field], id, value)
    # The last vote on an idea counts, whatever the brands were in the others.
    same = if field == "recipe_ratings", do: Ideas.siblings(body, known.(id) || %{}), else: []
    body = Map.put(body, field, Map.drop(votes, same))

    if value == 1 do
      # An idea is refused with all its brands.
      idea = if field == "recipe_ratings" and Ideas.idea?(known.(id)), do: known.(id)["template"]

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
                  else: m["id"] == id or (idea != nil and known.(m["id"])["template"] == idea)
                )
            end)

          {week, keep_meals(w, rest)}
        end)

      Map.put(body, "weeks", weeks)
    else
      body
    end
  end
end
