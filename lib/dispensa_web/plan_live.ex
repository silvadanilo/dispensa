defmodule DispensaWeb.PlanLive do
  @moduledoc """
  The plan in use, and the way to decide one without the consultation. A new
  plan is always shown first and changes the menus only when it is accepted.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display, only: [n: 1, datelabel: 1]
  import DispensaWeb.Parts
  import DispensaWeb.PlanParts
  alias Dispensa.{Consultation, Kitchen, Plan, Progress}
  alias DispensaWeb.Board

  @edits %{"mano" => :mano, "concordati" => :concordati}

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     Board.open(socket,
       page_title: "Il piano",
       edit: nil,
       draft: nil,
       form: nil,
       fields: %{},
       ai: Consultation.available?()
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    a = socket.assigns
    edit = @edits[params["modifica"]] || if(a.ready, do: nil, else: :mano)

    {:noreply,
     assign(socket,
       edit: edit,
       draft: nil,
       form: a.body["plan"],
       fields: known(a)
     )}
  end

  @impl true
  def load(socket) do
    body = socket.assigns.body
    assign(socket, ready: Plan.ready?(body), plan: body["plan"])
  end

  # What was already said, here or in the conversation, is not asked again.
  defp known(a) do
    talk = Consultation.load(a.scope).body["fields"] || %{}
    fields = Map.merge(talk, a.body["profile"] || %{})
    weight = Progress.latest(a.body)
    if weight, do: Map.put(fields, "weight", weight), else: fields
  end

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  defp act("draft-plan", params, s, %{edit: edit} = a) when edit in [:mano, :concordati] do
    fields = if edit == :mano, do: Plan.fields(params), else: a.fields
    s = assign(s, fields: fields, form: Map.merge(a.form || %{}, Plan.typed(params)))

    result =
      if edit == :mano,
        do: Plan.from_form(params, fields, a.plan),
        else: Plan.agreed(params, a.plan)

    case result do
      {:ok, plan, notes} ->
        notes = notes ++ Plan.ungranted(plan, a.foods)
        assign(s, draft: %{plan: plan, notes: notes, fields: fields})

      {:error, message} ->
        put_flash(s, :error, message)
    end
  end

  defp act("back-to-form", _, s, _), do: assign(s, draft: nil)

  defp act("accept", _, s, %{draft: %{plan: plan, fields: fields}} = a) do
    source = if a.edit == :concordati, do: "concordato", else: "manuale"

    body =
      a.body
      |> Plan.accept(plan, fields, a.today, source)
      |> Kitchen.restart(a.today)

    s = Board.save(s, body)
    if Board.saved?(s), do: push_navigate(s, to: "/settimana?piano=nuovo"), else: s
  end

  defp act("erase", _, s, a) do
    :ok = Consultation.delete(a.scope)
    body = Map.drop(a.body, ~w(profile progress plans))

    body =
      if body["plan"],
        do: update_in(body, ["plan"], &Map.merge(&1, %{"why" => "", "tips" => []})),
        else: body

    Board.save(s, body,
      message: "Dati personali, misure e conversazione eliminati. Il piano resta in uso.",
      assign: [sheet: nil, fields: %{}]
    )
  end

  defp act("sheet", %{"name" => "erase"}, s, _), do: assign(s, sheet: "erase")
  defp act(_, _, s, _), do: s

  # --------------------------------------------------------------- template

  defp source(%{"source" => "consulenza"}), do: "Deciso con il consulente"
  defp source(%{"source" => "andamento"}), do: "Corretto in base al peso"
  defp source(%{"source" => "concordato"}), do: "Valori concordati"
  defp source(_), do: "Scritto a mano"

  defp day(iso), do: iso |> Date.from_iso8601!() |> datelabel()
end
