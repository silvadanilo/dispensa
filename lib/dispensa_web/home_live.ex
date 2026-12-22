defmodule DispensaWeb.HomeLive do
  use Phoenix.LiveView
  import DispensaWeb.Display
  alias Dispensa.{Discovery, DynamicRecipes, Intake, Kitchen, Planner, Product, Profile, Stores}
  alias DispensaWeb.PantryPreview

  @slots ~w(breakfast lunch snack dinner)
  @modes ~w(any instant express cook)
  @tabs ~w(menu catalog pantry shopping settings)
  @days ~w(0 1 2 3 4 5 6)

  @impl true
  def mount(params, session, socket) do
    case DispensaWeb.Auth.kitchen(session) do
      {:ok, scope} ->
        doc = Kitchen.load(scope)

        if Profile.onboarding?(scope, doc.body) do
          {:ok, redirect(socket, to: "/profilo")}
        else
          mount_kitchen(socket, scope, doc, params)
        end

      :error ->
        {:ok, redirect(socket, to: "/login")}
    end
  end

  defp mount_kitchen(socket, scope, doc, params) do
    today = today_in_rome()
    if connected?(socket), do: Discovery.subscribe()
    catalog = Discovery.snapshot()

    socket =
      socket
      |> assign(
        today: today,
        tab: if(params["tab"] == "pantry", do: "pantry", else: "menu"),
        query: "",
        range: "week",
        store: "",
        filter: "",
        panel: nil,
        pantry: nil,
        slot: nil,
        product_id: nil,
        lookup: nil,
        draft: %{},
        edit: %{},
        edit_name: "",
        trial_edit: nil,
        base_foods: catalog.foods,
        index: catalog.candidates,
        scan_status: catalog.status,
        limit: 36,
        ingredient_search: "",
        base_recipes: Kitchen.catalog("recipes"),
        scope: scope,
        doc: doc
      )

    {:ok, open_day(socket, today)}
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
        panel: nil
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
    r = DynamicRecipes.expand(a.base_recipes, f, b, false, hints)

    candidates = Map.reject(a.index, fn {code, _} -> MapSet.member?(personal_codes, code) end)
    meals = Kitchen.meals(b, a.week)
    daily = Map.filter(meals, fn {k, _} -> String.starts_with?(k, "#{a.day}-") end)

    to_buy =
      case a.range do
        "today" -> daily
        "rest" -> Map.filter(meals, fn {k, _} -> String.first(k) >= to_string(a.day) end)
        _ -> meals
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

  defp persist(socket, body, message \\ nil) do
    case Kitchen.save(socket.assigns.doc, body) do
      {:ok, doc} ->
        saved = refresh(socket, doc)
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
    socket = clear_flash(socket)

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

    assign(s,
      tab: tab,
      panel: nil,
      pantry: nil,
      lookup: nil,
      query: "",
      store: filter,
      filter: "",
      slot: nil,
      limit: 36,
      ingredient_search: ""
    )
  end

  defp act("dismiss", _, s, _), do: s
  defp act("close", _, s, _), do: assign(s, panel: nil, lookup: nil, pantry: nil)

  defp act("day", %{"value" => v}, s, a) when v in @days,
    do: open_day(s, Date.add(a.monday, String.to_integer(v)))

  defp act("week", %{"step" => step}, s, a) when step in ["7", "-7", "0"] do
    date = if step == "0", do: a.today, else: Date.add(a.date, String.to_integer(step))
    open_day(s, date)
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
        |> assign(tab: "menu")
        |> persist(b, "Obiettivi salvati e settimana aggiornata.")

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
       when mode in @modes do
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
        s
        |> assign(
          tab: "menu",
          panel: nil,
          pantry: nil,
          slot: nil,
          week: p.week,
          monday: p.monday,
          date: p.date,
          day: p.day
        )
        |> persist(body, "Pasto fissato nel menù. Le scorte si scalano quando lo registri.")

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
        save_meal(assign(s, tab: "menu"), a, a.b, k, %{"id" => id, "pin" => true})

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
      save_meal(s, a, a.b, k, %{"id" => id, "pin" => true})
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

  defp act("search", p, s, _),
    do:
      assign(s,
        limit: 36,
        query: String.slice(p["query"] || "", 0, 90),
        store: p["store"] || "",
        filter: p["filter"] || ""
      )

  defp act("more", _, s, a),
    do: assign(s, limit: min(a.limit + 36, map_size(a.foods) + map_size(a.candidates)))

  defp act("candidate", %{"code" => code}, s, a) do
    if row = a.candidates[code] do
      draft = row |> Map.merge(row["preview"] || %{}) |> Map.put("candidate", true)
      socket = assign(s, panel: "new", lookup: nil, draft: draft)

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
    if a.foods[id], do: assign(s, panel: "product", product_id: id), else: s
  end

  defp act("stock", p, s, a) do
    q = Product.number(p["qty"], 0, 100_000)

    if q && a.foods[a.product_id] do
      s
      |> assign(panel: nil)
      |> persist(put_in(a.b, ["stock", a.product_id], q), "Scorta aggiornata.")
    else
      put_flash(s, :error, "Verifica la quantità in casa.")
    end
  end

  defp act("buy", %{"id" => id}, s, a) do
    if row = purchase(a, id) do
      b = update_in(a.b, ["stock", id], &((&1 || 0) + row.buy))

      persist(
        s,
        b,
        "Aggiunti in dispensa #{fmt(row.buy)} #{row.food["unit"]} di #{row.food["name"]}."
      )
    else
      s
    end
  end

  defp act("new", _, s, _), do: assign(s, panel: "new", draft: %{}, lookup: nil)

  defp act("lookup", %{"code" => code}, s, %{lookup: nil} = a) when byte_size(code) in 8..64 do
    candidate = a.draft["candidate"] == true
    code = if candidate, do: a.draft["barcode"], else: code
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

        assign(s, lookup: topic)

      _ ->
        Phoenix.PubSub.unsubscribe(Dispensa.PubSub, topic)
        put_flash(s, :error, "Ricerca non disponibile.")
    end
  end

  defp act("add", _, s, %{lookup: topic}) when not is_nil(topic), do: s

  defp act("add", p, s, a) do
    case Product.from_form(p, a.draft) do
      {:ok, f} ->
        existing =
          f["barcode"] &&
            Enum.find_value(a.foods, fn {id, item} ->
              if item["barcode"] == f["barcode"], do: id
            end)

        if existing do
          s
          |> assign(panel: "product", product_id: existing)
          |> put_flash(:info, "Codice già presente. Ho aperto la scheda esistente.")
        else
          add_food(s, a, f)
        end

      {:error, msg} ->
        put_flash(s, :error, msg)
    end
  end

  defp act(_, _, s, _), do: s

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
      product_id: f["id"],
      query: "",
      range: "week",
      store: "",
      filter: "",
      tab: "catalog"
    )
    |> persist(b)
  end

  defp save_meal(s, a, b, k, m) do
    b = DynamicRecipes.remember(b, a.recipes[m["id"]])

    s
    |> assign(panel: nil)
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
           assign(s, draft: Map.merge(Map.drop(original, Dispensa.Nutrients.keys()), draft))}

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

    s
    |> assign(base_foods: data.foods, index: data.candidates, scan_status: data.status)
    |> refresh(s.assigns.doc)
  end

  @impl true
  def render(assigns), do: DispensaWeb.Screens.home(assigns)
end
