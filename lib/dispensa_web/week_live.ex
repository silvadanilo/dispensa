defmodule DispensaWeb.WeekLive do
  @moduledoc """
  The calendar: what to eat on each day, how long there is for every meal and
  how much has to be bought. From here the week is organised, moved around and
  composed again.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display
  import DispensaWeb.Parts
  import DispensaWeb.MealParts
  alias Dispensa.{Kitchen, Times}
  alias DispensaWeb.{Board, TodayLive, WeeklyParts}

  @slots ~w(breakfast lunch snack dinner)
  # How far the menus can be prepared: beyond that the plan has changed anyway.
  @ahead 28

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     Board.open(socket,
       page_title: "Settimana",
       monday: nil,
       view: "piatti",
       timing: nil,
       scope_time: "once",
       open: MapSet.new(),
       moving: nil,
       fresh: false
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    a = socket.assigns
    date = TodayLive.parse(params["giorno"], a.today)
    date = if Date.diff(date, a.today) > @ahead, do: a.today, else: date
    monday = Date.beginning_of_week(date)

    # A plan accepted at the end of the week needs the next one as well.
    fresh = params["piano"] == "nuovo"
    late = fresh and Date.day_of_week(a.today) >= 5

    {:noreply,
     socket
     |> assign(
       monday: monday,
       view: if(params["vista"] == "tempi", do: "tempi", else: "piatti"),
       fresh: fresh,
       sheet: nil,
       moving: nil,
       open: MapSet.new()
     )
     |> Board.prepare([monday | if(late, do: [Date.add(monday, 7)], else: [])])
     |> Board.reload()}
  end

  @impl true
  def load(%{assigns: %{monday: nil}} = socket), do: socket

  def load(socket) do
    a = socket.assigns
    days = for i <- 0..6, do: Board.day(a, Date.add(a.monday, i))
    counted = Enum.filter(days, &(&1.planned.kcal > 0))
    count = max(length(counted), 1)
    sum = fn key -> counted |> Enum.map(& &1.planned[key]) |> Enum.sum() end

    assign(socket,
      days: days,
      average: %{kcal: sum.(:kcal) / count, protein: sum.(:protein) / count},
      target: average_target(days),
      packs: packs(a),
      waiting: Kitchen.week_id(a.monday) in a.planning
    )
  end

  defp average_target(days) do
    kcal = days |> Enum.map(& &1.target.kcal) |> Enum.sum()
    %{kcal: kcal / 7, protein: hd(days).target.protein}
  end

  # What this week adds to the shopping: the packs until its Sunday, counted as
  # «Spesa» does, without the ones already needed before it begins.
  defp packs(a) do
    sunday = Date.add(a.monday, 6)
    total = Date.diff(sunday, a.today) + 1
    before = max(Date.diff(a.monday, a.today), 0)

    if total > 0 do
      previous = if before > 0, do: Board.basket(a, before).rows, else: []
      Board.purchases(Board.basket(a, total).rows, previous) |> Map.put(:days, total)
    else
      %{count: 0, loose: 0, days: 0}
    end
  end

  # ----------------------------------------------------------------- events

  @impl true
  def start_over(socket), do: assign(socket, sheet: nil, moving: nil)

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  defp act("weekly", _, s, _), do: WeeklyParts.open(s)
  defp act("weekly-" <> _ = event, params, s, a), do: WeeklyParts.act(event, params, s, a)

  defp act("fold", %{"date" => iso}, s, a) do
    open = if iso in a.open, do: MapSet.delete(a.open, iso), else: MapSet.put(a.open, iso)
    assign(s, open: open)
  end

  defp act("timing", %{"date" => iso, "slot" => slot}, s, a) when slot in @slots do
    case day_of(a, iso) do
      nil ->
        s

      day ->
        if Date.compare(day.date, a.today) == :lt,
          do: s,
          else: assign(s, sheet: "time", timing: {day.date, slot}, scope_time: "once")
    end
  end

  defp act("timing-column", %{"slot" => slot}, s, _) when slot in @slots,
    do: assign(s, sheet: "time", timing: {nil, slot}, scope_time: "always")

  defp act("time-scope", %{"scope" => scope}, s, _) when scope in ~w(once weekday always),
    do: assign(s, scope_time: scope)

  defp act("time", %{"time" => value}, s, %{timing: {date, slot}} = a) do
    if Times.valid?(value),
      do: Board.change_time(s, date || a.monday, slot, value, a.scope_time),
      else: s
  end

  defp act("done", %{"date" => iso, "slot" => slot}, s, a) when slot in @slots do
    meal = if day = day_of(a, iso), do: Enum.find(day.meals, &(&1.slot == slot))
    if meal, do: Board.toggle_done(s, meal), else: s
  end

  defp act("move", _, s, a), do: assign(s, moving: if(a.moving, do: nil, else: :first))

  defp act("pick", %{"date" => iso, "slot" => slot}, s, %{moving: moving} = a)
       when slot in @slots and not is_nil(moving) do
    place = if day = day_of(a, iso), do: {day.date, slot}

    cond do
      is_nil(place) or not movable?(a, place) ->
        put_flash(s, :error, "Questo pasto non si può spostare: è già mangiato o già cotto.")

      moving == :first ->
        assign(s, moving: place)

      moving == place ->
        assign(s, moving: :first)

      true ->
        exchange(s, a, moving, place)
    end
  end

  defp act("sheet", %{"name" => "restart"}, s, _), do: assign(s, sheet: "restart")

  defp act("restart", _, s, a) do
    body = Kitchen.restart(a.body, a.today, Kitchen.week_id(a.monday))

    s
    |> Board.save(body, message: "Nuovi piatti in arrivo.", undo: true, assign: [sheet: nil])
    |> Board.prepare([a.monday])
    |> Board.reload()
  end

  defp act(_, _, s, _), do: s

  defp day_of(a, iso), do: Enum.find(a.days, &(Date.to_iso8601(&1.date) == iso))

  defp exchange(s, a, from, to) do
    case Kitchen.exchange(a.body, from, to) do
      {:ok, body} ->
        Board.save(s, body, message: "Scambiati.", undo: true, assign: [moving: nil])

      {:error, message} ->
        put_flash(s, :error, message)
    end
  end

  defp movable?(a, {date, slot}),
    do: Date.compare(date, a.today) != :lt and Kitchen.movable?(a.body, date, slot)

  # --------------------------------------------------------------- template

  defp range(monday) do
    sunday = Date.add(monday, 6)

    if monday.month == sunday.month,
      do: "#{monday.day}-#{datelabel(sunday)}",
      else: "#{datelabel(monday)} - #{datelabel(sunday)}"
  end

  defp week_path(a, monday, view) do
    query =
      if(Date.compare(monday, Date.beginning_of_week(a.today)) == :eq,
        do: [],
        else: [{"giorno", Date.to_iso8601(monday)}]
      ) ++ if(view == "tempi", do: [{"vista", "tempi"}], else: [])

    if query == [], do: "/settimana", else: "/settimana?" <> URI.encode_query(query)
  end

  defp title(a) do
    case Date.diff(a.monday, Date.beginning_of_week(a.today)) do
      0 -> "Questa settimana"
      7 -> "Prossima settimana"
      -7 -> "Settimana scorsa"
      _ -> "Settimana"
    end
  end

  defp next?(a), do: Date.diff(Date.add(a.monday, 7), a.today) <= @ahead
  defp past?(day, today), do: Date.compare(day.date, today) == :lt

  # Whether a day of the past has a meal nobody logged.
  defp unlogged(day), do: Enum.count(day.meals, &(&1.state == :planned))

  defp fold_text(day) do
    case unlogged(day) do
      0 when day.planned.kcal > 0 -> "#{n(day.planned.kcal)} kcal"
      # Before the first plan, or a day spent without the app.
      0 -> "Nessun pasto"
      1 -> "1 pasto da segnare"
      count -> "#{count} pasti da segnare"
    end
  end

  defp short_time("free"), do: "Ho tempo"
  defp short_time("out"), do: "Fuori"
  defp short_time("skip"), do: "Salto"
  defp short_time(minutes), do: minutes

  defp cell(a, date, slot),
    do: Kitchen.meal_mode(a.body, Kitchen.week_id(date), {Date.day_of_week(date) - 1, slot})

  defp exception?(a, date, slot) do
    Map.has_key?(
      Kitchen.exceptions(a.body, Kitchen.week_id(date)),
      {Date.day_of_week(date) - 1, slot}
    )
  end

  defp locked?(a, date, slot) do
    Date.compare(date, a.today) == :lt or
      Enum.any?(a.days, fn day ->
        day.date == date and
          Enum.any?(day.meals, &(&1.slot == slot and &1.state in [:done, :free]))
      end)
  end

  attr :meal, :map, required: true
  attr :waiting, :boolean, required: true

  defp week_meal(assigns) do
    ~H"""
    <.plate pieces={@meal.pieces} size={46} rim={false} />
    <span class="text">
      <small>
        {@meal.title}<span :if={@meal.weekly && @meal.state == :planned}> · Ogni settimana</span><.icon
          :if={@meal.pin}
          name="pin"
          size={13}
        />
      </small>
      <b class={@meal.state in [:out, :skip, :empty] && "quiet"}>
        {if @waiting and @meal.state == :empty, do: "In arrivo…", else: meal_text(@meal)}
      </b>
      <small :if={@meal.state == :planned and @meal.minutes} class="cooking">
        {if at_least?(@meal), do: "almeno "}{minutes(@meal.minutes)} min, {n(@meal.totals.kcal)} kcal
      </small>
    </span>
    """
  end

  defp title_time({nil, slot}, _), do: "#{slotname(slot)}, tutti i giorni"

  defp title_time({date, slot}, a),
    do: "#{Board.meal(a, date, slot).title} di #{String.downcase(dayname(date))}"
end
