defmodule Dispensa.Discovery.Observation do
  @moduledoc """
  Public provenance and optional dated offers. These are independent of
  culinary eligibility and never constitute a receipt or a store guarantee.
  """
  @fields ~w(dataset external_id source barcode brand name sales_name category menus description
             image_url first_seen last_seen origins caliber allergens traces quantity
             unit_of_measure variable_weight nutrition_basis nutrition_source unit_inferred
             storage storage_source storage_estimated storage_text)
  @context ~w(store geographic_context collection_date observed_at currency price_unit
              price_basis promotion out_of_stock checked_at)
  @amounts ~w(price previous_price unit_price list_price list_unit_price)

  def from(row) do
    offers = if Map.has_key?(row, "offers"), do: List.wrap(row["offers"]), else: [row]
    defaults = Map.take(row, ~w(store geographic_context currency))

    normalized =
      for offer <- offers,
          is_map(offer),
          Enum.any?(@amounts ++ ["out_of_stock"], &(not is_nil(offer[&1]))) do
        amounts = for key <- @amounts, value = amount(offer[key]), into: %{}, do: {key, value}

        defaults
        |> Map.merge(Map.take(offer, @context))
        |> Map.merge(amounts)
      end

    row |> Map.take(@fields ++ ["store"]) |> Map.put("offers", normalized)
  end

  # Do not round a unit price to cents. A missing or malformed price is
  # unknown, whereas zero can be an actual observation.
  defp amount(n) when is_number(n) and n >= 0, do: to_string(n)

  defp amount(n) when is_binary(n) do
    if Regex.match?(~r/^[0-9]+(?:[.][0-9]+)?$/, n), do: n
  end

  defp amount(_), do: nil
end
