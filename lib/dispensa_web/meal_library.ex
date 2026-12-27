defmodule DispensaWeb.MealLibrary do
  @moduledoc "Private shortcuts to reopen a meal in the ordinary editable preview."
  use Phoenix.Component
  import Phoenix.LiveView
  import DispensaWeb.Parts, only: [icon: 1, sheet: 1]
  import DispensaWeb.Display, only: [n: 1, said: 2, slotname: 1, datelabel: 1]
  alias Dispensa.{Extras, Finder, MealBook}
  alias DispensaWeb.{Board, MealPreview, TodayLive}

  @sections ~w(recent favourites drafts)

  def open(s, %{"modifica" => id}, date) when is_binary(id) do
    case date && MealBook.logged(s.assigns.body, date, id) do
      nil -> put_flash(s, :error, "Non trovo più questa registrazione.")
      entry -> preview(s, :edit, entry)
    end
  end

  def open(s, %{"bozza" => id}, _) do
    case Enum.find(MealBook.drafts(s.assigns.body), &(&1["id"] == id)) do
      nil -> put_flash(s, :error, "Questa bozza non è più disponibile.")
      entry -> preview(s, :draft, entry)
    end
  end

  def open(s, _, _), do: s

  defp preview(s, kind, entry) do
    a = s.assigns
    date = if kind == :reuse, do: a.day || a.today, else: Date.from_iso8601!(entry["date"])
    chosen = if kind == :reuse, do: a.chosen || entry["slot"], else: entry["slot"]
    draft = MealPreview.restore(entry["rows"])

    s
    |> assign(
      recall: {kind, entry},
      library: nil,
      naming: nil,
      text: "",
      estimate: nil,
      preview: :local,
      drafts: %{local: draft},
      swaps: %{},
      known: %{},
      reconcile: false,
      day: date,
      chosen: chosen || "extra",
      form: nil,
      scan: nil,
      picker: nil,
      portion: nil,
      detail: nil
    )
    |> Board.reload()
  end

  def complete?(a),
    do:
      a.items != [] and Enum.all?(a.items, &(&1.type == :food)) and
        !a.separate and is_nil(a.busy) and is_nil(a.scan)

  def act("book-open", %{"tab" => tab}, s, %{items: [], recall: nil, photo: false, busy: nil})
      when tab in @sections,
      do: assign(s, library: tab, book_query: "")

  def act("book-copy", _, s, %{recall: {:edit, _}, busy: nil} = a) do
    if complete?(a) do
      rows = MealBook.snapshot(a.items)
      entry = %{"rows" => rows, "slot" => a.slot, "name" => MealBook.summary(rows)}
      s |> assign(day: a.today, chosen: nil) |> preview(:reuse, entry)
    else
      s
    end
  end

  def act("book-close", _, s, _), do: assign(s, library: nil, naming: nil)

  def act("book-search", %{"q" => query}, s, _) when is_binary(query),
    do: assign(s, book_query: String.slice(query, 0, 60))

  def act("book-use", %{"id" => id}, s, %{library: tab, items: [], busy: nil} = a)
      when tab in @sections do
    if entry = find(a, id) do
      preview(s, if(tab == "drafts", do: :draft, else: :reuse), entry)
    else
      s
    end
  end

  def act("book-star", params, s, a) do
    entry =
      cond do
        a.library in @sections ->
          find(a, params["id"])

        complete?(a) ->
          rows = MealBook.snapshot(a.items)
          %{"name" => MealBook.summary(rows), "rows" => rows, "slot" => a.slot}

        true ->
          nil
      end

    if entry do
      favourite = MealBook.favourite(a.body, entry["rows"])
      name = favourite["name"] || entry["name"]
      assign(s, naming: Map.put(entry, "name", name), balance: nil)
    else
      s
    end
  end

  def act("book-name", %{"name" => value}, s, %{naming: %{} = entry} = a) when is_binary(value) do
    name = value |> String.trim() |> String.slice(0, 60)

    if name == "" do
      put_flash(s, :error, "Scegli un nome per il pasto.")
    else
      body = MealBook.save_favourite(a.body, entry["rows"], entry["slot"], name)

      Board.save(s, body,
        undo: true,
        message: "«#{name}» tra i preferiti.",
        assign: [naming: nil, library: nil]
      )
    end
  end

  def act("book-unstar", _, s, %{naming: %{} = entry} = a) do
    if saved = MealBook.favourite(a.body, entry["rows"]) do
      Board.save(s, MealBook.remove(a.body, "meal_favourites", saved["id"]),
        undo: true,
        message: "Rimosso dai preferiti.",
        assign: [library: nil, naming: nil]
      )
    else
      s
    end
  end

  def act("book-remove", %{"id" => id}, s, %{library: tab} = a)
      when tab in ["favourites", "drafts"] do
    if find(a, id) do
      {field, message} =
        if tab == "drafts",
          do: {"meal_drafts", "Bozza eliminata."},
          else: {"meal_favourites", "Rimosso dai preferiti."}

      Board.save(s, MealBook.remove(a.body, field, id),
        undo: true,
        message: message,
        assign: [library: nil]
      )
    else
      s
    end
  end

  def act("book-draft", _, s, a) do
    if complete?(a) and not match?({:edit, _}, a.recall) do
      id =
        case a.recall do
          {:draft, entry} -> entry["id"]
          _ -> nil
        end

      body = MealBook.save_draft(a.body, MealBook.snapshot(a.items), a.date, a.slot, id)

      Board.save(s, body,
        undo: true,
        to: "/registra",
        message: "Bozza salvata per #{said(a.date, a.today)}. Da confermare."
      )
    else
      put_flash(s, :error, "Completa prima le voci del pasto.")
    end
  end

  def act(_, _, s, _), do: s

  defp find(a, id), do: Enum.find(entries(a.library, a), &(&1["id"] == id))
  defp entries("recent", a), do: MealBook.recent(a.body, a.today, a.foods, a.recipes)
  defp entries("favourites", a), do: MealBook.favourites(a.body)
  defp entries("drafts", a), do: MealBook.drafts(a.body)

  defp results(a) do
    q = Finder.words(a.book_query)

    Enum.filter(entries(a.library, a), fn entry ->
      text = Finder.plain(entry["name"] <> " " <> MealBook.summary(entry["rows"]))
      Enum.all?(q, &Finder.has?(text, &1))
    end)
  end

  defp when_text(entry, today) do
    date = if entry["date"], do: Date.from_iso8601!(entry["date"])

    day =
      if date do
        if abs(Date.diff(date, today)) < 2,
          do: String.capitalize(said(date, today)),
          else: datelabel(date)
      end

    [day, if(entry["slot"], do: slotname(entry["slot"]), else: "In più")]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" · ")
  end

  defp tabs(body),
    do: [
      {"recent", "Recenti", "clock"},
      {"favourites", "Preferiti", "star"},
      {"drafts",
       if(MealBook.drafts(body) == [],
         do: "Bozze",
         else: "Bozze (#{length(MealBook.drafts(body))})"
       ), "more"}
    ]

  attr :body, :map, required: true
  attr :active, :string, default: nil

  def shortcuts(assigns) do
    ~H"""
    <div class="book-tabs" role="group" aria-label="I miei pasti">
      <button
        :for={{tab, label, icon} <- tabs(@body)}
        type="button"
        class="chip"
        phx-click="book-open"
        phx-value-tab={tab}
        aria-pressed={to_string(tab == @active)}
      >
        <.icon name={icon} size={17} />{label}
      </button>
    </div>
    """
  end

  def panel(assigns) do
    ~H"""
    <.sheet :if={@naming} id="meal-name" title="Pasto preferito" close="book-close">
      <form class="stack" id="favourite-name" phx-submit="book-name">
        <label>
          Nome del pasto
          <input
            name="name"
            required
            maxlength="60"
            autocomplete="off"
            value={String.slice(@naming["name"], 0, 60)}
          />
        </label>
        <div class="stack tight">
          <small :for={row <- @naming["rows"]}>
            {row["name"]} · {row["amount"]} · {n(row["kcal"])} kcal
          </small>
        </div>
        <small>Salva queste dosi per riutilizzarle. Diario, scorte e voti restano invariati.</small>
        <button class="primary wide" phx-disable-with="Salvo…">Salva preferito</button>
        <button
          :if={MealBook.favourite(@body, @naming["rows"])}
          type="button"
          class="text-btn"
          phx-click="book-unstar"
        >
          Rimuovi dai preferiti
        </button>
      </form>
    </.sheet>
    <.sheet :if={@library && !@naming} id="meal-book" close="book-close" title="I miei pasti">
      <.shortcuts body={@body} active={@library} />
      <% meals = results(assigns) %>
      <form id="book-search" phx-change="book-search" phx-submit="book-search">
        <input
          id={"book-query-#{@library}"}
          type="search"
          name="q"
          value={@book_query}
          aria-label="Cerca nei pasti"
          placeholder="Cerca pasto o alimento"
          maxlength="60"
          autocomplete="off"
          phx-debounce="180"
        />
      </form>
      <small :if={meals != []}>Tocca un pasto per controllare le dosi prima di confermare.</small>
      <p :if={meals == []} class="muted" role="status">
        <%= cond do %>
          <% String.trim(@book_query) != "" -> %>
            Nessun pasto trovato.
          <% @library == "recent" -> %>
            Qui troverai i pasti registrati negli ultimi 90 giorni.
          <% @library == "favourites" -> %>
            Tocca la stella in un’anteprima o nei Recenti per salvare un pasto.
          <% true -> %>
            Usa «Salva bozza» per riprendere un pasto più tardi.
        <% end %>
      </p>
      <div class="book-list">
        <article :for={entry <- meals} class="book-entry">
          <button type="button" class="book-item" phx-click="book-use" phx-value-id={entry["id"]}>
            <small>{when_text(entry, @today)} · {n(Extras.total(entry["rows"]).kcal)} kcal</small>
            <b>{entry["name"]}</b>
            <small>
              {Enum.map_join(entry["rows"], " · ", fn row ->
                Enum.join(Enum.reject([row["name"], row["amount"]], &(&1 in [nil, ""])), " ")
              end)}
            </small>
          </button>
          <div class="book-actions">
            <button
              type="button"
              class="round"
              phx-click="book-star"
              phx-value-id={entry["id"]}
              aria-label={
                if @library == "favourites", do: "Rinomina preferito", else: "Salva tra i preferiti"
              }
              aria-pressed={to_string(!!MealBook.favourite(@body, entry["rows"]))}
            >
              <.icon name="star" size={20} />
            </button>
            <button
              :if={@library != "recent"}
              type="button"
              class="round"
              phx-click="book-remove"
              phx-value-id={entry["id"]}
              aria-label={"Rimuovi #{entry["name"]}"}
            >
              <.icon name="trash" size={20} />
            </button>
          </div>
          <div :if={@library == "recent" && entry["logged"]} class="book-links">
            <button type="button" class="text-btn" phx-click="book-use" phx-value-id={entry["id"]}>
              Duplica
            </button>
            <.link
              navigate={"/registra?giorno=#{entry["date"]}&modifica=#{entry["id"]}"}
              class="text-btn"
            >
              Modifica originale
            </.link>
          </div>
        </article>
      </div>
    </.sheet>
    """
  end

  def exit({:edit, entry}, today),
    do: TodayLive.path(Date.from_iso8601!(entry["date"]), entry["slot"], today)

  def exit(_, _), do: "/"
end
