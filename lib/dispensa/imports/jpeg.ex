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
        # Skip byte-stuffed FF data and restart markers in the entropy stream.
        case Regex.run(~r/\xFF[^\x00\xD0-\xD7]/, tail, return: :index) do
          [{size, 2}] when size > 0 ->
            <<scan::binary-size(size), more::binary>> = tail
            segments(more, [scan | next], :scanned, n - 1)

          _ ->
            :error
        end

      true ->
        :error
    end
  end

  defp segments(_, _, _, _), do: :error

  defp frame?(<<8, h::16, w::16, colors, info::binary>>),
    do: h in 1..1800 and w in 1..1800 and colors in [1, 3] and byte_size(info) == 3 * colors

  defp frame?(_), do: false
end
