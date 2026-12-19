defmodule Dispensa.Kitchen do
  @moduledoc """
  Single household. One optimistic version includes both the diary and inventory:
  checking off a dish and using its ingredients is an atomic operation.
  """
  use Ecto.Schema
  import Ecto.Changeset
  alias Dispensa.{Repo, Planner}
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
    "pizza" => true,
    "set" => false
  }
  def slots, do: @slots

  def initial,
    do: %{
      "targets" => @targets,
      "ratings" => %{},
      "recipe_ratings" => %{},
      "stock" => %{},
      "weeks" => %{},
      "foods" => %{},
      "recipes" => %{}
    }

  def load do
    Repo.get(__MODULE__, "home") || begin_home()
  end

  defp begin_home do
    Repo.insert!(%__MODULE__{key: "home", body: initial()}, on_conflict: :nothing)
    Repo.get!(__MODULE__, "home")
  end

  def save(doc, body) do
    doc |> change(body: body) |> optimistic_lock(:version) |> Repo.update()
  rescue
    Ecto.StaleEntryError -> :stale
  end

  def catalog(name) when name in ["catalog", "recipes"] do
    Application.app_dir(:dispensa, "priv/#{name}.json")
    |> File.read!()
    |> Jason.decode!()
    |> Map.new(&{&1["id"], &1})
  end

  def week_id(date), do: date |> Date.beginning_of_week() |> Date.to_iso8601()
  def key({day, slot}), do: "#{day}-#{slot}"
  def meals(body, week), do: get_in(body, ["weeks", week, "meals"]) || %{}

  def generate(body, week, foods, recipes, change \\ :all) do
    prev =
      body["weeks"][week] ||
        %{
          "seed" => Date.diff(Date.from_iso8601!(week), ~D[2026-01-05]),
          "meals" => %{},
          "modes" => %{}
        }

    seed = prev["seed"] + 1
    old = prev["meals"]

    {swap, modes, stock_only, avoid} =
      case change do
        :all ->
          {nil, prev["modes"], false, %{}}

        {:week, mode} ->
          {nil, Map.new(@keys, &{key(&1), mode}), false, %{}}

        {:swap, k, m, home} ->
          {k, Map.put(prev["modes"], key(k), m), home, %{k => [get_in(old, [key(k), "id"])]}}
      end

    locked =
      for k <- @keys,
          meal = old[key(k)],
          meal["done"] || meal["pin"] || (swap != nil && k != swap),
          do: {k, meal}

    # A locked dish can have its own portions. Give each such occurrence its
    # own ID during optimisation, preserving the original ID in the diary.
    {locks, snapshots} =
      Enum.reduce(locked, {%{}, []}, fn {k, m}, {ls, rs} ->
        if m["items"] do
          id = "snapshot-" <> key(k)
          r = Map.merge(recipes[m["id"]], %{"id" => id, "slots" => [], "items" => m["items"]})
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
      pizza: t["pizza"],
      ratings: body["ratings"],
      recipe_ratings: body["recipe_ratings"],
      stock: body["stock"],
      stock_only: stock_only,
      locks: locks,
      seed: seed,
      avoid: avoid,
      consumed_keys: for({k, m} <- locked, m["done"], do: k),
      modes: Map.new(@keys, &{&1, modes[key(&1)] || "any"})
    }

    plan = Planner.generate(foods, Map.values(recipes) ++ snapshots, opts)

    if swap && (!plan[swap] || locks[swap]) do
      {:error,
       "Nessuna alternativa con questi filtri. Prova a cambiare modalità o a comporre il pasto."}
    else
      next =
        for {k, id} <- plan, swap == nil or k == swap or Map.has_key?(old, key(k)), into: %{} do
          {key(k), if(locks[k], do: old[key(k)], else: %{"id" => id})}
        end

      {:ok, put_in(body, ["weeks", week], %{"meals" => next, "modes" => modes, "seed" => seed})}
    end
  end

  def items(m, recipes), do: m["items"] || recipes[m["id"]]["items"]
  def add(a, b), do: Map.merge(a, b, fn _, x, y -> x + y end)

  def sum(meals, recipes),
    do: Enum.reduce(meals, %{}, fn {_, m}, acc -> add(acc, items(m, recipes)) end)

  def shopping(meals, recipes, foods, stock) do
    need = meals |> Enum.reject(fn {_, m} -> m["done"] end) |> sum(recipes)

    for {id, q} <- need, remaining = q - Map.get(stock, id, 0), remaining > 0 do
      f = foods[id]
      packs = if f["pack"], do: ceil(remaining / f["pack"])

      %{
        id: id,
        food: f,
        need: remaining,
        packs: packs,
        buy: if(packs, do: packs * f["pack"], else: remaining)
      }
    end
    |> Enum.sort_by(&{&1.food["store"], &1.food["name"]})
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
