defmodule Dispensa.Kitchen do
  @moduledoc """
  One document per authenticated kitchen. A version includes the diary and inventory, so
  checking off a dish and using its ingredients is an atomic operation.
  """
  use Ecto.Schema
  import Ecto.Changeset
  alias Dispensa.{DynamicRecipes, Product, Repo, Planner, Stores}
  @primary_key {:key, :string, autogenerate: false}
  schema "kitchen_documents" do
    field :body, :map
    field :version, :integer, default: 1
    timestamps(type: :utc_datetime)
  end

  @slots ~w(breakfast lunch snack dinner)
  @keys for day <- 0..6, slot <- @slots, do: {day, slot}
  @modes ~w(any instant express cook)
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
    body["weekly_modes"][key(k)] || body["targets"]["mode"] || "any"
  end

  def weekly_modes(body), do: Map.new(@keys, &{&1, weekly_mode(body, &1)})

  # Older kitchens already stored individual choices within a dated week.
  # Keep those choices local, even when they happen to match the routine.
  def exceptions(body, week) do
    saved = body["weeks"][week]["modes"] || %{}
    for k <- @keys, mode = saved[key(k)], mode in @modes, into: %{}, do: {k, mode}
  end

  def meal_mode(body, week, k) do
    body["weeks"][week]["modes"][key(k)] || weekly_mode(body, k)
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
      for {day, _} = k <- @keys, day >= first_day, not Map.has_key?(old, key(k)), do: k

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

  def generate(body, week, foods, recipes, change, today),
    do: plan(body, week, foods, recipes, change, today)

  defp plan(body, week, foods, recipes, change, today) do
    prev = body["weeks"][week] || empty_week(week)

    seed = prev["seed"] + 1
    old = prev["meals"]

    saved = prev["modes"] || %{}

    first_day =
      if today && old != %{} && (change == :all or match?({:week, _}, change)),
        do: Date.diff(today, Date.from_iso8601!(week)),
        else: 0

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
          {[k], select_mode(body, saved, k, m), home, %{k => [get_in(old, [key(k), "id"])]}}
      end

    recipes = DynamicRecipes.expand(recipes, foods, body, stock_only)

    locked =
      for {day, _} = k <- @keys,
          meal = old[key(k)],
          meal["done"] || meal["pin"] || day < first_day || k not in requested,
          do: {k, meal}

    # A locked dish can have its own portions. Give each such occurrence its
    # own ID during optimisation, preserving the original ID in the diary.
    {locks, snapshots} =
      Enum.reduce(locked, {%{}, []}, fn {k, m}, {ls, rs} ->
        if m["items"] do
          id = "snapshot-" <> key(k)

          r =
            Map.merge(recipes[m["id"]] || %{}, %{"id" => id, "slots" => [], "items" => m["items"]})

          {Map.put(ls, k, id), [r | rs]}
        else
          {Map.put(ls, k, m["id"]), rs}
        end
      end)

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
      stock: body["stock"],
      stock_only: stock_only,
      stores: body["stores"],
      requested: requested,
      locks: locks,
      seed: seed,
      avoid: avoid,
      consumed_keys: for({k, m} <- locked, m["done"], do: k),
      modes: Map.new(@keys, &{&1, modes[key(&1)] || weekly_mode(body, &1)})
    }

    # Explicit planning also takes the remaining budget into account.
    opts =
      if today && not match?({:swap, _, _, _}, change),
        do: Map.merge(opts, Dispensa.Costs.planning(body, foods, week, today)),
        else: opts

    plan = Planner.portion_plan(foods, Map.values(recipes) ++ snapshots, opts)

    with :ok <- check_plan(change, plan, opts, old) do
      # For individual edits, keep even historical dishes whose ingredients
      # can no longer be loaded into the optimiser. The same holds for past days.
      retained =
        if match?({:meals, _}, change),
          do: old,
          else:
            for(
              {day, _} = k <- @keys,
              day < first_day,
              m = old[key(k)],
              into: %{},
              do: {key(k), m}
            )

      next =
        for {k, serving} <- plan, into: retained do
          meal =
            cond do
              locks[k] -> old[key(k)]
              serving.items == recipes[serving.id]["items"] -> %{"id" => serving.id}
              true -> %{"id" => serving.id, "items" => serving.items}
            end

          {key(k), meal}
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

  defp prune_dynamic_recipes(body) do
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

  def items(m, recipes), do: m["items"] || get_in(recipes, [m["id"], "items"]) || %{}

  def add(a, b) when is_map(b),
    do: Map.merge(a, b, fn _, x, y -> Product.round_qty(x + y) end)

  def add(a, _), do: a

  def sum(meals, recipes),
    do: Enum.reduce(meals, %{}, fn {_, m}, acc -> add(acc, items(m, recipes)) end)

  def shopping(meals, recipes, foods, stock, choices \\ []) do
    need = meals |> Enum.reject(fn {_, m} -> m["done"] end) |> sum(recipes)

    for {id, q} <- need,
        remaining = Product.round_qty(q - Map.get(stock, id, 0)),
        remaining > 0 do
      f = foods[id]
      packs = if f["pack"], do: ceil(Float.round(remaining / f["pack"], 10))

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
        {Map.drop(m, ["done", "used"]), add(body["stock"], m["used"] || %{})}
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

  @doc "Save a vote. One star also drops the dish from pending meals, never from days before today."
  def rating(body, field, id, value, recipes, today \\ nil) do
    votes = if value == 0, do: Map.delete(body[field], id), else: Map.put(body[field], id, value)
    body = Map.put(body, field, votes)

    if value == 1 do
      # Invalidate pending suggestions, including those in already opened weeks.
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
