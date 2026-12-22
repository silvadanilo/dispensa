defmodule Dispensa.Imports.Scan do
  @moduledoc """
  Editable, private transcript shared by local OCR, optional vision and manual input.

  Receipt amounts are line totals. An explicit "2x" prefix identifies a quantity.
  Each discount goes on the next line, before the next item. On shelves, enter
  "2x Name | Brand | GTIN", with both trailing fields optional. The same shelf
  observed from several angles contributes a lower bound, never a sum.
  """
  alias Dispensa.Barcode
  alias Dispensa.Imports.{DigitalReceipt, LocalImage, ReceiptDate, ReceiptLabels}

  @invalid "Controlla le righe e le quantità. Usa una riga per ogni articolo."
  @empty "Non ho trovato articoli leggibili. Ritaglia meglio la foto o trascrivili a mano."
  @sensitive ~r/\b(?:
    cart[ae]\s+(?:di\s+credito|fedelt[àa]|bancomat|pagamento|prepagat\w*|elettronic\w*|debito|club|spesa)|
    tessera|bancomat|visa|mastercard|conto|fedelt[àa]|punti|elettronico|pagamento|
    contanti?|codice|cliente|cass[ai]\s+\d+|cassier[ae]|operatore|documento|transazione|autorizzazione|
    resto|bonifico|pos|iban|pin\s*(?:[:#]|\d)|cvc|cvv|telefono|tel|lotteria|fiscale|indirizzo|
    (?:via|viale|piazza)\s+(?:[\p{L}'’.]+\s+){1,4}\d+(?![.,]\d\d\b)|
    mail|p[.]?\s*iva|partita|srl|s[.]p[.]a|www|https?|cod[.]?\s*fisc|nome|cognome|
    accumulo|saldo|numero
  )\b|[@#]|\*{2,}|(?:[0-9][ .-]*){7}|[A-Z]{6}\d\d[A-Z]\d\d[A-Z]\d{3}[A-Z]/iux
  @end_items ~r/^(?:valore sconti|sub[ -]?totale|di cui iva|l[i1]d[l1i] pay|sconto a pagare|importo pagato)\b/iu
  @summary ~r/^(?:di cui|iva|imponibile|totale (?:sconti|risparmio|iva|buoni)|importo|articoli(?! da cucina\b)|risparmio|prezzo|aliquota|coupon|descrizione)\b/iu
  @total ~r/^tot(?:ale)?(?:\b|\.)/iu
  @discount ~r/^(?:scont[oi]|abbuono|riduzione)\b/iu
  @promo ~r/^promozione\b/iu
  @discount_noise ~r/^(?:[^\p{L}\d]*\p{L}{0,3}[^\p{L}\d]*)?(?:s[ceg]ont[oi0]|[a-z0-9]{1,7}[o0]nt[o0]\s+val[o0]re)\b/iu
  @non_food ~r/^(?:shopper|bust[ae] (?:bio|spesa)|sacchett[oi] (?:bio|spesa)|articoli da cucina$)\b/iu
  @money ~r/^(.*?)\s+(?:€\s*)?([-−–]?)\s*(\d{1,6})[,.](\d\d)([-−–]?)\s*(?:€|eur|[a-z]|\d{1,2}(?:[.,]00)?%)?$/iu

  def read(path, mode) when is_binary(path) and mode in [:shelf, :receipt] do
    with {:ok, result} <- LocalImage.read(path, mode) do
      text = sanitize(result.text, mode)

      if text == "" and result.codes == [],
        do: {:error, @empty},
        else: {:ok, %{result | text: text}}
    end
  end

  # Photos can include a loyalty card, an address or payment details.
  # Only return recognisable rows for editing, never the raw OCR stream.
  def sanitize(text, mode)
      when is_binary(text) and byte_size(text) <= 64_000 and mode in [:receipt, :shelf] do
    if String.valid?(text) do
      input = lines(text)

      digital =
        mode == :receipt and (DigitalReceipt.layout?(text) or DigitalReceipt.vat_prices?(input))

      input =
        if digital,
          do: input |> ReceiptDate.normalize_title() |> DigitalReceipt.normalize(),
          else: input

      input
      |> Enum.map_reduce(:start, fn line, state ->
        case {parse(line, mode), state} do
          {{:date, d}, _} -> {{:date, d}, state}
          {_, :footer} -> {nil, :footer}
          {{:total, amount}, _} -> {"TOTALE " <> euros(amount), :footer}
          {_, :summary} -> {nil, :summary}
          {:summary, _} when digital -> {nil, :summary}
          {:check_quantity, _} -> {"VERIFICA QUANTITÀ", :item}
          {:check_item, _} -> {"VERIFICA ARTICOLO", :item}
          {{:discount, amount}, :item} -> {"SCONTO -" <> euros(amount), :item}
          # Never move a discount across an unreadable or filtered row.
          {{:discount, amount}, _} -> {"VERIFICA ARTICOLO\nSCONTO -" <> euros(amount), :start}
          {{:check_discount, amount}, _} -> {"VERIFICA SCONTO " <> euros(amount), :start}
          {{:item, raw, amount}, _} -> {raw <> " " <> euros(amount), :item}
          {{:label, _}, _} -> {line, :start}
          _ -> {nil, :start}
        end
      end)
      |> elem(0)
      |> render_dates()
      |> Enum.reject(&is_nil/1)
      |> Enum.join("\n")
    else
      ""
    end
  end

  def sanitize(_, _), do: ""

  defp render_dates(rows) do
    date = ReceiptDate.unique(for {:date, d} <- rows, do: d)

    {lines, _} =
      Enum.map_reduce(rows, date, fn
        {:date, _}, nil -> {nil, nil}
        {:date, _}, date -> {"DATA " <> date, nil}
        row, date -> {row, date}
      end)

    lines
  end

  def document(text, codes, mode)
      when is_binary(text) and byte_size(text) <= 64_000 and is_list(codes) and
             length(codes) <= 100 and mode in [:receipt, :shelf] do
    with true <- String.valid?(text),
         input when length(input) <= 500 <- lines(text),
         hint = if(mode == :receipt, do: DigitalReceipt.store_hint(text)),
         lines when length(lines) <= 500 <- document_lines(input, text, mode, hint),
         {:ok, entries} <- entries(lines, mode),
         {:ok, products, observations, receipt} <- build(entries, codes, mode, hint) do
      cond do
        products == [] ->
          {:error, @empty}

        length(products) > 200 ->
          {:error, "Dividi la scansione in gruppi di massimo 200 prodotti."}

        true ->
          doc = %{
            "format" => "dispensa.review.v1",
            "scope" => "private_preview",
            "auto_apply" => false,
            "sources" => %{"scan" => "OCR"},
            "products" => products,
            "observations" => observations
          }

          {:ok, if(receipt, do: Map.put(doc, "receipt", receipt), else: doc)}
      end
    else
      {:error, _} = error -> error
      _ -> {:error, @invalid}
    end
  end

  def document(_, _, _), do: {:error, @invalid}

  # Raw pastes can still have retailer markers or a VAT column. Keep normal
  # edits strict, including edits to the sanitised OCR transcription.
  defp document_lines(input, text, :receipt, hint) do
    if hint || (DigitalReceipt.layout?(text) and DigitalReceipt.vat_prices?(input)),
      do: lines(sanitize(text, :receipt)),
      else: input
  end

  defp document_lines(input, _, :shelf, _), do: input

  defp lines(text) do
    text
    |> String.split(~r/\R/u, trim: true)
    |> Enum.map(&(&1 |> String.replace(~r/\s+/u, " ") |> String.trim()))
    |> Enum.reject(&(&1 == ""))
  end

  defp entries(lines, mode) do
    lines
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {line, n}, {:ok, acc} ->
      case parse(line, mode) do
        :check_quantity ->
          {:halt,
           {:error,
            "Controlla i pezzi alla riga #{n}. Verifica prezzo unitario e totale della riga precedente."}}

        marker when marker in [:summary, :check_item] ->
          {:halt, {:error, "Controlla la descrizione e il prezzo alla riga #{n}."}}

        {:check_discount, _} ->
          {:halt,
           {:error,
            "Controlla lo sconto alla riga #{n}. Scrivi SCONTO e la cifra con il segno meno."}}

        :invalid ->
          {:halt, {:error, "Controlla la riga #{n}. Togli eventuali dati personali."}}

        entry ->
          {:cont, {:ok, [entry | acc]}}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end

  defp parse(line, _) when byte_size(line) > 420, do: :invalid

  defp parse(line, :receipt) do
    line = String.replace(line, ~r/^\*(?!\*)\s*/, "")

    cond do
      date = ReceiptDate.parse(line) ->
        {:date, date}

      Regex.match?(~r/^data\b/iu, line) ->
        :invalid

      line == "VERIFICA QUANTITÀ" ->
        :check_quantity

      line == "VERIFICA ARTICOLO" ->
        :check_item

      Regex.match?(@end_items, line) ->
        :summary

      Regex.match?(@sensitive, line) or Regex.match?(@summary, line) ->
        :invalid

      true ->
        money(line)
    end
  end

  defp parse(line, :shelf) do
    case String.split(line, "|") |> Enum.map(&String.trim/1) do
      [raw] ->
        case Barcode.normalize(raw) do
          nil -> shelf(raw, "", "")
          code -> shelf("Prodotto da verificare", "", code)
        end

      [raw, brand] ->
        shelf(raw, brand, "")

      [raw, brand, code] ->
        shelf(raw, brand, code)

      _ ->
        :invalid
    end
  end

  defp shelf(raw, brand, value) do
    {qty, name} = quantity(raw)
    code = Barcode.normalize(value)

    if label?(name) and (brand == "" or (byte_size(brand) <= 150 and label?(brand))) and
         (value == "" or code != nil) and qty != :invalid do
      {:label, %{name: name, brand: brand, code: code, qty: qty || 1}}
    else
      :invalid
    end
  end

  defp label?(label) do
    byte_size(label) <= 240 and Regex.match?(~r/\p{L}{2}/u, label) and
      not Regex.match?(@sensitive, label) and not Regex.match?(~r/\p{C}/u, label)
  end

  defp money(line) do
    case Regex.run(@money, line) do
      [_, raw, sign, euro, cents, trailing] ->
        amount = String.to_integer(euro) * 100 + String.to_integer(cents)
        {qty, name} = quantity(raw)
        minus? = sign != "" or trailing != ""

        cond do
          Regex.match?(@discount, raw) ->
            {:discount, amount}

          Regex.match?(@promo, raw) ->
            if minus?, do: {:discount, amount}, else: {:check_discount, amount}

          Regex.match?(@discount_noise, raw) or String.upcase(raw) == "VERIFICA SCONTO" ->
            if minus?,
              do: {:discount, amount},
              else: {:check_discount, amount}

          minus? ->
            :invalid

          Regex.match?(@total, raw) ->
            {:total, amount}

          byte_size(raw) <= 240 and qty != :invalid and label?(name) ->
            {:item, raw, amount}

          true ->
            :invalid
        end

      _ ->
        :invalid
    end
  end

  defp euros(cents),
    do: "#{div(cents, 100)},#{String.pad_leading(to_string(rem(cents, 100)), 2, "0")}"

  defp quantity(raw) do
    case Regex.run(~r/^(\d+)\s*[x×]\s+(.+)$/iu, raw) do
      [_, count, name] when byte_size(count) <= 4 ->
        q = String.to_integer(count)
        {if(q in 1..1000, do: q, else: :invalid), name}

      [_, _, _] ->
        {:invalid, raw}

      nil ->
        {nil, raw}
    end
  end

  defp build(entries, codes, :shelf, _) do
    if Enum.all?(codes, &Barcode.normalize/1) do
      labels = for {:label, label} <- entries, do: label

      singles =
        for code <- codes,
            do: %{
              name: "Prodotto da verificare",
              code: Barcode.normalize(code),
              brand: "",
              qty: 1
            }

      # Another photo may include the same description but omit the
      # barcode. Use it only if the description identifies one code.
      codes_by_name = labels |> Enum.filter(& &1.code) |> Enum.group_by(&identity/1, & &1.code)

      groups =
        Enum.group_by(labels ++ singles, fn row ->
          case Enum.uniq(Map.get(codes_by_name, identity(row), [])) do
            [code] -> code
            _ -> row.code || identity(row)
          end
        end)

      rows =
        for {key, angles} <- Enum.sort(groups) do
          best = Enum.max_by(angles, &{&1.name != "Prodotto da verificare", &1.brand != ""})
          %{best | code: if(is_binary(key), do: key), qty: Enum.max(Enum.map(angles, & &1.qty))}
        end

      {products, observations} =
        rows
        |> Enum.with_index(1)
        |> Enum.map(fn {row, i} ->
          key = "p#{i}"
          product = product(key, row.name, row.brand, row.code)

          obs = %{
            "key" => key,
            "source" => "scan",
            "unit" => "confezione",
            "visible" => row.qty,
            "remaining" => nil,
            "note" => "Verifica conteggio e quantità residua."
          }

          {product, obs}
        end)
        |> Enum.unzip()

      {:ok, products, observations, nil}
    else
      {:error, "Controlla le cifre del codice a barre."}
    end
  end

  defp build(entries, _codes, :receipt, hint) do
    names = for {:item, raw, amount} <- entries, do: {elem(quantity(raw), 1), amount}
    labels = ReceiptLabels.representatives(names)

    entries
    |> Enum.reduce_while(
      %{items: [], products: %{}, total: nil, date: nil, labels: labels},
      fn row, state ->
        case apply_row(row, state) do
          :invalid ->
            {:halt,
             {:error,
              "Controlla il totale e la data. Inserisci ogni sconto subito dopo il prodotto."}}

          state ->
            {:cont, state}
        end
      end
    )
    |> case do
      {:error, _} = error ->
        error

      state ->
        rows = Enum.reverse(state.items)

        receipt = %{
          "source" => "scan",
          "currency" => "EUR",
          "date" => state.date,
          "store_verified" => false,
          "store_hint" => hint,
          "lines" => rows,
          "food_lines" => Enum.count(rows, & &1["key"]),
          "total_cents" => state.total
        }

        products =
          state.products
          |> Map.values()
          |> Enum.sort_by(&String.to_integer(String.slice(&1["key"], 1..-1//1)))

        {:ok, products, [], receipt}
    end
  end

  defp apply_row({:date, date}, %{date: nil} = state), do: %{state | date: date}
  defp apply_row({:date, date}, %{date: date} = state), do: state
  defp apply_row({:total, cents}, %{total: nil} = state), do: %{state | total: cents}

  defp apply_row({:discount, cents}, %{items: [prev | rest], total: nil} = state) do
    if prev["paid_cents"] >= cents do
      row = %{
        prev
        | "discount_cents" => prev["discount_cents"] + cents,
          "paid_cents" => prev["paid_cents"] - cents
      }

      %{state | items: [row | rest]}
    else
      :invalid
    end
  end

  defp apply_row({:item, raw, amount}, %{total: nil} = state) do
    {qty, name} = quantity(raw)
    name = Map.fetch!(state.labels, {name, amount})
    normalized = String.downcase(name)

    {key, products} =
      cond do
        Regex.match?(@non_food, name) ->
          {nil, state.products}

        existing = state.products[normalized] ->
          {existing["key"], state.products}

        true ->
          key = "p#{map_size(state.products) + 1}"
          {key, Map.put(state.products, normalized, product(key, name, "", nil))}
      end

    row = %{
      "key" => key,
      "position" => length(state.items) + 1,
      "raw" => raw,
      "gross_cents" => amount,
      "discount_cents" => 0,
      "paid_cents" => amount,
      "packages" => if(key, do: qty)
    }

    %{state | items: [row | state.items], products: products}
  end

  defp apply_row(_, _), do: :invalid

  defp identity(row), do: {String.downcase(row.name), String.downcase(row.brand)}

  defp product(key, name, brand, code) do
    product = %{
      "key" => key,
      "name" => name,
      "brand" => if(brand != "", do: brand),
      "sources" => ["scan"]
    }

    if code, do: Map.put(product, "barcode", code), else: product
  end
end
