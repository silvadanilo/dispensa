defmodule DispensaWeb.ProductParts do
  @moduledoc """
  The product sheet and its commands, shared by «In casa» and «Prodotti»: what
  is at home, how often the person wants it, the label and where every value
  comes from.
  """
  use Phoenix.Component

  import DispensaWeb.Display
  import DispensaWeb.Parts

  import Phoenix.LiveView, only: [put_flash: 3]

  alias Dispensa.Discovery.{Screen, StoreBrands, StoreReports}
  alias Dispensa.{Bands, Kitchen, Nutrients, Packs, Pairings, Portions, Product, Stores}
  alias DispensaWeb.Board

  # ---------------------------------------------------------------- commands

  @off "Open Food Facts"

  @doc "Handle a command of the sheet, or nil when the event is not one of these."
  def act(event, params, socket, assigns)

  def act("product", %{"id" => id}, s, a),
    do: if(a.foods[id], do: assign(s, product: id, sheet: "product"), else: s)

  def act("stock", %{"id" => id, "dir" => dir}, s, a) when dir in ~w(up down) do
    if food = a.foods[id] do
      before = a.body["stock"][id] || 0
      stock(s, a, food, step(before, food, dir), before)
    else
      s
    end
  end

  def act("stock-exact", %{"qty" => raw, "unit" => unit}, s, a) do
    food = a.foods[a.product]

    with count when is_number(count) <- Product.number(raw, 0, 100_000),
         quantity when is_number(quantity) <- Packs.amount(count, unit, food),
         true <- quantity <= 100_000 do
      stock(s, a, food, quantity, nil)
    else
      _ -> put_flash(s, :error, "Scrivi una quantità valida, per esempio 1,5.")
    end
  end

  def act("gone", %{"id" => id}, s, a),
    do: if(a.foods[id], do: stock(s, a, a.foods[id], 0, 1), else: s)

  def act("soon", %{"id" => id}, s, a) do
    soon = a.body["use_soon"] || %{}

    soon =
      if is_map_key(soon, id),
        do: Map.delete(soon, id),
        else: Map.put(soon, id, Date.to_iso8601(a.today))

    if a.foods[id], do: Board.save(s, Map.put(a.body, "use_soon", soon)), else: s
  end

  def act("rate", %{"field" => "ratings", "id" => id, "vote" => vote}, s, a) do
    with %{} = food <- a.foods[id],
         {vote, ""} when vote in 0..5 <- Integer.parse(to_string(vote)) do
      body = Kitchen.rating(a.body, "ratings", id, vote, a.recipes, a.today)
      removed = body["weeks"] != a.body["weeks"]

      s
      |> Board.save(body, message: voted(food, vote, removed), undo: true)
      |> then(&if(removed, do: Board.prepare(&1, week_ahead(a.today)), else: &1))
    else
      _ -> s
    end
  end

  def act("whole", %{"id" => id}, s, a) do
    food = a.foods[id]
    on = !is_map_key(a.body["use_whole"] || %{}, id)

    if food && !personal?(a, id) && Portions.whole_pack(food),
      do: Board.save(s, Kitchen.use_whole(a.body, id, on)),
      else: s
  end

  def act("to-list", %{"id" => id}, s, a) do
    if food = a.foods[id] do
      item = %{"id" => Product.uid(), "name" => name(food), "food" => id, "done" => false}
      list = Enum.reject(a.body["list"] || [], &(&1["food"] == id)) ++ [item]

      Board.save(s, Map.put(a.body, "list", list),
        message: "#{name(food)}: aggiunto alla lista della spesa.",
        undo: true
      )
    else
      s
    end
  end

  def act(_, _, _, _), do: nil

  defp stock(s, _, _, same, same), do: s

  defp stock(s, a, food, quantity, _) do
    id = food["id"]
    body = put_in(a.body, ["stock", id], quantity)

    if quantity > 0 do
      Board.save(s, body)
    else
      body
      |> Map.update("use_soon", %{}, &Map.delete(&1, id))
      |> then(&Board.save(s, &1, message: "#{name(food)}: finito.", undo: true))
    end
  end

  # Half a pack at a time, on the halves. Without a known pack, 50 g or 50 ml.
  defp step(quantity, food, dir) do
    half = half(food)

    next =
      if dir == "up",
        do: (trunc(quantity / half + 0.001) + 1) * half,
        else: max((ceil(quantity / half - 0.001) - 1) * half, 0)

    Product.round_qty(min(next, 100_000))
  end

  defp half(food) do
    case Packs.piece(food) || food["pack"] do
      size when is_number(size) and size > 0 -> size / 2
      _ -> 50
    end
  end

  defp voted(food, 0, _), do: "#{name(food)}: voto tolto."

  defp voted(food, 1, true),
    do: "#{name(food)}: non te lo propongo più. Cambio i piatti che lo usavano."

  defp voted(food, 1, _), do: "#{name(food)}: non te lo propongo più."
  defp voted(food, vote, _), do: "#{name(food)}: #{String.downcase(vote_name(vote))}."

  defp week_ahead(today), do: for(i <- 0..6, do: Date.add(today, i))
  defp personal?(a, id), do: is_map_key(a.body["foods"] || %{}, id)
  def name(food), do: label(food, Bands.info(food))

  attr :total, :integer, required: true
  attr :limit, :integer, required: true

  def more_products(assigns) do
    ~H"""
    <button :if={@total > @limit} type="button" class="text-btn" phx-click="more-products">
      Mostra altri ({@limit} di {@total})
    </button>
    """
  end

  # ------------------------------------------------------------------- stock

  attr :food, :map, required: true
  attr :quantity, :any, required: true

  @doc "Half packs up and down. The weight underneath is the one the planner uses."
  def stepper(assigns) do
    assigns =
      assign(assigns,
        name: name(assigns.food),
        step:
          if(Packs.piece(assigns.food) || assigns.food["pack"],
            do: "mezza confezione di",
            else: "50 #{assigns.food["unit"]} di"
          ),
        count: halves(assigns.quantity, Packs.piece(assigns.food) || assigns.food["pack"])
      )

    ~H"""
    <div class="half-steps">
      <button
        type="button"
        class="round"
        phx-click="stock"
        phx-value-id={@food["id"]}
        phx-value-dir="down"
        data-repeat
        aria-label={"Togli #{@step} #{@name}"}
        disabled={@quantity <= 0}
      >
        <.icon name="minus" />
      </button>
      <span :if={@count} class="count">{@count}</span>
      <span :if={!@count} class="count weight">{fmt(@quantity)}<small>{@food["unit"]}</small></span>
      <button
        type="button"
        class="round"
        phx-click="stock"
        phx-value-id={@food["id"]}
        phx-value-dir="up"
        data-repeat
        aria-label={"Aggiungi #{@step} #{@name}"}
      >
        <.icon name="plus" />
      </button>
    </div>
    """
  end

  # ------------------------------------------------------------------- sheet

  attr :id, :string, required: true
  attr :body, :map, required: true
  attr :foods, :map, required: true
  attr :today, Date, required: true
  attr :uses, :list, default: [], doc: "coming dishes with this product: when, name, qty"
  slot :actions

  def product_sheet(assigns) do
    food = assigns.foods[assigns.id]
    info = Bands.info(food)
    quantity = assigns.body["stock"][assigns.id] || 0
    unit = Packs.natural(quantity, food)

    profile =
      unless personal?(assigns, assigns.id) do
        price = Dispensa.Costs.product_price(assigns.body, food, assigns.today)
        Dispensa.FoodProfile.describe(food, info, price)
      end

    assigns =
      assign(assigns,
        profile: profile,
        food: food,
        info: info,
        title: label(food, info),
        personal: personal?(assigns, assigns.id),
        quantity: quantity,
        unit: unit,
        count: Packs.count(quantity, unit, food),
        whole: Portions.whole_pack(food),
        partners: partners(assigns, info),
        cooking: Screen.requires_cooking?(food)
      )

    ~H"""
    <.sheet id="prodotto" title={@title}>
      <div class="product-id">
        <.pack info={@info} />
        <div>
          <p :if={@food["name"] != @title}>{@food["name"]}</p>
          <p class="muted">{place(@food)}</p>
          <p :if={Dispensa.Storage.label(@food, @info.role)} class="muted">
            {Dispensa.Storage.label(@food, @info.role)}
          </p>
          <span :if={@info.role} class="kind" data-band={@info.band}>{@info.label}</span>
        </div>
      </div>
      <p :if={@personal} class="note">
        È un prodotto tuo: lo usi nei piatti che componi tu, non nelle proposte automatiche.
      </p>
      <p :if={@cooking} class="note">
        {@food["label_instructions"] || "Va cotto prima di mangiarlo."}
      </p>
      <p :if={@food["archive"] && @food["manual_only"]} class="note">
        Puoi aggiungerlo a mano a un pasto. Per ora non ci sono ricette automatiche adatte.
      </p>
      <p :if={@food["weight_basis"] == "drained"} class="note">
        Per le dosi e le scorte pesa il prodotto sgocciolato. Verifica sull’etichetta i valori per 100 g sgocciolati.
      </p>
      <p :if={@food["weight_basis"] == "pulp"} class="note">
        Per le dosi e le scorte pesa la polpa, senza buccia e nocciolo.
      </p>
      <p :if={@food["archive"] && !@food["pack"] && !@food["weight_basis"]} class="note">
        Formato della confezione sconosciuto. Indica la quantità in {@food["unit"]}.
      </p>

      <div class="at-home">
        <div>
          <h2>In casa</h2>
          <small class="muted">
            {if @quantity > 0, do: stock_text(@quantity, @food), else: "Per ora non ne hai"}
          </small>
        </div>
        <.stepper food={@food} quantity={@quantity} />
      </div>
      <details open={is_nil(@food["pack"]) and @quantity == 0}>
        <summary>Scrivi la quantità precisa</summary>
        <form id="scorta-form" class="exact" phx-submit="stock-exact">
          <label>
            Quantità
            <input
              id={"scorta-#{@id}-#{@quantity}"}
              name="qty"
              inputmode="decimal"
              value={fmt(@count)}
              maxlength="8"
              autocomplete="off"
            />
          </label>
          <label>
            Unità
            <select name="unit">
              <option
                :for={{unit, size} <- Packs.units(@food)}
                value={unit}
                selected={unit == @unit}
              >
                {stock_unit(unit, size, @food)}
              </option>
            </select>
          </label>
          <button class="secondary small">Salva</button>
        </form>
      </details>
      <label :if={@quantity > 0} class="check">
        <input
          type="checkbox"
          phx-click="soon"
          phx-value-id={@id}
          checked={is_map_key(@body["use_soon"] || %{}, @id)}
        />
        <span>
          Da finire presto.{unless @food["manual_only"],
            do: " Le prossime proposte lo usano per primo."}
        </span>
      </label>
      <label :if={@whole && !@personal} class="check">
        <input
          type="checkbox"
          phx-click="whole"
          phx-value-id={@id}
          checked={is_map_key(@body["use_whole"] || %{}, @id)}
        />
        <span>
          Usa per intero. Quando entra in un piatto si finiscono tutti i {fmt(@whole)} {@food["unit"]}, o quello che resta della confezione aperta.
        </span>
      </label>

      <h2>Quanto spesso lo vuoi</h2>
      <.votes field="ratings" id={@id} value={@body["ratings"][@id]} />

      <ul :if={@uses != []} class="ingredients" aria-label="Nei prossimi piatti">
        <li :for={use <- @uses}>
          <span><b>{use.when}</b> <br />{use.name}</span><b>{use.qty}</b>
        </li>
      </ul>
      <p :if={@partners != []}>
        Sta bene con {Enum.join(@partners, ", ")}.
      </p>

      <h2>Per 100 {@food["unit"]}</h2>
      <.values food={@food} />
      <.profile
        :if={@profile}
        p={@profile}
        food={@food}
        goal={@body["profile"]["goal"]}
        targets={@body["targets"]}
      />
      <p :if={@food["unit_inferred"]} class="muted">
        Unità dedotta dal tipo di alimento e dai valori nutrizionali. Verifica sulla confezione che la tabella sia per 100 {@food[
          "unit"
        ]}.
      </p>
      <p :if={@food["estimated"] && !@food["unit_inferred"]} class="muted">
        Valori stimati o da verificare sulla confezione.
      </p>
      <.label_details food={@food} personal={@personal} />
      {render_slot(@actions)}
    </.sheet>
    """
  end

  defp profile(assigns) do
    assigns =
      assign(
        assigns,
        :shares,
        Dispensa.FoodProfile.shares(assigns.targets, assigns.p.per_portion)
      )

    ~H"""
    <details class="label" id="profilo-alimento">
      <summary>Porzione e confronto</summary>
      <div class="stack">
        <p>Stime indicative, versione 1. Il trattino indica un dato sconosciuto.</p>
        <h3>Nutrizione · {@p.basis}</h3>
        <p :if={@p.portion}>
          Porzione indicativa: {fmt(@p.portion)} {@food["unit"]}. I valori si riferiscono al peso indicato, senza condimenti.
        </p>
        <p :if={!@p.portion}>Porzione da definire.</p>
        <dl class="values">
          <div :for={{k, label, u} <- shown(@food)}>
            <dt>{label} ({u})</dt>
            <dd>{Nutrients.format(@p.per_portion[k])} / {Nutrients.format(@p.per_energy[k])}</dd>
          </div>
        </dl>
        <small>Primo valore per porzione, secondo per 100 kcal.</small>
        <h3>Sport</h3>
        <p :if={@shares != %{}}>
          Una porzione rispetto al tuo piano giornaliero: {Enum.join(
            for(
              {k, label} <- [
                {"kcal", "energia"},
                {"protein", "proteine"},
                {"carbs", "carboidrati"},
                {"fat", "grassi"}
              ],
              value = @shares[k],
              do: "#{label} #{Nutrients.format(value)}%"
            ),
            ", "
          )}.
        </p>
        <p>
          {case @p.protein do
            :soy -> "Soia: apporta tutti gli amminoacidi essenziali."
            :pulse -> "Legumi: abbinali a cereali per completare il profilo amminoacidico."
            :grain -> "Cereali: abbinali a legumi per aumentare l’apporto di lisina."
            _ -> "Qualità proteica non determinata."
          end} {case @goal do
            "gain" -> "Per aumentare il peso considera anche l’energia totale del pasto."
            "lose" -> "Per perdere peso confronta proteine e fibre a parità di calorie."
            _ -> "Considera carboidrati, grassi e proteine dell’intero pasto."
          end}
        </p>
        <h3>Salute</h3>
        <p :if={@shares["fiber"] || @shares["salt"]}>
          Per porzione:
          <span :if={@shares["fiber"]}>
            {Nutrients.format(@shares["fiber"])}% dell’obiettivo di fibre.
          </span>
          <span :if={@shares["salt"]}>
            {Nutrients.format(@shares["salt"])}% del limite giornaliero di sale.
          </span>
        </p>
        <p>
          NOVA: {@food["nova"] || "—"}. Zuccheri aggiunti: {if @p.added,
            do: "indicati tra gli ingredienti, quantità ignota",
            else: "non determinati"}.
          Funzioni degli additivi: {if @p.functions == [],
            do: "—",
            else: Enum.join(@p.functions, ", ")}.
        </p>
        <p :if={@food["off_micro"]}>
          Stime OFF non confermate per 100 {@food["unit"]}, escluse dai totali: {Enum.join(
            for(
              {k, label, u} <- Nutrients.fields(),
              v = @food["off_micro"][k],
              do: "#{label} #{Nutrients.format(v)} #{u}"
            ),
            ", "
          )}.
        </p>
        <h3>Praticità</h3>
        <p :if={!@p.practice}>Preparazione da verificare.</p>
        <p :if={@p.practice}>
          {@p.practice.score}/10 · {@p.practice.method} · circa {@p.practice.active} min attivi su {@p.practice.total} totali, anticipo {@p.practice.advance} ore.
          Passaggi: {@p.practice.steps}. Utensili: {Enum.join(@p.practice.equipment, ", ")
          |> then(&if(&1 == "", do: "nessuno", else: &1))}.
          Pulizia {@p.practice.cleaning}/2, impegno di conservazione {@p.practice.storage}/2. {if @p.practice.spontaneous,
            do: "Anche all’ultimo.",
            else: "Da pianificare."}
          {if @p.practice.batch, do: "Conviene preparare più porzioni."} Segui sempre la confezione.
        </p>
        <h3>Costo dai tuoi scontrini</h3>
        <p>
          Per 100 {@food["unit"]}: {Dispensa.Costs.euro(@p.prices.hundred)} · porzione: {Dispensa.Costs.euro(
            @p.prices.serving
          )} · 20 g di proteine: {Dispensa.Costs.euro(@p.prices.protein)}. Energia, scarti e altri ingredienti esclusi.
        </p>
        <h3>Versatilità</h3>
        <p>
          Ricette di base con un ruolo compatibile: {length(@p.recipes)}. Piatti componibili esclusi.
        </p>
        <p :if={@p.pairs != []}>Abbinamenti: {Enum.join(Enum.take(@p.pairs, 8), ", ")}.</p>
      </div>
    </details>
    """
  end

  # Families that go very well with this one, through a product at home first.
  defp partners(a, %{family: family}) when is_binary(family) do
    table = Pairings.table()

    for {id, food} <- a.foods,
        (a.body["stock"][id] || 0) > 0,
        info = Bands.info(food),
        info.family not in [nil, family],
        score = Pairings.score(table, family, info.family),
        score >= 2 do
      {-score, info.family, String.downcase(label(food, info))}
    end
    |> Enum.sort()
    |> Enum.uniq_by(&elem(&1, 1))
    |> Enum.take(4)
    |> Enum.map(&elem(&1, 2))
  end

  defp partners(_, _), do: []

  @doc "Brand and shops of a product in one line."
  def place(food) do
    shops = food |> Stores.outlets() |> Enum.map(&shop_name/1)
    food["brand"] |> brand_and_shops(shops) |> Enum.join(", ")
  end

  attr :food, :map, required: true

  def values(assigns) do
    ~H"""
    <dl class="values">
      <div :for={{key, name, unit} <- shown(@food)}>
        <dt>{name}</dt>
        <dd>
          {display_value(@food, key)}<small :if={
            is_number(@food[key]) or is_number(get_in(@food, ["macro_upper_bounds", key]))
          }>{unit}</small>
        </dd>
      </div>
    </dl>
    <p :if={is_nil(@food["salt"]) or is_nil(@food["fiber"])} class="muted">
      Il trattino indica un dato mancante nella scheda.
    </p>
    """
  end

  defp display_value(food, key) do
    case get_in(food, ["macro_upper_bounds", key]) do
      bound when is_number(bound) -> "<" <> Nutrients.format(bound)
      _ -> Nutrients.format(rounded(food[key]))
    end
  end

  defp shown(food) do
    main = [
      {"kcal", "Energia", "kcal"},
      {"protein", "Proteine", "g"},
      {"carbs", "Carboidrati", "g"},
      {"fat", "Grassi", "g"}
    ]

    others =
      for {key, name, unit} <- Nutrients.fields(),
          key in ~w(fiber salt) or is_number(food[key]),
          do: {key, name, unit}

    main ++ others
  end

  defp rounded(value) when is_float(value), do: Float.round(value, 2)
  defp rounded(value), do: value

  defp vegan_source(%{"vegan_mark" => mark}) when is_binary(mark),
    do: "Il prodotto ha il marchio #{mark}."

  defp vegan_source(%{"vegan_claim" => "nome"}), do: "Il nome del prodotto dice che è vegano."

  defp vegan_source(%{"vegan_claim" => "confezione"}),
    do: "Sulla confezione c’è scritto che è vegano."

  defp vegan_source(_), do: "Open Food Facts indica il prodotto come vegano."

  attr :food, :map, required: true
  attr :personal, :boolean, default: false

  @doc "Ingredients, allergens and the sources of each value, with their licences."
  def label_details(assigns) do
    verified = unless assigns.personal, do: StoreBrands.verified(assigns.food["brand"])
    reports = unless assigns.personal, do: StoreReports.for_food(assigns.food, verified)
    assigns = assign(assigns, verified: verified, reports: reports)

    ~H"""
    <details class="label">
      <summary>Ingredienti e fonti</summary>
      <div class="stack">
        <p :if={@food["sales_name"] not in [nil, "", @food["name"]]}>
          <strong>Denominazione di vendita</strong> · {@food["sales_name"]}
        </p>
        <p :if={@food["retail_sales_name"]}>
          Denominazione del supermercato · {@food["retail_sales_name"]}
        </p>
        <p :if={@food["retail_ingredients"]}>
          Ingredienti riportati dal supermercato · {@food["retail_ingredients"]}
        </p>
        <p :if={@food["retail_hold"] && @food["evidence"] == "label"}>
          Identificazione dalla denominazione del prodotto. Verifica la confezione.
        </p>
        <p :if={
          @food["evidence"] == "label" && !@food["retail_hold"] && @food["ingredients"] in [nil, ""]
        }>
          {vegan_source(@food)} {if @food["linked"],
            do: "La lista degli ingredienti manca.",
            else: "Open Food Facts non elenca gli ingredienti."} Controlla sulla confezione allergeni e ingredienti che vuoi evitare.
        </p>
        <p :if={@food["evidence"] == "label" && @food["ingredients"] not in [nil, ""]}>
          {@food["ingredients"]}
        </p>
        <p :for={url <- @food["retail_sources"] || []}>
          <a href={url} target="_blank" rel="noopener noreferrer">
            Scheda del supermercato · {URI.parse(url).host}
          </a>
        </p>
        <p :if={@food["evidence"] == "single"}>
          La denominazione indica un solo ingrediente. Verifica l’etichetta e gli allergeni.
          <span>
            {if @food["ingredients"] in [nil, ""],
              do: "Nella scheda manca la lista degli ingredienti.",
              else: @food["ingredients"]}
          </span>
        </p>
        <p :if={@food["evidence"] not in ["label", "single"]}>
          {if @food["ingredients"] in [nil, ""],
            do: "Ingredienti non indicati.",
            else: @food["ingredients"]}
        </p>
        <p :if={@personal && @food["reason"]} class="note">Nota della fonte: {@food["reason"]}</p>
        <p :if={@food["allergens"]}>
          {if @food["retail_sources"] || @food["article_codes"],
            do: "Allergeni indicati dalla fonte",
            else: "Allergeni secondo Open Food Facts"} · {@food[
            "allergens"
          ]}
        </p>
        <p :if={@food["traces"]}>Possibili tracce: {@food["traces"]}</p>
        <p :if={@food["reviewed_off"] && @food["review_notes"] not in [nil, ""]}>
          Segnalati nella lettura degli ingredienti: {@food["review_notes"]}. La compatibilità è stimata dagli ingredienti, senza certificazione.
        </p>
        <p :if={@food["gluten"]}>Contiene o può contenere glutine.</p>
        <p :if={@food["nutrition_note"]} class="note">{@food["nutrition_note"]}</p>
        <p :if={is_map(@food["limits"]) and map_size(@food["limits"]) > 0} class="muted">
          Limiti dichiarati in etichetta: {Enum.map_join(@food["limits"], ", ", fn {k, v} ->
            "#{k} #{v}"
          end)}
        </p>
        <p :if={@food["net_g"]}>
          Peso netto {fmt(@food["net_g"])} g, sgocciolato {fmt(@food["drained_g"])} g.
        </p>
        <p :if={@food["pack_estimated"]}>Un pezzo pesa circa {fmt(@food["pack"])} {@food["unit"]}.</p>
        <p :if={@food["barcode"]} class="muted">Codice a barre {@food["barcode"]}</p>
        <p :for={{shop, evidence} <- @food["official_stores"] || %{}}>
          Negozio verificato dal catalogo ·
          <a href={evidence["url"]} target="_blank" rel="noopener noreferrer">{shop}</a>
          · {observed_on(evidence["date"])}
        </p>
        <p :if={@verified}>
          Negozio verificato dal marchio ·
          <a href={elem(@verified, 1)} target="_blank" rel="noopener noreferrer">
            {elem(@verified, 0)}
          </a>
        </p>
        <p :if={@food["receipt_stores"]}>
          Verificato dai tuoi scontrini · {Enum.join(@food["receipt_stores"], ", ")}
        </p>
        <p :if={@reports && @reports.index != []}>
          Segnalato da SpesaVeg · {Enum.join(@reports.index, ", ")}
        </p>
        <p :if={@reports && @reports.off != []}>
          Segnalato da Open Food Facts · {Enum.join(@reports.off, ", ")}
        </p>
        <p :for={{shop, date} <- if(@reports, do: @reports.prices, else: [])}>
          Segnalato da
          <a href="https://prices.openfoodfacts.org/" target="_blank" rel="noopener noreferrer">
            Open Prices, ODbL
          </a>
          · {shop} · {observed_on(date)}
        </p>
        <p :if={@food["archive"] && !@food["barcode"]} class="muted">
          Riferimento Open Food Facts {String.replace_prefix(@food["id"], "off-", "")}. Senza codice a barre verificato.
        </p>
        <p :if={@food["article_codes"]} class="muted">
          Codice articolo {@food["store"]} {Enum.join(@food["article_codes"], " o ")}
        </p>
        <p :if={@food["linked"]} class="muted">
          Scheda aggiunta da un link: confronta ingredienti e valori con la confezione.
        </p>
        <p :if={@food["discovered"]} class="muted">
          Scheda raccolta in automatico{if @food["off_checked"],
            do: " e con valori controllati su Open Food Facts",
            else: ": confronta ingredienti e valori con la confezione"}.
        </p>
        <ul class="sources">
          <li :for={{name, url} <- sources(@food)} :if={!@verified || url != elem(@verified, 1)}>
            <a href={url} target="_blank" rel="noopener noreferrer">{name}</a>
          </li>
        </ul>
        <p :if={sources(@food) == [] and is_binary(@food["source"])} class="muted">
          Fonte: {@food["source"]}
        </p>
      </div>
    </details>
    """
  end

  @doc """
  The pages where the product can be seen, shops first, as `{name, url}`. A
  known barcode always has its page on Open Food Facts.
  """
  def pages(food) do
    off = food["barcode"] && "https://it.openfoodfacts.org/product/#{food["barcode"]}"

    shops =
      Enum.to_list(food["also_at"] || %{}) ++
        for {store, evidence} <- food["official_stores"] || %{}, do: {store, evidence["url"]}

    [
      {food["store"], food["source"]},
      {"sito del produttore", food["manufacturer_source"]}
      | shops ++ [{nil, food["off_source"]}, {nil, off}]
    ]
    |> Enum.filter(fn {_, url} -> is_binary(url) and String.starts_with?(url, "https://") end)
    |> Enum.map(fn {name, url} -> {page_name(url, name), url} end)
    |> Enum.uniq_by(&elem(&1, 0))
    |> Enum.sort_by(&(elem(&1, 0) == @off))
  end

  defp page_name(url, name) do
    cond do
      String.contains?(url, "openfoodfacts.org/") -> @off
      String.contains?(url, "esselunga.it/") -> "Esselunga"
      String.contains?(url, "tigros.it/") -> "Tigros"
      String.contains?(url, "altroconsumo.it/") -> "Altroconsumo"
      String.contains?(url, "fatsecret.it/") -> "FatSecret"
      String.contains?(url, "spesaveg.com/") -> "SpesaVeg"
      String.contains?(url, "amazon.it/") -> "Amazon"
      name in [nil, "Base", "Altro"] -> url |> URI.parse() |> Map.get(:host)
      true -> name
    end
  end

  defp observed_on(date), do: Calendar.strftime(Date.from_iso8601!(date), "%d/%m/%Y")

  # The licences ask for the name of the source next to the data.
  defp sources(food) do
    off = food["off_nutrients"] && "https://it.openfoodfacts.org/product/" <> food["barcode"]

    [
      {source_name(food["source"], food), food["source"]},
      {"Open Food Facts, ODbL", food["off_source"]},
      {"SpesaVeg, ODbL", food["index_source"]},
      {"Open Food Facts, ODbL (altri valori)", off},
      {"Recensione della confezione", food["review_source"]},
      {"Fonte dei valori nutrizionali", food["nutrition_source"]},
      {"Scheda del produttore", food["manufacturer_source"]},
      {"Foto del prodotto", food["label_photo"]},
      {"Foto degli ingredienti", food["ingredients_source"]},
      {"Formato indicato da #{food["store"]}", food["pack_source"]}
      | for({store, url} <- food["also_at"] || %{}, do: {"Scheda su #{store}", url})
    ]
    |> Enum.filter(fn {_, url} -> is_binary(url) and String.starts_with?(url, "https://") end)
    |> Enum.reject(fn {_, url} ->
      Enum.any?(food["official_stores"] || %{}, fn {_, evidence} -> evidence["url"] == url end)
    end)
    |> Enum.uniq_by(&elem(&1, 1))
  end

  defp source_name(url, food) when is_binary(url) do
    cond do
      String.contains?(url, "openfoodfacts.org/") -> "Open Food Facts, ODbL"
      String.contains?(url, "altroconsumo.it/") -> "Altroconsumo"
      String.contains?(url, "spesaveg.com/") -> "SpesaVeg, ODbL"
      String.starts_with?(url, "https://www.amazon.it/dp/") -> "Inserzione Amazon.it"
      food["store"] in [nil, "Altro"] -> "Scheda su #{URI.parse(url).host}"
      true -> "Scheda su #{food["store"]}"
    end
  end

  defp source_name(_, _), do: nil
end
