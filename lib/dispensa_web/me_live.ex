defmodule DispensaWeb.MeLive do
  @moduledoc """
  «Tu»: the index of what concerns the person, with one line that says how each
  thing stands. Nothing is changed here.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display, only: [n: 1, d: 1, shop_name: 1]
  import DispensaWeb.Parts
  alias Dispensa.{Balance, Consultation, Recap}
  alias DispensaWeb.{Board, RecapParts, TrendLive}

  @impl true
  def mount(_params, _session, socket) do
    caution = Consultation.caution?(socket.assigns.scope)
    {:ok, Board.open(socket, page_title: "Tu", caution: caution)}
  end

  @impl true
  def handle_params(_, _uri, socket), do: {:noreply, socket}

  @impl true
  def handle_event(_, _, socket), do: {:noreply, socket}

  @impl true
  def load(%{assigns: a} = socket) do
    recap = Recap.latest(a.body, a.foods, a.recipes, a.today)

    assign(socket,
      recap: recap,
      started?: is_nil(recap) and started?(a),
      weight_line: weight_line(a),
      shops_line: shops_line(a.body["stores"]["preferred"])
    )
  end

  defp weight_line(a) do
    cond do
      match?({:change, _}, TrendLive.proposal(a)) -> "C’è una proposta sul piano"
      trend = Balance.trend(a.body, a.today) -> "#{d(trend.now)} kg, #{TrendLive.pace(trend)}"
      last = List.last(Balance.weights(a.body)) -> "#{d(elem(last, 1))} kg l’ultima volta"
      true -> "Segna il peso quando ti va"
    end
  end

  # Without a summary to show, the page of the week is still worth opening once
  # something of this week is in the diary.
  defp started?(a) do
    monday = Date.beginning_of_week(a.today)
    Recap.week(a.body, a.foods, a.recipes, monday, a.today).logged?
  end

  defp shops_line([]), do: "Nessuno in particolare"
  defp shops_line(shops), do: shops |> Enum.sort() |> Enum.map_join(", ", &shop_name/1)

  @doc "The plan in one line."
  def plan_line(%{"plan" => %{"kcal" => kcal, "protein" => protein}}),
    do: "#{n(kcal)} kcal e #{n(protein)} g di proteine al giorno"

  def plan_line(_), do: "Ancora da decidere"

  @impl true
  def render(assigns) do
    ~H"""
    <.shell active="tu" flash={@flash} undo={@undo && "undo"}>
      <header class="head">
        <h1>Tu</h1>
      </header>
      <RecapParts.card recap={@recap} />
      <nav class="menu" aria-label="Le tue cose">
        <.menu_row :if={@started?} navigate="/riepilogo" title="La tua settimana">
          I giorni già segnati
        </.menu_row>
        <.menu_row navigate="/andamento" title="Peso e andamento">{@weight_line}</.menu_row>
        <.menu_row navigate="/piano" title="Il piano">{plan_line(@body)}</.menu_row>
        <.menu_row navigate="/consulenza" title="Consulenza">
          Riparlane quando cambia qualcosa
        </.menu_row>
        <.menu_row navigate="/gusti" title="I tuoi gusti">
          Che cosa ti va, i dolci, quante novità
        </.menu_row>
        <.menu_row navigate="/impostazioni?apri=negozi" title="I tuoi negozi">
          {@shops_line}
        </.menu_row>
        <.menu_row navigate="/impostazioni?apri=cucina" title="La tua cucina">
          Attrezzatura e abitudini
        </.menu_row>
        <.menu_row navigate="/impostazioni" title="Impostazioni">
          {if @scope == :home, do: "Aspetto, inviti, AI, privacy", else: "Aspetto, AI, privacy"}
        </.menu_row>
      </nav>
    </.shell>
    """
  end
end
