defmodule DispensaWeb.HappenedLive do
  @moduledoc """
  The plus button: «Cosa è successo?». One line, written or dictated, shown back
  as the changes it will make. Nothing is saved before «Aggiungi».
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display
  import DispensaWeb.Parts
  alias Dispensa.{AiAccess, Bands, Consultation, Extras, Happened, Kitchen}
  alias DispensaWeb.{Auth, Board, TodayLive}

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
       factors: %{},
       known: %{},
       estimate: nil,
       preview: :local,
       form: nil,
       busy: nil,
       ai: ai,
       # The voice needs the same consent as the consultation.
       voice: ai and is_binary(Consultation.load(scope).body["consent_on"])
     )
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
           true <- Date.diff(date, today) in -366..6 do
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
     |> Board.reload()}
  end

  # ------------------------------------------------------------------ load

  @impl true
  def load(socket) do
    a = socket.assigns
    listed = for row <- Board.basket(a).rows, do: row.id
    ctx = %{foods: a.foods, body: a.body, today: a.today, hour: hour(), listed: listed}
    estimate = if a.preview == :ai, do: a.estimate
    read = Happened.read(a.text, ctx, known: a.known, estimate: estimate)
    items = Enum.map(read.items, &scale(&1, a))
    date = if read.date == a.today, do: a.day || a.today, else: read.date
    open = Happened.open_slots(a.body, date, a.recipes)

    choice = a.chosen || read.slot
    slot = if choice in open, do: choice

    assign(socket, items: items, date: date, slot: slot, open: open)
  end

  # Editing a serving in one preview leaves the other preview as it was.
  defp scale(%{type: :food} = item, a) do
    factor = Map.get(a.factors, {a.preview, item.n, item.name}, 1)
    %{item | factor: item.factor * factor, amount: scaled_amount(item.amount, factor)}
  end

  defp scale(item, _), do: item

  defp scaled_amount(amount, factor) when factor == 1, do: amount
  defp scaled_amount(amount, factor) when amount in ["", nil], do: "#{fmt(factor)} porzioni"

  defp scaled_amount(amount, factor) do
    case Float.parse(String.replace(amount, ",", ".")) do
      {qty, unit} when unit in [" g", " ml"] and qty > 0 and qty <= 100_000 ->
        "#{fmt(qty * factor)}#{unit}"

      _ ->
        "#{fmt(factor)} × #{amount}"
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
        estimate: nil,
        preview: :local,
        factors: %{},
        form: nil,
        busy: if(match?({:audio, _}, a.busy), do: a.busy)
      )
    end
  end

  defp act("read", %{"text" => text}, s, _), do: s |> edit(text) |> Board.reload()

  defp act("example", %{"text" => text}, s, a),
    do: s |> edit(text) |> assign(revision: a.revision + 1) |> Board.reload()

  defp act("when", params, s, a) do
    chosen = if params["slot"] in ["extra" | Kitchen.slots()], do: params["slot"], else: a.chosen
    day = if params["day"] == "yesterday", do: Date.add(a.today, -1), else: a.day
    day = if params["day"] == "today", do: nil, else: day
    s |> assign(chosen: chosen, day: day) |> Board.reload()
  end

  # Half servings at a time, never to zero.
  defp act("more", %{"row" => row, "dir" => dir}, s, a) do
    item = Enum.find(a.items, &(&1.type == :food and to_string(&1.n) == row))

    if item do
      key = {a.preview, item.n, item.name}
      now = a.factors[key] || 1
      next = if dir == "up", do: now + 0.5, else: max(now - 0.5, 0.5)
      s |> assign(factors: Map.put(a.factors, key, next)) |> Board.reload()
    else
      s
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

    if meal?(s.assigns.items) do
      scope = a.scope
      work(s, :meal, fn -> Happened.estimate_meal(scope, text) end)
    else
      s
    end
  end

  defp act("preview", %{"mode" => mode}, s, %{estimate: items, busy: nil}) when is_list(items) do
    s |> assign(preview: if(mode == "ai", do: :ai, else: :local), form: nil) |> Board.reload()
  end

  defp act("add", _, s, %{busy: nil} = a) do
    ctx = %{date: a.date, slot: a.slot, today: a.today, foods: a.foods, recipes: a.recipes}
    ready = Enum.reject(a.items, &(&1.type == :unknown))

    with [_ | _] <- ready, {:ok, body, said} <- Happened.apply(a.body, ready, ctx) do
      Board.save(s, body,
        message: Enum.join(said, " "),
        undo: true,
        to: back(a, ready)
      )
    else
      [] -> put_flash(s, :error, "Scrivi che cosa è successo, poi lo aggiungo.")
      {:error, message} -> put_flash(s, :error, message)
    end
  end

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
    s |> assign(busy: key) |> start_async(key, fn -> AiAccess.run(fun) end)
  end

  defp upload(:voice, entry, s) do
    a = s.assigns

    cond do
      not entry.done? ->
        {:noreply, s}

      not is_nil(a.busy) or not a.voice or not Auth.session_alive?(a.auth) ->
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

  # ------------------------------------------------------------------ view

  defp examples, do: @examples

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

  defp kcal(items) do
    for item <- items, item.type == :food, reduce: 0 do
      sum -> sum + Happened.values(item)["kcal"]
    end
  end

  defp placement(nil), do: "In più"
  defp placement("lunch"), do: "Al posto del pranzo"
  defp placement(slot), do: "Al posto della #{String.downcase(slotname(slot))}"

  defp title(%{type: :food} = item, _), do: join(item.name, item.amount)
  defp title(%{type: :weight, kg: kg}, _), do: "Peso: #{fmt(kg)} kg"
  defp title(%{type: :gone, name: name}, _), do: "#{name}: finito"
  defp title(%{type: :list, name: name}, _), do: "#{name}: da comprare"

  defp title(%{type: :bought, qty: nil} = item, _), do: item.name

  defp title(%{type: :bought} = item, a),
    do: "#{item.name}: #{stock_text(item.qty, a.foods[item.food])}"

  defp title(%{type: :out, slot: slot}, a), do: "Mangi fuori, #{meal(slot, a)}"
  defp title(%{type: :skip, slot: slot}, a), do: "Salti il pasto, #{meal(slot, a)}"
  defp title(%{type: :eaten, slot: slot}, a), do: "Mangiato come previsto, #{meal(slot, a)}"
  defp title(%{type: :time} = item, a), do: "#{item.minutes} minuti, #{meal(item.slot, a)}"
  defp title(%{type: :unknown, text: text}, _), do: "«#{text}»"

  defp join(name, amount) when amount in [nil, ""], do: name
  defp join(name, amount), do: "#{name}, #{amount}"
  defp meal(slot, a), do: "#{String.downcase(slotname(slot))} di #{said(a.date, a.today)}"

  defp note(%{type: :food} = item, a) do
    v = Happened.values(item)

    [
      if(item.source == "stima AI" and a.preview == :local, do: "Stima AI"),
      if(v["low"] && v["low"] < v["high"],
        do: "#{n(v["kcal"])} kcal (#{n(v["low"])}–#{n(v["high"])})",
        else: "#{n(v["kcal"])} kcal"
      ),
      if(v["protein"] >= 1, do: "#{n(v["protein"])} g di proteine"),
      if(item.source == "scheda" and (a.body["stock"][item.food] || 0) > 0,
        do: "lo tolgo da casa"
      )
    ]
    |> Enum.filter(& &1)
    |> Enum.join(", ")
  end

  defp note(%{type: :weight}, _), do: "Va in Andamento"
  defp note(%{type: :gone}, _), do: "Lo tolgo da casa. Se serve, torna in lista da solo"

  defp note(%{type: :bought, qty: nil} = item, a),
    do: "Scrivi nella frase la quantità in #{stock_unit("base", nil, a.foods[item.food])}."

  defp note(%{type: :bought}, _), do: "Lo aggiungo in casa"
  defp note(%{type: :list}, _), do: "Lo metto nella lista della spesa"
  defp note(%{type: :out}, _), do: "Tolgo il piatto e la spesa di quel pasto"
  defp note(%{type: :skip}, _), do: "Quel pasto non conta, gli altri restano"
  defp note(%{type: :eaten}, _), do: "Aggiorno le scorte"
  defp note(%{type: :time}, _), do: "Se il piatto è più lungo, lo cambio"
  defp note(%{type: :unknown}, _), do: "Non la conosco"

  defp band(%{type: :food, food: id}, a) when is_binary(id), do: Bands.info(a.foods[id]).band

  defp band(%{type: type, food: id}, a) when type in [:gone, :bought] and is_binary(id),
    do: Bands.info(a.foods[id]).band

  defp band(%{type: :food}, _), do: "C"
  defp band(_, _), do: nil

  # What is already logged on that day, next to the meal it would replace.
  defp replaced(a), do: a.slot && Board.meal(a, a.date, a.slot).name
  defp today_extras(a), do: Extras.on(a.body, a.date)
end
