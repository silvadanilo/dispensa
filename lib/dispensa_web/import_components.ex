defmodule DispensaWeb.ImportComponents do
  @moduledoc "Reusable UI components and formatting helpers for receipt and shelf imports."
  use Phoenix.Component
  import DispensaWeb.Display, only: [fmt: 1]
  alias Dispensa.Imports.Review
  alias Dispensa.Stores

  def plural(1, one, _), do: "1 #{one}"
  def plural(n, _, many), do: "#{n} #{many}"

  def purchase_label(item) do
    r = item["receipt"]
    store = if r["store"] in [nil, ""], do: "Supermercato non indicato", else: r["store"]
    Enum.join([store, r["date"] || "Senza data"], " · ")
  end

  def purchase(%{packages: n, paid: paid}) when is_integer(n),
    do: "#{plural(n, "pezzo", "pezzi")} · #{money(paid)}"

  def purchase(%{lines: [line | _] = rows, paid: paid}) do
    case {length(rows), Enum.all?(rows, &(&1["paid_cents"] == line["paid_cents"]))} do
      {1, _} -> "1 riga · #{money(paid)}"
      {n, true} -> "#{n} × #{money(line["paid_cents"])} = #{money(paid)}"
      {n, false} -> "#{n} righe · #{money(paid)}"
    end
  end

  def money(nil), do: "—"

  def money(cents),
    do: "#{div(cents, 100)},#{String.pad_leading(to_string(rem(cents, 100)), 2, "0")} €"

  def label(:identity), do: "Abbreviazione nota"
  def label(:likely), do: "Probabile"
  def label(:barcode), do: "Stesso codice"
  def label(:alias), do: "Abbreviazione nota"
  def label(:uncertain), do: "Da confrontare"
  def label(:suggestion), do: "Da confermare"
  def label(:none), do: "Da identificare"
  def label(:excluded), do: "Solo spesa"

  def pack_label(%{"pack_estimated" => true} = f), do: "circa #{fmt(f["pack"])} #{f["unit"]}"

  def pack_label(f),
    do: if(f["pack"], do: "#{fmt(f["pack"])} #{f["unit"]}", else: "formato da verificare")

  def option_label(food, store) do
    [food["brand"], pack_label(food), Stores.shop(food, [store])]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.join(" · ")
  end

  def identity_status(%{"receipt_only" => true} = f), do: "Solo scontrino · " <> f["reason"]
  def identity_status(_), do: "Scheda da completare"

  def source_label("https://it.openfoodfacts.org/" <> _), do: "Open Food Facts"
  def source_label("https://spesaveg.com/" <> _), do: "SpesaVeg"
  def source_label("https://prezzodb.it/" <> _), do: "PrezzoDB · solo formato"
  def source_label(_), do: "Da verificare"

  attr :store, :string, required: true
  attr :required, :boolean, default: false

  def store_select(assigns) do
    ~H"""
    <select name="store" required={@required}>
      <option value="">Scegli supermercato</option>
      <option :for={store <- Stores.retailers()} value={store} selected={@store == store}>
        {store}
      </option>
    </select>
    """
  end

  attr :ref, :string, required: true

  def set_date_form(assigns) do
    ~H"""
    <form id="save-date" phx-submit="set-date">
      <input type="hidden" name="ref" value={@ref} />
      <label>
        Data di acquisto <input type="date" name="date" required />
      </label>
      <button class="secondary" phx-disable-with="Salvo…">Salva data</button>
    </form>
    """
  end

  attr :receipt, :map, required: true
  attr :others, :map, default: %{}

  def lines(assigns) do
    ~H"""
    <div :for={l <- @receipt["lines"]} class="imp-line">
      <span>
        {l["position"]}. {l["raw"]}<small :if={l["discount_cents"] > 0}>{money(l["gross_cents"])} − {money(l["discount_cents"])}</small>
        <small :if={@others[l["key"]]}> · Per altri</small>
      </span>
      <b>{money(l["paid_cents"])}</b>
    </div>
    """
  end

  attr :product, :map, required: true
  attr :food, :map, default: nil

  def compare(assigns) do
    ~H"""
    <small>Valori per 100 g o ml. Il trattino indica un dato mancante.</small>
    <div class="imp-compare"><b>Campo</b><b>Importato</b><b>Catalogo</b></div>
    <div
      :for={v <- Review.comparison(@product, @food)}
      class={["imp-compare", v.status == :conflict && "imp-alert"]}
    >
      <span>{v.field}</span><span>{v.incoming || "—"}</span><span>{v.catalog || "—"}</span>
    </div>
    <small :if={@food}>Fonte della scheda · {@food["source"]}</small>
    """
  end

  attr :enabled, :boolean, required: true
  attr :busy, :any, default: nil

  def online_control(assigns) do
    ~H"""
    <div class="imp-web">
      <button
        type="button"
        class="imp-toggle"
        id="receipt-online"
        role="switch"
        aria-checked={to_string(@enabled)}
        phx-click="online"
        phx-value-enabled={if @enabled, do: "no", else: "yes"}
        disabled={@busy != nil}
      >
        <span>Ricerca online dei prodotti mancanti</span><span>{if @enabled, do: "Attiva", else: "Disattivata"}</span>
      </button>
      <small>
        Se attiva, Dispensa invia a Open Food Facts il supermercato e fino a quattro parole del prodotto. Foto, prezzi e scontrino restano privati. La scelta vale anche per le prossime spese.
      </small>
    </div>
    """
  end

  attr :row, :map, required: true
  attr :lead, :map, default: nil
  attr :store, :string, required: true
  attr :busy, :any, default: nil

  def recovery(assigns) do
    ~H"""
    <div :if={@lead && @lead.drafts != []} class="imp-leads">
      <strong>Possibili prodotti {@store}</strong>
      <small>Apri una bozza e confronta la confezione prima di salvarla.</small>
      <button
        :for={f <- @lead.drafts}
        type="button"
        class="imp-option"
        phx-click="draft"
        phx-value-key={@row.key}
        phx-value-ref={Review.fingerprint(f)}
      >
        {f["name"]}
        <small>
          {option_label(f, @store)}
          <span :if={f["barcode"]}>· EAN …{String.slice(f["barcode"], -4, 4)}</span>
        </small>
        <small>{source_label(f["source"])}</small>
      </button>
    </div>
    <p :if={@lead && @lead.state == :done && @lead.drafts == []} class="imp-note">
      Nessuna corrispondenza sicura per {@store}. Prova con il codice sulla confezione.
    </p>
    <p :if={@lead && @lead.state == :unavailable} class="imp-note">
      Ricerca non disponibile. Riprova più tardi o controlla il codice.
    </p>
    <details id={"code-panel-#{@row.key}"}>
      <summary>Controlla il codice della confezione</summary>
      <form phx-submit="pack-code" id={"pack-code-#{@row.key}"}>
        <input type="hidden" name="key" value={@row.key} />
        <div id={"pack-scan-#{@row.key}"} phx-hook="PackScan" phx-update="ignore">
          <label>
            Codice a barre<input
              type="text"
              name="ean"
              inputmode="numeric"
              required
              maxlength="20"
              autocomplete="off"
            />
          </label>
          <label hidden data-scan-label>
            Leggi il codice da una foto<input
              type="file"
              accept="image/*"
              capture="environment"
              hidden
            />
          </label>
          <small data-scan-status role="status"></small>
        </div>
        <small>
          La foto resta sul dispositivo. Se il codice manca nel catalogo, solo il codice viene inviato a Open Food Facts.
        </small>
        <button class="secondary" disabled={@busy != nil}>
          {if @busy == :lookup, do: "Cerco…", else: "Cerca codice"}
        </button>
      </form>
    </details>
    """
  end

  attr :draft, :map, required: true
  attr :row, :map, required: true
  attr :store, :string, required: true

  def personal(assigns) do
    ~H"""
    <form phx-submit="create" id="personal">
      <input type="hidden" name="key" value={@row.key} />
      <h3>Scheda privata</h3>
      <small>Verifica i valori per 100 g o ml. La scheda resta fuori dai menù automatici.</small>
      <small :if={@draft["barcode"]}>EAN {@draft["barcode"]}</small>
      <small :if={@draft["source"]}>Fonte · {@draft["source"]}</small>
      <small :if={@draft["reason"]} class="imp-alert">{@draft["reason"]}</small>
      <label>
        Nome<input name="name" value={@draft["name"]} required minlength="2" maxlength="90" />
      </label>
      <label>Marca<input name="brand" value={@draft["brand"]} maxlength="80" /></label>
      <div class="fields">
        <label>
          Negozio<select name="store"><option
              :for={v <- ["Altro" | Stores.retailers()]}
              value={v}
              selected={v == @draft["store"]}
            >{v}</option></select>
        </label>
        <label>
          Unità<select name="unit" required><option value="">Scegli</option><option
              :for={u <- ~w(g ml)}
              value={u}
              selected={u == @draft["unit"]}
            >{u}</option></select>
        </label>
        <label :for={
          {k, v} <- [
            {"pack", "Formato utile"},
            {"kcal", "kcal"},
            {"protein", "Proteine"},
            {"carbs", "Carboidrati"},
            {"fat", "Grassi"},
            {"sugars", "Zuccheri"},
            {"fiber", "Fibre"},
            {"saturated", "Saturi"},
            {"salt", "Sale"}
          ]
        }>
          {v}
          <input
            name={k}
            value={@draft[k]}
            inputmode="decimal"
            required={k in ~w(kcal protein carbs fat)}
          />
        </label>
      </div>
      <details>
        <summary>Altri nutrienti per 100 g/ml (facoltativi)</summary>
        <div class="fields">
          <label
            :for={{k, label, unit} <- Dispensa.Nutrients.fields()}
            :if={k not in ~w(sugars fiber saturated salt)}
          >
            {label} ({unit}) <input name={k} value={@draft[k]} inputmode="decimal" />
          </label>
        </div>
      </details>
      <label>
        Ingredienti<textarea name="ingredients" maxlength="3000">{@draft["ingredients"]}</textarea>
      </label>
      <label class="check">
        <input type="checkbox" name="gluten" value="yes" checked={@draft["gluten"] == true} />Contiene glutine
      </label>
      <label class="check">
        <input type="checkbox" name="confirmed" value="yes" required />Ho controllato la confezione e i valori.
      </label>
      <label :if={@store in Stores.retailers() && @row.lines != []} class="check">
        <input type="checkbox" name="remember" value="yes" />Ricorda questa scelta per i prossimi scontrini {@store}
      </label>
      <button class="primary" phx-disable-with="Salvo…">Salva e collega solo per me</button>
      <button type="button" class="text-btn" phx-click="cancel-draft">Torna alle proposte</button>
    </form>
    """
  end

  attr :aliases, :map, required: true
  attr :foods, :map, required: true
  attr :identities, :map, required: true

  def saved_aliases(assigns) do
    ~H"""
    <section :if={map_size(@aliases) > 0} class="imp-box" id="saved-aliases">
      <details>
        <summary>Abbreviazioni salvate ({map_size(@aliases)})</summary>
        <small>
          Abbreviazioni degli scontrini collegate in automatico ai prodotti della tua dispensa.
        </small>
        <div :for={{key, target} <- Enum.sort(@aliases)} class="row">
          <span>
            <strong>{alias_label(key)}</strong>
            <small>{target_name(target, @foods, @identities)}</small>
          </span>
          <button
            type="button"
            class="text-btn"
            phx-click="forget-alias"
            phx-value-alias={key}
            data-confirm="Rimuovere questa abbreviazione salvata?"
          >
            Dimentica
          </button>
        </div>
      </details>
    </section>
    """
  end

  defp alias_label(key) do
    case String.split(key, ":", parts: 2) do
      [store, text] -> "#{String.capitalize(store)} · #{text}"
      _ -> key
    end
  end

  defp target_name(id, foods, identities) do
    cond do
      f = foods[id] -> "#{f["name"]}#{if f["brand"] not in [nil, ""], do: " · " <> f["brand"]}"
      i = identities[id] -> "#{i["name"]} (scheda da completare)"
      true -> id
    end
  end
end
