defmodule Dispensa.Imports.LocalImage do
  @moduledoc false

  alias Dispensa.Barcode
  alias Dispensa.Imports.{DigitalReceipt, ReceiptDate, Review, Scan}
  @failure "Foto non leggibile. Ritaglia un JPEG più piccolo o inserisci il testo."
  @limit ~w(--as=402653184 --core=0 --cpu=8 --fsize=12001024 --)
  @env [{"OMP_THREAD_LIMIT", "1"}, {"MAGICK_THREAD_LIMIT", "1"}, {"MAGICK_DISK_LIMIT", "0"}]

  # The LiveView owns the original upload. All derivatives live only in a
  # random, private work directory and no command receives a client filename.
  def read(path, mode) do
    case :global.trans({__MODULE__, self()}, fn -> process(path, mode) end, [node()], 0) do
      :aborted -> {:error, :busy}
      result -> result
    end
  end

  defp process(path, mode) do
    dir = Path.join(System.tmp_dir!(), "scan-" <> Base.encode16(:crypto.strong_rand_bytes(16)))

    with {:ok, %{type: :regular, size: size}} when size in 1..8_388_608 <- File.lstat(path),
         :ok <- File.mkdir(dir) do
      # A closed LiveView may terminate the worker without running its
      # after block. Also erase the files if the worker dies mid-scan.
      owner = self()
      os_pid_table = :ets.new(:scan_os_pid, [:public, :set])

      cleaner =
        spawn(fn ->
          ref = Process.monitor(owner)

          receive do
            {:DOWN, ^ref, :process, ^owner, _} ->
              kill_active(os_pid_table)
              :ets.delete(os_pid_table)
              File.rm_rf(dir)

            :cleaned ->
              :ets.delete(os_pid_table)
              :ok
          end
        end)

      Process.put(:local_image_os_pid_table, os_pid_table)

      try do
        :ok = File.chmod(dir, 0o700)
        # Decode a JPEG only. Never hand a user-supplied document, path list or
        # metadata directly to ImageMagick, Tesseract or ZBar.
        args = ~w(-strict -maxscans 100 -grayscale -outfile input.pgm) ++ [Path.expand(path)]

        with {:ok, _} <- cmd(dir, "djpeg", args),
             true <- dimensions?(Path.join(dir, "input.pgm")) do
          if mode == :receipt do
            {text, hint} = receipt(dir, normalize(dir))
            {:ok, %{text: text, codes: [], store_hint: hint}}
          else
            codes = codes(dir)
            text = if codes == [], do: shelf(dir, normalize(dir)), else: ""
            {:ok, %{text: text, codes: codes}}
          end
        else
          _ -> {:error, @failure}
        end
      after
        Process.delete(:local_image_os_pid_table)
        File.rm_rf(dir)
        send(cleaner, :cleaned)
      end
    else
      _ -> {:error, @failure}
    end
  end

  defp dimensions?(path) do
    case File.open(path, [:read, :binary], &IO.binread(&1, 64)) do
      {:ok, data} when is_binary(data) ->
        case Regex.run(~r/\AP5\n(\d+) (\d+)\n255\n/, data) do
          [_, w, h] ->
            w = String.to_integer(w)
            h = String.to_integer(h)
            w in 16..8192 and h in 16..8192 and w * h <= 12_000_000

          _ ->
            false
        end

      _ ->
        false
    end
  end

  # Normalize uneven illumination before OCR. An unreadable image still
  # leaves the user free to edit the transcript or enter it by hand.
  defp normalize(dir) do
    args =
      ~w[input.pgm -resize 2200x2800> ( +clone -blur 0x12 ) -compose DivideSrc -composite -contrast-stretch 1%x1% paper.pgm]

    case cmd(dir, "convert", args) do
      {:ok, _} -> "paper.pgm"
      _ -> "input.pgm"
    end
  end

  defp codes(dir) do
    args = ~w(-q --nodbus --raw -Sdisable -Sean13.enable -Sean8.enable -Supca.enable input.pgm)

    case cmd(dir, "zbarimg", args) do
      {:ok, output} ->
        for line <- String.split(output, "\n"),
            code = Barcode.normalize(line),
            uniq: true,
            do: code

      _ ->
        []
    end
  end

  defp shelf(dir, image) do
    words(dir, image, "ita+eng", "11")
    |> Enum.filter(&(&1.confidence >= 70))
    |> Enum.chunk_by(& &1.line)
    |> Enum.map(&Enum.map_join(&1, " ", fn box -> box.word end))
    |> Enum.filter(&Regex.match?(~r/\p{L}{4}/u, &1))
    |> Enum.uniq_by(&String.downcase/1)
    |> Enum.take(50)
    |> Enum.join("\n")
  end

  defp words(dir, image, language, layout) do
    args = [image, "labels", "-l", language, "--psm", layout, "-c", "tessedit_create_tsv=1"]

    with {:ok, _} <- cmd(dir, "tesseract", args),
         {:ok, tsv} <- result(dir, "labels.tsv", 512_000) do
      for line <- String.split(tsv, "\n"),
          ["5", _, block, paragraph, row, _, x, y, w, h, confidence, word] <- [
            String.split(line, "\t")
          ],
          {value, ""} <- [Float.parse(confidence)] do
        %{
          line: {block, paragraph, row},
          confidence: value,
          word: word,
          x: String.to_integer(x),
          y: String.to_integer(y),
          w: String.to_integer(w),
          h: String.to_integer(h)
        }
      end
    else
      _ -> []
    end
  end

  defp receipt(dir, image) do
    case cmd(dir, "convert", [
           image | ~w(-gravity west -crop 56%x100%+0+0 +repage -depth 8 left.pgm)
         ]) do
      {:ok, _} ->
        boxes = words(dir, "left.pgm", "ita", "6")

        left =
          boxes
          |> Enum.chunk_by(& &1.line)
          |> Enum.map_join("\n", &Enum.map_join(&1, " ", fn b -> b.word end))

        # Quantity and coupon rows do not have a one-to-one relationship
        # with the price column. Keep their original reading order.
        {text, hint} =
          if DigitalReceipt.layout?(left),
            do: digital_page(dir, image),
            else: columns(dir, image, boxes)

        {text, hint || DigitalReceipt.store_hint(left)}

      _ ->
        balanced_page(dir, image)
    end
  end

  # The left and right columns can drift by more than a line over a phone
  # photo. Read each independently. Accept an entire alternative pass, never
  # manufacture a missing amount from the sum or copy a neighbouring price.
  defp columns(dir, image, boxes) do
    deadline = System.monotonic_time(:millisecond) + 40_000

    with {:ok, labels, footer} <- descriptions(boxes) do
      [90, 79, 77, 92, 70, 105]
      |> Enum.reduce_while({nil, nil}, fn scale, {best, total} ->
        if System.monotonic_time(:millisecond) >= deadline do
          {:halt, {best, total}}
        else
          case prices(dir, image, scale, labels) do
            {:ok, amounts, box} ->
              scale_total = read_footer(dir, box, amounts, labels, footer, scale) || total

              case align(labels, amounts, scale, scale_total) do
                {:ok, text} ->
                  checked = reread_labels(dir, labels, amounts, scale, scale_total, text)
                  {:halt, {checked, scale_total}}

                {:mismatch, text} ->
                  {:cont, {best || text, scale_total}}

                :error ->
                  {:cont, {best, scale_total}}
              end

            _ ->
              {:cont, {best, total}}
          end
        end
      end)
      |> case do
        {nil, _} ->
          balanced_page(dir, image)

        {text, _} ->
          {full, hint} = page(dir, image, "ita")
          {dated_columns(text, full), hint}
      end
    else
      _ -> balanced_page(dir, image)
    end
  end

  # A date can straddle the two columns, appear above the product names
  # or follow the payment rows. Read it at full width without replacing
  # the independently aligned products, discounts or printed total.
  @doc false
  def dated_columns(text, full) do
    dates = for line <- String.split(full, "\n"), date = ReceiptDate.parse(line), do: date

    case ReceiptDate.unique(dates) do
      nil -> text
      date -> text <> "\nDATA " <> date
    end
  end

  # When two different descriptions cost the same, ask for a second
  # reading. Only accept a correction that now agrees with another row
  # in both readings, at the same price and on the same baseline.
  defp reread_labels(dir, {rows, _}, amounts, scale, total, text) do
    labels = Enum.take(rows, -length(amounts))
    by_price = Enum.group_by(Enum.zip(labels, amounts), fn {_, price} -> price.word end)

    retry? =
      Enum.any?(by_price, fn {cost, lines} ->
        not String.starts_with?(cost, "-") and
          length(Enum.uniq_by(lines, fn {row, _} -> row.label end)) > 1
      end)

    with true <- retry?,
         {:ok, _} <- cmd(dir, "convert", ~w(left.pgm -resize 110% again.pgm)),
         {:ok, {other, _}, _} <- descriptions(words(dir, "again.pgm", "ita", "6")),
         second = Enum.take(other, -length(amounts)),
         true <- length(second) == length(labels) do
      observed =
        for {a, b, price} <- Enum.zip([labels, second, amounts]),
            a.label == b.label,
            into: MapSet.new(),
            do: {price.word, b.label}

      checked =
        for {a, b, price} <- Enum.zip([labels, second, amounts]) do
          if a.label != b.label and {price.word, b.label} in observed and
               abs(a.center * 1.1 - b.center) < a.first.h * 0.4 and
               Dispensa.Imports.ReceiptLabels.confusable?(a.label, b.label),
             do: %{a | label: b.label},
             else: a
        end

      case align({checked, true}, amounts, scale, total) do
        {:ok, result} -> result
        _ -> text
      end
    else
      _ -> text
    end
  end

  # OCR can lose a heading in a tight crop. The summary and the line
  # positions still let us test alignment without relying on exact headers.
  defp descriptions(boxes) do
    rows =
      boxes
      |> Enum.chunk_by(& &1.line)
      |> Enum.map(fn line ->
        label =
          line
          |> Enum.map_join(" ", & &1.word)
          |> String.trim()
          |> String.replace(~r/^[^\p{L}\d]+|[_|]+$/u, "")
          |> String.replace(~r/(?<=\p{L})0(?=\p{L})/u, "O")

        tallest = Enum.max_by(line, & &1.h)

        first =
          Enum.find(
            line,
            tallest,
            &(&1.h > tallest.h * 0.65 and Regex.match?(~r/\p{L}{2}/u, &1.word))
          )

        %{label: label, center: median(Enum.map(line, &center/1)), first: first}
      end)
      |> Enum.filter(&Regex.match?(~r/\p{L}{2}/u, &1.label))

    {items, footer} =
      Enum.split_while(
        rows,
        &(not Regex.match?(~r/^(?:ARTICOL[I1]?(?=\s*\d|\s*$)|T[O0]TAL)/i, &1.label))
      )

    total = Enum.find(footer, &Regex.match?(~r/^T[O0]TAL/i, &1.label))
    # A clipped or elongated total label can be illegible. Keep the
    # position of the next row after the printed item count.
    total = total || Enum.at(footer, 1)

    if items != [] and footer != [] do
      case Enum.split_while(items, &(not Regex.match?(~r/DESCR[I1]Z/i, &1.label))) do
        {_, [_header | [_ | _] = products]} -> {:ok, {products, true}, total}
        _ -> {:ok, {items, false}, total}
      end
    else
      :error
    end
  end

  defp center(box), do: box.y + box.h / 2
  defp median(values), do: values |> Enum.sort() |> Enum.at(div(length(values), 2))

  # A printed comma is sometimes recognised as a slash or apostrophe. This
  # tolerance applies only to the price column, not arbitrary dates or codes.
  @doc false
  def price_token(text) do
    case Regex.run(~r/^[€]?([-−=~]?)(\d{1,6})[,.;\/’'](\d\d)(?:-?[A-Za-z€])?[.]?$/u, text) do
      [_, sign, euros, cents] -> if(sign != "", do: "-", else: "") <> euros <> "," <> cents
      _ -> nil
    end
  end

  defp prices(dir, image, scale, {rows, header?}) do
    args = [
      image,
      "-gravity",
      "east",
      "-crop",
      "40%x100%+0+0",
      "+repage",
      "-resize",
      "#{scale}%",
      "-depth",
      "8",
      "right.pgm"
    ]

    with {:ok, _} <- cmd(dir, "convert", args) do
      data =
        for box <- words(dir, "right.pgm", "ita", "6"),
            price = price_token(box.word),
            do: %{box | word: price}

      cond do
        data == [] ->
          :error

        header? and length(data) == length(rows) ->
          {:ok, data, nil}

        header? ->
          # A tax/payment footer can contribute additional numbers.
          # Only examine the first amount after the list of items.
          case Enum.split(data, length(rows)) do
            {amounts, [box | _]} -> {:ok, amounts, box}
            _ -> :error
          end

        true ->
          case Enum.split(data, -1) do
            {[_ | _] = amounts, [box]} -> {:ok, amounts, box}
            _ -> :error
          end
      end
    end
  end

  @doc false
  def align({rows, header?}, amounts, scale, total) do
    labels = if header?, do: rows, else: Enum.take(rows, -length(amounts))

    with true <- length(labels) == length(amounts) and labels != [],
         pairs = Enum.zip(labels, amounts),
         true <- aligned?(pairs, scale),
         true <-
           Enum.all?(pairs, fn {item, box} ->
             not String.starts_with?(box.word, "-") or discount?(item.label)
           end) do
      {lines, sum} =
        Enum.map_reduce(pairs, 0, fn {item, box}, sum ->
          amount = String.trim_leading(box.word, "-")

          if discount?(item.label) do
            {"SCONTO -#{amount}", sum - cents(amount)}
          else
            {"#{item.label} #{amount}", sum + cents(amount)}
          end
        end)

      status = if total && sum == cents(total), do: :ok, else: :mismatch
      rows = if total, do: lines ++ ["TOTALE #{total}"], else: lines
      {status, Enum.join(rows, "\n")}
    else
      _ -> :error
    end
  end

  defp cents(value), do: value |> String.replace([",", "."], "") |> String.to_integer()

  defp discount?(label),
    do: Regex.match?(~r/\b(?:SC[O0]NT[O0I]|S[CO]NT[O0]|ABBUONO|RIDUZIONE|PROMOZIONE)\b/iu, label)

  # A sloping or curved receipt has a slowly varying vertical offset.
  # A sudden shift signals an OCR row lost in one of the columns.
  defp aligned?(pairs, scale) do
    height = median(Enum.map(pairs, fn {_, amount} -> amount.h end))
    offsets = Enum.map(pairs, fn {item, amount} -> item.center * scale / 100 - center(amount) end)

    Enum.all?(offsets, &(abs(&1) <= 3 * height)) and
      Enum.chunk_every(offsets, 2, 1, :discard)
      |> Enum.all?(fn [a, b] -> abs(a - b) < 0.7 * height end)
  end

  defp read_footer(dir, box, amounts, _, _, _) when is_map(box) do
    read_total(dir, box, amounts)
  end

  # OCR often separates the whole amount from its cents on large type.
  # Use only the position of the label and the last aligned item to select
  # an independent crop. If no figure is legible, leave the total unknown.
  defp read_footer(dir, nil, amounts, {labels, _}, footer, scale) do
    last = List.last(amounts)
    h = median(Enum.map(amounts, & &1.h))

    with true <- not is_nil(footer) and footer.first.h * scale / 100 > 1.5 * h,
         y =
           center(last) + (center(footer.first) - center(List.last(labels).first)) * scale / 100,
         x = max(0, last.x + last.w - floor(h * 4.5)),
         crop = "#{h * 5}x#{floor(3.1 * h)}+#{x}+#{max(0, floor(y - 1.55 * h))}",
         {:ok, _} <-
           cmd(dir, "convert", [
             "right.pgm",
             "-crop",
             crop,
             "+repage",
             "-resize",
             "220%x100%!",
             "-threshold",
             "70%",
             "-bordercolor",
             "white",
             "-border",
             "15",
             "sum.pgm"
           ]) do
      crop_amount(dir)
    else
      _ -> nil
    end
  end

  # Totals are often printed in double-height type. Read the cropped
  # figure at the same aspect ratio as ordinary prices, independently
  # of the sum of the lines so discrepancies remain visible.
  defp read_total(dir, box, amounts) do
    height = amounts |> Enum.map(& &1.h) |> Enum.sort() |> Enum.at(div(length(amounts), 2))
    crop = "#{box.w + 24}x#{box.h + 24}+#{max(box.x - 12, 0)}+#{max(box.y - 12, 0)}"

    with true <- height > 0 and box.h > 1.6 * height and box.h < 2.8 * height,
         zoom = "#{round(100 * box.h / height)}%x100%!",
         {:ok, _} <-
           cmd(dir, "convert", [
             "right.pgm",
             "-crop",
             crop,
             "+repage",
             "-resize",
             zoom,
             "-threshold",
             "70%",
             "sum.pgm"
           ]) do
      crop_amount(dir) || box.word
    else
      _ -> box.word
    end
  end

  defp crop_amount(dir) do
    with {:ok, _} <-
           cmd(
             dir,
             "tesseract",
             ~w(sum.pgm sum -l ita --psm 7 -c tessedit_char_whitelist=0123456789,.)
           ),
         {:ok, text} <- result(dir, "sum.txt", 32),
         [_, euros, cents] <- Regex.run(~r/^(\d{1,6})[.,](\d\d)[.]?$/, String.trim(text)) do
      euros <> "," <> cents
    else
      _ -> nil
    end
  end

  # For narrow or wrapped layouts a full-width reading can be better.
  # Do not expose a garbled second transcript if its lines do not add up.
  defp balanced_page(dir, image) do
    {clean, hint} = page(dir, image, "ita")
    if balanced?(clean), do: {clean, hint}, else: {"", nil}
  end

  defp digital_page(dir, image) do
    [{"input.pgm", "ita"}, {image, "ita"}, {"input.pgm", "eng"}]
    |> Enum.uniq()
    |> Enum.reduce_while({"", nil}, fn {file, lang}, {draft, hint} ->
      {clean, found} = page(dir, file, lang)
      hint = found || hint

      cond do
        balanced?(clean) -> {:halt, {clean, hint}}
        draft == "" -> {:cont, {clean, hint}}
        true -> {:cont, {draft, hint}}
      end
    end)
  end

  defp balanced?(text) do
    case Scan.document(text, [], :receipt) do
      {:ok, doc} -> Review.totals(doc).valid?
      _ -> false
    end
  end

  defp page(dir, image, language) do
    with {:ok, _} <- cmd(dir, "tesseract", [image, image, "-l", language, "--psm", "6"]),
         {:ok, text} <- result(dir, image <> ".txt", 64_000) do
      {Scan.sanitize(text, :receipt), DigitalReceipt.store_hint(text)}
    else
      _ -> {"", nil}
    end
  end

  defp result(dir, name, limit) do
    path = Path.join(dir, name)

    with {:ok, %{size: size}} when size <= limit <- File.stat(path),
         {:ok, bytes} <- File.read(path),
         true <- String.valid?(bytes) do
      {:ok, bytes}
    else
      _ -> :error
    end
  end

  # No shell. Hard limits apply even on malformed inputs and decoder timeouts.
  defp cmd(dir, program, args) do
    timeout_bin = System.find_executable("timeout")

    if is_binary(timeout_bin) do
      bounded = ~w(-k 1s 10s prlimit) ++ @limit ++ [program | args]
      env = Enum.map(@env, fn {k, v} -> {String.to_charlist(k), String.to_charlist(v)} end)

      port =
        Port.open({:spawn_executable, timeout_bin}, [
          :binary,
          :exit_status,
          :stderr_to_stdout,
          {:cd, String.to_charlist(dir)},
          {:env, env},
          {:args, bounded}
        ])

      table = Process.get(:local_image_os_pid_table)

      with true <- is_reference(table),
           {:os_pid, os_pid} <- Port.info(port, :os_pid) do
        :ets.insert(table, {:pid, os_pid})
      end

      try do
        collect_port(port, [])
      after
        if is_reference(table), do: :ets.delete(table, :pid)
      end
    else
      :error
    end
  rescue
    ErlangError -> :error
  end

  defp collect_port(port, acc) do
    receive do
      {^port, {:data, chunk}} ->
        collect_port(port, [chunk | acc])

      {^port, {:exit_status, 0}} ->
        {:ok, acc |> Enum.reverse() |> IO.iodata_to_binary()}

      {^port, {:exit_status, _}} ->
        :error
    after
      12_000 ->
        kill_port(port)
        :error
    end
  end

  defp kill_port(port) do
    with {:os_pid, os_pid} <- Port.info(port, :os_pid) do
      kill_os_pid(os_pid)
    end

    try do
      Port.close(port)
    rescue
      _ -> :ok
    end
  end

  defp kill_active(table) do
    case :ets.lookup(table, :pid) do
      [{:pid, os_pid}] -> kill_os_pid(os_pid)
      _ -> :ok
    end
  rescue
    _ -> :ok
  end

  defp kill_os_pid(os_pid) when is_integer(os_pid) and os_pid > 0 do
    if kill = System.find_executable("kill") do
      System.cmd(kill, ["-KILL", Integer.to_string(os_pid)], stderr_to_stdout: true)
    end
  rescue
    _ -> :ok
  end
end
