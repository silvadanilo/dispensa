defmodule Dispensa.Imports.LocalImage do
  @moduledoc false

  alias Dispensa.Barcode
  @failure "Foto non leggibile. Ritaglia un JPEG più piccolo o inserisci il testo."
  @limit ~w(--as=402653184 --core=0 --cpu=8 --fsize=12001024 --)
  @env [{"OMP_THREAD_LIMIT", "1"}, {"MAGICK_THREAD_LIMIT", "1"}, {"MAGICK_DISK_LIMIT", "0"}]

  # The LiveView owns the original upload. All derivatives live only in a
  # random, private work directory and no command receives a client filename.
  def read(path, mode) do
    case :global.trans({__MODULE__, self()}, fn -> process(path, mode) end, [node()], 0) do
      :aborted -> {:error, "È già in corso una scansione. Riprova tra pochi secondi."}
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

      cleaner =
        spawn(fn ->
          ref = Process.monitor(owner)

          receive do
            {:DOWN, ^ref, :process, ^owner, _} -> File.rm_rf(dir)
            :cleaned -> :ok
          end
        end)

      try do
        :ok = File.chmod(dir, 0o700)
        # Decode a JPEG only. Never hand a user-supplied document, path list or
        # metadata directly to ImageMagick, Tesseract or ZBar.
        args = ~w(-strict -maxscans 100 -grayscale -outfile input.pgm) ++ [Path.expand(path)]

        with {:ok, _} <- cmd(dir, "djpeg", args),
             true <- dimensions?(Path.join(dir, "input.pgm")) do
          codes = if mode == :shelf, do: codes(dir), else: []

          text =
            cond do
              mode == :receipt -> receipt(dir, normalize(dir))
              codes != [] -> ""
              true -> shelf(dir, normalize(dir))
            end

          {:ok, %{text: text, codes: codes}}
        else
          _ -> {:error, @failure}
        end
      after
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
    # Some fiscal printers align descriptions and prices in separate
    # columns. Phone perspective can shift them a complete line apart.
    # Split only with matching headers, counts and discount signs.
    with {:ok, _} <-
           cmd(dir, "convert", [
             image | ~w(-gravity west -crop 56%x100%+0+0 +repage -depth 8 left.pgm)
           ]),
         {:ok, _} <-
           cmd(dir, "convert", [
             image | ~w(-gravity east -crop 40%x100%+0+0 +repage -resize 90% -depth 8 right.pgm)
           ]),
         {:ok, labels} <- after_header(ocr(dir, "left.pgm"), ~r/DESCRIZIONE/i),
         [_header | prices] <-
           Enum.drop_while(
             words(dir, "right.pgm", "ita", "6"),
             &(not Regex.match?(~r/PREZZO/i, &1.word))
           ),
         {:ok, rows} <- align(dir, labels, prices) do
      rows
    else
      _ -> ocr(dir, image)
    end
  end

  defp after_header(text, pattern) do
    case String.split(text, "\n", trim: true)
         |> Enum.drop_while(&(not Regex.match?(pattern, &1))) do
      [_ | rows] -> {:ok, rows}
      _ -> :error
    end
  end

  defp align(dir, labels, prices) do
    {items, footer} =
      Enum.split_while(labels, &(not Regex.match?(~r/^(?:ARTICOLI|TOTALE)\b/i, &1)))

    data =
      for box <- prices,
          [amount] <- [Regex.run(~r/(?<!\d)-?\d{1,6}[.,]\d\d(?!\d)/, box.word)],
          do: %{box | word: amount}

    with true <- items != [] and Enum.any?(footer, &Regex.match?(~r/^TOTALE\b/i, &1)),
         {amounts, [total]} <- Enum.split(data, length(items)),
         pairs = Enum.zip(items, Enum.map(amounts, & &1.word)),
         true <-
           Enum.all?(pairs, fn {item, price} ->
             Regex.match?(~r/\bSCONTO\b/i, item) == String.starts_with?(price, "-")
           end) do
      rows =
        Enum.map(pairs, fn {item, price} ->
          label =
            if String.starts_with?(price, "-"),
              do: "SCONTO",
              else: String.trim(item) |> String.replace(~r/^[^\p{L}\d]+|_+$/u, "")

          "#{label} #{price}"
        end)

      {:ok, Enum.join(rows ++ ["TOTALE #{read_total(dir, total, amounts)}"], "\n")}
    else
      _ -> :error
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
           ]),
         {:ok, _} <-
           cmd(
             dir,
             "tesseract",
             ~w(sum.pgm sum -l ita --psm 7 -c tessedit_char_whitelist=0123456789,.)
           ),
         {:ok, text} <- result(dir, "sum.txt", 32),
         true <- Regex.match?(~r/^\d{1,6}[.,]\d\d$/, String.trim(text)) do
      String.trim(text)
    else
      _ -> box.word
    end
  end

  defp ocr(dir, image) do
    with {:ok, _} <- cmd(dir, "tesseract", [image, image, "-l", "ita", "--psm", "6"]),
         {:ok, text} <- result(dir, image <> ".txt", 64_000) do
      text
    else
      _ -> ""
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
    opts = [cd: dir, env: @env, stderr_to_stdout: true]
    bounded = ~w(-k 1s 10s prlimit) ++ @limit ++ [program | args]

    case System.cmd("timeout", bounded, opts) do
      {output, 0} -> {:ok, output}
      _ -> :error
    end
  rescue
    ErlangError -> :error
  end
end
