defmodule DispensaWeb.ImportLive do
  use Phoenix.LiveView
  import DispensaWeb.Display, only: [icon: 1, fmt: 1, matches_text?: 2]
  alias Dispensa.{Barcode, Discovery, Imports, Kitchen, Product, Stores}
  alias Dispensa.Imports.{Review, Scan, Vision}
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
      selected: nil,
      filter: :all,
      inventory: [],
      pending: nil,
      draft: nil,
      known: %{},
      source: nil,
      new_purchase: false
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

    assign(s, doc: doc, foods: foods, history: history)
  end

  defp reconcile(%{assigns: %{file: nil}} = s), do: s

  defp reconcile(s) do
    a = s.assigns
    b = a.doc.body
    item = Imports.entry(b, a.ref)
    store = item["receipt"]["store"] || a.store
    rows = Review.rows(a.file, a.foods, Imports.aliases(b), store)
    inventory = Imports.inventory(b, a.ref, rows, a.foods)

    assign(s,
      rows: rows,
      store: store,
      item: item,
      known: item["links"] || %{},
      similar: Imports.similar(b, a.ref, a.file, rows),
      inventory: inventory,
      pending: nil
    )
  end

  defp preview(s, {:error, msg}, _), do: put_flash(s, :error, msg)

  defp preview(s, {:ok, file}, source) do
    receipt = file["receipt"]

    s
    |> assign(
      file: file,
      ref: Review.fingerprint(file),
      source: source,
      date: receipt["date"] || "",
      total: Review.totals(file),
      picked: nil,
      filter: :all,
      selected: nil,
      draft: nil,
      new_purchase: false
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
        |> put_flash(:info, msg)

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
  defp act("new-photo", _, s, _), do: assign(s, photo_read: false, photo_digest: nil, method: nil)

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

  defp act("receipt", p, s, a) do
    if p["store"] in (Stores.retailers() ++ [""]) && is_binary(p["date"]) &&
         byte_size(p["date"]) <= 10 do
      s
      |> assign(
        store: p["store"],
        date: p["date"],
        new_purchase: a.source == :scan && p["new"] == "yes"
      )
      |> reconcile()
    else
      s
    end
  end

  defp act("record", p, s, a) do
    result =
      Imports.record(
        a.doc.body,
        a.ref,
        a.file,
        a.rows,
        p["store"],
        p["date"],
        p["distinct"] == "yes"
      )

    persist(s, result, "Spesa registrata nello storico privato. Scorte invariate.")
  end

  defp act("filter", %{"value" => v}, s, _) when v in ~w(all review unresolved matched excluded),
    do: assign(s, filter: v, picked: nil)

  defp act("pick", %{"key" => key}, s, a) do
    case Enum.find(a.rows, &(&1.key == key && &1.match != :excluded)) do
      nil ->
        s

      row ->
        assign(s,
          picked: if(a.picked == key, do: nil, else: key),
          query: "",
          draft: nil,
          selected: a.known[key] || if(length(row.candidates) == 1, do: hd(row.candidates))
        )
    end
  end

  defp act("find", %{"q" => q}, s, _) when is_binary(q) and byte_size(q) <= 200,
    do: assign(s, query: q, selected: nil, draft: nil)

  defp act("choose", %{"id" => id}, s, a) when is_map_key(a.foods, id),
    do: assign(s, selected: id, draft: nil)

  defp act("link", %{"key" => key} = p, s, %{picked: key} = a) do
    row = Enum.find(a.rows, &(&1.key == key))

    if row && a.selected do
      confirmation =
        case p["pack_confirmed"] do
          "one" when a.source == :scan -> :one_per_line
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
    case Imports.changes(a.inventory, p, a.new_purchase) do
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

        {:ok, {:ok, %{text: text, codes: codes}}} ->
          extra =
            if a.mode == :shelf, do: Enum.reject(codes, &String.contains?(text, &1)), else: []

          previous = if a.mode == :shelf, do: a.previous_text, else: ""
          combined = Enum.join([previous, text | extra], "\n") |> String.trim()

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
          {:ok, doc} -> receipt_check(doc)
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
      a.foods
      |> Map.values()
      |> Enum.filter(&matches_text?(&1, a.query))
      |> Enum.sort_by(fn f ->
        {not String.starts_with?(
           String.downcase(f["name"]),
           String.downcase(String.trim(a.query))
         ), f["name"]}
      end)
      |> Enum.take(10)
    end
  end

  defp label(:likely), do: "Probabile"
  defp label(:barcode), do: "Stesso codice"
  defp label(:alias), do: "Abbreviazione nota"
  defp label(:uncertain), do: "Da confrontare"
  defp label(:none), do: "Da identificare"
  defp label(:excluded), do: "Solo spesa"

  defp visible?(%{match: match}, "review", _), do: match in [:none, :uncertain]
  defp visible?(row, filter, known), do: filter in [:all, "all", category(row, known)]
  defp category(%{match: :excluded}, _), do: "excluded"
  defp category(r, known), do: if(known[r.key], do: "matched", else: "unresolved")

  defp pack_label(f),
    do: if(f["pack"], do: "#{fmt(f["pack"])} #{f["unit"]}", else: "formato da verificare")

  defp lines(assigns) do
    ~H"""
    <div :for={l <- @receipt["lines"]} class="imp-line">
      <span>
        {l["position"]}. {l["raw"]}<small :if={l["discount_cents"] > 0}>{money(l["gross_cents"])} − {money(l["discount_cents"])}</small>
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
