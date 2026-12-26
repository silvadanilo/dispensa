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
    Links,
    Nutrients,
    Plan,
    Planner,
    Plates,
    Product
  }

  alias Dispensa.Discovery.Added
  alias Dispensa.Discovery.{Amazon, Archive, Ranking}
  alias Dispensa.Stores
  alias DispensaWeb.{Board, ProductParts}

  @page 30
  @views [
    {nil, "Catalogo"},
    {"preferiti", "Preferiti"},
    {"esclusi", "Esclusi"},
    {"miei", "Miei"},
    {"archivio", "Archivio"},
    {"amazon", "Amazon"}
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
       finder: nil,
       total: 0,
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

    band =
      if view != "amazon" and List.keymember?(Bands.all(), params["banda"], 0),
        do: params["banda"]

    query = search_term(params["cerca"] || "")

    shop = if params["negozio"] in shops(view), do: params["negozio"], else: ""

    {:noreply,
     socket
     |> assign(view: view, band: band, query: query, shop: shop, limit: @page, found: [])
     |> load()
     |> archive(0)
     |> shared(params)
     |> start_draft(params["nuovo"])}
  end

  # A page sent here with «Condividi» of the phone. The address leaves the
  # history at once, so that going back does not read the page again.
  defp shared(socket, params) do
    text =
      Enum.map_join(~w(link testo titolo), "\n", &((is_binary(params[&1]) && params[&1]) || ""))

    url = Links.find(text)

    cond do
      is_nil(url) or not connected?(socket) -> socket
      true -> socket |> link(url) |> push_patch(to: "/prodotti", replace: true)
    end
  end

  # From «Lo compro?», with the code already read on the pack.
  defp start_draft(%{assigns: %{draft: nil}} = socket, code) when is_binary(code) do
    code = Barcode.normalize(code)
    if code && connected?(socket), do: socket |> draft(%{}) |> look_up(code), else: socket
  end

  defp start_draft(socket, _), do: socket

  # ------------------------------------------------------------------ load

  @impl true
  def load(%{assigns: %{found: nil}} = socket), do: socket

  def load(socket) do
    a = socket.assigns
    browse = browsing?(a)

    socket
    |> results()
    |> assign(
      best: if(browse, do: best(a), else: []),
      counts: if(browse, do: counts(a.foods), else: %{}),
      amazon: amazon(a),
      pending: pending(a)
    )
  end

  defp browsing?(a), do: is_nil(a.view) and is_nil(a.band) and Finder.words(a.query) == []

  defp results(socket) do
    a = socket.assigns

    cond do
      a.view in ["archivio", "amazon"] or browsing?(a) ->
        assign(socket, found: [], total: 0, finder: nil)

      Finder.words(a.query) == [] ->
        preferred = a.body["stores"]["preferred"]

        {rows, count} =
          Finder.first(pool(a), a.limit, fn food ->
            {Stores.outside?(food, preferred), String.downcase(ProductParts.name(food))}
          end)

        assign(socket, found: rows, total: count, finder: nil)

      true ->
        foods = pool(a)

        finder =
          if a.finder && a.finder.foods === foods, do: a.finder, else: Finder.prepare(foods)

        {rows, count} =
          Finder.page(foods, a.query,
            prepared: finder,
            preferred: a.body["stores"]["preferred"],
            stock: a.body["stock"],
            limit: a.limit
          )

        assign(socket, found: rows, total: count, finder: finder)
    end
  end

  defp pool(a) do
    votes = a.body["ratings"]

    pool =
      case a.view do
        "preferiti" ->
          Map.filter(a.foods, fn {id, _} -> votes[id] in [4, 5] end)

        "esclusi" ->
          Map.filter(a.foods, fn {id, _} -> votes[id] == 1 end)

        "miei" ->
          Map.take(a.foods, Map.keys(a.body["foods"] || %{}))

        _ ->
          if Finder.words(a.query) == [] do
            Map.reject(a.foods, fn {_, food} -> food["duplicate_of"] end)
          else
            a.foods
          end
      end

    if a.band, do: Map.filter(pool, fn {_, f} -> Bands.info(f).band == a.band end), else: pool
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
        words != [] and Enum.all?(words, &Finder.has?(text, &1)) do
      Map.put(row, "code", code)
    end
    |> Enum.sort_by(&{String.length(&1["name"]), &1["code"]})
    |> Enum.take(5)
  end

  defp pending(_), do: []

  defp shops("amazon"), do: ["Amazon", "Amazon Fresh"]
  defp shops("archivio"), do: Stores.retailers() -- shops("amazon")
  defp shops(_), do: []

  defp search_term(query), do: query |> Amazon.search_term() |> String.slice(0, 60)

  defp amazon(%{view: view, band: nil} = a)
       when view in ["amazon", "esclusi"] or (is_nil(view) and byte_size(a.query) >= 3) do
    words = Finder.words(a.query)
    vote = if view == "esclusi", do: 1
    saved = for {id, f} <- a.body["foods"], f["asin"], into: %{}, do: {f["asin"], id}
    catalog = Discovery.current()

    rows =
      for {asin, row} <- catalog.amazon,
          view != nil or words != [],
          a.body["ratings"][Amazon.id(asin)] == vote,
          a.shop == "" or Amazon.store(row) == a.shop,
          view != nil or not is_map_key(saved, asin),
          text = Finder.plain("#{asin} #{row["name"]} #{row["brand"]} #{row["ingredients"]}"),
          Enum.all?(words, &Finder.has?(text, &1)),
          into: %{},
          do: {asin, row}

    if view == "amazon" or map_size(rows) > 0 do
      picks =
        rows
        |> Map.drop(Map.keys(saved))
        |> Amazon.rank(a.foods, a.body)
        |> Enum.take(3)

      others =
        rows
        |> Map.drop(Enum.map(picks, & &1.food["asin"]))
        |> Enum.sort_by(fn {asin, row} -> {String.downcase(row["name"]), asin} end)

      %{
        rows: rows,
        picks: picks,
        others: others,
        saved: saved,
        error: catalog.status["amazon"]["error"]
      }
    end
  end

  defp amazon(_), do: nil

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

  defp act("find", %{"query" => query}, s, a) do
    term = search_term(query)
    url = Links.find(query)

    # The Amazon pages are read elsewhere, from their code.
    if url && not Regex.match?(~r/\A[A-Z0-9]{10}\z/, term),
      do: s |> link(url) |> push_patch(to: path(a, query: ""), replace: true),
      else: push_patch(s, to: path(a, query: term), replace: true)
  end

  defp act("link", %{"url" => text}, s, %{lookup: nil}) do
    if url = Links.find(text),
      do: link(s, url),
      else: put_flash(s, :error, "Incolla l’indirizzo completo, che inizia con https://.")
  end

  defp act("link", _, s, _), do: s

  defp act("clear", _, s, a),
    do: push_patch(s, to: path(a, query: ""), replace: true)

  defp act("filter-shop", %{"shop" => shop}, s, %{view: view} = a)
       when is_binary(shop) and view in ["archivio", "amazon"],
       do: push_patch(s, to: path(a, shop: shop))

  defp act("more", _, s, a), do: s |> assign(limit: a.limit + @page) |> results()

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

  defp act("amazon-draft", %{"asin" => asin}, s, %{amazon: %{rows: rows, saved: saved}} = a)
       when is_map_key(rows, asin) and a.view != "esclusi" do
    if id = saved[asin],
      do: assign(s, product: id, sheet: "product"),
      else: draft(s, Amazon.draft(asin, rows[asin]))
  end

  defp act("amazon-rate", %{"asin" => asin, "vote" => vote}, s, %{amazon: %{rows: rows}} = a)
       when is_map_key(rows, asin) and vote in ["0", "1"] do
    id = Amazon.id(asin)
    ratings = a.body["ratings"]

    case {vote, ratings[id]} do
      {"1", nil} ->
        Board.save(s, put_in(a.body, ["ratings", id], 1),
          message: "Voto salvato. Puoi cambiarlo in Esclusi.",
          undo: true
        )

      {"0", 1} ->
        Board.save(s, Map.put(a.body, "ratings", Map.delete(ratings, id)),
          message: "Voto rimosso."
        )

      _ ->
        s
    end
  end

  defp act("edit", %{"id" => id}, s, a) do
    shared = a.base_foods[id]

    cond do
      food = (a.body["foods"] || %{})[id] ->
        draft(s, food)

      a.scope == :home and Added.linked?(shared) ->
        # What the owner has confirmed on the pack is asked again.
        verdict = if shared["vegan_claim"], do: "review", else: "compatible"
        draft(s, Map.merge(shared, %{"link" => shared["source"], "verdict" => verdict}))

      true ->
        s
    end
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

  defp act("lookup", _, s, %{draft: %{"asin" => _}}), do: s

  defp act("lookup", %{"code" => raw}, s, %{lookup: nil, draft: %{}}) do
    code = String.replace(raw, ~r/[\s-]+/, "")

    if byte_size(code) in 8..64,
      do: look_up(s, code),
      else: put_flash(s, :error, "Controlla le cifre del codice a barre.")
  end

  defp act("save-product", _, s, %{lookup: topic}) when not is_nil(topic), do: s

  defp act("save-product", params, s, %{draft: %{} = draft}) do
    params = if draft["code"], do: Map.delete(params, "barcode"), else: params

    # Only Amazon also exposes the barcode when correcting a saved product.
    base = if draft["asin"], do: Map.delete(draft, "barcode"), else: draft

    case Product.from_form(params, base) do
      {:ok, food} when is_map_key(draft, "link") -> share(s, food, draft, params)
      {:ok, food} -> keep(s, food, draft)
      {:error, message} -> put_flash(s, :error, message)
    end
  end

  defp act(event, params, s, a), do: ProductParts.act(event, params, s, a) || s

  # A product read from a link goes to the catalogue only from the owner.
  defp share(s, food, draft, params) do
    opts = [owner: s.assigns.scope == :home, claim: params["vegan"] == "yes"]

    case Added.put(food, draft, opts) do
      {:ok, id} ->
        text = if draft["id"], do: "Scheda corretta nel catalogo.", else: "Aggiunto al catalogo."
        shared_product(s, id, text)

      {:known, id} ->
        shared_product(s, id, "C’è già nel catalogo: ti apro la sua scheda.")

      {:personal, _} when s.assigns.scope != :home ->
        keep(s, food, draft)

      {:personal, reason} when is_map_key(draft, "id") ->
        put_flash(s, :error, reason)

      {:personal, reason} ->
        keep(s, food, draft, "Salvato solo tra i tuoi prodotti. " <> reason)

      {:error, message} ->
        put_flash(s, :error, message)
    end
  end

  defp keep(s, food, draft, message \\ "Salvato tra i tuoi prodotti.") do
    a = s.assigns

    existing =
      if is_nil(draft["id"]) or (draft["asin"] != nil and food["barcode"] != draft["barcode"]),
        do: existing(a.foods, food, draft)

    if existing do
      s
      |> assign(product: existing, sheet: "product", draft: nil)
      |> put_flash(:info, "C’è già: ti apro la sua scheda.")
    else
      food =
        Map.merge(food, Map.take(draft, ~w(allergens traces reason asin manufacturer_source)))

      food = if draft["id"], do: Map.put(food, "id", draft["id"]), else: food
      foods = Map.put(a.body["foods"] || %{}, food["id"], food)

      Board.save(s, Map.put(a.body, "foods", foods),
        message: message,
        assign: [draft: nil, product: food["id"], sheet: "product"]
      )
    end
  end

  defp draft(s, draft),
    do: assign(s, draft: draft, draft_rev: s.assigns.draft_rev + 1, lookup: nil, sheet: "new")

  defp link(s, url) do
    if id = s |> addable() |> Links.known(url) do
      s
      |> assign(product: id, draft: nil, lookup: nil, sheet: "product")
      |> put_flash(:info, "C’è già: ti apro la sua scheda.")
    else
      late = "La pagina non risponde. Puoi cercare il codice a barre o scrivere i valori."

      s
      |> clear_flash()
      |> draft(%{"link" => url, "source" => url, "store" => Links.store(url)})
      |> ask(&Dispensa.LinkWorker.new(%{"url" => url, "topic" => &1}), late, 28_000)
    end
  end

  # The owner can bring to the catalogue also what is already among the personal
  # products, for example a product scanned before the catalogue had it.
  defp addable(%{assigns: %{scope: :home, foods: foods}}),
    do: Map.reject(foods, fn {id, _} -> String.starts_with?(id, "my-") end)

  defp addable(s), do: s.assigns.foods

  # Ask beside the page: the answer comes back on a topic of its own.
  defp ask(s, job, late, wait) do
    topic = Product.uid()
    Phoenix.PubSub.subscribe(Dispensa.PubSub, topic)

    case Oban.insert(job.(topic)) do
      {:ok, _} ->
        Process.send_after(self(), {:preview, topic, {:error, late}}, wait)
        assign(s, lookup: topic)

      _ ->
        Phoenix.PubSub.unsubscribe(Dispensa.PubSub, topic)
        put_flash(s, :error, "La ricerca non è disponibile ora. Puoi scrivere i valori a mano.")
    end
  end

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

        draft =
          if draft["link"],
            do: Links.searching(draft, code),
            else: Map.put(draft, "barcode", code)

        assign(s, lookup: topic, draft: draft)

      _ ->
        Phoenix.PubSub.unsubscribe(Dispensa.PubSub, topic)
        put_flash(s, :error, "La ricerca non è disponibile ora. Puoi scrivere i valori a mano.")
    end
  end

  defp existing(foods, food, draft) do
    Enum.find_value(foods, fn {id, item} ->
      code = food["barcode"] && item["barcode"] == food["barcode"]
      reference = draft["code"] && !food["barcode"] && item["source"] == draft["source"]
      asin = draft["asin"] && draft["asin"] == item["asin"]
      if id != draft["id"] && !item["duplicate_of"] && (code || reference || asin), do: id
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
  defp found(s, {:catalog, id}),
    do: shared_product(s, id, "Ha passato i controlli: ora è nel catalogo.")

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

  # The barcode of the page may belong to a product that is already here.
  defp found(%{assigns: %{draft: %{"link" => url} = before}} = s, {:ok, draft}) do
    if id = s |> addable() |> existing(draft, %{}) do
      s
      |> assign(product: id, draft: nil, sheet: "product")
      |> put_flash(:info, "C’è già: ti apro la sua scheda.")
    else
      draft(s, before |> Links.merge(draft) |> Map.put("link", url))
    end
  end

  defp found(s, {:ok, draft}) do
    before = s.assigns.draft
    same = before["candidate"] == true or before["barcode"] == draft["barcode"]
    kept = if same, do: Map.drop(before, Nutrients.keys()), else: %{}
    draft(s, Map.merge(kept, draft))
  end

  defp found(s, {:error, message}), do: put_flash(s, :error, message)

  defp shared_product(s, id, message) do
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
      |> put_flash(:info, message)
    else
      s
      |> assign(sheet: nil, draft: nil)
      |> put_flash(:error, "Riapri la pagina per vedere il prodotto.")
    end
  end

  # ------------------------------------------------------------------ view

  defp views, do: @views

  # What the button promises: the checks on saving decide.
  defp shareable?(_, %{"verdict" => "blocked"}), do: false
  defp shareable?(:home, _), do: true
  defp shareable?(_, _), do: false

  defp also_off(%{"off_source" => _, "closed" => true}), do: ""
  defp also_off(%{"off_source" => _}), do: " e da Open Food Facts"
  defp also_off(_), do: ""

  defp path(a, changes) do
    values = Map.merge(Map.take(a, [:view, :band, :query, :shop]), Map.new(changes))
    values = if values.view == a.view, do: values, else: Map.delete(values, :shop)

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
  defp empty_text("preferiti"),
    do: "Quando voti «Spesso» o «Preferito» un prodotto, lo ritrovi qui."

  defp empty_text("esclusi"), do: "Qui trovi i prodotti che hai votato «Mai»."
  defp empty_text("miei"), do: "Non hai ancora aggiunto prodotti tuoi."
  defp empty_text(_), do: "Nel catalogo non c’è. Guarda nell’archivio qui sotto o aggiungilo tu."
end
