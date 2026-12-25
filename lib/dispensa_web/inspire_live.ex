defmodule DispensaWeb.InspireLive do
  @moduledoc """
  Vote the products quickly, one card at a time: right for the ones that appeal,
  left for the others, up for the best. The buttons and the arrow keys do the
  same. A vote is the ordinary one of the product sheet.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display
  import DispensaWeb.Parts
  import DispensaWeb.ProductParts, only: [product_sheet: 1, place: 1, pages: 1]

  alias Dispensa.{Bands, Deck, Kitchen, Plates}
  alias DispensaWeb.{Board, ProductParts}

  # "Mai" also empties the meals that use the product: too much for a swipe.
  @votes %{"left" => 2, "right" => 4, "up" => 5}

  @impl true
  def mount(_params, _session, socket),
    do: {:ok, Board.open(socket, page_title: "Ti ispira?", queue: [], product: nil)}

  @impl true
  def load(%{assigns: a} = socket) do
    assign(socket,
      queue: Deck.fill(a.queue, a.body, a.foods, a.today),
      voted: Enum.count(a.body["ratings"], fn {id, _} -> is_map_key(a.foods, id) end)
    )
  end

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  # Only the card on top can be voted: a repeated tap never reaches the next one.
  defp act("swipe", %{"id" => id, "dir" => dir}, s, %{queue: [id | _]} = a)
       when is_map_key(@votes, dir) do
    body = Kitchen.rating(a.body, "ratings", id, @votes[dir], a.recipes, a.today)
    Board.save(s, body, undo: true)
  end

  defp act("swipe", %{"id" => id, "dir" => "skip"}, s, %{queue: [id | _]} = a),
    do: Board.save(s, Deck.skip(a.body, id, a.today), undo: true)

  defp act("swipe", _, s, _), do: s

  # The card taken back returns on top, voted here or from its sheet.
  defp act("back", _, s, %{undo: %{body: body, version: version}, doc: %{version: version}} = a) do
    s |> assign(queue: Enum.uniq(decided(a.body) -- decided(body)) ++ a.queue) |> Board.save(body)
  end

  defp act("back", _, s, _), do: s

  defp act(event, params, s, a), do: ProductParts.act(event, params, s, a) || s

  defp decided(body), do: Map.keys(body["ratings"]) ++ Map.keys(body["skipped"] || %{})

  @impl true
  def handle_info(_, s), do: {:noreply, s}

  # ------------------------------------------------------------------ view

  defp facts(a, food) do
    info = Bands.info(food)
    quantity = a.body["stock"][food["id"]] || 0

    [
      "#{n(food["kcal"])} kcal e #{n(food["protein"])} g di proteine ogni 100 #{food["unit"]}",
      doubt(food),
      ready_in(Plates.minutes(food, info)),
      if(quantity > 0, do: "In casa: #{stock_text(quantity, food)}")
    ]
    |> Enum.filter(& &1)
  end

  # Whoever votes may never open the sheet, so the card says it as well.
  defp doubt(%{"unit_inferred" => true}), do: "Unità da verificare sulla confezione"
  defp doubt(%{"estimated" => true}), do: "Valori stimati o da verificare sulla confezione"
  defp doubt(_), do: nil

  defp ready_in(minutes) when minutes <= 3, do: "Pronto subito"
  defp ready_in(minutes), do: "Circa #{minutes} minuti"

  defp kind(food),
    do: food |> Bands.info() |> Map.get(:family) |> to_string() |> String.capitalize()
end
