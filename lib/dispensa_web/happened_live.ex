defmodule DispensaWeb.HappenedLive do
  @moduledoc """
  The plus button: «Cosa è successo?». One line, written or dictated, shown back
  as the changes it will make. Saving a favourite or draft leaves the diary
  and stock unchanged. Only a confirmed meal can replace a logged portion.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display
  import DispensaWeb.Parts
  alias Dispensa.{AiAccess, Bands, Barcode, Consultation, Extras, Happened, Kitchen}
  alias Dispensa.{LookupWorker, MealBook, Nutrients, Product}
  alias DispensaWeb.{Auth, Board, MealLibrary, MealPreview, ProductParts, TodayLive}

  @examples [
    "Pizza e una birra",
    "Finito il lievito",
    "Comprato 2 tempeh",
    "Peso 78,1",
    "Stasera mangio fuori",
    "Manca la carta forno"
  ]

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.scope
    ai = Happened.available?()

    {:ok,
     socket
     |> assign(
       page_title: "Cosa è successo?",
       text: "",
       revision: 0,
       day: nil,
       date: nil,
       slot: nil,
       chosen: nil,
       items: [],
       library: nil,
       naming: nil,
       book_query: "",
       recall: nil,
       eaten_now: false,
       drafts: %{},
       original: [],
       reconcile: false,
       picker: nil,
       portion: nil,
       detail: nil,
       known: %{},
       estimate: nil,
       preview: :local,
       form: nil,
       # The barcode form: its row, the lookup under way and the card found.
       scan: nil,
       swaps: %{},
       busy: nil,
       photo: false,
       ai: ai,
       # The voice needs the same consent as the consultation.
       voice: ai and is_binary(Consultation.load(scope).body["consent_on"])
     )
     |> allow_upload(:photo, accept: ~w(.jpg .jpeg), max_entries: 1, max_file_size: 2_000_000)
     |> allow_upload(:voice,
       accept: ~w(.wav),
       max_entries: 1,
       max_file_size: 1_920_044,
       auto_upload: true,
       progress: &upload/3
     )
     |> Board.open()}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    today = socket.assigns.today

    day =
      with raw when is_binary(raw) <- params["giorno"],
           {:ok, date} <- Date.from_iso8601(raw),
           true <- Date.diff(date, today) in -366..28 do
        date
      else
        _ -> nil
      end

    slot = if params["pasto"] in Kitchen.slots(), do: params["pasto"]

    {:noreply,
     socket
     |> assign(day: day, chosen: slot)
     |> edit(params["testo"] || "")
     |> Board.prepare([day || today])
     |> Board.reload()
     |> MealLibrary.open(params, day)}
  end

  # ------------------------------------------------------------------ load

  @impl true
  def load(socket) do
    a = socket.assigns
    listed = for row <- Board.basket(a).rows, do: row.id
    ctx = %{foods: a.foods, body: a.body, today: a.today, hour: hour(), listed: listed}
    estimate = if a.preview in [:ai, :photo], do: a.estimate

    {draft, swaps} = current_draft(a, ctx)

    read =
      Happened.read(a.text, ctx,
        known: a.known,
        estimate: estimate,
        swaps: swaps,
        review: fn rows, away ->
          MealPreview.rows(rows, draft, a.foods, away or a.preview != :local)
        end
      )

    items = MealBook.debits(read.items, a.recall)
    date = a.day || read.date
    working = MealBook.before(a.body, a.recall)

    later_today =
      date == a.today and foods?(items) and
        a.text =~ ~r/\b(manger[òo]|berr[òo]|mangeremo|berremo)\b/iu

    future = foods?(items) and (Date.after?(date, a.today) or (later_today and not a.eaten_now))

    open =
      if Date.after?(date, a.today) and future,
        do: Kitchen.slots(),
        else: Happened.open_slots(working, date, a.recipes)

    choice = a.chosen || read.slot
    slot = if choice in open, do: choice
    rows = MealBook.snapshot(Enum.filter(items, &(&1.type == :food)))

    duplicate =
      rows != [] and not future and MealBook.duplicate?(working, date, rows, a.foods, a.recipes)

    context = %{a | body: working}

    assign(socket,
      items: items,
      date: date,
      slot: slot,
      open: open,
      working: working,
      future: future,
      later_today: later_today,
      intent: choice,
      duplicate: duplicate,
      duplicate_prompt: false,
      favourite: if(rows != [], do: MealBook.favourite(a.body, rows)),
      separate: read.separate,
      drafts: Map.put(a.drafts, a.preview, draft),
      draft: draft,
      swaps: swaps,
      reconcile: false,
      original: if(a.preview == :local, do: read[:original] || [], else: a.original),
      balance: nil,
      impact: MealPreview.impact(context, items, date, slot),
      inventory: MealPreview.stock(items, working)
    )
  end

  defp current_draft(a, ctx) do
    draft = Map.get(a.drafts, a.preview, %MealPreview{})

    if a.reconcile and (draft.changes != %{} or draft.removed != [] or a.swaps != %{}) do
      fresh = Happened.read(a.text, ctx, known: a.known)
      MealPreview.reconcile(draft, a.swaps, a.original, fresh[:original] || [])
    else
      {draft, a.swaps}
    end
  end

  defp revise(s, draft) do
    a = s.assigns

    s
    |> assign(drafts: Map.put(a.drafts, a.preview, draft), detail: nil, picker: nil, portion: nil)
    |> Board.reload()
  end

  @impl true
  def start_over(s) do
    s = assign(s, detail: nil, picker: nil, portion: nil, scan: nil, library: nil, naming: nil)

    case s.assigns.recall do
      {kind, _} when kind in [:edit, :draft] ->
        s |> assign(recall: nil, day: nil, chosen: nil, drafts: %{}) |> Board.reload()

      _ ->
        s
    end
  end

  defp hour, do: to_rome(DateTime.utc_now()).hour

  # ----------------------------------------------------------------- events

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  # A late reply for an old sentence must never replace a new one. The
  # independent AiAccess task can still finish settling the original request.
  defp edit(s, text) do
    a = s.assigns
    text = String.slice(text, 0, Happened.max_length())

    if text == a.text do
      s
    else
      assign(s,
        text: text,
        eaten_now: false,
        estimate: nil,
        preview: :local,
        drafts: Map.take(a.drafts, [:local]),
        reconcile: true,
        picker: nil,
        portion: nil,
        detail: nil,
        form: nil,
        scan: nil,
        busy: if(match?({:audio, _}, a.busy), do: a.busy)
      )
    end
  end

  defp act("meal-state", %{"state" => state}, s, %{later_today: true})
       when state in ["now", "later"],
       do: s |> assign(eaten_now: state == "now") |> Board.reload()

  defp act("book-" <> _ = event, params, s, a), do: MealLibrary.act(event, params, s, a)

  defp act(event, _, s, %{recall: {_, _}})
       when event in ~w(read example submit open-photo voice-change estimate scan),
       do: s

  defp act("open-photo", _, s, %{ai: true, busy: nil, text: "", photo: false}) do
    a = s.assigns
    day = if Date.compare(a.date, a.today) != :gt, do: a.day
    assign(s, photo: true, before_photo: {a.day, a.chosen}, day: day)
  end

  defp act("close-photo", _, s, %{photo: true, busy: nil} = a) do
    {day, chosen} = a.before_photo

    s
    |> clear_photo()
    |> assign(
      photo: false,
      day: day,
      chosen: chosen,
      estimate: nil,
      preview: :local,
      drafts: Map.delete(a.drafts, :photo),
      picker: nil,
      portion: nil,
      detail: nil,
      revision: a.revision + 1
    )
    |> Board.reload()
  end

  defp act("photo-change", _, s, %{photo: true} = a) do
    if Enum.any?(a.uploads.photo.entries, &(not &1.valid?)) do
      s |> clear_photo() |> put_flash(:error, "Scegli una sola foto più piccola.")
    else
      s
    end
  end

  defp act("send-photo", %{"consent" => "yes"}, s, %{
         photo: true,
         ai: true,
         busy: nil,
         estimate: nil,
         text: "",
         scope: scope
       }) do
    with true <- Auth.session_alive?(s.assigns.auth),
         {[_], []} <- uploaded_entries(s, :photo),
         [{:ok, bytes}] <-
           consume_uploaded_entries(s, :photo, fn %{path: path}, _ ->
             {:ok, File.read(path)}
           end) do
      work(s, :photo, fn -> Happened.estimate_photo(scope, bytes) end)
    else
      _ -> s |> clear_photo() |> put_flash(:error, "Foto non disponibile. Riprova.")
    end
  end

  defp act(event, %{"date" => raw}, s, %{today: today} = a)
       when event in ["photo-date", "meal-date"] do
    max_days =
      if a.photo or event == "photo-date" or match?({:edit, _}, a.recall), do: 0, else: 28

    with true <- is_binary(raw),
         {:ok, day} <- Date.from_iso8601(raw),
         true <- Date.diff(day, today) in -366..max_days do
      s |> assign(day: day) |> Board.reload()
    else
      _ ->
        s
        |> update(:revision, &(&1 + 1))
        |> put_flash(:error, "Scegli una data nell’intervallo indicato.")
    end
  end

  defp act(event, _, s, %{photo: true})
       when event not in [
              "add",
              "more",
              "when",
              "details",
              "close-meal",
              "portion",
              "dose-preview",
              "dose",
              "quick-dose",
              "remove-food",
              "undo-remove",
              "pick",
              "find-food",
              "balance",
              "confirm-balance",
              "confirm-copy",
              "choose-food"
            ],
       do: s

  defp act("read", %{"text" => text}, s, _), do: s |> edit(text) |> Board.reload()

  defp act("example", %{"text" => text}, s, a),
    do: s |> edit(text) |> assign(revision: a.revision + 1) |> Board.reload()

  defp act("when", params, s, a) do
    chosen = if params["slot"] in ["extra" | Kitchen.slots()], do: params["slot"], else: a.chosen
    day = if params["day"] == "yesterday", do: Date.add(a.today, -1), else: a.day
    day = if params["day"] == "today", do: a.today, else: day

    day =
      if params["day"] == "tomorrow" and !a.photo and !match?({:edit, _}, a.recall),
        do: Date.add(a.today, 1),
        else: day

    s |> assign(chosen: chosen, day: day) |> Board.reload()
  end

  defp act("details", %{"row" => row}, s, a) do
    assign(s, detail: food_row(a, row), balance: nil)
  end

  defp act("close-meal", _, s, _),
    do: assign(s, detail: nil, picker: nil, portion: nil, balance: nil, duplicate_prompt: false)

  defp act("remove-food", %{"row" => row}, s, %{busy: nil, scan: nil} = a) do
    if item = food_row(a, row) do
      revise(s, %{a.draft | removed: [item.n | a.draft.removed]})
    else
      s
    end
  end

  defp act("undo-remove", _, s, %{busy: nil, draft: %{removed: [_ | rest]}} = a),
    do: revise(s, %{a.draft | removed: rest})

  defp act("more", %{"row" => row, "dir" => dir}, s, a) when dir in ["up", "down"] do
    if item = food_row(a, row) do
      now = item[:scale] || 1
      half = (a.draft.changes[item.n][:step] || 1) / 2
      next = if dir == "up", do: now + half, else: max(now - half, half)
      revise(s, MealPreview.put(a.draft, item.n, %{scale: next}))
    else
      s
    end
  end

  defp act("portion", %{"row" => row}, s, a) do
    if item = food_row(a, row) do
      food = a.foods[item[:product_id] || item.food]
      units = MealPreview.units(item, food)

      if units == [] do
        put_flash(s, :error, "Correggi la quantità nella frase o cambia alimento.")
      else
        {unit, _, step} = hd(units)

        assign(s,
          detail: nil,
          balance: nil,
          portion: %{
            item: item,
            units: units,
            unit: unit,
            qty: fmt((item[:scale] || 1) / step),
            error: nil,
            values: Happened.values(item)
          }
        )
      end
    else
      s
    end
  end

  defp act("dose-preview", %{"qty" => qty, "unit" => unit}, s, %{portion: %{} = portion}) do
    if List.keymember?(portion.units, unit, 0),
      do: assign(s, portion: MealPreview.preview(portion, unit, qty)),
      else: s
  end

  defp act(
         event,
         %{"qty" => qty, "unit" => unit},
         s,
         %{portion: %{item: item, units: units} = portion} = a
       )
       when event in ["dose", "quick-dose"] do
    case MealPreview.dose(units, unit, qty) do
      nil ->
        assign(s,
          portion: %{portion | error: "Inserisci una quantità positiva e controlla l’unità."}
        )

      edit ->
        revise(s, MealPreview.put(a.draft, item.n, edit))
    end
  end

  defp act("pick", params, s, %{busy: nil, scan: nil, separate: false} = a) do
    row = Enum.find(a.items, &(to_string(&1.n) == params["row"]))

    target =
      cond do
        is_nil(params["row"]) and MealPreview.editable?(a.items) -> :new
        row && (row.type == :food or MealPreview.resolvable?(row)) -> row.n
        true -> nil
      end

    if target do
      assign(s,
        balance: nil,
        picker: %{target: target, query: "", results: MealPreview.search(a, "")},
        detail: nil,
        form: nil
      )
    else
      s
    end
  end

  defp act("find-food", %{"query" => query}, s, %{picker: %{} = picker} = a)
       when is_binary(query) do
    query = String.slice(query, 0, 80)
    assign(s, picker: %{picker | query: query, results: MealPreview.search(a, query)})
  end

  defp act(
         "choose-food",
         %{"key" => key},
         s,
         %{picker: %{target: target, results: results}, busy: nil} = a
       ) do
    case Enum.find(results, &(choice_key(&1) == key)) do
      {:product, food} ->
        row = Enum.find(a.items, &(&1.n == target))
        qty = Happened.serving((row && row[:clause]) || "", food)
        revise(s, MealPreview.choose(a.draft, target, {:product, food["id"], qty}))

      {:common, _} = choice ->
        revise(s, MealPreview.choose(a.draft, target, choice))

      _ ->
        s
    end
  end

  defp act("stock-all", _, s, %{preview: :local} = a),
    do: revise(s, %{a.draft | stock: !a.draft.stock})

  defp act("stock-row", %{"row" => row}, s, %{preview: :local, draft: %{stock: true}} = a) do
    with %{n: n} = item <- food_row(a, row), true <- Map.has_key?(a.inventory, n) do
      revise(s, MealPreview.put(a.draft, n, %{stock: !item.take_stock}))
    else
      _ -> s
    end
  end

  defp act("by-hand", %{"text" => text}, s, %{busy: nil}), do: assign(s, form: text)

  defp act("explain", params, s, %{form: text} = a) when is_binary(text) do
    case Happened.by_hand(params["name"] || text, params) do
      {:ok, item} ->
        s |> assign(known: Map.put(a.known, text, item), form: nil) |> Board.reload()

      {:error, message} ->
        put_flash(s, :error, message)
    end
  end

  # -------------------------------------------------------- the exact product

  defp act("scan", %{"row" => row}, s, %{busy: nil, preview: :local} = a) do
    if item = Enum.find(a.items, &(to_string(&1.n) == row and swappable?(&1))),
      do:
        assign(s,
          balance: nil,
          scan: %{n: item.n, code: item[:code], topic: nil, draft: nil},
          form: nil
        ),
      else: s
  end

  defp act("scan-close", _, s, _), do: assign(s, scan: nil)

  defp act("scan-code", %{"code" => raw}, s, %{scan: %{topic: nil} = scan} = a) do
    code = Barcode.normalize(raw)
    food = code && Happened.by_code(a.foods, code)

    cond do
      is_nil(code) ->
        put_flash(s, :error, "Controlla le cifre del codice a barre.")

      food ->
        use_product(s, food["id"], amount(a, scan.n, food))

      true ->
        topic = Product.uid()
        Phoenix.PubSub.subscribe(Dispensa.PubSub, topic)

        case Oban.insert(LookupWorker.new(%{"code" => code, "topic" => topic})) do
          {:ok, _} ->
            late = {:error, "Open Food Facts non risponde. Puoi scrivere tu le calorie."}
            Process.send_after(self(), {:preview, topic, late}, 15_000)
            assign(s, scan: %{scan | code: code, topic: topic, draft: nil})

          _ ->
            Phoenix.PubSub.unsubscribe(Dispensa.PubSub, topic)
            put_flash(s, :error, "La ricerca non è disponibile ora. Puoi scrivere tu le calorie.")
        end
    end
  end

  defp act("scan-use", params, s, %{scan: %{topic: nil, draft: %{} = draft}} = a) do
    qty = Product.number(params["qty"], 1, 5000)

    form =
      draft
      |> Map.take(~w(name brand ingredients pack kcal protein carbs fat) ++ Nutrients.keys())
      |> Map.new(fn {key, value} -> {key, written(value)} end)
      |> Map.merge(%{
        "name" => String.slice(draft["name"], 0, 90),
        "brand" => String.slice(draft["brand"], 0, 80),
        "unit" => params["unit"],
        "store" => "Altro",
        "gluten" => if(draft["gluten"], do: "yes")
      })

    with {:qty, true} <- {:qty, is_number(qty)},
         {:ok, food} <- Product.from_form(form, draft) do
      food = Map.merge(food, Map.take(draft, ~w(allergens traces reason)))

      Board.save(s, Map.update(a.body, "foods", %{}, & &1) |> put_in(["foods", food["id"]], food),
        message: "Salvato tra i tuoi prodotti.",
        assign: scan_choice(a, food["id"], qty)
      )
    else
      {:qty, _} -> put_flash(s, :error, "Scrivi quanto ne hai mangiato.")
      {:error, message} -> put_flash(s, :error, message)
    end
  end

  defp act("estimate", %{"text" => text}, s, %{busy: nil, ai: true} = a) do
    if Enum.any?(a.items, &(&1.type == :unknown and &1.text == text)) do
      scope = a.scope
      work(s, {:estimate, text}, fn -> Happened.estimate(scope, text) end)
    else
      s
    end
  end

  # The Voice hook submits on Enter on a desktop. It confirms the visible
  # preview, never an AI request or a sentence that has not been read yet.
  defp act("submit", %{"text" => text} = params, s, a)
       when is_binary(text) and not is_map_key(params, "ask") do
    if text == a.text, do: act("add", %{}, s, a), else: act("read", params, s, a)
  end

  # Only the named button asks for an estimate. Use the actual field, even
  # when the last keystrokes have not arrived in the debounced change event.
  defp act(
         "submit",
         %{"text" => text, "ask" => "meal"},
         s,
         %{busy: nil, ai: true, estimate: nil, form: nil} = a
       )
       when is_binary(text) do
    s = if text == a.text, do: s, else: s |> edit(text) |> Board.reload()

    if String.trim(text) != "" and meal?(s.assigns.items) do
      scope = a.scope
      work(s, :meal, fn -> Happened.estimate_meal(scope, text) end)
    else
      s
    end
  end

  defp act("preview", %{"mode" => mode}, s, %{estimate: items, busy: nil}) when is_list(items) do
    s |> assign(preview: if(mode == "ai", do: :ai, else: :local), form: nil) |> Board.reload()
  end

  defp act("balance", _, s, %{duplicate: true}), do: s
  defp act("balance", _, s, %{future: true}), do: s

  defp act(
         "balance",
         _,
         s,
         %{busy: nil, balance: nil, scan: nil, impact: %{can_adjust: true}} = a
       ) do
    # Compute the proposed day against an unsaved copy. Any edit reloads the
    # preview and invalidates the pending result, even on the same version.
    token = make_ref()
    %{working: body, items: items, date: date, foods: foods, recipes: recipes} = a
    ctx = Map.take(a, [:date, :slot, :today, :foods, :recipes])

    s
    |> assign(balance: token)
    |> start_async({:balance, token}, fn ->
      with {:ok, next, said} <- Happened.apply(body, items, ctx),
           {:ok, adjusted} <- Kitchen.adjust(next, date, foods, recipes, date) do
        {:ok, adjusted, said}
      end
    end)
  end

  defp act("confirm-balance", _, s, %{busy: nil, balance: %{body: body, said: said}} = a) do
    Board.save(s, MealBook.finish(body, a.recall),
      undo: true,
      to: back(a, a.items),
      message: Enum.join(said, " ") <> " Menù aggiornato."
    )
  end

  defp act("add", _, s, %{separate: true}), do: s
  defp act("add", _, s, %{naming: %{}}), do: s

  defp act("add", _, s, a)
       when a.scan != nil or a.picker != nil or a.portion != nil or is_map(a.balance),
       do: s

  defp act("add", _, s, %{future: true} = a), do: MealLibrary.act("book-draft", %{}, s, a)

  defp act("add", _, s, %{duplicate: true, busy: nil}), do: assign(s, duplicate_prompt: true)

  defp act("add", _, s, %{busy: nil} = a), do: record(s, a)

  defp act("confirm-copy", _, s, %{duplicate_prompt: true, duplicate: true, busy: nil} = a),
    do: record(s, a)

  defp act("voice-change", _, s, a) do
    Enum.reduce(a.uploads.voice.entries, s, fn entry, s ->
      if entry.valid?,
        do: s,
        else:
          s
          |> cancel_upload(:voice, entry.ref)
          |> put_flash(:error, "Registra un vocale di massimo 60 secondi.")
    end)
  end

  defp act(_, _, s, _), do: s

  defp record(s, a) do
    ctx = %{date: a.date, slot: a.slot, today: a.today, foods: a.foods, recipes: a.recipes}
    ready = Enum.reject(a.items, &(&1.type == :unknown))

    with [_ | _] <- ready, {:ok, body, said} <- Happened.apply(a.working, ready, ctx) do
      Board.save(s, MealBook.finish(body, a.recall),
        message:
          if(match?({:edit, _}, a.recall), do: "Pasto aggiornato.", else: Enum.join(said, " ")),
        undo: true,
        to: back(a, ready)
      )
    else
      [] -> put_flash(s, :error, "Scrivi che cosa è successo, poi lo aggiungo.")
      {:error, message} -> put_flash(s, :error, message)
    end
  end

  defp clear_photo(s) do
    Enum.reduce(s.assigns.uploads.photo.entries, s, &cancel_upload(&2, :photo, &1.ref))
  end

  defp use_product(s, id, qty) do
    a = s.assigns
    s |> assign(scan_choice(a, id, qty)) |> Board.reload()
  end

  defp scan_choice(a, id, qty) do
    draft = %{a.draft | changes: Map.delete(a.draft.changes, a.scan.n)}

    [
      scan: nil,
      form: nil,
      drafts: Map.put(a.drafts, a.preview, draft),
      swaps: Map.put(a.swaps, a.scan.n, {id, qty})
    ]
  end

  # What the row already says («33 g», «2 × …») or the usual serving.
  defp amount(a, n, food) do
    row = Enum.find(a.items, &(&1.n == n))
    count = row[:clause] || row[:amount] || ""

    if row[:mode] == :bought or row[:type] == :bought,
      do: Happened.packs(count, food),
      else: Happened.serving(count, food)
  end

  defp written(nil), do: nil

  defp written(value) when is_float(value),
    do: value |> :erlang.float_to_binary([:compact, decimals: 6])

  defp written(value), do: to_string(value)

  # The page that shows the result: shopping for the list, home for the packs.
  defp back(a, items) do
    types = items |> Enum.map(& &1.type) |> Enum.uniq()

    cond do
      types == [:list] -> "/spesa"
      types -- [:gone, :bought] == [] -> "/casa"
      types == [:weight] -> "/andamento"
      true -> TodayLive.path(a.date, a.slot, a.today)
    end
  end

  defp work(s, kind, fun) do
    key = {kind, make_ref()}
    s |> assign(busy: key, balance: nil) |> start_async(key, fn -> AiAccess.run(fun) end)
  end

  defp upload(:voice, entry, s) do
    a = s.assigns

    cond do
      not entry.done? ->
        {:noreply, s}

      a.photo or not is_nil(a.busy) or not a.voice or not Auth.session_alive?(a.auth) ->
        {:noreply, cancel_upload(s, :voice, entry.ref)}

      true ->
        read = consume_uploaded_entry(s, entry, fn %{path: path} -> {:ok, File.read(path)} end)
        scope = a.scope

        case read do
          {:ok, bytes} ->
            mime = entry.client_type
            {:noreply, work(s, :audio, fn -> Consultation.transcribe(scope, bytes, mime) end)}

          _ ->
            {:noreply, put_flash(s, :error, "Audio non disponibile. Riprova.")}
        end
    end
  end

  @impl true
  def handle_async({:balance, token}, result, %{assigns: %{balance: token} = a} = s) do
    case result do
      {:ok, {:ok, body, said}} ->
        recipes = Map.merge(a.recipes, body["recipes"] || %{})
        day = Board.day(%{a | body: body, recipes: recipes}, a.date)

        changes =
          for meal <- day.meals,
              meal.slot != a.slot,
              before = Board.meal(a, a.date, meal.slot),
              before.items != meal.items or before.name != meal.name,
              do: {before, meal}

        {:noreply, assign(s, balance: %{body: body, said: said, day: day, changes: changes})}

      _ ->
        {:noreply,
         s
         |> assign(balance: nil)
         |> put_flash(
           :info,
           "Non ho trovato un menù più vicino al piano. Puoi registrare il pasto così com’è."
         )}
    end
  end

  def handle_async(key, _, %{assigns: %{busy: busy}} = s) when key != busy, do: {:noreply, s}

  def handle_async({kind, _}, outcome, s) do
    s = assign(s, busy: nil)
    a = s.assigns

    s =
      case {kind, outcome} do
        {:audio, {:ok, {:ok, text}}} ->
          s
          |> edit(String.trim("#{a.text} #{text}"))
          |> assign(revision: a.revision + 1)
          |> Board.reload()

        {:photo, {:ok, {:ok, items}}} ->
          s |> assign(estimate: items, preview: :photo) |> Board.reload()

        {:meal, {:ok, {:ok, items}}} ->
          s |> assign(estimate: items, preview: :ai) |> Board.reload()

        {{:estimate, text}, {:ok, {:ok, item}}} ->
          s |> assign(known: Map.put(a.known, text, item)) |> Board.reload()

        {_, {:ok, {:error, message}}} ->
          put_flash(s, :error, message)

        _ ->
          put_flash(s, :error, "Il servizio non risponde. Puoi scrivere tu le calorie.")
      end

    {:noreply, s}
  end

  @impl true
  def handle_info({:preview, topic, result}, %{assigns: %{scan: %{topic: topic}}} = s) do
    Phoenix.PubSub.unsubscribe(Dispensa.PubSub, topic)
    scan = %{s.assigns.scan | topic: nil}

    s =
      case result do
        {:ok, %{"name" => name} = draft} ->
          if String.length(name) > 1 and Enum.all?(~w(kcal protein carbs fat), &draft[&1]),
            do: assign(s, scan: %{scan | draft: draft}),
            else:
              s
              |> assign(scan: scan)
              |> put_flash(:error, "La scheda trovata è incompleta. Puoi scrivere tu le calorie.")

        {:error, message} ->
          s |> assign(scan: scan) |> put_flash(:error, message)
      end

    {:noreply, s}
  end

  def handle_info(_, s), do: {:noreply, s}

  # ------------------------------------------------------------------ view

  defp found_note(draft) do
    unit = draft["unit"] || "g"
    brand = if draft["brand"] in [nil, ""], do: "", else: "#{draft["brand"]} · "
    "#{brand}#{n(draft["kcal"])} kcal e #{fmt(draft["protein"])} g di proteine per 100 #{unit}"
  end

  # A declared label is already exact. A guess or an unknown name is not.
  defp swappable?(%{type: :unknown}), do: true
  defp swappable?(%{type: :food, source: "stima", n: n}), do: n >= 0
  defp swappable?(_), do: false

  defp examples, do: @examples

  defp food_row(a, row), do: Enum.find(a.items, &(&1.type == :food and to_string(&1.n) == row))

  defp foods?(items), do: Enum.any?(items, &(&1.type == :food))

  defp ready?(items),
    do:
      Enum.any?(items, &(&1.type != :unknown)) and
        not Enum.any?(items, &match?(%{type: :bought, qty: nil}, &1))

  # Never include a weight, a shopping list or stock changes in a meal request.
  # A single unknown already has its own, narrower request.
  defp meal?(items) do
    Enum.all?(items, &(&1.type in [:food, :unknown, :out])) and
      (foods?(items) or length(items) > 1)
  end

  defp photo_totals(items) do
    values = Enum.map(items, &Happened.values/1)

    for key <- ~w(protein carbs fat), into: %{} do
      {key, Enum.sum(Enum.map(values, &Map.fetch!(&1, key)))}
    end
  end

  defp kcal(items) do
    for item <- items, item.type == :food, reduce: 0 do
      sum -> sum + Happened.values(item)["kcal"]
    end
  end

  defp placement(nil, _), do: "In più"
  defp placement("lunch", _), do: "Al posto del pranzo"

  defp placement(slot, a) do
    meal = Board.meal(a, a.date, slot)
    the = if meal.after_dinner, do: "dello spuntino", else: "della"
    "Al posto #{the} #{String.downcase(meal.title)}"
  end

  defp title(%{type: :weight, kg: kg}, _), do: "Peso: #{fmt(kg)} kg"

  defp title(%{type: :gone, left: left} = item, a) when left > 0,
    do: "#{item.name}: ne resta #{stock_text(left, a.foods[item.food])}"

  defp title(%{type: :gone, name: name}, _), do: "#{name}: finito"
  defp title(%{type: :list, name: name}, _), do: "#{name}: da comprare"

  defp title(%{type: :bought, qty: nil} = item, _), do: item.name

  defp title(%{type: :bought} = item, a),
    do: "#{item.name}: #{stock_text(item.qty, a.foods[item.food])}"

  defp title(%{type: :out, slot: slot}, a), do: "Mangi fuori, #{meal(slot, a)}"
  defp title(%{type: :skip, slot: slot}, a), do: "Salti il pasto, #{meal(slot, a)}"

  defp title(%{type: :eaten, slot: slot, part: part}, a) when part < 1,
    do: "Mangiato in parte (#{round(part * 100)}%), #{meal(slot, a)}"

  defp title(%{type: :eaten, slot: slot}, a), do: "Mangiato come previsto, #{meal(slot, a)}"
  defp title(%{type: :time} = item, a), do: "#{item.minutes} minuti, #{meal(item.slot, a)}"
  defp title(%{type: :unknown, text: text}, _), do: "«#{text}»"

  defp meal(slot, a),
    do: "#{String.downcase(Board.meal(a, a.date, slot).title)} di #{said(a.date, a.today)}"

  # These are review hints, not limits. Re-evaluate after each portion change.
  defp check_amount?(%{type: :food} = item) do
    size = (item[:serving_size] || 0) * item.factor
    herb = ~r/\b(spezie|basilico|erbe aromatiche|origano|rosmarino|prezzemolo)\b/i

    size >= 2000 or Happened.values(item)["kcal"] >= 2500 or
      (size >= 30 and item.name =~ herb)
  end

  defp check_amount?(_), do: false

  defp note(%{type: :food} = item, _) do
    v = Happened.values(item)

    [
      if(item[:topping], do: "Farcitura stimata"),
      if(item[:estimated_pack], do: "Formato sconosciuto · porzione stimata"),
      if(v["low"] && v["low"] < v["high"],
        do: "#{n(v["kcal"])} kcal (#{n(v["low"])}–#{n(v["high"])})",
        else: "#{n(v["kcal"])} kcal"
      ),
      if(v["protein"] >= 1, do: "#{n(v["protein"])} g di proteine")
    ]
    |> Enum.filter(& &1)
    |> Enum.join(", ")
  end

  defp note(%{type: :weight}, _), do: "Va in Peso e andamento"
  defp note(%{type: :gone, left: left}, _) when left > 0, do: "Tolgo da casa solo questa parte"
  defp note(%{type: :gone}, _), do: "Lo tolgo da casa. Se serve, torna in lista da solo"

  # A new sentence forgets the code: it goes with the words it was read for.
  defp note(%{type: :bought, qty: nil} = item, a) do
    again = if is_map_key(a.swaps, item.n), do: ", poi ridammi il codice a barre"
    "Scrivi nella frase la quantità in #{stock_unit("base", nil, a.foods[item.food])}#{again}."
  end

  defp note(%{type: :bought}, _), do: "Lo aggiungo in casa"
  defp note(%{type: :list}, _), do: "Lo metto nella lista della spesa"
  defp note(%{type: :out}, _), do: "Tolgo il piatto e la spesa di quel pasto"
  defp note(%{type: :skip}, _), do: "Quel pasto non conta, gli altri restano"
  defp note(%{type: :eaten}, _), do: "Aggiorno le scorte"
  defp note(%{type: :time}, _), do: "Se il piatto è più lungo, lo cambio"
  defp note(%{refused: true}, _), do: "Se non l’hai mangiato, non serve segnarlo"
  defp note(%{type: :unknown}, _), do: "Non la conosco"

  defp band(%{type: :food, food: id}, a) when is_binary(id), do: Bands.info(a.foods[id]).band

  defp band(%{type: type, food: id}, a) when type in [:gone, :bought] and is_binary(id),
    do: Bands.info(a.foods[id]).band

  defp band(%{type: :food}, _), do: "C"
  defp band(_, _), do: nil

  defp choice_key({:common, entry}), do: "common:" <> entry["name"]
  defp choice_key({:product, food}), do: "product:" <> food["id"]

  defp provenance(%{source: "stima AI"}), do: "Stima AI"
  defp provenance(%{source: "stima"}), do: "Stima locale"
  defp provenance(%{source: "scheda"}), do: "Scheda prodotto"
  defp provenance(_), do: "Scritto da te"

  defp dose_source(%{adjusted: true}), do: " · Dose modificata"

  defp dose_source(%{clause: clause} = item) when is_binary(clause) do
    case Happened.quantity(clause) do
      {_, qty, _} when is_number(qty) ->
        if abs(qty - (item[:serving_size] || 0) * item.factor) < 0.01, do: " · Dose indicata"

      _ ->
        nil
    end
  end

  defp dose_source(_), do: nil

  defp save_label(%{future: true, later_today: true}), do: "Salva per dopo"

  defp save_label(%{future: true, date: date, today: today}),
    do: "Salva per " <> said(date, today)

  defp save_label(%{recall: {:edit, _}}), do: "Salva modifiche"
  defp save_label(%{impact: nil}), do: "Aggiungi"
  defp save_label(%{slot: nil}), do: "Registra in più"
  defp save_label(%{impact: impact}), do: "Sostituisci " <> String.downcase(impact.previous.title)

  # What is already logged on that day, next to the meal it would replace.
  defp replaced(a), do: a.slot && Board.meal(%{a | body: a.working}, a.date, a.slot).name
  defp today_extras(a), do: Extras.on(a.body, a.date)
end
