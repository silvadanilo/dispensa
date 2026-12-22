defmodule Dispensa.Imports.Jpeg do
  @moduledoc false

  # The browser has already cropped and re-encoded the picture. Enforce the
  # envelope again here. Omit all APP and comment segments (EXIF, GPS,
  # thumbnails etc.) before sending the image to the provider.
  def clean(<<0xFFD8::16, rest::binary>> = image) when byte_size(image) <= 2_000_000,
    do: segments(rest, [<<0xFFD8::16>>], :start, 128)

  def clean(_), do: :error

  defp segments(<<0xFFD9::16>>, acc, :scanned, _),
    do: {:ok, IO.iodata_to_binary(Enum.reverse([<<0xFFD9::16>> | acc]))}

  defp segments(<<255, marker, len::16, rest::binary>>, acc, stage, n)
       when len >= 2 and byte_size(rest) >= len - 2 and n > 0 do
    <<data::binary-size(len - 2), tail::binary>> = rest
    next = [[<<255, marker, len::16>>, data] | acc]

    cond do
      marker in 0xE0..0xEF or marker == 0xFE ->
        segments(tail, acc, stage, n - 1)

      marker in [0xC4, 0xDB, 0xDD] ->
        segments(tail, next, stage, n - 1)

      marker in [0xC0, 0xC2] and stage == :start and frame?(data) ->
        segments(tail, next, :frame, n - 1)

      marker == 0xDA and stage != :start ->
        # Skip byte-stuffed FF data, restart markers, and FF fill bytes (ITU-T T.81 §B.1.1.2).
        case find_marker(tail, 0) do
          {:ok, size, more} when size > 0 ->
            <<scan::binary-size(size), _::binary>> = tail
            segments(more, [scan | next], :scanned, n - 1)

          _ ->
            :error
        end

      true ->
        :error
    end
  end

  defp segments(_, _, _, _), do: :error

  defp find_marker(bin, offset) do
    case :binary.match(bin, <<0xFF>>, scope: {offset, byte_size(bin) - offset}) do
      {pos, 1} ->
        after_ff = skip_ff(bin, pos + 1)

        if after_ff < byte_size(bin) do
          byte = :binary.at(bin, after_ff)

          if byte == 0x00 or byte in 0xD0..0xD7 do
            find_marker(bin, after_ff + 1)
          else
            marker_pos = after_ff - 1
            {:ok, pos, binary_part(bin, marker_pos, byte_size(bin) - marker_pos)}
          end
        else
          :error
        end

      :nomatch ->
        :error
    end
  end

  defp skip_ff(bin, pos) when pos < byte_size(bin) do
    if :binary.at(bin, pos) == 0xFF, do: skip_ff(bin, pos + 1), else: pos
  end

  defp skip_ff(_, pos), do: pos

  defp frame?(<<8, h::16, w::16, colors, info::binary>>),
    do: h in 1..1800 and w in 1..1800 and colors in [1, 3] and byte_size(info) == 3 * colors

  defp frame?(_), do: false
end
