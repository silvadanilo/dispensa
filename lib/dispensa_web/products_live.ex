defmodule DispensaWeb.ProductsLive do
  @moduledoc """
  The catalogue: what could be on the plate and is not at home yet. The first
  page ranks the products never tried by how well they fit the plan. Any other
  food can be added as a personal product, from the archive, a barcode or the
  label. Personal products stay in this kitchen and never enter a proposal.
  """
  use Phoenix.LiveView
  @behaviour DispensaWeb.Board

  import DispensaWeb.Display
  import DispensaWeb.Parts
  import DispensaWeb.ProductParts, only: [product_sheet: 1, place: 1]

  alias Dispensa.{
    Bands,
    Barcode,
    Discovery,
    Finder,
    Kitchen,
    Nutrients,
    Plan,
    Planner,
    Plates,
    Product
  }

  alias Dispensa.Discovery.{Archive, Ranking}
  alias Dispensa.Stores
  alias DispensaWeb.{Board, ProductParts}

  @page 30
  @views [
    {nil, "Catalogo"},
    {"preferiti", "Preferiti"},
    {"esclusi", "Esclusi"},
    {"miei", "Miei"},
    {"archivio", "Archivio"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     Board.open(socket,
       page_title: "Prodotti",
       view: nil,
       shop: "",
       query: "",
       band: nil,
       limit: @page,
       found: nil,
       archive: nil,
       pending: [],
       product: nil,
       draft: nil,
       draft_rev: 0,
       lookup: nil
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    view = params["vista"]
    view = if Enum.any?(@views, fn {key, _} -> key == view end), do: view
    band = if List.keymember?(Bands.all(), params["banda"], 0), do: params["banda"]
    query = String.slice(params["cerca"] || "", 0, 60)

    shop =
      if view == "archivio" && params["negozio"] in Stores.retailers(),
        do: params["negozio"],
        else: ""

    {:noreply,
     socket
     |> assign(view: view, band: band, query: query, shop: shop, limit: @page, found: [])
     |> Board.reload()
     |> archive(0)}
  end

  # ------------------------------------------------------------------ load

  @impl true
  def load(%{assigns: %{found: nil}} = socket), do: socket

  def load(socket) do
    a = socket.assigns
    list = list(a)

    assign(socket,
      found: list,
      best: if(browsing?(a), do: best(a), else: []),
      counts: if(browsing?(a), do: counts(a.foods), else: %{}),
      pending: pending(a)
    )
  end

  defp browsing?(a), do: is_nil(a.view) and is_nil(a.band) and Finder.words(a.query) == []

  defp list(%{view: "archivio"}), do: []

  defp list(a) do
    votes = a.body["ratings"]

    pool =
      case a.view do
        "preferiti" -> Map.filter(a.foods, fn {id, _} -> votes[id] in [4, 5] end)
        "esclusi" -> Map.filter(a.foods, fn {id, _} -> votes[id] == 1 end)
        "miei" -> Map.take(a.foods, Map.keys(a.body["foods"] || %{}))
        _ -> Map.reject(a.foods, fn {_, food} -> food["duplicate_of"] end)
      end

    pool =
      if a.band, do: Map.filter(pool, fn {_, f} -> Bands.info(f).band == a.band end), else: pool

    cond do
      browsing?(a) ->
        []

      Finder.words(a.query) == [] ->
        preferred = a.body["stores"]["preferred"]

        Enum.sort_by(Map.values(pool), fn food ->
          {Dispensa.Stores.outside?(food, preferred), String.downcase(ProductParts.name(food)),
           food["id"]}
        end)

      true ->
        Finder.search(pool, a.query,
          preferred: a.body["stores"]["preferred"],
          stock: a.body["stock"],
          limit: map_size(pool)
        )
    end
  end

  defp counts(foods) do
    for {_, food} <- foods, is_nil(food["duplicate_of"]), reduce: %{} do
      acc -> Map.update(acc, Bands.info(food).band, 1, &(&1 + 1))
    end
  end

  # Never tried, sold where the person shops and usable in a plate.
  defp best(a) do
    preferred = a.body["stores"]["preferred"]
    avoided = Plan.containing(a.foods, a.body["plan"]["avoid"])

    pairs =
      for {id, food} <- a.foods,
          food["store"] != "Base",
          id not in avoided,
          is_nil(a.body["ratings"][id]),
          (a.body["stock"][id] || 0) <= 0,
          not is_map_key(a.body["foods"] || %{}, id),
          not Dispensa.Stores.outside?(food, preferred),
          Planner.suggestible_food?(id, food),
          info = Bands.info(food),
          info.eligible and Plates.role?(info.role),
          do: {food, nil}

    pairs
    |> Ranking.rank(a.body["targets"], a.body["profile"]["goal"], a.body["ratings"], a.foods)
    |> Enum.map(&Map.put(&1, :info, Bands.info(&1.food)))
    |> Enum.uniq_by(&(&1.info.family || &1.info.role))
    |> some_of_each()
  end

  # Ten legumes in a row would not help: a few for each piece of the plate.
  defp some_of_each(picks) do
    by_band = Enum.group_by(picks, & &1.info.band)

    for {band, count} <- [{"P", 3}, {"V", 3}, {"B", 2}, {"U", 1}, {"C", 1}],
        pick <- Enum.take(by_band[band] || [], count),
        do: pick
  end

  # Indexed products whose label still has to be read.
  defp pending(%{view: nil, query: query}) when byte_size(query) >= 3 do
    words = Finder.words(query)

    for {code, row} <- Discovery.current().candidates,
        text = Finder.plain("#{row["name"]} #{row["brand"]} #{code}"),
        words != [] and Enum.all?(words, &String.contains?(text, &1)) do
      Map.put(row, "code", code)
    end
    |> Enum.sort_by(&{String.length(&1["name"]), &1["code"]})
    |> Enum.take(5)
  end

  defp pending(_), do: []

  defp archive(socket, page) do
    a = socket.assigns

    if a.view == "archivio" or (is_nil(a.view) and String.length(String.trim(a.query)) >= 3),
      do: assign(socket, archive: Archive.search(a.query, a.shop, [], page)),
      else: assign(socket, archive: nil)
  end

  # ----------------------------------------------------------------- events

  @impl true
  def handle_event(event, params, socket),
    do: {:noreply, act(event, params, socket, socket.assigns)}

  defp act("find", %{"query" => query}, s, a),
    do: push_patch(s, to: path(a, query: String.slice(query, 0, 60)), replace: true)

  defp act("filter-shop", %{"shop" => shop}, s, %{view: "archivio"} = a)
       when is_binary(shop),
       do: push_patch(s, to: path(a, shop: shop))

  defp act("more", _, s, a), do: assign(s, limit: a.limit + @page)

  defp act("page", %{"dir" => dir}, s, %{archive: %{page: page}}),
    do: archive(s, if(dir == "next", do: page + 1, else: page - 1))

  defp act("at-home", %{"id" => id}, s, a) do
    if food = a.foods[id] do
      quantity = food["pack"] || 100

      Board.save(s, Map.update!(a.body, "stock", &Kitchen.add(&1, %{id => quantity})),
        message: "#{ProductParts.name(food)}: in casa ne risulta #{stock_text(quantity, food)}.",
        undo: true
      )
    else
      s
    end
  end

  # ------------------------------------------------------- personal products

  defp act("new", _, s, _), do: draft(s, %{})

  defp act("edit", %{"id" => id}, s, a) do
    if food = (a.body["foods"] || %{})[id], do: draft(s, food), else: s
  end

  defp act("archive-open", %{"code" => code}, s, %{archive: %{items: items}} = a) do
    if item = Enum.find(items, &(&1["code"] == code)) do
      draft = Archive.draft(item, a.shop, a.body["stores"]["preferred"])

      if existing = existing(a.foods, draft, draft),
        do: assign(s, product: existing, sheet: "product"),
        else: draft(s, draft)
    else
      s
    end
  end

  defp act("candidate", %{"code" => code}, s, _) do
    if row = Discovery.current().candidates[code] do
      s = draft(s, row |> Map.merge(row["preview"] || %{}) |> Map.put("candidate", true))
      if row["check"], do: s, else: look_up(s, row["barcode"])
    else
      s
    end
  end

  defp act("lookup", %{"code" => raw}, s, %{lookup: nil, draft: %{}}) do
    code = String.replace(raw, ~r/[\s-]+/, "")

    if byte_size(code) in 8..64,
      do: look_up(s, code),
      else: put_flash(s, :error, "Controlla le cifre del codice a barre.")
  end

  defp act("save-product", _, s, %{lookup: topic}) when not is_nil(topic), do: s

  defp act("save-product", params, s, %{draft: %{} = draft} = a) do
    params = if draft["code"], do: Map.delete(params, "barcode"), else: params

    with {:ok, food} <- Product.from_form(params, draft) do
      existing = is_nil(draft["id"]) && existing(a.foods, food, draft)

      if existing do
        s
        |> assign(product: existing, sheet: "product", draft: nil)
        |> put_flash(:info, "C’è già: ti apro la sua scheda.")
      else
        food = Map.merge(food, Map.take(draft, ~w(allergens traces reason)))
        food = if draft["id"], do: Map.put(food, "id", draft["id"]), else: food
        foods = Map.put(a.body["foods"] || %{}, food["id"], food)

        Board.save(s, Map.put(a.body, "foods", foods),
          message: "Salvato tra i tuoi prodotti.",
          assign: [draft: nil, product: food["id"], sheet: "product"]
        )
      end
    else
      {:error, message} -> put_flash(s, :error, message)
    end
  end

  defp act(event, params, s, a), do: ProductParts.act(event, params, s, a) || s

  defp draft(s, draft),
    do: assign(s, draft: draft, draft_rev: s.assigns.draft_rev + 1, lookup: nil, sheet: "new")

  defp look_up(s, code) do
    topic = Product.uid()
    Phoenix.PubSub.subscribe(Dispensa.PubSub, topic)
    draft = s.assigns.draft
    job = %{"code" => code, "topic" => topic, "candidate" => draft["candidate"] == true}

    case Oban.insert(Dispensa.LookupWorker.new(job)) do
      {:ok, _} ->
        late = {:error, "Open Food Facts non risponde. Puoi scrivere i valori dall’etichetta."}
        Process.send_after(self(), {:preview, topic, late}, 15_000)
        code = Barcode.normalize(code) || draft["barcode"]
        assign(s, lookup: topic, draft: Map.put(draft, "barcode", code))

      _ ->
        Phoenix.PubSub.unsubscribe(Dispensa.PubSub, topic)
        put_flash(s, :error, "La ricerca non è disponibile ora. Puoi scrivere i valori a mano.")
    end
  end

  defp existing(foods, food, draft) do
    Enum.find_value(foods, fn {id, item} ->
      code = food["barcode"] && item["barcode"] == food["barcode"]
      reference = draft["code"] && !food["barcode"] && item["source"] == draft["source"]
      if !item["duplicate_of"] && (code || reference), do: id
    end)
  end

  defp archive_status(item, foods, personal) do
    draft = Archive.draft(item, "", [])

    case existing(foods, draft, draft) do
      nil -> "Da completare"
      id when is_map_key(personal, id) -> "Tra i tuoi prodotti"
      _ -> "In catalogo"
    end
  end

  @impl true
  def handle_info({:preview, topic, result}, %{assigns: %{lookup: topic, draft: %{}}} = s) do
    Phoenix.PubSub.unsubscribe(Dispensa.PubSub, topic)
    {:noreply, s |> assign(lookup: nil) |> found(result)}
  end

  def handle_info(_, s), do: {:noreply, s}

  # The checks passed: the product is now in the catalogue for everybody.
  defp found(s, {:catalog, id}) do
    s = s |> assign(base_foods: Discovery.current().foods) |> Board.reload()
    item = s.assigns.base_foods[id]

    known =
      item &&
        Enum.find_value(s.assigns.foods, fn {key, food} ->
          if key == id or (is_binary(item["barcode"]) and food["barcode"] == item["barcode"]),
            do: key
        end)

    if known do
      s
      |> assign(product: known, draft: nil, sheet: "product")
      |> put_flash(:info, "Ha passato i controlli: ora è nel catalogo.")
    else
      s
      |> assign(sheet: nil, draft: nil)
      |> put_flash(:error, "Riapri la pagina per vedere il prodotto.")
    end
  end

  # A refusal of the shared catalogue never forbids a private entry.
  defp found(s, :blocked) do
    draft(
      s,
      Map.merge(s.assigns.draft, %{
        "candidate" => false,
        "verdict" => "blocked",
        "reason" =>
          "Non entra nelle proposte automatiche. Puoi comunque salvarlo tra i tuoi prodotti."
      })
    )
  end

  defp found(s, {:ok, draft}) do
    before = s.assigns.draft
    same = before["candidate"] == true or before["barcode"] == draft["barcode"]
    kept = if same, do: Map.drop(before, Nutrients.keys()), else: %{}
    draft(s, Map.merge(kept, draft))
  end

  defp found(s, {:error, message}), do: put_flash(s, :error, message)

  # ------------------------------------------------------------------ view

  defp views, do: @views

  defp path(a, changes) do
    values = Map.merge(Map.take(a, [:view, :band, :query, :shop]), Map.new(changes))
    values = if values.view == "archivio", do: values, else: Map.delete(values, :shop)

    query =
      for {key, name} <- [query: "cerca", view: "vista", band: "banda", shop: "negozio"],
          value = values[key],
          value != "",
          do: {name, value}

    if query == [], do: "/prodotti", else: "/prodotti?" <> URI.encode_query(query)
  end

  defp row_note(a, food) do
    quantity = a.body["stock"][food["id"]] || 0
    vote = vote_name(a.body["ratings"][food["id"]])

    [
      place(food),
      food["pack"] && "#{fmt(food["pack"])} #{food["unit"]}",
      if(quantity > 0, do: "in casa #{stock_text(quantity, food)}"),
      vote && String.downcase(vote)
    ]
    |> Enum.filter(& &1)
    |> Enum.join(", ")
  end

  # «Altro» stands for a shop nobody knows, and a brand can be its own shop.
  defp origin(brand, shops) do
    [brand | shops]
    |> Enum.flat_map(&String.split(&1 || "", ","))
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 in ["", "Altro"]))
    |> Enum.uniq_by(&String.downcase/1)
    |> Enum.join(", ")
  end

  defp empty_text("preferiti"),
    do: "Quando voti «Spesso» o «Preferito» un prodotto, lo ritrovi qui."

  defp empty_text("esclusi"), do: "Qui trovi i prodotti che hai votato «Mai»."
  defp empty_text("miei"), do: "Non hai ancora aggiunto prodotti tuoi."
  defp empty_text(_), do: "Nel catalogo non c’è. Guarda nell’archivio qui sotto o aggiungilo tu."
end
