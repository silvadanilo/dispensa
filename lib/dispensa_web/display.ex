defmodule DispensaWeb.Display do
  use Phoenix.Component
  alias Dispensa.{Kitchen, Packs, Planner}

  @days ~w(Lunedì Martedì Mercoledì Giovedì Venerdì Sabato Domenica)
  @months ~w(gennaio febbraio marzo aprile maggio giugno luglio agosto settembre ottobre novembre dicembre)
  @modes %{
    "any" => "Qualsiasi",
    "instant" => "Zero cucina",
    "express" => "Veloce",
    "cook" => "Con calma",
    "mixed" => "Tempi diversi",
    "manual" => "Personale"
  }
  @slots %{
    "breakfast" => "Colazione",
    "lunch" => "Pranzo",
    "snack" => "Merenda",
    "dinner" => "Cena"
  }
  @icons %{
    "menu" =>
      "M5 5h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2M7 3v4M17 3v4M3 10h18M8 15h2M14 15h2",
    "pantry" => "M4 3h16v6H4zM5 9v12h14V9M10 14h4",
    "catalog" => "M10 3a7 7 0 1 1 0 14 7 7 0 0 1 0-14M15 15l6 6",
    "shopping" => "M3 9h18l-2 11H5zM7 9l4-6M17 9l-4-6M9 13v3M15 13v3",
    "settings" =>
      "M3 6h9m4 0h5M3 18h4m4 0h10M14 4a2 2 0 1 0 0 4 2 2 0 0 0 0-4M9 16a2 2 0 1 0 0 4 2 2 0 0 0 0-4",
    "next" => "m9 6 6 6-6 6",
    "back" => "m15 6-6 6 6 6",
    "close" => "M6 6l12 12M6 18 18 6",
    "plus" => "M12 5v14M5 12h14",
    "change" => "M3 7h17l-4-4M21 17H4l4 4",
    "pin" => "m14 3 7 7-3 1-4 5-1 4-9-9 4-1 5-4zM9 15l-6 6",
    "done" => "m4 12 5 5 11-11",
    "time" => "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18M12 7v5l3 2",
    "refresh" => "M4 10a8 8 0 0 1 14-4l2 2m0-5v5h-5m5 6a8 8 0 0 1-14 4l-2-2m0 5v-5h5",
    "leaf" => "M5 18C-1 4 16 6 20 2c1 16-6 20-15 16zm-2 4 11-11"
  }
  def icon(assigns) do
    assigns = assign(assigns, :path, Map.fetch!(@icons, assigns.name))

    ~H"""
    <svg
      class="icon"
      width="20"
      height="20"
      aria-hidden="true"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="1.85"
      stroke-linecap="round"
      stroke-linejoin="round"
    >
      <path d={@path} />
    </svg>
    """
  end

  def to_rome(%DateTime{} = utc) do
    boundary = fn month ->
      last = Date.new!(utc.year, month, 31)
      DateTime.new!(Date.add(last, -rem(Date.day_of_week(last), 7)), ~T[01:00:00])
    end

    offset =
      if DateTime.compare(utc, boundary.(3)) != :lt and
           DateTime.compare(utc, boundary.(10)) == :lt,
         do: 7200,
         else: 3600

    DateTime.add(utc, offset)
  end

  def today_in_rome, do: DateTime.utc_now() |> to_rome() |> DateTime.to_date()

  def format_rome(seconds),
    do: seconds |> DateTime.from_unix!() |> to_rome() |> Calendar.strftime("%d/%m/%Y alle %H:%M")

  @doc "Whole numbers the way they are written in Italian: 2.100."
  def n(value) when is_number(value) do
    value
    |> round()
    |> Integer.to_string()
    |> String.replace(~r/(?<=\d)(?=(\d{3})+$)/, ".")
  end

  def n(_), do: "?"

  @doc "One decimal at most, with a comma: 4,7."
  def d(value, places \\ 1)

  def d(value, places) when is_number(value) do
    value |> Kernel.*(1.0) |> Float.round(places) |> fmt()
  end

  def d(_, _), do: "?"

  @doc "A date as it is said: oggi, domani, giovedì 24 dicembre."
  def said(date, today) do
    case Date.diff(date, today) do
      0 -> "oggi"
      1 -> "domani"
      -1 -> "ieri"
      _ -> "#{String.downcase(dayname(date))} #{date.day}"
    end
  end

  def minutes(nil), do: "?"
  def minutes(total), do: to_string(max(round(total), 1))

  @shares [
    {1 / 6, "un sesto"},
    {1 / 5, "un quinto"},
    {1 / 4, "un quarto"},
    {1 / 3, "un terzo"},
    {1 / 2, "mezza"},
    {2 / 3, "due terzi"},
    {3 / 4, "tre quarti"},
    {3 / 2, "una e mezza"}
  ]
  # A pack of pasta lasts for weeks: its fraction says nothing.
  @weighed ~w(pasta small_pasta rice slow_grain dry_grain buckwheat couscous polenta mash
              split_lentils dry_lentils oats flakes porridge_mix cereal yeast oil seeds
              savory_seeds protein_powder peanut nut_spread nuts bread sweet_bread soy_sauce
              tahini jam cocoa)a

  @doc "How much of a product a dish needs: a share of the pack when it helps, always the weight."
  def serving(food, info, qty) do
    weight = "#{fmt(tidy(qty))} #{food["unit"]}"
    size = info.piece

    share =
      if is_number(size) and size > 0 and info.role not in @weighed do
        ratio = qty / size
        whole = round(ratio)

        cond do
          whole >= 1 and abs(ratio - whole) < 0.03 ->
            "#{whole} #{piece_word(food, size, whole)}"

          found = Enum.find(@shares, fn {part, _} -> abs(ratio - part) < 0.02 end) ->
            {part, words} = found
            if part in [0.5, 1.5], do: "#{words} #{piece_word(food, size, 1)}", else: words

          true ->
            nil
        end
      end

    cond do
      share -> "#{share}, #{weight}"
      info.role in ~w(pasta rice slow_grain dry_grain couscous)a -> "#{weight} a secco"
      true -> weight
    end
  end

  defp tidy(q) when q >= 20, do: round(q)
  defp tidy(q), do: Float.round(q * 1.0, 1)

  defp piece_word(food, size, count) do
    {one, many} =
      if food["pack_estimated"] == true or food["pack"] != size,
        do: {"pezzo", "pezzi"},
        else: {"confezione", "confezioni"}

    if count == 1, do: one, else: many
  end

  @doc "Packs counted in halves for the pantry: ½, 1, 1½."
  def halves(quantity, size) when is_number(size) and size > 0 do
    halves = round(quantity / size * 2)

    cond do
      quantity <= 0 -> "0"
      halves == 0 -> "¼"
      rem(halves, 2) == 0 -> to_string(div(halves, 2))
      halves == 1 -> "½"
      true -> "#{div(halves, 2)}½"
    end
  end

  def halves(_, _), do: nil

  @doc "What is left of the ten dollars every account has for the paid requests."
  def budget(scope) do
    case Dispensa.AiAccess.remaining(scope) do
      n when n < 10_000_000 ->
        "quasi 0"

      n ->
        cents = rem(n, 1_000_000_000) |> div(10_000_000) |> to_string()
        "#{div(n, 1_000_000_000)},#{String.pad_leading(cents, 2, "0")}"
    end
  end

  @doc "The name of a shop as it is written in a list."
  def shop_name("Base"), do: "Ovunque"
  def shop_name("Altro"), do: "Altro negozio"
  def shop_name(name), do: name

  @doc "A short name for a product, without the commercial details."
  defdelegate label(food, info), to: Dispensa.Bands, as: :name

  def dayname(date), do: Enum.at(@days, Date.day_of_week(date) - 1)
  def short(date), do: String.slice(dayname(date), 0, 3)
  def datelabel(date), do: "#{date.day} #{Enum.at(@months, date.month - 1)}"
  def slotname(slot), do: @slots[slot]
  def mode(m), do: @modes[m]
  def fmt(v) when is_number(v) and v == round(v), do: round(v)
  def fmt(v) when is_float(v), do: Float.round(v, 2) |> to_string() |> String.replace(".", ",")
  def fmt(_), do: ""

  @doc "What is being typed in the stock form, or the saved stock in its natural unit."
  def stock_draft(%{stock_draft: %{id: id} = draft, product_id: id}), do: draft

  def stock_draft(%{product_id: id} = a) do
    food = a.foods[id]
    quantity = a.b["stock"][id] || 0
    unit = Packs.natural(quantity, food)
    %{id: id, unit: unit, quantity: quantity, count: Packs.count(quantity, unit, food)}
  end

  @doc "Name of a stock unit in the form. Pieces need their weight to be told apart."
  def stock_unit("base", _, %{"unit" => "ml"}), do: "millilitri"
  def stock_unit("base", _, _), do: "grammi"

  def stock_unit("pack", _, food), do: unit_name("pack", 2, food)

  def stock_unit(unit, size, food),
    do: "#{unit_name(unit, 2, food)} da #{fmt(size)} #{food["unit"]}"

  @doc "Stock counted in packs or pieces when it divides well, always with its weight."
  def stock_text(quantity, food),
    do:
      [stock_count(quantity, food), stock_weight(quantity, food)]
      |> Enum.filter(& &1)
      |> Enum.join(" · ")

  def stock_weight(quantity, food), do: "#{fmt(quantity)} #{food["unit"]}"

  def stock_count(quantity, food) do
    case Packs.natural(quantity, food) do
      "base" ->
        nil

      unit ->
        count = Packs.count(quantity, unit, food)
        "#{fmt(count)} #{unit_name(unit, count, food)}"
    end
  end

  defp unit_name("pack", n, %{"pack_estimated" => true}), do: unit_name("piece", n, %{})
  defp unit_name("pack", 1, _), do: "confezione"
  defp unit_name("pack", _, _), do: "confezioni"
  defp unit_name("piece", 1, _), do: "pezzo"
  defp unit_name("piece", _, _), do: "pezzi"

  def art(id, slot) do
    cond do
      String.starts_with?(id, ["pizza", "auto-piadipizza-", "auto-marinara-"]) ->
        "pizza"

      slot == "breakfast" ->
        "breakfast"

      slot == "snack" ->
        "snack"

      String.starts_with?(id, [
        "zuppa",
        "toscana",
        "pasta-fagioli",
        "stufato",
        "crema",
        "curry",
        "auto-zuppa-",
        "auto-patate-legumi-",
        "auto-curry-"
      ]) ->
        "soup"

      String.starts_with?(id, ["pasta", "fusilli", "auto-pasta-"]) ->
        "pasta"

      String.contains?(id, ["burger", "piadina", "auto-panino-"]) ->
        "wrap"

      String.starts_with?(id, ["riso", "tofu", "tempeh", "quinoa", "auto-riso-"]) ->
        "rice"

      true ->
        "salad"
    end
  end

  defp matches_shop?(_, "", _), do: true

  defp matches_shop?(food, "mine", prefs),
    do: not Dispensa.Stores.outside?(food, prefs["preferred"])

  defp matches_shop?(food, shop, _), do: shop in Dispensa.Stores.outlets(food)

  def matches_text?(_, ""), do: true

  def matches_text?(food, query) do
    ingredients = food["ingredients"] || food["preview"]["ingredients"]

    String.contains?(
      String.downcase(
        Enum.join(
          [
            food["name"],
            food["brand"],
            ingredients,
            food["barcode"] | food["article_codes"] || []
          ],
          " "
        )
      ),
      String.downcase(String.trim(query))
    )
  end

  def receipt_details(assigns) do
    ~H"""
    <details class="receipt-details">
      <summary>Formato, valori e fonti</summary>
      <small :if={@item["pack"]}>Formato indicato · {fmt(@item["pack"])} {@item["unit"]}</small>
      <small :if={@item["article_codes"]}>
        Codici articolo {@item["store"]} · {Enum.join(@item["article_codes"], " o ")}
      </small>
      <p :if={@item["preview"]["kcal"]}>
        Per 100 {@item["unit"]} · {fmt(@item["preview"]["kcal"])} kcal
        <small
          :for={
            {k, label, unit} <- [
              {"protein", "Proteine", "g"},
              {"carbs", "Carboidrati", "g"},
              {"fat", "Grassi", "g"} | Dispensa.Nutrients.fields()
            ]
          }
          :if={is_number(@item["preview"][k])}
        >
          {label} · {Dispensa.Nutrients.format(@item["preview"][k])} {unit}
        </small>
      </p>
      <small :for={{name, url} <- @item["sources"] || %{}}>
        <a href={url} target="_blank" rel="noopener noreferrer">{name} ↗</a>
      </small>
    </details>
    """
  end

  def all_foods(a) do
    pool = if a.filter == "pending", do: a.candidates, else: a.foods

    for {id, f} <- pool,
        is_nil(f["duplicate_of"]) or a.tab == "pantry" or a.b["ratings"][id] != nil,
        a.tab != "pantry" or (a.b["stock"][id] || 0) > 0,
        matches_shop?(f, a.store, a.prefs),
        a.filter in ["", "pending"] or (a.filter == "verified" and f["off_checked"] == true) or
          (a.filter == "recent" && is_integer(f["added_at"])) or
          (a.filter == "new" && !a.b["ratings"][id] && !a.b["foods"][id]) or
          (a.filter == "likes" && a.b["ratings"][id] in [4, 5]) or
          (a.filter == "excluded" && a.b["ratings"][id] == 1) or
          (a.filter == "personal" && Map.has_key?(a.b["foods"], id)),
        matches_text?(f, a.query),
        do: f
  end

  def last_check(nil), do: "In attesa"

  def last_check(stamp),
    do: stamp |> DateTime.from_unix!() |> to_rome() |> Calendar.strftime("%d/%m/%Y · %H:%M")

  def sorted(foods), do: Enum.sort_by(foods, &String.downcase(&1["name"]))
  def totals(f, m, r), do: Planner.totals(f, Kitchen.items(m, r))

  def nutrition(assigns) do
    ~H"""
    <div class="nutrients">
      <div :for={
        {k, name, unit} <- [
          {:kcal, "Energia", "kcal"},
          {:protein, "Proteine", "g"},
          {:carbs, "Carboidrati", "g"},
          {:fat, "Grassi", "g"}
        ]
      }>
        <small>{name}</small><b>{fmt(Float.round(@t[k]*1.0,1))} {unit}</b>
      </div>
    </div>
    """
  end

  def vote(assigns) do
    ~H"""
    <div class="votes" role="group" aria-label="Valutazione da 1 a 5">
      <button
        :for={
          {label, v} <-
            Enum.with_index(["Mai", "Solo se serve", "Ogni tanto", "Spesso", "Preferito"], 1)
        }
        type="button"
        class={@value == v && "chosen"}
        phx-click="rate"
        phx-value-id={@id}
        phx-value-field={@field}
        value={if @value == v, do: 0, else: v}
        aria-pressed={to_string(@value == v)}
        title={label}
      >
        {v}<small>{label}</small>
      </button>
    </div>
    """
  end

  attr :flash, :map, required: true
  attr :class, :string, default: "status-banner"
  attr :id, :string, default: "flash-banner"
  attr :undo_event, :string, default: nil
  attr :undo_label, :string, default: "Annulla"

  def flash_banner(assigns) do
    ~H"""
    <div id={"#{@id}-info"} class="flash-region" aria-live="polite" aria-atomic="true">
      <div :if={msg = Phoenix.Flash.get(@flash, :info)} class={[@class, :info]} role="status">
        <span>{msg}</span>
        <button :if={@undo_event} type="button" class="flash-undo" phx-click={@undo_event}>
          {@undo_label}
        </button>
        <button type="button" class="flash-close" aria-label="Chiudi avviso" phx-click="dismiss">
          <.icon name="close" />
        </button>
      </div>
    </div>
    <div id={"#{@id}-error"} class="flash-region" aria-live="assertive" aria-atomic="true">
      <div :if={msg = Phoenix.Flash.get(@flash, :error)} class={[@class, :error]} role="alert">
        <span>{msg}</span>
        <button type="button" class="flash-close" aria-label="Chiudi avviso" phx-click="dismiss">
          <.icon name="close" />
        </button>
      </div>
    </div>
    """
  end

  attr :brand_href, :string, default: "/"
  attr :back_href, :string, default: nil
  attr :back_label, :string, default: nil
  attr :nav, :boolean, default: true
  attr :active, :string, default: nil
  # Set while a page holds a draft that leaving would lose.
  attr :confirm, :string, default: nil
  slot :right

  def app_header(assigns) do
    ~H"""
    <header>
      <div class="top">
        <a class="brand" href={@brand_href}>
          <img src="/art/logo.svg" alt="" width="38" height="38" />Dispensa
        </a>
        <nav :if={@nav} aria-label="Sezioni">
          <a
            :for={{id, name, href} <- sections()}
            class={@active == id && "active"}
            href={href}
            data-confirm={@confirm}
          >
            <.icon name={id} />{name}
          </a>
        </nav>
        <a :if={@back_href} class="text-btn" href={@back_href} data-confirm={@confirm}>
          {@back_label}
        </a>
        {render_slot(@right)}
      </div>
    </header>
    """
  end

  defp sections do
    [
      {"menu", "Menù", "/"},
      {"catalog", "Scopri", "/?tab=catalog"},
      {"pantry", "In casa", "/?tab=pantry"},
      {"shopping", "Spesa", "/?tab=shopping"}
    ]
  end

  def leave_message, do: "Uscire dalla pagina? Le modifiche non salvate andranno perse."
end
