defmodule DispensaWeb.ConsultationLive do
  @moduledoc """
  The first screen of a new kitchen, and the place to come back to: a
  conversation that ends with a plan. Accepting it composes the menus.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display, only: [datelabel: 1]
  import DispensaWeb.Parts
  import DispensaWeb.PlanParts
  alias Dispensa.{AiAccess, Consultation, Kitchen, Plan}
  alias DispensaWeb.{Auth, Board}

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.scope
    if connected?(socket), do: Consultation.subscribe(scope)

    {:ok,
     socket
     |> assign(
       page_title: "Consulenza",
       ai: Consultation.available?(),
       talk: Consultation.load(scope),
       busy: nil,
       failed: nil,
       input: "",
       revision: 0
     )
     |> allow_upload(:voice,
       accept: ~w(.wav),
       max_entries: 1,
       max_file_size: 1_920_044,
       auto_upload: true,
       progress: &upload/3
     )
     |> Board.open()
     |> resume()}
  end

  @impl true
  def load(socket), do: assign(socket, ready: Plan.ready?(socket.assigns.body))

  # The page may have been closed while the answer was being written.
  defp resume(socket) do
    body = socket.assigns.talk.body

    cond do
      not Consultation.waiting?(body) ->
        socket

      Consultation.pending?(body, System.system_time(:second)) and connected?(socket) ->
        Process.send_after(self(), :late, 60_000)
        assign(socket, busy: :elsewhere)

      true ->
        assign(socket, failed: "La risposta non è arrivata. Il tuo messaggio è salvo.")
    end
  end

  # ----------------------------------------------------------------- events

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  defp act("sheet", %{"name" => "options"}, s, _), do: assign(s, sheet: "options")

  defp act("delete", _, s, a) do
    s = if match?({_, _}, a.busy), do: cancel_async(s, a.busy), else: s
    :ok = Consultation.delete(a.scope)

    s
    |> assign(
      talk: Consultation.load(a.scope),
      busy: nil,
      failed: nil,
      input: "",
      revision: a.revision + 1,
      sheet: nil
    )
    |> put_flash(:info, "Conversazione eliminata.")
  end

  defp act(_, _, s, %{busy: busy}) when not is_nil(busy), do: s
  defp act(_, _, s, %{ai: false}), do: s

  defp act("start", %{"share" => "yes"} = params, s, a) do
    body =
      a.talk.body
      |> Consultation.put_fields(Plan.fields(params))
      |> Map.put("consent_on", Date.to_iso8601(a.today))

    keep(s, body)
  end

  defp act("start", _, s, _),
    do:
      put_flash(s, :error, "Per parlare con il consulente serve il consenso all’invio dei dati.")

  defp act("compose", %{"text" => text}, s, _) when is_binary(text),
    do: assign(s, input: String.slice(text, 0, 2000))

  defp act("say", %{"text" => text}, s, a) when is_binary(text) do
    with true <- open?(a.talk.body),
         {:ok, body} <- Consultation.add_user(a.talk.body, text) do
      s = keep(s, body)

      if Board.saved?(s),
        do: s |> assign(input: "", revision: a.revision + 1) |> ask(),
        else: s
    else
      {:error, message} -> put_flash(s, :error, message)
      false -> s
    end
  end

  defp act("retry", _, s, a) do
    if Consultation.waiting?(a.talk.body) and open?(a.talk.body) do
      s = keep(s, Map.put(a.talk.body, "asked_at", System.system_time(:second)))
      if Board.saved?(s), do: ask(s), else: s
    else
      s
    end
  end

  defp act("accept", _, s, a) do
    case Consultation.proposal(a.talk.body) do
      %{"plan" => plan} ->
        body =
          a.body
          |> Plan.accept(plan, a.talk.body["fields"], a.today, "consulenza")
          |> Kitchen.restart(a.today)

        s = Board.save(s, body)

        if Board.saved?(s) do
          s
          |> keep(Consultation.accepted(a.talk.body, a.today))
          |> push_navigate(to: "/settimana?piano=nuovo")
        else
          s
        end

      _ ->
        s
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

  defp open?(body), do: body["caution"] != true and is_binary(body["consent_on"])

  # Every step is saved at once: closing the page loses nothing.
  defp keep(s, body) do
    case Consultation.save(s.assigns.talk, body) do
      {:ok, talk} ->
        assign(s, talk: talk, failed: nil)

      _ ->
        s
        |> assign(talk: Consultation.load(s.assigns.scope))
        |> put_flash(:error, "La conversazione è cambiata in un’altra scheda. Riprova.")
    end
  end

  defp ask(s) do
    %{scope: scope, talk: talk, body: body, foods: foods, today: today} = s.assigns
    work(s, :reply, fn -> Consultation.answer(scope, talk, body, foods, today) end)
  end

  # Paid requests run in a supervised task: closing the page never cancels the
  # settlement, and the answer is saved anyway.
  defp work(s, kind, fun) do
    key = {kind, make_ref()}
    s |> assign(busy: key, failed: nil) |> start_async(key, fn -> AiAccess.run(fun) end)
  end

  defp upload(:voice, entry, s) do
    a = s.assigns

    cond do
      not entry.done? ->
        {:noreply, s}

      not is_nil(a.busy) or not open?(a.talk.body) or not Auth.session_alive?(a.auth) ->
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
        {:reply, {:ok, {:ok, talk}}} ->
          assign(s, talk: talk, failed: nil)

        {:audio, {:ok, {:ok, text}}} ->
          input = String.slice(String.trim("#{a.input} #{text}"), 0, 2000)
          assign(s, input: input, revision: a.revision + 1)

        {:reply, {:ok, {:error, message}}} ->
          assign(s, failed: message)

        {:audio, {:ok, {:error, message}}} ->
          put_flash(s, :error, message)

        {:reply, _} ->
          assign(s, failed: "Il servizio non risponde. Il tuo messaggio è salvo.")

        _ ->
          put_flash(s, :error, "Trascrizione non riuscita. Riprova o scrivi.")
      end

    {:noreply, s}
  end

  @impl true
  def handle_info({:consultation, version}, s) do
    if version > s.assigns.talk.version or s.assigns.busy == :elsewhere do
      talk = Consultation.load(s.assigns.scope)
      busy = if s.assigns.busy == :elsewhere, do: nil, else: s.assigns.busy
      {:noreply, assign(s, talk: talk, busy: busy, failed: nil)}
    else
      {:noreply, s}
    end
  end

  def handle_info(:late, %{assigns: %{busy: :elsewhere}} = s) do
    s = assign(s, busy: nil, talk: Consultation.load(s.assigns.scope))
    {:noreply, resume_late(s)}
  end

  def handle_info(_, s), do: {:noreply, s}

  defp resume_late(s) do
    if Consultation.waiting?(s.assigns.talk.body),
      do: assign(s, failed: "La risposta non è arrivata. Il tuo messaggio è salvo."),
      else: s
  end

  # --------------------------------------------------------------- template

  defp stage(a) do
    cond do
      a.talk.body["consent_on"] -> :talk
      true -> :welcome
    end
  end

  defp chips(a) do
    last = List.last(a.talk.body["messages"])

    cond do
      a.busy || a.failed || a.talk.body["caution"] -> []
      last["role"] != "assistant" -> []
      true -> last["chips"] || []
    end
  end

  # Only the last proposal can become the plan in use.
  defp latest?(a, message),
    do:
      is_map(message["plan"]) and message == Consultation.proposal(a.talk.body) and
        is_nil(message["accepted_on"])

  defp budget(scope) do
    case AiAccess.remaining(scope) do
      n when n < 10_000_000 -> "quasi niente"
      n -> "#{div(n, 1_000_000_000)},#{pad(div(rem(n, 1_000_000_000), 10_000_000))} USD"
    end
  end

  defp pad(n), do: n |> to_string() |> String.pad_leading(2, "0")
end
