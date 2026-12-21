defmodule Dispensa.Kitchen do
  @moduledoc """
  One document per authenticated kitchen. A version includes the diary and inventory, so
  checking off a dish and using its ingredients is an atomic operation.
  """
  use Ecto.Schema
  import Ecto.Changeset
  alias Dispensa.{Repo, Planner, Stores}
  @primary_key {:key, :string, autogenerate: false}
  schema "kitchen_documents" do
    field :body, :map
    field :version, :integer, default: 1
    timestamps(type: :utc_datetime)
  end

  @slots ~w(breakfast lunch snack dinner)
  @keys for day <- 0..6, slot <- @slots, do: {day, slot}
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

  def meal_mode(body, week, k) do
    get_in(body, ["weeks", week, "modes", key(k)]) || body["targets"]["mode"] || "any"
  end

  def meal_modes(body, week), do: Map.new(@keys, &{&1, meal_mode(body, week, &1)})

  # A previous single-meal swap may have left different times on the same day.
  def day_modes(body, week) do
    for day <- 0..6, into: %{} do
      case Enum.uniq(Enum.map(@slots, &meal_mode(body, week, {day, &1}))) do
        [mode] -> {day, mode}
        _ -> {day, "mixed"}
      end
    end
  end

  def generate(body, week, foods, recipes, change \\ :all, today \\ nil)

  # A bulk edit can cover unchanged or frozen cells. Keep inherited times
  # implicit and leave the seed alone when no meal actually needs replanning.
  def generate(body, week, foods, recipes, {:meals, changes}, today) do
    old = meals(body, week)

    edits =
      for k <- @keys,
          mode = changes[k],
          mode in ~w(any instant express cook),
          mode != meal_mode(body, week, k),
          !old[key(k)]["pin"],
          !old[key(k)]["done"],
          do: {k, mode}

    if edits == [],
      do: {:ok, body},
      else: plan(body, week, foods, recipes, {:meals, edits}, today)
  end

  def generate(body, week, foods, recipes, change, today),
    do: plan(body, week, foods, recipes, change, today)

  defp plan(body, week, foods, recipes, change, today) do
    prev =
      body["weeks"][week] ||
        %{
          "seed" => Date.diff(Date.from_iso8601!(week), ~D[2026-01-05]),
          "meals" => %{},
          "modes" => %{}
        }

    seed = prev["seed"] + 1
    old = prev["meals"]

    saved = prev["modes"] || %{}

    {requested, modes, stock_only, avoid} =
      case change do
        :all ->
          {@keys, saved, false, %{}}

        {:week, mode} ->
          {@keys, Map.new(@keys, &{key(&1), mode}), false, %{}}

        {:days, changes} ->
          keys = for {day, _} = k <- @keys, Map.has_key?(changes, day), do: k
          updates = Map.new(keys, fn {day, _} = k -> {key(k), changes[day]} end)
          {keys, Map.merge(saved, updates), false, %{}}

        {:meals, edits} ->
          keys = Enum.map(edits, &elem(&1, 0))
          updates = Map.new(edits, fn {k, mode} -> {key(k), mode} end)
          {keys, Map.merge(saved, updates), false, %{}}

        {:swap, k, m, home} ->
          {[k], Map.put(saved, key(k), m), home, %{k => [get_in(old, [key(k), "id"])]}}
      end

    locked =
      for k <- @keys,
          meal = old[key(k)],
          meal["done"] || meal["pin"] || k not in requested,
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
      modes: Map.new(@keys, &{&1, modes[key(&1)] || t["mode"] || "any"})
    }

    # Explicit planning also takes the remaining budget into account.
    opts =
      if today && not match?({:swap, _, _, _}, change),
        do: Map.merge(opts, Dispensa.Costs.planning(body, foods, week, today)),
        else: opts

    plan = Planner.portion_plan(foods, Map.values(recipes) ++ snapshots, opts)

    with :ok <- check_plan(change, plan, opts, old) do
      # For individual edits, keep even historical dishes whose ingredients
      # can no longer be loaded into the optimiser.
      retained = if match?({:meals, _}, change), do: old, else: %{}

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
      {:ok, put_in(body, ["weeks", week], week_plan)}
    end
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

  def items(m, recipes), do: m["items"] || recipes[m["id"]]["items"]
  def add(a, b), do: Map.merge(a, b, fn _, x, y -> x + y end)

  def sum(meals, recipes),
    do: Enum.reduce(meals, %{}, fn {_, m}, acc -> add(acc, items(m, recipes)) end)

  def shopping(meals, recipes, foods, stock, choices \\ []) do
    need = meals |> Enum.reject(fn {_, m} -> m["done"] end) |> sum(recipes)

    for {id, q} <- need, remaining = q - Map.get(stock, id, 0), remaining > 0 do
      f = foods[id]
      packs = if f["pack"], do: ceil(remaining / f["pack"])

      %{
        id: id,
        food: f,
        shop: Stores.shop(f, choices),
        need: remaining,
        packs: packs,
        buy: if(packs, do: packs * f["pack"], else: remaining)
      }
    end
    |> Enum.sort_by(&{Stores.order(&1.shop, choices), &1.shop, &1.food["name"]})
  end

  def toggle_done(body, week, k, recipes) do
    m = meals(body, week)[k]

    {next, stock} =
      if m["done"] do
        {Map.drop(m, ["done", "used"]), add(body["stock"], m["used"])}
      else
        used =
          for {id, q} <- items(m, recipes),
              qty = min(Map.get(body["stock"], id, 0), q),
              qty > 0,
              into: %{},
              do: {id, qty}

        stock = Map.merge(body["stock"], used, fn _, a, b -> a - b end)
        {Map.merge(m, %{"done" => true, "used" => used}), stock}
      end

    body |> put_in(["weeks", week, "meals", k], next) |> Map.put("stock", stock)
  end

  def rating(body, field, id, value, recipes) do
    votes = if value == 0, do: Map.delete(body[field], id), else: Map.put(body[field], id, value)
    body = Map.put(body, field, votes)

    if value == 1 do
      # Invalidate pending suggestions, including those in already opened weeks.
      weeks =
        Map.new(body["weeks"], fn {key, w} ->
          rest =
            Map.reject(w["meals"], fn {_, m} ->
              !m["done"] && !m["pin"] &&
                if(field == "ratings",
                  do: Map.has_key?(items(m, recipes), id),
                  else: m["id"] == id
                )
            end)

          {key, Map.put(w, "meals", rest)}
        end)

      Map.put(body, "weeks", weeks)
    else
      body
    end
  end
end
