defmodule DispensaWeb.HomeLive do
  use Phoenix.LiveView
  import DispensaWeb.Display

  alias Dispensa.{
    Barcode,
    Discovery,
    DynamicRecipes,
    Intake,
    Kitchen,
    Packs,
    Planner,
    Portions,
    Product,
    Profile,
    Stores
  }

  alias DispensaWeb.PantryPreview
  alias Dispensa.Discovery.Archive

  @slots ~w(breakfast lunch snack dinner)
  @modes ~w(any instant express cook)
  @tabs ~w(menu catalog pantry shopping settings)
  @days ~w(0 1 2 3 4 5 6)

  @impl true
  def mount(params, _session, socket) do
    mount_kitchen(socket, socket.assigns.scope, socket.assigns.doc, params)
  end

  @impl true
  def handle_params(params, _uri, socket) do
    a = socket.assigns
    tab = if params["tab"] in @tabs, do: params["tab"], else: "menu"
    date = parse_date(params["date"], a.today)

    socket =
      if tab != a.tab do
        default_store = if tab == "catalog" and a.prefs["preferred"] != [], do: "mine", else: ""

        assign(socket,
          page_title: tab_title(tab),
          tab: tab,
          panel: nil,
          pantry: nil,
          return_panel: nil,
          lookup: nil,
          archive: nil,
          query: "",
          store: default_store,
          filter: "",
          slot: nil,
          limit: 36,
          ingredient_search: ""
        )
      else
        socket
      end

    socket = if date != socket.assigns.date, do: open_day(socket, date), else: socket
    {:noreply, socket}
  end

  defp mount_kitchen(socket, scope, doc, params) do
    today = today_in_rome()
    if connected?(socket), do: Discovery.subscribe()
    catalog = Discovery.snapshot()

    tab = if params["tab"] in @tabs, do: params["tab"], else: "menu"
    date = parse_date(params["date"], today)

    default_store =
      if tab == "catalog" and doc.body["stores"]["preferred"] != [], do: "mine", else: ""

    socket =
      socket
      |> assign(
        page_title: tab_title(tab),
        today: today,
        tab: tab,
        archive: nil,
        query: "",
        range: "week",
        store: default_store,
        filter: "",
        panel: nil,
        pantry: nil,
        return_panel: nil,
        last_buy: nil,
        slot: nil,
        product_id: nil,
        stock_draft: nil,
        lookup: nil,
        draft: %{},
        draft_code: nil,
        draft_rev: 0,
        edit: %{},
        edit_name: "",
        trial_edit: nil,
        base_foods: catalog.foods,
        index: catalog.candidates,
        scan_status: catalog.status,
        catalog_rev: 0,
        recipes_key: nil,
        limit: 36,
        ingredient_search: "",
        base_recipes: Kitchen.catalog("recipes"),
        scope: scope,
        doc: doc
      )

    {:ok, open_day(socket, date)}
  end

  defp parse_date(raw, today) when is_binary(raw) do
    with {:ok, date} <- Date.from_iso8601(raw),
         true <- abs(Date.diff(date, today)) <= 366 do
      date
    else
      _ -> today
    end
  end

  defp parse_date(_, today), do: today

  defp home_path(tab, date, today) do
    query =
      []
      |> then(fn q -> if date != today, do: [{"date", Date.to_iso8601(date)} | q], else: q end)
      |> then(fn q -> if tab != "menu", do: [{"tab", tab} | q], else: q end)

    case query do
      [] -> "/"
      list -> "/?" <> URI.encode_query(list)
    end
  end

  defp open_day(socket, date) do
    week = Kitchen.week_id(date)
    opening_week? = socket.assigns[:week] != week

    socket =
      assign(socket,
        date: date,
        day: Date.day_of_week(date) - 1,
        week: week,
        monday: Date.beginning_of_week(date),
        pantry: nil,
        panel: nil,
        return_panel: nil
      )

    a = socket.assigns
    b = a.doc.body

    next =
      if is_nil(b["weeks"][week]) or (opening_week? and connected?(socket)) do
        foods = Discovery.for_kitchen(a.base_foods, b)
        recipes = Map.merge(a.base_recipes, b["recipes"])

        if b["weeks"][week] do
          Kitchen.fill_missing(b, week, foods, recipes, a.today)
        else
          {:ok, body} = Kitchen.generate(b, week, foods, recipes, :all, a.today)
          body
        end
      else
        b
      end

    if connected?(socket) and next != b do
      persist(socket, next)
    else
      refresh(socket, %{a.doc | body: next})
    end
  end

  defp refresh(socket, doc) do
    a = socket.assigns
    b = doc.body
    personal_codes = MapSet.new(Map.values(b["foods"]), & &1["barcode"])
    f = Discovery.for_kitchen(a.base_foods, b)
    hints = Dispensa.Costs.planning(b, f, a.week, a.today)

    recipes_key =
      {a.catalog_rev,
       :erlang.phash2(
         {b["foods"], b["recipes"], b["ratings"], b["recipe_ratings"], b["stores"], b["stock"],
          b["targets"], hints}
       )}

    r =
      if a.recipes_key == recipes_key and is_map(a[:recipes]),
        do: a.recipes,
        else: DynamicRecipes.expand(a.base_recipes, f, b, false, hints)

    candidates = Map.reject(a.index, fn {code, _} -> MapSet.member?(personal_codes, code) end)
    meals = Kitchen.meals(b, a.week)
    daily = Map.filter(meals, fn {k, _} -> String.starts_with?(k, "#{a.day}-") end)

    to_buy =
      case a.range do
        "today" -> daily
        "rest" -> Kitchen.upcoming(meals, %{first_day: max(a.day, hints[:first_day] || 0)})
        _ -> Kitchen.upcoming(meals, hints)
      end

    consumed = Enum.filter(daily, fn {_, m} -> m["done"] end)
    total = fn list -> Planner.totals(f, Kitchen.sum(list, r)) end

    socket
    |> assign(
      doc: doc,
      b: b,
      foods: f,
      candidates: candidates,
      recipes: r,
      recipes_key: recipes_key,
      meals: meals,
      day_modes: Kitchen.day_modes(b, a.week),
      exceptions: Kitchen.exceptions(b, a.week),
      week_seed: b["weeks"][a.week]["seed"],
      targets: b["targets"],
      prefs: b["stores"],
      store_counts: Stores.counts(f),
      daily: total.(daily),
      day_details: Intake.totals(f, Kitchen.sum(daily, r)),
      eaten_details: Intake.totals(f, Kitchen.sum(consumed, r)),
      weekly: total.(meals),
      eaten: total.(consumed),
      planning: hints,
      shopping: Kitchen.shopping(to_buy, r, f, b["stock"], b["stores"]["preferred"], hints)
    )
  end

  defp persist(socket, body, message \\ nil, after_save \\ []) do
    case Kitchen.save(socket.assigns.doc, body) do
      {:ok, doc} ->
        saved = socket |> assign(after_save) |> refresh(doc)
        if message, do: put_flash(saved, :info, message), else: saved

      :stale ->
        socket
        |> assign(doc: Kitchen.load(socket.assigns.scope))
        |> open_day(socket.assigns.date)
        |> put_flash(:error, "Dati aggiornati su un altro dispositivo. Ripeti la modifica.")

      _ ->
        put_flash(socket, :error, "Salvataggio non riuscito.")
    end
  end

  @impl true
  def handle_event(event, params, socket) do
    today = today_in_rome()
    before = socket.assigns

    socket =
      socket
      |> clear_flash()
      |> then(fn s -> if event == "undo-buy", do: s, else: assign(s, :last_buy, nil) end)

    socket =
      if today != before.today do
        refresh(assign(socket, :today, today), before.doc)
      else
        socket
      end

    # Expiry can change the purchase while a tab is open across midnight.
    # Show the revised quantity before accepting a click on the old one.
    if today != before.today and event == "buy" and
         purchase(before, params["id"]) != purchase(socket.assigns, params["id"]) do
      {:noreply,
       put_flash(
         socket,
         :error,
         "La quantità da acquistare è cambiata. Controlla la lista aggiornata."
       )}
    else
      {:noreply, act(event, params, socket, socket.assigns)}
    end
  end

  defp purchase(assigns, id), do: Enum.find(assigns.shopping, &(&1.id == id))

  defp act("nav", %{"tab" => tab}, s, a) when tab in @tabs do
    filter = if tab == "catalog" and a.prefs["preferred"] != [], do: "mine", else: ""

    s
    |> assign(
      page_title: tab_title(tab),
      tab: tab,
      panel: nil,
      pantry: nil,
      return_panel: nil,
      lookup: nil,
      archive: nil,
      query: "",
      store: filter,
      filter: "",
      slot: nil,
      limit: 36,
      ingredient_search: ""
    )
    |> push_patch(to: home_path(tab, a.date, a.today))
  end

  defp act("dismiss", _, s, _), do: assign(s, last_buy: nil)

  defp act("close", _, s, _),
    do: assign(s, panel: nil, return_panel: nil, lookup: nil, pantry: nil)

  defp act("back-modal", _, s, %{return_panel: panel}) when panel in ~w(meal compose),
    do: assign(s, panel: panel, return_panel: nil, product_id: nil)

  defp act("day", %{"value" => v}, s, a) when v in @days do
    date = Date.add(a.monday, String.to_integer(v))
    s |> open_day(date) |> push_patch(to: home_path(a.tab, date, a.today))
  end

  defp act("week", %{"step" => step}, s, a) when step in ["7", "-7", "0"] do
    date = if step == "0", do: a.today, else: Date.add(a.date, String.to_integer(step))
    s |> open_day(date) |> push_patch(to: home_path(a.tab, date, a.today))
  end

  defp act("save-stores", params, s, a) do
    with {:ok, prefs} <- Stores.parse(params) do
      body = Map.put(a.b, "stores", prefs)

      {next, message} =
        if params["apply"] == "yes" do
          {:ok, updated} = Kitchen.generate(body, a.week, a.foods, a.recipes, :all, a.today)
          {updated, plan_message(updated, a.week, "Supermercati salvati e settimana aggiornata.")}
        else
          updated = Kitchen.fill_missing(body, a.week, a.foods, a.recipes, a.today)
          {updated, "Supermercati salvati. I piatti già scelti restano invariati."}
        end

      persist(s, next, message)
    else
      {:error, reason} -> put_flash(s, :error, reason)
    end
  end

  defp act("targets", p, s, a) do
    case Profile.manual(a.b, p) do
      {:ok, body} ->
        {:ok, b} = Kitchen.generate(body, a.week, a.foods, a.recipes, :all, a.today)

        s
        |> assign(tab: "menu", page_title: tab_title("menu"))
        |> persist(b, "Obiettivi salvati e settimana aggiornata.")
        |> push_patch(to: home_path("menu", a.date, a.today))

      {:error, msg} ->
        put_flash(s, :error, msg)
    end
  end

  defp act("shopping-budget", %{"amount" => amount}, s, a) do
    case Dispensa.Costs.set_budget(a.b, amount) do
      {:ok, body} -> persist(s, body)
      :error -> put_flash(s, :error, "Inserisci un importo in euro con al massimo due decimali.")
    end
  end

  defp act("range", %{"range" => range}, s, a) when range in ~w(week today rest) do
    s |> assign(range: range) |> refresh(a.doc)
  end

  defp act("regenerate", p, s, a) do
    change = if p["mode"] in @modes, do: {:week, p["mode"]}, else: :all
    {:ok, b} = Kitchen.generate(a.b, a.week, a.foods, a.recipes, change, a.today)
    message = plan_message(b, a.week, "Menù aggiornato. Pasti fissati e registrati conservati.")
    persist(s, b, message)
  end

  defp act("edit-times", _, s, %{tab: "menu"} = a) do
    previous = Date.add(a.monday, -7) |> Date.to_iso8601()

    assign(s,
      panel: "times",
      saved_times: Kitchen.meal_modes(a.b, a.week),
      weekly_times: Kitchen.weekly_modes(a.b),
      previous_times: if(a.b["weeks"][previous], do: Kitchen.meal_modes(a.b, previous))
    )
  end

  defp act(
         "meal-times",
         %{"week" => week, "seed" => seed} = params,
         s,
         %{panel: "times", week: week} = a
       ) do
    # A recorded meal this Friday does not prevent setting the rule for future Fridays.
    recurring = Map.new(a.weekly_times, fn {k, mode} -> {Kitchen.key(k), {k, mode}} end)

    dated =
      for {key, {k, _}} <- recurring,
          meal = a.meals[key] || %{},
          !meal["pin"] and !meal["done"],
          into: %{},
          do: {key, {k, Map.get(a.exceptions, k, "inherit")}}

    with true <- seed == to_string(a.week_seed),
         {:ok, regular} <- time_edits(Map.get(params, "routine", %{}), recurring, @modes),
         {:ok, specific} <- time_edits(Map.get(params, "times", %{}), dated, ["inherit" | @modes]) do
      update_meal_times(s, a, regular, specific)
    else
      _ -> put_flash(s, :error, "Riapri i tempi di cucina e ricontrolla i pasti selezionati.")
    end
  end

  defp act("meal-times", _, s, _),
    do: put_flash(s, :error, "Controlla la settimana e riprova.")

  defp act("panel", %{"panel" => panel, "slot" => slot}, s, a)
       when panel in ~w(meal swap compose) and slot in @slots do
    m = a.meals[Kitchen.key({a.day, slot})]
    s = assign(s, ingredient_search: "", trial_edit: nil)

    cond do
      panel == "meal" && is_nil(m) ->
        s

      panel == "compose" ->
        assign(s, panel: panel, slot: slot, edit: %{}, edit_name: "")

      panel == "meal" ->
        assign(s,
          panel: panel,
          slot: slot,
          edit: Kitchen.items(m, a.recipes),
          edit_name: Kitchen.recipe(m, a.recipes)["name"]
        )

      true ->
        assign(s, panel: panel, slot: slot)
    end
  end

  defp act("find-dish", %{"query" => query}, s, %{panel: "swap"}) when is_binary(query) do
    assign(s, ingredient_search: String.slice(query, 0, 100))
  end

  defp act("cook-stock", _, s, %{tab: "pantry"} = a),
    do: assign(s, panel: "pantry", pantry: PantryPreview.open(a))

  defp act("pantry-preview", p, s, %{panel: "pantry"} = a),
    do: assign(s, pantry: PantryPreview.change(a, p))

  defp act(
         "pantry-hint",
         %{"ref" => ref},
         s,
         %{panel: "pantry", pantry: %{ref: ref, hint: mode}} = a
       )
       when mode in @modes or mode in [:more_time, :other_slot] do
    assign(s, pantry: PantryPreview.use_hint(a))
  end

  defp act(
         "pantry-next",
         %{"ref" => ref},
         s,
         %{panel: "pantry", pantry: %{ref: ref, offer: offer}} = a
       )
       when not is_nil(offer),
       do: assign(s, pantry: PantryPreview.next(a))

  defp act(
         "pantry-confirm",
         %{"ref" => ref},
         s,
         %{panel: "pantry", pantry: %{ref: ref, offer: offer} = p} = a
       )
       when not is_nil(offer) do
    case PantryPreview.confirm(a) do
      {:ok, body} ->
        msg = "Pasto fissato nel menù. Le scorte si scalano quando lo registri."

        saved =
          persist(s, body, msg,
            tab: "menu",
            page_title: tab_title("menu"),
            panel: nil,
            return_panel: nil,
            pantry: nil,
            slot: nil,
            week: p.week,
            monday: p.monday,
            date: p.date,
            day: p.day
          )

        if saved.assigns.flash["error"],
          do: saved,
          else: push_patch(saved, to: home_path("menu", p.date, a.today))

      :changed ->
        s
        |> assign(panel: nil, pantry: nil)
        |> put_flash(:error, "La proposta è cambiata. Controlla la data e riprova.")
    end
  end

  defp act("swap", %{"mode" => mode, "home" => "yes"}, s, %{panel: "swap", slot: slot} = a)
       when mode in @modes and slot in @slots,
       do: assign(s, panel: "pantry", pantry: PantryPreview.swap(a, mode))

  defp act("swap", %{"mode" => mode}, s, %{panel: "swap", slot: slot} = a)
       when mode in @modes and slot in @slots do
    k = {a.day, slot}

    change = {:swap, k, mode, false}

    case Kitchen.generate(a.b, a.week, a.foods, a.recipes, change, a.today) do
      {:ok, b} -> s |> assign(panel: nil) |> persist(b)
      {:error, msg} -> put_flash(s, :error, msg)
    end
  end

  defp act(event, %{"slot" => slot}, s, a) when slot in @slots and event in ["done", "pin"] do
    k = Kitchen.key({a.day, slot})
    m = a.meals[k]

    cond do
      is_nil(m) -> s
      event == "done" -> persist(s, Kitchen.toggle_done(a.b, a.week, k, a.recipes))
      m["done"] -> s
      true -> persist(s, put_in(a.b, ["weeks", a.week, "meals", k, "pin"], !m["pin"]))
    end
  end

  defp act("edit", p, s, a) do
    qty =
      Map.new(a.edit, fn {id, prev} ->
        {id, Product.number(get_in(p, ["qty", id]), 0, 10000) || prev}
      end)

    chosen = a.foods[p["extra"]]
    qty = if chosen, do: Map.put_new(qty, p["extra"], 100), else: qty
    query = if chosen, do: "", else: String.slice(p["ingredient_search"] || "", 0, 90)

    assign(s,
      ingredient_search: query,
      edit: qty,
      edit_name: String.slice(p["name"] || a.edit_name, 0, 90)
    )
  end

  defp act("remove", %{"id" => id}, s, a), do: assign(s, edit: Map.delete(a.edit, id))

  defp act(event, %{"meal" => id} = params, s, %{panel: "meal", slot: slot} = a)
       when event in ~w(cooking-trial delete-trial) and slot in @slots do
    fields = if event == "delete-trial", do: :delete, else: params["trial"]

    case Dispensa.CookingTrial.save(a.b, a.week, Kitchen.key({a.day, slot}), id, fields) do
      {:ok, body} when body == a.b ->
        assign(s, trial_edit: %{})

      {:ok, body} ->
        message = if fields == :delete, do: "Prova eliminata.", else: "Prova salvata nel diario."
        persist(assign(s, trial_edit: %{}), body, message)

      {:error, msg} ->
        values =
          if is_map(fields) do
            for {key, value} <- Map.take(fields, ~w(active cook total yield_g texture)),
                is_binary(value) and byte_size(value) <= 8,
                into: %{},
                do: {key, value}
          end

        assign(s, trial_edit: %{values: values, error: msg})
    end
  end

  defp act("portions", p, s, %{slot: slot} = a) when slot in @slots do
    k = Kitchen.key({a.day, slot})
    m = a.meals[k]
    name = String.trim(p["name"] || "")

    items =
      for {id, v} <- p["qty"] || %{},
          a.foods[id],
          q = Product.number(v, 0.01, 10000),
          into: %{},
          do: {id, q}

    cond do
      m["done"] ->
        put_flash(s, :error, "Annulla prima la registrazione.")

      map_size(items) == 0 || map_size(items) != map_size(p["qty"] || %{}) ->
        put_flash(s, :error, "Controlla le quantità del pasto.")

      a.panel == "compose" and String.length(name) not in 2..90 ->
        put_flash(s, :error, "Dai un nome al piatto.")

      a.panel == "compose" ->
        id = Product.uid()

        r = %{
          "id" => id,
          "name" => name,
          "items" => items,
          "mode" => "manual",
          "slots" => [],
          "pizza" => false,
          "steps" => []
        }

        b = put_in(a.b, ["recipes", id], r)
        save_meal(s, a, b, k, %{"id" => id, "pin" => true})

      m && a.panel == "meal" ->
        save_meal(s, a, a.b, k, Map.merge(m, %{"items" => items, "pin" => true}))

      true ->
        s
    end
  end

  defp act("idea", %{"id" => id, "slot" => slot}, s, a) when slot in @slots do
    k = Kitchen.key({a.day, slot})
    m = a.meals[k]
    r = a.recipes[id]

    cond do
      m["done"] || m["pin"] ->
        put_flash(s, :error, "Pasto fissato o già registrato. Scegli un altro pasto.")

      r && Planner.suggestible?(r, a.foods) && Kitchen.available?(a.b, r, a.foods) &&
          slot in r["slots"] ->
        s
        |> assign(tab: "menu", page_title: tab_title("menu"))
        |> save_meal(a, a.b, k, picked(a, r))
        |> push_patch(to: home_path("menu", a.date, a.today))

      true ->
        put_flash(
          s,
          :error,
          "Idea non disponibile con le preferenze attuali. Scegli un altro piatto."
        )
    end
  end

  defp act("choose", %{"id" => id}, s, %{slot: slot} = a) when slot in @slots do
    k = Kitchen.key({a.day, slot})
    r = a.recipes[id]

    if r && !a.meals[k]["done"] && !a.meals[k]["pin"] &&
         (r["mode"] == "manual" or (slot in r["slots"] and Planner.suggestible?(r, a.foods))) &&
         Kitchen.available?(a.b, r, a.foods) do
      save_meal(s, a, a.b, k, picked(a, r))
    else
      put_flash(
        s,
        :error,
        "Piatto non disponibile. Riapri il menù per controllare le alternative."
      )
    end
  end

  defp act("rate", %{"field" => f, "id" => id, "value" => v}, s, a)
       when f in ~w(recipe_ratings ratings) and v in ~w(0 1 2 3 4 5) do
    if (f == "ratings" && a.foods[id]) || (f == "recipe_ratings" && a.recipes[id]) do
      b =
        if f == "recipe_ratings",
          do: DynamicRecipes.remember(a.b, a.recipes[id]),
          else: a.b

      b = Kitchen.rating(b, f, id, String.to_integer(v), a.recipes, a.today)

      cond do
        v == "1" ->
          b = Kitchen.fill_missing(b, a.week, a.foods, a.recipes, a.today)

          s
          |> assign(panel: nil)
          |> persist(b, "Escluso dalle proposte. I pasti fissati e registrati restano invariati.")

        a.b[f][id] == 1 ->
          persist(s, Kitchen.fill_missing(b, a.week, a.foods, a.recipes, a.today))

        true ->
          persist(s, b)
      end
    else
      s
    end
  end

  defp act("use-whole", %{"id" => id}, s, a) do
    if not Map.has_key?(a.b["foods"], id) and Portions.whole_pack(a.foods[id]) do
      on = not Map.has_key?(a.b["use_whole"] || %{}, id)

      message =
        if on,
          do: "Le prossime proposte useranno la confezione intera.",
          else: "Le prossime proposte useranno la dose adatta al piatto."

      persist(s, Kitchen.use_whole(a.b, id, on), message)
    else
      s
    end
  end

  defp act("search", p, s, a) do
    query = String.slice(p["query"] || "", 0, 90)
    store = p["store"] || ""
    filter = p["filter"] || ""

    archive =
      if a.tab == "catalog" and filter == "archive",
        do: Archive.search(query, store, a.prefs["preferred"])

    assign(s, limit: 36, query: query, store: store, filter: filter, archive: archive)
  end

  defp act("archive-page", %{"dir" => dir}, s, %{archive: %{page: page}} = a)
       when dir in ["prev", "next"] do
    next = if dir == "next", do: page + 1, else: page - 1
    assign(s, archive: Archive.search(a.query, a.store, a.prefs["preferred"], next))
  end

  defp act("archive-open", %{"code" => code}, s, %{archive: %{items: items}} = a) do
    case Enum.find(items, &(&1["code"] == code)) do
      nil ->
        put_flash(s, :error, "Ripeti la ricerca nell’archivio.")

      item ->
        draft = Archive.draft(item, a.store, a.prefs["preferred"])

        if existing = existing_food(a.foods, draft, draft) do
          act("product", %{"id" => existing}, s, a)
        else
          assign(s, panel: "new", lookup: nil, draft: draft, draft_code: code, draft_rev: 0)
        end
    end
  end

  defp act("more", _, s, a),
    do: assign(s, limit: min(a.limit + 36, map_size(a.foods) + map_size(a.candidates)))

  defp act("candidate", %{"code" => code}, s, a) do
    if row = a.candidates[code] do
      draft = row |> Map.merge(row["preview"] || %{}) |> Map.put("candidate", true)
      socket = assign(s, panel: "new", lookup: nil, draft: draft, draft_code: code, draft_rev: 0)

      if is_nil(row["check"]) do
        act("lookup", %{"code" => code}, socket, socket.assigns)
      else
        socket
      end
    else
      s
    end
  end

  defp act("product", %{"id" => id}, s, a) do
    if a.foods[id] do
      ret = if a.panel in ~w(meal compose), do: a.panel, else: nil
      assign(s, panel: "product", return_panel: ret, product_id: id, stock_draft: nil)
    else
      s
    end
  end

  # Changing the unit rewrites the count, not the quantity at home.
  defp act("stock-draft", %{"qty" => qty, "unit" => unit} = p, s, a) do
    food = a.foods[a.product_id]

    if food && List.keymember?(Packs.units(food), unit, 0) do
      draft = stock_draft(a)

      draft =
        if p["_target"] == ["unit"] do
          count = if draft.quantity, do: Packs.count(draft.quantity, unit, food)
          %{draft | unit: unit, count: count}
        else
          count = Product.number(qty, 0, 100_000)
          %{draft | unit: unit, count: count, quantity: Packs.amount(count, unit, food)}
        end

      assign(s, stock_draft: draft)
    else
      s
    end
  end

  defp act("stock", p, s, a) do
    food = a.foods[a.product_id]
    count = Product.number(p["qty"], 0, 100_000)
    draft = food && stock_draft(a)

    # An untouched count can be rounded: keep the exact quantity behind it.
    q =
      if food do
        if count && draft.count == count && draft.unit == p["unit"],
          do: draft.quantity,
          else: Packs.amount(count, p["unit"], food)
      end

    if q && q <= 100_000 do
      s
      |> assign(panel: nil, stock_draft: nil)
      |> persist(put_in(a.b, ["stock", a.product_id], q), "Scorta aggiornata.")
    else
      put_flash(s, :error, "Verifica la quantità in casa.")
    end
  end

  defp act("buy", %{"id" => id}, s, a) do
    if row = purchase(a, id) do
      b = update_in(a.b, ["stock", id], &Product.round_qty((&1 || 0) + row.buy))

      case persist(s, b) do
        %{assigns: %{flash: %{"error" => _}}} = conflict ->
          conflict

        saved ->
          saved
          |> assign(
            last_buy: %{
              id: id,
              delta: row.buy,
              name: row.food["name"],
              unit: row.food["unit"]
            }
          )
          |> put_flash(
            :info,
            "Aggiunti in dispensa #{fmt(row.buy)} #{row.food["unit"]} di #{row.food["name"]}."
          )
      end
    else
      s
    end
  end

  defp act("finish", %{"id" => id}, s, a) do
    q = a.b["stock"][id] || 0
    food = a.foods[id]

    if food && q > 0 do
      case persist(s, put_in(a.b, ["stock", id], 0)) do
        %{assigns: %{flash: %{"error" => _}}} = conflict ->
          conflict

        saved ->
          saved
          |> assign(last_buy: %{id: id, delta: -q, name: food["name"], unit: food["unit"]})
          |> put_flash(:info, "#{food["name"]} tolto dalle scorte.")
      end
    else
      s
    end
  end

  defp act("undo-buy", _, s, %{last_buy: %{id: id, delta: delta, name: name}} = a) do
    current = a.b["stock"][id] || 0
    next = Product.round_qty(max(0, current - delta))
    b = put_in(a.b, ["stock", id], next)

    case persist(assign(s, last_buy: nil), b) do
      %{assigns: %{flash: %{"error" => _}}} = conflict ->
        conflict

      saved ->
        put_flash(
          saved,
          :info,
          if(delta > 0, do: "Acquisto di #{name} annullato.", else: "#{name} di nuovo in casa.")
        )
    end
  end

  defp act("new", _, s, _),
    do: assign(s, panel: "new", draft: %{}, draft_code: nil, draft_rev: 0, lookup: nil)

  defp act(event, _, s, %{draft: %{"code" => _}}) when event in ["draft-code", "lookup"], do: s

  defp act("draft-code", %{"code" => raw}, s, %{panel: "new"} = a) when is_binary(raw) do
    if a.draft["candidate"] == true do
      s
    else
      trimmed = String.trim(raw)
      code = if trimmed == "", do: nil, else: Barcode.normalize(trimmed) || trimmed
      assign(s, draft: Map.put(a.draft, "barcode", code))
    end
  end

  defp act("lookup", %{"code" => raw}, s, %{lookup: nil} = a) when is_binary(raw) do
    candidate = a.draft["candidate"] == true
    cleaned = raw |> String.trim() |> then(&Regex.replace(~r/[\s-]+/, &1, ""))
    code = if candidate, do: a.draft["barcode"], else: cleaned

    if is_binary(code) and byte_size(code) in 8..64 do
      topic = Product.uid()
      Phoenix.PubSub.subscribe(Dispensa.PubSub, topic)

      case Oban.insert(
             Dispensa.LookupWorker.new(%{
               "code" => code,
               "topic" => topic,
               "candidate" => candidate
             })
           ) do
        {:ok, _} ->
          Process.send_after(
            self(),
            {:preview, topic, {:error, "Tempo scaduto. Inserisci l’etichetta a mano."}},
            15_000
          )

          draft =
            case Barcode.normalize(code) do
              nil -> a.draft
              valid -> Map.put(a.draft, "barcode", valid)
            end

          assign(s, lookup: topic, draft: draft)

        _ ->
          Phoenix.PubSub.unsubscribe(Dispensa.PubSub, topic)
          put_flash(s, :error, "Ricerca non disponibile.")
      end
    else
      put_flash(s, :error, "Controlla le cifre del codice a barre.")
    end
  end

  defp act("add", _, s, %{lookup: topic}) when not is_nil(topic), do: s

  defp act("add", p, s, a) do
    p = if a.draft["code"], do: Map.delete(p, "barcode"), else: p

    case Product.from_form(p, a.draft) do
      {:ok, f} ->
        if existing = existing_food(a.foods, f, a.draft) do
          s
          |> assign(panel: "product", product_id: existing)
          |> put_flash(:info, "Codice già presente. Ho aperto la scheda esistente.")
        else
          f =
            if a.draft["code"],
              do: Map.merge(f, Map.take(a.draft, ~w(allergens traces reason))),
              else: f

          add_food(s, a, f)
        end

      {:error, msg} ->
        put_flash(s, :error, msg)
    end
  end

  defp act(_, _, s, _), do: s

  defp existing_food(foods, food, draft) do
    Enum.find_value(foods, fn {id, item} ->
      same_code = food["barcode"] && item["barcode"] == food["barcode"]
      same_reference = draft["code"] && !food["barcode"] && item["source"] == draft["source"]
      if !item["duplicate_of"] && (same_code || same_reference), do: id
    end)
  end

  defp plan_message(body, week, message) do
    case 28 - map_size(Kitchen.meals(body, week)) do
      0 -> message
      1 -> message <> " Un pasto è rimasto vuoto. Nel menù trovi il motivo."
      n -> message <> " #{n} pasti sono rimasti vuoti. Nel menù trovi il motivo."
    end
  end

  defp time_edits(values, allowed, modes) when is_map(values) do
    if Enum.all?(values, fn {key, mode} -> mode in modes and Map.has_key?(allowed, key) end) do
      {:ok,
       for(
         {key, mode} <- values,
         {k, saved} = allowed[key],
         mode != saved,
         into: %{},
         do: {k, mode}
       )}
    else
      :invalid
    end
  end

  defp time_edits(_, _, _), do: :invalid

  defp update_meal_times(s, _, regular, specific)
       when map_size(regular) == 0 and map_size(specific) == 0,
       do: assign(s, panel: nil)

  defp update_meal_times(s, a, regular, specific) do
    case Kitchen.schedule(a.b, a.week, a.foods, a.recipes, regular, specific, today_in_rome()) do
      {:ok, body} ->
        s = persist(s, body)

        if s.assigns.b == body do
          msg =
            cond do
              map_size(regular) > 0 and map_size(specific) > 0 ->
                "Settimana tipo ed eccezioni salvate."

              map_size(regular) > 0 ->
                "Settimana tipo salvata. Le eccezioni restano valide."

              map_size(specific) == 1 ->
                "Tempo aggiornato per un pasto di questa settimana."

              true ->
                "Tempi aggiornati per #{map_size(specific)} pasti di questa settimana."
            end

          s |> assign(panel: nil) |> put_flash(:info, msg)
        else
          s
        end

      {:error, {:unavailable, week, {day, slot}}} ->
        date = Date.add(Date.from_iso8601!(week), day)

        put_flash(
          s,
          :error,
          "#{dayname(date)} #{datelabel(date)} a #{String.downcase(slotname(slot))} non ci sono piatti adatti. Cambia tempo o fissa il pasto. Menù invariato."
        )
    end
  end

  defp add_food(s, a, f) do
    b = put_in(a.b, ["foods", f["id"]], f)

    s
    |> assign(
      panel: "product",
      return_panel: nil,
      product_id: f["id"],
      archive: nil,
      query: "",
      range: "week",
      store: "",
      filter: "",
      tab: "catalog",
      page_title: tab_title("catalog")
    )
    |> persist(b)
    |> push_patch(to: home_path("catalog", a.date, a.today))
  end

  # A dish chosen by hand also uses up the marked products, unless that would
  # spoil its proportions. Personal dishes keep the quantities as written.
  defp picked(a, %{"id" => id} = r) do
    whole = if r["mode"] == "manual", do: %{}, else: a.b["use_whole"] || %{}

    case Portions.options(r, a.foods, nil, nil, whole) do
      [items | _] when items != :erlang.map_get("items", r) ->
        %{"id" => id, "pin" => true, "items" => items}

      _ ->
        %{"id" => id, "pin" => true}
    end
  end

  defp save_meal(s, a, b, k, m) do
    b = DynamicRecipes.remember(b, a.recipes[m["id"]])

    s
    |> assign(panel: nil, return_panel: nil)
    |> persist(put_in(b, ["weeks", a.week, "meals", k], m), "Pasto fissato nel menù.")
  end

  @impl true
  def handle_info({:preview, topic, result}, s) do
    Phoenix.PubSub.unsubscribe(Dispensa.PubSub, topic)

    if s.assigns.lookup == topic and s.assigns.panel == "new" do
      s = assign(s, lookup: nil)

      case result do
        {:catalog, id} ->
          socket = reload_catalog(s)
          item = socket.assigns.base_foods[id]

          existing =
            if item,
              do:
                Enum.find_value(socket.assigns.foods, fn {key, f} ->
                  if key == id or
                       (is_binary(item["barcode"]) and f["barcode"] == item["barcode"]),
                     do: key
                end)

          if existing do
            {:noreply,
             socket
             |> assign(panel: "product", product_id: existing, draft: %{})
             |> put_flash(:info, "Scheda disponibile nel catalogo.")}
          else
            {:noreply,
             socket
             |> assign(panel: nil)
             |> put_flash(:error, "Aggiorna il catalogo per vedere il prodotto.")}
          end

        :blocked ->
          # A shared catalogue rejection never forbids an explicit private entry.
          draft =
            Map.merge(s.assigns.draft, %{
              "candidate" => false,
              "verdict" => "blocked",
              "reason" =>
                "Escluso dalle proposte automatiche. Puoi comunque salvarlo nel tuo catalogo personale."
            })

          {:noreply, assign(s, draft: draft)}

        {:ok, draft} ->
          original =
            if s.assigns.draft["candidate"] == true or
                 s.assigns.draft["barcode"] == draft["barcode"],
               do: s.assigns.draft,
               else: %{}

          {:noreply,
           assign(s,
             draft: Map.merge(Map.drop(original, Dispensa.Nutrients.keys()), draft),
             draft_code: draft["barcode"],
             draft_rev: s.assigns.draft_rev + 1
           )}

        {:error, msg} ->
          {:noreply, put_flash(s, :error, msg)}
      end
    else
      {:noreply, s}
    end
  end

  def handle_info(:catalog_changed, s), do: {:noreply, reload_catalog(s)}

  defp reload_catalog(s) do
    data = Discovery.snapshot()

    socket =
      s
      |> assign(
        base_foods: data.foods,
        index: data.candidates,
        scan_status: data.status,
        catalog_rev: s.assigns.catalog_rev + 1
      )
      |> refresh(s.assigns.doc)

    if socket.assigns.panel == "product" and
         is_nil(socket.assigns.foods[socket.assigns.product_id]) do
      assign(socket, panel: nil, product_id: nil)
    else
      socket
    end
  end

  @impl true
  def render(assigns), do: DispensaWeb.Screens.home(assigns)

  defp tab_title("menu"), do: "Menù"
  defp tab_title("catalog"), do: "Scopri"
  defp tab_title("pantry"), do: "In casa"
  defp tab_title("shopping"), do: "Spesa"
  defp tab_title("settings"), do: "Preferenze"
  defp tab_title(_), do: "Menù"
end
