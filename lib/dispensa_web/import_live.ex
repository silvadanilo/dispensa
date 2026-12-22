defmodule DispensaWeb.ImportLive do
  use Phoenix.LiveView
  import DispensaWeb.Display, only: [icon: 1, fmt: 1, flash_banner: 1]
  alias Dispensa.{AiAccess, Barcode, Costs, Discovery, Imports, Kitchen, Product, Stores}
  alias Dispensa.Imports.{Batch, Identities, Resume, Review, Scan, Vision}
  alias DispensaWeb.{Auth, ReceiptSearch}
  alias Dispensa.Imports.Recovery

  @impl true
  def mount(_params, _session, s) do
    if connected?(s), do: Discovery.subscribe()
    scope = s.assigns.scope
    snapshot = Discovery.snapshot()

    s =
      s
      |> assign(
        page_title: "Importa",
        catalog: snapshot,
        public_index: Recovery.index(snapshot)
      )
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
  end

  defp reset(s) do
    s
    |> ReceiptSearch.clear()
    |> assign(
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
      remember: %{},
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

    identities = Recovery.identities(s.assigns.catalog, foods)
    doc = %{doc | body: Identities.resolve(doc.body, foods)}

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
      identities: identities,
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

    rows = Identities.prepare(rows, a.identities, Imports.aliases(b), store)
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
      remember: Map.filter(a.remember, fn {key, id} -> choices[key] == id end),
      expenses: expenses,
      others: others,
      batch_token: token,
      similar: Imports.similar(b, a.ref, a.file, rows),
      inventory: inventory,
      pending: nil
    )
    |> ReceiptSearch.refresh()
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
      remember: %{},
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
  def handle_event("prepare", params, s) do
    s = clear_flash(s)
    a = s.assigns

    cond do
      not is_nil(a.busy) or not is_nil(a.file) ->
        {:reply, %{ok: false}, s}

      match?(%{"method" => "local"}, params) ->
        {:reply, %{ok: true}, assign(s, method: :local, previous_text: a.text)}

      match?(%{"method" => "vision", "consent" => true}, params) and a.photo_read and a.vision ->
        {:reply, %{ok: true}, assign(s, method: :vision)}

      true ->
        {:reply, %{ok: false}, s}
    end
  end

  def handle_event(event, params, s) do
    {:noreply, act(event, params, clear_flash(s), s.assigns)}
  end

  defp act("dismiss", _, s, _), do: s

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

  defp act("online", %{"enabled" => enabled}, s, a) when enabled in ["yes", "no"] do
    body = Map.put(a.doc.body, "receipt_search", enabled == "yes")

    case Kitchen.save(a.doc, body) do
      {:ok, doc} ->
        s |> assign(doc: doc) |> reconcile()

      :stale ->
        s
        |> reload(Kitchen.load(a.scope))
        |> reconcile()
        |> put_flash(:error, "Impostazioni cambiate. Ricontrolla la ricerca online.")

      _ ->
        put_flash(s, :error, "Impossibile salvare la preferenza.")
    end
  end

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

  defp act("text", %{"text" => text}, s, _) when is_binary(text) and byte_size(text) <= 64000,
    do: transcription(s, text)

  defp act("analyze", %{"text" => text}, s, %{file: nil} = a)
       when is_binary(text) and byte_size(text) <= 64000 do
    result =
      with {:ok, doc} <- Scan.document(text, [], a.mode), do: Review.parse(Jason.encode!(doc))

    s |> transcription(text) |> preview(result, :scan)
  end

  defp act("correct", _, s, %{source: :scan}),
    do:
      s
      |> ReceiptSearch.clear()
      |> assign(file: nil, method: nil, photo_read: false, pending: nil)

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
    s =
      if a.receipt_scan and p["batch_token"] == a.batch_token and is_list(p["keys"] || []) and
           is_map(p["remember"] || %{}) do
        enabled = for q <- a.quick, q.key in (p["keys"] || []), key <- q.keys, do: key
        skipped = Enum.map(a.quick, & &1.key) -- (p["keys"] || [])
        assign(s, skipped: skipped, remember: Map.take(p["remember"] || %{}, enabled))
      else
        s
      end

    if p["store"] in (Stores.retailers() ++ [""]) && is_binary(p["date"]) &&
         byte_size(p["date"]) <= 10 && !a.item["receipt"] do
      store_changed? = p["store"] != a.store
      date_changed? = p["date"] != a.date

      if store_changed? or date_changed? do
        s =
          if store_changed?,
            do:
              assign(s,
                picked: nil,
                selected: nil,
                draft: nil,
                all_stores: false,
                choices: %{},
                store_override: if(p["store"] == "", do: nil, else: p["store"])
              ),
            else: s

        s
        |> assign(store: p["store"], date: p["date"])
        |> reconcile()
      else
        s
      end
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

  defp act("set-date", %{"ref" => ref, "date" => date}, s, %{ref: ref, receipt_scan: true} = a) do
    persist(
      s,
      Imports.set_date(a.doc.body, ref, date),
      "Data salvata. Scorte invariate."
    )
  end

  defp act("forget-alias", %{"alias" => key}, s, a) do
    persist(
      s,
      Imports.forget_alias(a.doc.body, key),
      "Abbreviazione rimossa."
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

  defp act("show-missing", _, s, a) do
    case Enum.find(a.rows, &a.leads[&1.key]) do
      nil ->
        s

      row ->
        s
        |> assign(filter: "missing", picked: nil)
        |> then(fn socket ->
          act("pick", %{"key" => row.key}, socket, socket.assigns)
        end)
        |> push_event("import-link", %{key: row.key})
    end
  end

  defp act("filter", %{"filter" => v}, s, _)
       when v in ~w(all review unresolved matched excluded missing),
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
          selected:
            a.known[key] ||
              case {row.candidates, row.identities} do
                {[], [id]} -> id
                {[id], []} -> id
                {_, [id | _]} when row.match == :identity -> id
                _ -> nil
              end
        )
    end
  end

  defp act("find", %{"q" => q} = p, s, _) when is_binary(q) and byte_size(q) <= 200,
    do: assign(s, query: q, all_stores: p["all_stores"] == "yes", selected: nil, draft: nil)

  defp act("choose", %{"id" => id}, s, a) when is_map_key(a.foods, id),
    do: assign(s, selected: id, draft: nil)

  defp act("choose-identity", %{"key" => key, "id" => id}, s, %{picked: key} = a) do
    row = Enum.find(a.rows, &(&1.key == key))

    if row && Enum.any?(identity_matches(row, a), &(&1["id"] == id)),
      do: assign(s, selected: id, draft: nil),
      else: put_flash(s, :error, "Controlla il prodotto e il supermercato.")
  end

  defp act(
         "link-identity",
         %{"key" => key, "identity" => id, "token" => token} = p,
         s,
         %{picked: key, selected: id, batch_token: token} = a
       ) do
    with true <- a.total.valid?,
         %{} = row <- Enum.find(a.rows, &(&1.key == key)),
         %{} = item <- a.identities[id],
         true <- Identities.allowed?(row, item, a.store),
         true <- Enum.any?(identity_matches(row, a), &(&1["id"] == id)),
         {:ok, body} <- record_for_identity(a, p),
         {:ok, _} = result <-
           Imports.link(body, a.ref, row, item, a.store, p["remember"] == "yes") do
      s
      |> assign(filter: :all)
      |> persist(
        result,
        "Prodotto collegato allo scontrino. Scorte e valori nutrizionali invariati."
      )
    else
      {:error, msg} -> put_flash(s, :error, msg)
      _ -> put_flash(s, :error, "La proposta è cambiata. Verifica di nuovo il prodotto.")
    end
  end

  defp act("draft", %{"key" => key, "identity" => id}, s, %{picked: key, selected: id} = a)
       when is_map_key(a.identities, id) do
    row = Enum.find(a.rows, &(&1.key == key))
    item = a.identities[id]

    if row && !item["receipt_only"] && Identities.allowed?(row, item, a.store) do
      incoming =
        Enum.find(get_in(a.leads, [key, :drafts]) || [], &(Recovery.identity_id(&1) == id))

      label =
        Map.take(
          incoming || %{},
          ~w(kcal protein carbs fat fiber saturated sugars salt unit pack ingredients)
        )

      draft =
        (item["preview"] || %{})
        |> Map.merge(item)
        |> Map.merge(label)
        |> Map.put("store", a.store)

      assign(s, draft: draft)
    else
      put_flash(s, :error, "Controlla il prodotto e il supermercato.")
    end
  end

  defp act("link", %{"key" => key} = p, s, %{picked: key} = a) do
    row = Enum.find(a.rows, &(&1.key == key))

    if row && a.foods[a.selected] do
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

  defp act("search-name", %{"key" => key, "words" => words}, s, %{picked: key} = a)
       when is_binary(key) do
    terms = Recovery.manual(a.query)
    if words == Enum.join(terms, " "), do: ReceiptSearch.manual(s, key, terms), else: s
  end

  # Only a draft already held for this exact row can be opened. Lookups
  # arriving later may reorder the list, so an array index is insufficient.
  defp act("draft", %{"key" => key, "ref" => ref}, s, %{picked: key} = a) do
    drafts = get_in(a.leads, [key, :drafts]) || []

    case Enum.find(drafts, &(Review.fingerprint(&1) == ref)) do
      nil -> put_flash(s, :error, "Le proposte sono cambiate. Controlla la riga.")
      f -> assign(s, draft: f, selected: nil)
    end
  end

  defp act("cancel-draft", _, s, _), do: assign(s, draft: nil)

  defp act("pack-code", %{"key" => key, "ean" => ean}, s, %{picked: key, receipt_scan: true} = a)
       when is_binary(key) do
    row = Enum.find(a.rows, &(&1.key == key))
    code = Barcode.normalize(ean)

    cond do
      !row || row.match == :excluded || a.known[key] ->
        s

      !code ->
        put_flash(s, :error, "Controlla le cifre del codice a barre.")

      row.product["barcode"] && row.product["barcode"] != code ->
        put_flash(s, :error, "Il codice non corrisponde a quello del prodotto.")

      food = Enum.find_value(a.foods, fn {_, f} -> if f["barcode"] == code, do: f end) ->
        if a.store in Stores.retailers() && a.store not in Stores.outlets(food) && !a.all_stores do
          put_flash(
            s,
            :error,
            "Codice presente solo in un’altra catena. Per confrontarlo, seleziona «Cerca anche negli altri supermercati»."
          )
        else
          assign(s, query: code, selected: food["id"], draft: nil)
        end

      item = a.identities["raw-" <> code] ->
        if Identities.allowed?(row, item, a.store) do
          assign(s, query: code, selected: item["id"], draft: nil)
        else
          put_flash(s, :error, "Il prodotto in verifica non corrisponde al negozio o al formato.")
        end

      true ->
        store = a.store
        name = row.product["name"]

        work(s, :lookup, fn ->
          case Barcode.lookup(code) do
            {:ok, draft} ->
              {:ok, Map.put(draft, "store", store)}

            {:error, msg} ->
              {:ok,
               %{
                 "name" => name,
                 "barcode" => code,
                 "store" => store,
                 "source" => "Etichetta personale",
                 "reason" => msg
               }}
          end
        end)
    end
  end

  defp act("lookup", %{"key" => key}, s, %{picked: key} = a) do
    row = Enum.find(a.rows, &(&1.key == key))
    code = row && row.product["barcode"]
    store = if a.store == "", do: row && row.product["store"], else: a.store

    if Barcode.normalize(code) do
      work(s, :lookup, fn ->
        case Barcode.lookup(code) do
          {:ok, draft} when is_binary(store) and store != "" ->
            {:ok, Map.put(draft, "store", store)}

          other ->
            other
        end
      end)
    else
      s
    end
  end

  defp act("manual", %{"key" => key}, s, %{picked: key} = a) do
    row = Enum.find(a.rows, &(&1.key == key))

    if row && row.match != :excluded do
      draft =
        Map.merge(row.product, row.product["per_100_g"] || %{})
        |> Map.put("source", "Etichetta personale")
        |> Map.put("store", if(a.store == "", do: row.product["store"], else: a.store))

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
         candidate =
           if(
             Discovery.NameSearch.page_reference?(food) or
               not is_nil(Recovery.identity_id(food)),
             do: food,
             else: Map.delete(food, "source")
           ),
         false <- Discovery.Screen.known?(Discovery.Screen.known(a.foods), candidate),
         :ok <- identity_store(draft, a.store, food),
         b = put_in(a.doc.body, ["foods", food["id"]], food),
         b = Identities.resolve(b, %{food["id"] => food}),
         :ok <- remember_store(p, a.store, food),
         pack_mode = if(Imports.uncounted?(row), do: :one_per_line, else: true),
         {:ok, next} <-
           Imports.link(b, a.ref, row, food, a.store, p["remember"] == "yes", pack_mode) do
      persist(
        s,
        {:ok, next},
        "Scheda privata collegata. Le scorte sono invariate."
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

  defp record_for_identity(%{item: %{"receipt" => receipt}} = a, _) when is_map(receipt),
    do: {:ok, a.doc.body}

  defp record_for_identity(a, p) do
    opts = batch_opts(Map.take(p, ["distinct"]), a)
    Batch.record(a.doc.body, a.ref, a.file, a.rows, opts)
  end

  defp identity_store(%{"id" => "raw-" <> _}, store, food),
    do: remember_store(%{"remember" => "yes"}, store, food)

  defp identity_store(_, _, _), do: :ok

  defp remember_store(%{"remember" => "yes"}, store, food) do
    if store in Stores.retailers() and store == food["store"],
      do: :ok,
      else: {:error, "Per ricordare la scelta, verifica il supermercato sulla scheda."}
  end

  defp remember_store(_, _, _), do: :ok

  defp batch_opts(p, a),
    do: %{
      store: p["store"] || a.store,
      date: p["date"] || a.date,
      distinct: p["distinct"] == "yes",
      expenses: Map.keys(a.expenses),
      choices: a.choices,
      remember: Map.get(p, "remember", %{}),
      others: a.others
    }

  defp upload(name, entry, s) do
    a = s.assigns

    cond do
      !entry.done? ->
        {:noreply, s}

      a.busy || a.file || (name == :photo && is_nil(a.method)) ||
          not Auth.session_alive?(a.auth) ->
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
                    else: AiAccess.run(fn -> Vision.read(scope, bytes, mode) end)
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
      _ -> {:error, :invalid_image}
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
  def handle_async({:receipt_search, _, _} = tag, outcome, s),
    do: {:noreply, ReceiptSearch.finish(s, tag, outcome)}

  def handle_async(kind, outcome, s) do
    a = s.assigns

    local_ran? =
      kind == :local and not match?({:ok, {:error, :busy}}, outcome) and
        not match?({:ok, {:error, :invalid_image}}, outcome)

    s =
      assign(s,
        busy: nil,
        photo_read: a.photo_read || local_ran?,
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
            s
            |> push_event("scan-done", %{})
            |> put_flash(
              :info,
              "Lettura completata. Verifica e correggi le righe prima di proseguire."
            )
          end

        {:ok, {:error, :busy}} ->
          s
          |> push_event("scan-done", %{})
          |> put_flash(:error, "È già in corso una scansione. Riprova tra pochi secondi.")

        {:ok, {:error, :invalid_image}} ->
          s
          |> push_event("scan-done", %{})
          |> put_flash(:error, "Immagine non valida. Seleziona un altro ritaglio.")

        {:ok, {:error, msg}} when is_binary(msg) ->
          s
          |> push_event("scan-done", %{})
          |> put_flash(:error, msg)

        _ ->
          s
          |> push_event("scan-done", %{})
          |> put_flash(:error, "Lettura non riuscita. Riprova o trascrivi le righe.")
      end

    {:noreply, next}
  end

  @impl true
  def handle_info({:next_search, tag}, s), do: {:noreply, ReceiptSearch.resume(s, tag)}

  def handle_info(:catalog_changed, s) do
    snapshot = Discovery.snapshot()

    s =
      s
      |> assign(catalog: snapshot, public_index: Recovery.index(snapshot))
      |> reload(s.assigns.doc)

    {:noreply, if(s.assigns.file, do: reconcile(s), else: s)}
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

    %{valid?: valid?, message: msg, date: receipt["date"]}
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

  defp identity_matches(row, a) do
    cond do
      row.lines == [] or a.store not in Stores.retailers() or row.match == :excluded ->
        []

      String.trim(a.query) == "" ->
        [a.known[row.key] | row.identities]
        |> Enum.uniq()
        |> Enum.map(&a.identities[&1])
        |> Enum.reject(&is_nil/1)

      true ->
        Review.search(a.identities, a.query, a.store, row.identities)
    end
    |> Enum.filter(&Identities.allowed?(row, &1, a.store))
  end

  # A local product may also be returned as an online draft. Offer one
  # selectable identity and keep richer label fields available on demand.
  defp extra_leads(nil, _), do: nil

  defp extra_leads(lead, ids) do
    drafts = Enum.reject(lead.drafts, fn f -> Recovery.identity_id(f) in ids end)
    if ids != [] && drafts == [] && lead.state == :done, do: nil, else: %{lead | drafts: drafts}
  end

  defp label(:identity), do: "Abbreviazione nota"
  defp label(:likely), do: "Probabile"
  defp label(:barcode), do: "Stesso codice"
  defp label(:alias), do: "Abbreviazione nota"
  defp label(:uncertain), do: "Da confrontare"
  defp label(:suggestion), do: "Da confermare"
  defp label(:none), do: "Da identificare"
  defp label(:excluded), do: "Solo spesa"

  defp visible?(r, "missing", known), do: !known[r.key] && r.match == :none

  defp visible?(r, "review", known),
    do: !known[r.key] && r.match in [:none, :uncertain, :suggestion]

  defp visible?(row, filter, known), do: filter in [:all, "all", category(row, known)]
  defp category(%{match: :excluded}, _), do: "excluded"
  defp category(r, known), do: if(known[r.key], do: "matched", else: "unresolved")

  defp pack_label(%{"pack_estimated" => true} = f), do: "circa #{fmt(f["pack"])} #{f["unit"]}"

  defp pack_label(f),
    do: if(f["pack"], do: "#{fmt(f["pack"])} #{f["unit"]}", else: "formato da verificare")

  defp option_label(food, store) do
    [food["brand"], pack_label(food), Stores.shop(food, [store])]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.join(" · ")
  end

  defp identity_status(%{"receipt_only" => true} = f), do: "Solo scontrino · " <> f["reason"]
  defp identity_status(_), do: "Scheda da completare"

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

  defp online_control(assigns) do
    ~H"""
    <div class="imp-web">
      <button
        type="button"
        class="imp-toggle"
        id="receipt-online"
        role="switch"
        aria-checked={to_string(@enabled)}
        phx-click="online"
        phx-value-enabled={if @enabled, do: "no", else: "yes"}
        disabled={@busy != nil}
      >
        <span>Ricerca online dei prodotti mancanti</span><span>{if @enabled, do: "Attiva", else: "Disattivata"}</span>
      </button>
      <small>
        Se attiva, Dispensa invia a Open Food Facts il supermercato e fino a quattro parole del prodotto. Foto, prezzi e scontrino restano privati. La scelta vale anche per le prossime spese.
      </small>
    </div>
    """
  end

  defp recovery(assigns) do
    ~H"""
    <div :if={@lead && @lead.drafts != []} class="imp-leads">
      <strong>Possibili prodotti {@store}</strong>
      <small>Apri una bozza e confronta la confezione prima di salvarla.</small>
      <button
        :for={f <- @lead.drafts}
        type="button"
        class="imp-option"
        phx-click="draft"
        phx-value-key={@row.key}
        phx-value-ref={Review.fingerprint(f)}
      >
        {f["name"]}
        <small>
          {option_label(f, @store)}
          <span :if={f["barcode"]}>· EAN …{String.slice(f["barcode"], -4, 4)}</span>
        </small>
        <small>{source_label(f["source"])}</small>
      </button>
    </div>
    <p :if={@lead && @lead.state == :done && @lead.drafts == []} class="imp-note">
      Nessuna corrispondenza sicura per {@store}. Prova con il codice sulla confezione.
    </p>
    <p :if={@lead && @lead.state == :unavailable} class="imp-note">
      Ricerca non disponibile. Riprova più tardi o controlla il codice.
    </p>
    <details id={"code-panel-#{@row.key}"}>
      <summary>Controlla il codice della confezione</summary>
      <form phx-submit="pack-code" id={"pack-code-#{@row.key}"}>
        <input type="hidden" name="key" value={@row.key} />
        <div id={"pack-scan-#{@row.key}"} phx-hook="PackScan" phx-update="ignore">
          <label>
            Codice a barre<input
              type="text"
              name="ean"
              inputmode="numeric"
              required
              maxlength="20"
              autocomplete="off"
            />
          </label>
          <label hidden data-scan-label>
            Leggi il codice da una foto<input
              type="file"
              accept="image/*"
              capture="environment"
              hidden
            />
          </label>
          <small data-scan-status role="status"></small>
        </div>
        <small>
          La foto resta sul dispositivo. Se il codice manca nel catalogo, solo il codice viene inviato a Open Food Facts.
        </small>
        <button class="secondary" disabled={@busy != nil}>
          {if @busy == :lookup, do: "Cerco…", else: "Cerca codice"}
        </button>
      </form>
    </details>
    """
  end

  defp source_label("https://it.openfoodfacts.org/" <> _), do: "Open Food Facts"
  defp source_label("https://spesaveg.com/" <> _), do: "SpesaVeg"
  defp source_label("https://prezzodb.it/" <> _), do: "PrezzoDB · solo formato"
  defp source_label(_), do: "Da verificare"

  defp personal(assigns) do
    ~H"""
    <form phx-submit="create" id="personal">
      <input type="hidden" name="key" value={@row.key} />
      <h3>Scheda privata</h3>
      <small>Verifica i valori per 100 g o ml. La scheda resta fuori dai menù automatici.</small>
      <small :if={@draft["barcode"]}>EAN {@draft["barcode"]}</small>
      <small :if={@draft["source"]}>Fonte · {@draft["source"]}</small>
      <small :if={@draft["reason"]} class="imp-alert">{@draft["reason"]}</small>
      <label>
        Nome<input name="name" value={@draft["name"]} required minlength="2" maxlength="90" />
      </label>
      <label>Marca<input name="brand" value={@draft["brand"]} maxlength="80" /></label>
      <div class="fields">
        <label>
          Negozio<select name="store"><option
              :for={v <- ["Altro" | Stores.retailers()]}
              value={v}
              selected={v == @draft["store"]}
            >{v}</option></select>
        </label>
        <label>
          Unità<select name="unit" required><option value="">Scegli</option><option
              :for={u <- ~w(g ml)}
              value={u}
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
      <details>
        <summary>Altri nutrienti per 100 g/ml (facoltativi)</summary>
        <div class="fields">
          <label
            :for={{k, label, unit} <- Dispensa.Nutrients.fields()}
            :if={k not in ~w(sugars fiber saturated salt)}
          >
            {label} ({unit}) <input name={k} value={@draft[k]} inputmode="decimal" />
          </label>
        </div>
      </details>
      <label>
        Ingredienti<textarea name="ingredients" maxlength="3000">{@draft["ingredients"]}</textarea>
      </label>
      <label class="check">
        <input type="checkbox" name="gluten" value="yes" checked={@draft["gluten"] == true} />Contiene glutine
      </label>
      <label class="check">
        <input type="checkbox" name="confirmed" value="yes" required />Ho controllato la confezione e i valori.
      </label>
      <label :if={@store in Stores.retailers() && @row.lines != []} class="check">
        <input type="checkbox" name="remember" value="yes" />Ricorda questa scelta per i prossimi scontrini {@store}
      </label>
      <button class="primary">Salva e collega solo per me</button>
      <button type="button" class="text-btn" phx-click="cancel-draft">Torna alle proposte</button>
    </form>
    """
  end
end
