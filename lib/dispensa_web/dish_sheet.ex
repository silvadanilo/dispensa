defmodule DispensaWeb.DishSheet do
  @moduledoc """
  What else could I eat? The dishes for one meal, first the ones the pantry can
  make now. The person can ask for a product by touching it or write a few words.
  """
  use Phoenix.Component
  import DispensaWeb.Display
  import DispensaWeb.Parts
  import DispensaWeb.MealParts, only: [home_switch: 1]
  import DispensaWeb.DiscoverSheet, only: [intents: 1]
  alias Dispensa.{Bands, Cookbook, Ideas, Offers, Pieces, Planner, Times, Trials}
  alias DispensaWeb.TrialParts

  @first %{saved: 3, home: 6, longer: 3, shop: 6, book: 6}
  @more 12

  @doc "How many dishes of each list are open at the beginning."
  def first, do: @first

  def more(shown, list) when list in ~w(saved home longer shop book),
    do: Map.update!(shown, String.to_existing_atom(list), &(&1 + @more))

  def more(shown, _), do: shown

  @doc """
  The dishes of `Dispensa.Offers` with what a line says about each. `now` is the
  name of the dish that the meal already has.
  """
  def rows(offers, body, foods, stock, now) do
    tried = Trials.latest(body)

    Map.new(offers, fn {list, ideas} ->
      {list,
       for %{meal: meal, recipe: recipe} <- ideas do
         items = Map.take(meal["items"] || recipe["items"], Map.keys(foods))

         %{
           id: recipe["id"],
           name: recipe["name"],
           meal: meal,
           recipe: recipe,
           pieces: Pieces.list(items, foods),
           totals: Planner.totals(foods, items),
           minutes: recipe["total"],
           hands: Times.needed(recipe),
           easy: Times.easy?(recipe),
           stated: recipe["stated"],
           last: with(%{} = trial <- tried[recipe["id"]], do: TrialParts.summary(trial)),
           now: recipe["name"] == now,
           buy: for(id <- Offers.lacking(items, stock), do: product(foods[id])),
           vote: vote(Ideas.vote(body, recipe))
         }
       end}
    end)
  end

  defp vote(value),
    do: with(name when is_binary(name) <- vote_name(value), do: String.downcase(name))

  defp product(food), do: food |> label(Bands.info(food)) |> String.downcase()

  attr :slot, :string, required: true
  attr :day, :string, required: true, doc: "as it is said: oggi, domani, giovedì 24"
  attr :time, :string, required: true
  attr :ask, :map, required: true, doc: "home, with, query"
  attr :offers, :map, default: nil, doc: "from rows/5, nil while looking"
  attr :looking, :boolean, default: false
  attr :shown, :map, required: true
  attr :starters, :list, required: true, doc: "products at home, `{id, name}`"
  attr :none, :atom, required: true, doc: "from Dispensa.Offers.why_none/3"
  attr :barred, :any, default: nil, doc: "from Dispensa.Offers.barred/3"
  attr :late, :boolean, default: false, doc: "a snack for after dinner"
  attr :discover, :boolean, default: true, doc: "whether the meal is still to come"
  attr :recipes, :string, default: nil, doc: "where the real recipes for this meal are"
  attr :found, :map, default: nil, doc: "a proposal on the page, instead of the lists"
  attr :invent, :string, default: nil, doc: "where to make up a dish, when it can be done"
  attr :invent_title, :string, default: nil
  attr :current, :string, default: nil, doc: "the planned dish, which can be turned down"
  slot :proposal

  def dish_sheet(assigns) do
    assigns =
      assign(assigns,
        asked: asked(assigns),
        lists: lists(assigns),
        limit: Times.limit(assigns.time)
      )

    ~H"""
    <.sheet
      id="idee"
      title={"Scegli #{if @late, do: "per dopo cena", else: the(@slot)}#{if @day != "oggi", do: " di #{@day}"}"}
    >
      <div :if={!@found and @current} class="now">
        <p>Adesso: <b>{@current}</b></p>
        <button type="button" class="text-btn" phx-click="sheet" phx-value-name="dislike">
          Non mi va così
        </button>
      </div>
      <.home_switch on={@ask.home} />
      <.intents :if={@discover} found={@found} />
      <.link :if={!@found and @invent} navigate={@invent} class="secondary wide">
        <.icon name="star" size={20} />{@invent_title}
      </.link>
      {render_slot(@proposal)}
      <form :if={!@found} id="cerca-piatto" phx-change="find" phx-submit="find" role="search">
        <span class="search-box">
          <input
            type="search"
            name="query"
            value={@ask.query}
            maxlength="80"
            autocomplete="off"
            enterkeyhint="search"
            placeholder="Piatto o ingrediente"
            aria-label="Cerca un piatto o un ingrediente"
            phx-debounce="300"
          />
          <button
            :if={@ask.query != ""}
            type="button"
            class="search-clear"
            phx-click="ask-clear"
            aria-label="Pulisci ricerca"
          >
            <.icon name="close" size={18} />
          </button>
        </span>
      </form>
      <p :if={!@found and @starters != []} id="con-cosa" class="muted">
        Parti da qualcosa che hai in casa
      </p>
      <div
        :if={!@found and @starters != []}
        class="chips line"
        role="group"
        aria-labelledby="con-cosa"
      >
        <button
          :for={{id, name} <- @starters}
          type="button"
          class="chip quiet"
          phx-click="with"
          phx-value-id={id}
          aria-pressed={to_string(id in @ask.with)}
        >
          {name}
        </button>
      </div>

      <p :if={!@found and is_nil(@offers)} class="wait" role="status">Guardo cosa si può fare…</p>
      <div
        :if={!@found and @offers != nil}
        class={["offers", @looking && "looking"]}
        aria-busy={to_string(@looking)}
      >
        <div :if={@ask.home and @offers.home == [] and !@looking} class="stack none">
          <p>{none(@none, @asked)}</p>
          <.link :if={@none == :empty} navigate="/casa" class="secondary">
            Segna quello che hai in casa
          </.link>
          <button :if={@none != :empty} type="button" class="secondary" phx-click="home-only">
            Guarda anche con qualcosa da comprare
          </button>
        </div>
        <div :if={!@ask.home and @lists == [] and !@looking} class="stack none">
          <p>{nothing(@asked, @barred)}</p>
          <.link
            :if={match?({:shops, _}, @barred)}
            navigate="/impostazioni?apri=negozi"
            class="secondary"
          >
            Cambia i tuoi negozi
          </.link>
        </div>
        <section :for={{list, title, rows} <- @lists} id={"piatti-#{list}"} aria-label={title}>
          <h2>{title} <small :if={list == :home}>{count(rows, @limit, @asked)}</small></h2>
          <button
            :for={row <- Enum.take(rows, @shown[list])}
            type="button"
            class="row idea"
            phx-click="choose"
            phx-value-id={row.id}
            phx-value-list={list}
          >
            <.plate pieces={row.pieces} size={52} rim={false} />
            <span class="text">
              <b>{row.name}</b>
              <small>{detail(row, if(list != :longer, do: @limit))}</small>
              <small :if={row.last not in [nil, ""]}>L’altra volta: {row.last}</small>
              <small :if={row.buy != []} class="buy">Da comprare: {Enum.join(row.buy, ", ")}</small>
            </span>
          </button>
          <button
            :if={length(rows) > @shown[list]}
            type="button"
            class="text-btn"
            phx-click="more"
            phx-value-list={list}
          >
            {more_text(length(rows) - @shown[list])}
          </button>
        </section>
      </div>
      <.link :if={!@found and @recipes} navigate={@recipes} class="secondary wide">
        Ricette vere, dai siti di cucina
      </.link>
    </.sheet>
    """
  end

  defp lists(%{offers: nil}), do: []

  defp lists(%{offers: offers}) do
    for {list, title} <- [
          saved: "I tuoi piatti salvati",
          home: "Hai già tutto in casa",
          longer: "Hai già tutto, con più tempo",
          shop: "Con qualcosa da comprare",
          book: "Dal ricettario"
        ],
        rows = offers[list],
        rows != [],
        do: {list, title, rows}
  end

  # Who asked for a product also sees what takes longer than the time they have.
  defp detail(row, limit) do
    time =
      cond do
        is_nil(row.minutes) -> nil
        limit && row.hands > limit -> "#{minutes(row.minutes)} min e ne hai #{limit}"
        row.stated -> "#{minutes(row.minutes)} min come l’altra volta"
        row.easy -> "#{minutes(row.minutes)} min, quasi tutti di cottura"
        Cookbook.at_least?(row.recipe) -> "almeno #{minutes(row.minutes)} min"
        true -> "#{minutes(row.minutes)} min"
      end

    [
      if(row.now, do: "già in programma"),
      "#{n(row.totals.kcal)} kcal",
      "#{n(row.totals.protein)} g di proteine",
      time,
      row.vote
    ]
    |> Enum.filter(& &1)
    |> Enum.join(", ")
  end

  defp count(rows, limit, asked) do
    number = if length(rows) == 1, do: "un piatto", else: "#{length(rows)} piatti"

    cond do
      asked -> "#{number} con #{asked}"
      limit -> "#{number} in #{limit} minuti"
      true -> number
    end
  end

  defp more_text(1), do: "Mostrane un altro"
  defp more_text(left), do: "Mostrane altri #{min(left, @more)}"

  # What the person asked for, in their words.
  defp asked(%{ask: ask, starters: starters}) do
    names = for {id, name} <- starters, id in ask.with, do: String.downcase(name)
    words = if Offers.words(ask.query) == [], do: [], else: ["«#{String.trim(ask.query)}»"]
    if names ++ words != [], do: Enum.join(names ++ words, " e ")
  end

  defp none(:empty, _), do: "In casa non risulta ancora niente."

  defp none(_, asked) when is_binary(asked),
    do: "Con quello che hai in casa non esce un piatto con #{asked}."

  defp none(:protein, _),
    do: "In casa manca una proteina per fare un piatto: bastano dei ceci o del tofu."

  defp none(:side, _),
    do: "Una proteina c’è, ma niente da metterci accanto: bastano una verdura o del riso."

  defp none(_, _), do: "Con quello che hai in casa, in questo tempo, non esce un altro piatto."

  # A choice made some time ago is easy to forget.
  defp nothing(nil, _),
    do: "In questo tempo non trovo altro. Dai più tempo al pasto o scrivi cosa ti va."

  defp nothing(asked, :never),
    do: "Nessun piatto con #{asked}: è tra i cibi che hai escluso."

  defp nothing(asked, {:shops, shops}),
    do:
      "Nessun piatto con #{asked}: si trova da #{Enum.join(shops, ", ")}, fuori dai tuoi negozi."

  defp nothing(asked, _), do: "Nessun piatto con #{asked}."

  defp the("lunch"), do: "il pranzo"
  defp the(slot), do: "la #{String.downcase(slotname(slot))}"
end
