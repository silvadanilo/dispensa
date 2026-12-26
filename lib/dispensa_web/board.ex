defmodule DispensaWeb.Board do
  @moduledoc """
  What every kitchen screen loads, refreshes and saves in the same way.

  A screen calls `open/2` on mount and implements `load/1`, which derives its
  own assigns from the shared ones: `doc`, `body`, `foods`, `recipes`, `today`.
  Every change goes through `save/3`: the whole kitchen is one document with an
  optimistic lock, so a second device never loses a change silently.
  """
  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView

  import DispensaWeb.Display,
    only: [
      today_in_rome: 0,
      slotname: 1,
      mealname: 2,
      dayname: 1,
      said: 2,
      label: 2,
      stock_weight: 2
    ]

  alias Dispensa.{
    Bands,
    Costs,
    Discovery,
    Extras,
    Kitchen,
    Pieces,
    Planner,
    Plates,
    Product,
    Swaps,
    Times,
    Trials,
    Undo
  }

  @callback load(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()

  @doc """
  What a page drew from the kitchen and keeps aside, such as the dishes of an
  open sheet, is of no use once another device has changed it. The page drops
  it here, after loading the new kitchen.
  """
  @callback start_over(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  @optional_callbacks start_over: 1

  @stale "Dati aggiornati su un altro dispositivo. Ripeti la modifica."

  def open(socket, extra \\ []) do
    if connected?(socket), do: Discovery.subscribe()
    doc = socket.assigns[:doc] || Kitchen.load(socket.assigns.scope)

    socket
    |> assign(
      today: today_in_rome(),
      base_foods: Discovery.current().foods,
      base_recipes: Kitchen.catalog("recipes"),
      planning: MapSet.new(),
      sheet: nil,
      undo: Phoenix.Flash.get(socket.assigns.flash, :info) && Undo.get(doc.key, doc.version)
    )
    |> assign(extra)
    |> attach_hook(:board, :handle_event, &event/3)
    |> attach_hook(:board, :handle_info, &info/2)
    |> attach_hook(:board, :handle_async, &async/3)
    |> refresh(doc)
  end

  def refresh(socket, doc) do
    a = socket.assigns
    body = doc.body
    foods = Discovery.for_kitchen(a.base_foods, body)

    socket =
      assign(socket,
        doc: doc,
        body: body,
        foods: foods,
        recipes:
          a.base_recipes
          |> Map.merge(Plates.reword(body["recipes"] || %{}, foods))
          |> Trials.timed(body)
      )

    socket.view.load(socket)
  end

  def reload(socket), do: refresh(socket, socket.assigns.doc)

  @doc """
  Save the kitchen. `:message` is shown, `:undo` lets the person take the
  change back until the next one, `:assign` applies only when it succeeds, `:to`
  moves to another page, which keeps the message and the way back.
  With `:follows` the change is a menu composed beside the page for those weeks:
  undoing takes back the choice that asked for it as well, and when another
  device saved first there is nothing to repeat by hand.
  """
  def save(socket, body, opts \\ []) do
    before = socket.assigns.body

    body =
      Kitchen.follow_doubles(
        body,
        Map.merge(socket.assigns.recipes, body["recipes"]),
        socket.assigns.today
      )

    case Kitchen.save(socket.assigns.doc, body) do
      {:ok, doc} ->
        undo =
          cond do
            opts[:undo] -> %{body: before, version: doc.version}
            opts[:follows] && socket.assigns.undo -> %{socket.assigns.undo | version: doc.version}
            true -> nil
          end

        socket = if opts[:message], do: put_flash(socket, :info, opts[:message]), else: socket

        if path = opts[:to] do
          if undo, do: Undo.put(doc.key, doc.version, undo.body)
          push_navigate(socket, to: path)
        else
          socket
          |> assign(undo: undo)
          |> assign(opts[:assign] || [])
          |> refresh(doc)
        end

      :stale ->
        socket =
          socket
          |> assign(undo: nil)
          |> refresh(Kitchen.load(socket.assigns.scope))
          |> start_over()

        if weeks = opts[:follows],
          do: prepare_again(socket, weeks),
          else: put_flash(socket, :error, @stale)

      _ ->
        put_flash(socket, :error, "Salvataggio non riuscito. Riprova.")
    end
  end

  defp start_over(%{view: view} = socket),
    do: if(function_exported?(view, :start_over, 1), do: view.start_over(socket), else: socket)

  def saved?(socket), do: is_nil(Phoenix.Flash.get(socket.assigns.flash, :error))

  # ----------------------------------------------------------------- weeks

  @doc """
  Make sure the weeks of these dates have a menu. Composing one takes a second
  or two, so it happens beside the page, which says that it is being prepared.
  """
  def prepare(socket, dates) do
    a = socket.assigns

    weeks =
      dates
      |> Enum.map(&Kitchen.week_id/1)
      |> Enum.uniq()
      |> Enum.reject(&(&1 in a.planning or &1 < Kitchen.week_id(a.today)))
      |> Enum.filter(&incomplete?(a, &1))

    if weeks == [] or not connected?(socket) do
      waiting = Enum.filter(weeks, &is_nil(a.body["weeks"][&1]))
      assign(socket, planning: MapSet.union(a.planning, MapSet.new(waiting)))
    else
      %{body: body, foods: foods, recipes: recipes, today: today} = a
      tried = tried(a)
      document = {a.doc.key, a.doc.version}

      socket
      |> assign(planning: MapSet.union(a.planning, MapSet.new(weeks)))
      |> start_async({:menu, weeks}, fn ->
        {Dispensa.MenuRuns.compose(document, weeks, body, foods, recipes, today), tried}
      end)
    end
  end

  # What is still missing, if anything, from the kitchen as it is now.
  defp prepare_again(socket, weeks),
    do: socket |> prepare(Enum.map(weeks, &Date.from_iso8601!/1)) |> reload()

  # A meal nobody could fill stays empty: it is tried again only when the
  # person or the shops change something that could help.
  defp incomplete?(a, week) do
    case a.body["weeks"][week] do
      nil ->
        true

      %{"meals" => meals} = plan ->
        first = Date.diff(a.today, Date.from_iso8601!(week))

        empty? =
          Enum.any?(0..6, fn day ->
            day >= first and
              Enum.any?(Kitchen.slots(), fn slot ->
                not is_map_key(meals, Kitchen.key({day, slot})) and
                  not Times.closed?(Kitchen.meal_mode(a.body, week, {day, slot}))
              end)
          end)

        empty? and plan["tried"] != tried(a)
    end
  end

  # What a menu depends on: the choices of the person and the shared products.
  defp tried(a), do: :erlang.phash2({choices(a.body), a.base_foods})

  # Of the answers after cooking only the minutes count.
  defp choices(body) do
    keys =
      ~w(targets stores ratings recipe_ratings weekly_modes plan foods tools rules sweets novelty)

    {Map.take(body, keys), Trials.times(body)}
  end

  defp async({:menu, weeks}, {:ok, {planned, tried}}, socket) do
    a = socket.assigns
    socket = assign(socket, planning: MapSet.difference(a.planning, MapSet.new(weeks)))

    # A vote, a shop or a time changed in the meantime asks for another menu.
    if asked(planned, weeks) == asked(a.body, weeks) do
      body = Enum.reduce(weeks, a.body, &fill(&2, &1, planned, tried))
      body = Map.update!(body, "recipes", &Map.merge(planned["recipes"] || %{}, &1))

      if body == a.body,
        do: {:halt, socket.view.load(socket)},
        else: {:halt, save(socket, body, follows: weeks)}
    else
      {:halt, prepare_again(socket, weeks)}
    end
  end

  defp async({:menu, weeks}, {:exit, _}, socket) do
    socket =
      assign(socket, planning: MapSet.difference(socket.assigns.planning, MapSet.new(weeks)))

    {:halt,
     put_flash(socket, :error, "Il menù non è pronto. Riprova tra poco da «Rifai la settimana».")}
  end

  defp async(_, _, socket), do: {:cont, socket}

  defp asked(body, weeks),
    do: {choices(body), Enum.map(weeks, &(body["weeks"][&1]["modes"] || %{}))}

  # Something may have been logged while the menu was being composed: only the
  # slots still empty are filled.
  defp fill(body, week, planned, tried) do
    fresh = planned["weeks"][week] || %{}
    current = body["weeks"][week] || fresh
    meals = Map.merge(fresh["meals"] || %{}, current["meals"] || %{})
    put_in(body, ["weeks", week], Map.merge(current, %{"meals" => meals, "tried" => tried}))
  end

  # ----------------------------------------------------------------- events

  defp event("dismiss", %{"kind" => "info"}, socket),
    do: {:halt, socket |> clear_flash(:info) |> assign(undo: nil)}

  defp event("dismiss", %{"kind" => "error"}, socket),
    do: {:halt, clear_flash(socket, :error)}

  defp event("dismiss", _, socket), do: {:halt, socket |> clear_flash() |> assign(undo: nil)}
  defp event("close", _, socket), do: {:halt, assign(socket, sheet: nil)}

  defp event("undo", _, socket) do
    case socket.assigns.undo do
      %{body: body, version: version} when version == socket.assigns.doc.version ->
        {:halt, socket |> clear_flash() |> save(body, message: "Annullato.")}

      _ ->
        {:halt,
         socket
         |> clear_flash()
         |> assign(undo: nil)
         |> put_flash(:error, "Non posso più annullare: nel frattempo è cambiato altro.")}
    end
  end

  # A page can stay open across midnight.
  defp event(_, _, socket) do
    today = today_in_rome()
    socket = clear_flash(socket)
    {:cont, if(today != socket.assigns.today, do: midnight(socket, today), else: socket)}
  end

  defp midnight(socket, today), do: socket |> assign(today: today) |> reload()

  defp info(:catalog_changed, socket) do
    foods = Discovery.current().foods
    # Products also displays pending labels and Amazon status. Other views
    # only consume foods, so skip status-only discovery notifications.
    if foods === socket.assigns.base_foods and socket.view != DispensaWeb.ProductsLive do
      {:halt, socket}
    else
      {:halt, socket |> assign(base_foods: foods) |> reload()}
    end
  end

  defp info(_, socket), do: {:cont, socket}

  # ---------------------------------------------------------------- changes

  @doc """
  Change the time for a meal: on that date, on every such weekday, or always.
  Dishes that are quick enough stay, the others are replaced.
  """
  def change_time(socket, date, slot, value, scope, assigns \\ []) do
    a = socket.assigns
    key = {Date.day_of_week(date) - 1, slot}
    column = fn value -> Map.new(0..6, &{{&1, slot}, value}) end

    {weekly, dated} =
      case scope do
        "once" -> {%{}, %{key => value}}
        "weekday" -> {%{key => value}, %{key => "inherit"}}
        "always" -> {column.(value), column.("inherit")}
      end

    case Kitchen.schedule(
           a.body,
           Kitchen.week_id(date),
           a.foods,
           a.recipes,
           weekly,
           dated,
           a.today
         ) do
      {:ok, body} ->
        socket
        |> save(body,
          message: time_message(a, date, slot, value, scope),
          undo: true,
          assign: [sheet: nil] ++ assigns
        )
        |> prepare([date])

      {:error, {:unavailable, _, _}} ->
        put_flash(
          socket,
          :error,
          "In questo tempo non trovo un piatto adatto. Il menù resta com’era."
        )
    end
  end

  defp time_message(a, date, slot, value, scope) do
    label = String.downcase(Times.label(value))
    meal = String.downcase(slotname(slot))

    case scope do
      "once" -> "#{meal(a, date, slot).title}, solo #{said(date, a.today)}: #{label}."
      "weekday" -> "Ogni #{String.downcase(dayname(date))} a #{meal}: #{label}."
      "always" -> "Ogni giorno a #{meal}: #{label}."
    end
  end

  @doc """
  Log a planned meal, or take it back. What was at home changes with it. `note`
  can write something more in the kitchen together with a meal just logged.
  """
  def toggle_done(socket, meal, assigns \\ [], note \\ & &1) do
    a = socket.assigns

    cond do
      is_nil(meal.meal) ->
        socket

      meal.state == :free ->
        body = Extras.reopen(a.body, meal.date, meal.slot)
        body = Enum.reduce(meal.extras, body, &Extras.remove(&2, meal.date, &1["id"]))
        save(socket, body, message: "Torna il piatto previsto.", undo: true)

      meal.state == :done ->
        body = Kitchen.toggle_done(a.body, meal.week, meal.key, a.recipes)
        save(socket, body, message: "#{again(meal)} di nuovo da mangiare.", undo: true)

      Date.compare(meal.date, a.today) == :gt ->
        put_flash(
          socket,
          :error,
          "Questo pasto è nei prossimi giorni. Lo segni quando lo mangi."
        )

      true ->
        body = note.(Kitchen.toggle_done(a.body, meal.week, meal.key, a.recipes))
        save(socket, body, message: eaten(a, meal, body), undo: true, assign: assigns)
    end
  end

  defp again(%{after_dinner: true}), do: "Lo spuntino dopo cena è"
  defp again(meal), do: meal.title

  defp eaten(a, meal, body) do
    finished =
      for {id, qty} <- a.body["stock"],
          qty > 0,
          is_map_key(meal.items, id),
          (body["stock"][id] || 0) <= 0,
          food = a.foods[id],
          do: String.downcase(label(food, Bands.info(food)))

    case finished do
      [] -> "#{meal.title}: segnato."
      names -> "Segnato. In casa hai finito: #{Enum.join(names, ", ")}."
    end
  end

  # ------------------------------------------------------------------ meals

  @doc "Everything a screen says about one meal."
  def meal(a, date, slot) do
    week = Kitchen.week_id(date)
    key = Kitchen.key({Date.day_of_week(date) - 1, slot})
    meal = Kitchen.meals(a.body, week)[key]
    time = Kitchen.meal_mode(a.body, week, {Date.day_of_week(date) - 1, slot})
    free = Extras.free?(meal)
    recipe = if meal && !free, do: Kitchen.recipe(meal, a.recipes)
    items = if recipe, do: Map.take(Kitchen.items(meal, a.recipes), Map.keys(a.foods)), else: %{}
    extras = for e <- Extras.on(a.body, date), e["slot"] == slot, do: e

    %{
      date: date,
      slot: slot,
      title: mealname(slot, meal),
      after_dinner: Kitchen.after_dinner?(meal),
      week: week,
      key: key,
      meal: meal,
      recipe: recipe,
      name: name(recipe, extras),
      items: items,
      pieces: Pieces.list(items, a.foods),
      totals: plus(Planner.totals(a.foods, items), Extras.total(extras)),
      minutes: minutes(meal, recipe),
      easy: easy?(meal, recipe),
      time: time,
      extras: extras,
      pin: is_map(meal) and meal["pin"] == true,
      ready: is_map(meal) and is_binary(meal["ready"]),
      state: state(meal, time, free, map_size(items))
    }
  end

  defp state(_, _, true, _), do: :free
  defp state(%{"done" => true}, _, _, _), do: :done
  defp state(nil, time, _, _), do: if(Times.closed?(time), do: String.to_atom(time), else: :empty)
  defp state(_, _, _, 0), do: :empty
  defp state(_, _, _, _), do: :planned

  defp name(%{"name" => name}, _), do: name
  defp name(_, [_ | _] = extras), do: Enum.map_join(extras, ", ", & &1["name"])
  defp name(_, _), do: nil

  defp easy?(%{"ready" => from}, _) when is_binary(from), do: false
  defp easy?(_, recipe), do: Times.easy?(recipe)

  defp minutes(%{"ready" => from}, _) when is_binary(from), do: 3
  defp minutes(_, %{"total" => total}) when is_number(total), do: total
  defp minutes(_, %{"minutes" => minutes}) when is_number(minutes), do: minutes
  defp minutes(_, _), do: nil

  @doc "The four meals of a day as they are eaten, its extras and how it compares with the plan."
  def day(a, date) do
    slots = Kitchen.day_slots(a.body, Kitchen.week_id(date), Date.day_of_week(date) - 1)
    meals = for {slot, _} <- slots, do: meal(a, date, slot)
    extras = for e <- Extras.on(a.body, date), is_nil(e["slot"]), do: e
    loose = Extras.total(extras)

    eaten =
      for m <- meals, m.state in [:done, :free], reduce: loose do
        acc -> plus(acc, m.totals)
      end

    %{
      date: date,
      meals: meals,
      extras: extras,
      eaten: eaten,
      planned: Enum.reduce(meals, loose, &plus(&2, &1.totals)),
      target: target(a.body, date),
      closed: Enum.all?(meals, &(&1.state in [:done, :free, :out, :skip]))
    }
  end

  @doc "The energy and protein the plan sets for a day, which can differ from the average."
  def target(body, date) do
    t = body["targets"]
    kcal = Enum.at(body["plan"]["days"] || [], Date.day_of_week(date) - 1) || t["kcal"]
    %{kcal: kcal, protein: t["protein"], salt: t["salt"] || 5, fiber: t["fiber"] || 25}
  end

  def plus(a, b) do
    Map.new(~w(kcal protein carbs fat)a, &{&1, a[&1] + b[&1]})
  end

  @doc "The products already needed in the next days, to prefer them in a swap."
  def basket(a, days \\ 7), do: Kitchen.basket(a.body, a.foods, a.recipes, a.today, days)

  @doc "Count extra packs and products to weigh separately, including a new need for the same loose product."
  def purchases(rows, before \\ []) do
    previous = Map.new(before, &{&1.id, &1})

    for row <- rows, reduce: %{count: 0, loose: 0} do
      totals ->
        prior = previous[row.id]

        cond do
          row.packs -> %{totals | count: totals.count + row.packs - ((prior && prior.packs) || 0)}
          is_nil(prior) or row.buy > prior.buy -> %{totals | loose: totals.loose + 1}
          true -> totals
        end
    end
  end

  def hints(a, week), do: Costs.planning(a.body, a.foods, week, a.today)

  @doc "The products to finish first: marked by the person, or close to their date."
  def soon(a) do
    week = Kitchen.week_id(a.today)
    day = Date.day_of_week(a.today) - 1

    dated =
      for {id, until} <- hints(a, week)[:expiries] || %{}, until - day <= 4, into: %{} do
        {id,
         if(until < day,
           do: "scaduto",
           else: "scade #{said(Date.add(a.today, until - day), a.today)}"
         )}
      end

    Map.merge(Map.new(a.body["use_soon"] || %{}, fn {id, _} -> {id, "da finire"} end), dated)
  end

  @doc "When a meal is eaten: a pranzo, dopo cena."
  def at(slot, meal) do
    name = String.downcase(mealname(slot, meal))
    if Kitchen.after_dinner?(meal), do: name, else: "a #{name}"
  end

  @doc "The dishes of the next days that use a product, ready to be listed."
  def uses(a, id, days \\ 7) do
    for {date, slot, meal} <- Swaps.uses(a.body, a.recipes, a.today, days, id) do
      %{
        when: "#{String.capitalize(said(date, a.today))} #{at(slot, meal)}",
        name: Kitchen.recipe(meal, a.recipes)["name"],
        qty: stock_weight(Product.round_qty(Kitchen.items(meal, a.recipes)[id]), a.foods[id])
      }
    end
  end
end
