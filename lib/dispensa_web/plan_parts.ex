defmodule DispensaWeb.PlanParts do
  @moduledoc "How a plan is shown and edited, in the consultation and on its own page."
  use Phoenix.Component
  import DispensaWeb.Display, only: [n: 1, fmt: 1, slotname: 1]
  alias Dispensa.{Consultation, Greens, Kitchen, Stores, Times}

  # ------------------------------------------------------------------- card

  attr :plan, :map, required: true
  attr :notes, :list, default: []
  attr :id, :string, default: "scheda-piano"
  slot :inner_block

  @doc "The checked numbers of a plan. They never come from the text of the model."
  def plan_card(assigns) do
    ~H"""
    <section class="plan" id={@id} aria-label="Il piano">
      <div class="plan-top">
        <div><span class="big">{n(@plan["kcal"])}</span><small>kcal al giorno</small></div>
        <div>
          <span class="big">{n(@plan["weekly_kcal"])}</span><small>kcal a settimana</small>
        </div>
      </div>
      <div class="macro-bar" aria-hidden="true">
        <i
          :for={{key, _, band, factor} <- macros()}
          data-band={band}
          style={"flex:#{(@plan[key] || 0) * factor}"}
        >
        </i>
      </div>
      <dl class="macros">
        <div :for={{key, name, _, factor} <- macros()}>
          <dt>{name}</dt>
          <dd>{n(@plan[key])} g</dd>
          <small>{round(@plan[key] * factor * 100 / max(@plan["kcal"], 1))}%</small>
        </div>
      </dl>

      <div :if={uneven?(@plan)} class="plan-days" role="img" aria-label={days_text(@plan)}>
        <div :for={{kcal, i} <- Enum.with_index(@plan["days"])}>
          <b>{n(kcal)}</b>
          <i style={"height:#{bar(kcal, @plan["days"])}px"}></i>
          <small>{Enum.at(~w(L M M G V S D), i)}</small>
        </div>
      </div>

      <table class="plan-meals">
        <thead>
          <tr>
            <th>Pasto</th>
            <th>kcal</th>
            <th>Lun-ven</th>
            <th>Sab-dom</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={slot <- Kitchen.slots()}>
            <th scope="row">{slotname(slot)}</th>
            <td>{n(@plan["kcal"] * (@plan["shares"][slot] || 25) / 100)}</td>
            <td>{Times.label(@plan["weekday_times"][slot])}</td>
            <td>{Times.label(@plan["weekend_times"][slot])}</td>
          </tr>
        </tbody>
      </table>

      <ul class="plan-facts">
        <li :for={{title, text} <- facts(@plan)}><b>{title}</b><span>{text}</span></li>
      </ul>

      <p :if={@plan["why"] not in [nil, ""]}>{@plan["why"]}</p>
      <ul :if={@plan["tips"] not in [nil, []]} class="tips">
        <li :for={tip <- @plan["tips"]}>{tip}</li>
      </ul>
      <p :for={note <- @notes} class="caution">{note}</p>
      {render_slot(@inner_block)}
    </section>
    """
  end

  defp macros do
    [
      {"protein", "Proteine", "P", 4},
      {"carbs", "Carboidrati", "B", 4},
      {"fat", "Grassi", "T", 9}
    ]
  end

  defp uneven?(%{"days" => days}) when is_list(days),
    do: Enum.max(days) - Enum.min(days) > 20

  defp uneven?(_), do: false

  defp days_text(plan) do
    names = ~w(lunedì martedì mercoledì giovedì venerdì sabato domenica)

    "Calorie per giorno: " <>
      Enum.map_join(Enum.zip(names, plan["days"]), ", ", fn {name, kcal} ->
        "#{name} #{n(kcal)}"
      end)
  end

  # Differences are small: the bars start from a common part so they show.
  defp bar(kcal, days) do
    {low, high} = Enum.min_max(days)
    round(18 + 34 * (kcal - low) / max(high - low, 1))
  end

  defp facts(plan) do
    [
      {"Colazione",
       %{"dolce" => "dolce", "salata" => "salata"}[plan["breakfast"]] || "un po’ e un po’"},
      {"Varietà",
       %{
         "bassa" => "pochi piatti che tornano, spesa corta",
         "alta" => "piatti sempre diversi, spesa più lunga"
       }[plan["variety"]] || "una via di mezzo"},
      plan["double_dinner"] && {"La sera", "cucini doppio, il giorno dopo il pranzo è pronto"},
      plan["favour"] not in [nil, []] && {"Punto su", Enum.join(plan["favour"], ", ")},
      plan["avoid"] not in [nil, []] && {"Evito", Enum.join(plan["avoid"], ", ")},
      plan["excluded_greens"] not in [nil, []] &&
        {"Verdure escluse",
         for({id, title} <- Greens.formats(), id in plan["excluded_greens"], do: title)
         |> Enum.join(", ")},
      {"Spesa", shops(plan)},
      plan["budget"] && {"Budget", "#{plan["budget"]} € a settimana"},
      {"Ci risentiamo", "tra #{plan["review_days"]} giorni, con il peso e come ti trovi"}
    ]
    |> Enum.filter(& &1)
  end

  defp shops(%{"stores" => []}), do: "in tutti i negozi"

  defp shops(%{"stores" => stores, "only_stores" => only}),
    do: if(only, do: "solo ", else: "prima di tutto ") <> Enum.join(stores, ", ")

  # ------------------------------------------------------------------- form

  attr :id, :string, default: "piano-form"
  attr :fields, :map, required: true
  attr :plan, :map, default: nil
  attr :agreed, :boolean, default: false
  attr :submit, :string, default: "Prepara il piano"

  @doc "Everything the consultation decides, for whoever prefers to choose alone."
  def plan_form(assigns) do
    ~H"""
    <form id={@id} phx-submit="draft-plan" class="stack plan-form">
      <fieldset :if={!@agreed} class="stack">
        <h2>Su di te</h2>
        <.body_fields fields={@fields} required />
        <.radios
          name="activity"
          title="Quanto ti muovi, sport compreso"
          value={@fields["activity"]}
          options={for v <- ~w(sedentary light moderate high), do: {v, Consultation.label(v)}}
        />
        <.radios
          name="goal"
          title="Che cosa vuoi ottenere"
          value={@fields["goal"]}
          options={for v <- ~w(lose maintain gain), do: {v, Consultation.label(v)}}
        />
        <div :if={@plan && @plan["maintenance"]} class="fields">
          <label>
            Calorie al giorno
            <input type="text" inputmode="numeric" name="kcal" value={@plan["kcal"]} />
          </label>
          <label>
            Proteine al giorno, in grammi
            <input type="text" inputmode="numeric" name="protein" value={@plan["protein"]} />
          </label>
        </div>
      </fieldset>

      <fieldset :if={@agreed} class="stack">
        <h2>I valori concordati</h2>
        <div class="fields">
          <label :for={
            {key, title} <- [
              {"kcal", "Calorie al giorno"},
              {"protein", "Proteine (g)"},
              {"carbs", "Carboidrati (g)"},
              {"fat", "Grassi (g)"}
            ]
          }>
            {title}
            <input
              type="text"
              inputmode="numeric"
              name={key}
              value={@plan && @plan[key]}
              required
            />
          </label>
        </div>
        <label class="check">
          <input type="checkbox" name="agreed" value="yes" required />
          <span>
            Sono valori concordati con un medico o un professionista della nutrizione, oppure che uso già.
          </span>
        </label>
      </fieldset>

      <fieldset class="stack">
        <h2>Quanto tempo hai</h2>
        <p class="muted">Dal frigo alla tavola. Poi puoi cambiarlo per ogni singolo pasto.</p>
        <table class="plan-meals times">
          <thead>
            <tr>
              <th>Pasto</th>
              <th>Lun-ven</th>
              <th>Sab-dom</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={slot <- Kitchen.slots()}>
              <th scope="row">{slotname(slot)}</th>
              <td :for={
                {name, days} <- [
                  {"weekday_times", "da lunedì a venerdì"},
                  {"weekend_times", "sabato e domenica"}
                ]
              }>
                <select name={"#{name}[#{slot}]"} aria-label={"#{slotname(slot)}, #{days}"}>
                  <option
                    :for={{value, text, _} <- Times.options()}
                    value={value}
                    selected={value == time(@plan, name, slot)}
                  >
                    {text}
                  </option>
                </select>
              </td>
            </tr>
          </tbody>
        </table>
        <.radios
          name="main"
          title="Dove vuoi mangiare di più"
          value={if @plan, do: "", else: "uguali"}
          options={
            [{"pranzo", "A pranzo"}, {"cena", "A cena"}, {"uguali", "Uguale"}] ++
              if(@plan, do: [{"", "Come ora"}], else: [])
          }
        />
        <label class="check">
          <input
            type="checkbox"
            name="double_dinner"
            value="yes"
            checked={@plan["double_dinner"] == true}
          />
          <span>La sera cucino doppio, così il pranzo del giorno dopo è pronto</span>
        </label>
      </fieldset>

      <fieldset class="stack">
        <h2>Gusti</h2>
        <.radios
          name="breakfast"
          title="Colazione"
          value={@plan["breakfast"] || "dolce"}
          options={[{"dolce", "Dolce"}, {"salata", "Salata"}, {"mista", "Un po’ e un po’"}]}
        />
        <.radios
          name="variety"
          title="Quanta varietà"
          value={@plan["variety"] || "media"}
          options={[
            {"bassa", "Poca, spesa corta"},
            {"media", "Media"},
            {"alta", "Tanta"}
          ]}
        />
        <div>
          <strong>Verdure da escludere</strong>
          <p>
            Conta come le compri. Puoi cucinarle come vuoi. Per usare solo verdure da banco, escludi le altre quattro categorie.
          </p>
          <div class="chips" role="group" aria-label="Verdure da escludere">
            <label :for={{id, title} <- Greens.formats()} class="chip">
              <input
                type="checkbox"
                name="excluded_greens[]"
                value={id}
                checked={id in (@plan["excluded_greens"] || [])}
              />{title}
            </label>
          </div>
        </div>
        <label>
          Da evitare
          <input
            type="text"
            name="avoid"
            value={Enum.join(@plan["avoid"] || [], ", ")}
            placeholder="Per esempio funghi, olive"
            maxlength="300"
          />
          <small>
            Consideriamo anche le tracce dichiarate. I dati possono essere incompleti. In caso di allergie verifica sempre l’etichetta.
          </small>
        </label>
        <label>
          Su cosa puntare
          <input
            type="text"
            name="favour"
            value={Enum.join(@plan["favour"] || [], ", ")}
            placeholder="Per esempio tofu affumicato, ceci"
            maxlength="300"
          />
        </label>
      </fieldset>

      <fieldset class="stack">
        <h2>Spesa</h2>
        <div class="chips" role="group" aria-label="Dove fai la spesa">
          <label :for={store <- Stores.retailers()} class="chip">
            <input
              type="checkbox"
              name="stores[]"
              value={store}
              checked={store in (@plan["stores"] || [])}
            />{store}
          </label>
        </div>
        <label class="check">
          <input
            type="checkbox"
            name="only_stores"
            value="yes"
            checked={@plan["only_stores"] == true}
          />
          <span>Solo prodotti di questi negozi</span>
        </label>
        <label>
          Budget a settimana, in euro
          <input
            type="text"
            inputmode="numeric"
            name="budget"
            value={fmt(@plan["budget"])}
            placeholder="Facoltativo"
            maxlength="6"
          />
        </label>
      </fieldset>
      <button class="primary wide" phx-disable-with="Un momento…">{@submit}</button>
    </form>
    """
  end

  @default_times %{"breakfast" => "5", "lunch" => "15", "snack" => "5", "dinner" => "30"}
  defp time(plan, name, slot), do: plan[name][slot] || @default_times[slot]

  attr :fields, :map, required: true
  attr :required, :boolean, default: false

  @doc "Age, height, weight and the sex used by the formula."
  def body_fields(assigns) do
    ~H"""
    <div class="fields three">
      <label :for={
        {key, title, unit} <- [
          {"age", "Età", "anni"},
          {"height", "Altezza", "cm"},
          {"weight", "Peso", "kg"}
        ]
      }>
        {title}
        <span class="unit">
          <input
            type="text"
            inputmode={if key == "weight", do: "decimal", else: "numeric"}
            name={key}
            value={fmt(@fields[key])}
            required={@required}
            maxlength="6"
            autocomplete="off"
          /><i>{unit}</i>
        </span>
      </label>
    </div>
    <.radios
      name="sex"
      title="Valori per la formula"
      hint="Il calcolo dell’energia a riposo ne prevede due."
      value={@fields["sex"]}
      options={[{"female", "Femminili"}, {"male", "Maschili"}]}
    />
    """
  end

  attr :name, :string, required: true
  attr :title, :string, required: true
  attr :hint, :string, default: nil
  attr :value, :string, default: nil
  attr :options, :list, required: true

  def radios(assigns) do
    ~H"""
    <div class="field" role="radiogroup" aria-label={@title}>
      <span>{@title}</span>
      <small :if={@hint}>{@hint}</small>
      <div class="chips">
        <label :for={{value, text} <- @options} class="chip">
          <input type="radio" name={@name} value={value} checked={@value == value} />{text}
        </label>
      </div>
    </div>
    """
  end
end
