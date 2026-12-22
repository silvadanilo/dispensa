defmodule Dispensa.Imports.ReceiptDate do
  @moduledoc false

  # Match a whole purchase date line. Searching for an arbitrary date inside
  # a row would also accept coupon validity, expiry and loyalty information.
  @line ~r/^\s*
    (?:doc(?:umento)?\.?\s+n[.°]?\s*[0-9]{1,6}\s*-\s*[0-9]{1,6}\s+(?:del\s+)?)?
    (?:data(?:\s+(?:(?:di\s+)?(?:acquisto|emissione|vendita)|documento|e\s+ora))?\s*[:.]?\s*)?
    (?:
      ([0-9]{4})\s*-\s*([0-9]{2})\s*-\s*([0-9]{2})
      |
      ([0-9]{1,2})\s*[.\/\-–—−]\s*([0-9]{1,2})\s*[.\/\-–—−]\s*([0-9]{4}|[0-9]{2})
      |
      ([0-9]{1,2})\s+([a-z]{3,9})\.?\s+([0-9]{4})
    )
    (?:[\s,]+(?:(?:ore|ora)\s*:?\s*)?(?:[01]?[0-9]|2[0-3])\s*[:.]\s*[0-5][0-9](?:\s*[:.]\s*[0-5][0-9])?)?
    (?:\s+doc(?:umento)?\.?\s+n[.°]?\s*[0-9]{1,6}\s*-\s*[0-9]{1,6})?
    \s*$/iux

  @months ~w(gennaio febbraio marzo aprile maggio giugno luglio agosto settembre ottobre novembre dicembre)
          |> Enum.with_index(1)
          |> Enum.flat_map(fn {name, index} ->
            [{name, index}, {String.slice(name, 0, 3), index}]
          end)
          |> Map.new()

  # In screenshots of a digital receipt the back arrow, favourite and menu
  # icons can turn into short OCR fragments around the title. Never relax
  # matching in the body, e.g. for an offer ending on a different day.
  @title ~r/^(?:[^\s0-9]\s+)?([0-9]{1,2}\s+[a-z]{3,9}\.?\s+[0-9]{4})(?:\s+.{1,5})?$/iu

  def normalize_title([title | rest] = lines) do
    with [_, printed] <- Regex.run(@title, title),
         date when is_binary(date) <- parse(printed) do
      ["DATA " <> date | rest]
    else
      _ -> lines
    end
  end

  def normalize_title([]), do: []

  def parse(line) when byte_size(line) > 420, do: nil

  def parse(line) do
    case Regex.run(@line, line, capture: :all_but_first) do
      [y, m, d] -> iso(y, String.to_integer(m), d)
      ["", "", "", d, m, y] -> iso(y, String.to_integer(m), d)
      ["", "", "", "", "", "", d, month, y] -> iso(y, @months[String.downcase(month)], d)
      _ -> nil
    end
  end

  defp iso(_, nil, _), do: nil
  defp iso(<<_, _>> = year, month, day), do: iso("20" <> year, month, day)

  defp iso(year, month, day) do
    y = String.to_integer(year)

    if y in 2020..2099 do
      case Date.new(y, month, String.to_integer(day)) do
        {:ok, date} -> Date.to_iso8601(date)
        _ -> nil
      end
    end
  end

  # A digital header and the fiscal footer can repeat the same date.
  # For conflicting dates keep the products but leave the date editable.
  def unique(dates) do
    case Enum.uniq(dates) do
      [date] -> date
      _ -> nil
    end
  end
end
