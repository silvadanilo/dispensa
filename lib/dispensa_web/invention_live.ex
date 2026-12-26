defmodule DispensaWeb.InventionLive do
  @moduledoc """
  «Inventa un piatto», for each of the four meals: how long the person has, three
  dishes at the first answer, then corrections in words. A dish can also be saved
  for another meal of the same kind. The figures of a dish are read from the labels
  each time it is shown, and what has to be bought from the pantry of that moment.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display
  import DispensaWeb.Parts

  import DispensaWeb.MealParts,
    only: [home_switch: 1, time_text: 1, cooking_notes: 1, original: 1]

  alias Dispensa.{
    AiAccess,
    Bands,
    Invention,
    Kitchen,
    Offers,
    Pieces,
    Planner,
    Rules,
    Stock,
    Talk,
    Times,
    Tools
  }

  alias DispensaWeb.{Board, TodayLive, ToolParts}

  @elsewhere "La conversazione è cambiata in un’altra scheda. Riprova."
  @late "La risposta non è arrivata. Il tuo messaggio è salvo."

  # The words of each meal: the page, the first suggestions, the empty message box.
  @words %{
    "breakfast" => %{
      title: "Inventa una colazione",
      begin: "Inventiamo una colazione",
      the: "la colazione",
      ideas: "tre colazioni",
      chips: ["Proponimi tre colazioni", "Qualcosa di dolce", "Qualcosa di salato"],
      hint: "Per esempio: parto dall’avena",
      saved: "una colazione"
    },
    "snack" => %{
      title: "Inventa una merenda",
      begin: "Inventiamo una merenda",
      the: "la merenda o il dolce dopo cena",
      ideas: "tre idee",
      chips: ["Proponimi tre merende", "Un dolce per dopo cena", "Qualcosa di salato"],
      hint: "Per esempio: parto dal cacao",
      saved: "una merenda"
    },
    "lunch" => %{the: "il pranzo"},
    "dinner" => %{the: "la cena"}
  }
  @main_words %{
    title: "Inventa un piatto",
    begin: "Inventiamo un piatto",
    ideas: "tre piatti",
    chips: ["Proponimi tre piatti", "Ho voglia di qualcosa di goloso"],
    hint: "Per esempio: parto dal tofu",
    saved: "un pranzo o una cena"
  }

  @doc "What the page is called for a meal, also on the button that leads here."
  def title(slot), do: words(slot).title
  defp words(slot), do: Map.merge(@main_words, @words[slot])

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
      {:noreply,
       socket
       |> assign(date: date, slot: slot, page_title: title(slot))
       |> Board.reload()
       |> resume()}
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
    available = Offers.for_meal(a.body, a.foods, a.recipes, a.date, a.slot, a.today)

    assign(socket,
      day: day,
      current: Enum.find(day.meals, &(&1.slot == a.slot)),
      stock: Stock.with_staples(available),
      home: a.body["home_only"] == true,
      saved: saved_first(Invention.saved_dishes(a.body), a.slot),
      chat: Invention.about(a.talk.body, a.date, a.slot)
    )
  end

  # The dishes for this meal come before the others.
  defp saved_first(dishes, slot) do
    {here, others} = Enum.split_with(dishes, &(slot in &1["slots"]))
    here ++ others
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

  defp act("sheet", %{"name" => name}, s, _) when name in ~w(options saved time),
    do: assign(s, sheet: name)

  # Saving does not touch the conversation: it can happen while an answer arrives.
  defp act("save", %{"id" => id}, s, a) do
    with %{} = dish <- Invention.dish(a.chat, id),
         {:ok, body} <- Invention.save(a.body, dish, a.today) do
      Board.save(s, body, message: "Salvato. Lo ritrovi quando scegli #{words(a.slot).saved}.")
    else
      nil -> put_flash(s, :error, "Piatto non più disponibile.")
      {:error, message} -> put_flash(s, :error, message)
    end
  end

  defp act("unsave", %{"id" => id}, s, a) do
    if is_map_key(Invention.saved(a.body), id),
      do: Board.save(s, Invention.unsave(a.body, id), message: "Tolto dai piatti salvati."),
      else: s
  end

  defp act("tool", params, s, _), do: ToolParts.answer(s, params)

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
    dish = Invention.dish(a.chat, id) || Enum.find(a.saved, &(&1["id"] == id))

    cond do
      is_nil(dish) ->
        put_flash(s, :error, "Piatto non più disponibile.")

      not open?(a) ->
        put_flash(s, :error, "Questo pasto è già segnato.")

      reason = obstacle(a, dish) ->
        put_flash(s, :error, reason)

      # The page asks about it first.
      Tools.to_confirm(a.body, dish) != [] ->
        s

      true ->
        choose(s, a, dish)
    end
  end

  defp act(_, _, s, %{ai: false}), do: s

  defp act("start", %{"share" => "yes"}, s, a),
    do: keep(s, Map.put(a.chat, "consent_on", Date.to_iso8601(a.today)))

  defp act("start", _, s, _),
    do: put_flash(s, :error, "Per inventare un piatto serve il consenso all’invio dei dati.")

  defp act("time", %{"time" => value}, s, a) do
    if is_binary(a.chat["consent_on"]) and open?(a) and
         List.keymember?(Invention.times(), value, 0),
       do: s |> assign(sheet: nil) |> keep(Map.put(a.chat, "time", value)),
       else: s
  end

  defp act("compose", %{"text" => text}, s, _) when is_binary(text),
    do: assign(s, input: String.slice(text, 0, 2000))

  defp act("say", %{"text" => text}, s, a) when is_binary(text) do
    with true <- is_binary(a.chat["consent_on"]) and is_binary(time(a)) and open?(a),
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
    here? = a.slot in (dish["slots"] || [a.slot])

    case if(here?, do: Invention.obstacle(dish, a), else: :elsewhere) do
      nil -> nil
      :elsewhere -> "È tra le idee per #{destination(dish)}: lo trovi lì."
      :never -> "Hai votato «Mai» per questo piatto."
      :gone -> "Un prodotto di questo piatto non è più nel catalogo."
      {:taste, rule} -> "Tra i tuoi gusti hai escluso: #{Rules.name(rule)}."
      :refused -> "Questo piatto usa un prodotto che hai escluso."
      {:tools, tools} -> "Ti manca: #{Tools.names(tools)}. Si cambia in Impostazioni."
      :shopping -> "Per questo piatto manca qualcosa in casa."
    end
  end

  # The meals a dish was made for.
  @meals %{
    "breakfast" => "colazione",
    "lunch" => "pranzo",
    "snack" => "merenda o dopo cena",
    "dinner" => "cena"
  }
  defp destination(dish), do: Enum.map_join(dish["slots"] || [], " o ", &@meals[&1])

  # How long the person said they have. A conversation begun before the question
  # existed goes on with the time of the meal.
  defp time(%{chat: %{"time" => value}}), do: value
  defp time(%{chat: %{"messages" => []}}), do: nil
  defp time(%{current: %{time: value}}), do: value

  defp choose(s, a, dish) do
    meal = %{"id" => dish["id"], "items" => dish["items"], "pin" => true}
    week = Kitchen.week_id(a.date)
    empty = %{"meals" => %{}, "modes" => %{}, "seed" => 1}
    body = Invention.remember(a.body, dish)
    recipes = Map.merge(a.recipes, body["recipes"])

    body =
      body
      |> Map.update!("weeks", &Map.put_new(&1, week, empty))
      |> Kitchen.put_meal(a.date, a.slot, meal, recipes)
      |> Kitchen.prune_dynamic_recipes()

    Board.save(s, body,
      message: "#{a.current.title}: #{dish["name"]}.",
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
        minutes: Times.limit(time(a)),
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
      for id <- Enum.uniq(left),
          (a.stock[id] || 0) > 0,
          food = a.foods[id],
          Invention.suits?(food, a.slot) do
        "Finiamo: #{food |> label(Bands.info(food)) |> String.downcase()}"
      end

    [first | others] = words(a.slot).chips
    [first | Enum.take(starts, 2)] ++ others ++ ["Usa quello che ho"]
  end

  defp chips(a) do
    last = List.last(a.chat["messages"])
    dishes = Enum.find(Enum.reverse(a.chat["messages"]), & &1["dishes"])

    # The dishes above were made for another time.
    again =
      if is_map_key(dishes || %{}, "limit") and dishes["limit"] != Times.limit(time(a)),
        do: ["Tre idee per il tempo che ho"],
        else: []

    if a.busy || a.failed || last["role"] != "assistant",
      do: [],
      else: again ++ (last["chips"] || [])
  end

  defp saved?(saved, dish), do: Enum.any?(saved, &(&1["id"] == dish["id"]))

  attr :value, :string, default: nil

  defp time_options(assigns) do
    ~H"""
    <div class="options four" role="group" aria-label="Quanto tempo hai?">
      <button
        :for={{value, text, detail} <- Invention.times()}
        type="button"
        phx-click="time"
        phx-value-time={value}
        aria-pressed={@value && to_string(@value == value)}
      >
        <b>{text}</b><small>{detail}</small>
      </button>
    </div>
    """
  end

  attr :dish, :map, required: true
  attr :foods, :map, required: true
  attr :stock, :map, required: true
  attr :current, :map, required: true
  attr :day, :map, required: true
  attr :open, :boolean, required: true
  attr :obstacle, :string, default: nil, doc: "why it cannot be chosen now"
  attr :busy, :boolean, required: true
  attr :ask, :list, default: [], doc: "tools to confirm before choosing it"
  attr :saved, :boolean, required: true
  attr :id, :string, default: "piatto", doc: "a saved dish may be on the page twice"
  attr :for, :string, default: nil, doc: "the meals it is for, among the saved ones"

  defp dish_card(%{dish: dish, foods: foods, stock: stock} = assigns) do
    items = Map.take(dish["items"], Map.keys(foods))
    totals = Planner.totals(foods, items)
    name = fn id -> foods[id] |> label(Bands.info(foods[id])) |> String.downcase() end
    leftovers = Invention.leftovers(items, foods, stock)

    assigns =
      assign(assigns,
        pieces: Pieces.list(items, foods),
        totals: totals,
        day_kcal: assigns.day.planned.kcal - assigns.current.totals.kcal + totals.kcal,
        buy: Offers.lacking(items, stock),
        within_day:
          Enum.any?(leftovers, fn {id, _} -> Bands.info(foods[id]).role == :mini_cake end),
        left:
          for {id, qty} <- leftovers do
            "#{stock_weight(qty, foods[id])} di #{name.(id)}"
          end
      )

    ~H"""
    <article class="dish" id={"#{@id}-#{@dish["id"]}"} aria-labelledby={"#{@id}-nome-#{@dish["id"]}"}>
      <header>
        <.plate pieces={@pieces} size={64} rim={false} />
        <div>
          <small :if={@dish["style"] || @for}>
            {[@dish["style"], @for && "per #{@for}"]
            |> Enum.filter(& &1)
            |> Enum.join(", ")
            |> String.capitalize()}
          </small>
          <h2 id={"#{@id}-nome-#{@dish["id"]}"}>{@dish["name"]}</h2>
        </div>
      </header>
      <div class="figures">
        <div><span class="big">{n(@totals.kcal)}</span><small>kcal</small></div>
        <div><span class="big">{n(@totals.protein)} g</span><small>proteine</small></div>
        <div :if={@dish["minutes"] || !@dish["link"]}>
          <span class="big">{minutes(@dish["minutes"])}</span>
          <small>{if @dish["at_least"], do: "minuti almeno", else: "minuti"}</small>
        </div>
      </div>
      <p :if={@dish["why"] not in [nil, ""]}>{@dish["why"]}</p>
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
        )}. {if @within_day,
          do: "Consuma i Mini Cake entro 24 ore dall’apertura.",
          else: leftover_advice()}
      </p>
      <.cooking_notes pieces={@pieces} />
      <.original recipe={@dish} />
      <details>
        <summary>Come si fa</summary>
        <p :if={@dish["seasoning"] != []}>
          Ti servono anche: {Enum.join(@dish["seasoning"], ", ")}.
        </p>
        <ol class="steps">
          <li :for={step <- @dish["steps"]}>{step}</li>
        </ol>
      </details>
      <p :if={is_nil(@obstacle)} class="muted">
        Con questo piatto la giornata arriva a {n(@day_kcal)} kcal su {n(@day.target.kcal)}.
      </p>
      <p :if={@open && @obstacle} class="caution">{@obstacle}</p>
      <ToolParts.tool_question
        :if={@open and is_nil(@obstacle) and @ask != []}
        id={"#{@id}-#{@dish["id"]}"}
        tool={hd(@ask)}
      />
      <button
        :if={@open and is_nil(@obstacle) and @ask == []}
        type="button"
        class="primary wide"
        phx-click="choose"
        phx-value-id={@dish["id"]}
        disabled={@busy}
        phx-disable-with="Un momento…"
      >
        Scelgo questo
      </button>
      <button
        type="button"
        class="secondary wide"
        phx-click={if @saved, do: "unsave", else: "save"}
        phx-value-id={@dish["id"]}
      >
        <.icon name={if @saved, do: "close", else: "star"} size={20} />
        {if @saved, do: "Togli dai salvati", else: "Salva per un altro pasto"}
      </button>
    </article>
    """
  end
end
