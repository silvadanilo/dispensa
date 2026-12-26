defmodule DispensaWeb.PreparationLive do
  use Phoenix.LiveView

  alias Dispensa.{Discovery, Kitchen, Planner, Preparations}

  import DispensaWeb.Display, only: [fmt: 1, n: 1, matches_text?: 2, leave_message: 0]
  import DispensaWeb.Parts, only: [icon: 1, shell: 1]

  @empty %{"qty" => %{}, "name" => "", "yield" => "", "search" => ""}

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Discovery.subscribe()

    {:ok,
     socket
     |> assign(
       page_title: "Preparazioni e avanzi",
       catalog: Discovery.current().foods,
       draft: @empty
     )
     |> reload(Kitchen.load(socket.assigns.scope))}
  end

  defp reload(socket, doc) do
    foods = Discovery.for_kitchen(socket.assigns.catalog, doc.body)

    batches =
      doc.body["foods"]
      |> Map.values()
      |> Enum.filter(& &1["batch"])
      |> Enum.sort_by(& &1["batch"]["created"], :desc)

    assign(socket, doc: doc, foods: foods, batches: batches, preview: nil, serving: nil)
  end

  defp choices(foods, stock, draft) do
    query = draft["search"] |> String.trim() |> String.downcase()

    foods
    |> Map.values()
    |> Enum.reject(
      &(&1["duplicate_of"] || draft["qty"][&1["id"]] || !matches_text?(&1, draft["search"]))
    )
    |> Enum.sort_by(fn f ->
      name = String.downcase(f["name"])
      {not String.starts_with?(name, query), (stock[f["id"]] || 0) <= 0, name}
    end)
    |> Enum.take(if(query == "", do: 60, else: map_size(foods)))
  end

  @impl true
  def handle_event("dismiss", %{"kind" => "info"}, socket),
    do: {:noreply, clear_flash(socket, :info)}

  def handle_event("dismiss", %{"kind" => "error"}, socket),
    do: {:noreply, clear_flash(socket, :error)}

  def handle_event(event, params, socket) do
    {:noreply, act(event, params, clear_flash(socket), socket.assigns)}
  end

  defp act("edit", params, s, a) do
    extra = params["extra"]

    changes =
      for {k, n} <- [name: 360, yield: 24, search: 120],
          field = Atom.to_string(k),
          value = params[field],
          is_binary(value) and byte_size(value) <= n,
          into: %{},
          do: {field, value}

    draft = Map.merge(a.draft, changes)

    qty =
      Map.new(draft["qty"], fn {id, v} ->
        case params["qty"] do
          %{^id => x} when is_binary(x) and byte_size(x) <= 24 -> {id, x}
          _ -> {id, v}
        end
      end)

    draft =
      if a.foods[extra] && map_size(qty) < 50,
        do: %{draft | "qty" => Map.put_new(qty, extra, ""), "search" => ""},
        else: %{draft | "qty" => qty}

    assign(s, draft: draft, preview: nil)
  end

  defp act("remove", %{"id" => id}, s, a),
    do: assign(s, draft: Map.update!(a.draft, "qty", &Map.delete(&1, id)), preview: nil)

  defp act("preview", params, s, a) do
    case Preparations.preview(a.doc.body, a.foods, params) do
      {:ok, food} ->
        assign(s,
          preview: food,
          serving: nil,
          draft: Map.merge(@empty, Map.take(params, ~w(name qty yield)))
        )

      {:error, msg} ->
        put_flash(s, :error, msg)
    end
  end

  defp act("portion", %{"batch_id" => id, "grams" => grams}, s, a) do
    case Preparations.portion(a.doc.body, id, grams) do
      {:ok, result} -> assign(s, serving: Map.merge(result, %{id: id, grams: grams}))
      {:error, msg} -> s |> assign(serving: nil) |> put_flash(:error, msg)
    end
  end

  defp act("save", _, s, %{preview: %{} = food} = a) do
    persist(s, Preparations.confirm(a.doc.body, food), "Preparazione aggiunta alle scorte.", true)
  end

  defp act("withdraw", %{"id" => id}, s, %{serving: %{id: id, grams: grams}} = a) do
    persist(
      s,
      Preparations.withdraw(a.doc.body, id, grams),
      "Porzione tolta dalle scorte. Diario invariato."
    )
  end

  defp act(event, %{"id" => id, "version" => version}, s, a) when event in ~w(restore undo) do
    cond do
      version != to_string(a.doc.version) ->
        put_flash(s, :error, "Le scorte sono cambiate. Ricontrolla le quantità.")

      event == "restore" ->
        persist(s, Preparations.restore(a.doc.body, id), "Porzione ripristinata.")

      true ->
        persist(s, Preparations.undo(a.doc.body, id), "Ingredienti ripristinati.")
    end
  end

  defp act("clear-search", _, s, a), do: assign(s, draft: Map.put(a.draft, "search", ""))
  defp act("cancel", _, s, _), do: assign(s, preview: nil, serving: nil)
  defp act(_, _, s, _), do: s

  @impl true
  def handle_info(:catalog_changed, socket) do
    catalog = Discovery.current().foods

    if catalog === socket.assigns.catalog do
      {:noreply, socket}
    else
      foods = Discovery.for_kitchen(catalog, socket.assigns.doc.body)
      {:noreply, assign(socket, catalog: catalog, foods: foods)}
    end
  end

  defp persist(s, result, msg, reset \\ false)
  defp persist(s, {:error, error}, _, _), do: put_flash(s, :error, error)

  defp persist(s, {:ok, body}, msg, reset) do
    case Kitchen.save(s.assigns.doc, body) do
      {:ok, doc} ->
        s
        |> reload(doc)
        |> assign(draft: if(reset, do: @empty, else: s.assigns.draft))
        |> put_flash(:info, msg)

      :stale ->
        s
        |> reload(Kitchen.load(s.assigns.scope))
        |> put_flash(
          :error,
          "Scorte cambiate su un altro dispositivo. Controlla di nuovo le quantità."
        )

      _ ->
        put_flash(s, :error, "Salvataggio non riuscito. Riprova.")
    end
  end

  # ------------------------------------------------------------------ view

  attr :t, :map, required: true

  defp values(assigns) do
    ~H"""
    <dl class="macros four">
      <div :for={
        {key, name, unit} <- [
          {:kcal, "Energia", "kcal"},
          {:protein, "Proteine", "g"},
          {:carbs, "Carboidrati", "g"},
          {:fat, "Grassi", "g"}
        ]
      }>
        <dt>{name}</dt>
        <dd>{n(@t[key])} {unit}</dd>
      </div>
    </dl>
    """
  end
end
