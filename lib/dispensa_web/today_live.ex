defmodule DispensaWeb.TodayLive do
  @moduledoc """
  The next meal, as pieces that can be changed one at a time, and what is left
  of the day. The same screen shows any other day of the calendar.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display
  import DispensaWeb.Parts
  import DispensaWeb.MealParts

  alias Dispensa.{
    Bands,
    Dishes,
    DynamicRecipes,
    Extras,
    Kitchen,
    Pieces,
    Planner,
    Plates,
    Product,
    Times
  }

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
       scope_time: "once",
       adjusting: false,
       settled: nil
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

  @doc "A date from the address, never further than a year."
  def parse(raw, today) when is_binary(raw) do
    with {:ok, date} <- Date.from_iso8601(raw),
         true <- abs(Date.diff(date, today)) <= 366 do
      date
    else
      _ -> today
    end
  end

  def parse(_, today), do: today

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
      doubled: current != nil and Kitchen.doubled?(a.body, a.date, slot || "lunch"),
      shift: shift(a, day)
    )
    |> tracks()
  end

  # The meal of the open sheet may have been eaten meanwhile, and another one
  # taken its place on the page.
  @impl true
  def start_over(socket), do: assign(socket, sheet: nil, draft: nil, ideas: nil)

  # After a pizza at lunch, dinner can make up for it. Only a day that moved away
  # from the plan by something outside the menu is worth a question.
  defp shift(%{date: today, today: today} = a, day) do
    open = for m <- day.meals, m.state == :planned, not m.pin, not m.ready, do: m.slot
    gap = round(day.planned.kcal - day.target.kcal)
    outside? = day.extras != [] or Enum.any?(day.meals, &(&1.state == :free))

    if outside? and open != [] and abs(gap) > 0.08 * day.target.kcal and
         a.settled != {today, gap},
       do: %{gap: gap, slots: open}
  end

  defp shift(_, _), do: nil

  # The first meal still to eat. When the day is over, none is selected.
  defp next(day), do: Enum.find_value(day.meals, &(&1.state in [:planned, :empty] && &1.slot))

  defp strip(body, date) do
    meals = Kitchen.meals(body, Kitchen.week_id(date))
    day = Date.day_of_week(date) - 1
    done = Enum.count(@slots, &(meals[Kitchen.key({day, &1})]["done"] == true))
    %{date: date, done: done}
  end

  # Every piece can be changed by sliding its band. The order of the
  # alternatives stays the same while the person looks through them, unless a
  # vote, a shop or the time changes, here or on another device.
  defp tracks(%{assigns: %{current: %{state: state} = current}} = socket)
       when state in [:planned] do
    a = socket.assigns
    ids = Enum.map(current.pieces, & &1.id)
    rules = :erlang.phash2({Map.take(a.body, ~w(ratings stores foods plan)), current.time})
    same = {a.date, current.slot, rules}

    if a.tracks[:for] == same and a.tracks[:ids] == ids do
      socket
    else
      kitchen = kitchen(a, current)
      last = if a.tracks[:for] == same, do: a.tracks[:lists] || %{}, else: %{}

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

      assign(socket, tracks: %{for: same, ids: ids, lists: lists})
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

  # The day was completed on another device while a sheet was open here.
  defp act(event, _, s, %{current: nil}) when event in ~w(sheet time choose draft-save), do: s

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
      is_nil(meal) ->
        s

      # After «Mangiato» the page moves on to the next meal by itself.
      meal.state == :planned and Date.compare(a.date, a.today) != :gt ->
        s = Board.toggle_done(s, meal, slot: nil, tracks: %{})

        if Board.saved?(s),
          do: push_patch(s, to: path(a.date, nil, a.today)),
          else: s

      true ->
        Board.toggle_done(s, meal)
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

  defp act("time", %{"time" => value}, s, %{sheet: "time"} = a) do
    if Times.valid?(value),
      do: Board.change_time(s, a.date, a.current.slot, value, a.scope_time, tracks: %{}),
      else: s
  end

  defp act("find", %{"query" => query}, s, _), do: assign(s, query: String.slice(query, 0, 60))

  defp act("choose", %{"id" => id}, s, %{sheet: "ideas"} = a) do
    m = a.current
    idea = Enum.find(a.ideas || [], &(&1.recipe["id"] == id))

    cond do
      m.state in [:done, :free] -> s
      idea -> choose(s, a, idea.recipe, idea.meal)
      recipe = found(a, id) -> choose(s, a, recipe, %{"id" => id})
      true -> put_flash(s, :error, "Piatto non più disponibile. Riapri l’elenco.")
    end
  end

  defp act("draft" <> _, _, s, %{draft: nil}), do: s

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

  defp act("adjust", _, s, %{shift: %{}, adjusting: false} = a) do
    %{doc: doc, date: date, foods: foods, recipes: recipes, today: today} = a

    s
    |> assign(adjusting: true)
    |> start_async(:adjust, fn ->
      {doc.version, Kitchen.adjust(doc.body, date, foods, recipes, today)}
    end)
  end

  defp act("settle", _, s, %{shift: %{gap: gap}} = a),
    do: assign(s, settled: {a.date, gap}, shift: nil)

  defp act("retry", _, s, a),
    do: s |> assign(body: forget(a.body, a.date)) |> Board.prepare([a.date]) |> Board.reload()

  defp act(_, _, s, _), do: s

  defp forget(body, date),
    do: update_in(body, ["weeks", Kitchen.week_id(date)], &(&1 && Map.delete(&1, "tried")))

  defp save_items(s, m, items, assigns \\ []) do
    a = s.assigns
    body = Dishes.put(a.body, a.date, m.slot, items, a.foods, a.recipes)
    Board.save(s, body, undo: true, assign: assigns)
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

  def handle_async(:adjust, {:ok, {version, result}}, s) do
    a = s.assigns
    s = assign(s, adjusting: false)

    {:noreply,
     case result do
       {:ok, body} when version == a.doc.version ->
         s = Board.save(s, body, undo: true, assign: [tracks: %{}])

         if Board.saved?(s) do
           kcal = s.assigns.day.planned.kcal

           s
           |> assign(settled: {a.date, round(kcal - s.assigns.day.target.kcal)}, shift: nil)
           |> put_flash(:info, "Fatto: oggi chiudi a circa #{n(kcal)} kcal.")
         else
           s
         end

       {:ok, _} ->
         put_flash(s, :error, "Nel frattempo è cambiato altro. Riprova.")

       :error ->
         s
         |> assign(settled: {a.date, a.shift && a.shift.gap}, shift: nil)
         |> put_flash(
           :info,
           "Con questi tempi non trovo di meglio. Va bene anche così: conta la settimana."
         )
     end}
  end

  def handle_async(:adjust, {:exit, _}, s),
    do:
      {:noreply,
       s |> assign(adjusting: false) |> put_flash(:error, "Non ci sono riuscito. Riprova.")}

  # --------------------------------------------------------------- template

  defp shift_text(%{gap: gap}, day) when gap > 0,
    do:
      "Con quello che hai mangiato fuori menù oggi arrivi a #{n(day.planned.kcal)} kcal, #{n(gap)} oltre il piano."

  defp shift_text(%{gap: gap}, day),
    do: "Oggi arrivi a #{n(day.planned.kcal)} kcal, #{n(-gap)} sotto il piano."

  defp shift_action(%{gap: gap, slots: slots}) do
    what =
      case slots do
        ["lunch"] ->
          {"il pranzo", "a pranzo"}

        [slot] ->
          {"la #{String.downcase(slotname(slot))}", "a #{String.downcase(slotname(slot))}"}

        _ ->
          {"il resto di oggi", "nel resto di oggi"}
      end

    if gap > 0, do: "Alleggerisci #{elem(what, 0)}", else: "Più sostanza #{elem(what, 1)}"
  end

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
