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
  import DispensaWeb.Display, only: [today_in_rome: 0]

  alias Dispensa.{Costs, Discovery, Extras, Kitchen, Pieces, Planner, Times}

  @callback load(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()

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
      undo: nil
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

    socket =
      assign(socket,
        doc: doc,
        body: body,
        foods: Discovery.for_kitchen(a.base_foods, body),
        recipes: Map.merge(a.base_recipes, body["recipes"] || %{})
      )

    socket.view.load(socket)
  end

  def reload(socket), do: refresh(socket, socket.assigns.doc)

  @doc """
  Save the kitchen. `:message` is shown, `:undo` lets the person take the
  change back until the next one, `:assign` applies only when it succeeds.
  """
  def save(socket, body, opts \\ []) do
    before = socket.assigns.body

    case Kitchen.save(socket.assigns.doc, body) do
      {:ok, doc} ->
        undo = if opts[:undo], do: %{body: before, version: doc.version}

        socket =
          socket
          |> assign(undo: undo)
          |> assign(opts[:assign] || [])
          |> refresh(doc)

        if opts[:message], do: put_flash(socket, :info, opts[:message]), else: socket

      :stale ->
        socket
        |> assign(undo: nil)
        |> refresh(Kitchen.load(socket.assigns.scope))
        |> put_flash(:error, @stale)

      _ ->
        put_flash(socket, :error, "Salvataggio non riuscito. Riprova.")
    end
  end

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
      |> Enum.reject(&(&1 in a.planning))
      |> Enum.filter(&incomplete?(a, &1))

    if weeks == [] or not connected?(socket) do
      waiting = Enum.filter(weeks, &is_nil(a.body["weeks"][&1]))
      assign(socket, planning: MapSet.union(a.planning, MapSet.new(waiting)))
    else
      %{body: body, foods: foods, recipes: recipes, today: today} = a

      socket
      |> assign(planning: MapSet.union(a.planning, MapSet.new(weeks)))
      |> start_async({:menu, weeks}, fn ->
        Enum.reduce(weeks, body, fn week, body ->
          if body["weeks"][week] do
            Kitchen.fill_missing(body, week, foods, recipes, today)
          else
            {:ok, next} = Kitchen.generate(body, week, foods, recipes, :all, today)
            next
          end
        end)
      end)
    end
  end

  # A meal nobody could fill stays empty: it is tried again only when the
  # person changes something that could help.
  defp incomplete?(a, week) do
    case a.body["weeks"][week] do
      nil ->
        true

      %{"meals" => meals} = plan ->
        first = Date.diff(a.today, Date.from_iso8601!(week))

        plan["tried"] != tried(a.body) and
          Enum.any?(0..6, fn day ->
            day >= first and
              Enum.any?(Kitchen.slots(), fn slot ->
                not is_map_key(meals, Kitchen.key({day, slot})) and
                  not Times.closed?(Kitchen.meal_mode(a.body, week, {day, slot}))
              end)
          end)
    end
  end

  defp tried(body),
    do:
      :erlang.phash2(
        Map.take(body, ~w(targets stores ratings recipe_ratings weekly_modes plan foods))
      )

  defp async({:menu, weeks}, {:ok, planned}, socket) do
    a = socket.assigns
    socket = assign(socket, planning: MapSet.difference(a.planning, MapSet.new(weeks)))

    # Something may have been logged while the menu was being composed: only
    # the slots still empty are filled.
    body =
      Enum.reduce(weeks, a.body, fn week, body ->
        fresh = planned["weeks"][week] || %{}
        current = body["weeks"][week]
        meals = Map.merge(fresh["meals"] || %{}, (current && current["meals"]) || %{})

        plan =
          (current || fresh) |> Map.put("meals", meals) |> Map.put("tried", tried(body))

        put_in(body, ["weeks", week], plan)
      end)
      |> Map.update!("recipes", &Map.merge(planned["recipes"] || %{}, &1))

    {:halt, if(body == a.body, do: socket.view.load(socket), else: save(socket, body))}
  end

  defp async({:menu, weeks}, {:exit, _}, socket) do
    socket =
      assign(socket, planning: MapSet.difference(socket.assigns.planning, MapSet.new(weeks)))

    {:halt,
     put_flash(socket, :error, "Il menù non è pronto. Riprova tra poco da «Rifai la settimana».")}
  end

  defp async(_, _, socket), do: {:cont, socket}

  # ----------------------------------------------------------------- events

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
    {:halt, socket |> assign(base_foods: Discovery.current().foods) |> reload()}
  end

  defp info(_, socket), do: {:cont, socket}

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
      week: week,
      key: key,
      meal: meal,
      recipe: recipe,
      name: name(recipe, extras),
      items: items,
      pieces: Pieces.list(items, a.foods),
      totals: plus(Planner.totals(a.foods, items), Extras.total(extras)),
      minutes: minutes(meal, recipe),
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

  defp minutes(%{"ready" => from}, _) when is_binary(from), do: 3
  defp minutes(_, %{"total" => total}) when is_number(total), do: total
  defp minutes(_, %{"minutes" => minutes}) when is_number(minutes), do: minutes
  defp minutes(_, _), do: nil

  @doc "The four meals of a day, its extras and how it compares with the plan."
  def day(a, date) do
    meals = Enum.map(Kitchen.slots(), &meal(a, date, &1))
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

  def hints(a, week), do: Costs.planning(a.body, a.foods, week, a.today)
end
