defmodule DispensaWeb.Parts do
  @moduledoc "The visual pieces every screen shares: shell, packs, plates, bands, sheets."
  use Phoenix.Component
  alias Dispensa.Bands

  @vote_names ["Mai", "Solo se serve", "Ogni tanto", "Spesso", "Preferito"]

  # ------------------------------------------------------------------ icons

  @pot "M4 10h16M6 10v6.500a3 3 0 0 0 3 3h6a3 3 0 0 0 3-3V10M10 3.500l-1 3M15 3.500l-1 3"
  @person "M12 4a4 4 0 1 0 0 8a4 4 0 0 0 0-8M5 20.500c.800-4 3.500-5.500 7-5.500s6.200 1.500 7 5.500"
  @icons %{
    "pot" => @pot,
    "back" => "M15 5l-7 7 7 7",
    "next" => "M9 5l7 7-7 7",
    "plus" => "M12 5v14M5 12h14",
    "trash" => "M4 6h16M9 6V3h6v3M6 6l1 15h10l1-15M10 10v7m4-7v7",
    "minus" => "M5 12h14",
    "close" => "M6 6l12 12M18 6L6 18",
    "done" => "M5 12.5l4.5 4.5L19 7.5",
    "pin" => "M9 3.5h6l-1 6 3.5 4h-11l3.5-4zM12 13.500V21",
    "swap" => "M4 8h14l-4-4M20 16H6l4 4",
    "clock" => "M12 3.500a8.500 8.500 0 1 0 0 17a8.500 8.500 0 0 0 0-17M12 7.500V12l3 2",
    "search" => "M10.500 4a6.500 6.500 0 1 0 0 13a6.500 6.500 0 0 0 0-13M15.500 15.500L20 20",
    "more" => "M5 12h.01M12 12h.01M19 12h.01",
    "mic" =>
      "M12 3.500a3 3 0 0 1 3 3V11a3 3 0 0 1-6 0V6.500a3 3 0 0 1 3-3M6 11a6 6 0 0 0 12 0M12 17v3.500",
    "barcode" => "M4 5v14M8 5v14M11.500 5v14M16 5v14M20 5v14",
    "camera" => "M4 8h3.500L9 5.500h6L16.500 8H20v11H4zM12 10.500a3 3 0 1 0 0 6a3 3 0 0 0 0-6",
    "send" => "M12 19V5M6 11l6-6 6 6",
    "star" => "M12 4l2.500 5.200 5.500.800-4 4 1 5.700-5-2.700-5 2.700 1-5.700-4-4 5.500-.800z"
  }
  attr :name, :string, required: true
  attr :size, :integer, default: 24

  def icon(assigns) do
    assigns = assign(assigns, :path, Map.fetch!(@icons, assigns.name))

    ~H"""
    <svg
      class="icon"
      width={@size}
      height={@size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width={if @name == "more", do: 3.4, else: 2.4}
      stroke-linecap="round"
      stroke-linejoin="round"
      aria-hidden="true"
    >
      <path d={@path} />
    </svg>
    """
  end

  # ------------------------------------------------------------------ shell

  attr :active, :string, default: nil
  attr :flash, :map, default: %{}
  attr :undo, :string, default: nil, doc: "event that takes back the last change"
  attr :bare, :boolean, default: false, doc: "without the sections, for the first visit"
  attr :wide, :boolean, default: false
  attr :confirm, :string, default: nil, doc: "question before leaving with unsaved work"
  attr :id, :string, default: "app"
  slot :inner_block, required: true
  slot :over, doc: "sheets shown above the page"

  def shell(assigns) do
    ~H"""
    <div id={@id} class={["app", @bare && "bare"]} phx-hook="Shell">
      <a class="sr-only" href="#contenuto">Vai al contenuto</a>
      <p class="lost" role="status">Connessione interrotta. Le modifiche riprendono appena torna.</p>
      <main id="contenuto" class={@wide && "wide-page"}>{render_slot(@inner_block)}</main>
      <.tabs :if={!@bare} active={@active} confirm={@confirm} />
      <.toast flash={@flash} undo={@undo} />
      {render_slot(@over)}
    </div>
    """
  end

  attr :active, :string, default: nil
  attr :confirm, :string, default: nil

  def tabs(assigns) do
    assigns = assign(assigns, pot: @pot, person: @person)

    ~H"""
    <nav class="tabs" aria-label="Sezioni">
      <.link navigate="/" data-confirm={@confirm} aria-current={@active == "oggi" && "page"}>
        <svg viewBox="0 0 24 24" aria-hidden="true">
          <circle cx="12" cy="12" r="9.5" fill="none" stroke="currentColor" stroke-width="2.2" />
          <path d="M12 6.5a5.5 5.5 0 1 1-5.500 5.500H12z" fill="currentColor" />
        </svg>
        Oggi
      </.link>
      <.link
        navigate="/ricette"
        data-confirm={@confirm}
        aria-current={@active == "ricette" && "page"}
      >
        <.line d={@pot} /> Ricette
      </.link>
      <.link
        navigate="/registra"
        data-confirm={@confirm}
        class="plus"
        aria-label="Cosa è successo? Aggiungi"
        aria-current={@active == "registra" && "page"}
      >
        <svg viewBox="0 0 24 24" aria-hidden="true">
          <path
            d="M12 4.500v15M4.500 12h15"
            stroke="currentColor"
            stroke-width="3"
            stroke-linecap="round"
          />
        </svg>
      </.link>
      <.link navigate="/casa" data-confirm={@confirm} aria-current={@active == "casa" && "page"}>
        <.line d="M3 11.500h18M3 21h18M5.500 11.500V5h5v6.500M13.500 11.500V7h5v4.500M6 21v-5h4.500v5M14 21v-6.500h4.500V21" />
        In casa
      </.link>
      <.link navigate="/tu" data-confirm={@confirm} aria-current={@active == "tu" && "page"}>
        <.line d={@person} /> Tu
      </.link>
    </nav>
    """
  end

  attr :group, :string, required: true, values: ~w(oggi casa)
  attr :at, :string, required: true, doc: "address of the page on screen"
  attr :date, :any, default: nil, doc: "day being looked at, kept when moving to the week"
  attr :shelf, :string, default: "/compro"
  attr :confirm, :string, default: nil
  slot :end

  @doc "The pages inside a section, at the top of each of them."
  def places(assigns) do
    ~H"""
    <div class="places">
      <nav aria-label={"Pagine di #{if @group == "oggi", do: "Oggi", else: "In casa"}"}>
        <.link
          :for={{path, href, name} <- pages(@group, @date)}
          navigate={href}
          data-confirm={@confirm}
          aria-current={@at == path && "page"}
        >
          {name}
        </.link>
      </nav>
      <.link :if={@group == "casa"} navigate={@shelf} data-confirm={@confirm} class="places-scan">
        <.icon name="barcode" size={26} />
        <small>Lo compro?</small>
      </.link>
      {render_slot(assigns[:end])}
    </div>
    """
  end

  defp pages("oggi", date),
    do: [
      {"/", "/", "Giorno"},
      {"/settimana", "/settimana" <> if(date, do: "?giorno=#{date}", else: ""), "Settimana"}
    ]

  defp pages("casa", _),
    do:
      for(
        {path, name} <- [{"/casa", "In casa"}, {"/spesa", "Spesa"}, {"/prodotti", "Prodotti"}],
        do: {path, path, name}
      )

  attr :navigate, :string, required: true
  attr :title, :string, required: true
  attr :icon, :string, default: nil
  slot :inner_block, required: true, doc: "the line under the title"

  @doc "A row that leads to another page."
  def menu_row(assigns) do
    ~H"""
    <.link navigate={@navigate} class="row">
      <.icon :if={@icon} name={@icon} size={28} />
      <span class="text">
        <b>{@title}</b>
        <small>{render_slot(@inner_block)}</small>
      </span>
      <.icon name="next" size={20} />
    </.link>
    """
  end

  attr :d, :string, required: true

  defp line(assigns) do
    ~H"""
    <svg viewBox="0 0 24 24" aria-hidden="true">
      <path
        d={@d}
        fill="none"
        stroke="currentColor"
        stroke-width="2.2"
        stroke-linejoin="round"
        stroke-linecap="round"
      />
    </svg>
    """
  end

  attr :flash, :map, required: true
  attr :undo, :string, default: nil

  def toast(assigns) do
    ~H"""
    <div id="avviso" aria-live="polite" aria-atomic="true">
      <div :if={text = Phoenix.Flash.get(@flash, :info)} class="toast" role="status" data-toast="info">
        <span>{text}</span>
        <button :if={@undo} type="button" phx-click={@undo}>Annulla</button>
        <button
          :if={!@undo}
          type="button"
          phx-click="dismiss"
          phx-value-kind="info"
          aria-label="Chiudi avviso"
        >
          <.icon name="close" size={20} />
        </button>
      </div>
    </div>
    <div id="errore" aria-live="assertive" aria-atomic="true">
      <div
        :if={text = Phoenix.Flash.get(@flash, :error)}
        class="toast error"
        role="alert"
        data-toast="error"
      >
        <span>{text}</span>
        <button type="button" phx-click="dismiss" phx-value-kind="error" aria-label="Chiudi avviso">
          <.icon name="close" size={20} />
        </button>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :close, :string, default: "close"
  slot :inner_block, required: true

  def sheet(assigns) do
    ~H"""
    <div class="sheet" id={@id}>
      <button type="button" class="veil" phx-click={@close} tabindex="-1" aria-label="Chiudi">
      </button>
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby={"#{@id}-title"}
        phx-window-keydown={@close}
        phx-key="Escape"
      >
        <header>
          <h1 id={"#{@id}-title"}>{@title}</h1>
          <button type="button" class="round close" phx-click={@close} aria-label="Chiudi">
            <.icon name="close" />
          </button>
        </header>
        {render_slot(@inner_block)}
      </div>
    </div>
    """
  end

  # ------------------------------------------------------------------ packs

  # Three outlines for each pack: body, detail, label.
  @shapes %{
    panetto:
      {"M9 17h46a5 5 0 0 1 5 5v24a5 5 0 0 1-5 5H9a5 5 0 0 1-5-5V22a5 5 0 0 1 5-5z",
       "M11 17h3v34h-3zM50 17h3v34h-3z", "M20 25h24v18H20z"},
    vaschetta:
      {"M6 23h52l-5 26a5 5 0 0 1-5 4H16a5 5 0 0 1-5-4z",
       "M4 16h56a2 2 0 0 1 2 2v4a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2v-4a2 2 0 0 1 2-2z",
       "M19 31h26l-1.500 13h-23z"},
    lattina:
      {"M12 14c0-6 40-6 40 0v38c0 6-40 6-40 0z", "M12 14c0 6 40 6 40 0c0-6-40-6-40 0z",
       "M12 26c0 5 40 5 40 0v18c0 5-40 5-40 0z"},
    busta:
      {"M13 6h38l4 48a4 4 0 0 1-4 4H13a4 4 0 0 1-4-4z", "M13 6h38l.7 8H12.300z",
       "M19 25h26l1.500 20h-29z"},
    pacco:
      {"M14 14l5-8h26l5 8v44H14z", "M14 14h36v5H14z", "M32 26a12 12 0 1 1 0 24a12 12 0 1 1 0-24z"},
    barattolo:
      {"M13 22c0-4 3-6 6-6h26c3 0 6 2 6 6v31a5 5 0 0 1-5 5H18a5 5 0 0 1-5-5z",
       "M16 5h32a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2H16a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2z",
       "M13 29h38v17H13z"},
    bottiglia:
      {"M26 8h12v9c0 5 9 8 9 17v20a5 5 0 0 1-5 5H22a5 5 0 0 1-5-5V34c0-9 9-12 9-17z",
       "M25 3h14v8H25z", "M17 36h30v13H17z"},
    vasetto:
      {"M11 20h42l-4 34a4 4 0 0 1-4 4H19a4 4 0 0 1-4-4z",
       "M8 12h48a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2z",
       "M14 30h36l-1.800 15H15.800z"},
    pane:
      {"M12 54V32C4 30 3 14 18 13h28c15 1 14 17 6 19v22a4 4 0 0 1-4 4H16a4 4 0 0 1-4-4z",
       "M12 32c-3-1-5-4-5-8c0 0 2 5 7 5h36c5 0 7-5 7-5c0 4-2 7-5 8z", "M20 36h24v14H20z"},
    frutto:
      {"M32 18c9-7 23-2 23 14c0 15-10 26-17 26c-3 0-4-1-6-1s-3 1-6 1C19 58 9 47 9 32c0-16 14-21 23-14z",
       "M33 17c0-8 5-13 13-13c0 8-5 13-13 13z", "M18 30a6 8 0 1 1 0 .100z"},
    barretta:
      {"M9 19h46v26H9z",
       "M3 17l6 3v24l-6 3 3-5-3-5 3-5-3-5 3-5zM61 17l-6 3v24l6 3-3-5 3-5-3-5 3-5-3-5z",
       "M17 26h30v12H17z"},
    niente:
      {"M32 10a22 22 0 1 1 0 44a22 22 0 1 1 0-44zm0 4a18 18 0 1 0 0 36a18 18 0 1 0 0-36z", "", ""}
  }
  attr :info, :map, default: nil, doc: "from Dispensa.Bands, or nil for an empty place"
  attr :class, :string, default: nil

  def pack(assigns) do
    {body, detail, label} =
      Map.fetch!(@shapes, if(assigns.info, do: Bands.shape(assigns.info), else: :niente))

    assigns = assign(assigns, body: body, detail: detail, label: label)

    ~H"""
    <svg
      class={["pack", @class]}
      data-band={@info && @info.band}
      viewBox="0 0 64 64"
      aria-hidden="true"
    >
      <path d={@body} /><path d={@detail} /><path d={@label} />
    </svg>
    """
  end

  # ------------------------------------------------------------------ plate

  attr :pieces, :list, required: true, doc: "from Dispensa.Pieces.list/2"
  attr :size, :integer, default: 190
  attr :rim, :boolean, default: true

  def plate(assigns) do
    assigns = assign(assigns, sectors: sectors(assigns.pieces), touch: touch?(assigns.pieces))

    ~H"""
    <svg class="plate" width={@size} height={@size} viewBox="0 0 200 200" aria-hidden="true">
      <circle :if={@rim} class="rim-1" cx="100" cy="104" r="96" />
      <circle class="rim-2" cx="100" cy="98" r="96" />
      <circle class="well" cx="100" cy="98" r="78" />
      <path :for={{band, d} <- @sectors} data-band={band} d={d} />
      <path :if={@touch} data-band="T" d={@touch} />
    </svg>
    """
  end

  # The weight on the plate, not the calories: this is what the eye sees.
  defp sectors(pieces) do
    weights =
      for piece <- pieces, piece.info.band != "T", reduce: %{} do
        acc -> Map.update(acc, piece.info.band, weight(piece), &(&1 + weight(piece)))
      end

    case Enum.sort_by(weights, fn {band, _} -> Bands.order(band) end) do
      [] ->
        []

      [{band, _}] ->
        [{band, circle(100, 98, 58)}]

      many ->
        total = many |> Enum.map(fn {_, w} -> :math.sqrt(w) end) |> Enum.sum()

        {paths, _} =
          Enum.map_reduce(many, :math.pi() * 0.78, fn {band, w}, from ->
            to = from + :math.sqrt(w) / total * 2 * :math.pi()
            {{band, sector(from + 0.035, to - 0.035)}, to}
          end)

        paths
    end
  end

  @dry ~w(pasta small_pasta rice slow_grain dry_grain buckwheat couscous polenta mash
          split_lentils dry_lentils dry_split_pulses dry_beans textured_protein dry_ragu dry_chunks oats flakes)a
  defp weight(%{info: %{role: role}, qty: qty}) when role in @dry, do: qty * 2.3
  defp weight(%{qty: qty}), do: qty

  defp sector(from, to) do
    large = if to - from > :math.pi(), do: 1, else: 0
    middle = (from + to) / 2

    "M#{point(middle, 5)}L#{point(from, 71)}A71 71 0 #{large} 1 #{point(to, 71)}z"
  end

  defp point(angle, r),
    do: "#{round1(100 + r * :math.cos(angle))} #{round1(98 + r * :math.sin(angle))}"

  defp round1(x), do: :erlang.float_to_binary(x, decimals: 1)

  defp circle(x, y, r),
    do: "M#{x - r} #{y}a#{r} #{r} 0 1 0 #{2 * r} 0a#{r} #{r} 0 1 0 #{-2 * r} 0z"

  @dots [
    {92, 84, 6},
    {112, 78, 5},
    {80, 104, 5},
    {108, 104, 7},
    {96, 120, 5},
    {124, 96, 5},
    {84, 66, 4}
  ]
  defp touch?(pieces) do
    if Enum.any?(pieces, &(&1.info.band == "T")),
      do: Enum.map_join(@dots, fn {x, y, r} -> circle(x, y, r) end)
  end

  # ------------------------------------------------------------------ votes

  attr :field, :string, required: true
  attr :id, :string, required: true
  attr :value, :integer, default: nil

  @doc "The five levels: Mai, Solo se serve, Ogni tanto, Spesso, Preferito."
  def votes(assigns) do
    assigns = assign(assigns, :names, Enum.with_index(@vote_names, 1))

    ~H"""
    <div class="votes" role="group" aria-label="Quanto spesso lo vuoi">
      <button
        :for={{name, v} <- @names}
        type="button"
        phx-click="rate"
        phx-value-field={@field}
        phx-value-id={@id}
        phx-value-vote={if @value == v, do: 0, else: v}
        aria-pressed={to_string(@value == v)}
      >
        {name}
      </button>
    </div>
    """
  end

  def vote_name(v) when v in 1..5, do: Enum.at(@vote_names, v - 1)
  def vote_name(_), do: nil
end
