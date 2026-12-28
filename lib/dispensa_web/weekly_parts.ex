defmodule DispensaWeb.WeeklyParts do
  @moduledoc "The same weekly dish editor on a plate and on the calendar."
  use Phoenix.Component
  import DispensaWeb.Display, only: [dayname: 1, slotname: 1, n: 1]
  import DispensaWeb.Parts
  alias Dispensa.{Finder, Kitchen, Planner, Times, WeeklyDishes}
  alias DispensaWeb.Board

  def open(s, current \\ nil) do
    a = s.assigns
    date = if current, do: current.date, else: a.today
    slot = if current, do: current.slot, else: "dinner"
    source = if current && !current.ready && current.state in [:planned, :done], do: current.meal

    form = %{
      day: Date.day_of_week(date) - 1,
      slot: slot,
      query: "",
      results: [],
      source: source,
      error: nil
    }

    assign(s, sheet: "weekly", weekly_form: form)
  end

  def act("weekly-" <> _, _, s, %{sheet: sheet}) when sheet != "weekly", do: s

  def act("weekly-find", %{"day" => day, "slot" => slot, "query" => query}, s, a)
      when is_binary(query) do
    if day in ~w(0 1 2 3 4 5 6) and slot in Kitchen.slots() do
      form = %{
        a.weekly_form
        | day: String.to_integer(day),
          slot: slot,
          query: String.slice(query, 0, 80),
          error: nil
      }

      assign(s, weekly_form: %{form | results: search(a, form)})
    else
      s
    end
  end

  def act("weekly-use", %{"id" => id}, s, %{weekly_form: form} = a) do
    dish =
      cond do
        id == "current" -> form.source
        id in form.results -> %{"id" => id}
        true -> nil
      end

    if dish do
      place = {form.day, form.slot}

      case WeeklyDishes.put(a.body, place, dish, a.foods, a.recipes, a.today) do
        {:ok, body} ->
          message = "Fissato ogni #{label(form.day, form.slot)}. Le eccezioni restano."
          Board.save(s, body, undo: true, message: message, assign: [sheet: nil])

        {:error, message} ->
          assign(s, weekly_form: %{form | error: message})
      end
    else
      s
    end
  end

  def act("weekly-remove", %{"key" => key}, s, a) do
    if Map.has_key?(WeeklyDishes.all(a.body), key) do
      Board.save(s, WeeklyDishes.remove(a.body, key),
        undo: true,
        assign: [sheet: nil],
        message: "Ripetizione rimossa. I piatti già in calendario restano modificabili."
      )
    else
      s
    end
  end

  def act(_, _, s, _), do: s

  defp search(a, form) do
    words = Finder.words(form.query)
    date = Date.add(a.today, Integer.mod(form.day - Date.day_of_week(a.today) + 1, 7))

    if words == [] do
      []
    else
      for {id, recipe} <- a.recipes,
          form.slot in (recipe["slots"] || []),
          name = Finder.plain(recipe["name"]),
          Enum.all?(words, &Finder.has?(name, &1)),
          WeeklyDishes.eligible?(a.body, %{"id" => id}, a.foods, a.recipes, date, form.slot),
          do: {String.length(name), name, id}
    end
    |> Enum.sort()
    |> Enum.take(16)
    |> Enum.map(&elem(&1, 2))
  end

  defp label(day, slot), do: String.downcase("#{dayname(day)} a #{slotname(slot)}")

  defp warning(nil, _), do: nil

  defp warning(recipe, mode) do
    cond do
      Times.closed?(mode) ->
        "Pasto chiuso nella settimana tipo."

      not Planner.fits_total?(Times.needed(recipe), Times.limit(mode)) ->
        "Il tempo abituale non basta. Puoi aumentarlo in Tempi."

      true ->
        nil
    end
  end

  defp schedule(body, recipes) do
    modes = Kitchen.weekly_modes(body)

    for day <- 0..6,
        slot <- Kitchen.slots(),
        key = Kitchen.key({day, slot}),
        rule = WeeklyDishes.all(body)[key] do
      recipe = recipes[rule["id"]]

      {key, label(day, slot), recipe["name"] || "Piatto non disponibile",
       warning(recipe, modes[{day, slot}])}
    end
  end

  attr :body, :map, required: true
  attr :foods, :map, required: true
  attr :recipes, :map, required: true
  attr :form, :map, required: true

  def editor(assigns) do
    ~H"""
    <.sheet id="weekly-dishes" title="Piatti fissi">
      <% rules = schedule(@body, @recipes) %>
      <div :if={rules != []} class="weekly-list">
        <div :for={{key, when_text, name, note} <- rules} class="row">
          <span class="text">
            <small>Ogni {when_text}</small><b>{name}</b><small :if={note}>{note}</small>
          </span>
          <button
            type="button"
            class="round"
            phx-click="weekly-remove"
            phx-value-key={key}
            aria-label={"Non ripetere più #{name} ogni #{when_text}"}
          >
            <.icon name="trash" />
          </button>
        </div>
      </div>
      <% mode = Kitchen.weekly_modes(@body)[{@form.day, @form.slot}] %>
      <form id="weekly-form" class="stack" phx-change="weekly-find" phx-submit="weekly-find">
        <div class="fields">
          <label>
            Ogni
            <select name="day">
              <option :for={day <- 0..6} selected={day == @form.day} value={day}>
                {dayname(day)}
              </option>
            </select>
          </label>
          <label>
            Pasto
            <select name="slot">
              <option :for={slot <- Kitchen.slots()} selected={slot == @form.slot} value={slot}>
                {slotname(slot)}
              </option>
            </select>
          </label>
        </div>
        <% place = {@form.day, @form.slot} %>
        <% old = WeeklyDishes.all(@body)[Kitchen.key(place)] %>
        <p :if={old} class="note">
          La nuova scelta sostituirà «{@recipes[old["id"]]["name"] || "Piatto non disponibile"}» ogni settimana.
        </p>
        <small class="muted">
          Vale da oggi anche nei menù già pronti, se hai tempo. Restano i pasti registrati, fissati per una data, già cucinati, saltati o fuori casa.
        </small>
        <p :if={Times.closed?(mode)} class="note">
          Pasto chiuso nella settimana tipo. Puoi riaprirlo in Tempi.
        </p>
        <small :if={Times.limit(mode)}>Tempo abituale · {Times.limit(mode)} minuti</small>
        <small :if={@form.source && Times.limit(mode)}>
          {warning(@recipes[@form.source["id"]], mode)}
        </small>
        <button
          :if={@form.source}
          class="secondary wide"
          type="button"
          phx-click="weekly-use"
          phx-value-id="current"
        >
          Fissa «{@recipes[@form.source["id"]]["name"]}» con queste dosi
        </button>
        <label>
          Cerca un piatto per nome
          <input
            type="search"
            name="query"
            value={@form.query}
            placeholder="Es. pizza"
            autocomplete="off"
            maxlength="80"
            phx-debounce="180"
          />
        </label>
      </form>
      <p :if={@form.error} role="alert">{@form.error}</p>
      <p :if={String.trim(@form.query) != "" and @form.results == []} role="status">
        Nessun piatto adatto trovato. Puoi anche aprire un piatto del menù e scegliere Altro → Fissa ogni settimana.
      </p>
      <div class="weekly-list">
        <button
          :for={id <- @form.results}
          type="button"
          class="row"
          phx-click="weekly-use"
          phx-value-id={id}
        >
          <% recipe = @recipes[id] %>
          <span class="text">
            <b>{recipe["name"]}</b>
            <small>
              {n(Planner.totals(@foods, recipe["items"]).kcal)} kcal
              <span :if={time = Times.needed(recipe)}>{" · #{time} min"}</span>
            </small>
            <small :if={Times.limit(mode) && warning(recipe, mode)}>{warning(recipe, mode)}</small>
          </span>
          <span>Fissa</span>
        </button>
      </div>
    </.sheet>
    """
  end
end
