defmodule DispensaWeb.CookbookLive do
  @moduledoc """
  «Ricette»: the recipes of the authorised sites, first the ones that can be
  cooked with what is at home, or all of them to browse, by kind of dish. A recipe
  opens with the products and the grams that
  `Dispensa.Cookbook` chooses for one meal, and with the link to the page that says how
  to make it. From here it goes in a meal of the next days, or among the saved dishes.

  A row says the minutes of the site. The meal that the person came from, or the next
  lunch or dinner, orders what can be cooked by its time, and «Entro N min» leaves
  only the short recipes. Nothing is hidden without that choice.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display
  import DispensaWeb.Parts
  import DispensaWeb.MealParts, only: [cooking_notes: 1]

  alias Dispensa.{Bands, Cookbook, Discover, Invention, Kitchen, Offers, Pieces, Rules}
  alias Dispensa.{Times, Tools}
  alias DispensaWeb.{Board, TodayLive}

  @groups [
    {"piatti", :main, "Pranzo e cena"},
    {"colazione", :breakfast, "Colazione"},
    {"dolci", :sweet, "Dolci"}
  ]
  @views [{"casa", :home, "Con quello che ho"}, {"tutte", :all, "Tutte"}]
  @courses %{
    "primo" => "Primi",
    "secondo" => "Secondi",
    "zuppa" => "Zuppe",
    "insalata" => "Insalate",
    "contorno" => "Contorni",
    "panino" => "Panini e piadine",
    "antipasto" => "Antipasti",
    "salsa" => "Salse",
    "pane" => "Pane e pizze",
    "colazione" => "Colazione",
    "dolce" => "Dolci",
    "bevanda" => "Bevande"
  }
  @page 20
  @first %{0 => @page, 1 => @page, 2 => @page, 3 => @page, :all => @page}
  @days 6
  # What «Entro N min» means for a meal without a limit.
  @short 30
  @changed "Nel frattempo è cambiato qualcosa: controlla le dosi e riprova."
  @at %{
    "breakfast" => "a colazione",
    "lunch" => "a pranzo",
    "snack" => "a merenda",
    "dinner" => "a cena"
  }

  @doc "The address of the page, for a meal to fill."
  def path(date, slot, today), do: TodayLive.path(date, slot, today, "/ricette")

  @impl true
  def mount(params, _session, socket) do
    {:ok,
     Board.open(socket,
       page_title: "Ricette",
       group: group(TodayLive.slot(params["pasto"])),
       query: "",
       view: :home,
       course: nil,
       italian: false,
       courses: %{},
       italians: 0,
       quick: false,
       quicks: 0,
       limit: nil,
       shown: @first,
       wanted: nil,
       home: nil,
       sections: [],
       open: nil
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    today = socket.assigns.today
    slot = TodayLive.slot(params["pasto"])
    date = within(TodayLive.parse(params["giorno"], today), today)

    s =
      if slot,
        do: socket |> to_group(group(slot)) |> assign(wanted: {date, slot}),
        else: socket

    # Board.open already populated the requested group during mount.
    same? = s.assigns.group == socket.assigns.group and limit(s.assigns) == s.assigns.limit
    {:noreply, if(same?, do: s, else: list(s))}
  end

  # A kind of dish belongs to the group where it was chosen.
  defp to_group(%{assigns: %{group: group}} = socket, group), do: socket
  defp to_group(socket, group), do: assign(socket, group: group, course: nil, shown: @first)

  defp group("breakfast"), do: :breakfast
  defp group("snack"), do: :sweet
  defp group(_), do: :main

  defp within(date, today) do
    if Date.diff(date, today) in 0..@days, do: date, else: today
  end

  @impl true
  def load(%{assigns: a} = socket) do
    stock = Offers.counted(a.body, a.foods, a.today, a.today)

    home = if Cookbook.all() != [], do: Cookbook.kitchen(a.body, a.foods, stock)

    socket
    |> assign(home: home, empty: map_size(stock) == 0)
    |> list()
    |> compute()
  end

  @impl true
  def start_over(socket), do: socket

  defp list(%{assigns: %{home: nil}} = socket), do: assign(socket, sections: [])

  defp list(%{assigns: a} = socket) do
    limit = limit(a)

    opts =
      a
      |> Map.take([:view, :query, :course, :italian, :shown])
      |> Map.merge(%{
        date: a.today,
        limit: limit,
        within: if(a.quick, do: within(limit)),
        quick_within: within(limit)
      })

    page = Cookbook.browse(a.home, a.group, opts)

    assign(socket,
      limit: limit,
      sections: page.sections,
      courses: page.courses,
      italians: page.italian,
      quicks: page.quick
    )
  end

  # The minutes of the meal that the list is read for, nil when there is no limit.
  defp limit(a) do
    with {date, slot} <- meal(a) do
      key = {Date.day_of_week(date) - 1, slot}
      Times.limit(Kitchen.meal_mode(a.body, Kitchen.week_id(date), key))
    end
  end

  # The meal that the person came from, or the next main one.
  defp meal(%{wanted: {_, slot} = wanted, group: group} = a),
    do: if(group(slot) == group, do: wanted, else: meal(%{a | wanted: nil}))

  defp meal(%{group: :main} = a), do: TodayLive.next_main(a)
  defp meal(_), do: nil

  defp within(limit), do: limit || @short

  # A new choice starts again from the first rows.
  defp show(socket, changes), do: socket |> assign([shown: @first] ++ changes) |> list()

  # ----------------------------------------------------------------- events

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  defp act("group", %{"name" => name}, s, _) do
    case List.keyfind(@groups, name, 0) do
      {_, group, _} -> s |> to_group(group) |> show([])
      _ -> s
    end
  end

  defp act("view", %{"name" => name}, s, _) do
    case List.keyfind(@views, name, 0) do
      {_, view, _} -> show(s, view: view)
      _ -> s
    end
  end

  # A second tap on a chip takes it off.
  defp act("course", %{"name" => name}, s, a) when is_map_key(@courses, name),
    do: show(s, course: if(a.course != name, do: name))

  defp act("italian", _, s, a), do: show(s, italian: not a.italian)

  defp act("quick", _, s, a), do: show(s, quick: not a.quick)

  defp act("find", %{"query" => query}, s, _) when is_binary(query),
    do: show(s, query: String.slice(query, 0, 80))

  defp act("clear", _, s, _), do: show(s, query: "")

  defp act("more", %{"section" => section}, s, a) when section in ~w(0 1 2 3 all) do
    key = if section == "all", do: :all, else: String.to_integer(section)
    s |> assign(shown: Map.update!(a.shown, key, &(&1 + @page))) |> list()
  end

  defp act("open", %{"id" => id}, s, a) do
    case Cookbook.get(id) do
      nil -> s
      recipe -> open(s, recipe, first_place(a, recipe))
    end
  end

  defp act("place", %{"day" => day, "slot" => slot}, s, %{open: %{recipe: recipe}} = a) do
    with {:ok, date} <- Date.from_iso8601(day),
         true <- Date.diff(date, a.today) in 0..@days and slot in recipe.slots do
      open(s, recipe, {date, slot})
    else
      _ -> s
    end
  end

  defp act("save", _, s, %{open: %{dish: {:ok, %{recipe: recipe}}}} = a) do
    if saved?(a) do
      Board.save(s, Invention.unsave(a.body, recipe["id"]), message: "Tolta dai piatti salvati.")
    else
      case Invention.save_recipe(a.body, recipe, nil, a.today) do
        {:ok, body} ->
          Board.save(s, body, message: "Salvata. La ritrovi tra i tuoi piatti salvati.")

        {:error, message} ->
          put_flash(s, :error, message)
      end
    end
  end

  defp act("choose", _, s, %{sheet: "ricetta", open: %{dish: {:ok, _}}} = a) do
    doc = Kitchen.load(a.scope)

    if doc.version == a.doc.version,
      do: choose(s, a),
      else: s |> Board.refresh(doc) |> put_flash(:error, @changed)
  end

  defp act(_, _, s, _), do: s

  defp choose(s, %{open: %{place: {date, slot} = place, dish: {:ok, dish}}} = a) do
    current = Board.meal(a, date, slot)
    # A week that nobody opened yet has no menu: the other meals come later.
    empty = %{"meals" => %{}, "modes" => %{}, "seed" => 1}
    weeks = Map.put_new(a.body["weeks"] || %{}, Kitchen.week_id(date), empty)
    doc = %{a.doc | body: Map.put(a.body, "weeks", weeks)}
    shown = %{meal: dish.meal, recipe: dish.recipe, version: doc.version}
    options = [after_dinner: current.after_dinner]

    with nil <- closed(current, a.today),
         {:ok, body} <- Discover.choose(doc, shown, place, a, options) do
      Board.save(s, body,
        message: placed(current, dish),
        undo: true,
        to: TodayLive.path(date, slot, a.today)
      )
    else
      {:error, reason} -> put_flash(s, :error, words(reason))
      reason when is_binary(reason) -> put_flash(s, :error, reason)
    end
  end

  defp placed(current, dish) do
    buy = Enum.count(dish.ingredients, & &1.missing)

    said =
      case buy do
        0 -> ""
        1 -> " Quello che manca è in Spesa."
        _ -> " Quello che manca è in Spesa: #{buy} prodotti."
      end

    "#{current.title}: #{dish.recipe["name"]}.#{said}"
  end

  # Why this meal does not take another dish, in the words of the other pages.
  defp closed(%{state: state, date: date} = current, today) do
    cond do
      Date.before?(date, today) -> words(:past)
      state in [:done, :free] -> words(:logged)
      state in [:out, :skip] -> words(:closed)
      current.pin -> "Questo pasto è fissato: togli prima «Fissa»."
      true -> nil
    end
  end

  defp words(:past), do: "Questo giorno è già passato."
  defp words(:logged), do: "Questo pasto è già segnato."

  defp words(:closed),
    do: "Questo pasto non è a casa: per scegliere un piatto dagli del tempo."

  defp words(:never), do: "Hai votato «Mai» per questo piatto."
  defp words(:gone), do: "Un prodotto di questo piatto non è più nel catalogo."
  defp words(:refused), do: "Questo piatto usa un prodotto che hai escluso."
  defp words(:shopping), do: "Per questo piatto manca qualcosa in casa."
  defp words({:taste, rule}), do: "Tra i tuoi gusti hai escluso: #{Rules.name(rule)}."

  defp words({kind, tools}) when kind in [:tools, :ask],
    do: "Ti manca: #{Tools.names(tools)}. Si cambia in Tu, La tua cucina."

  defp words(_), do: @changed

  # ------------------------------------------------------------- the recipe

  defp open(s, recipe, place),
    do: s |> assign(sheet: "ricetta", open: %{recipe: recipe, place: place}) |> compute()

  # The first meal that this recipe is for and that is still to choose. The one
  # that the person came from is the best.
  defp first_place(%{wanted: {_, slot} = wanted} = a, recipe) do
    if slot in recipe.slots, do: wanted, else: first_place(%{a | wanted: nil}, recipe)
  end

  defp first_place(a, %{slots: ["lunch", "dinner"]}), do: TodayLive.next_main(a)

  defp first_place(a, %{slots: [slot | _]}) do
    days = for i <- 0..@days, do: Date.add(a.today, i)
    free = Enum.find(days, &is_nil(closed(Board.meal(a, &1, slot), a.today)))
    {free || a.today, slot}
  end

  defp compute(%{assigns: %{open: %{recipe: recipe, place: {date, slot}}} = a} = s) do
    day = Board.day(a, date)
    time = Kitchen.meal_mode(a.body, Kitchen.week_id(date), {Date.day_of_week(date) - 1, slot})

    goal =
      Invention.goal(%{
        body: a.body,
        slot: slot,
        meals: day.meals,
        eaten: day.eaten,
        target: day.target
      })

    kitchen = Map.put(Map.take(a, [:body, :foods, :recipes, :today]), :goal, goal)
    current = Enum.find(day.meals, &(&1.slot == slot))

    open =
      Map.merge(a.open, %{
        dish: Cookbook.dish(recipe, kitchen, {date, slot}),
        current: current,
        limit: Times.limit(time),
        wanted?: a.wanted == {date, slot},
        obstacle: closed(current, a.today)
      })

    assign(s, open: open)
  end

  defp compute(s), do: s

  defp saved?(%{open: %{dish: {:ok, %{recipe: recipe}}}} = a),
    do: is_map_key(Invention.saved(a.body), recipe["id"])

  # --------------------------------------------------------------- template

  defp invent_path(a) do
    {date, slot} = TodayLive.next_main(a)
    TodayLive.path(date, slot, a.today, "/inventa")
  end

  defp groups, do: @groups
  defp views, do: @views

  # Only the kinds that are here, and the chosen one so that it can be taken off.
  defp chips(:main, counts, chosen) do
    for name <- Cookbook.courses(), counts[name] || name == chosen do
      {name, @courses[name], counts[name] || 0}
    end
  end

  defp chips(_, _, _), do: []

  defp heading(%{key: :all}), do: "Tutte le ricette"
  defp heading(%{key: 3, other: true}), do: "Altre ricette"
  defp heading(%{key: key}), do: title(key)

  defp title(0), do: "Puoi farle ora"
  defp title(1), do: "Manca una cosa"
  defp title(2), do: "Mancano due cose"
  defp title(3), do: "Mancano più cose"

  # In the long list only a short one is written out.
  defp lacking(:all, []), do: "Hai già tutto"

  defp lacking(:all, missing) when length(missing) > 2,
    do: "Mancano #{length(missing)} cose"

  defp lacking(_, []), do: nil
  defp lacking(_, [one]), do: "Manca: #{one}"
  defp lacking(_, missing), do: "Mancano: #{Enum.join(missing, ", ")}"

  # Of a recipe read only in part, «Hai già tutto» would not be true.
  defp short(view, %{recipe: %{partial: true}, missing: []}) when view == :all, do: nil
  defp short(view, row), do: lacking(view, row.missing)
  # Over an hour and a half the hours are easier to read.
  defp short_time(n) when n <= 90, do: "#{n} min"

  defp short_time(n) when rem(n, 60) == 0, do: "#{div(n, 60)} h"
  defp short_time(n), do: "#{div(n, 60)} h #{rem(n, 60)}"

  defp long_time(1), do: "1 minuto"
  defp long_time(n) when n <= 90, do: "#{n} minuti"
  defp long_time(n), do: short_time(n)

  # What the site says, and what these products ask beyond it.
  defp site_time(%{total: total, active: active}, dish) do
    work =
      cond do
        active in [nil, total] -> ""
        total <= 90 -> ", #{active} di preparazione"
        true -> ", #{long_time(active)} di preparazione"
      end

    more =
      if dish && dish["total"] > total,
        do: " Con questi prodotti servono almeno #{long_time(dish["total"])}.",
        else: ""

    "Sul sito: #{long_time(total)}#{work}.#{more}"
  end

  # The limit of the chosen meal when the recipe takes longer. A dish without doses
  # has no meal to choose: only the one that the person came from counts.
  defp over(%{limit: nil}, _, _), do: nil

  defp over(open, recipe, {status, dish}) do
    total =
      if status == :ok,
        do: dish.recipe["total"],
        else: recipe.minutes && recipe.minutes.total

    if total && total > open.limit && (status == :ok or open.wanted?), do: open.limit
  end

  defp days(today), do: for(i <- 0..@days, do: Date.add(today, i))
  defp slots(%{slots: slots}), do: for(s <- Kitchen.slots(), s in slots, do: s)

  defp put_it(%{place: {_, "snack"}, current: %{after_dinner: true}}), do: "Mettila dopo cena"
  defp put_it(%{place: {_, slot}}), do: "Mettila #{@at[slot]}"

  defp whose(true), do: "Le dosi seguono le proporzioni della ricetta, per una porzione."
  defp whose(false), do: "Le dosi sono di Dispensa, per una porzione."

  # Under three quarters of the energy or of the proteins the person should know.
  defp short_of_goal(%{totals: totals, goal: goal}) do
    short =
      for {key, word} <- [kcal: "energia", protein: "proteine"],
          totals[key] < 0.75 * goal[key],
          do: word

    if short != [], do: Enum.join(short, " e ")
  end

  defp to_check(1), do: "un altro ingrediente da controllare sul sito"
  defp to_check(n), do: "altri #{n} ingredienti da controllare sul sito"

  attr :open, :map, required: true
  attr :today, :any, required: true
  attr :foods, :map, required: true
  attr :avoid, :boolean, required: true
  attr :saved, :boolean, required: true

  defp recipe_sheet(assigns) do
    {status, dish} = assigns.open.dish
    items = if status == :ok, do: dish.meal["items"], else: %{}

    assigns =
      assign(assigns,
        dish: dish,
        dosed: status == :ok,
        recipe: assigns.open.recipe,
        pieces: Pieces.list(items, assigns.foods),
        over: over(assigns.open, assigns.open.recipe, assigns.open.dish)
      )

    ~H"""
    <.sheet id="ricetta" title={@recipe.title}>
      <a
        class="secondary wide"
        href={@recipe.url}
        target="_blank"
        rel="noopener noreferrer"
      >
        Apri la ricetta su {@recipe.site}
      </a>
      <form :if={@dosed} id="quando" class="pair" phx-change="place">
        <label>
          Giorno
          <select name="day">
            <option
              :for={date <- days(@today)}
              value={Date.to_iso8601(date)}
              selected={date == elem(@open.place, 0)}
            >
              {String.capitalize(said(date, @today))}
            </option>
          </select>
        </label>
        <label>
          Pasto
          <select name="slot">
            <option
              :for={slot <- slots(@recipe)}
              value={slot}
              selected={slot == elem(@open.place, 1)}
            >
              {slotname(slot)}
            </option>
          </select>
        </label>
      </form>
      <div :if={@dosed} class="figures" aria-live="polite">
        <div>
          <span class="big">{n(@dish.totals.kcal)}</span>
          <small>kcal, obiettivo {n(@dish.goal.kcal)}</small>
        </div>
        <div>
          <span class="big">{n(@dish.totals.protein)} g</span>
          <small>proteine, obiettivo {n(@dish.goal.protein)}</small>
        </div>
      </div>
      <p :if={@dosed and short_of_goal(@dish) != nil} class="caution">
        Resta ben sotto l’obiettivo del pasto per {short_of_goal(@dish)}.
      </p>
      <p :if={!@dosed}>
        Per questa ricetta non so proporre dosi per una porzione: segui quelle del sito.
      </p>
      <ul class="ingredients real">
        <li :for={i <- @dish.ingredients}>
          <span>
            {i.name}<em :if={i.missing}>{if @dosed, do: "da comprare", else: "manca"}</em>
            <small :if={i.food && String.downcase(i.food["name"]) != i.name}>{i.food["name"]}</small>
          </span>
          <b :if={i.qty}>{serving(i.food, Bands.info(i.food), i.qty)}</b>
        </li>
      </ul>
      <p :if={@recipe.more > 0} class="caution">
        {String.capitalize(to_check(@recipe.more))}.
      </p>
      <p class="muted">
        Aglio, cipolla, spezie e aceto non sono in questo elenco: guarda sul sito. {if @dosed,
          do: whose(@dish.followed)}
        {if !@recipe.minutes and @dosed and Cookbook.at_least?(@dish.recipe),
          do: "Servono almeno #{minutes(@dish.recipe["total"])} minuti."}
      </p>
      <p :if={@recipe.minutes} class="muted">
        {site_time(@recipe.minutes, @dosed && @dish.recipe)}
      </p>
      <p :if={@over} class="caution">Per questo pasto hai {@over} minuti.</p>
      <p :if={@avoid} class="caution">
        Prima di cucinarla controlla sul sito che non ci sia qualcosa che eviti.
      </p>
      <.cooking_notes pieces={@pieces} />
      <p :if={@dosed && @open.obstacle} class="caution" role="status">{@open.obstacle}</p>
      <p :if={@dosed && !@open.obstacle && @open.current.state == :planned} class="muted">
        Prende il posto di: {@open.current.name}.
      </p>
      <button
        :if={@dosed && !@open.obstacle}
        type="button"
        class="primary wide"
        phx-click="choose"
        phx-disable-with="Un momento…"
      >
        {put_it(@open)}
      </button>
      <button
        :if={@dosed}
        type="button"
        class="text-btn"
        phx-click="save"
        aria-pressed={to_string(@saved)}
      >
        <.icon name={if @saved, do: "done", else: "star"} size={18} />
        {if @saved, do: "Salvata per dopo", else: "Salva per dopo"}
      </button>
    </.sheet>
    """
  end
end
