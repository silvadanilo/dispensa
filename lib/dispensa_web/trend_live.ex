defmodule DispensaWeb.TrendLive do
  @moduledoc """
  How it is going: the weight, what was eaten compared with the plan, the
  dishes that come back. It proposes one correction at a time and only when
  four weeks of data justify it. Nothing changes without a yes.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display
  import DispensaWeb.Parts
  alias Dispensa.{Balance, Consultation, Kitchen, Pieces, Plan, Product, Progress, Swaps}
  alias DispensaWeb.Board

  # Days a refused correction stays quiet.
  @quiet 14

  @impl true
  def mount(_params, _session, socket) do
    caution = Consultation.caution?(socket.assigns.scope)
    {:ok, Board.open(socket, page_title: "Andamento", dish: nil, open: false, caution: caution)}
  end

  @impl true
  def handle_params(_, _uri, socket),
    do: {:noreply, Board.prepare(socket, [socket.assigns.today])}

  # ------------------------------------------------------------------ load

  @impl true
  def load(socket) do
    a = socket.assigns
    weights = Balance.weights(a.body)
    trend = Balance.trend(a.body, a.today)

    assign(socket,
      weights: weights,
      trend: trend,
      chart: chart(weights, a.today),
      goal: a.body["profile"]["goal"],
      eaten: Balance.intake(a.body, a.foods, a.recipes, a.today, 7),
      planned: planned(a),
      proposal: proposal(a),
      dishes: a.body |> Balance.dishes(a.recipes, a.today) |> Enum.take(5),
      entry: (a.body["progress"] || %{})[Date.to_iso8601(a.today)] || %{},
      plan: a.body["plan"] || %{},
      target: a.body["targets"]
    )
  end

  # Before the diary says something, the menus of the week do.
  defp planned(a) do
    kitchen = %{body: a.body, foods: a.foods}
    Swaps.averages(kitchen, a.recipes, a.today, 7)
  end

  @doc """
  The correction waiting for an answer, or why there is none. It needs `body`,
  `foods`, `recipes`, `today` and `caution`. «Tu» says when one is waiting.
  """
  def proposal(a) do
    refused = a.body["plan"]["declined_on"]

    quiet =
      is_binary(refused) and Date.diff(a.today, Date.from_iso8601!(refused)) < @quiet

    cond do
      quiet -> :quiet
      # The consultation found a situation that needs a professional.
      a.caution -> {:wait, :professional}
      true -> Balance.proposal(a.body, a.foods, a.recipes, a.today)
    end
  end

  # ----------------------------------------------------------------- chart

  @wide 350
  @left 34
  @top 14
  @floor 162

  # Twelve weeks at most: older weigh-ins stay in the list underneath.
  defp chart(weights, today) do
    points = for {date, _} = p <- weights, Date.diff(today, date) < 84, do: p

    if length(points) >= 2 do
      line = Balance.line(points)
      {first, _} = hd(points)
      first = Enum.min([first, Date.add(today, -13)], Date)
      span = max(Date.diff(today, first), 1)
      {low, high, step} = scale(Enum.map(points ++ line, &elem(&1, 1)))
      x = fn date -> @left + 8 + Date.diff(date, first) / span * (@wide - @left - 18) end
      y = fn kg -> @floor - (kg - low) / (high - low) * (@floor - @top) end

      %{
        points:
          for {{date, kg}, {_, level}} <- Enum.zip(points, line) do
            %{
              x: r(x.(date)),
              y: r(y.(kg)),
              ly: r(y.(level)),
              day: "#{short(date)} #{datelabel(date)}",
              kg: "#{d(kg)} kg",
              level: "#{d(level)} kg"
            }
          end,
        ticks:
          for(i <- 0..round((high - low) / step), kg = low + i * step, do: {r(y.(kg)), d(kg)}),
        from: datelabel(first)
      }
    end
  end

  # Round steps that keep three to five lines on the page.
  defp scale(values) do
    {low, high} = Enum.min_max(values)
    step = Enum.find([0.5, 1, 2, 5, 10, 20], 50, &((high - low) / &1 <= 3))
    low = Float.floor(low / step * 1.0) * step
    high = Float.ceil(high / step * 1.0) * step
    high = if high - low < 2 * step, do: low + 2 * step, else: high
    {low, high, step}
  end

  defp r(value), do: Float.round(value * 1.0, 1)

  defp path(points),
    do: "M" <> Enum.map_join(points, "L", fn p -> "#{p.x} #{p.ly}" end)

  # ----------------------------------------------------------------- events

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  defp act("weigh", params, s, a) do
    case Progress.record(a.body, a.today, params) do
      {:ok, body} ->
        Board.save(s, body, message: "Segnato per oggi.", undo: true, assign: [open: false])

      {:error, message} ->
        put_flash(s, :error, message)
    end
  end

  defp act("feelings", _, s, a), do: assign(s, open: !a.open)

  defp act("forget", %{"day" => day}, s, a) do
    case (a.body["progress"] || %{})[day] do
      %{} = entry ->
        rest = Map.delete(entry, "weight")

        progress =
          if rest == %{},
            do: Map.delete(a.body["progress"], day),
            else: Map.put(a.body["progress"], day, rest)

        Board.save(s, Map.put(a.body, "progress", progress),
          message: "Peso tolto.",
          undo: true
        )

      _ ->
        s
    end
  end

  defp act("proposal", %{"answer" => "yes"}, s, %{proposal: {:change, change}} = a) do
    # The consultation may have found a caution after this page was opened.
    if Consultation.caution?(a.scope),
      do: s |> assign(caution: true) |> Board.reload(),
      else: correct(s, a, change.kcal)
  end

  defp act("proposal", %{"answer" => "no"}, s, a) do
    body = put_in(a.body, ["plan", "declined_on"], Date.to_iso8601(a.today))
    Board.save(s, body, message: "Va bene, il piano resta com’è.", undo: true)
  end

  defp act("dish", %{"id" => id}, s, a),
    do: if(a.recipes[id], do: assign(s, dish: id, sheet: "dish"), else: s)

  defp act("rate", %{"field" => "recipe_ratings", "id" => id, "vote" => vote}, s, a) do
    with %{} <- a.recipes[id], {vote, ""} when vote in 0..5 <- Integer.parse(to_string(vote)) do
      body = Kitchen.rating(a.body, "recipe_ratings", id, vote, a.recipes, a.today)
      s |> Board.save(body) |> Board.prepare([a.today])
    else
      _ -> s
    end
  end

  defp act(_, _, s, _), do: s

  defp correct(s, a, kcal) do
    case Plan.adjust(a.body, kcal, a.today) do
      {:ok, body} ->
        # The week on the table stays: the next ones follow the new energy.
        this = Kitchen.week_id(a.today)
        later = for {week, _} <- body["weeks"], week > this, do: week
        body = Enum.reduce(later, body, &Kitchen.restart(&2, a.today, &1))

        Board.save(s, body,
          message: "Fatto: #{n(kcal)} kcal al giorno dai prossimi menù.",
          undo: true
        )

      {:error, message} ->
        put_flash(s, :error, message)
    end
  end

  # ------------------------------------------------------------------ view

  @doc "What the weight is doing, in the words of the goal."
  def headline(nil, _, []), do: "Come sta andando"
  def headline(nil, _, _), do: "Raccolgo le prime misure"

  def headline(%{now: kg, weekly: weekly}, goal, _) do
    rate = weekly / kg * 100

    cond do
      abs(rate) < 0.1 and goal == "maintain" -> "Peso stabile, come volevi"
      abs(rate) < 0.1 -> "Il peso è fermo"
      rate < -1 -> "Cali in fretta, meglio rallentare"
      rate > 0.6 -> "Sali in fretta, meglio rallentare"
      rate < 0 and goal == "lose" -> "Cali piano, nella direzione giusta"
      rate > 0 and goal == "gain" -> "Cresci piano, nella direzione giusta"
      rate < 0 -> "Il peso scende un po’"
      true -> "Il peso sale un po’"
    end
  end

  @doc "How fast the weight moves, in words."
  def pace(%{weekly: weekly}) when abs(weekly) < 0.05, do: "senza variazioni di rilievo"

  def pace(%{weekly: weekly}),
    do: "#{d(abs(weekly))} kg in #{if weekly < 0, do: "meno", else: "più"} a settimana"

  # Averages next to their reference, in the order they matter.
  defp averages(%{eaten: %{days: days} = eaten} = a) when days >= 3 do
    {"Ultimi 7 giorni, in media al giorno",
     [
       {"#{n(eaten.kcal)} kcal", "mangiate, il piano ne prevede #{n(a.target["kcal"])}"},
       {"#{n(eaten.protein)} g", "di proteine su #{n(a.target["protein"])}"},
       {"#{n(eaten.fiber)} g", "di fibre, ne servono almeno #{n(a.target["fiber"] || 25)}"},
       {"#{d(eaten.salt)} g", salt(eaten.salt)}
     ],
     "Conto i giorni segnati per intero: #{days} su 7. Per gli extra non conosco fibre e sale."}
  end

  defp averages(a) do
    {"Nei piatti dei prossimi giorni, in media",
     [
       {"#{n(a.target["kcal"])} kcal", "al giorno, dal tuo piano"},
       {"#{n(a.planned["protein"])} g", "di proteine su #{n(a.target["protein"])}"},
       {"#{n(a.planned["fiber"])} g",
        "di fibre, ne servono almeno #{n(a.target["fiber"] || 25)}"},
       {"#{d(a.planned["salt"])} g", salt(a.planned["salt"])}
     ], "Quando segni i pasti di almeno tre giorni, qui trovi quello che hai mangiato davvero."}
  end

  defp salt(value) when value <= 5, do: "di sale, sotto i 5 consigliati"
  defp salt(_), do: "di sale, i 5 consigliati sono superati"

  defp proposal_title(%{delta: delta} = c),
    do:
      "Ti propongo #{n(c.kcal)} kcal al giorno, #{n(abs(delta))} in #{if delta < 0, do: "meno", else: "più"}"

  defp proposal_text(%{used: used}, goal) do
    aim =
      case goal do
        "lose" -> "Così il calo resta al ritmo deciso"
        "gain" -> "Così la crescita resta al ritmo deciso"
        _ -> "Così il peso resta dov’è"
      end

    "In quattro settimane il tuo consumo risulta intorno a #{n(used)} kcal al giorno. #{aim}. Le proteine non cambiano."
  end

  defp waiting(:weights),
    do:
      "Per capire quanto consumi davvero mi servono sei misure del peso in almeno due settimane. Bastano due o tre a settimana, al mattino."

  defp waiting(:diary),
    do:
      "Per capire quanto consumi davvero mi servono due settimane di pasti segnati. Basta un tocco su ogni piatto."

  defp waiting(:agreed),
    do:
      "I valori del piano sono concordati, quindi non li correggo io. Il grafico può servirti per parlarne con chi ti segue."

  defp waiting(:professional),
    do:
      "Per la tua situazione le calorie vanno decise con un medico o un professionista della nutrizione. Qui non propongo correzioni."

  defp waiting({:corrected, date}),
    do:
      "L’ho appena corretto. Lo riguardo dal #{datelabel(date)}, quando ci saranno altri pesi e altri pasti segnati."

  defp waiting(_), do: nil

  defp waiting_title(reason) when reason in [:agreed, :professional], do: "Il piano resta com’è"
  defp waiting_title(_), do: "Il piano si corregge da solo, un passo alla volta"

  defp levels, do: [{"low", "Bassa"}, {"medium", "Media"}, {"high", "Alta"}]

  defp goal_name("lose"), do: "perdere peso piano"
  defp goal_name("gain"), do: "aumentare piano"
  defp goal_name(_), do: "mantenere il peso"

  defp origin(goal, plan) do
    decided = plan["decided_on"] && Date.from_iso8601!(plan["decided_on"])
    source = source_name(plan["source"])

    # The goal is personal data: it can have been erased.
    if(goal, do: "Per #{goal_name(goal)}, #{source}", else: String.capitalize(source)) <>
      if(decided, do: " il #{datelabel(decided)}.", else: ".")
  end

  defp source_name("consulenza"), do: "deciso nella consulenza"
  defp source_name("andamento"), do: "corretto dall’andamento"
  defp source_name("concordato"), do: "concordato"
  defp source_name(_), do: "scritto da te"
end
