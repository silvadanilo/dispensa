defmodule DispensaWeb.RecapParts do
  @moduledoc "The words and the chart of the week's summary, and its box for «Tu»."
  use Phoenix.Component
  import DispensaWeb.Display
  import DispensaWeb.Parts, only: [vote_name: 1]

  @months ~w(gennaio febbraio marzo aprile maggio giugno luglio agosto settembre ottobre novembre dicembre)
  @letters ~w(L M M G V S D)

  @doc "The summary of a week in a few words, with the way to its page. Nil recap: when it will come."
  attr :recap, :map, default: nil

  def card(%{recap: nil} = assigns) do
    ~H"""
    <p id="riepilogo-card" class="pad muted recap-later">
      Il riepilogo della settimana compare quando avrai tre giorni segnati per intero.
    </p>
    """
  end

  def card(assigns) do
    ~H"""
    <section id="riepilogo-card" class="block colour" data-band="V">
      <h2>La tua settimana</h2>
      <p>{summary(@recap)}</p>
      <.link navigate={path(@recap.monday)} class="secondary">Apri il riepilogo</.link>
    </section>
    """
  end

  def path(monday), do: "/riepilogo?settimana=#{Date.to_iso8601(monday)}"

  defp summary(%{full: 0} = r),
    do: "#{range(r.monday, r.today)}: nessun giorno segnato per intero."

  defp summary(r),
    do:
      "#{range(r.monday, r.today)}: #{near_title(r)}, #{n(r.average.protein)} g di proteine in media."

  @doc "4 giorni su 5 vicini al piano."
  def near_title(%{full: 0}), do: "Nessun giorno segnato per intero"

  def near_title(%{near: near, full: full}),
    do:
      "#{near} #{if near == 1, do: "giorno", else: "giorni"} su #{full} #{if near == 1, do: "vicino", else: "vicini"} al piano"

  def full_text(0), do: "nessun giorno segnato per intero"
  def full_text(1), do: "1 giorno segnato per intero"
  def full_text(count), do: "#{count} giorni segnati per intero"

  @doc "21-27 dicembre, with the month twice or the year when they change."
  def range(monday, today) do
    sunday = Date.add(monday, 6)
    year = fn date -> if date.year != today.year, do: " #{date.year}", else: "" end
    month = fn date -> Enum.at(@months, date.month - 1) end

    cond do
      monday.month == sunday.month ->
        "#{monday.day}-#{sunday.day} #{month.(sunday)}#{year.(sunday)}"

      true ->
        "#{datelabel(monday)}#{year.(monday)} - #{datelabel(sunday)}#{year.(sunday)}"
    end
  end

  # ------------------------------------------------------------------- chart

  @doc """
  Seven bars from zero, each with the plan of its day as a dashed line. A day
  away from the plan is marked by an arrow as well as by its colour, a day not
  logged in full is striped. Each column leads to its day.
  """
  attr :recap, :map, required: true

  def chart(assigns) do
    top =
      assigns.recap.days
      |> Enum.flat_map(&[&1.kcal, &1.target])
      |> Enum.max()
      |> max(1)

    assigns = assign(assigns, top: top * 1.04, letters: @letters)

    ~H"""
    <figure class="recap-chart">
      <ol aria-label="Energia di ogni giorno e piano">
        <li :for={{day, letter} <- Enum.zip(@recap.days, @letters)}>
          <.link
            navigate={day_path(day.date, @recap.today)}
            class={["recap-day", kind(day)]}
            aria-label={spoken(day)}
          >
            <span class="plot" aria-hidden="true">
              <span class="bar" style={"height:#{percent(day, day.kcal, @top)}%"}></span>
              <span class="goal" style={"bottom:#{percent(day.target, @top)}%"}></span>
            </span>
            <span class="letter" aria-hidden="true">{letter}</span>
            <span class="flag" aria-hidden="true">{mark(day)}</span>
          </.link>
        </li>
      </ol>
      <figcaption>{caption(@recap)}</figcaption>
    </figure>
    """
  end

  defp day_path(date, today), do: DispensaWeb.TodayLive.path(date, nil, today)

  defp percent(%{state: state}, _, _) when state in [:future, :empty], do: 0
  defp percent(_, kcal, top), do: percent(kcal, top)
  defp percent(value, top), do: Float.round(value / top * 100, 2)

  defp kind(%{state: :full, near?: true}), do: "near"
  defp kind(%{state: :full}), do: "far"
  defp kind(%{state: state}), do: Atom.to_string(state)

  defp mark(%{state: :full, near?: false} = d), do: if(d.kcal > d.target, do: "▲", else: "▼")
  defp mark(%{state: :partial}), do: "…"
  defp mark(_), do: nil

  defp spoken(day) do
    name = "#{dayname(day.date)} #{datelabel(day.date)}"
    plan = "piano #{n(day.target)} kcal"

    case day.state do
      :future ->
        "#{name}: deve ancora arrivare, #{plan}."

      :empty ->
        "#{name}: niente di segnato, #{plan}."

      :partial ->
        "#{name}: giorno incompleto, #{known(day)}, #{plan}."

      :full ->
        how =
          cond do
            day.near? -> "vicino al piano"
            day.kcal > day.target -> "sopra il piano"
            true -> "sotto il piano"
          end

        "#{name}: #{n(day.kcal)} kcal, #{plan}, #{how}."
    end
  end

  defp known(%{logged?: false}), do: "mangiato fuori e non scritto"

  defp known(day) do
    out = if Enum.any?(day.missing, & &1.out?), do: " più quello mangiato fuori", else: ""
    "#{n(day.kcal)} kcal segnate#{out}"
  end

  defp caption(recap) do
    [
      line_text(recap.days),
      Enum.any?(recap.days, &(kind(&1) == "far")) &&
        "Con ▲ o ▼, in rosso, i giorni oltre il #{round(Dispensa.Recap.near() * 100)}% sopra o sotto.",
      Enum.any?(recap.days, &(&1.state == :partial)) &&
        "A righe, con …, i giorni incompleti.",
      over_text(recap.days)
    ]
    |> Enum.filter(& &1)
    |> Enum.join(" ")
  end

  defp line_text(days) do
    {low, high} = days |> Enum.map(& &1.target) |> Enum.min_max()

    if round(low) == round(high),
      do: "Linea tratteggiata: il piano, #{n(low)} kcal.",
      else: "Linea tratteggiata: il piano di ogni giorno, da #{n(low)} a #{n(high)} kcal."
  end

  # The day furthest above the plan, when extras were part of it.
  defp over_text(days) do
    days
    |> Enum.filter(&(kind(&1) == "far" and &1.kcal > &1.target and &1.extras_kcal > 0))
    |> Enum.max_by(&(&1.kcal - &1.target), fn -> nil end)
    |> case do
      nil -> nil
      d -> "#{dayname(d.date)} gli extra hanno portato #{n(d.extras_kcal)} kcal."
    end
  end

  # ------------------------------------------------------------------ advice

  @doc "The one thing to try next week, in words that hold with partial data too."
  def advice_text({:protein, f}),
    do:
      "Nei #{f.days} giorni completi le proteine sono state in media #{n(f.average)} g su #{n(f.target)}. " <>
        "Il giorno con meno è stato #{weekday(f.lowest)}, con #{n(f.value)} g: è il primo da rinforzare."

  def advice_text({:fiber, f}),
    do:
      "Nei #{f.days} giorni completi le fibre note sono state in media #{n(f.average)} g su #{n(f.target)}. " <>
        "Non tutte le etichette le dichiarano. Verdura, legumi e cereali integrali le alzano."

  def advice_text({:meal, f}) do
    count = length(f.dates)
    {meal, ending} = meal_words(f.slot)

    what =
      cond do
        f.out == 0 -> "non è stat#{ending} segnat#{ending} #{count} volte"
        f.out == count -> "è stat#{ending} fuori casa #{count} volte, senza scrivere cosa"
        true -> "è rimast#{ending} senza segno o fuori casa #{count} volte"
      end

    "#{meal} #{what} (#{Enum.map_join(f.dates, ", ", &weekday/1)}). " <>
      "Se in quei giorni mangi spesso fuori, dillo in Settimana, Tempi: il menù ne tiene conto."
  end

  def advice_text({:repeat, dish}),
    do:
      "«#{dish.name}» ha il voto «#{vote_name(dish.vote)}». Se ti va, rimettilo nella prossima settimana."

  defp meal_words("breakfast"), do: {"La colazione", "a"}
  defp meal_words("lunch"), do: {"Il pranzo", "o"}
  defp meal_words("snack"), do: {"La merenda", "a"}
  defp meal_words("dinner"), do: {"La cena", "a"}

  defp weekday(date), do: String.downcase(dayname(date))
end
