defmodule DispensaWeb.ChangesLive do
  use Phoenix.LiveView

  alias Dispensa.{Discovery, Interview, Kitchen, MealChanges, Planner, Profile}
  alias DispensaWeb.Auth

  import DispensaWeb.Display,
    only: [
      fmt: 1,
      today_in_rome: 0,
      dayname: 1,
      datelabel: 1,
      slotname: 1,
      nutrition: 1,
      sorted: 1
    ]

  @impl true
  def mount(params, session, socket) do
    with {:ok, scope} <- Auth.kitchen(session),
         doc = Kitchen.load(scope),
         false <- Profile.onboarding?(scope, doc.body) do
      today = today_in_rome()
      monday = Date.beginning_of_week(today)

      date =
        if params["day"] in ~w(0 1 2 3 4 5 6),
          do: Date.add(monday, String.to_integer(params["day"])),
          else: today

      {:ok,
       socket
       |> assign(
         session: session,
         scope: scope,
         doc: doc,
         date: date,
         monday: monday,
         recipes: Map.merge(Kitchen.catalog("recipes"), doc.body["recipes"]),
         foods: Discovery.for_kitchen(Discovery.snapshot().foods, doc.body),
         ai: Interview.available?(),
         voice: false,
         busy: false,
         revision: 0,
         message: "",
         preview: nil
       )
       |> select_meal(date, "lunch")
       |> allow_upload(:voice,
         accept: ~w(.wav),
         max_entries: 1,
         max_file_size: 1_920_044,
         auto_upload: true,
         progress: &upload/3
       )}
    else
      true -> {:ok, redirect(socket, to: "/profilo")}
      :error -> {:ok, redirect(socket, to: "/login")}
    end
  end

  defp select_meal(s, date, preferred) do
    a = s.assigns
    meals = Kitchen.meals(a.doc.body, Kitchen.week_id(date))
    day = Date.day_of_week(date) - 1

    pending =
      for slot <- Kitchen.slots(), m = meals[Kitchen.key({day, slot})], !m["done"], do: {slot, m}

    {slot, meal} = List.keyfind(pending, preferred, 0, List.first(pending, {nil, nil}))
    items = if meal, do: Kitchen.items(meal, a.recipes), else: %{}

    assign(s,
      date: date,
      slot: slot,
      pending: pending,
      items: items,
      preview: nil,
      from: List.first(Map.keys(items)),
      to: nil
    )
  end

  @impl true
  def handle_event(event, p, socket) do
    a = socket.assigns

    cond do
      Auth.kitchen(a.session) != {:ok, a.scope} ->
        {:noreply, redirect(socket, to: "/login")}

      Kitchen.week_id(today_in_rome()) != Kitchen.week_id(a.date) ->
        {:noreply, redirect(socket, to: "/correzioni")}

      a.busy ->
        {:noreply, socket}

      true ->
        {:noreply, act(event, p, clear_flash(socket), a)}
    end
  end

  defp act("select", %{"day" => d} = p, s, a) when d in ~w(0 1 2 3 4 5 6) do
    s
    |> select_meal(Date.add(a.monday, String.to_integer(d)), p["slot"])
    |> assign(message: "", revision: a.revision + 1)
  end

  defp act("compose", %{"message" => text}, s, _) when is_binary(text),
    do: assign(s, message: String.slice(text, 0, 300), preview: nil)

  defp act("ingredients", %{"from" => from, "to" => to}, s, a) do
    if a.items[from] && (to == "" || a.foods[to]) do
      assign(s, from: from, to: if(to != "", do: to), preview: nil)
    else
      s
    end
  end

  defp act("preview", p, s, a) do
    params = Map.put(p, "slot", a.slot)

    case MealChanges.preview(a.doc.body, a.date, a.foods, a.recipes, params) do
      {:ok, draft} -> assign(s, preview: draft)
      {:error, reason} -> s |> assign(preview: nil) |> put_flash(:error, reason)
    end
  end

  defp act("cancel", _, s, _), do: assign(s, preview: nil)

  defp act("confirm", %{"apply" => "yes"} = p, s, %{preview: %{} = draft} = a) do
    remember = p["remember"] == "yes" and draft.portion != nil
    next = MealChanges.apply_preview(a.doc.body, draft, remember)

    save(
      s,
      next,
      if(remember,
        do: "Pasto aggiornato e porzione abituale salvata.",
        else: "Menù aggiornato per il giorno selezionato."
      )
    )
  end

  defp act("forget", %{"id" => id}, s, a) do
    if a.doc.body["habitual_portions"][id] do
      save(
        s,
        update_in(a.doc.body, ["habitual_portions"], &Map.delete(&1, id)),
        "Porzione dimenticata. Il menù resta invariato."
      )
    else
      s
    end
  end

  defp act("consent", %{"share" => "yes"}, s, %{ai: true}), do: assign(s, voice: true)
  defp act("mute", _, s, _), do: assign(s, voice: false)

  defp act("voice-change", _, s, a) do
    Enum.reduce(a.uploads.voice.entries, s, fn e, acc ->
      if e.valid? and a.voice do
        acc
      else
        acc
        |> cancel_upload(:voice, e.ref)
        |> put_flash(:error, "Registra un vocale di massimo 60 secondi.")
      end
    end)
  end

  defp act(_, _, s, _), do: s

  defp save(s, body, message) do
    a = s.assigns

    case Kitchen.save(a.doc, body) do
      {:ok, doc} ->
        s
        |> assign(doc: doc, message: "", revision: a.revision + 1)
        |> select_meal(a.date, a.slot)
        |> put_flash(:info, message)

      :stale ->
        s
        |> put_flash(:error, "Menù modificato altrove. Controlla di nuovo prima di confermare.")
        |> redirect(to: "/correzioni?day=#{Date.day_of_week(a.date) - 1}")

      _ ->
        put_flash(s, :error, "Salvataggio non riuscito. Riprova.")
    end
  end

  defp upload(:voice, entry, s) do
    a = s.assigns

    cond do
      !entry.done? ->
        {:noreply, s}

      !a.voice or a.busy or a.preview != nil or Auth.kitchen(a.session) != {:ok, a.scope} ->
        {:noreply, cancel_upload(s, :voice, entry.ref)}

      true ->
        scope = a.scope
        mime = entry.client_type

        case consume_uploaded_entry(s, entry, fn %{path: path} -> {:ok, File.read(path)} end) do
          {:ok, bytes} ->
            {:noreply,
             s
             |> assign(busy: true)
             |> start_async(:voice, fn -> Interview.transcribe(scope, bytes, mime) end)}

          _ ->
            {:noreply, put_flash(s, :error, "Audio non disponibile. Riprova.")}
        end
    end
  end

  @impl true
  def handle_async(:voice, outcome, s) do
    s = assign(s, busy: false)
    a = s.assigns

    case outcome do
      {:ok, {:ok, text}} when is_binary(text) ->
        draft = String.trim(a.message <> " " <> text)

        if String.length(draft) <= 300 do
          {:noreply, assign(s, message: draft, revision: a.revision + 1, preview: nil)}
        else
          {:noreply, put_flash(s, :error, "Testo troppo lungo. Prova con una frase più breve.")}
        end

      {:ok, {:error, msg}} when is_binary(msg) ->
        {:noreply, put_flash(s, :error, msg)}

      _ ->
        {:noreply,
         put_flash(s, :error, "Trascrizione non disponibile. Puoi digitare la correzione.")}
    end
  end
end
