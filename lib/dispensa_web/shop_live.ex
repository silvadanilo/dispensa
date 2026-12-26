defmodule DispensaWeb.ShopLive do
  @moduledoc """
  What to buy for the next days: whole packs, minus what is at home. The ticks
  are saved, so the list survives a locked phone and is shared by the devices
  of the same kitchen. Nothing enters the pantry before «Spesa fatta».
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display
  import DispensaWeb.Parts
  alias Dispensa.{Alternatives, Bands, Cookbook, Costs, Finder, Kitchen, Offers, Packs}
  alias Dispensa.{Product, Stock, Swaps}
  alias DispensaWeb.{Board, ProductParts, ShopExtras, TodayLive}

  @first_products 5
  @longest 21

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     Board.open(socket,
       page_title: "Spesa",
       days: nil,
       shop: nil,
       product: nil,
       options: nil,
       swap: nil,
       unlocks: [],
       stored: nil,
       query: "",
       product_limit: @first_products
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    a = socket.assigns
    days = days(params["giorni"])
    dates = for i <- 0..(days - 1), do: Date.add(a.today, i)

    {:noreply,
     socket
     |> assign(days: days, shop: nil, sheet: nil, stored: nil, swap: nil)
     |> Board.prepare(dates)
     |> Board.reload()
     |> suggest()}
  end

  defp days(raw) when is_binary(raw) do
    case Integer.parse(raw) do
      {n, ""} when n in 1..@longest -> n
      _ -> 7
    end
  end

  defp days(_), do: 7

  # ------------------------------------------------------------------ load

  @impl true
  def load(%{assigns: %{days: nil}} = socket), do: socket

  def load(socket) do
    a = socket.assigns
    basket = Board.basket(a, a.days)
    cart = a.body["cart"] || %{}

    rows =
      for row <- basket.rows do
        Map.merge(row, %{
          info: Bands.info(row.food),
          ticked: is_map_key(cart, row.id),
          take: cart[row.id] || row.buy
        })
      end

    listed = MapSet.new(rows, & &1.id)

    # Ticked before the menu changed: it is in the trolley anyway.
    loose =
      for {id, qty} <- cart, id not in listed, food = a.foods[id] do
        %{
          id: id,
          food: food,
          info: Bands.info(food),
          shop: Dispensa.Stores.shop(food, a.body["stores"]["preferred"]),
          need: 0,
          packs: Stock.packs(qty, food["pack"]),
          buy: qty,
          ticked: true,
          take: qty
        }
      end

    rows = rows ++ loose
    list = a.body["list"] || []
    shops = rows |> Enum.map(& &1.shop) |> Enum.frequencies()
    shop = if is_map_key(shops, a.shop), do: a.shop
    monday = Date.beginning_of_week(a.today)
    week = Kitchen.week_id(a.today)
    hints = Board.hints(a, week)
    day = Date.day_of_week(a.today) - 1

    visible = if(shop, do: Enum.filter(rows, &(&1.shop == shop)), else: rows)
    {cart_rows, todo_rows} = Enum.split_with(visible, & &1.ticked)
    {done_list, todo_list} = Enum.split_with(list, &(&1["done"] == true))
    product = Enum.find(rows, &(a.product && &1.id == a.product.id))

    assign(socket,
      rows: rows,
      # Undo restores the previous trolley and must also reopen the list.
      stored: if(a.stored && a.stored.version == a.doc.version, do: a.stored),
      groups: groups(todo_rows),
      cart_rows: Enum.sort_by(cart_rows, &{Bands.order(&1.info.band), label(&1.food, &1.info)}),
      shops: Enum.sort_by(shops, fn {name, count} -> {name in ["Base", "Altro"], -count} end),
      shop: shop,
      list: list,
      todo_list: todo_list,
      done_list: done_list,
      covered: covered(a, basket),
      unlocks: unlocks(a, rows),
      until: basket.to,
      ticked: Enum.count(rows, & &1.ticked) + Enum.count(list, & &1["done"]),
      count: length(rows) + length(list),
      packs: Board.purchases(rows),
      cost: Costs.summary(a.body, a.foods, a.recipes, monday, day, "week", basket.rows, hints),
      waiting: MapSet.size(a.planning) > 0,
      product: product,
      sheet: if(a.sheet == "product" and is_nil(product), do: nil, else: a.sheet)
    )
  end

  # What the list buys counts as at home: it will be there for these dishes.
  defp unlocks(a, rows) do
    if Cookbook.all() == [] do
      []
    else
      stock = Offers.counted(a.body, a.foods, a.today, a.today)
      stock = Enum.reduce(rows, stock, &Map.put(&2, &1.id, 100_000))
      Cookbook.unlocks(a.body, a.foods, stock, a.today)
    end
  end

  # What was offered followed the votes and the shops of before.
  @impl true
  def start_over(socket) do
    socket
    |> cancel_async(:suggestion)
    |> assign(sheet: nil, product: nil, options: nil, swap: nil)
    |> suggest()
  end

  defp shelf_path(shop) do
    if shop in Dispensa.Stores.retailers(),
      do: "/compro?" <> URI.encode_query(negozio: shop),
      else: "/compro"
  end

  defp groups(rows) do
    rows
    |> Enum.group_by(& &1.info.band)
    |> Enum.sort_by(fn {band, _} -> Bands.order(band) end)
    |> Enum.map(fn {band, rows} ->
      {band, Enum.sort_by(rows, &{&1.shop, label(&1.food, &1.info)})}
    end)
  end

  # What the menus take for granted. Open packs come first: they are the ones
  # that finish without anybody noticing.
  defp covered(a, basket) do
    for {id, use} <- basket.covered, food = a.foods[id] do
      quantity = a.body["stock"][id]
      size = Packs.piece(food) || food["pack"]
      open = is_number(size) and quantity < size

      %{
        id: id,
        food: food,
        info: Bands.info(food),
        quantity: quantity,
        used: use.used,
        open: open
      }
    end
    |> Enum.sort_by(&{not &1.open, Bands.order(&1.info.band), &1.id})
  end

  defp kitchen(a) do
    needed = for row <- a.rows, into: MapSet.new(), do: row.id
    %{body: a.body, foods: a.foods, basket: needed}
  end

  # Once a week, one reasoned change: first a product better than a usual one,
  # else a swap in the coming dishes. The search looks at the whole catalogue,
  # so it happens beside the page.
  defp suggest(socket) do
    a = socket.assigns

    if connected?(socket) and is_nil(decided(a)) and not a.waiting do
      kitchen = kitchen(a)
      ids = for row <- a.rows, not row.ticked, do: row.id
      %{recipes: recipes, today: today, days: days, rows: rows} = a

      start_async(socket, :suggestion, fn ->
        Alternatives.weekly(kitchen, recipes, today, days, rows) ||
          swap_suggestion(kitchen, recipes, today, days, ids)
      end)
    else
      socket
    end
  end

  defp swap_suggestion(kitchen, recipes, today, days, ids) do
    swap = Swaps.suggestion(kitchen, recipes, today, days, ids)
    if swap && not Alternatives.offered?(kitchen.body, swap.new, today), do: swap
  end

  defp decided(a), do: (a.body["swaps"] || %{})[Kitchen.week_id(a.today)]

  # The card stays aside once answered, and comes back with «Annulla».
  defp offer(%{swap: nil}), do: nil

  defp offer(a) do
    cond do
      decided(a) -> nil
      a.swap.kind in [:better, :change] -> a.swap
      row(a, a.swap.old) -> a.swap
      true -> nil
    end
  end

  @impl true
  def handle_async(:suggestion, {:ok, swap}, s), do: {:noreply, assign(s, swap: swap)}
  def handle_async(:suggestion, _, s), do: {:noreply, s}

  def handle_async({:options, id}, result, s) do
    if s.assigns.product && s.assigns.product.id == id do
      options = if match?({:ok, _}, result), do: elem(result, 1), else: []
      {:noreply, assign(s, options: options)}
    else
      {:noreply, s}
    end
  end

  # ----------------------------------------------------------------- events

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  defp act("shop", %{"name" => name}, s, a),
    do: s |> assign(shop: if(a.shop == name, do: nil, else: name)) |> Board.reload()

  defp act("tick", %{"id" => id}, s, a) do
    case row(a, id) do
      nil -> s
      %{ticked: true} -> cart(s, a, &Map.delete(&1, id))
      row -> cart(s, a, &Map.put(&1, id, row.buy))
    end
  end

  defp act("product", %{"id" => id}, s, a) do
    case row(a, id) do
      nil ->
        s

      row ->
        kitchen = kitchen(a)
        %{recipes: recipes, today: today, days: days} = a

        s
        |> assign(product: row, options: nil, sheet: "product")
        |> start_async({:options, id}, fn ->
          Swaps.options(kitchen, recipes, today, days, id)
        end)
    end
  end

  defp act("take", %{"dir" => dir}, s, %{product: %{} = row} = a) do
    size = if is_number(row.food["pack"]), do: row.food["pack"], else: 50
    next = if dir == "up", do: row.take + size, else: max(row.take - size, 0)

    cart(s, a, fn cart ->
      if next <= 0, do: Map.delete(cart, row.id), else: Map.put(cart, row.id, next)
    end)
  end

  defp act("have", _, s, %{product: %{} = row} = a) do
    body =
      a.body
      |> Map.update!("stock", &Kitchen.add(&1, %{row.id => row.take}))
      |> update_cart(&Map.delete(&1, row.id))

    Board.save(s, body,
      message: "#{label(row.food, row.info)}: segnato in casa.",
      undo: true,
      assign: [sheet: nil]
    )
  end

  defp act("home-stock", %{"id" => id, "step" => dir}, s, a) when dir in ~w(up down) do
    ProductParts.act("stock", %{"id" => id, "dir" => dir}, s, a)
  end

  defp act("replace", %{"id" => new}, s, %{product: %{id: old}} = a) do
    if Enum.any?(a.options || [], &(&1.id == new)),
      do: replace(s, a, old, new, sheet: nil),
      else: s
  end

  defp act("swap", %{"answer" => answer}, s, %{swap: %{}} = a) when answer in ~w(yes no) do
    cond do
      is_nil(offer(a)) -> s
      answer == "no" -> Board.save(s, decide(a, "no").body, undo: true, message: "Va bene.")
      true -> try_offer(s, decide(a, "yes"), a.swap)
    end
  end

  defp act("gone", %{"id" => id}, s, a) do
    if food = a.foods[id] do
      Board.save(s, put_in(a.body, ["stock", id], 0),
        message: "#{label(food, Bands.info(food))} è finito: lo trovi in lista.",
        undo: true
      )
    else
      s
    end
  end

  defp act("find", %{"name" => query}, s, _),
    do: assign(s, query: String.slice(query, 0, 60), product_limit: @first_products)

  defp act("more-products", _, s, a), do: assign(s, product_limit: a.product_limit + 30)

  defp act("list-add", %{"id" => id}, s, a) do
    if food = a.foods[id],
      do: add_to_list(s, a, %{"name" => label(food, Bands.info(food)), "food" => id}),
      else: s
  end

  defp act("list-add", %{"name" => name}, s, a) do
    name = name |> String.trim() |> String.slice(0, 60)
    if name == "", do: s, else: add_to_list(s, a, %{"name" => name})
  end

  defp act("list-tick", %{"id" => id}, s, a) do
    list =
      for item <- a.list,
          do: if(item["id"] == id, do: Map.put(item, "done", item["done"] != true), else: item)

    Board.save(s, Map.put(a.body, "list", list))
  end

  defp act("list-remove", %{"id" => id}, s, a),
    do: Board.save(s, Map.put(a.body, "list", Enum.reject(a.list, &(&1["id"] == id))), undo: true)

  defp act("finish", _, s, %{stored: %{}}), do: s

  defp act("finish", params, s, a) do
    cart = a.body["cart"] || %{}

    # Everything on the list, or only what was ticked.
    all = params["all"] == "yes"
    bought = if all, do: Map.merge(Map.new(a.rows, &{&1.id, &1.buy}), cart), else: cart
    bought = Map.filter(bought, fn {id, _} -> a.foods[id] end)
    done = Enum.filter(a.list, &(all or &1["done"]))

    # «Altro» has no recipe quantity. Confirm the useful weight before
    # moving any part of the trolley, including in the buy-all flow.
    extras = for %{"food" => id} <- done, food = a.foods[id], into: %{}, do: {id, food}
    loose = Map.reject(extras, fn {_, food} -> is_number(food["pack"]) end)
    weights = if is_map(params["qty"]), do: params["qty"], else: %{}

    products =
      Map.new(extras, fn {id, food} ->
        {id, food["pack"] || Product.number(weights[id], 0.01, 100_000)}
      end)

    cond do
      Enum.any?(products, fn {_, qty} -> is_nil(qty) end) ->
        assign(s, sheet: "weigh", weigh: loose, all: all, invalid: is_map(params["qty"]))

      bought == %{} and done == [] ->
        s

      true ->
        body =
          a.body
          |> Map.update!("stock", &(&1 |> Kitchen.add(bought) |> Kitchen.add(products)))
          |> Map.delete("cart")
          |> Map.put("list", a.list -- done)

        s = Board.save(s, body, message: "Tutto in casa.", undo: true, assign: [sheet: nil])

        if Board.saved?(s) do
          count = map_size(Map.merge(bought, products))
          assign(s, stored: %{count: count, version: s.assigns.doc.version})
        else
          s
        end
    end
  end

  defp act("budget", %{"amount" => amount}, s, a) do
    case Costs.set_budget(a.body, amount) do
      {:ok, body} -> Board.save(s, body, message: "Budget aggiornato.")
      :error -> put_flash(s, :error, "Scrivi un importo in euro, per esempio 70.")
    end
  end

  defp act("continue", _, s, _), do: assign(s, stored: nil)
  defp act("sheet", %{"name" => "all"}, s, _), do: assign(s, sheet: "all")
  defp act(_, _, s, _), do: s

  # In the coming dishes when the new product fits them all, else on the list.
  defp try_offer(s, a, %{kind: kind, swap: false, new: new}) when kind in [:better, :change] do
    wanted? =
      not Enum.any?(a.list, &(&1["food"] == new)) and is_nil(row(a, new)) and
        not is_map_key(a.body["cart"] || %{}, new)

    name = label(a.foods[new], Bands.info(a.foods[new]))

    if wanted?,
      do: add_to_list(s, a, %{"name" => name, "food" => new}, "#{name} è in lista."),
      else: Board.save(s, a.body, undo: true, message: "#{name} è già in lista.")
  end

  defp try_offer(s, a, %{old: old, new: new}), do: replace(s, a, old, new, [])

  defp row(a, id), do: Enum.find(a.rows, &(&1.id == id))
  defp cart(s, a, change), do: Board.save(s, update_cart(a.body, change))
  defp update_cart(body, change), do: Map.put(body, "cart", change.(body["cart"] || %{}))

  defp add_to_list(s, a, item, message \\ nil) do
    if length(a.list) >= 60 do
      put_flash(s, :error, "La lista è piena. Togli qualcosa.")
    else
      item = Map.merge(item, %{"id" => Product.uid(), "done" => false})
      opts = [assign: [query: ""]]
      opts = if message, do: opts ++ [message: message, undo: true], else: opts
      Board.save(s, Map.put(a.body, "list", a.list ++ [item]), opts)
    end
  end

  # One answer a week, and the product is not offered again for half a year.
  defp decide(a, answer) do
    swaps = Map.put(a.body["swaps"] || %{}, Kitchen.week_id(a.today), answer)
    body = a.body |> Map.put("swaps", swaps) |> Alternatives.remember(a.swap.new, answer, a.today)
    %{a | body: body}
  end

  defp replace(s, a, old, new, assigns) do
    count = length(Swaps.uses(a.body, a.recipes, a.today, a.days, old))

    body =
      a.body
      |> Swaps.apply(a.foods, a.recipes, a.today, a.days, old, new)
      |> update_cart(&Map.delete(&1, old))

    name = fn id -> label(a.foods[id], Bands.info(a.foods[id])) end
    dishes = if count == 1, do: "in un piatto", else: "in #{count} piatti"

    Board.save(s, body,
      message: "#{name.(new)} al posto di #{String.downcase(name.(old))}, #{dishes}.",
      undo: true,
      assign: assigns
    )
  end

  # --------------------------------------------------------------- template

  defp periods(a) do
    sunday = 8 - Date.day_of_week(a.today)
    sunday = if sunday < 3, do: sunday + 7, else: sunday

    known =
      [{4, "4 giorni"}, {7, "7 giorni"}, {sunday, "Fino a domenica"}]
      |> Enum.uniq_by(&elem(&1, 0))

    if List.keymember?(known, a.days, 0),
      do: known,
      else: known ++ [{a.days, "Fino a #{said(a.until, a.today)}"}]
  end

  # At most this many drawings on the shelf: the point is the colours.
  defp shelf(rows) do
    for({_, rows} <- groups(rows), row <- rows, _ <- 1..min(row.packs || 1, 3), do: row)
    |> Enum.take(26)
  end

  defp amount(row, format \\ :short) do
    pack = row.food["pack"]
    quantity = pack || row.take

    # A shared list goes out without the explanatory line under the name.
    weight =
      if format == :shared,
        do: stock_weight(quantity, row.food),
        else: "#{fmt(quantity)} #{row.food["unit"]}"

    packs = if is_number(pack) and pack > 0, do: round(row.take / pack), else: 1
    if packs == 1, do: weight, else: "#{packs} × #{weight}"
  end

  defp details(a, row) do
    price = a.cost.prices[row.id]

    [
      if(row.food["weight_basis"] == "drained" || row.food["drained_g"], do: "peso sgocciolato"),
      if(row.food["weight_basis"] == "pulp", do: "peso della polpa"),
      if(length(a.shops) > 1 and is_nil(a.shop) and not anywhere?(row), do: shop_name(row.shop)),
      if(price, do: Costs.euro(Costs.total(price, row.take)))
    ]
    |> then(&(brand_and_shops(row.food["brand"], []) ++ &1))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.join(", ")
  end

  # A brand without a known shop: saying «ovunque» would be a guess.
  defp anywhere?(%{shop: "Base", food: food}), do: food["brand"] not in [nil, "", "Generico"]
  defp anywhere?(_), do: false

  defp name(a, id), do: label(a.foods[id], Bands.info(a.foods[id]))

  defp text(a) do
    lines =
      for {band, rows} <- groups(a.rows), rows = Enum.reject(rows, & &1.ticked), rows != [] do
        "#{Bands.many(band)}\n" <>
          Enum.map_join(rows, "\n", fn row ->
            brand = row.food["brand"]
            suffix = if brand in [nil, "", "Generico"], do: "", else: " (#{brand})"
            "- #{label(row.food, row.info)}#{suffix}, #{amount(row, :shared)}"
          end)
      end

    other = for item <- a.list, item["done"] != true, do: "- #{item["name"]}"
    other = if other == [], do: [], else: ["Altro\n" <> Enum.join(other, "\n")]
    Enum.join(["Spesa fino a #{said(a.until, a.today)}" | lines ++ other], "\n\n")
  end

  defp found(%{query: query}) when byte_size(query) < 3, do: []

  defp found(a) do
    Finder.search(a.foods, a.query,
      preferred: a.body["stores"]["preferred"],
      limit: map_size(a.foods)
    )
  end
end
