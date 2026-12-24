defmodule Dispensa.Discovery.ArchivePhotos do
  @moduledoc """
  Vegan claims read on the photographs of the packages, one barcode at a time.

  The pictures stay on the Open Food Facts servers: the file keeps the words
  read, the name of the image and the revision of the card it belonged to. A
  newer revision can carry another picture, so the reading no longer applies
  and has to be repeated. "Vegetale", "plant based" without 100% and a V mark
  whose word cannot be read were not enough to be listed here.
  """

  @path Path.expand("../../../priv/discovery/off-photo-claims-20261224.json", __DIR__)
  @external_resource @path
  @claims @path |> File.read!() |> Jason.decode!()

  @doc "Words read on the package of this exact revision, or nil."
  def claim(code, revision) do
    case @claims[code] do
      %{"revision" => ^revision, "claim" => claim} -> claim
      _ -> nil
    end
  end

  def claims, do: @claims

  @doc "Address of the picture on the Open Food Facts servers."
  def url(code) do
    with %{"image" => image} <- @claims[code] do
      digits = String.pad_leading(code, 13, "0")
      {a, rest} = String.split_at(digits, 3)
      {b, rest} = String.split_at(rest, 3)
      {c, d} = String.split_at(rest, 3)
      "https://images.openfoodfacts.org/images/products/#{a}/#{b}/#{c}/#{d}/#{image}"
    end
  end
end
