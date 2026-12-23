defmodule DispensaWeb.TodayLive do
  @moduledoc """
  The next meal, as pieces that can be changed one at a time, and what is left
  of the day. The same screen shows any other day of the calendar.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display, except: [icon: 1]
  import DispensaWeb.Parts
  alias Dispensa.{Bands, DynamicRecipes, Extras, Kitchen, Pieces, Planner, Plates, Product, Times}
  alias DispensaWeb.{Board, Reasons}

  @slots ~w(breakfast lunch snack dinner)
  @paths %{
    "breakfast" => "colazione",
    "lunch" => "pranzo",
    "snack" => "merenda",
    "dinner" => "cena"
  }
  @names Map.new(@paths, fn {slot, name} -> {name, slot} end)

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     Board.open(socket,
       page_title: "Oggi",
       date: nil,
       slot: nil,
       tracks: %{},
       ideas: nil,
       query: "",
       draft: nil,
       scope_time: "once"
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    a = socket.assigns
    date = parse(params["giorno"], a.today)
    asked = @names[params["pasto"]]

    socket =
      assign(socket,
        date: date,
        slot: asked,
        sheet: nil,
        tracks: %{},
        ideas: nil,
        draft: nil,
        page_title: if(date == a.today, do: "Oggi", else: dayname(date))
      )

    {:noreply, socket |> Board.prepare([date]) |> Board.reload()}
  end

  defp parse(raw, today) when is_binary(raw) do
    with {:ok, date} <- Date.from_iso8601(raw),
         true <- abs(Date.diff(date, today)) <= 366 do
      date
    else
      _ -> today
    end
  end

  defp parse(_, today), do: today

  def path(date, slot, today) do
    query =
      if(date != today, do: [{"giorno", Date.to_iso8601(date)}], else: []) ++
        if(slot, do: [{"pasto", @paths[slot]}], else: [])

    if query == [], do: "/", else: "/?" <> URI.encode_query(query)
  end

  # ------------------------------------------------------------------ load

  @impl true
  def load(%{assigns: %{date: nil}} = socket), do: socket

  def load(socket) do
    a = socket.assigns
    day = Board.day(a, a.date)
    slot = a.slot || next(day)
    current = Enum.find(day.meals, &(&1.slot == slot))
    monday = Date.beginning_of_week(a.date)

    socket
    |> assign(
      day: day,
      current: current,
      open: current != nil and current.state in [:planned, :empty, :out, :skip],
      strip: for(i <- 0..6, do: strip(a.body, Date.add(monday, i))),
      waiting: Kitchen.week_id(a.date) in a.planning and current != nil and current.meal == nil,
      doubled: current != nil and Kitchen.doubled?(a.body, a.date, slot || "lunch")
    )
    |> tracks()
  end

  # The first meal still to eat. When the day is over, none is selected.
  defp next(day), do: Enum.find_value(day.meals, &(&1.state in [:planned, :empty] && &1.slot))

  defp strip(body, date) do
    meals = Kitchen.meals(body, Kitchen.week_id(date))
    day = Date.day_of_week(date) - 1
    done = Enum.count(@slots, &(meals[Kitchen.key({day, &1})]["done"] == true))
    %{date: date, done: done}
  end

  # Every piece can be changed by sliding its band. The order of the
  # alternatives stays the same while the person looks through them.
  defp tracks(%{assigns: %{current: %{state: state} = current}} = socket)
       when state in [:planned] do
    a = socket.assigns
    ids = Enum.map(current.pieces, & &1.id)

    if a.tracks[:for] == {a.date, current.slot} and a.tracks[:ids] == ids do
      socket
    else
      kitchen = kitchen(a, current)
      last = if a.tracks[:for] == {a.date, current.slot}, do: a.tracks[:lists] || %{}, else: %{}

      lists =
        for piece <- current.pieces, into: %{} do
          kept = Enum.find_value(last, fn {_, list} -> piece.id in list && list end)

          others =
            kept ||
              [
                piece.id
                | kitchen |> Pieces.alternatives(current.items, piece.id) |> Enum.map(& &1.id)
              ]

          {piece.id, Enum.filter(others, &(&1 == piece.id or not is_map_key(current.items, &1)))}
        end

      assign(socket, tracks: %{for: {a.date, current.slot}, ids: ids, lists: lists})
    end
  end

  defp tracks(socket), do: assign(socket, tracks: %{})

  defp kitchen(a, meal) do
    needed =
      a |> Board.basket() |> Map.fetch!(:rows) |> Enum.map(& &1.id) |> MapSet.new()

    %{
      body: a.body,
      foods: a.foods,
      basket: needed,
      minutes: Times.limit(meal.time),
      month: a.date.month
    }
  end

  @doc "The bands of the current dish, each with the products that can be slid in."
  def bands(a) do
    for piece <- a.current.pieces do
      options =
        for id <- (a.tracks[:lists] || %{})[piece.id] || [piece.id], food = a.foods[id] do
          info = Bands.info(food)
          same = id == piece.id

          items =
            if same,
              do: a.current.items,
              else: Pieces.replace(simple(a), a.current.items, piece.id, id)

          %{
            id: id,
            food: food,
            info: info,
            qty: items[id],
            current: same,
            note: note(a, food, id, items[id])
          }
        end

      Map.merge(piece, %{options: options, index: Enum.find_index(options, & &1.current) || 0})
    end
  end

  defp simple(a), do: %{body: a.body, foods: a.foods}

  defp note(a, food, id, qty) do
    stock = a.body["stock"][id] || 0

    cond do
      food["store"] == "Base" and stock <= 0 -> nil
      stock >= (qty || 0) -> "in casa"
      stock > 0 -> "in casa poco"
      true -> "da comprare"
    end
  end

  # ---------------------------------------------------------------- events

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  defp act("slot", %{"slot" => slot}, s, a) when slot in @slots,
    do: push_patch(s, to: path(a.date, slot, a.today))

  defp act("piece", %{"from" => from, "to" => to}, s, %{current: %{state: :planned} = m} = a) do
    allowed = (a.tracks[:lists] || %{})[from] || []

    if to != from and to in allowed and is_map_key(m.items, from) do
      items = Pieces.replace(simple(a), m.items, from, to)
      lists = a.tracks.lists |> Map.delete(from) |> Map.put(to, allowed)

      s
      |> assign(tracks: %{a.tracks | lists: lists, ids: nil})
      |> save_items(m, items)
    else
      s
    end
  end

  defp act("add-band", %{"band" => band}, s, %{current: %{state: :planned} = m} = a)
       when band in ~w(P V B T) do
    case Pieces.additions(kitchen(a, m), m.items, band) do
      [%{id: id} | _] -> save_items(s, m, Pieces.add(simple(a), m.items, id))
      [] -> put_flash(s, :error, "Non trovo niente di adatto da aggiungere con questi limiti.")
    end
  end

  defp act("done", params, s, a) do
    slot = params["slot"] || (a.current && a.current.slot)
    meal = Enum.find(a.day.meals, &(&1.slot == slot))

    cond do
      is_nil(meal) or is_nil(meal.meal) ->
        s

      meal.state == :free ->
        body = Extras.reopen(a.body, a.date, slot)
        body = Enum.reduce(meal.extras, body, &Extras.remove(&2, a.date, &1["id"]))
        Board.save(s, body, message: "Torna il piatto previsto.", undo: true)

      meal.state == :done ->
        body = Kitchen.toggle_done(a.body, meal.week, meal.key, a.recipes)
        Board.save(s, body, message: "#{slotname(slot)} di nuovo da mangiare.", undo: true)

      Date.compare(a.date, a.today) == :gt ->
        put_flash(s, :error, "Questo pasto è nei prossimi giorni. Lo segni quando lo mangi.")

      true ->
        body = Kitchen.toggle_done(a.body, meal.week, meal.key, a.recipes)

        Board.save(s, body,
          message: eaten(a, meal, body),
          undo: true,
          assign: [slot: nil, tracks: %{}]
        )
        |> back_to_day()
    end
  end

  defp act("double", _, s, %{current: %{slot: slot} = m} = a) when slot in ~w(lunch dinner) do
    s = Board.prepare(s, [Date.add(a.date, 1)])

    case Kitchen.double(a.body, a.date, slot, a.recipes, not a.doubled) do
      {:ok, body} ->
        message =
          if a.doubled,
            do: "Cucini una porzione sola.",
            else: "Cucini per due: domani a pranzo c’è già «#{m.name}»."

        Board.save(s, body, message: message, undo: true)

      {:error, reason} ->
        put_flash(s, :error, reason)
    end
  end

  defp act("sheet", %{"name" => "time"}, s, _), do: assign(s, sheet: "time", scope_time: "once")

  defp act("sheet", %{"name" => "ideas"}, s, a) do
    %{body: body, foods: foods, recipes: recipes, today: today, current: m} = a

    s
    |> assign(sheet: "ideas", ideas: nil, query: "")
    |> start_async(:ideas, fn ->
      Kitchen.ideas(body, m.week, m.key, foods, recipes, today, 5)
    end)
  end

  defp act("sheet", %{"name" => "amounts"}, s, a),
    do: assign(s, sheet: "amounts", draft: a.current.items, query: "")

  defp act("sheet", %{"name" => name}, s, _) when name in ~w(recipe), do: assign(s, sheet: name)

  defp act("time-scope", %{"scope" => scope}, s, _) when scope in ~w(once weekday always),
    do: assign(s, scope_time: scope)

  defp act("time", %{"value" => value}, s, a) do
    if Times.valid?(value), do: change_time(s, a, value), else: s
  end

  defp act("find", %{"query" => query}, s, _), do: assign(s, query: String.slice(query, 0, 60))

  defp act("choose", %{"id" => id}, s, a) do
    m = a.current
    idea = Enum.find(a.ideas || [], &(&1.recipe["id"] == id))

    cond do
      m.state in [:done, :free] -> s
      idea -> choose(s, a, idea.recipe, idea.meal)
      recipe = found(a, id) -> choose(s, a, recipe, %{"id" => id})
      true -> put_flash(s, :error, "Piatto non più disponibile. Riapri l’elenco.")
    end
  end

  defp act("draft", %{"_target" => ["qty", id]} = params, s, a) when is_map_key(a.draft, id) do
    case Product.number(params["qty"][id], 0.01, 5000) do
      nil -> s
      qty -> assign(s, draft: Map.put(a.draft, id, qty))
    end
  end

  defp act("draft", %{"query" => query}, s, _), do: assign(s, query: String.slice(query, 0, 60))

  defp act("draft-step", %{"id" => id, "dir" => dir}, s, a) when is_map_key(a.draft, id) do
    assign(s, draft: Map.put(a.draft, id, step(a.foods[id], a.draft[id], dir)))
  end

  defp act("draft-remove", %{"id" => id}, s, a), do: assign(s, draft: Map.delete(a.draft, id))

  defp act("draft-add", %{"id" => id}, s, a) do
    if a.foods[id] && map_size(a.draft) < 20,
      do: assign(s, draft: Pieces.add(simple(a), a.draft, id), query: ""),
      else: s
  end

  defp act("draft-save", _, s, a) do
    if a.draft == %{},
      do: put_flash(s, :error, "Il piatto è vuoto. Aggiungi almeno un prodotto."),
      else: save_items(s, a.current, a.draft, sheet: nil)
  end

  defp act("pin", _, s, %{current: %{meal: %{}, state: :planned} = m} = a) do
    body = update_in(a.body, ["weeks", m.week, "meals", m.key], &Map.put(&1, "pin", not m.pin))

    message =
      if m.pin,
        do: "Il piatto può cambiare di nuovo.",
        else: "Fissato: resta anche se rifai la settimana."

    Board.save(s, body, message: message)
  end

  defp act("rate", %{"field" => "recipe_ratings", "id" => id, "vote" => vote}, s, a)
       when vote in ~w(0 1 2 3 4 5) do
    if recipe = a.recipes[id] do
      body =
        a.body
        |> DynamicRecipes.remember(recipe)
        |> Kitchen.rating("recipe_ratings", id, String.to_integer(vote), a.recipes, a.today)

      message = if vote == "1", do: "Non te lo propongo più.", else: "Voto salvato."
      s = Board.save(s, body, message: message, undo: true, assign: [sheet: nil])
      if vote == "1", do: Board.prepare(s, [a.date]), else: s
    else
      s
    end
  end

  defp act("extra-remove", %{"id" => id}, s, a),
    do:
      Board.save(s, Extras.remove(a.body, a.date, id),
        message: "Tolto dalla giornata.",
        undo: true
      )

  defp act("retry", _, s, a),
    do: s |> assign(body: forget(a.body, a.date)) |> Board.prepare([a.date]) |> Board.reload()

  defp act(_, _, s, _), do: s

  defp forget(body, date),
    do: update_in(body, ["weeks", Kitchen.week_id(date)], &(&1 && Map.delete(&1, "tried")))

  # After «Mangiato» the page moves on to the next meal by itself.
  defp back_to_day(socket) do
    a = socket.assigns
    if Board.saved?(socket), do: push_patch(socket, to: path(a.date, nil, a.today)), else: socket
  end

  defp eaten(a, meal, body) do
    finished =
      for {id, qty} <- a.body["stock"],
          qty > 0,
          is_map_key(meal.items, id),
          (body["stock"][id] || 0) <= 0,
          food = a.foods[id],
          do: String.downcase(label(food, Bands.info(food)))

    case finished do
      [] -> "#{slotname(meal.slot)}: segnato."
      names -> "Segnato. In casa hai finito: #{Enum.join(names, ", ")}."
    end
  end

  # The same dish with other quantities keeps its name; other products make
  # another dish, with its own name, time and votes.
  defp save_items(s, m, items, assigns \\ []) do
    a = s.assigns

    if Map.keys(items) == Map.keys(m.items) do
      meal = Map.merge(m.meal, %{"items" => items, "pin" => true})
      put(s, a, a.body, m, meal, a.recipes, assigns)
    else
      recipe = compose(a, m, items)
      body = DynamicRecipes.remember(a.body, recipe)

      body =
        if recipe["mode"] == "manual",
          do: put_in(body, ["recipes", recipe["id"]], recipe),
          else: body

      meal = %{"id" => recipe["id"], "items" => items, "pin" => true}
      put(s, a, body, m, meal, Map.put(a.recipes, recipe["id"], recipe), assigns)
    end
  end

  defp put(s, a, body, m, meal, recipes, assigns) do
    body = Kitchen.put_meal(body, a.date, m.slot, meal, recipes)
    Board.save(s, Kitchen.prune_dynamic_recipes(body), undo: true, assign: assigns)
  end

  defp compose(a, m, items) do
    pieces = for {id, qty} <- items, food = a.foods[id], do: {food, Bands.info(food), qty}

    if m.slot in ~w(lunch dinner) and
         Enum.all?(pieces, fn {_, info, _} -> Plates.role?(info.role) end) and
         Enum.all?(pieces, fn {food, _, _} -> Planner.suggestible_food?(food["id"], food) end) do
      Plates.recipe(pieces)
    else
      # Something personal, or a breakfast put together by hand.
      base = m.recipe || %{}

      %{
        "id" => Product.uid(),
        "name" => named(a, pieces),
        "items" => items,
        "mode" => "manual",
        "slots" => [],
        "pizza" => false,
        "total" => base["total"],
        "steps" => []
      }
    end
  end

  defp named(_, pieces) do
    pieces
    |> Enum.sort_by(fn {food, _, qty} -> -(food["kcal"] || 0) * qty end)
    |> Enum.take(3)
    |> Enum.map_join(", ", fn {food, info, _} -> String.downcase(label(food, info)) end)
    |> then(&(String.upcase(String.first(&1)) <> String.slice(&1, 1..88//1)))
  end

  defp choose(s, a, recipe, meal) do
    m = a.current

    body =
      a.body
      |> DynamicRecipes.remember(recipe)
      |> Kitchen.put_meal(
        a.date,
        m.slot,
        Map.put(meal, "pin", true),
        Map.put(a.recipes, recipe["id"], recipe)
      )
      |> Kitchen.prune_dynamic_recipes()

    Board.save(s, body,
      message: "#{slotname(m.slot)}: #{recipe["name"]}.",
      undo: true,
      assign: [sheet: nil, tracks: %{}]
    )
  end

  defp change_time(s, a, value) do
    m = a.current
    day = Date.day_of_week(a.date) - 1
    key = {day, m.slot}

    {weekly, dated} =
      case a.scope_time do
        "once" -> {%{}, %{key => value}}
        "weekday" -> {%{key => value}, %{key => "inherit"}}
        "always" -> {Map.new(0..6, &{{&1, m.slot}, value}), %{key => "inherit"}}
      end

    case Kitchen.schedule(a.body, m.week, a.foods, a.recipes, weekly, dated, a.today) do
      {:ok, body} ->
        Board.save(s, body,
          message: time_message(a, m, value),
          undo: true,
          assign: [sheet: nil, tracks: %{}]
        )
        |> Board.prepare([a.date])

      {:error, {:unavailable, _, _}} ->
        put_flash(s, :error, "In questo tempo non trovo un piatto adatto. Il menù resta com’era.")
    end
  end

  defp time_message(a, m, value) do
    label = String.downcase(Times.label(value))

    case a.scope_time do
      "once" ->
        "Solo per #{said(a.date, a.today)}: #{label}."

      "weekday" ->
        "Ogni #{String.downcase(dayname(a.date))} a #{String.downcase(slotname(m.slot))}: #{label}."

      "always" ->
        "Ogni giorno a #{String.downcase(slotname(m.slot))}: #{label}."
    end
  end

  defp step(food, qty, dir) do
    info = Bands.info(food)
    sizes = if Plates.role?(info.role), do: Plates.sizes(food, info), else: []
    sizes = Enum.map(sizes, &(&1 * 1.0))

    next =
      if dir == "up",
        do: Enum.find(sizes, &(&1 > qty + 1)),
        else: sizes |> Enum.reverse() |> Enum.find(&(&1 < qty - 1))

    unit = if qty < 20, do: 1, else: if(qty < 60, do: 5, else: 10)

    (next || if(dir == "up", do: qty + unit, else: max(qty - unit, 1)))
    |> then(&if(&1 == round(&1), do: round(&1), else: Float.round(&1, 1)))
  end

  # ----------------------------------------------------------------- lists

  @doc "Recipes and personal dishes that contain what was typed."
  def matches(%{query: query}) when byte_size(query) < 2, do: []

  def matches(a) do
    words = query_words(a.query)

    for {id, recipe} <- a.recipes,
        found(a, id),
        text = String.downcase("#{recipe["name"]} #{names(a, recipe)}"),
        Enum.all?(words, &String.contains?(text, &1)) do
      recipe
    end
    |> Enum.sort_by(&{-(a.body["recipe_ratings"][&1["id"]] || 0), &1["name"]})
    |> Enum.take(12)
  end

  defp query_words(query), do: query |> String.downcase() |> String.split(~r/\s+/u, trim: true)

  defp names(a, recipe),
    do: Enum.map_join(recipe["items"], " ", fn {id, _} -> a.foods[id]["name"] || "" end)

  # The rules of the proposals hold for a stale page as well.
  defp found(a, id) do
    recipe = a.recipes[id]

    if recipe && map_size(recipe["items"] || %{}) > 0 &&
         Enum.all?(recipe["items"], fn {food, _} -> a.foods[food] end) &&
         (recipe["mode"] == "manual" or
            (a.current.slot in (recipe["slots"] || []) and Planner.suggestible?(recipe, a.foods))) &&
         Kitchen.available?(a.body, recipe, a.foods),
       do: recipe
  end

  @doc "Products to add by hand: everything can enter the diary, home first."
  def products(%{query: query}) when byte_size(query) < 2, do: []

  def products(a) do
    words = query_words(a.query)

    for {id, food} <- a.foods,
        is_nil(food["duplicate_of"]),
        not is_map_key(a.draft, id),
        text = String.downcase("#{food["name"]} #{food["brand"]}"),
        Enum.all?(words, &String.contains?(text, &1)) do
      food
    end
    |> Enum.sort_by(&{(a.body["stock"][&1["id"]] || 0) <= 0, String.length(&1["name"]), &1["id"]})
    |> Enum.take(8)
  end

  def draft_pieces(a), do: Pieces.list(a.draft, a.foods)
  def draft_totals(a), do: Planner.totals(a.foods, a.draft)

  @impl true
  def handle_async(:ideas, {:ok, ideas}, s), do: {:noreply, assign(s, ideas: ideas)}

  def handle_async(:ideas, {:exit, _}, s),
    do:
      {:noreply, s |> assign(ideas: []) |> put_flash(:error, "Non riesco a proporre altro ora.")}

  # --------------------------------------------------------------- template

  defp reasons(a), do: Reasons.about(a, a.current)

  defp around(piece, by) do
    count = length(piece.options)
    Enum.at(piece.options, Integer.mod(piece.index + by, count)).id
  end

  defp open_bands(a) do
    if a.current.slot in ~w(lunch dinner),
      do: Pieces.open_bands(a.current.items, a.foods),
      else: []
  end

  defp add_label("P"), do: "Una proteina"
  defp add_label("V"), do: "Una verdura"
  defp add_label("B"), do: "Una base"
  defp add_label("T"), do: "Un tocco"

  defp time_text("free"), do: "Ho tempo"
  defp time_text("out"), do: "Mangio fuori"
  defp time_text("skip"), do: "Lo salto"
  defp time_text(minutes), do: "Ho #{minutes} minuti"

  defp scopes(date, today) do
    [
      {"once", String.capitalize(String.replace(said(date, today), "oggi", "solo oggi"))},
      {"weekday", "Ogni #{String.downcase(short(date))}"},
      {"always", "Sempre"}
    ]
  end

  defp meal_text(%{state: :out}), do: "Mangi fuori"
  defp meal_text(%{state: :skip}), do: "Non lo fai"
  defp meal_text(%{state: :empty}), do: "Da scegliere"
  defp meal_text(%{state: :free, name: name}), do: "Al suo posto: #{name || "altro"}"
  defp meal_text(%{name: name}), do: name

  attr :day, :map, required: true
  attr :current, :map, required: true

  # Three parts of each bar: eaten, this meal, still planned.
  defp day_meters(assigns) do
    ~H"""
    <div class="meters">
      <.bar label="kcal del giorno" key={:kcal} unit="" day={@day} current={@current} />
      <.bar label="proteine" key={:protein} unit=" g" day={@day} current={@current} />
    </div>
    """
  end

  defp bar(assigns) do
    %{day: day, current: current, key: key} = assigns
    target = max(day.target[key], 1)
    now = if current.state == :planned, do: current.totals[key], else: 0
    parts = [day.eaten[key], now, max(day.planned[key] - day.eaten[key] - now, 0)]
    scale = max(target, Enum.sum(parts))

    assigns =
      assign(assigns,
        total: day.planned[key],
        target: target,
        widths: Enum.map(parts, &"#{Float.round(&1 / scale * 100, 1)}%")
      )

    ~H"""
    <div class="meter">
      <span>
        <em>{n(@total)}{@unit} di {n(@target)}{@unit} {@label}</em>
      </span>
      <i><b :for={width <- @widths} style={"width:#{width}"}></b></i>
    </div>
    """
  end

  attr :a, :map, required: true
  attr :recipe, :map, required: true
  attr :items, :map, required: true

  defp idea(assigns) do
    a = assigns.a
    items = Map.take(assigns.items, Map.keys(a.foods))

    missing =
      for {id, q} <- items, a.foods[id]["store"] != "Base", (a.body["stock"][id] || 0) < q, do: id

    assigns =
      assign(assigns,
        pieces: Pieces.list(items, a.foods),
        totals: Planner.totals(a.foods, items),
        missing: length(missing)
      )

    ~H"""
    <.plate pieces={@pieces} size={52} rim={false} />
    <span class="text">
      <b>{@recipe["name"]}</b>
      <small>
        {n(@totals.kcal)} kcal, {n(@totals.protein)} g di proteine{if @recipe["total"],
          do: ", #{@recipe["total"]} min"}. {if @missing == 0,
          do: "Hai tutto in casa",
          else: "#{@missing} da comprare"}
      </small>
    </span>
    """
  end
end
