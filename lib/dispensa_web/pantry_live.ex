defmodule DispensaWeb.PantryLive do
  @moduledoc """
  What is at home, counted in packs. It also answers the question of every
  evening: what can I cook with this, now. The offer uses only the pantry and
  nothing changes until it is put in a meal.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display, except: [icon: 1]
  import DispensaWeb.Parts
  import DispensaWeb.ProductParts, only: [product_sheet: 1, stepper: 1]
  alias Dispensa.{Bands, Dishes, Finder, Kitchen, Packs, Pieces, Planner, Times}
  alias DispensaWeb.{Board, ProductParts}

  # An offer for each of these limits, nil is any time.
  @limits [{nil, "Quanto serve"}, {5, "5 min"}, {15, "15 min"}, {30, "30 min"}]

  @impl true
  def mount(_params, _session, socket) do
    {:ok, Board.open(socket, page_title: "In casa", query: "", product: nil, cook: nil)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    dates = for i <- 0..6, do: Date.add(socket.assigns.today, i)
    socket = Board.prepare(socket, dates)
    id = params["prodotto"]

    if id && socket.assigns.foods[id],
      do: {:noreply, assign(socket, product: id, sheet: "product")},
      else: {:noreply, socket}
  end

  # ------------------------------------------------------------------ load

  @impl true
  def load(socket) do
    a = socket.assigns
    uses = uses(a)
    soon = soon(a)

    rows =
      for {id, quantity} <- a.body["stock"], food = a.foods[id], some?(food, quantity) do
        info = Bands.info(food)

        %{
          id: id,
          food: food,
          info: info,
          quantity: quantity,
          soon: soon[id],
          note: note(food, quantity, uses[id] || 0)
        }
      end

    rows = Enum.sort_by(rows, &{Bands.order(&1.info.band), ProductParts.name(&1.food), &1.id})

    assign(socket,
      rows: rows,
      soon: Enum.filter(rows, & &1.soon),
      possible: Dishes.possible(a.body, a.foods)
    )
  end

  # Coming dishes for each product.
  defp uses(a) do
    for {_, _, meal} <- Kitchen.window(a.body, a.today, 7),
        meal["done"] != true,
        {id, _} <- Kitchen.items(meal, a.recipes),
        reduce: %{},
        do: (acc -> Map.update(acc, id, 1, &(&1 + 1)))
  end

  # Marked by the person, or with a date read on the label that is near.
  defp soon(a) do
    week = Kitchen.week_id(a.today)
    day = Date.day_of_week(a.today) - 1

    dated =
      for {id, until} <- Board.hints(a, week).expiries, until - day <= 4, into: %{} do
        {id,
         if(until < day,
           do: "scaduto",
           else: "scade #{said(Date.add(a.today, until - day), a.today)}"
         )}
      end

    Map.merge(Map.new(a.body["use_soon"] || %{}, fn {id, _} -> {id, "da finire"} end), dated)
  end

  # The last gram of a pack is not something at home.
  defp some?(food, quantity) do
    size = Packs.piece(food) || food["pack"]
    quantity > if(is_number(size), do: size * 0.025, else: 0)
  end

  defp note(food, quantity, uses) do
    size = Packs.piece(food) || food["pack"]

    [
      if(food["brand"] not in [nil, "", "Generico"], do: food["brand"]),
      if(is_number(size), do: stock_weight(quantity, food)),
      if(uses > 0, do: "in #{uses} #{if uses == 1, do: "piatto", else: "piatti"}")
    ]
    |> Enum.filter(& &1)
    |> Enum.join(", ")
  end

  # ----------------------------------------------------------------- events

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  defp act("find", %{"query" => query}, s, _), do: assign(s, query: String.slice(query, 0, 60))
  defp act("clear", _, s, _), do: assign(s, query: "")

  defp act("add", %{"id" => id}, s, a) do
    if food = a.foods[id] do
      quantity = food["pack"] || 100

      Board.save(s, Map.update!(a.body, "stock", &Kitchen.add(&1, %{id => quantity})),
        message: "#{ProductParts.name(food)}: #{stock_text(quantity, food)} in casa.",
        undo: true,
        assign: [query: ""]
      )
    else
      s
    end
  end

  # ------------------------------------------------------- cook with the pantry

  defp act("cook", params, s, a) do
    food = if a.foods[params["food"]], do: params["food"]

    s
    |> assign(
      sheet: "cook",
      cook: %{
        slots: open_meals(a),
        key: nil,
        food: food,
        limit: nil,
        seen: MapSet.new(),
        offer: nil
      }
    )
    |> then(&look(&1, key: List.first(&1.assigns.cook.slots)))
  end

  defp act("cook-set", params, s, %{cook: %{} = cook}) do
    slot = Enum.find(cook.slots, cook.key, &(slot_id(&1) == params["meal"]))
    limit = Enum.find_value(@limits, fn {n, _} -> if "#{n}" == params["limit"], do: {:ok, n} end)
    food = if params["food"] in [nil, ""], do: nil, else: params["food"]

    look(s, key: slot, limit: if(limit, do: elem(limit, 1), else: cook.limit), food: food)
  end

  defp act("cook-next", _, s, %{cook: %{offer: {:ok, offer, _, _}} = cook}) do
    s
    |> assign(cook: %{cook | seen: MapSet.put(cook.seen, offer.recipe["id"])})
    |> look()
  end

  defp act(
         "cook-put",
         _,
         s,
         %{cook: %{offer: {:ok, offer, draft, version}, key: {date, slot}}} = a
       ) do
    if version == a.doc.version do
      Board.save(s, draft,
        message: "#{offer.recipe["name"]}: #{meal_name({date, slot}, a.today)}.",
        undo: true,
        assign: [sheet: nil, cook: nil]
      )
    else
      s |> look() |> put_flash(:error, "Le scorte sono cambiate: ti cerco un altro piatto.")
    end
  end

  defp act(event, params, s, a), do: ProductParts.act(event, params, s, a) || s

  # The meals a dish can still take, the nearest first.
  defp open_meals(a) do
    for i <- 0..2,
        date = Date.add(a.today, i),
        slot <- ~w(lunch dinner),
        key = {Date.day_of_week(date) - 1, slot},
        week = Kitchen.week_id(date),
        meal = Kitchen.meals(a.body, week)[Kitchen.key(key)],
        !(meal["done"] || meal["pin"] || meal["ready"]),
        not Times.closed?(Kitchen.meal_mode(a.body, week, key)),
        i > 0 or slot == "dinner" or hour() < 16 do
      {date, slot}
    end
    |> Enum.take(3)
  end

  defp hour, do: to_rome(DateTime.utc_now()).hour

  defp look(s, changes \\ []) do
    cook = Map.merge(s.assigns.cook, Map.new(changes))
    a = s.assigns
    cook = if changes == [], do: cook, else: %{cook | seen: MapSet.new()}

    case cook.key do
      nil ->
        assign(s, cook: %{cook | offer: {:error, :meals}})

      {date, slot} ->
        request = %{
          key: {Date.day_of_week(date) - 1, slot},
          mode: "any",
          skip: MapSet.to_list(cook.seen),
          food: cook.food,
          max_total: cook.limit
        }

        %{body: body, foods: foods, recipes: recipes, today: today, doc: %{version: version}} = a

        s
        |> assign(cook: %{cook | offer: nil})
        |> start_async(:cook, fn ->
          case Kitchen.stock_meal(body, Kitchen.week_id(date), foods, recipes, request, today) do
            {:ok, offer, draft} -> {:ok, offer, draft, version}
            error -> error
          end
        end)
    end
  end

  @impl true
  def handle_async(:cook, {:ok, offer}, %{assigns: %{cook: %{} = cook}} = s),
    do: {:noreply, assign(s, cook: %{cook | offer: offer})}

  def handle_async(:cook, {:exit, _}, %{assigns: %{cook: %{} = cook}} = s),
    do: {:noreply, assign(s, cook: %{cook | offer: {:error, :unavailable}})}

  def handle_async(_, _, s), do: {:noreply, s}

  # ------------------------------------------------------------------ view

  defp limits, do: @limits
  defp slot_id({date, slot}), do: "#{date}-#{slot}"

  defp meal_name({date, slot}, today) do
    case {Date.diff(date, today), slot} do
      {0, slot} -> "#{String.downcase(slotname(slot))} di oggi"
      {1, slot} -> "#{String.downcase(slotname(slot))} di domani"
      {_, slot} -> "#{String.downcase(slotname(slot))} di #{String.downcase(dayname(date))}"
    end
  end

  defp groups(rows),
    do: rows |> Enum.chunk_by(& &1.info.band) |> Enum.map(&{hd(&1).info.band, &1})

  defp filtered(rows, query) do
    case Finder.words(query) do
      [] -> rows
      words -> Enum.filter(rows, &Finder.fits?(&1.food, words))
    end
  end

  defp to_add(%{query: query}) when byte_size(query) < 2, do: []

  defp to_add(a) do
    home = MapSet.new(a.rows, & &1.id)

    a.foods
    |> Finder.search(a.query, preferred: a.body["stores"]["preferred"], limit: 40)
    |> Enum.reject(&(&1["id"] in home))
    |> Enum.take(8)
  end

  # What the offer can be asked to use up: the pieces of a plate, not the spices.
  defp cookable(rows), do: Enum.filter(rows, &(&1.info.band in ~w(P V B U)))

  defp offer_totals(a, offer), do: Planner.totals(a.foods, offer.items)

  defp why_not(:empty), do: "In casa non risulta niente. Segna prima quello che hai."
  defp why_not(:meals), do: "I prossimi pasti sono già fissati o pronti. Sbloccane uno da «Oggi»."

  defp why_not(_),
    do:
      "Con queste cose non esce un altro piatto. Prova con più tempo o senza il prodotto da finire."
end
