defmodule Dispensa.Imports.Resume do
  @moduledoc """
  Reopen a recorded scan for review in the same kitchen. Callers keep the
  original history reference, even if the purchase date or store was edited.
  """

  alias Dispensa.Imports
  alias Dispensa.Imports.{ReceiptLabels, Review}

  @sources %{"scan" => "OCR"}
  @unavailable "Non posso recuperare questo scontrino. Apri la scansione o il file originale."

  # A JSON import can carry extra restrictions, observations and metadata
  # that are deliberately absent from the private purchase history.
  def scan?(doc) do
    doc["sources"] == @sources and doc["receipt"]["source"] == "scan" and
      doc["observations"] == [] and doc["products"] == products(doc["receipt"]["lines"])
  end

  def eligible?({ref, item}), do: eligible?(item, ref)
  def eligible?(item), do: eligible?(item, nil)

  def eligible?(%{"receipt" => %{"lines" => lines} = receipt} = item, ref)
      when is_list(lines) and length(lines) in 1..500 do
    Enum.all?(lines, &is_map/1) and Enum.any?(lines, &is_binary(&1["key"])) and
      case item["receipt_scan"] do
        true -> true
        nil when is_binary(ref) -> legacy_scan?(receipt, ref)
        _ -> false
      end
  end

  def eligible?(_, _), do: false

  # Before the marker was added, only the saved reference distinguishes
  # an OCR purchase from a JSON import. The date may have been filled in
  # after scanning. Do not guess if neither original fingerprint matches.
  defp legacy_scan?(receipt, ref) do
    base = scan_receipt(receipt)

    Enum.any?(Enum.uniq([receipt["date"], nil]), fn date ->
      doc = %{"sources" => @sources, "receipt" => Map.put(base, "date", date)}
      Review.fingerprint(doc) == ref
    end)
  end

  def open(body, ref) when is_map(body) and is_binary(ref) do
    item = Imports.entry(body, ref)

    with true <- eligible?(item, ref),
         receipt = item["receipt"],
         true <- Enum.all?(receipt["lines"], &is_binary(&1["raw"])),
         {:ok, doc} <- Review.parse(Jason.encode!(preview(receipt))),
         %{valid?: true} <- Review.totals(doc) do
      {:ok, doc}
    else
      _ -> {:error, @unavailable}
    end
  end

  def open(_, _), do: {:error, @unavailable}

  defp scan_receipt(receipt) do
    %{
      "source" => "scan",
      "date" => receipt["date"],
      "store_hint" => nil,
      "store_verified" => false,
      "currency" => receipt["currency"],
      "total_cents" => receipt["total_cents"],
      "lines" => receipt["lines"],
      "food_lines" => Enum.count(receipt["lines"], & &1["key"])
    }
  end

  defp preview(receipt) do
    %{
      "format" => "dispensa.review.v1",
      "sources" => @sources,
      "receipt" => %{
        scan_receipt(receipt)
        | "store_hint" => receipt["store"],
          "store_verified" => not is_nil(receipt["store"])
      },
      "products" => products(receipt["lines"])
    }
  end

  # Keep the original grouping and links. The multiplier is part of the
  # recorded line but not the product's searchable name.
  defp products(lines) do
    pairs =
      for line <- lines, key = line["key"] do
        name = String.replace(line["raw"], ~r/^\d{1,4}\s*[x×]\s+/iu, "")
        {key, {name, line["gross_cents"]}}
      end

    names = ReceiptLabels.representatives(Enum.map(pairs, &elem(&1, 1)))

    for {key, pair} <- Enum.uniq_by(pairs, &elem(&1, 0)) do
      %{"key" => key, "name" => Map.fetch!(names, pair), "brand" => nil, "sources" => ["scan"]}
    end
  end
end
