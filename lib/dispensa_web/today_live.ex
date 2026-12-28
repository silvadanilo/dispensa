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
  import DispensaWeb.DishSheet, only: [dish_sheet: 1]

  alias Dispensa.{
    Bands,
    Cookbook,
    Dishes,
    DynamicRecipes,
    Extras,
    Finder,
    Ideas,
    Invention,
    Kitchen,
    Offers,
    Pairings,
    Pieces,
    Planner,
    Plates,
    Product,
    Sources,
    Stock,
    Substitutions,
    Times,
    Tools
  }

  alias DispensaWeb.{Board, CookbookLive, DiscoverSheet, DishSheet, InventionLive}
  alias DispensaWeb.{ProductParts, Reasons, TasteParts, TrialParts, WeeklyParts}

  @first_products 8
  @max_products 20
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
       home: false,
       home_now: false,
       pantry: %{},
       coming: nil,
       ask: nil,
       asked: nil,
       offers: nil,
       looking: false,
       found: nil,
       shown: DishSheet.first(),
       query: "",
       product_limit: @first_products,
       product: nil,
       draft: nil,
       scope_time: "once",
       adjusting: false,
       settled: nil,
       trial_ask: nil,
       trial_form: nil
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
        product: nil,
        tracks: %{},
        home_now: false,
        draft: nil,
        page_title: if(date == a.today, do: "Oggi", else: dayname(date))
      )

    {:noreply, socket |> Board.prepare([date]) |> Board.reload() |> arrive(params)}
  end

  # «In casa» leads here to choose a dish. The address forgets it at once: going
  # back, or a connection that returns, does not open the sheet again.
  defp arrive(socket, %{"piatti" => "casa"} = params) do
    %{date: date, slot: slot, today: today} = socket.assigns

    if connected?(socket),
      do:
        socket
        |> assign(coming: params["con"] || "")
        |> push_patch(to: path(date, slot, today), replace: true),
      else: socket
  end

  # «Inventa un piatto» leads here with the setting of the person.
  defp arrive(%{assigns: %{current: current}} = socket, %{"piatti" => "tutti"}) do
    %{date: date, slot: slot, today: today} = socket.assigns

    cond do
      not connected?(socket) -> socket
      current == nil or current.state not in [:planned, :empty] -> socket
      true -> push_patch(assign(socket, coming: :all), to: path(date, slot, today), replace: true)
    end
  end

  defp arrive(%{assigns: %{coming: :all}} = socket, _),
    do: socket |> assign(coming: nil) |> choose_among()

  defp arrive(%{assigns: %{coming: id, current: current}} = socket, _) when is_binary(id) do
    socket = assign(socket, coming: nil)

    if current != nil and current.state in [:planned, :empty],
      do:
        socket
        |> assign(home_now: true)
        |> Board.reload()
        |> choose_among(for(^id <- at_hand(socket), do: id)),
      else: socket
  end

  defp arrive(socket, _), do: socket

  defp at_hand(%{assigns: a}), do: for({id, qty} <- a.pantry, qty > 0, do: id)

  @doc """
  Where to choose a dish made with the pantry alone, and with one product if it
  is given: the next lunch or dinner still to eat.
  """
  def cook_path(a, id \\ nil) do
    {date, slot} = next_main(a)

    query =
      [{"giorno", Date.to_iso8601(date)}, {"pasto", @paths[slot]}, {"piatti", "casa"}] ++
        if(id, do: [{"con", id}], else: [])

    "/?" <> URI.encode_query(query)
  end

  @doc "Where the dishes that the app composes for a meal are already open."
  def dishes_path(date, slot),
    do:
      "/?" <>
        URI.encode_query(
          giorno: Date.to_iso8601(date),
          pasto: @paths[slot],
          piatti: "tutti"
        )

  @doc "The date and the slot of that meal."
  def next_main(a) do
    meals = for i <- 0..2, slot <- ~w(lunch dinner), do: {Date.add(a.today, i), slot}
    late? = to_rome(DateTime.utc_now()).hour >= 16
    meals = if late?, do: tl(meals), else: meals

    Enum.find(meals, hd(meals), fn {date, slot} ->
      week = Kitchen.week_id(date)
      key = {Date.day_of_week(date) - 1, slot}
      meal = Kitchen.meals(a.body, week)[Kitchen.key(key)] || %{}

      not (is_map_key(meal, "ready") or meal["done"] == true) and
        not Times.closed?(Kitchen.meal_mode(a.body, week, key))
    end)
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

  def path(date, slot, today, page \\ "/") do
    query =
      if(date != today, do: [{"giorno", Date.to_iso8601(date)}], else: []) ++
        if(slot, do: [{"pasto", @paths[slot]}], else: [])

    if query == [], do: page, else: page <> "?" <> URI.encode_query(query)
  end

  @doc "The slot of an address, such as `cena`."
  def slot(name), do: @names[name]

  # ------------------------------------------------------------------ load

  @impl true
  def load(%{assigns: %{date: nil}} = socket), do: socket

  def load(socket) do
    # Only what is at home: a setting of the person, or for this visit alone when
    # they come from «In casa».
    home = socket.assigns.home_now or socket.assigns.body["home_only"] == true
    a = Map.put(socket.assigns, :home, home)
    day = Board.day(a, a.date)
    slot = a.slot || next(day)
    pantry = Offers.for_meal(a.body, a.foods, a.recipes, a.date, slot, a.today)
    current = Enum.find(day.meals, &(&1.slot == slot))
    monday = Date.beginning_of_week(a.date)

    socket
    |> assign(
      home: home,
      pantry: pantry,
      day: day,
      current: current,
      open: current != nil and current.state in [:planned, :empty, :out, :skip],
      strip: for(i <- 0..6, do: strip(a.body, Date.add(monday, i))),
      waiting: Kitchen.week_id(a.date) in a.planning and current != nil and current.meal == nil,
      doubled: current != nil and Kitchen.doubled?(a.body, a.date, slot || "lunch"),
      shift: shift(a, day),
      asking: TrialParts.asking(a, day),
      tried: TrialParts.known(a, current)
    )
    |> tracks()
    |> then(fn s ->
      assign(s, bands: if(current && current.state == :planned, do: bands(s.assigns), else: []))
    end)
    |> look()
  end

  # The meal of the open sheet may have been eaten meanwhile, and another one
  # taken its place on the page.
  @impl true
  def start_over(socket),
    do: assign(socket, sheet: nil, draft: nil, offers: nil, found: nil, trial_form: nil)

  # After a pizza at lunch, dinner can make up for it. Only a day that moved away
  # from the plan by something outside the menu is worth a question.
  defp shift(%{date: today, today: today} = a, day) do
    open =
      for m <- day.meals, m.state == :planned, not m.pin, not m.weekly, not m.ready, do: m.slot

    gap = round(day.planned.kcal - day.target.kcal)
    outside? = day.extras != [] or Enum.any?(day.meals, &(&1.state == :free))

    if outside? and open != [] and abs(gap) > 0.08 * day.target.kcal and
         a.settled != {today, gap},
       do: %{
         gap: gap,
         slots: open,
         after_dinner: Enum.any?(day.meals, & &1.after_dinner)
       }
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

  # Every piece can be changed by sliding its band. A band keeps its name on the
  # page and the order of its products while the person looks through them. All
  # start again when a vote, a shop or the time changes, here or elsewhere, and
  # with the stock when a product cannot be bought.
  defp tracks(%{assigns: %{current: %{state: state} = current}} = socket)
       when state in [:planned] do
    a = socket.assigns
    ids = Enum.map(current.pieces, & &1.id)
    stock = (a.home or a.body["stores"]["strict"] == true) and a.pantry
    choices = Map.take(a.body, ~w(ratings recipe_ratings stores foods plan rules tools))

    same =
      {a.date, current.slot, choices, current.time, a.home, stock, a.foods, Pairings.learned()}

    cond do
      a.tracks[:for] == same and a.tracks[:ids] == ids ->
        socket

      not connected?(socket) ->
        lists = Map.new(ids, fn id -> {id, {"#{id}-0", [id]}} end)
        assign(socket, tracks: %{for: same, ids: ids, lists: lists, turn: 0})

      true ->
        turn = if a.tracks[:for] == same, do: a.tracks.turn + 1, else: 0
        last = if turn > 0, do: a.tracks.lists, else: %{}
        {socket, lists} = track_lists(socket, current, ids, turn, last)
        assign(socket, tracks: %{for: same, ids: ids, lists: lists, turn: turn})
    end
  end

  defp tracks(socket), do: assign(socket, tracks: %{})

  # Only reuse the initial order on a return to a meal. A swipe needs to
  # preserve its own order and recheck all the other pieces against the new one.
  defp track_lists(socket, current, ids, turn, last) do
    a = socket.assigns
    scope = {a.date, a.today, a.doc.version, a.foods, a.home, Pairings.learned()}

    cached =
      case socket.private[:meal_tracks] do
        {^scope, slots} -> slots
        _ -> %{}
      end

    if turn == 0 and is_map_key(cached, current.slot) do
      {socket, cached[current.slot]}
    else
      kitchen = a |> kitchen(current) |> Pieces.prepare_tracks()
      fresh = ids -- Map.keys(last)
      brands = brands(a, current, fresh, kitchen.avoid)

      lists =
        for id <- ids, into: %{} do
          {name, known} = last[id] || {"#{id}-#{turn}", brands[id]}
          {id, {name, Pieces.choices(kitchen, current.items, id, known)}}
        end

      slots = if turn == 0, do: Map.put(cached, current.slot, lists), else: cached
      {put_private(socket, :meal_tracks, {scope, slots}), lists}
    end
  end

  # Other brands come first when they preserve the steps of an idea.
  defp brands(a, current, ids, avoid) do
    opts = %{
      stock: a.pantry,
      home: a.home,
      month: a.date.month,
      minutes: Times.limit(current.time),
      avoid_ids: avoid
    }

    Ideas.alternative_lists(current.recipe, current.items, ids, a.body, a.foods, opts)
  end

  defp kitchen(a, meal) do
    needed =
      a |> Board.basket() |> Map.fetch!(:rows) |> Enum.map(& &1.id) |> MapSet.new()

    %{
      body: on_that_day(a),
      foods: a.foods,
      home: a.home,
      basket: needed,
      minutes: Times.limit(meal.time),
      month: a.date.month,
      place: {a.date, meal.slot},
      recipe: meal.recipe
    }
  end

  defp bands(a) do
    for piece <- a.current.pieces do
      {name, ids} = a.tracks.lists[piece.id]

      options =
        for id <- ids, food = a.foods[id] do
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
            note: note(a, piece.id, id, items[id])
          }
        end

      index = Enum.find_index(options, & &1.current) || 0
      Map.merge(piece, %{name: name, options: options, index: index})
    end
  end

  defp simple(a), do: %{body: on_that_day(a), foods: a.foods, home: a.home}

  defp on_that_day(a), do: %{a.body | "stock" => a.pantry}

  # On how many approved recipes the swaps of this dish rest, with the links of
  # those of other sites, or nil.
  defp proven_by(%{meal: meal, recipe: recipe}) do
    case meal["proof"] || recipe["proof"] do
      [_ | _] = proof ->
        ids = proof |> Enum.flat_map(& &1["sources"]) |> Enum.uniq()

        text =
          case length(ids) do
            1 -> "Scambio provato da 1 ricetta approvata."
            n -> "Scambio provato da #{n} ricette approvate."
          end

        %{text: text, links: Sources.links(ids)}

      _ ->
        nil
    end
  end

  # Where the food is, and whether putting it in this dish is still to try.
  defp note(%{current: m} = a, old, id, qty) do
    proof = Substitutions.note(m.recipe, m.items, old, id, a.foods, m.slot)

    case Enum.reject([where(a, id, qty), proof], &is_nil/1) do
      [] -> nil
      notes -> Enum.join(notes, " · ")
    end
  end

  defp where(a, id, qty) do
    stock = a.pantry[id] || 0

    cond do
      stock > 0 and stock >= (qty || 0) -> "in casa"
      stock > 0 -> "in casa poco"
      Stock.staple?(id) -> nil
      a.home -> "non in casa"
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

  defp act("home-only", _, s, a) do
    on = not a.home
    s = assign(s, home_now: false)

    if on == (a.body["home_only"] == true),
      do: Board.reload(s),
      else: Board.save(s, Map.put(a.body, "home_only", on))
  end

  defp act("piece", %{"from" => from, "to" => to}, s, %{current: %{state: :planned} = m} = a) do
    {_, allowed} = track = a.tracks[:lists][from] || {nil, []}

    if to != from and to in allowed and is_map_key(m.items, from) do
      items = Pieces.replace(simple(a), m.items, from, to)
      lists = a.tracks.lists |> Map.delete(from) |> Map.put(to, track)

      s
      |> assign(tracks: %{a.tracks | lists: lists, ids: nil})
      |> save_items(m, items)
    else
      s
    end
  end

  defp act("add-band", %{"band" => band}, s, %{current: %{state: :planned} = m} = a)
       when band in ~w(P L V W B T S) do
    case Pieces.additions(kitchen(a, m), m.items, band) do
      [%{id: id} | _] ->
        save_items(s, m, Pieces.add(simple(a), m.items, id),
          message: "Aggiunto: #{piece(a, id)}."
        )

      [] ->
        where = if a.home, do: "In casa non trovo", else: "Con questi limiti non trovo"
        put_flash(s, :error, "#{where} niente di adatto da aggiungere.")
    end
  end

  # The last piece stays: a dish with nothing in it is not a dish.
  defp act("piece-remove", %{"id" => id}, s, %{current: %{state: :planned} = m} = a)
       when is_map_key(m.items, id) and map_size(m.items) > 1,
       do: save_items(s, m, Map.delete(m.items, id), message: "Tolto: #{piece(a, id)}.")

  defp act("done", params, s, a) do
    slot = params["slot"] || (a.current && a.current.slot)
    meal = Enum.find(a.day.meals, &(&1.slot == slot))

    cond do
      is_nil(meal) ->
        s

      # After «Mangiato» the page moves on to the next meal by itself.
      meal.state == :planned and Date.compare(a.date, a.today) != :gt ->
        s = TrialParts.log(s, meal, slot: nil, tracks: %{})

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

        Board.save(s, body, message: message, undo: true, assign: [sheet: nil])

      {:error, reason} ->
        s |> assign(sheet: nil) |> put_flash(:error, reason)
    end
  end

  defp act("sheet", %{"name" => "time"}, s, _), do: assign(s, sheet: "time", scope_time: "once")

  defp act("sheet", %{"name" => "ideas"}, s, _), do: choose_among(s)

  defp act("sheet", %{"name" => "amounts"}, s, a),
    do:
      assign(s,
        sheet: "amounts",
        draft: a.current.items,
        query: "",
        product_limit: @first_products
      )

  defp act("sheet", %{"name" => name}, s, _) when name in ~w(recipe plate more),
    do: assign(s, sheet: name)

  # Asked from the dishes to choose: the search and a proposal are over.
  defp act("sheet", %{"name" => "dislike"}, s, _),
    do: s |> DiscoverSheet.close() |> assign(sheet: "dislike")

  defp act("time-scope", %{"scope" => scope}, s, _) when scope in ~w(once weekday always),
    do: assign(s, scope_time: scope)

  defp act("time", %{"time" => value}, s, %{sheet: "time"} = a) do
    if Times.valid?(value),
      do: Board.change_time(s, a.date, a.current.slot, value, a.scope_time, tracks: %{}),
      else: s
  end

  defp act("find", %{"query" => query}, s, %{ask: %{}} = a),
    do: ask(s, %{a.ask | query: String.slice(query, 0, 80)})

  defp act("ask-clear", _, s, %{ask: %{}} = a),
    do: ask(s, %{a.ask | query: ""})

  # Three products in one dish are already a precise request.
  defp act("with", %{"id" => id}, s, %{ask: %{with: ids}} = a) do
    cond do
      id in ids -> ask(s, %{a.ask | with: List.delete(ids, id)})
      is_map_key(a.foods, id) -> ask(s, %{a.ask | with: Enum.take([id | ids], 3)})
      true -> s
    end
  end

  defp act("more", %{"list" => list}, s, a),
    do: assign(s, shown: DishSheet.more(a.shown, list))

  defp act("choose", %{"id" => id} = params, s, %{sheet: "ideas"} = a) do
    # A saved dish can also be there in a smaller serving, made with what is at home.
    row =
      Enum.find_value(a.offers || %{}, fn {list, rows} ->
        if params["list"] in [nil, to_string(list)], do: Enum.find(rows, &(&1.id == id))
      end)

    cond do
      a.current.state in [:done, :free] -> s
      row && Tools.to_confirm(a.body, row.recipe) != [] -> DiscoverSheet.ask(s, row)
      row -> choose(s, a, row.recipe, row.meal)
      true -> put_flash(s, :error, "Piatto non più disponibile. Riapri l’elenco.")
    end
  end

  # One proposal at a time: nothing is written until the person chooses it.
  defp act("discover", %{"intent" => intent}, s, %{sheet: "ideas"} = a) do
    if Date.compare(a.date, a.today) != :lt,
      do: s |> DiscoverSheet.open(intent) |> look(),
      else: s
  end

  # A second tap finds the sheet closed.
  defp act("proposal" <> _, _, s, a) when a.sheet != "ideas" or is_nil(a.found), do: s
  defp act("proposal-close", _, s, _), do: s |> DiscoverSheet.close() |> look()

  defp act("proposal-take", params, s, _) do
    case DiscoverSheet.choose(s, after_dinner: params["late"] == "yes") do
      {:ok, s, body, dish} -> chosen(s, s.assigns, body, dish.recipe, dish.meal)
      {:error, s} -> s
    end
  end

  defp act("proposal" <> _ = event, params, s, a), do: DiscoverSheet.act(event, params, s, a)

  defp act("tool", params, s, %{sheet: "ideas", found: %{}} = a),
    do: DiscoverSheet.act("tool", params, s, a)

  defp act("after-dinner", _, s, %{current: %{slot: "snack"} = m} = a) do
    case Kitchen.after_dinner(a.body, m.week, m.key, not m.after_dinner, a.today) do
      {:ok, body} ->
        message = if m.after_dinner, do: "Torna a merenda.", else: "Spostato dopo cena."
        # The page stays on this snack, wherever it is in the day.
        s = Board.save(s, body, message: message, undo: true, assign: [slot: "snack"])

        if Board.saved?(s),
          do: push_patch(s, to: path(a.date, "snack", a.today), replace: true),
          else: s

      {:error, reason} ->
        s |> assign(sheet: nil) |> put_flash(:error, reason)
    end
  end

  defp act("draft" <> _, _, s, %{draft: nil}), do: s

  defp act("draft", %{"_target" => ["qty", id]} = params, s, a) when is_map_key(a.draft, id) do
    case Product.number(params["qty"][id], 0.01, 5000) do
      nil -> s
      qty -> assign(s, draft: Map.put(a.draft, id, qty))
    end
  end

  defp act("draft", %{"query" => query}, s, _),
    do: assign(s, query: String.slice(query, 0, 60), product_limit: @first_products)

  defp act("draft-clear", _, s, _),
    do: assign(s, query: "", product_limit: @first_products)

  defp act("more-products", _, s, a), do: assign(s, product_limit: a.product_limit + 30)

  defp act("draft-step", %{"id" => id, "dir" => dir}, s, a) when is_map_key(a.draft, id) do
    assign(s, draft: Map.put(a.draft, id, step(a.foods[id], a.draft[id], dir)))
  end

  defp act("draft-remove", %{"id" => id}, s, a), do: assign(s, draft: Map.delete(a.draft, id))

  defp act("draft-add", %{"id" => id}, s, a) do
    if a.foods[id] && not is_map_key(a.draft, id) && map_size(a.draft) < @max_products,
      do: assign(s, draft: Pieces.add(simple(a), a.draft, id), query: ""),
      else: s
  end

  defp act("draft-save", _, s, a) do
    if a.draft == %{},
      do: put_flash(s, :error, "Il piatto è vuoto. Aggiungi almeno un prodotto."),
      else: save_items(s, a.current, a.draft, assign: [sheet: nil])
  end

  defp act("weekly", _, s, %{current: %{state: state} = m}) when state in [:done, :planned],
    do: WeeklyParts.open(s, m)

  defp act("weekly-" <> _ = event, params, s, a), do: WeeklyParts.act(event, params, s, a)

  defp act("pin", _, s, %{current: %{meal: %{}, state: :planned} = m} = a) do
    body = Kitchen.pin(a.body, m.week, m.key, not m.pin)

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

      s = Board.save(s, body, message: voted(vote, id, a), undo: true, assign: [sheet: nil])
      if vote == "1", do: Board.prepare(s, [a.date]), else: s
    else
      s
    end
  end

  defp act("dislike", params, s, %{sheet: "ideas", found: %{} = found, current: %{} = m}) do
    case DiscoverSheet.shown(found) do
      nil -> s
      dish -> TasteParts.answer(s, params, DiscoverSheet.tasted(dish, m))
    end
  end

  defp act("dislike", params, s, %{current: %{state: :planned} = m}),
    do: TasteParts.answer(s, params, Map.take(m, [:recipe, :items, :slot, :date, :pin]))

  # From «Altro» the sheet closes; the recipe stays open.
  defp act("trial-doses", _, s, %{tried: %{doses: %{} = items}, current: m} = a) do
    closed = if a.sheet == "more", do: [assign: [sheet: nil]], else: []
    save_items(s, m, items, [message: "Dosi dell’altra volta."] ++ closed)
  end

  defp act("trial" <> _ = event, params, s, a), do: TrialParts.act(event, params, s, a)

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

  defp act(event, params, s, a), do: ProductParts.act(event, params, s, a) || s

  defp voted("1", _, _), do: "Non te lo propongo più."

  # A menu that is already there does not change by itself.
  defp voted("5", id, %{current: %{slot: slot}} = a) when slot in ~w(lunch dinner) do
    next = Kitchen.meals(a.body, Kitchen.week_id(Date.add(a.today, 7)))
    there? = next == %{} or Enum.any?(next, fn {_, meal} -> meal["id"] == id end)

    "Voto salvato. Tornerà nei prossimi menù." <>
      if(there?,
        do: "",
        else:
          " Quello della settimana prossima c’è già: per averlo anche lì usa «Rifai la settimana»."
      )
  end

  defp voted(_, _, _), do: "Voto salvato."

  defp forget(body, date),
    do: update_in(body, ["weeks", Kitchen.week_id(date)], &(&1 && Map.delete(&1, "tried")))

  defp save_items(s, m, items, opts \\ []) do
    a = s.assigns
    body = Dishes.put(a.body, a.date, m.slot, items, a.foods, a.recipes)
    Board.save(s, body, [undo: true] ++ opts)
  end

  defp piece(a, id) do
    food = a.foods[id]
    food |> label(Bands.info(food)) |> String.downcase()
  end

  defp choose(s, %{current: m} = a, recipe, meal) do
    recipes = Map.put(a.recipes, recipe["id"], recipe)

    body =
      a.body
      |> DynamicRecipes.remember(recipe)
      |> Kitchen.put_meal(a.date, m.slot, Map.put(meal, "pin", true), recipes)
      |> Kitchen.prune_dynamic_recipes()

    chosen(s, a, body, recipe, meal)
  end

  defp chosen(s, %{current: m} = a, body, recipe, meal) do
    recipes = Map.put(a.recipes, recipe["id"], recipe)
    name = mealname(m.slot, Kitchen.meals(body, m.week)[m.key])

    Board.save(s, body,
      message: "#{name}: #{recipe["name"]}.#{shopping(a, body, recipes, meal)}",
      undo: true,
      assign: [sheet: nil, found: nil, tracks: %{}]
    )
  end

  # What this choice adds to the shopping list of the next days: something for
  # the dish, or what it takes away from another meal.
  defp shopping(a, body, recipes, meal) do
    ids = fn a -> for row <- Board.basket(a).rows, do: row.id end
    new = ids.(%{a | body: body, recipes: recipes}) -- ids.(a)
    names = for id <- new, do: piece(a, id)
    stock = Offers.at_home(a.body, a.foods, a.date, a.today)

    cond do
      new == [] ->
        nil

      length(new) > 3 ->
        " Nella spesa ci sono #{length(new)} prodotti in più."

      Offers.stocked?(Kitchen.items(meal, recipes), stock) ->
        " Per gli altri giorni ho messo in lista #{listed(names)}."

      true ->
        " Nella spesa: #{Enum.join(names, ", ")}."
    end
  end

  # ---------------------------------------------------------- dishes to choose

  defp choose_among(s, ids \\ []) do
    s
    |> DiscoverSheet.close()
    |> assign(sheet: "ideas", offers: nil, asked: nil, shown: DishSheet.first())
    |> ask(%{with: ids, query: "", lead: ids})
  end

  defp ask(s, ask), do: s |> assign(ask: ask, shown: DishSheet.first()) |> look()

  defp look(%{assigns: %{sheet: "ideas", current: %{}, found: %{}}} = s) do
    s = DiscoverSheet.seek(s)
    if s.assigns.found, do: s, else: look(s)
  end

  # The dishes of the open sheet follow the kitchen: with a product finished,
  # bought or voted, here or elsewhere, the search starts again by itself.
  defp look(%{assigns: %{sheet: "ideas", current: %{state: state}} = a} = s)
       when state in [:planned, :empty] do
    kitchen = {a.doc.version, a.today, a.date, a.slot}
    ask = Map.put(a.ask, :home, a.home)
    asked = {kitchen, %{ask | query: Offers.words(ask.query)}}

    cond do
      a.asked == asked ->
        s

      not connected?(s) ->
        s

      true ->
        %{body: body, date: date, foods: foods, recipes: recipes, today: today} = a
        %{slot: slot, name: now} = a.current
        # What was found in another kitchen is no longer a choice.
        offers = if a.asked && elem(a.asked, 0) == kitchen, do: a.offers

        s
        |> cancel_async(:offers)
        |> assign(asked: asked, offers: offers, looking: true)
        |> start_async(:offers, fn ->
          stock = Offers.at_home(body, foods, date, today)

          body
          |> Offers.find(date, slot, foods, recipes, today, ask)
          |> DishSheet.rows(body, foods, stock, now)
        end)
    end
  end

  defp look(s), do: s

  # A product brought from «In casa» opens the row, and what is asked for stays in
  # sight, to be taken away, even if it is finished meanwhile.
  defp starters(%{ask: ask} = a) do
    ids = Offers.starters(on_that_day(a), a.foods, a.current.slot, Board.soon(a))

    for id <- Enum.uniq(ask.lead ++ ids ++ ask.with), food = a.foods[id] do
      {id, label(food, Bands.info(food))}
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

  defp searching?(query), do: String.length(String.trim(query)) >= 2

  @doc """
  Products to add by hand: everything can enter the diary, home first. Those
  the menus can use come before the ones that are only for logging.
  """
  def products(a) do
    if searching?(a.query) do
      Finder.search(a.foods, a.query,
        stock: a.body["stock"],
        preferred: a.body["stores"]["preferred"],
        exact_codes: true,
        limit: map_size(a.foods)
      )
    else
      []
    end
  end

  # A pack that is already in the meal still needs to be distinguished from
  # another pack of the same brand among the products available to add.
  defp product_results(a) do
    {present, available} = Enum.split_with(products(a), &is_map_key(a.draft, &1["id"]))
    full = map_size(a.draft) >= @max_products
    page = if full, do: [], else: Enum.take(available, a.product_limit)
    {present, page} = found(present ++ page) |> Enum.split(length(present))
    %{present: present, page: page, total: length(available), full: full}
  end

  @doc """
  The results, each with what tells two of the same name apart: the brand or
  else the shop, then the pack and finally the code if both match.
  """
  def found(foods) do
    twins = Enum.frequencies_by(foods, &twin_key/1)
    same_size = Enum.frequencies_by(foods, &size_key/1)

    for food <- foods do
      pack = food["pack"]
      size = if twins[twin_key(food)] > 1 and is_number(pack), do: stock_weight(pack, food)
      code = if same_size[size_key(food)] > 1, do: Finder.reference(food)
      detail = [whose(food), size, code] |> Enum.reject(&(&1 in [nil, ""])) |> Enum.join(", ")
      {food, Bands.short(food, 40), detail}
    end
  end

  defp size_key(food), do: {twin_key(food), fmt(food["pack"]), food["unit"]}

  defp twin_key(food),
    do: {String.downcase(Bands.short(food, 40)), String.downcase(whose(food))}

  defp whose(food) do
    if food["brand"] in [nil, "", "Generico"],
      do: ProductParts.place(food),
      else: food["brand"]
  end

  def draft_pieces(a), do: Pieces.list(a.draft, a.foods)
  def draft_totals(a), do: Planner.totals(a.foods, a.draft)

  @impl true
  def handle_async(_, {:exit, {:shutdown, :cancel}}, s), do: {:noreply, s}

  def handle_async(key, result, s) when key in [:discover, :reuse],
    do: {:noreply, DiscoverSheet.async(key, result, s)}

  def handle_async(:offers, {:ok, offers}, s),
    do: {:noreply, assign(s, offers: offers, looking: false)}

  def handle_async(:offers, {:exit, _}, s) do
    {:noreply,
     s
     |> assign(sheet: nil, offers: nil, looking: false)
     |> put_flash(:error, "Non riesco a cercare altri piatti. Riprova.")}
  end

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

  # A conversation with a model: only for the meals still to come.
  defp invent?(%{current: current} = a) do
    current.slot in Invention.slots() and current.state in [:planned, :empty] and
      not a.waiting and Date.compare(a.date, a.today) != :lt and Invention.available?()
  end

  defp after_dinner?(%{current: %{slot: "snack", state: state} = m} = a)
       when state in [:planned, :empty],
       do:
         match?(
           {:ok, _},
           Kitchen.after_dinner(a.body, m.week, m.key, not m.after_dinner, a.today)
         )

  defp after_dinner?(_), do: false

  defp shift_text(%{gap: gap}, day) when gap > 0,
    do:
      "Con quello che hai mangiato fuori menù oggi arrivi a #{n(day.planned.kcal)} kcal, #{n(gap)} oltre il piano."

  defp shift_text(%{gap: gap}, day),
    do: "Oggi arrivi a #{n(day.planned.kcal)} kcal, #{n(-gap)} sotto il piano."

  defp shift_action(%{gap: gap, slots: slots, after_dinner: after_dinner}) do
    what =
      case slots do
        ["lunch"] ->
          {"il pranzo", "a pranzo"}

        ["snack"] when after_dinner ->
          {"il dopo cena", "dopo cena"}

        [slot] ->
          {"la #{String.downcase(slotname(slot))}", "a #{String.downcase(slotname(slot))}"}

        _ ->
          {"il resto di oggi", "nel resto di oggi"}
      end

    if gap > 0, do: "Alleggerisci #{elem(what, 0)}", else: "Più sostanza #{elem(what, 1)}"
  end

  # The page of the real recipes, for a meal still to come.
  defp real_recipes(a) do
    if Cookbook.all() != [] and Date.diff(a.date, a.today) in 0..6,
      do: CookbookLive.path(a.date, a.current.slot, a.today)
  end

  defp reasons(a), do: Reasons.about(a, a.current)

  defp listed([one]), do: one
  defp listed(names), do: Enum.join(Enum.drop(names, -1), ", ") <> " e " <> List.last(names)

  # Said on the page while only what is at home counts, with a way out.
  defp gone(%{home: true, current: %{state: :planned} = meal} = a), do: Reasons.gone(a, meal)
  defp gone(_), do: []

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
  defp add_label("L"), do: "Un'altra proteina"
  defp add_label("V"), do: "Una verdura"
  defp add_label("W"), do: "Un'altra verdura"
  defp add_label("B"), do: "Una base"
  defp add_label("T"), do: "Un tocco"
  defp add_label("S"), do: "Un altro condimento"

  # The figures of the page are of one meal: a sentence gives those of the day,
  # when every meal has something to count.
  defp whole_day(%{shift: %{}}), do: nil

  defp whole_day(%{day: day} = a) do
    states = Enum.map(day.meals, & &1.state)
    gap = round(day.planned.kcal - day.target.kcal)
    total = "Tutta la giornata: #{n(day.planned.kcal)} kcal"

    cond do
      :empty in states -> nil
      :out in states -> "#{total}, senza il pasto fuori."
      close?(day.planned.kcal, day.target.kcal) -> "#{total}, in linea con il piano."
      gap > 0 -> "#{total}, #{n(gap)} oltre il piano.#{whole_week(a)}"
      true -> "#{total}, #{n(-gap)} sotto il piano.#{whole_week(a)}"
    end
  end

  # One richer day is not a mistake when the others make up for it.
  defp whole_week(a) do
    monday = Date.beginning_of_week(a.date)
    days = for i <- 0..6, do: Board.day(a, Date.add(monday, i))

    whole? =
      Enum.all?(days, fn day -> Enum.all?(day.meals, &(&1.state not in [:empty, :out])) end)

    sum = fn key -> days |> Enum.map(& &1[key].kcal) |> Enum.sum() end
    if whole? and close?(sum.(:planned), sum.(:target)), do: " La settimana resta in linea."
  end

  @doc "Extract cooking durations in seconds from recipe steps and cooking notes."
  def recipe_timers(recipe, pieces) do
    texts =
      List.wrap(recipe && recipe["steps"]) ++
        for(
          p <- List.wrap(pieces),
          note = p.food["label_instructions"],
          is_binary(note),
          do: note
        )

    found =
      texts
      |> Enum.flat_map(&extract_durations/1)
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.take(4)

    seconds = if found == [], do: [300, 600, 900], else: found
    Enum.map(seconds, &%{seconds: &1, label: timer_label(&1)})
  end

  @word_nums %{
    "un" => 1,
    "una" => 1,
    "uno" => 1,
    "due" => 2,
    "tre" => 3,
    "quattro" => 4,
    "cinque" => 5,
    "sei" => 6,
    "sette" => 7,
    "otto" => 8,
    "nove" => 9,
    "dieci" => 10,
    "undici" => 11,
    "dodici" => 12,
    "quindici" => 15,
    "venti" => 20,
    "venticinque" => 25,
    "trenta" => 30,
    "quaranta" => 40,
    "quarantacinque" => 45
  }

  defp extract_durations(text) do
    down = String.downcase(text)

    specials =
      []
      |> then(
        &if(String.contains?(down, "mezz'ora") or String.contains?(down, "mezz’ora"),
          do: [1800 | &1],
          else: &1
        )
      )
      |> then(
        &if(String.contains?(down, "quarto d'ora") or String.contains?(down, "quarto d’ora"),
          do: [900 | &1],
          else: &1
        )
      )

    digits =
      Regex.scan(
        ~r/\b(\d+)(?:\s*[-–]\s*(\d+))?\s*(ore|ora|minuti|minuto|min|secondi|secondo|sec)\b/u,
        down
      )
      |> Enum.flat_map(fn [_, a, b, unit] ->
        n = String.to_integer(if(b != "", do: b, else: a))
        to_timer_seconds(n, unit)
      end)

    words =
      Regex.scan(
        ~r/\b(un|una|uno|due|tre|quattro|cinque|sei|sette|otto|nove|dieci|undici|dodici|quindici|venti|venticinque|trenta|quaranta|quarantacinque)\s+(ore|ora|minuti|minuto|secondi|secondo)\b/u,
        down
      )
      |> Enum.flat_map(fn [_, word, unit] ->
        to_timer_seconds(Map.fetch!(@word_nums, word), unit)
      end)

    specials ++ digits ++ words
  end

  defp to_timer_seconds(n, unit) when unit in ~w(secondi secondo sec) and n in 15..300, do: [n]
  defp to_timer_seconds(n, unit) when unit in ~w(minuti minuto min) and n in 1..180, do: [n * 60]
  defp to_timer_seconds(n, unit) when unit in ~w(ore ora) and n in 1..4, do: [n * 3600]
  defp to_timer_seconds(_, _), do: []

  defp timer_label(sec) when sec < 60, do: "#{sec} s"
  defp timer_label(sec) when rem(sec, 3600) == 0, do: "#{div(sec, 3600)} h"
  defp timer_label(sec), do: "#{div(sec, 60)} min"

  defp plate_summary(pieces) do
    pieces
    |> Enum.group_by(& &1.info.band)
    |> Enum.sort_by(fn {band, _} -> Bands.order(band) end)
    |> Enum.map(fn {band, list} ->
      names = Enum.map_join(list, ", ", &label(&1.food, &1.info))
      %{band: band, title: Bands.many(band), names: names}
    end)
  end

  defp plate_legend do
    [
      {"P", "Proteine", "Tofu, tempeh, legumi, burger vegetali, granulare"},
      {"V", "Verdure e frutta", "Verdure fresche o surgelate, insalate, frutta"},
      {"B", "Basi", "Pasta, riso, cereali, pane, patate, avena"},
      {"U", "Zuppe e piatti pronti", "Vellutate, zuppe e piatti unici pronti"},
      {"C", "Colazione e spuntini", "Yogurt, bevande vegetali, barrette, spuntini"},
      {"T", "Tocchi (pallini blu)", "Olio, semi, frutta secca, salse, hummus, lievito"}
    ]
  end

  defp close?(kcal, target), do: abs(kcal - target) <= 0.03 * target

  attr :day, :map, required: true

  # The number and the length of the bar say the same thing: what was eaten and
  # what is still planned today. The line is the plan.
  defp day_meters(assigns) do
    ~H"""
    <div class="meters">
      <.bar label="Calorie" key={:kcal} unit="kcal" day={@day} />
      <.bar label="Proteine" key={:protein} unit="g" day={@day} />
      <p class="legend" aria-hidden="true">
        <span :if={@day.eaten.kcal > 0}><i class="eaten"></i>mangiato</span>
        <span :if={@day.planned.kcal - @day.eaten.kcal >= 1}><i class="planned"></i>previsto</span>
        <span><i class="goal"></i>piano</span>
      </p>
    </div>
    """
  end

  defp bar(%{day: day, key: key} = assigns) do
    target = max(day.target[key], 1)
    total = day.planned[key]
    scale = max(1.25 * target, 1.05 * total)
    share = fn value -> "#{Float.round(value / scale * 100, 1)}%" end

    assigns =
      assign(assigns,
        total: total,
        target: target,
        eaten: share.(min(day.eaten[key], total)),
        planned: share.(max(total - day.eaten[key], 0)),
        goal: share.(target)
      )

    ~H"""
    <div class="meter">
      <span><b>{@label}</b> <em><strong>{n(@total)}</strong> su {n(@target)} {@unit}</em></span>
      <i>
        <b class="eaten" style={"width:#{@eaten}"}></b><b class="planned" style={"width:#{@planned}"}></b><b
          class="goal"
          style={"left:#{@goal}"}
        ></b>
      </i>
    </div>
    """
  end
end
