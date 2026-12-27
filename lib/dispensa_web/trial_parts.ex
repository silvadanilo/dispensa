defmodule DispensaWeb.TrialParts do
  @moduledoc """
  «Com’è venuto?» on the page of the day: one question after a dish that somebody
  cooked, the sheet with the details, and what was said the last time where the
  dish comes back. `Dispensa.Trials` decides what counts.

  The page keeps in `:trial_ask` the meal of the question and in `:trial_form` the
  answers of the open sheet. Both are taken from the server and never from the
  browser, and nothing is written before a tap on an answer.
  """
  use Phoenix.Component
  import DispensaWeb.Display
  import DispensaWeb.Parts
  alias Dispensa.{Bands, Ideas, Kitchen, Rules, Trials}
  alias DispensaWeb.Board
  alias Phoenix.LiveView.JS

  @fields for {field, _, options} <- Trials.choices(),
              into: %{},
              do: {field, Enum.map(options, &elem(&1, 0))}

  # ------------------------------------------------------------------ load

  @doc "The question of the page, or nil when that meal is not logged any more."
  def asking(%{trial_ask: {date, slot}, date: date} = a, day) do
    meal = Enum.find(day.meals, &(&1.slot == slot))

    if meal && Trials.open?(meal.meal, meal.recipe) do
      trial = Trials.get(a.body, date, slot)
      %{meal: meal, trial: trial, vote: Trials.unhappy?(trial) and votable?(a.body, a, meal)}
    end
  end

  def asking(_, _), do: nil

  @doc "What this kitchen knows of the dish on the page: `now`, said about this meal, and `last`."
  def known(_, nil), do: %{open: false, now: nil, last: nil, doses: nil}

  def known(a, %{meal: %{"id" => id} = meal, recipe: %{}} = current) do
    last = Trials.last(a.body, id, current.date, current.slot)

    %{
      open: Trials.open?(meal, current.recipe),
      now: Trials.get(a.body, current.date, current.slot),
      last: last,
      doses: if(current.state == :planned, do: Trials.doses(last, Kitchen.items(meal, a.recipes)))
    }
  end

  def known(_, _), do: known(nil, nil)

  @doc "Log a meal of the page and, when it makes sense, ask how it came out."
  def log(s, meal, assigns) do
    a = s.assigns
    recent? = Date.diff(a.today, meal.date) in 0..1
    dish? = Trials.open?(Map.put(meal.meal, "done", true), meal.recipe)

    if recent? and dish? and Trials.ask?(a.body, meal.date, meal.slot),
      do:
        Board.toggle_done(
          s,
          meal,
          [trial_ask: {meal.date, meal.slot}] ++ assigns,
          &Trials.asked(&1, meal.date, meal.slot)
        ),
      else: Board.toggle_done(s, meal, [trial_ask: nil] ++ assigns)
  end

  # ---------------------------------------------------------------- events

  def act("trial-quick", %{"answer" => value}, s, %{asking: %{meal: meal, trial: trial}} = a) do
    if value in @fields["result"],
      do: write(s, a, meal, Map.put(trial || %{}, "result", value)),
      else: s
  end

  def act("trial-dismiss", _, s, _), do: assign(s, trial_ask: nil, asking: nil)

  def act("trial-vote", _, s, %{asking: %{vote: true, meal: meal, trial: trial}}),
    do: s |> open(meal, trial) |> assign(sheet: "trial-vote")

  def act("trial-open", %{"from" => "asked"}, s, %{asking: %{meal: meal, trial: trial}}),
    do: open(s, meal, trial)

  def act("trial-open", _, s, %{current: %{} = meal, tried: %{open: true, now: trial}}),
    do: open(s, meal, trial)

  def act("trial-set", %{"field" => field, "answer" => value}, s, %{trial_form: %{} = form}) do
    cond do
      value not in (@fields[field] || []) -> s
      form.answers[field] == value -> answers(s, form, Map.delete(form.answers, field))
      true -> answers(s, form, Map.put(form.answers, field, value))
    end
  end

  def act("trial-type", %{"trial" => %{} = typed}, s, %{trial_form: %{} = form}),
    do: answers(s, form, Map.merge(form.answers, typed(typed)))

  def act("trial-save", params, s, %{sheet: "trial", trial_form: %{} = form} = a) do
    write(s, a, form, Map.merge(form.answers, typed(params["trial"])))
  end

  def act("trial-remove", _, s, %{sheet: "trial", trial_form: %{} = form} = a),
    do: write(s, a, form, %{})

  def act("trial-prompts", _, s, a) do
    s = prompts(s, a)
    # Who turns it off does not want the question that is on the page either.
    if Trials.asking(s.assigns.body) == :on, do: s, else: assign(s, trial_ask: nil, asking: nil)
  end

  # A sheet closed meanwhile, or a meal taken back on another device.
  def act(_, _, s, _), do: s

  # The two fields to write in, when they hold text.
  defp typed(%{} = typed),
    do:
      for(
        {field, text} <- typed,
        field in ~w(minutes changes),
        is_binary(text),
        into: %{},
        do: {field, text}
      )

  defp typed(_), do: %{}

  @doc "The switch of `prompt_switch/1`, here and in the settings."
  def prompts(s, a),
    do: Board.save(s, Trials.prompts(a.body, Trials.asking(a.body) != :on))

  defp open(s, meal, trial) do
    form = %{
      date: meal.date,
      slot: meal.slot,
      dish: meal.recipe["id"],
      name: meal.name,
      title: meal.title,
      stated: Trials.stated(meal.recipe),
      known: trial != nil,
      answers: Map.take(trial || %{}, Map.keys(@fields) ++ ~w(minutes changes)),
      error: nil
    }

    assign(s, sheet: "trial", trial_form: form)
  end

  defp answers(s, form, answers),
    do: assign(s, trial_form: %{form | answers: answers, error: nil})

  defp write(s, a, %{date: date, slot: slot} = meal, answers) do
    case Trials.put(a.body, date, slot, answers, a.recipes) do
      # A second tap on the same answer.
      {:ok, body} when body == a.body ->
        if a.sheet == "trial", do: assign(s, sheet: nil), else: s

      {:ok, body} ->
        trial = Trials.get(body, date, slot)
        sheet = if a.sheet == "trial" and vote?(body, a, meal, trial), do: "trial-vote"
        form = if sheet, do: %{a.trial_form | answers: trial}, else: a.trial_form

        Board.save(s, body,
          message: if(trial, do: saved(trial), else: "Tolto."),
          undo: true,
          assign: [sheet: sheet, trial_form: form]
        )

      {:error, message} ->
        if a.sheet == "trial",
          do: assign(s, trial_form: %{a.trial_form | answers: answers, error: message}),
          else: Phoenix.LiveView.put_flash(s, :error, message)
    end
  end

  # Said and not decided: how often a dish comes back is a vote. It is offered once, by
  # the question of the page or after its details, and never to who said it already with a
  # low vote or with «Non mi va così».
  defp vote?(body, a, %{date: date, slot: slot} = meal, trial) do
    before = Trials.get(a.body, date, slot) || %{}
    offered? = match?(%{vote: true, meal: %{date: ^date, slot: ^slot}}, a.asking)
    news? = not Trials.unhappy?(before) or before["again"] != trial["again"]

    Trials.unhappy?(trial) and news? and not offered? and votable?(body, a, meal)
  end

  defp votable?(body, a, %{date: date, slot: slot} = meal) do
    dish = meal[:dish] || meal.recipe["id"]
    recipe = a.recipes[dish] || %{"id" => dish}
    items = Kitchen.items(Trials.meal(body, date, slot), a.recipes)
    # Only the rules about the whole dish: the pieces are another matter.
    rules = for %{"about" => "dish:" <> _} = r <- Rules.list(body, a.today), do: r

    (Ideas.vote(body, recipe) || 5) > 2 and Rules.matches(rules, recipe, items, a.foods) == []
  end

  defp saved(%{"result" => result}),
    do: "Segnato: #{String.downcase(Trials.text("result", result))}."

  defp saved(_), do: "Segnato."

  # ------------------------------------------------------------------ view

  attr :asking, :map, required: true
  attr :body, :map, required: true

  @doc """
  The question, above the next meal. It stays out of the way and goes with a tap. Who
  logged the meal from further down is taken to it: without an answer it counts as ignored.
  """
  def trial_question(assigns) do
    ~H"""
    <section
      id="prova-domanda"
      class="block trial-ask"
      aria-labelledby="com-e-venuto"
      tabindex="-1"
      phx-mounted={JS.focus()}
    >
      <div>
        <h2 id="com-e-venuto">Com’è venuto?</h2>
        <button
          type="button"
          class="round"
          phx-click="trial-dismiss"
          aria-label="Chiudi la domanda"
        >
          <.icon name="close" size={20} />
        </button>
        <p>{@asking.meal.name}</p>
      </div>
      <.answers field="result" value={@asking.trial["result"]} click="trial-quick" />
      <div class="trial-more">
        <button type="button" class="text-btn" phx-click="trial-open" phx-value-from="asked">
          Aggiungi qualcosa
        </button>
        <button :if={@asking.vote} type="button" class="text-btn" phx-click="trial-vote">
          Vederlo meno spesso?
        </button>
        <small :if={is_nil(@asking.trial) and Trials.last_call?(@body)} class="muted">
          Se non rispondi, non lo chiedo più.
        </small>
      </div>
    </section>
    """
  end

  attr :field, :string, required: true
  attr :value, :string, default: nil
  attr :click, :string, default: "trial-set"
  attr :label, :string, default: nil

  defp answers(assigns) do
    {_, title, options} = List.keyfind(Trials.choices(), assigns.field, 0)
    assigns = assign(assigns, title: assigns.label || title, options: options)

    ~H"""
    <div class="chips" role="group" aria-label={@title}>
      <button
        :for={{value, text} <- @options}
        type="button"
        class="chip"
        phx-click={@click}
        phx-value-field={@field}
        phx-value-answer={value}
        aria-pressed={to_string(@value == value)}
      >
        {text}
      </button>
    </div>
    """
  end

  attr :form, :map, required: true
  attr :body, :map, required: true
  attr :today, :any, required: true

  @doc "All the answers about one meal. None is required."
  def trial_sheet(assigns) do
    ~H"""
    <.sheet id="prova" title="Com’è venuto?">
      <p class="muted">{@form.name}, {on(@form.date, @today)}. Rispondi solo a quello che vuoi.</p>
      <form id="prova-form" phx-change="trial-type" phx-submit="trial-save" class="stack trial-form">
        <div :for={{field, title, _} <- Trials.choices()}>
          <h3>{title}</h3>
          <.answers field={field} value={@form.answers[field]} />
          <label :if={field == "time" and @form.answers["time"] == "more"} class="trial-minutes">
            <span>In tutto, minuti</span>
            <input
              type="text"
              inputmode="numeric"
              name="trial[minutes]"
              value={@form.answers["minutes"]}
              maxlength="4"
              autocomplete="off"
              phx-debounce="300"
            />
          </label>
          <small :if={field == "time" and @form.stated} class="muted">
            La ricetta dice {minutes(@form.stated)} minuti.
          </small>
        </div>
        <label>
          Hai cambiato qualcosa? <textarea
            name="trial[changes]"
            maxlength="200"
            rows="2"
            placeholder="Per esempio: meno acqua"
            phx-debounce="300"
          >{@form.answers["changes"]}</textarea>
          <small class="muted">Resta nella tua cucina.</small>
        </label>
        <p :if={@form.error} class="note" role="alert">{@form.error}</p>
        <button class="primary wide" phx-disable-with="Un momento…">Salva</button>
      </form>
      <button :if={@form.known} type="button" class="text-btn" phx-click="trial-remove">
        Togli queste risposte
      </button>
      <.prompt_switch body={@body} />
    </.sheet>
    """
  end

  attr :body, :map, required: true

  @doc "Whether to ask after cooking. The event is `trial-prompts`."
  def prompt_switch(assigns) do
    assigns = assign(assigns, state: Trials.asking(assigns.body))

    ~H"""
    <button
      type="button"
      class="switch"
      role="switch"
      phx-click="trial-prompts"
      aria-checked={to_string(@state == :on)}
    >
      <span>
        <b>Chiedimi com’è venuto</b>
        <small>
          {if @state == :quiet,
            do: "In pausa, perché le ultime domande sono rimaste senza risposta",
            else: "Dopo i piatti da cucinare"}
        </small>
      </span>
      <i aria-hidden="true"></i>
    </button>
    """
  end

  attr :form, :map, required: true
  attr :body, :map, required: true
  attr :recipes, :map, required: true

  @doc "After «Non riuscito» or «Lo rifaresti? No»: the vote is there, and nothing changes without it."
  def vote_sheet(assigns) do
    ~H"""
    <.sheet id="prova-voto" title="Quanto spesso lo vuoi?">
      <p>
        Ho segnato che {if @form.answers["again"] == "no",
          do: "non lo rifaresti",
          else: "non è riuscito"}. Nei menù può tornare lo stesso: per vederlo meno, o mai, c’è il voto.
      </p>
      <.votes
        field="recipe_ratings"
        id={@form.dish}
        value={Ideas.vote(@body, @recipes[@form.dish] || %{"id" => @form.dish})}
      />
      <button type="button" class="secondary wide" phx-click="close">Lascia così</button>
    </.sheet>
    """
  end

  attr :tried, :map, required: true

  @doc "For a logged meal: what was said, or the way to say it."
  def trial_line(assigns) do
    ~H"""
    <p :if={@tried.now} class="trial-said">{sentence(@tried.now)}</p>
    <button :if={@tried.open} type="button" class="text-btn" phx-click="trial-open">
      {if @tried.now, do: "Cambia com’è venuto", else: "Com’è venuto?"}
    </button>
    """
  end

  attr :tried, :map, required: true
  attr :recipe, :map, required: true
  attr :pieces, :list, required: true
  attr :foods, :map, required: true
  attr :today, :any, required: true

  @doc "In the recipe: the last time, with the doses and the steps of then when they differ."
  def last_time(assigns) do
    ~H"""
    <section :if={@tried.last} class="trial-last" aria-labelledby="altra-volta">
      <h2 id="altra-volta">
        L’altra volta <small>{on(date(@tried.last), @today)}</small>
      </h2>
      <p>{sentence(@tried.last)}</p>
      <p :if={@tried.doses}>
        Le dosi erano diverse: {doses(@tried.doses, @pieces, @foods)}.
      </p>
      <button :if={@tried.doses} type="button" class="secondary small" phx-click="trial-doses">
        Come l’altra volta
      </button>
      <details :if={@tried.last["steps"] != [] and Trials.reworded?(@tried.last, @recipe)}>
        <summary>I passaggi di allora</summary>
        <ol class="steps">
          <li :for={step <- @tried.last["steps"]}>{step}</li>
        </ol>
      </details>
    </section>
    """
  end

  attr :body, :map, required: true
  attr :recipe, :map, required: true
  attr :today, :any, required: true

  @doc "Where a dish comes from, and apart from that whether it was made here."
  def origin(assigns) do
    ~H"""
    <p class="muted">{source(@recipe)} {made(@body, @recipe, @today)}</p>
    """
  end

  defp source(recipe) do
    unproven = "senza una prova in cucina documentata."

    case Trials.origin(recipe) do
      :own -> "Un piatto tuo."
      :site -> "Ricetta di #{recipe["site"]}, #{quantities(recipe)}."
      :ai -> "Inventato con l’AI, #{unproven}"
      :book -> "Dal ricettario di Dispensa, #{unproven}"
      :app -> "Composto da Dispensa con una sua tecnica, #{unproven}"
    end
  end

  defp quantities(%{"proportions" => true}), do: "con le sue proporzioni"
  defp quantities(_), do: "con le dosi di Dispensa"

  defp made(body, recipe, today) do
    case Trials.made(body, recipe["id"]) do
      {0, _} -> "Da te non risulta ancora provato."
      {1, date} -> "Provato da te una volta, #{on(date, today)}."
      {times, date} -> "Provato da te #{times} volte, l’ultima #{on(date, today)}."
    end
  end

  # ------------------------------------------------------------------ words

  @doc "The answers in a line, with the note of the person at the end."
  def sentence(trial) do
    note = if trial["changes"], do: "«#{trial["changes"]}»"
    [summary(trial), note] |> Enum.reject(&(&1 in [nil, ""])) |> Enum.join(" ")
  end

  @doc "The same without the note: «Così così, consistenza troppo liquida, 35 minuti.»"
  def summary(trial) do
    parts =
      [
        trial["result"] && Trials.text("result", trial["result"]),
        texture(trial["texture"]),
        time(trial),
        amount(trial["amount"]),
        again(trial["again"])
      ]
      |> Enum.filter(&is_binary/1)

    case parts do
      [] -> ""
      parts -> parts |> Enum.join(", ") |> String.downcase() |> capital() |> Kernel.<>(".")
    end
  end

  defp texture(nil), do: nil
  defp texture(value), do: "consistenza #{Trials.text("texture", value)}"

  defp time(%{"minutes" => minutes}), do: "#{minutes} minuti in tutto"
  defp time(%{"time" => "more"}), do: "più tempo del previsto"
  defp time(%{"time" => "said"}), do: "nei tempi previsti"
  defp time(_), do: nil

  defp amount("right"), do: "quantità giusta"
  defp amount("little"), do: "ne serviva di più"
  defp amount("much"), do: "ce n’era troppo"
  defp amount(_), do: nil

  defp again("yes"), do: "da rifare"
  defp again("no"), do: "da non rifare"
  defp again("changed"), do: "da rifare con una modifica"
  defp again(_), do: nil

  defp capital(text), do: String.upcase(String.first(text)) <> String.slice(text, 1..-1//1)

  defp doses(items, pieces, foods) do
    for(
      %{id: id, qty: now} <- pieces,
      then = items[id],
      then != now,
      food = foods[id],
      do:
        "#{food |> label(Bands.info(food)) |> String.downcase()} #{stock_weight(then, food)} invece di #{stock_weight(now, food)}"
    )
    |> Enum.join(", ")
  end

  defp date(trial), do: Date.from_iso8601!(trial["date"])

  # A weekday is clear only within a week.
  defp on(date, today) do
    if Date.diff(today, date) in 0..6, do: said(date, today), else: "il #{datelabel(date)}"
  end
end
