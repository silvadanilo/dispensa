defmodule DispensaWeb.InventionLive do
  @moduledoc """
  «Inventa un piatto»: three dishes at the first answer, then corrections in
  words. The figures of a dish are read from the labels each time it is shown,
  and what has to be bought from the pantry of that moment.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display
  import DispensaWeb.Parts
  import DispensaWeb.MealParts, only: [home_switch: 1]

  alias Dispensa.{
    AiAccess,
    Bands,
    Invention,
    Kitchen,
    Offers,
    Pieces,
    Planner,
    Talk,
    Times
  }

  alias DispensaWeb.{Board, TodayLive}

  @elsewhere "La conversazione è cambiata in un’altra scheda. Riprova."
  @late "La risposta non è arrivata. Il tuo messaggio è salvo."
  @first "Proponimi tre piatti"

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.scope
    if connected?(socket), do: Invention.subscribe(scope)

    {:ok,
     Board.open(socket,
       page_title: "Inventa un piatto",
       ai: Invention.available?(),
       talk: Invention.load(scope),
       date: nil,
       slot: nil,
       busy: nil,
       failed: nil,
       input: "",
       revision: 0
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    a = socket.assigns
    date = TodayLive.parse(params["giorno"], a.today)
    slot = TodayLive.slot(params["pasto"])

    if slot in Invention.slots() and Date.compare(date, a.today) != :lt do
      {:noreply, socket |> assign(date: date, slot: slot) |> Board.reload() |> resume()}
    else
      {date, slot} = TodayLive.next_main(a)
      to = TodayLive.path(date, slot, a.today, "/inventa")
      {:noreply, push_patch(socket, to: to, replace: true)}
    end
  end

  @impl true
  def load(%{assigns: %{date: nil}} = socket), do: socket

  def load(%{assigns: a} = socket) do
    day = Board.day(a, a.date)

    assign(socket,
      day: day,
      current: Enum.find(day.meals, &(&1.slot == a.slot)),
      stock: Offers.at_home(a.body, a.foods, a.date, a.today),
      home: a.body["home_only"] == true,
      chat: Invention.about(a.talk.body, a.date, a.slot)
    )
  end

  # The page may have been closed while the answer was being written.
  defp resume(%{assigns: %{chat: chat}} = socket) do
    cond do
      not Talk.waiting?(chat) or match?({_, _}, socket.assigns.busy) ->
        socket

      Talk.pending?(chat, System.system_time(:second)) and connected?(socket) ->
        Process.send_after(self(), :late, 60_000)
        assign(socket, busy: :elsewhere)

      true ->
        assign(socket, failed: @late)
    end
  end

  # ----------------------------------------------------------------- events

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  defp act("sheet", %{"name" => "options"}, s, _), do: assign(s, sheet: "options")

  defp act("delete", _, s, a) do
    s = if match?({_, _}, a.busy), do: cancel_async(s, a.busy), else: s
    :ok = Invention.delete(a.scope)

    s
    |> assign(busy: nil, failed: nil, input: "", revision: a.revision + 1, sheet: nil)
    |> reread()
    |> put_flash(:info, "Conversazione eliminata.")
  end

  defp act(_, _, s, %{busy: busy}) when not is_nil(busy), do: s

  defp act("home-only", _, s, a), do: Board.save(s, Map.put(a.body, "home_only", not a.home))

  defp act("choose", %{"id" => id}, s, a) do
    dish = Invention.dish(a.chat, id)

    cond do
      is_nil(dish) ->
        put_flash(s, :error, "Piatto non più disponibile.")

      not open?(a) ->
        put_flash(s, :error, "Questo pasto è già segnato.")

      reason = obstacle(a, dish) ->
        put_flash(s, :error, reason)

      true ->
        choose(s, a, Invention.recipe(dish, a.slot))
    end
  end

  defp act(_, _, s, %{ai: false}), do: s

  defp act("start", %{"share" => "yes"}, s, a),
    do: keep(s, Map.put(a.chat, "consent_on", Date.to_iso8601(a.today)))

  defp act("start", _, s, _),
    do: put_flash(s, :error, "Per inventare un piatto serve il consenso all’invio dei dati.")

  defp act("compose", %{"text" => text}, s, _) when is_binary(text),
    do: assign(s, input: String.slice(text, 0, 2000))

  defp act("say", %{"text" => text}, s, a) when is_binary(text) do
    with true <- is_binary(a.chat["consent_on"]) and open?(a),
         {:ok, chat} <- Talk.add_user(a.chat, text) do
      s = keep(s, chat)

      if Board.saved?(s),
        do: s |> assign(input: "", revision: a.revision + 1) |> ask(),
        else: s
    else
      {:error, message} -> put_flash(s, :error, message)
      false -> s
    end
  end

  defp act("retry", _, s, a) do
    if Talk.waiting?(a.chat) and open?(a) do
      s = keep(s, Map.put(a.chat, "asked_at", System.system_time(:second)))
      if Board.saved?(s), do: ask(s), else: s
    else
      s
    end
  end

  defp act(_, _, s, _), do: s

  # The page can stay open across midnight: a meal of yesterday does not change.
  defp open?(%{current: %{state: state}} = a),
    do: state in [:planned, :empty] and Date.compare(a.date, a.today) != :lt

  defp obstacle(a, dish) do
    case Invention.obstacle(dish, a) do
      nil -> nil
      :gone -> "Un prodotto di questo piatto non è più nel catalogo."
      :refused -> "Questo piatto usa un prodotto che hai escluso."
      :shopping -> "Per questo piatto manca qualcosa in casa."
    end
  end

  defp choose(s, a, recipe) do
    meal = %{"id" => recipe["id"], "items" => recipe["items"], "pin" => true}
    recipes = Map.put(a.recipes, recipe["id"], recipe)
    week = Kitchen.week_id(a.date)
    empty = %{"meals" => %{}, "modes" => %{}, "seed" => 1}

    body =
      a.body
      |> put_in(["recipes", recipe["id"]], recipe)
      |> Map.update!("weeks", &Map.put_new(&1, week, empty))
      |> Kitchen.put_meal(a.date, a.slot, meal, recipes)
      |> Kitchen.prune_dynamic_recipes()

    Board.save(s, body,
      message: "#{slotname(a.slot)}: #{recipe["name"]}.",
      undo: true,
      to: TodayLive.path(a.date, a.slot, a.today)
    )
  end

  # Every step is saved at once: closing the page loses nothing.
  defp keep(s, chat) do
    case Talk.save(s.assigns.talk, chat) do
      {:ok, talk} -> s |> assign(talk: talk, failed: nil) |> Board.reload()
      _ -> s |> reread() |> put_flash(:error, @elsewhere)
    end
  end

  defp reread(s), do: s |> assign(talk: Invention.load(s.assigns.scope)) |> Board.reload()

  # Paid requests run in a supervised task: closing the page never cancels the
  # settlement, and the answer is saved anyway.
  defp ask(s) do
    %{scope: scope, talk: talk} = a = s.assigns
    key = {:reply, make_ref()}

    meal =
      a
      |> Map.take(~w(body foods recipes today date slot stock home)a)
      |> Map.merge(%{
        meals: a.day.meals,
        eaten: a.day.eaten,
        target: a.day.target,
        minutes: Times.limit(a.current.time),
        soon: Map.keys(Board.soon(a))
      })

    s
    |> assign(busy: key, failed: nil)
    |> start_async(key, fn -> AiAccess.run(fn -> Invention.answer(scope, talk, meal) end) end)
  end

  @impl true
  def handle_async(key, _, %{assigns: %{busy: busy}} = s) when key != busy, do: {:noreply, s}

  def handle_async(_, outcome, s) do
    s = s |> assign(busy: nil) |> reread()

    {:noreply,
     case outcome do
       {:ok, {:ok, _}} -> s
       {:ok, {:error, message}} -> assign(s, failed: message)
       _ -> assign(s, failed: "Il servizio non risponde. Il tuo messaggio è salvo.")
     end}
  end

  @impl true
  def handle_info({:invention, version}, s) do
    if s.assigns.busy == :elsewhere or
         (is_nil(s.assigns.busy) and version > s.assigns.talk.version),
       do: {:noreply, s |> assign(busy: nil, failed: nil) |> reread() |> unanswered()},
       else: {:noreply, s}
  end

  def handle_info(:late, %{assigns: %{busy: :elsewhere}} = s),
    do: {:noreply, s |> assign(busy: nil) |> reread() |> unanswered()}

  def handle_info(_, s), do: {:noreply, s}

  defp unanswered(s),
    do: if(Talk.waiting?(s.assigns.chat), do: assign(s, failed: @late), else: s)

  # --------------------------------------------------------------- template

  defp chips(%{chat: %{"messages" => []}} = a) do
    left = Invention.opened(a.body, a.foods, a.today) ++ Map.keys(Board.soon(a))

    starts =
      for id <- Enum.uniq(left), (a.stock[id] || 0) > 0, food = a.foods[id] do
        "Finiamo: #{food |> label(Bands.info(food)) |> String.downcase()}"
      end

    [@first | Enum.take(starts, 2)] ++ ["Ho voglia di qualcosa di goloso", "Usa quello che ho"]
  end

  defp chips(a) do
    last = List.last(a.chat["messages"])
    if a.busy || a.failed || last["role"] != "assistant", do: [], else: last["chips"] || []
  end

  attr :dish, :map, required: true
  attr :foods, :map, required: true
  attr :stock, :map, required: true
  attr :current, :map, required: true
  attr :day, :map, required: true
  attr :open, :boolean, required: true
  attr :obstacle, :string, default: nil, doc: "why it cannot be chosen now"
  attr :busy, :boolean, required: true

  defp dish_card(%{dish: dish, foods: foods, stock: stock} = assigns) do
    items = Map.take(dish["items"], Map.keys(foods))
    totals = Planner.totals(foods, items)
    name = fn id -> foods[id] |> label(Bands.info(foods[id])) |> String.downcase() end

    assigns =
      assign(assigns,
        pieces: Pieces.list(items, foods),
        totals: totals,
        day_kcal: assigns.day.planned.kcal - assigns.current.totals.kcal + totals.kcal,
        buy: Offers.lacking(items, stock),
        left:
          for {id, qty} <- Invention.leftovers(items, foods, stock) do
            "#{fmt(qty)} #{foods[id]["unit"]} di #{name.(id)}"
          end
      )

    ~H"""
    <article class="dish" id={"piatto-#{@dish["id"]}"} aria-labelledby={"nome-#{@dish["id"]}"}>
      <header>
        <.plate pieces={@pieces} size={64} rim={false} />
        <div>
          <small>{String.capitalize(@dish["style"])}</small>
          <h2 id={"nome-#{@dish["id"]}"}>{@dish["name"]}</h2>
        </div>
      </header>
      <div class="figures">
        <div><span class="big">{n(@totals.kcal)}</span><small>kcal</small></div>
        <div><span class="big">{n(@totals.protein)} g</span><small>proteine</small></div>
        <div><span class="big">{minutes(@dish["minutes"])}</span><small>minuti</small></div>
      </div>
      <p :if={@dish["why"] != ""}>{@dish["why"]}</p>
      <ul class="ingredients">
        <li :for={piece <- @pieces}>
          <span>
            {label(piece.food, piece.info)}<em :if={piece.id in @buy}>da comprare</em>
          </span>
          <b>{serving(piece.food, piece.info, piece.qty)}</b>
        </li>
      </ul>
      <p :if={@left != []} class="caution">
        Ti {if match?([_], @left), do: "resta aperto", else: "restano aperti"}: {Enum.join(
          @left,
          ", "
        )}. Da finire entro due giorni.
      </p>
      <details>
        <summary>Come si fa</summary>
        <p :if={@dish["seasoning"] != []}>
          Ti servono anche: {Enum.join(@dish["seasoning"], ", ")}.
        </p>
        <ol class="steps">
          <li :for={step <- @dish["steps"]}>{step}</li>
        </ol>
      </details>
      <p class="muted">
        Con questo piatto la giornata arriva a {n(@day_kcal)} kcal su {n(@day.target.kcal)}.
      </p>
      <p :if={@open && @obstacle} class="caution">{@obstacle}</p>
      <button
        :if={@open and is_nil(@obstacle)}
        type="button"
        class="primary wide"
        phx-click="choose"
        phx-value-id={@dish["id"]}
        disabled={@busy}
        phx-disable-with="Un momento…"
      >
        Scelgo questo
      </button>
    </article>
    """
  end
end
