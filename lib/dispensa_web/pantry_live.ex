defmodule DispensaWeb.PantryLive do
  @moduledoc """
  What is at home, counted in packs. From here the question of every evening,
  what can I cook with this, leads to the dishes for the next meal.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display
  import DispensaWeb.Parts
  import DispensaWeb.ProductParts, only: [product_sheet: 1, stepper: 1]
  alias Dispensa.{Bands, Cookbook, Finder, Kitchen, Offers, Packs}
  alias DispensaWeb.{Board, ProductParts, TodayLive}

  @first_products 8

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     Board.open(socket,
       page_title: "In casa",
       query: "",
       filter: nil,
       product_limit: @first_products,
       product: nil
     )}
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
    soon = Board.soon(a)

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

    # What is still good at the meal for which a dish is chosen from here.
    {date, _} = TodayLive.next_main(a)
    soon_rows = Enum.filter(rows, & &1.soon)
    bands = MapSet.new(rows, & &1.info.band)

    filter =
      cond do
        a.filter == "soon" and soon_rows != [] -> "soon"
        is_binary(a.filter) and a.filter in bands -> a.filter
        true -> nil
      end

    assign(socket,
      rows: rows,
      soon: soon_rows,
      filter: filter,
      usable: Offers.counted(a.body, a.foods, date, a.today)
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

  # The last gram of a pack is not something at home.
  defp some?(food, quantity) do
    size = Packs.piece(food) || food["pack"]
    quantity > if(is_number(size), do: size * 0.025, else: 0)
  end

  defp note(food, quantity, uses) do
    size = Packs.piece(food) || food["pack"]

    [
      if(food["brand"] not in [nil, "", "Generico"], do: food["brand"]),
      if(is_number(size) || food["weight_basis"], do: stock_weight(quantity, food)),
      if(uses > 0, do: "in #{uses} #{if uses == 1, do: "piatto", else: "piatti"}")
    ]
    |> Enum.filter(& &1)
    |> Enum.join(", ")
  end

  # ----------------------------------------------------------------- events

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  defp act("find", %{"query" => query}, s, _),
    do: assign(s, query: String.slice(query, 0, 60), product_limit: @first_products)

  defp act("more-products", _, s, a), do: assign(s, product_limit: a.product_limit + 30)
  defp act("clear", _, s, _), do: assign(s, query: "")

  defp act("filter", %{"band" => ""}, s, _), do: assign(s, filter: nil)

  defp act("filter", %{"band" => band}, s, a) when band in ~w(soon P V B T U C D),
    do: assign(s, filter: if(a.filter == band, do: nil, else: band))

  defp act("add", %{"id" => id} = params, s, a) do
    with %{} = food <- a.foods[id], quantity when is_number(quantity) <- food["pack"] do
      Board.save(s, Map.update!(a.body, "stock", &Kitchen.add(&1, %{id => quantity})),
        message: "#{ProductParts.name(food)}: #{stock_text(quantity, food)} in casa.",
        undo: true,
        assign: [query: ""]
      )
    else
      _ -> ProductParts.act("product", params, s, a)
    end
  end

  defp act(event, params, s, a), do: ProductParts.act(event, params, s, a) || s

  # ------------------------------------------------------------------ view

  defp groups(rows),
    do: rows |> Enum.chunk_by(& &1.info.band) |> Enum.map(&{hd(&1).info.band, &1})

  defp filtered(rows, query) do
    case Finder.words(query) do
      [] -> rows
      words -> Enum.filter(rows, &Finder.fits?(&1.food, words))
    end
  end

  defp by_filter(rows, nil), do: rows
  defp by_filter(rows, "soon"), do: Enum.filter(rows, & &1.soon)
  defp by_filter(rows, band), do: Enum.filter(rows, &(&1.info.band == band))

  defp band_counts(rows) do
    rows
    |> Enum.frequencies_by(& &1.info.band)
    |> Enum.sort_by(fn {band, _} -> Bands.order(band) end)
  end

  defp to_add(%{query: query}) when byte_size(query) < 2, do: []

  defp to_add(a) do
    home = MapSet.new(a.rows, & &1.id)

    a.foods
    |> Finder.search(a.query, preferred: a.body["stores"]["preferred"], limit: map_size(a.foods))
    |> Enum.reject(&(&1["id"] in home))
  end

  # A dish can start from it: the pieces of a plate, not the spices, and nothing
  # that expired or that the person never wants to be offered.
  defp cookable?(a, id) do
    (a.usable[id] || 0) > 0 and a.body["ratings"][id] != 1 and
      Bands.info(a.foods[id]).band in ~w(P V B U)
  end
end
