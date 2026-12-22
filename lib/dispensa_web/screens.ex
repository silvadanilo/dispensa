defmodule DispensaWeb.Screens do
  use Phoenix.Component
  alias Dispensa.{CookingTrial, Kitchen, MealKind, Planner, Product, Stock, Stores, Taste}
  alias Dispensa.Discovery.Ranking
  import DispensaWeb.Display

  embed_templates "screens/*"

  defp previous_trial(assigns) do
    observation = CookingTrial.previous(assigns.body, assigns.id, assigns.items, assigns.date)
    assigns = assign(assigns, :observation, observation)

    ~H"""
    <small :if={@observation} class="previous-trial">
      Ultima prova con queste dosi · {datelabel(@observation.date)} · {trial_summary(
        @observation.trial
      )}
      <span
        :if={@limit && @observation.trial["total"] && @observation.trial["total"] > @limit}
        class="warn"
      >
        L’ultima volta hai superato il limite di tempo scelto.
      </span>
    </small>
    """
  end

  defp trial_summary(trial) do
    labels = Map.new(CookingTrial.textures())

    [
      trial["active"] && "#{trial["active"]} min attivi",
      trial["cook"] && "#{trial["cook"]} min di cottura",
      trial["total"] && "#{trial["total"]} min totali",
      trial["yield_g"] && "#{trial["yield_g"]} g finali",
      trial["texture"] && "consistenza #{String.downcase(labels[trial["texture"]])}"
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" · ")
  end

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

  defp at_home(r, stock),
    do: {Enum.count(r["items"], fn {id, q} -> (stock[id] || 0) >= q end), map_size(r["items"])}

  defp swap_rows(assigns) do
    ~H"""
    <button :for={{r, {have, all}} <- @rows} class="option" phx-click="choose" phx-value-id={r["id"]}>
      <img width="50" height="50" alt="" src={"/art/#{art(r["id"], @slot)}.svg"} />
      <span>
        {r["name"]}
        <small>
          {if r["template"], do: "Dal catalogo · "}{mode(r["mode"])} · {round(
            Planner.totals(@foods, r["items"]).kcal
          )} kcal ·
          <b class={have == all && "checked"}>
            {if have == all, do: "hai tutto", else: "in casa #{have} su #{all}"}
          </b>
        </small>
        <small :if={r["total"]}>
          <%= if r["minutes"] == r["total"] do %>
            {r["total"]} min
          <% else %>
            {r["minutes"]} min attivi · {r["total"]} min totali
          <% end %>
        </small>
      </span>
      <.icon name="next" />
    </button>
    """
  end

  defp food_macro(nil), do: %{kcal: 0, protein: 0, carbs: 0, fat: 0}

  defp food_macro(f),
    do: %{kcal: f["kcal"], protein: f["protein"], carbs: f["carbs"], fat: f["fat"]}

  defp week_avg(t), do: Map.new(t, fn {k, v} -> {k, v / 7} end)

  defp ideas(a, id) do
    a.recipes
    |> Map.values()
    |> Enum.filter(&Map.has_key?(&1["items"], id))
    |> ranked_ideas(a, ~w(instant express))
  end

  defp ranked_ideas(recipes, a, preferred_modes) do
    recipes
    |> Planner.suggestible_recipes(a.foods)
    |> Enum.filter(&Kitchen.available?(a.b, &1, a.foods))
    |> Enum.sort_by(fn r ->
      {r["mode"] not in preferred_modes,
       length(Stores.outside_items(r["items"], a.foods, a.prefs["preferred"])), r["minutes"],
       r["name"], r["id"]}
    end)
  end

  # Rank untried, store-linked vegan products. A quick dish helps but is not
  # required, so new arrivals appear before any recipe uses them.
  # Pre-index eligible quick recipes once so lookup is O(R + F) instead of O(F * R).
  defp discover(list, a) do
    quick =
      a.recipes
      |> Map.values()
      |> Enum.filter(&(&1["mode"] in ~w(instant express)))
      |> ranked_ideas(a, ["instant"])

    best_by_food =
      for r <- quick, {id, _} <- r["items"], reduce: %{} do
        acc -> Map.put_new(acc, id, r)
      end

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
    query = search_text(String.trim(a.ingredient_search))
    {manual, recipes} = Enum.split_with(Map.values(a.recipes), &(&1["mode"] == "manual"))
    candidates = Enum.filter(recipes, &(a.slot in (&1["slots"] || [])))

    (manual ++ Planner.suggestible_recipes(candidates, a.foods))
    |> Enum.filter(&(Kitchen.available?(a.b, &1, a.foods) and matches_dish?(&1, a.foods, query)))
    |> sorted()
  end

  defp search_text(text) do
    text |> String.downcase() |> String.normalize(:nfd) |> String.replace(~r/\p{Mn}/u, "")
  end

  defp matches_dish?(_, _, ""), do: true

  defp matches_dish?(recipe, foods, query) do
    String.contains?(search_text(recipe["name"]), query) or
      Enum.any?(recipe["items"], fn {id, _} ->
        String.contains?(search_text(foods[id]["name"] || ""), query)
      end)
  end
end
