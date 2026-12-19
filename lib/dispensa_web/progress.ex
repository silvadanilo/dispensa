defmodule DispensaWeb.Progress do
  use Phoenix.Component
  import DispensaWeb.Display, only: [fmt: 1, datelabel: 1]
  alias Dispensa.Progress

  attr :body, :map, required: true
  attr :today, Date, required: true

  def panel(assigns) do
    history = assigns.body["progress"] || %{}

    assigns =
      assign(assigns,
        readings: Enum.sort(history, :desc),
        entry: history[Date.to_iso8601(assigns.today)] || %{},
        trend: Progress.trend(assigns.body, assigns.today),
        latest: Progress.latest(assigns.body)
      )

    ~H"""
    <section :if={@body["profile"]} id="progress" class="card progress-panel">
      <div>
        <p class="eyebrow">{datelabel(@today)} · Progressi</p>
        <h2>Come ti senti?</h2>
      </div>
      <form id="progress-form" phx-submit="record-progress">
        <p class="muted">Puoi indicare anche solo la fame o l’energia. Il peso è facoltativo.</p>
        <div class="progress-fields">
          <label>
            Peso (kg)
            <input
              type="text"
              name="weight"
              value={fmt(@entry["weight"])}
              inputmode="decimal"
              maxlength="6"
              placeholder="kg"
              autocomplete="off"
            />
          </label>
          <label :for={{field, label} <- [{"hunger", "Fame"}, {"energy", "Energia"}]}>
            {label}
            <select name={field}>
              <option value="">—</option>
              <option
                :for={level <- Progress.levels()}
                value={level}
                selected={level == @entry[field]}
              >
                {level_name(level)}
              </option>
            </select>
          </label>
        </div>
        <button type="submit" class="secondary" phx-disable-with="Salvo…">
          {if @entry == %{}, do: "Registra oggi", else: "Aggiorna i dati di oggi"}
        </button>
      </form>
      <div :if={@trend.recent.count + @trend.previous.count > 0} class="progress-comparison">
        <h3>Peso medio</h3>
        <div class="fields">
          <div :for={week <- [@trend.previous, @trend.recent]}>
            <small>{range(week)}</small>
            <b>{if week.mean, do: "#{fmt(week.mean)} kg", else: "—"}</b>
            <small>{week.count} {if week.count == 1, do: "misurazione", else: "misurazioni"}</small>
          </div>
        </div>
        <small :if={@trend.delta}>
          Variazione della media tra i due periodi
          <b>{if @trend.delta > 0, do: "+"}{fmt(@trend.delta)} kg</b>
        </small>
        <small :if={is_nil(@trend.delta)}>
          Per confrontare le medie servono almeno due pesi in ciascun periodo.
        </small>
      </div>
      <details :if={@readings != []} class="progress-history">
        <summary>Ultime rilevazioni</summary>
        <table>
          <thead>
            <tr>
              <th>Data</th>
              <th>Peso (kg)</th>
              <th>Fame</th>
              <th>Energia</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={{date, r} <- Enum.take(@readings, 14)}>
              <td>{date |> Date.from_iso8601!() |> Calendar.strftime("%d/%m/%y")}</td>
              <td>{if r["weight"], do: fmt(r["weight"]), else: "—"}</td>
              <td>{level_name(r["hunger"])}</td>
              <td>{level_name(r["energy"])}</td>
            </tr>
          </tbody>
        </table>
      </details>
      <div :if={@readings != [] || Progress.due?(@body, @today)}>
        <p class="muted">
          {Progress.prompt(@body, @today)} Gli obiettivi cambiano solo dopo la tua conferma.
        </p>
        <button type="button" class="text-btn" phx-click="review-progress">
          Rivedi il profilo{if @latest, do: " con #{fmt(@latest)} kg"}
        </button>
      </div>
    </section>
    """
  end

  defp range(week),
    do: Calendar.strftime(week.from, "%d/%m") <> " – " <> Calendar.strftime(week.to, "%d/%m")

  defp level_name("low"), do: "Bassa"
  defp level_name("medium"), do: "Media"
  defp level_name("high"), do: "Alta"
  defp level_name(_), do: "—"
end
