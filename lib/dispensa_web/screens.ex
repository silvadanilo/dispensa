defmodule DispensaWeb.Screens do
  use Phoenix.Component
  alias Dispensa.{Kitchen, Planner, Product, Stores}
  alias Dispensa.Discovery.Ranking
  import DispensaWeb.Display

  embed_templates "screens/*"

  defp empty_meal(assigns, slot) do
    cooking = Kitchen.meal_mode(assigns.b, assigns.week, {assigns.day, slot})

    reason =
      Planner.missing_reason(assigns.foods, Map.values(assigns.recipes), slot, cooking, %{
        stores: assigns.prefs,
        ratings: assigns.b["ratings"],
        recipe_ratings: assigns.b["recipe_ratings"]
      })

    assigns = assign(assigns, empty_slot: slot, reason: reason, cooking: cooking)

    ~H"""
    <section class="card dish-text" id={"empty-#{@empty_slot}"}>
      <button class="row" phx-click="panel" phx-value-panel="swap" phx-value-slot={@empty_slot}>
        {slotname(@empty_slot)} · Scegli un piatto <.icon name="plus" />
      </button>
      <small :if={@reason == :catalog}>Non ci sono ancora ricette adatte a questo pasto.</small>
      <small :if={@reason == :ratings}>
        Hai escluso con una stella tutte le ricette disponibili o uno dei loro ingredienti.
        Puoi rivedere i voti in Scopri e in Preferenze.
      </small>
      <div :if={@reason == :stores}>
        <small>Il filtro sui supermercati esclude tutte le ricette per questo pasto.</small>
        <button class="text-btn" phx-click="nav" phx-value-tab="settings">
          Rivedi i supermercati <.icon name="next" />
        </button>
      </div>
      <div :if={@reason == :time}>
        <small>Nessuna ricetta disponibile con il tempo «{mode(@cooking)}».</small>
        <button class="text-btn" phx-click="edit-times" aria-haspopup="dialog">
          Modifica il tempo <.icon name="time" />
        </button>
      </div>
    </section>
    """
  end

  defp intake(assigns) do
    ~H"""
    <details class="intake">
      <summary>{@title}</summary>
      <p class="intake-note">
        I conteggi indicano quanti alimenti riportano il dato. I totali parziali includono solo le quantità note.
      </p>
      <div :for={{k, label, unit} <- Dispensa.Nutrients.fields()} class="intake-row">
        <% item = @data[k] %>
        <span>{label}</span>
        <b>
          {if item.known == 0, do: "—", else: Dispensa.Nutrients.format(item.value) <> " " <> unit}
        </b>
        <span>{item.known}/{item.total}</span>
      </div>
      <p :if={@targets["salt"] && @targets["fiber"]} class="intake-note">
        Riferimenti giornalieri · Sale sotto {fmt(@targets["salt"])} g · Fibre {fmt(@targets["fiber"])} g
      </p>
    </details>
    """
  end

  defp product_label(f) do
    stores = Stores.outlets(f)
    label = Enum.join(stores, " / ")
    brand = f["brand"]
    if brand in [nil, ""] or brand in stores, do: label, else: label <> " · " <> brand
  end

  # Compare the same search and shop across both lists. A rating or source
  # filter narrows the visible cards, not the totals on the two shortcuts.
  defp catalog_coverage(a, visible) do
    ready = if a.filter == "", do: visible, else: all_foods(%{a | filter: ""})
    pending = if a.filter == "pending", do: visible, else: all_foods(%{a | filter: "pending"})

    %{
      ready: length(ready),
      estimated: Enum.count(ready, & &1["estimated"]),
      pending: length(pending),
      receipt_only: receipt_only(a)
    }
  end

  # A local receipt reference without an EAN cannot open an OFF lookup.
  # Show matching names separately and never add them to the verification queue.
  defp receipt_only(%{query: ""}), do: []
  defp receipt_only(%{filter: filter}) when filter not in ["", "pending"], do: []

  defp receipt_only(a) do
    local = Dispensa.Imports.Recovery.identities(%{candidates: %{}}, a.foods)
    all_foods(%{a | filter: "pending", candidates: local}) |> sorted()
  end

  defp candidate_nutrition(%{"preview" => %{"nutrition_checked" => true}}),
    do: "Valori nutrizionali verificati"

  defp candidate_nutrition(%{"preview" => %{} = draft}) do
    if Enum.any?(~w(kcal protein carbs fat), &is_nil(draft[&1])),
      do: "Valori nutrizionali da completare",
      else: "Valori nutrizionali e unità da controllare"
  end

  defp candidate_nutrition(_), do: "Valori nutrizionali in attesa di controllo"

  defp shop_id(store), do: "shop-" <> Integer.to_string(:erlang.phash2(store))

  # The pack column already shows the amount when it equals what is missing.
  defp shopping_note(row) do
    brand = if row.food["brand"] not in [nil, "", "Generico", row.shop], do: row.food["brand"]
    need = if row.need != row.buy, do: "servono #{fmt(row.need)}\u00A0#{row.food["unit"]}"
    [brand, need] |> Enum.reject(&is_nil/1) |> Enum.join(" · ")
  end

  defp food_macro(nil), do: %{kcal: 0, protein: 0, carbs: 0, fat: 0}

  defp food_macro(f),
    do: %{kcal: f["kcal"], protein: f["protein"], carbs: f["carbs"], fat: f["fat"]}

  defp week_avg(t), do: Map.new(t, fn {k, v} -> {k, v / 7} end)

  defp ideas(a, id) do
    a.recipes
    |> Map.values()
    |> Enum.filter(fn r ->
      r["items"][id] && Planner.suggestible?(r, a.foods) && Kitchen.available?(a.b, r, a.foods)
    end)
    |> Enum.sort_by(fn r ->
      {r["mode"] not in ~w(instant express),
       length(Stores.outside_items(r["items"], a.foods, a.prefs["preferred"])), r["minutes"],
       r["name"]}
    end)
  end

  # Rank untried, store-linked vegan products. A quick dish helps but is not
  # required, so new arrivals appear before any recipe uses them.
  # Pre-index eligible quick recipes once so lookup is O(R + F) instead of O(F * R).
  defp discover(list, a) do
    quick_recipes =
      a.recipes
      |> Map.values()
      |> Enum.filter(fn r ->
        r["mode"] in ~w(instant express) && Planner.suggestible?(r, a.foods) &&
          Kitchen.available?(a.b, r, a.foods)
      end)
      |> Enum.sort_by(fn r ->
        {r["mode"] != "instant",
         length(Stores.outside_items(r["items"], a.foods, a.prefs["preferred"])), r["minutes"],
         r["name"]}
      end)

    best_by_food =
      Enum.reduce(quick_recipes, %{}, fn r, acc ->
        Enum.reduce(Map.keys(r["items"] || %{}), acc, fn id, map ->
          Map.put_new(map, id, r)
        end)
      end)

    pairs =
      for f <- list,
          id = f["id"],
          f["store"] != "Base",
          is_nil(f["duplicate_of"]),
          not Map.has_key?(a.b["foods"], id),
          !a.b["ratings"][id],
          Map.get(a.b["stock"], id, 0) == 0,
          Planner.suggestible_food?(id, f),
          do: {f, best_by_food[id]}

    pairs
    |> Ranking.rank(a.targets, a.b["profile"]["goal"], a.b["ratings"], a.foods)
    |> Enum.take(10)
  end

  defp ingredient_choices(foods, stock, edit, ratings, search) do
    query = search |> String.trim() |> String.downcase()

    foods
    |> Map.values()
    |> Enum.reject(fn f ->
      f["duplicate_of"] || Map.has_key?(edit, f["id"]) || ratings[f["id"]] == 1 ||
        !matches_text?(f, search)
    end)
    |> Enum.sort_by(fn f ->
      name = String.downcase(f["name"])
      {not String.starts_with?(name, query), (stock[f["id"]] || 0) <= 0, name}
    end)
    |> Enum.take(if(query == "", do: 60, else: map_size(foods)))
  end

  defp options(a) do
    a.recipes
    |> Map.values()
    |> Enum.filter(fn r ->
      (r["mode"] == "manual" or (a.slot in r["slots"] and Planner.suggestible?(r, a.foods))) and
        Kitchen.available?(a.b, r, a.foods)
    end)
    |> sorted()
  end
end
