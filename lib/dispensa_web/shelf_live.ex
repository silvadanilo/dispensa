defmodule DispensaWeb.ShelfLive do
  @moduledoc """
  «Lo compro?»: read a barcode in front of the shelf and decide. The code and
  the shop are in the address, so the answer survives a locked phone. A code
  that is not in the catalogue is looked up on Open Food Facts, which receives
  the code alone. Looking never changes the kitchen: only «Lo prendo» does.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display
  import DispensaWeb.Parts
  import DispensaWeb.ProductParts, only: [product_sheet: 1, values: 1, place: 1]

  alias Dispensa.{Barcode, Happened, LookupWorker, Product, Shelf, Stores}
  alias DispensaWeb.{Board, ProductParts}

  @remembered 6

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     Board.open(socket,
       page_title: "Lo compro?",
       shop: nil,
       code: nil,
       # A card of Open Food Facts for a code outside the catalogue.
       draft: nil,
       lookup: nil,
       problem: nil,
       seen: [],
       product: nil
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    a = socket.assigns
    preferred = a.body["stores"]["preferred"]
    shop = params["negozio"]

    shop =
      cond do
        shop in Stores.retailers() -> shop
        match?([_], preferred) -> hd(preferred)
        true -> nil
      end

    code = Barcode.normalize(params["codice"])
    socket = assign(socket, shop: shop, sheet: nil, seen: here(a, shop))

    if code == a.code do
      {:noreply, socket |> Board.reload() |> remember()}
    else
      {:noreply,
       socket |> forget() |> assign(code: code) |> Board.reload() |> remember() |> look_up()}
    end
  end

  # What was scanned before saying the shop was scanned in this one.
  defp here(%{shop: nil, seen: seen}, shop), do: for({id, at} <- seen, do: {id, at || shop})
  defp here(%{seen: seen}, _), do: seen

  # A product keeps the shop where it was scanned: looking at it again from the
  # list, or changing shop, does not put it on another shelf.
  defp remember(%{assigns: %{found: %{food: %{"id" => id}}} = a} = socket) do
    entry = List.keyfind(a.seen, id, 0, {id, a.shop})
    assign(socket, seen: Enum.take([entry | List.keydelete(a.seen, id, 0)], @remembered))
  end

  defp remember(socket), do: socket

  # An answer that arrives late belongs to another code.
  defp forget(%{assigns: %{lookup: topic}} = socket) do
    if topic, do: Phoenix.PubSub.unsubscribe(Dispensa.PubSub, topic)
    assign(socket, lookup: nil, draft: nil, problem: nil)
  end

  # ------------------------------------------------------------------ load

  @impl true
  def load(%{assigns: a} = socket) do
    food = a.code && (Happened.by_code(a.foods, a.code) || a.draft)
    id = food && food["id"]
    before = for {other, at} <- a.seen, other != id, is_map_key(a.foods, other), do: {other, at}
    # Only what was seen in this shop is on its shelves.
    near = for {other, at} <- before, is_nil(a.shop) or at == a.shop, do: other
    row = id && Enum.find(Board.basket(a).rows, &(&1.id == id))

    assign(socket,
      found: food && Shelf.judge(food, %{body: a.body, foods: a.foods}, a.shop, near),
      before: Enum.map(before, &elem(&1, 0)),
      row: row,
      taken: id != nil and taken?(a.body, id)
    )
  end

  defp taken?(body, id) do
    is_map_key(body["cart"] || %{}, id) or
      Enum.any?(body["list"] || [], &(&1["food"] == id and &1["done"] == true))
  end

  defp look_up(%{assigns: %{found: nil, code: code}} = socket) when is_binary(code) do
    if connected?(socket) do
      topic = Product.uid()
      Phoenix.PubSub.subscribe(Dispensa.PubSub, topic)

      case Oban.insert(LookupWorker.new(%{"code" => code, "topic" => topic})) do
        {:ok, _} ->
          Process.send_after(self(), {:preview, topic, {:error, :late}}, 15_000)
          assign(socket, lookup: topic)

        _ ->
          Phoenix.PubSub.unsubscribe(Dispensa.PubSub, topic)
          assign(socket, problem: "La ricerca non è disponibile ora.")
      end
    else
      socket
    end
  end

  defp look_up(socket), do: socket

  # ----------------------------------------------------------------- events

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  defp act("code", %{"code" => raw}, s, a) do
    case Barcode.normalize(raw) do
      nil ->
        put_flash(s, :error, "Controlla le cifre del codice a barre.")

      code ->
        # Scanned again: it is on the shelf of the shop chosen now.
        food = Happened.by_code(a.foods, code)
        seen = if food, do: List.keydelete(a.seen, food["id"], 0), else: a.seen
        s |> assign(seen: seen) |> push_patch(to: path(a, code: code))
    end
  end

  defp act("shop", %{"name" => name}, s, a) do
    shop = if name != a.shop and name in Stores.retailers(), do: name
    push_patch(s, to: path(a, shop: shop), replace: true)
  end

  # Into the trolley of the shopping list: «Spesa fatta» takes it home.
  defp act("take", _, s, %{taken: false, found: %{food: %{"id" => id} = food}} = a) do
    # The same product written under «Altro» is this purchase, not a second one.
    list = Enum.reject(a.body["list"] || [], &(&1["food"] == id))

    body =
      if quantity = (a.row && a.row.buy) || food["pack"] do
        a.body
        |> Map.put("cart", Map.put(a.body["cart"] || %{}, id, quantity))
        |> Map.put("list", list)
      else
        # Without a weight the list asks for it at the end.
        item = %{
          "id" => Product.uid(),
          "name" => ProductParts.name(food),
          "food" => id,
          "done" => true
        }

        Map.put(a.body, "list", list ++ [item])
      end

    Board.save(s, body,
      message: "#{ProductParts.name(food)}: nel carrello. Lo metti in casa con «Spesa fatta».",
      undo: true
    )
  end

  defp act("take", _, s, _), do: s
  defp act(event, params, s, a), do: ProductParts.act(event, params, s, a) || s

  @impl true
  def handle_info({:preview, topic, result}, %{assigns: %{lookup: topic}} = s)
      when is_binary(topic) do
    s = forget(s)

    s =
      case result do
        {:ok, draft} -> s |> assign(draft: draft) |> Board.reload()
        {:error, :late} -> assign(s, problem: "Open Food Facts non risponde.")
        {:error, message} -> assign(s, problem: message)
        # The code entered the shared catalogue while it was being looked up.
        _ -> s |> Board.reload() |> remember()
      end

    {:noreply, s}
  end

  def handle_info(_, s), do: {:noreply, s}

  # ------------------------------------------------------------------ view

  defp path(a, changes) do
    values = Map.merge(%{shop: a.shop, code: a.code}, Map.new(changes))

    query =
      for {key, name} <- [shop: "negozio", code: "codice"], value = values[key], do: {name, value}

    if query == [], do: "/compro", else: "/compro?" <> URI.encode_query(query)
  end

  defp shops(a) do
    preferred = a.body["stores"]["preferred"]
    if a.shop && a.shop not in preferred, do: preferred ++ [a.shop], else: preferred
  end

  defp title(%{"name" => name}) when name not in [nil, ""], do: name
  defp title(_), do: "Prodotto senza nome"

  # Green to take it, yellow to think about it, red to put it back.
  defp colour(answer) when answer in ~w(animal avoid never)a, do: "P"
  defp colour(answer) when answer in ~w(check better low measured)a, do: "B"
  defp colour(_), do: "V"

  defp headline(%{answer: answer} = found) do
    case answer do
      :animal -> "No, non sembra vegano"
      :avoid -> "No, contiene #{Enum.join(elem(found.avoid, 1), " e ")}"
      :never -> "No, l’hai votato «Mai»"
      :check -> "Controlla gli ingredienti"
      :liked -> "Sì, ti piace"
      :better -> "Va bene, ma c’è di meglio"
      :high -> "Sì, è fra i migliori del suo tipo"
      :middle -> "Sì, vale come gli altri del suo tipo"
      :low -> "Si può, ma altri sono più adatti a te"
      :measured -> "Sì, con misura"
      :suits -> "Sì, è adatto al tuo piano"
      :alone -> "Sì, è vegano"
    end
  end

  defp vegan_word(:yes), do: "Vegano"
  defp vegan_word(:no), do: "Non sembra vegano"
  defp vegan_word(:check), do: "Vegano? Da controllare"

  defp portion(%{points: %{portion: nil}, food: food}), do: "100 #{food["unit"] || "g"}"

  defp portion(%{points: %{portion: portion}, food: food}),
    do: "Una porzione da #{fmt(portion)} #{food["unit"]}"

  # What it takes of the agreed day, in one sentence.
  defp of_the_day(%{points: %{shares: shares}} = found) do
    parts =
      for {key, name} <- [{"kcal", "delle calorie"}, {"protein", "delle proteine"}],
          share = shares[key],
          do: "#{percent(share)} #{name}"

    if parts != [] do
      verb = if found.points.portion, do: "copre", else: "coprono"
      "#{portion(found)} #{verb} #{Enum.join(parts, " e ")} della tua giornata."
    end
  end

  defp note({_, :protein, {has, needs}}),
    do: "#{d(has)} g di proteine ogni 100 kcal: il tuo piano ne chiede in media #{d(needs)}."

  defp note({_, :fiber, share}), do: "Tante fibre: #{percent(share)} di quelle della giornata."
  defp note({_, :salt, share}), do: "Molto sale: #{percent(share)} del riferimento di un giorno."
  defp note({_, :kcal, share}), do: "Molte calorie: #{percent(share)} della giornata."

  defp missing(keys) do
    names = %{"kcal" => "calorie", "protein" => "proteine", "fiber" => "fibre", "salt" => "sale"}
    "Mancano i dati su #{Enum.map_join(keys, ", ", &names[&1])}."
  end

  defp standing(%{place: nil}), do: nil

  defp standing(%{place: %{level: level, count: count}} = found) do
    kind = if found.kind, do: " («#{found.kind}»)"

    position =
      case level do
        :high -> "È fra i più adatti al tuo piano"
        :middle -> "È nella media"
        :low -> "Molti altri sono più adatti al tuo piano"
      end

    "#{position}, su #{count} prodotti dello stesso tipo#{kind} nel catalogo."
  end

  defp gain({"protein", n}), do: "#{d(n)} g di proteine in più"
  defp gain({"fiber", n}), do: "#{d(n)} g di fibre in più"
  defp gain({"salt", n}), do: "#{d(n)} g di sale in meno"
  defp gain({"kcal", n}), do: "#{round(n)} kcal in meno"

  defp gains(%{reasons: []}, _), do: "Più proteine a parità di calorie"

  defp gains(%{reasons: reasons}, unit),
    do: "Per 100 #{unit}: " <> Enum.map_join(reasons, ", ", &gain/1)

  defp origin(option, shop) do
    [
      # In the chosen shop the brand is enough, otherwise it says where to go.
      if(shop || option.seen, do: option.food["brand"], else: place(option.food)),
      if(option.seen, do: "guardato poco fa"),
      if(option.home, do: "in casa")
    ]
    |> Enum.reject(&(&1 in [nil, "", "Generico"]))
    |> Enum.join(", ")
  end

  # An empty list must not sound like «this is the best one».
  defp nothing_better(%{answer: answer}, _) when answer in ~w(animal avoid)a, do: nil

  defp nothing_better(%{place: nil, known: 0}, _),
    do: "Non conosco abbastanza prodotti simili per un confronto."

  defp nothing_better(_, nil),
    do: "Scegli il negozio in cui sei: cerco se lì ce n’è uno migliore."

  defp nothing_better(%{known: 0}, shop) do
    "Non so quali altri prodotti di questo tipo venda #{shop}: potrebbe essercene uno migliore. " <>
      "Inquadra quelli che vedi sullo scaffale e li confronto."
  end

  defp nothing_better(%{known: known}, shop) do
    others = if known == 1, do: "L’altro prodotto simile", else: "I #{known} prodotti simili"
    verb = if known == 1, do: "non è migliore", else: "non sono migliori"

    "#{others} che so in vendita da #{shop} #{verb}. Di molti prodotti non conosco il negozio: " <>
      "se ne vedi un altro, inquadralo."
  end

  # L’8%, l’11%, l’80%: read aloud they begin with a vowel.
  defp percent(share) do
    n = round(share)
    if n in [1, 8, 11] or n in 80..89, do: "l’#{n}%", else: "il #{n}%"
  end
end
