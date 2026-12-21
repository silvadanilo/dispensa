defmodule DispensaWeb.ImportLive do
  use Phoenix.LiveView
  import DispensaWeb.Display, only: [icon: 1, fmt: 1]
  alias Dispensa.{Barcode, Costs, Discovery, Imports, Kitchen, Product, Stores}
  alias Dispensa.Imports.{Batch, Resume, Review, Scan, Vision}
  alias DispensaWeb.Auth

  @impl true
  def mount(_params, session, s) do
    case Auth.kitchen(session) do
      {:ok, scope} ->
        s =
          s
          |> assign(scope: scope, session: session, catalog: Discovery.snapshot())
          |> reload(Kitchen.load(scope))
          |> reset()
          |> allow_upload(:review,
            accept: ~w(.json),
            auto_upload: true,
            max_entries: 1,
            max_file_size: 524_288,
            progress: &upload/3
          )
          |> allow_upload(:photo,
            accept: ~w(.jpg .jpeg),
            auto_upload: true,
            max_entries: 1,
            max_file_size: 2_000_000,
            progress: &upload/3
          )

        {:ok, s}

      :error ->
        {:ok, redirect(s, to: "/login")}
    end
  end

  defp reset(s) do
    assign(s,
      mode: :receipt,
      file: nil,
      ref: nil,
      rows: [],
      item: %{},
      total: nil,
      similar: [],
      store: "",
      photo_store: nil,
      store_override: nil,
      date: "",
      busy: nil,
      text: "",
      check: nil,
      vision: Vision.available?(s.assigns.scope),
      method: nil,
      photo_read: false,
      previous_text: "",
      photo_digest: nil,
      picked: nil,
      query: "",
      all_stores: false,
      selected: nil,
      filter: :all,
      inventory: [],
      pending: nil,
      draft: nil,
      known: %{},
      source: nil,
      quick: [],
      variants: [],
      choices: %{},
      expenses: %{},
      others: %{},
      skipped: [],
      receipt_scan: false,
      batch_token: nil
    )
  end

  defp reload(s, doc) do
    foods =
      Discovery.for_kitchen(s.assigns.catalog.foods, doc.body)
      |> Map.reject(fn {_, f} -> not is_nil(f["duplicate_of"]) end)

    history =
      Imports.history(doc.body)
      |> Enum.filter(fn {_, item} -> item["receipt"] || item["changes"] end)
      |> Enum.sort_by(fn {_, item} -> item["created"] end, :desc)

    receipts = Enum.filter(history, &Resume.eligible?/1)

    latest =
      Enum.find(receipts, fn {_, item} ->
        map_size(item["changes"] || %{}) == 0 and
          Enum.any?(item["receipt"]["lines"], fn l ->
            l["key"] && !item["expense_only"][l["key"]] && !item["for_others"][l["key"]]
          end)
      end)

    assign(s,
      doc: doc,
      foods: foods,
      history: history,
      latest: latest,
      recoverable: MapSet.new(receipts, &elem(&1, 0))
    )
  end

  defp reconcile(%{assigns: %{file: nil}} = s), do: s

  defp reconcile(s) do
    a = s.assigns
    b = a.doc.body
    item = Imports.entry(b, a.ref)
    store = if item["receipt"], do: item["receipt"]["store"] || "", else: a.store
    expenses = if item["receipt"], do: item["expense_only"] || %{}, else: a.expenses
    others = if item["receipt"], do: item["for_others"] || %{}, else: a.others

    rows =
      Review.rows(a.file, a.foods, Imports.aliases(b), store)
      |> Enum.map(fn r ->
        if expenses[r.key] || others[r.key], do: %{r | match: :excluded, candidates: []}, else: r
      end)

    inventory = Imports.inventory(b, a.ref, rows, a.foods)

    variants = if a.receipt_scan, do: Batch.variants(b, a.ref, rows, a.foods), else: []

    choices = for v <- variants, id = a.choices[v.key], id in v.ids, into: %{}, do: {v.key, id}

    quick =
      if a.receipt_scan do
        Batch.options(b, a.ref, rows, a.foods, choices)
        |> Batch.groups()
        |> Enum.sort_by(fn q -> !Enum.any?(q.keys, &Map.has_key?(choices, &1)) end)
      else
        []
      end

    # Bind the submitted choices to this preview and kitchen revision.
    token = Review.fingerprint({a.ref, a.doc.version, store, expenses, others, choices, quick})

    assign(s,
      rows: rows,
      store: store,
      item: item,
      known: Map.drop(item["links"] || %{}, Map.keys(others)),
      quick: quick,
      variants: variants,
      choices: choices,
      expenses: expenses,
      others: others,
      batch_token: token,
      similar: Imports.similar(b, a.ref, a.file, rows),
      inventory: inventory,
      pending: nil
    )
  end

  defp preview(s, {:error, msg}, _), do: put_flash(s, :error, msg)

  defp preview(s, {:ok, file}, source) do
    receipt = file["receipt"]

    {kind, ref} =
      case source do
        {:history, ref} -> {:history, ref}
        _ -> {source, Review.fingerprint(file)}
      end

    totals = Review.totals(file)
    scan? = kind in [:scan, :history] and is_map(receipt) and totals.valid?

    store =
      if kind == :scan && receipt do
        s.assigns.store_override || receipt["store_hint"] || s.assigns.photo_store || ""
      else
        ""
      end

    s
    |> assign(
      file: file,
      ref: ref,
      source: kind,
      receipt_scan: scan?,
      choices: %{},
      expenses: %{},
      others: %{},
      skipped: [],
      store: store,
      date: receipt["date"] || "",
      total: totals,
      picked: nil,
      filter: :all,
      query: "",
      selected: nil,
      draft: nil
    )
    |> reconcile()
  end

  defp persist(s, {:error, msg}, _), do: put_flash(s, :error, msg)

  defp persist(s, {:ok, body}, msg) do
    a = s.assigns

    case Kitchen.save(a.doc, body) do
      {:ok, doc} ->
        s
        |> reload(doc)
        |> assign(picked: nil, draft: nil)
        |> reconcile()
        |> then(fn socket -> if msg, do: put_flash(socket, :info, msg), else: socket end)

      :stale ->
        s
        |> reload(Kitchen.load(a.scope))
        |> reconcile()
        |> put_flash(
          :error,
          "Dati modificati su un altro dispositivo. Controlla di nuovo l’anteprima."
        )

      _ ->
        put_flash(s, :error, "Salvataggio non riuscito. Riprova.")
    end
  end

  @impl true
  def handle_event(event, params, s) do
    a = s.assigns

    if Auth.kitchen(a.session) == {:ok, a.scope} do
      {:noreply, act(event, params, clear_flash(s), a)}
    else
      {:noreply, redirect(s, to: "/login")}
    end
  end

  defp act("upload", _, s, a) do
    for name <- [:photo, :review],
        entry <- a.uploads[name].entries,
        upload_errors(a.uploads[name], entry) != [],
        reduce: s do
      acc ->
        acc
        |> cancel_upload(name, entry.ref)
        |> put_flash(:error, "File non valido o troppo grande.")
    end
  end

  defp act(_, _, s, %{busy: busy}) when not is_nil(busy), do: s
  defp act("reset", _, s, _), do: reset(s)
  defp act("mode", %{"type" => "receipt"}, s, _), do: reset(s)
  defp act("mode", %{"type" => "shelf"}, s, _), do: assign(reset(s), mode: :shelf)

  defp act("new-photo", _, s, _),
    do:
      assign(s,
        photo_read: false,
        photo_digest: nil,
        method: nil,
        photo_store: nil,
        store_override: nil
      )

  defp act("prepare", %{"method" => "local"}, s, %{file: nil} = a),
    do: assign(s, method: :local, previous_text: a.text)

  defp act("prepare", %{"method" => "vision", "consent" => true}, s, %{
         photo_read: true,
         file: nil,
         vision: true
       }),
       do: assign(s, method: :vision)

  defp act("text", %{"text" => text}, s, _) when is_binary(text) and byte_size(text) <= 64000,
    do: transcription(s, text)

  defp act("analyze", %{"text" => text}, s, %{file: nil} = a)
       when is_binary(text) and byte_size(text) <= 64000 do
    result =
      with {:ok, doc} <- Scan.document(text, [], a.mode), do: Review.parse(Jason.encode!(doc))

    s |> transcription(text) |> preview(result, :scan)
  end

  defp act("correct", _, s, %{source: :scan}),
    do: assign(s, file: nil, method: nil, photo_read: false, pending: nil)

  defp act("resume", %{"ref" => ref}, s, a) when is_binary(ref) do
    case Resume.open(a.doc.body, ref) do
      {:ok, _} = result ->
        s |> reset() |> preview(result, {:history, ref}) |> push_event("import-start", %{})

      {:error, msg} ->
        put_flash(s, :error, msg)
    end
  end

  defp act("undo", %{"ref" => ref}, s, a) when is_binary(ref) do
    persist(
      s,
      Imports.undo(a.doc.body, ref),
      "Movimento annullato. Lo storico degli acquisti resta invariato."
    )
  end

  defp act(_, _, s, %{file: nil}), do: s

  # A partially read receipt can contain misaligned rows. Allow inspection
  # and correction but do not learn aliases or update stock from this draft.
  defp act(_, _, s, %{source: :scan, total: %{valid?: false}}),
    do: put_flash(s, :error, "Correggi le righe e il totale dello scontrino.")

  # Choosing a variant is a preview, not a link or a stock movement.
  defp act(
         "variant",
         %{"key" => key, "id" => id, "token" => token},
         s,
         %{receipt_scan: true, batch_token: token} = a
       )
       when is_binary(key) and is_binary(id) do
    if Enum.any?(a.variants, &(&1.key == key and id in &1.ids)) do
      choices =
        if a.choices[key] == id, do: Map.delete(a.choices, key), else: Map.put(a.choices, key, id)

      s
      |> assign(choices: choices, skipped: List.delete(a.skipped, key), picked: nil, draft: nil)
      |> reconcile()
    else
      put_flash(s, :error, "Variante non disponibile. Controlla la riga dello scontrino.")
    end
  end

  defp act("receipt", p, s, a) do
    skipped =
      if a.receipt_scan and p["batch_token"] == a.batch_token and is_list(p["keys"] || []) do
        Enum.map(a.quick, & &1.key) -- (p["keys"] || [])
      else
        a.skipped
      end

    s = assign(s, skipped: skipped)

    if p["store"] in (Stores.retailers() ++ [""]) && is_binary(p["date"]) &&
         byte_size(p["date"]) <= 10 && !a.item["receipt"] do
      s =
        if p["store"] != a.store,
          do: assign(s, picked: nil, selected: nil, draft: nil, all_stores: false, choices: %{}),
          else: s

      s
      |> assign(store: p["store"], date: p["date"], store_override: p["store"])
      |> reconcile()
    else
      s
    end
  end

  defp act("set-store", %{"ref" => ref, "store" => store}, s, %{ref: ref, receipt_scan: true} = a) do
    persist(
      s,
      Imports.set_store(a.doc.body, ref, store),
      "Supermercato salvato. Scorte invariate."
    )
  end

  defp act("record", %{"action" => "batch"} = p, s, a) do
    keys = p["keys"] || []

    with true <- a.receipt_scan and p["batch_token"] == a.batch_token,
         true <- a.item["receipt"] != nil or (p["store"] || "") == a.store,
         true <- is_list(keys) and length(keys) <= length(a.quick),
         chosen = Enum.filter(a.quick, &(&1.key in keys)),
         true <- length(chosen) == length(keys),
         selected = Enum.flat_map(chosen, & &1.keys),
         {:ok, _} = result <-
           Batch.commit(a.doc.body, a.ref, a.file, a.rows, a.foods, selected, batch_opts(p, a)) do
      message = "#{plural(length(chosen), "prodotto aggiunto", "prodotti aggiunti")} in dispensa."
      s |> persist(result, message) |> push_event("import-start", %{})
    else
      {:error, msg} -> put_flash(s, :error, msg)
      _ -> put_flash(s, :error, "La selezione è cambiata. Controlla di nuovo le quantità.")
    end
  end

  defp act("record", p, s, a) do
    if p["batch_token"] && p["batch_token"] != a.batch_token do
      put_flash(s, :error, "La selezione è cambiata. Controlla di nuovo i prodotti.")
    else
      result = Batch.record(a.doc.body, a.ref, a.file, a.rows, batch_opts(p, a))
      persist(s, result, "Spesa registrata solo nello storico. Le scorte non sono cambiate.")
    end
  end

  defp act(
         "ownership",
         %{"ref" => ref, "key" => key, "mine" => mine},
         s,
         %{receipt_scan: true, ref: ref} = a
       )
       when mine in ["yes", "no"] and is_binary(key) do
    cond do
      !Enum.any?(a.rows, &(&1.key == key and &1.lines != [])) ||
          a.item["changes"][a.item["links"][key]] ->
        put_flash(s, :error, "La riga non è modificabile.")

      true ->
        others =
          if mine == "yes", do: Map.delete(a.others, key), else: Map.put(a.others, key, true)

        if a.item["receipt"] do
          persist(s, Imports.set_others(a.doc.body, ref, others), nil)
        else
          s |> assign(others: others, picked: nil, draft: nil) |> reconcile()
        end
    end
  end

  defp act("expense", %{"key" => key}, s, %{receipt_scan: true} = a) do
    row = Enum.find(a.rows, &(&1.key == key))
    enabled = !a.expenses[key]

    cond do
      !row || a.others[key] || row.product["expense_only"] || a.item["changes"][a.known[key]] ->
        put_flash(s, :error, "La riga non è modificabile.")

      a.item["receipt"] ->
        message = if enabled, do: "Solo nello storico della spesa.", else: "Prodotto da rivedere."
        persist(s, Batch.expense(a.doc.body, a.ref, row, enabled), message)

      true ->
        flags = if enabled, do: Map.put(a.expenses, key, true), else: Map.delete(a.expenses, key)
        s |> assign(expenses: flags, picked: nil, draft: nil) |> reconcile()
    end
  end

  defp act("filter", %{"value" => v}, s, _) when v in ~w(all review unresolved matched excluded),
    do: assign(s, filter: v, picked: nil)

  defp act("show-link", %{"key" => key}, s, a) do
    s = act("pick", %{"key" => key}, assign(s, filter: :all), %{a | picked: nil})

    if s.assigns.picked == key && is_binary(key),
      do: push_event(s, "import-link", %{key: key}),
      else: s
  end

  defp act("pick", %{"key" => key}, s, a) do
    case Enum.find(a.rows, &(&1.key == key && &1.match != :excluded)) do
      nil ->
        s

      row ->
        assign(s,
          picked: if(a.picked == key, do: nil, else: key),
          query: "",
          all_stores: false,
          draft: nil,
          selected: a.known[key] || if(length(row.candidates) == 1, do: hd(row.candidates))
        )
    end
  end

  defp act("find", %{"q" => q} = p, s, _) when is_binary(q) and byte_size(q) <= 200,
    do: assign(s, query: q, all_stores: p["all_stores"] == "yes", selected: nil, draft: nil)

  defp act("choose", %{"id" => id}, s, a) when is_map_key(a.foods, id),
    do: assign(s, selected: id, draft: nil)

  defp act("link", %{"key" => key} = p, s, %{picked: key} = a) do
    row = Enum.find(a.rows, &(&1.key == key))

    if row && a.selected do
      confirmation =
        case p["pack_confirmed"] do
          "one" when a.receipt_scan -> :one_per_line
          "yes" -> true
          _ -> false
        end

      result =
        Imports.link(
          a.doc.body,
          a.ref,
          row,
          a.foods[a.selected],
          a.store,
          p["remember"] == "yes",
          confirmation
        )

      persist(s, result, "Scheda collegata. Scorte invariate.")
    else
      put_flash(s, :error, "Prima scegli una scheda.")
    end
  end

  defp act("lookup", %{"key" => key}, s, %{picked: key} = a) do
    row = Enum.find(a.rows, &(&1.key == key))
    code = row && row.product["barcode"]
    if Barcode.normalize(code), do: work(s, :lookup, fn -> Barcode.lookup(code) end), else: s
  end

  defp act("manual", %{"key" => key}, s, %{picked: key} = a) do
    row = Enum.find(a.rows, &(&1.key == key))

    if row && row.match != :excluded do
      draft =
        Map.merge(row.product, row.product["per_100_g"] || %{})
        |> Map.put("source", "Etichetta personale")

      assign(s, draft: draft)
    else
      s
    end
  end

  defp act(
         "create",
         %{"key" => key, "confirmed" => "yes"} = p,
         s,
         %{picked: key, draft: draft} = a
       )
       when is_map(draft) do
    row = Enum.find(a.rows, &(&1.key == key))

    with true <-
           not is_nil(row) && row.match != :excluded && is_binary(p["name"]) &&
             Enum.all?(Map.values(p), &is_binary/1),
         {:ok, food} <- Product.from_form(p, draft),
         false <-
           Discovery.Screen.known?(Discovery.Screen.known(a.foods), Map.delete(food, "source")),
         b = put_in(a.doc.body, ["foods", food["id"]], food),
         {:ok, next} <- Imports.link(b, a.ref, row, food, a.store, false, true) do
      persist(
        s,
        {:ok, next},
        "Scheda personale creata e collegata. Non verrà suggerita automaticamente."
      )
    else
      true -> put_flash(s, :error, "Scheda già presente. Cerca il prodotto nel catalogo.")
      {:error, msg} -> put_flash(s, :error, msg)
      _ -> put_flash(s, :error, "Controlla la scheda.")
    end
  end

  defp act("stage", %{"stock" => p}, s, a) do
    case Imports.changes(a.inventory, p, a.receipt_scan) do
      {:ok, changes} -> assign(s, pending: changes)
      {:error, msg} -> put_flash(s, :error, msg)
    end
  end

  defp act("back", _, s, _), do: assign(s, pending: nil)

  defp act("apply", %{"confirm" => "yes"} = p, s, %{pending: pending} = a) when is_map(pending) do
    persist(
      s,
      Imports.apply_changes(a.doc.body, a.ref, a.rows, pending, p["distinct"] == "yes", a.file),
      "Scorte aggiornate. Puoi annullare il movimento nello storico."
    )
  end

  defp act(_, _, s, _), do: put_flash(s, :error, "Controlla i dati e riprova.")

  defp batch_opts(p, a),
    do: %{
      store: p["store"] || a.store,
      date: p["date"] || a.date,
      distinct: p["distinct"] == "yes",
      expenses: Map.keys(a.expenses),
      choices: a.choices,
      others: a.others
    }

  defp upload(name, entry, s) do
    a = s.assigns

    cond do
      !entry.done? ->
        {:noreply, s}

      a.busy || a.file || (name == :photo && is_nil(a.method)) ||
          Auth.kitchen(a.session) != {:ok, a.scope} ->
        {:noreply, cancel_upload(s, name, entry.ref)}

      true ->
        data = consume_uploaded_entry(s, entry, fn %{path: path} -> {:ok, File.read(path)} end)

        next =
          case data do
            {:ok, bytes} when name == :review ->
              preview(clear_flash(s), Review.parse(bytes), :json)

            {:ok, bytes} ->
              %{scope: scope, mode: mode, method: method} = a

              digest = :crypto.hash(:sha256, bytes)

              if method == :vision and digest != a.photo_digest do
                s
                |> assign(method: nil, photo_read: false, photo_digest: nil)
                |> put_flash(:error, "Il ritaglio è cambiato. Ripeti la lettura locale.")
              else
                s
                |> assign(method: nil, photo_digest: digest)
                |> clear_flash()
                |> work(method, fn ->
                  if method == :local,
                    do: scan(bytes, mode),
                    else: Vision.read(scope, bytes, mode)
                end)
              end

            _ ->
              put_flash(s, :error, "File non leggibile.")
          end

        {:noreply, next}
    end
  end

  defp scan(bytes, mode) do
    with {:ok, image} <- Dispensa.Imports.Jpeg.clean(bytes) do
      read_image(image, mode)
    else
      _ -> {:error, "Immagine non valida. Seleziona un altro ritaglio."}
    end
  end

  defp read_image(bytes, mode) do
    path = Plug.Upload.random_file!("scan-")

    try do
      File.chmod!(path, 0o600)
      File.write!(path, bytes)
      Scan.read(path, mode)
    after
      File.rm(path)
    end
  end

  defp work(s, kind, fun), do: s |> assign(busy: kind) |> start_async(kind, fun)
  @impl true
  def handle_async(kind, outcome, s) do
    a = s.assigns

    s =
      assign(s,
        busy: nil,
        photo_read: a.photo_read || kind == :local,
        vision: Vision.available?(a.scope)
      )

    next =
      case outcome do
        {:ok, {:ok, draft}} when kind == :lookup ->
          assign(s, draft: draft)

        {:ok, {:ok, %{text: text, codes: codes} = result}} ->
          extra =
            if a.mode == :shelf, do: Enum.reject(codes, &String.contains?(text, &1)), else: []

          previous = if a.mode == :shelf, do: a.previous_text, else: ""
          combined = Enum.join([previous, text | extra], "\n") |> String.trim()

          # A consented re-read uses the very same crop and may omit the
          # retailer. A different photo must not inherit that hint.
          s =
            if kind == :local,
              do: assign(s, photo_store: result[:store_hint], store_override: nil),
              else: s

          s = transcription(s, combined)

          if a.mode == :receipt do
            push_event(s, "scan-ready", %{})
          else
            put_flash(
              s,
              :info,
              "Lettura completata. Verifica e correggi le righe prima di proseguire."
            )
          end

        {:ok, {:error, msg}} when is_binary(msg) ->
          put_flash(s, :error, msg)

        _ ->
          put_flash(s, :error, "Lettura non riuscita. Riprova o trascrivi le righe.")
      end

    {:noreply, next}
  end

  defp transcription(s, text) do
    check =
      if s.assigns.mode == :receipt and String.trim(text) != "" do
        case Scan.document(text, [], :receipt) do
          {:ok, doc} -> Map.put(receipt_check(doc), :store, doc["receipt"]["store_hint"])
          {:error, msg} -> %{valid?: false, message: msg}
        end
      end

    assign(s, text: text, check: check)
  end

  defp receipt_check(doc) do
    %{valid?: valid?, paid: paid} = Review.totals(doc)
    receipt = doc["receipt"]
    printed = receipt["total_cents"]
    rows = receipt["lines"]

    msg =
      cond do
        valid? ->
          discounts = Enum.count(rows, &(&1["discount_cents"] > 0))

          "#{plural(length(rows), "riga", "righe")} · #{plural(discounts, "riga scontata", "righe scontate")} · #{money(paid)}"

        is_nil(printed) ->
          "Manca il totale stampato. Includilo nel ritaglio o scrivilo dopo TOTALE."

        true ->
          "Le righe sommano #{money(paid)}. Totale letto #{money(printed)}. La differenza è di #{money(abs(paid - printed))}."
      end

    %{valid?: valid?, message: msg}
  end

  defp plural(1, one, _), do: "1 #{one}"
  defp plural(n, _, many), do: "#{n} #{many}"

  defp purchase_label(item) do
    r = item["receipt"]
    store = if r["store"] in [nil, ""], do: "Supermercato non indicato", else: r["store"]
    Enum.join([store, r["date"] || "Senza data"], " · ")
  end

  attr :store, :string, required: true
  attr :required, :boolean, default: false

  defp store_select(assigns) do
    ~H"""
    <select name="store" required={@required}>
      <option value="">Scegli supermercato</option>
      <option :for={store <- Stores.retailers()} value={store} selected={@store == store}>
        {store}
      </option>
    </select>
    """
  end

  defp purchase(%{packages: n, paid: paid}) when is_integer(n),
    do: "#{plural(n, "pezzo", "pezzi")} · #{money(paid)}"

  defp purchase(%{lines: [line | _] = rows, paid: paid}) do
    case {length(rows), Enum.all?(rows, &(&1["paid_cents"] == line["paid_cents"]))} do
      {1, _} -> "1 riga · #{money(paid)}"
      {n, true} -> "#{n} × #{money(line["paid_cents"])} = #{money(paid)}"
      {n, false} -> "#{n} righe · #{money(paid)}"
    end
  end

  defp money(nil), do: "—"

  defp money(cents),
    do: "#{div(cents, 100)},#{String.pad_leading(to_string(rem(cents, 100)), 2, "0")} €"

  defp matches(row, a) do
    if String.trim(a.query) == "" do
      Enum.map(row.candidates, &a.foods[&1])
    else
      store = if !a.all_stores && row.lines != [], do: a.store
      Review.search(a.foods, a.query, store, row.candidates)
    end
  end

  defp label(:likely), do: "Probabile"
  defp label(:barcode), do: "Stesso codice"
  defp label(:alias), do: "Abbreviazione nota"
  defp label(:uncertain), do: "Da confrontare"
  defp label(:suggestion), do: "Da confermare"
  defp label(:none), do: "Da identificare"
  defp label(:excluded), do: "Solo spesa"

  defp visible?(r, "review", known),
    do: !known[r.key] && r.match in [:none, :uncertain, :suggestion]

  defp visible?(row, filter, known), do: filter in [:all, "all", category(row, known)]
  defp category(%{match: :excluded}, _), do: "excluded"
  defp category(r, known), do: if(known[r.key], do: "matched", else: "unresolved")

  defp pack_label(f),
    do: if(f["pack"], do: "#{fmt(f["pack"])} #{f["unit"]}", else: "formato da verificare")

  defp option_label(food, store) do
    [food["brand"], pack_label(food), Stores.shop(food, [store])]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.join(" · ")
  end

  defp lines(assigns) do
    assigns = assign_new(assigns, :others, fn -> %{} end)

    ~H"""
    <div :for={l <- @receipt["lines"]} class="imp-line">
      <span>
        {l["position"]}. {l["raw"]}<small :if={l["discount_cents"] > 0}>{money(l["gross_cents"])} − {money(l["discount_cents"])}</small>
        <small :if={@others[l["key"]]}> · Per altri</small>
      </span>
      <b>{money(l["paid_cents"])}</b>
    </div>
    """
  end

  defp compare(assigns) do
    ~H"""
    <small>Valori per 100 g o ml. Il trattino indica un dato mancante.</small>
    <div class="imp-compare"><b>Campo</b><b>Importato</b><b>Catalogo</b></div>
    <div
      :for={v <- Review.comparison(@product, @food)}
      class={["imp-compare", v.status == :conflict && "imp-alert"]}
    >
      <span>{v.field}</span><span>{v.incoming || "—"}</span><span>{v.catalog || "—"}</span>
    </div>
    <small :if={@food}>Fonte della scheda · {@food["source"]}</small>
    """
  end

  defp personal(assigns) do
    ~H"""
    <form phx-submit="create" id="personal">
      <input type="hidden" name="key" value={@row.key} />
      <h3>Scheda privata</h3>
      <small>Verifica i valori per 100 g o ml. Non sarà inclusa nelle proposte automatiche.</small>
      <small :if={@draft["reason"]}>{@draft["reason"]}</small>
      <label>
        Nome<input name="name" value={@draft["name"]} required minlength="2" maxlength="90" />
      </label>
      <label>Marca<input name="brand" value={@draft["brand"]} maxlength="80" /></label>
      <div class="fields">
        <label>
          Negozio<select name="store"><option
              :for={v <- ["Altro" | Stores.retailers()]}
              selected={v == @draft["store"]}
            >{v}</option></select>
        </label>
        <label>
          Unità<select name="unit" required><option value="">Scegli</option><option
              :for={u <- ~w(g ml)}
              selected={u == @draft["unit"]}
            >{u}</option></select>
        </label>
        <label :for={
          {k, v} <- [
            {"pack", "Formato utile"},
            {"kcal", "kcal"},
            {"protein", "Proteine"},
            {"carbs", "Carboidrati"},
            {"fat", "Grassi"},
            {"sugars", "Zuccheri"},
            {"fiber", "Fibre"},
            {"saturated", "Saturi"},
            {"salt", "Sale"}
          ]
        }>
          {v}
          <input
            name={k}
            value={@draft[k]}
            inputmode="decimal"
            required={k in ~w(kcal protein carbs fat)}
          />
        </label>
      </div>
      <label>
        Ingredienti<textarea name="ingredients" maxlength="3000">{@draft["ingredients"]}</textarea>
      </label>
      <label class="check">
        <input type="checkbox" name="gluten" value="yes" checked={@draft["gluten"] == true} />Contiene glutine
      </label>
      <label class="check">
        <input type="checkbox" name="confirmed" value="yes" required />Ho controllato la confezione e i valori.
      </label>
      <button class="primary">Salva e collega solo per me</button>
    </form>
    """
  end
end
