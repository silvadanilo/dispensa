defmodule DispensaWeb.DiscoverSheet do
  @moduledoc """
  «Vai sul sicuro», «Fammi scoprire», «Sorprendimi»: one proposal at a time inside
  the sheet of a meal, from `Dispensa.Discover`.

  The page keeps in `:found` what a search gave, and nothing of it is written:
  closing the sheet leaves the week as it was. The answer belongs to one kitchen
  (`key/2`). When a meal, a vote, a shop or the stock changes, here or elsewhere,
  the search starts again. A dish saved for later and an answer about a tool do not
  change the others.

  What a dish leaves open is known at once. Which meal can use it is another
  search, made for the dish on the page only, after showing it.
  """
  use Phoenix.Component
  import Phoenix.LiveView, only: [cancel_async: 2, connected?: 1, start_async: 3]
  import DispensaWeb.Display
  import DispensaWeb.Parts
  import DispensaWeb.MealParts, only: [at_least?: 1, cooking_notes: 1, original: 1]
  import DispensaWeb.ToolParts, only: [tool_question: 1]

  alias Dispensa.{
    Bands,
    Cookbook,
    Discover,
    Invention,
    Kitchen,
    Pieces,
    Planner,
    Stores,
    Times,
    Tools
  }

  alias Dispensa.Trials
  alias DispensaWeb.{Board, TasteParts, ToolParts, TrialParts}
  alias Phoenix.LiveView.JS

  @intents [
    {"safe", :safe, "Vai sul sicuro"},
    {"new", :new, "Fammi scoprire"},
    {"surprise", :surprise, "Sorprendimi"}
  ]
  @changed "Nel frattempo è cambiato qualcosa: ho cercato di nuovo."

  # ---------------------------------------------------------------- search

  @doc "Search for an intention, unless it is already on the page: then go back to the lists."
  def open(s, intent) do
    now = s.assigns.found && s.assigns.found.intent

    case List.keyfind(@intents, intent, 0) do
      {_, id, _} when id != now -> s |> begin(id) |> seek()
      _ -> close(s)
    end
  end

  @doc "Back to the lists. The page looks for them again if it needs to."
  def close(s), do: s |> stop() |> assign(found: nil)

  @doc "A dish of the lists that has something to ask before it is chosen."
  def ask(s, dish) do
    a = s.assigns
    dish = Discover.about(a.body, {a.date, a.current.slot}, dish, catalog(a))
    s = begin(s, nil)
    fill(s, %{s.assigns.found | key: key(s.assigns), dishes: [row(dish, a)], history: true})
  end

  defp begin(s, intent) do
    # The lists of the sheet are not on the page meanwhile: they leave it the processor.
    s = if s.assigns.looking, do: s |> cancel_async(:offers) |> assign(asked: nil), else: s

    s
    |> stop()
    |> assign(looking: false)
    |> assign(
      found: %{
        intent: intent,
        key: nil,
        dishes: nil,
        index: 0,
        history: true,
        none: nil,
        note: nil,
        reuse: %{}
      }
    )
  end

  defp stop(s), do: s |> cancel_async(:discover) |> cancel_async(:reuse)

  @doc "Search again when the kitchen is not the one of the answer any more."
  def seek(%{assigns: %{found: found} = a} = s) do
    key = key(a)

    cond do
      found.key == key or not connected?(s) -> s
      is_nil(found.intent) -> close(s)
      true -> start(s, key)
    end
  end

  defp start(%{assigns: %{found: found} = a} = s, key) do
    %{body: body, date: date, home: home} = a
    slot = a.current.slot
    catalog = catalog(a)
    view = Map.take(a, [:body, :foods])

    s
    |> stop()
    |> assign(found: %{found | key: key, dishes: nil, index: 0, none: nil, reuse: %{}})
    |> start_async(:discover, fn ->
      %{foods: foods, recipes: recipes, today: today} = catalog
      options = [home: home, reuse: false]

      result =
        case Discover.find(body, date, slot, foods, recipes, today, found.intent, options) do
          {:ok, %{dishes: dishes} = answer} ->
            {:ok, %{answer | dishes: Enum.map(dishes, &row(&1, view))}}

          none ->
            none
        end

      {key, result}
    end)
  end

  defp catalog(a), do: Map.take(a, [:foods, :recipes, :today])

  # Everything a proposal depends on, and not the recipes that are kept aside.
  defp key(a) do
    body = Map.drop(a.body, ~w(recipes tools))
    {:erlang.phash2(body), a.today, a.date, a.current.slot, a.home}
  end

  @doc "The answers of the searches. One that is late, or for another kitchen, is dropped."
  def async(
        :discover,
        {:ok, {key, result}},
        %{assigns: %{sheet: "ideas", found: %{key: key}}} = s
      ) do
    found = s.assigns.found

    case result do
      {:ok, %{dishes: dishes, history: history}} ->
        fill(s, %{found | dishes: dishes, history: history})

      {:none, reason} ->
        assign(s, found: %{found | dishes: [], none: reason})
    end
  end

  def async(:discover, {:exit, _}, %{assigns: %{found: %{} = found}} = s),
    do: assign(s, found: %{found | dishes: [], none: :failed})

  def async(:reuse, {:ok, {key, id, use}}, %{assigns: %{found: %{key: key} = found}} = s),
    do: assign(s, found: put_in(found.reuse[id], use))

  def async(:reuse, {:exit, _}, %{assigns: %{found: %{} = found}} = s),
    do: assign(s, found: %{found | reuse: settled(found.reuse)})

  def async(_, _, s), do: s

  defp settled(reuse), do: Map.new(reuse, fn {id, use} -> {id, if(use != :looking, do: use)} end)

  # The dish on the page, and then who can use what it leaves.
  defp fill(s, found) do
    dish = shown(found)
    reuse = Map.reject(found.reuse, fn {_, use} -> use == :looking end)
    s = s |> cancel_async(:reuse) |> assign(found: %{found | reuse: reuse})

    if dish && dish.leftovers != [] && not is_map_key(reuse, dish.id) do
      %{body: body, date: date, home: home} = a = s.assigns
      {slot, catalog, key} = {a.current.slot, catalog(a), found.key}

      s
      |> assign(found: %{found | reuse: Map.put(reuse, dish.id, :looking)})
      |> start_async(:reuse, fn ->
        {key, dish.id, Discover.reuse(body, {date, slot}, dish, catalog, home: home)}
      end)
    else
      s
    end
  end

  @doc "The dish on the page, or nil while searching and after the last one."
  def shown(%{dishes: [_ | _] = dishes, index: index}), do: Enum.at(dishes, index)
  def shown(_), do: nil

  # ----------------------------------------------------------------- events

  @doc "The taps on a proposal, except the one that chooses it."
  def act("proposal-next", _, s, %{found: found}),
    do: fill(s, %{found | index: min(found.index + 1, length(found.dishes || [])), note: nil})

  def act("proposal-first", _, s, %{found: found}), do: fill(s, %{found | index: 0, note: nil})

  def act("proposal-again", _, s, %{found: found}),
    do: seek(assign(s, found: %{found | key: nil, note: nil}))

  # The same dish with the doses that were tried. It is still a proposal.
  def act("proposal-doses", _, s, %{found: found} = a) do
    with %{doses: %{} = items} = dish <- shown(found) do
      place = {a.date, a.current.slot}
      tried = %{meal: Map.put(dish.meal, "items", items), recipe: dish.recipe}
      tried = a.body |> Discover.about(place, tried, catalog(a)) |> Map.put(:why, dish.why)

      if a.home and tried.missing != [] do
        note(s, "In casa non c’è abbastanza per le dosi dell’altra volta.")
      else
        dishes = List.replace_at(found.dishes, found.index, row(tried, a))
        # What it leaves is another quantity, and maybe another meal.
        reuse = Map.delete(found.reuse, dish.id)
        fill(s, %{found | dishes: dishes, reuse: reuse, note: nil})
      end
    else
      _ -> s
    end
  end

  def act("proposal-keep", _, s, %{found: found} = a) do
    dish = shown(found)

    cond do
      is_nil(dish) ->
        s

      kept?(a.body, dish) ->
        Board.save(s, Invention.unsave(a.body, dish.id))

      true ->
        case Invention.save_recipe(a.body, portion(dish), dish.why, a.today) do
          {:ok, body} -> Board.save(s, body)
          {:error, message} -> note(s, message)
        end
    end
  end

  # Without the tool, the dishes that need it leave the page and the next one comes.
  def act("tool", params, s, _) do
    s = ToolParts.answer(s, params)

    case s.assigns do
      %{found: %{dishes: [_ | _] = dishes} = found, body: body} ->
        left = Enum.filter(dishes, &(Tools.missing(body, &1.recipe) == []))
        gone = Enum.count(Enum.take(dishes, found.index), &(&1 not in left))
        without = Tools.name(params["id"])

        note =
          if length(left) < length(dishes) and without,
            do: "Segnato: niente #{String.downcase(without)}. Lo cambi in Impostazioni."

        fill(s, %{found | dishes: left, index: found.index - gone, note: note})

      _ ->
        s
    end
  end

  defp portion(%{meal: %{"items" => items}, recipe: %{"items" => own} = recipe})
       when items != own,
       do: Map.put(recipe, "serving", items)

  defp portion(%{recipe: recipe}), do: recipe

  @doc "The dish on the page as `DispensaWeb.TasteParts.answer/3` reads it."
  def tasted(%{meal: meal, recipe: recipe}, %{slot: slot, date: date}),
    do: %{recipe: recipe, items: meal["items"] || recipe["items"], slot: slot, date: date}

  defp kept?(body, dish), do: is_map_key(Invention.saved(body), dish.id)

  defp note(%{assigns: %{found: found}} = s, text), do: assign(s, found: %{found | note: text})

  @doc """
  Check the dish on the page with the kitchen of this moment. `{:ok, socket, body,
  dish}` has the kitchen to save. Otherwise `{:error, socket}` says what changed
  and is already looking for other dishes, or asks about a tool.
  """
  def choose(s, options) do
    before = s.assigns.found.key
    doc = Kitchen.load(s.assigns.scope)
    s = if doc.version == s.assigns.doc.version, do: s, else: Board.refresh(s, doc)

    case s.assigns do
      # The day went on elsewhere, and the page is on another meal.
      %{current: current, found: %{key: key}}
      when is_nil(current) or elem(key, 3) != elem(before, 3) ->
        {:error, s |> close() |> assign(sheet: nil)}

      %{found: %{key: ^before} = found} = a ->
        take(s, a, doc, shown(found), options)

      _ ->
        {:error, if(s.assigns.found, do: note(s, @changed), else: s)}
    end
  end

  defp take(s, _, _, nil, _), do: {:error, s}

  defp take(s, a, doc, dish, options) do
    place = {a.date, a.current.slot}
    options = [home: a.home] ++ options

    case Discover.choose(doc, Map.put(dish, :version, doc.version), place, catalog(a), options) do
      {:ok, body} ->
        {:ok, s, body, dish}

      {:error, {:ask, _}} ->
        {:error, s}

      {:error, _} ->
        s = assign(s, found: %{a.found | key: nil})
        {:error, s |> seek() |> then(&if(&1.assigns.found, do: note(&1, @changed), else: &1))}
    end
  end

  # ------------------------------------------------------------------ rows

  # What does not change while the dish is on the page.
  defp row(%{meal: meal, recipe: recipe} = dish, %{body: body, foods: foods}) do
    items = Map.take(meal["items"] || recipe["items"], Map.keys(foods))
    last = Trials.latest(body)[recipe["id"]]

    Map.merge(dish, %{
      last: last,
      doses: Trials.doses(last, items),
      id: recipe["id"],
      pieces: Pieces.list(items, foods),
      totals: Planner.totals(foods, items),
      buy: for(id <- dish.missing, food = foods[id], do: to_buy(food, body)),
      left: for(%{id: id, left: left} <- dish.leftovers, do: {id, amount(left, foods[id])})
    })
  end

  defp product(food), do: food |> label(Bands.info(food)) |> String.downcase()
  defp amount(qty, food), do: "#{stock_weight(qty, food)} di #{product(food)}"

  defp to_buy(food, body) do
    shops = Stores.outlets(food) -- ["Base", "Altro"]
    mine = Enum.filter(shops, &(&1 in body["stores"]["preferred"]))
    shop = List.first(mine ++ shops)
    if shop, do: "#{product(food)} (#{shop_name(shop)})", else: product(food)
  end

  # ------------------------------------------------------------------ view

  attr :found, :map, default: nil

  def intents(assigns) do
    assigns = assign(assigns, all: @intents, now: assigns.found && assigns.found.intent)

    ~H"""
    <div class="intents" role="group" aria-label="Che cosa ti va?">
      <button
        :for={{name, id, text} <- @all}
        type="button"
        phx-click="discover"
        phx-value-intent={name}
        aria-pressed={to_string(@now == id)}
      >
        {text}
      </button>
    </div>
    """
  end

  attr :found, :map, required: true
  attr :body, :map, required: true
  attr :foods, :map, required: true
  attr :today, :any, required: true
  attr :current, :map, required: true

  def proposal(assigns) do
    dish = shown(assigns.found)

    assigns =
      assign(assigns,
        dish: dish,
        limit: Times.limit(assigns.current.time),
        unknown: if(dish, do: Tools.unknown(assigns.body, dish.recipe), else: []),
        kept: dish != nil and kept?(assigns.body, dish)
      )

    ~H"""
    <section class="proposal" aria-label="La proposta" aria-busy={to_string(is_nil(@found.dishes))}>
      <p :if={@found.note} class="note" role="status">{@found.note}</p>
      <p :if={is_nil(@found.dishes)} class="wait" role="status">Cerco un’idea…</p>
      <.nothing :if={@found.dishes != nil and is_nil(@dish)} found={@found} limit={@limit} />
      <.card
        :if={@dish}
        dish={@dish}
        found={@found}
        limit={@limit}
        unknown={@unknown}
        foods={@foods}
        today={@today}
      />
      <details
        :if={@dish}
        id={"non-questo-#{@dish.id}"}
        class="not-this"
        phx-mounted={JS.ignore_attributes("open")}
      >
        <summary>Non mi va così</summary>
        <TasteParts.dislike
          recipe={@dish.recipe}
          items={@dish.meal["items"] || @dish.recipe["items"]}
          foods={@foods}
          slot={@current.slot}
        />
      </details>
      <div class="proposal-more">
        <button
          :if={@dish}
          type="button"
          class="text-btn"
          phx-click="proposal-keep"
          aria-pressed={to_string(@kept)}
        >
          <.icon name={if @kept, do: "done", else: "star"} size={18} />
          {if @kept, do: "Salvato per dopo", else: "Salva per dopo"}
        </button>
        <button type="button" class="text-btn" phx-click="proposal-close">Torna all’elenco</button>
      </div>
      <div :if={@dish} class="proposal-act">
        <.tool_question :if={@unknown != []} tool={hd(@unknown)} />
        <button
          :if={@unknown == []}
          type="button"
          class="primary wide"
          phx-click="proposal-take"
          phx-disable-with="Un momento…"
        >
          Scegli per questo pasto
        </button>
        <div class="pair">
          <button
            :if={@found.intent}
            type="button"
            class="secondary small"
            phx-click="proposal-next"
          >
            Un’altra idea
          </button>
          <button
            :if={@unknown == [] and @current.slot == "snack" and not @current.after_dinner}
            type="button"
            class="text-btn"
            phx-click="proposal-take"
            phx-value-late="yes"
            phx-disable-with="Un momento…"
          >
            Scegli per dopo cena
          </button>
        </div>
      </div>
    </section>
    """
  end

  defp card(assigns) do
    ~H"""
    <article id={"proposta-#{@dish.id}"} phx-hook="Proposal" aria-labelledby="proposta-nome">
      <header>
        <.plate pieces={@dish.pieces} size={76} rim={false} />
        <h2 id="proposta-nome" aria-live="polite">{@dish.recipe["name"]}</h2>
      </header>
      <p :if={@dish.why}>{@dish.why}</p>
      <p :if={!@found.history and @found.index == 0} class="muted">
        Vota i piatti: imparo che cosa ti piace.
      </p>
      <div class="figures">
        <div><span class="big">{n(@dish.totals.kcal)}</span><small>kcal</small></div>
        <div><span class="big">{n(@dish.totals.protein)} g</span><small>proteine</small></div>
        <div :if={@dish.minutes || !Cookbook.real?(@dish.recipe)}>
          <span class="big">{minutes(@dish.minutes)}</span>
          <small>{if at_least?(@dish), do: "minuti almeno", else: "minuti"}</small>
        </div>
      </div>
      <p :if={text = time_line(@dish)}>{text}</p>
      <p :if={@dish.last && TrialParts.sentence(@dish.last) != ""}>
        <b>L’altra volta:</b> {TrialParts.sentence(@dish.last)}
      </p>
      <button
        :if={@dish.doses}
        type="button"
        class="secondary small"
        phx-click="proposal-doses"
      >
        Come l’altra volta
      </button>
      <p :if={@limit && !@dish.fits_time?} class="caution">
        Per questo pasto hai {@limit} minuti: qui ne servono {@dish.hands} di lavoro.
      </p>
      <ul class="ingredients">
        <li :for={piece <- @dish.pieces}>
          <span>{label(piece.food, piece.info)}</span>
          <b>{serving(piece.food, piece.info, piece.qty)}</b>
        </li>
      </ul>
      <p :if={@dish.buy != []}><b>Da comprare:</b> {Enum.join(@dish.buy, ", ")}</p>
      <p :if={@unknown == [] and @dish.recipe["tools"] not in [nil, []]}>
        <b>Serve:</b> {@dish.recipe |> Tools.needed() |> Enum.map(&hd/1) |> Tools.names()}
      </p>
      <div :if={@dish.left != []} class="leftover">
        <p>
          Restano {Enum.map_join(@dish.left, " e ", &elem(&1, 1))}. {leftover_advice()}
        </p>
        <p :if={(use = @found.reuse[@dish.id]) || @found.intent} class="reuse">
          {if is_map(use), do: reuse(use, @foods, @today)}
        </p>
      </div>
      <.cooking_notes pieces={@dish.pieces} />
      <.original recipe={@dish.recipe} />
      <details
        :if={@dish.recipe["steps"] not in [nil, []]}
        phx-mounted={JS.ignore_attributes("open")}
      >
        <summary>Come si fa</summary>
        <ol class="steps">
          <li :for={step <- @dish.recipe["steps"]}>{step}</li>
        </ol>
      </details>
    </article>
    """
  end

  # The reason of a dish can say it already.
  defp time_line(%{why: why, rest: {kind, minutes}, hands: hands}) do
    where = if kind == :chilling, do: "in frigorifero", else: "di cottura"

    if not (is_binary(why) and why =~ "minuti di lavoro"),
      do: "#{hands} minuti di lavoro, poi #{minutes} #{where}."
  end

  defp time_line(_), do: nil

  # Said only when that dish exists.
  defp reuse(%{id: id} = use, foods, today) do
    place = "#{said(use.date, today)} #{Board.at(use.slot, nil)}"
    "Potresti usare #{amount(use.qty, foods[id])} #{place}: #{use.name}."
  end

  defp nothing(assigns) do
    ~H"""
    <div class="stack none">
      <p role="status">{none(@found, @limit)}</p>
      <%= case @found do %>
        <% %{none: nil, dishes: [_ | _]} -> %>
          <button type="button" class="secondary" phx-click="proposal-first">
            Rivedile dall’inizio
          </button>
        <% %{none: :failed} -> %>
          <button type="button" class="secondary" phx-click="proposal-again">Riprova</button>
        <% %{none: {:tools, _}} -> %>
          <.link navigate="/impostazioni#attrezzatura" class="secondary">
            Cambia l’attrezzatura
          </.link>
        <% %{none: :shops} -> %>
          <.link navigate="/impostazioni" class="secondary">Cambia i tuoi negozi</.link>
        <% %{none: :home} -> %>
          <button type="button" class="secondary" phx-click="home-only">
            Guarda anche con qualcosa da comprare
          </button>
        <% %{none: reason} when reason in [:time, :closed] -> %>
          <button type="button" class="secondary" phx-click="sheet" phx-value-name="time">
            Cambia il tempo
          </button>
        <% _ -> %>
      <% end %>
    </div>
    """
  end

  defp none(%{none: nil, dishes: []}, _), do: "Non ho altre idee così."
  defp none(%{none: nil}, _), do: "Le idee così sono finite."
  defp none(%{none: :past}, _), do: "Questo giorno è già passato."
  defp none(%{none: :logged}, _), do: "Questo pasto è già segnato."

  defp none(%{none: :closed}, _),
    do: "Questo pasto non è a casa: per scegliere un piatto dagli del tempo."

  defp none(%{none: {:tools, tools}}, _),
    do: "Senza #{Tools.names(tools)} non trovo un piatto così."

  defp none(%{none: :home}, _), do: "Con quello che hai in casa non esce un piatto così."

  defp none(%{none: :shops}, _),
    do: "Nei tuoi negozi non trovo che cosa serve per un piatto così."

  defp none(%{none: :time}, limit) when is_integer(limit),
    do: "In #{limit} minuti non trovo un piatto così."

  defp none(%{none: :failed}, _), do: "Non sono riuscito a cercare."

  defp none(%{none: :intent}, _),
    do: "Per questo pasto non ho un piatto così. Prova un’altra scelta qui sopra."

  defp none(_, _), do: "Per questo pasto non trovo un piatto. Prova con più tempo o altri negozi."
end
