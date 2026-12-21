defmodule Dispensa.Imports.DigitalReceipt do
  @moduledoc false

  # In digital till slips, a description, its VAT/price and an optional
  # unit-price check can occupy three different physical rows.
  @layout ~r/^\h*(?:riepilogo digitale|coupon\s+l[i1]d[l1i]|valore sconti|cad\.?\s*€?\s*\d+[,.]\d\d\s+pz|articoli da cucina)\b/imu
  @lidl ~r/^\h*(?:
    l[i1]d[l1i]\h+italia(?:\h+s\.?\h*r\.?\h*l\b|\h*$)|
    coupon\h+l[i1]d[l1i]\h+points?\b|
    l[i1]d[l1i]\h+pay\b
  )/imux
  @vat ~r/^(?:(.+?)\s+)?\d{1,2}\s*%\s*([-−–]?\s*\d{1,6}[.,]\d\d-?)\s*€?$/u
  @price ~r/^(.+?)\s+(\d{1,6})[,.](\d\d)$/u
  @pieces ~r/^cad\.?\s*€?\s*(\d{1,6})[,.](\d\d)\s+pz\.?\s*(\d{1,4})$/iu
  @coupon ~r/^coupon(?:\s+l[i1]d[l1i])?(?:\s+points?)?\s+([−–-]?\s*\d{1,6}[.,]\d\d-?)$/iu
  @kitchen ~r/^articoli da cucina(?:\s*-\s*\d{4,10})?$/iu

  def layout?(text), do: Regex.match?(@layout, text)

  # Retain only the retailer, before removing identifying header and payment
  # details. A product mentioning Lidl or a generic coupon is not evidence.
  def store_hint(text), do: if(Regex.match?(@lidl, text), do: "Lidl")

  def vat_prices?(lines), do: Enum.any?(lines, &(byte_size(&1) <= 420 and Regex.match?(@vat, &1)))

  def normalize(lines) do
    lines
    |> Enum.reduce([], &line/2)
    |> Enum.reverse()
  end

  defp line(text, acc) when byte_size(text) > 420, do: [text | acc]

  defp line(text, acc) do
    cond do
      match = Regex.run(@vat, text) -> vat(match, acc)
      Regex.match?(~r/^cad\.?\s/iu, text) -> pieces(Regex.run(@pieces, text), acc)
      Regex.match?(@kitchen, text) -> ["ARTICOLI DA CUCINA" | acc]
      true -> [coupon(text) | acc]
    end
  end

  # Only attach a standalone price to the immediately preceding label.
  # The normal privacy and label checks still apply to the combined row.
  defp vat([_, "", amount], [label | rest]) do
    if not Regex.match?(~r/\p{L}{2}/u, label) or
         Regex.match?(~r/^(?:verifica|descrizione|sconto|totale)\b|\d[.,]\d\d\s*[-€]?$/iu, label) do
      ["VERIFICA ARTICOLO", label | rest]
    else
      vat([nil, label, amount], rest)
    end
  end

  defp vat([_, "", _], []), do: ["VERIFICA ARTICOLO"]

  defp vat([_, label, amount], acc) do
    label = if Regex.match?(@kitchen, label), do: "ARTICOLI DA CUCINA", else: label
    [coupon(label <> " " <> amount) | acc]
  end

  defp pieces([_, euro, cents, n], [previous | rest] = acc) do
    count = String.to_integer(n)

    with [_, label, gross, fraction] <- Regex.run(@price, previous),
         true <- count in 1..1000,
         false <- Regex.match?(~r/^(?:\d+\s*[x×]|sconto|totale)\b/iu, label),
         true <- money(euro, cents) * count == money(gross, fraction) do
      ["#{count}x #{previous}" | rest]
    else
      _ -> ["VERIFICA QUANTITÀ" | acc]
    end
  end

  defp pieces(_, acc), do: ["VERIFICA QUANTITÀ" | acc]

  defp money(euros, cents), do: String.to_integer(euros) * 100 + String.to_integer(cents)

  defp coupon(text) do
    case Regex.run(@coupon, text) do
      [_, amount] ->
        value = String.replace(amount, ~r/[−–\s-]/u, "")

        if Regex.match?(~r/[−–-]/u, amount),
          do: "SCONTO -" <> value,
          else: "VERIFICA SCONTO " <> value

      nil ->
        text
    end
  end
end
