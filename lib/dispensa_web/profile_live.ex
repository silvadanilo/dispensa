defmodule DispensaWeb.ProfileLive do
  use Phoenix.LiveView

  alias Dispensa.{AiAccess, Discovery, Interview, Kitchen, Profile, Progress, Stores}
  alias DispensaWeb.Auth

  import DispensaWeb.Display,
    only: [fmt: 1, today_in_rome: 0, flash_banner: 1, app_header: 1, leave_message: 0]

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.scope
    doc = Kitchen.load(scope)

    {:ok,
     socket
     |> assign(
       page_title: "Profilo",
       doc: doc,
       today: today_in_rome(),
       ai: Interview.available?(),
       budget: budget(scope),
       env_key: AiAccess.environment?(),
       first: Profile.onboarding?(scope, doc.body),
       caution: false,
       fields: Profile.current(doc.body),
       stage: :start,
       estimate: nil,
       review: nil,
       messages: [],
       consent: false,
       busy: nil,
       input: "",
       revision: 0
     )
     |> allow_upload(:voice,
       accept: ~w(.wav),
       max_entries: 1,
       max_file_size: 1_920_044,
       auto_upload: true,
       progress: &upload/3
     )}
  end

  @impl true
  def handle_event(name, params, socket) do
    s = socket |> clear_flash() |> assign(:today, today_in_rome())
    {:noreply, act(name, params, s, s.assigns)}
  end

  defp act("clear-chat", _, s, a) do
    s = if a.busy, do: cancel_async(s, a.busy), else: s

    s =
      Enum.reduce(a.uploads.voice.entries, s, fn e, acc -> cancel_upload(acc, :voice, e.ref) end)

    s
    |> assign(
      messages: [],
      budget: budget(a.scope),
      consent: false,
      busy: nil,
      input: "",
      fields: Profile.current(a.doc.body),
      estimate: nil,
      review: nil,
      stage: :start
    )
    |> put_flash(:info, "Conversazione e bozza eliminate da Dispensa.")
  end

  defp act("dismiss", _, s, _), do: s
  defp act(_, _, s, %{busy: task}) when not is_nil(task), do: s
  defp act("start", _, s, _), do: assign(s, stage: :start)
  defp act("manual", _, s, _), do: assign(s, stage: :manual)
  defp act("edit", _, s, %{caution: false}), do: assign(s, stage: :edit)

  defp act("chat", _, s, %{caution: false, ai: true, consent: ok}),
    do: assign(s, budget: budget(s.assigns.scope), stage: if(ok, do: :chat, else: :consent))

  defp act("consent", %{"share" => "yes", "adult" => "yes"}, s, %{
         stage: :consent,
         ai: true,
         caution: false
       }) do
    assign(s, consent: true, stage: :chat)
  end

  defp act("consent", _, s, _),
    do: put_flash(s, :error, "Conferma entrambe le caselle o scegli la compilazione manuale.")

  defp act("compose", %{"message" => text}, s, %{stage: :chat}) when is_binary(text),
    do: assign(s, input: String.slice(text, 0, 2000))

  defp act("ask", %{"message" => text}, s, %{stage: :chat, consent: true, caution: false} = a)
       when is_binary(text) do
    text = String.trim(text)

    if String.length(text) in 1..2000 do
      scope = a.scope
      messages = a.messages ++ [%{"role" => "user", "content" => text}]
      fields = a.fields
      estimate = a.estimate

      s
      |> assign(messages: messages, input: "", revision: a.revision + 1)
      |> work(:chat, fn -> Interview.chat(scope, messages, fields, estimate) end)
    else
      put_flash(s, :error, "Scrivi un messaggio di massimo 2.000 caratteri.")
    end
  end

  defp act("voice-change", _, s, a) do
    Enum.reduce(a.uploads.voice.entries, s, fn e, acc ->
      if e.valid?,
        do: acc,
        else:
          acc
          |> cancel_upload(:voice, e.ref)
          |> put_flash(
            :error,
            "Registra un vocale di massimo 60 secondi. Se il problema persiste, ricarica la pagina."
          )
    end)
  end

  defp act("estimate", params, s, %{stage: :edit, caution: false}) do
    fields = Profile.from_form(params)

    case Profile.proposal(fields, params["eligible"]) do
      {:ok, result} -> assign(s, fields: fields, estimate: result, review: nil, stage: :proposal)
      {:error, reason} -> put_flash(s, :error, reason)
    end
  end

  defp act("proposal", _, s, %{estimate: result, caution: false}) when is_map(result),
    do: assign(s, stage: :proposal)

  defp act("review", _, s, %{
         stage: :proposal,
         consent: true,
         ai: true,
         caution: false,
         review: nil,
         estimate: %{} = estimate,
         messages: messages,
         fields: fields,
         scope: scope
       }) do
    work(s, :review, fn -> Interview.review(scope, messages, fields, estimate) end)
  end

  defp act("confirm", %{"confirm" => "yes"} = p, s, %{stage: :proposal, caution: false} = a) do
    case Profile.confirm(a.doc.body, a.fields, a.estimate, p, a.today) do
      {:ok, body} -> save_plan(s, body, p)
      {:error, reason} -> put_flash(s, :error, reason)
    end
  end

  defp act("confirm", _, s, _),
    do: put_flash(s, :error, "Controlla e conferma la proposta prima di salvarla.")

  defp act("manual-targets", p, s, %{stage: :manual} = a) do
    case Profile.manual(a.doc.body, p) do
      {:ok, body} -> save_plan(s, body, p)
      {:error, msg} -> put_flash(s, :error, msg)
    end
  end

  defp act("follow-up", _, s, %{stage: :start, ai: true, caution: false} = a) do
    body = a.doc.body

    if body["profile"] && a.input == "" do
      trend = Progress.trend(body, a.today)

      recent =
        for date <- Date.range(Date.add(a.today, -13), a.today),
            reading = get_in(body, ["progress", Date.to_iso8601(date)]),
            do: reading

      kg = if Enum.any?(recent, &is_number(&1["weight"])), do: Progress.latest(body)
      hunger = for %{"hunger" => level} <- recent, do: level
      energy = for %{"energy" => level} <- recent, do: level

      parts = [
        "Vorrei rivedere le mie abitudini.",
        "Ho compilato #{length(recent)} rilevazioni in 14 giorni.",
        if(kg, do: "Ultimo peso del periodo: #{fmt(kg)} kg."),
        "Pesate: #{trend.recent.count} negli ultimi sette giorni e #{trend.previous.count} nei sette precedenti.",
        if(trend.delta,
          do: "Variazione del peso medio: #{if trend.delta > 0, do: "+"}#{fmt(trend.delta)} kg.",
          else: "Pesate insufficienti per confrontare le medie."
        ),
        if(hunger != [],
          do:
            "Fame alta: #{Enum.count(hunger, &(&1 == "high"))} su #{length(hunger)} rilevazioni."
        ),
        if(energy != [],
          do:
            "Energia bassa: #{Enum.count(energy, &(&1 == "low"))} su #{length(energy)} rilevazioni."
        ),
        "Quali aspetti della giornata dovrei ricontrollare?"
      ]

      text = parts |> Enum.reject(&is_nil/1) |> Enum.join(" ")

      s
      |> assign(input: text, revision: a.revision + 1)
      |> then(&act("chat", %{}, &1, &1.assigns))
    else
      act("chat", %{}, s, a)
    end
  end

  defp act("record-progress", p, s, %{stage: :start} = a) do
    case Progress.record(a.doc.body, a.today, p) do
      {:ok, body} -> save(s, body, "Rilevazione salvata. Gli obiettivi restano invariati.")
      {:error, msg} -> put_flash(s, :error, msg)
    end
  end

  defp act("review-progress", _, s, %{stage: :start, caution: false} = a) do
    fields = Profile.current(a.doc.body)
    weight = Progress.latest(a.doc.body) || fields["weight"]
    assign(s, stage: :edit, fields: Map.put(fields, "weight", weight), estimate: nil, review: nil)
  end

  defp act("erase-profile", %{"erase" => "yes"}, s, %{stage: :start} = a) do
    body = Map.drop(a.doc.body, ["profile", "progress"])

    s
    |> assign(
      messages: [],
      input: "",
      fields: Profile.current(body),
      estimate: nil,
      review: nil,
      consent: false
    )
    |> save(body, "Profilo e rilevazioni eliminati. Restano i tuoi obiettivi e il diario.")
  end

  defp act(_, _, s, _), do: s

  defp save_plan(s, body, p) do
    a = s.assigns
    today = today_in_rome()
    week = Kitchen.week_id(today)

    body =
      if a.first or p["apply"] == "yes" do
        foods = Discovery.for_kitchen(Discovery.snapshot().foods, body)
        recipes = Map.merge(Kitchen.catalog("recipes"), body["recipes"])

        # A profile sets the fallback only. Preserve recurring times and dated exceptions.
        {:ok, next} = Kitchen.generate(body, week, foods, recipes, :all, today)

        next
      else
        body
      end

    save(s, body, "Obiettivi salvati.", true)
  end

  defp save(s, body, message, done \\ false) do
    case Kitchen.save(s.assigns.doc, body) do
      {:ok, doc} ->
        socket = s |> assign(doc: doc) |> put_flash(:info, message)
        if done, do: redirect(socket, to: "/"), else: socket

      :stale ->
        s
        |> put_flash(
          :error,
          "Profilo cambiato su un altro dispositivo. Controlla i dati e riprova."
        )
        |> push_navigate(to: "/profilo")

      _ ->
        put_flash(s, :error, "Salvataggio non riuscito.")
    end
  end

  defp upload(:voice, entry, socket) do
    a = socket.assigns

    cond do
      not entry.done? ->
        {:noreply, socket}

      a.stage != :chat or !a.consent or a.caution or !is_nil(a.busy) or
          not Auth.session_alive?(a.auth) ->
        {:noreply, cancel_upload(socket, :voice, entry.ref)}

      true ->
        data =
          consume_uploaded_entry(socket, entry, fn %{path: path} -> {:ok, File.read(path)} end)

        mime = entry.client_type
        scope = a.scope

        case data do
          {:ok, binary} ->
            {:noreply, work(socket, :audio, fn -> Interview.transcribe(scope, binary, mime) end)}

          _ ->
            {:noreply, put_flash(socket, :error, "Audio non disponibile. Riprova.")}
        end
    end
  end

  # Run billable AI requests in an unlinked supervised task so closing the tab
  # or clearing the chat never cancels reservation settlement.
  defp work(s, kind, fun) do
    key = {kind, make_ref()}
    s |> assign(busy: key) |> start_async(key, fn -> AiAccess.run(fun) end)
  end

  @impl true
  def handle_async(key, _, %{assigns: %{busy: busy}} = s) when key != busy, do: {:noreply, s}

  def handle_async({kind, _}, outcome, s) do
    s = assign(s, busy: nil, budget: budget(s.assigns.scope))
    a = s.assigns

    socket =
      case {kind, outcome} do
        {:review, {:ok, {:ok, %{"caution" => true} = warning}}} ->
          messages = a.messages ++ [%{"role" => "assistant", "content" => warning["reply"]}]
          assign(s, messages: messages, stage: :chat, caution: true, estimate: nil, review: nil)

        {:review, {:ok, {:ok, review}}} ->
          assign(s, review: review)

        {:chat, {:ok, {:ok, response}}} ->
          messages = a.messages ++ [%{"role" => "assistant", "content" => response["reply"]}]
          fields = Profile.merge_fields(a.fields, response["fields"])

          caution =
            response["caution"] == true or
              (is_number(fields["age"]) and (fields["age"] < 19 or fields["age"] > 64))

          assign(s,
            fields: fields,
            messages: messages,
            review: nil,
            caution: caution,
            estimate: if(fields == a.fields and !caution, do: a.estimate)
          )

        {:audio, {:ok, {:ok, text}}} ->
          assign(s,
            input: String.slice(String.trim(a.input <> " " <> text), 0, 2000),
            revision: a.revision + 1
          )

        {_, {:ok, {:error, message}}} ->
          failed(s, kind, message)

        _ ->
          failed(s, kind, "Servizio temporaneamente non disponibile. Riprova o continua a mano.")
      end

    {:noreply, socket}
  end

  defp failed(s, :chat, message) do
    {last, rest} = List.pop_at(s.assigns.messages, -1)

    s
    |> assign(messages: rest, input: last["content"], revision: s.assigns.revision + 1)
    |> put_flash(:error, message)
  end

  defp failed(s, _, message), do: put_flash(s, :error, message)

  defp budget(scope) do
    case AiAccess.remaining(scope) do
      0 ->
        "0,00"

      n when n < 1_000_000 ->
        "meno di 0,001"

      n ->
        fraction = div(rem(n, 1_000_000_000), 1_000_000)
        "#{div(n, 1_000_000_000)},#{String.pad_leading(to_string(fraction), 3, "0")}"
    end
  end

  defp options("sex"), do: [{"female", "Femminile"}, {"male", "Maschile"}]

  defp options("activity"),
    do: [
      {"sedentary", "Sedentaria"},
      {"light", "Poco attiva"},
      {"moderate", "Attiva"},
      {"high", "Molto attiva"}
    ]

  defp options("goal"),
    do: [
      {"lose", "Perdere peso"},
      {"maintain", "Mantenere il peso"},
      {"gain", "Aumentare di peso"}
    ]

  defp options("mode"),
    do: [
      {"any", "Tempo variabile"},
      {"instant", "Scaldo o assemblo"},
      {"express", "Fino a 5 min attivi"},
      {"cook", "Ho tempo per cucinare"}
    ]

  defp label(k, v), do: List.keyfind(options(k), v, 0, {nil, "Da definire"}) |> elem(1)

  @macros [
    {"kcal", "Energia", "kcal"},
    {"protein", "Proteine", "g"},
    {"carbs", "Carboidrati", "g"},
    {"fat", "Grassi", "g"}
  ]
  defp macros, do: @macros
  defp names, do: [{"age", "Età", "anni"}, {"height", "Altezza", "cm"}, {"weight", "Peso", "kg"}]
end
