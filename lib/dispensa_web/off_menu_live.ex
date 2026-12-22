defmodule DispensaWeb.OffMenuLive do
  @moduledoc """
  Log a meal that was not on the menu, then review how to adjust what is left
  of the day. Logging and adjusting are two separate, explicit saves.
  """
  use Phoenix.LiveView

  alias Dispensa.{Discovery, Kitchen, Planner, Product, Rebalance}

  import DispensaWeb.Display,
    only: [
      fmt: 1,
      icon: 1,
      today_in_rome: 0,
      dayname: 1,
      datelabel: 1,
      slotname: 1,
      nutrition: 1,
      matches_text?: 2,
      flash_banner: 1,
      app_header: 1
    ]

  @impl true
  def mount(params, _session, socket) do
    if connected?(socket), do: Discovery.subscribe()
    doc = socket.assigns.doc
    today = today_in_rome()
    date = parse_date(params["date"], today)

    if doc.body["weeks"][Kitchen.week_id(date)] do
      {:ok,
       socket
       |> assign(
         page_title: "Fuori menù",
         today: today,
         date: date,
         base_foods: Discovery.snapshot().foods,
         base_recipes: Kitchen.catalog("recipes"),
         revision: 0
       )
       |> assign_doc(doc)
       |> open_slot(params["slot"])
       |> review()}
    else
      # The menu page creates a week the first time it is opened.
      {:ok, redirect(socket, to: "/?date=#{date}")}
    end
  end

  defp parse_date(raw, today) when is_binary(raw) do
    case Date.from_iso8601(raw) do
      {:ok, date} -> if abs(Date.diff(date, today)) <= 366, do: date, else: today
      _ -> today
    end
  end

  defp parse_date(_, today), do: today

  defp assign_doc(s, doc) do
    a = s.assigns
    day = Date.day_of_week(a.date) - 1
    meals = Kitchen.meals(doc.body, Kitchen.week_id(a.date))

    assign(s,
      doc: doc,
      foods: Discovery.for_kitchen(a.base_foods, doc.body),
      recipes: Map.merge(a.base_recipes, doc.body["recipes"]),
      meals: Map.new(Kitchen.slots(), &{&1, meals[Kitchen.key({day, &1})]})
    )
  end

  # Without a slot the page opens on the review, if there is something to review.
  defp open_slot(s, slot) do
    a = s.assigns
    pending = for slot <- Kitchen.slots(), !a.meals[slot]["done"], do: slot

    selected =
      cond do
        slot in pending -> slot
        is_nil(slot) and open?(a) -> nil
        true -> List.first(pending)
      end

    assign(s, pending: pending, slot: selected, items: %{}, name: "", search: "")
  end

  defp open?(a), do: Rebalance.open_slots(a.doc.body, a.date, a.today) != []

  defp review(s, stock_only \\ false)
  defp review(%{assigns: %{slot: slot}} = s, _) when not is_nil(slot), do: idle(s)

  defp review(s, stock_only) do
    a = s.assigns

    s =
      assign(s,
        review_home: stock_only,
        review_ref: to_string(System.unique_integer([:positive]))
      )

    case Rebalance.propose(a.doc.body, a.date, a.foods, a.recipes, a.today, stock_only) do
      {:ok, proposal} -> assign(s, proposal: proposal, reason: nil)
      {:error, reason} -> assign(s, proposal: nil, reason: reason)
    end
  end

  defp idle(s), do: assign(s, proposal: nil, reason: nil, review_home: false, review_ref: nil)

  @impl true
  def handle_event(event, params, socket) do
    socket = socket |> clear_flash() |> assign(today: today_in_rome())
    {:noreply, act(event, params, socket, socket.assigns)}
  end

  defp act("slot", %{"slot" => slot}, s, _), do: s |> open_slot(slot) |> review()
  defp act("log-another", _, s, a), do: s |> open_slot(List.first(a.pending)) |> review()

  defp act("edit", p, s, a) do
    items =
      Map.new(a.items, fn {id, old} -> {id, quantity(p["qty"][id]) || old} end)

    added = if a.foods[p["extra"]], do: %{p["extra"] => 100}, else: %{}

    assign(s,
      items: Map.merge(added, items),
      name: String.slice(p["name"] || "", 0, 90),
      search: if(added == %{}, do: String.slice(p["search"] || "", 0, 90), else: "")
    )
  end

  defp act("remove", %{"id" => id}, s, a), do: assign(s, items: Map.delete(a.items, id))

  defp act("planned", _, s, a) do
    items = Kitchen.items(a.meals[a.slot], a.recipes)
    assign(s, items: Map.take(items, Map.keys(a.foods)))
  end

  # A private food, stored exactly like one added from the catalogue.
  defp act("add-food", p, s, a) do
    form = Map.merge(Map.take(p, ~w(name kcal protein carbs fat unit)), %{"store" => "Base"})

    with qty when not is_nil(qty) <- quantity(p["amount"]),
         {:ok, food} <- Product.from_form(form, %{}) do
      with {:ok, s} <- save(s, put_in(a.doc.body, ["foods", food["id"]], food)) do
        s
        |> assign(items: Map.put(a.items, food["id"], qty), revision: a.revision + 1)
        |> put_flash(:info, "#{food["name"]} aggiunto al pasto e al tuo catalogo.")
      end
    else
      nil -> put_flash(s, :error, "Indica quanto ne hai mangiato.")
      {:error, message} -> put_flash(s, :error, message)
    end
  end

  defp act("log", p, s, %{slot: slot} = a) when is_binary(slot) do
    items = Map.new(a.items, fn {id, _} -> {id, quantity(p["qty"][id])} end)

    cond do
      items == %{} ->
        put_flash(s, :error, "Aggiungi almeno un alimento.")

      Enum.any?(items, fn {id, qty} -> is_nil(qty) or is_nil(a.foods[id]) end) ->
        put_flash(s, :error, "Controlla le quantità del pasto.")

      true ->
        id = Product.uid()

        recipe = %{
          "id" => id,
          "name" => name(p["name"], items, a.foods),
          "items" => items,
          "mode" => "manual",
          "slots" => [],
          "pizza" => false,
          "steps" => []
        }

        week = Kitchen.week_id(a.date)
        key = Kitchen.key({Date.day_of_week(a.date) - 1, slot})

        body =
          a.doc.body
          |> put_in(["recipes", id], recipe)
          |> put_in(["weeks", week, "meals", key], %{"id" => id, "pin" => true})
          |> Kitchen.toggle_done(week, key, %{id => recipe})

        with {:ok, s} <- save(s, body) do
          s
          |> open_slot(nil)
          |> assign(slot: nil)
          |> review()
          |> put_flash(:info, "Pasto registrato nel diario: #{String.downcase(slotname(slot))}.")
        end
    end
  end

  defp act("home", %{"only" => only}, s, %{slot: nil}) when only in ~w(yes no),
    do: review(s, only == "yes")

  defp act("confirm", %{"ref" => ref}, s, %{proposal: %{} = proposal, review_ref: ref} = a) do
    fresh = review(s, proposal.stock_only)

    cond do
      Date.before?(a.date, a.today) ->
        put_flash(fresh, :error, "La giornata è finita. Il menù resta invariato.")

      fresh.assigns.proposal != proposal ->
        put_flash(
          fresh,
          :error,
          "La proposta è cambiata. Controlla di nuovo prima di confermare."
        )

      true ->
        with {:ok, s} <- save(s, proposal.body) do
          s
          |> assign(proposal: nil, reason: :confirmed)
          |> put_flash(:info, "Pasti rimasti aggiornati.")
        end
    end
  end

  defp act(_, _, s, _), do: s

  # Any change saved elsewhere discards the page, so a proposal never
  # overwrites a menu that it was not computed on.
  defp save(s, body) do
    case Kitchen.save(s.assigns.doc, body) do
      {:ok, doc} ->
        {:ok, assign_doc(s, doc)}

      :stale ->
        s
        |> put_flash(:error, "Menù modificato altrove. Controlla di nuovo prima di confermare.")
        |> push_navigate(to: "/fuori-menu?date=#{s.assigns.date}")

      _ ->
        put_flash(s, :error, "Salvataggio non riuscito. Riprova.")
    end
  end

  defp quantity(value), do: Product.number(value, 0.01, 10_000)

  defp name(raw, items, foods) do
    name = String.trim(raw || "")

    if String.length(name) in 2..90 do
      name
    else
      items
      |> Enum.sort_by(fn {id, qty} -> {-foods[id]["kcal"] * qty, id} end)
      |> Enum.map_join(", ", fn {id, _} -> foods[id]["name"] end)
      |> String.slice(0, 90)
    end
  end

  # Everything can be logged, including foods voted out of the suggestions.
  defp choices(foods, stock, items, search) do
    query = search |> String.trim() |> String.downcase()

    foods
    |> Map.values()
    |> Enum.reject(&(&1["duplicate_of"] || items[&1["id"]] || !matches_text?(&1, search)))
    |> Enum.sort_by(fn f ->
      name = String.downcase(f["name"])
      {not String.starts_with?(name, query), (stock[f["id"]] || 0) <= 0, name}
    end)
    |> Enum.take(60)
  end

  defp reason(:balanced), do: "La giornata resta vicina ai tuoi obiettivi."
  defp reason(:none), do: "Non ci sono altri pasti da adattare in questa giornata."
  defp reason(:confirmed), do: "I pasti rimasti sono aggiornati nel menù."

  defp reason(:unavailable),
    do: "Non trovo piatti che avvicinino la giornata agli obiettivi. Il menù resta invariato."

  @impl true
  def handle_info(:catalog_changed, s) do
    a = s.assigns

    s =
      s
      |> assign(base_foods: Discovery.snapshot().foods, today: today_in_rome())
      |> assign_doc(a.doc)

    s = if a.proposal || a.reason == :unavailable, do: review(s, a.review_home), else: s
    {:noreply, s}
  end
end
