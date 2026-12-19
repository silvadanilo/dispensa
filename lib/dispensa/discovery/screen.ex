defmodule Dispensa.Discovery.Screen do
  @moduledoc """
  Only nutritionally complete products with positive vegan evidence reach
  the catalogue. An index entry alone is never sufficient.
  """
  alias Dispensa.Barcode
  @animals ~w(en:milk en:eggs en:crustaceans en:molluscs en:fish)
  @conflicts ~w(en:non-vegan en:maybe-vegan en:vegan-status-unknown)
  @missing ~r/\b(seitan|inserire|unknown|none|null|ingredients|incomplet\w*|non disponibile|da compilare|non indicat\w*)\b/iu

  def from_off(record, body) do
    code = record["barcode"]

    case Jason.decode(body) do
      {:ok, %{"status" => 1, "product" => %{"code" => ^code} = p}} ->
        tags = List.wrap(p["ingredients_analysis_tags"])
        label = "en:vegan" in List.wrap(p["labels_tags"])
        allergens = List.wrap(p["allergens_tags"])
        draft = Barcode.draft(p, code)

        cond do
          draft["verdict"] == "blocked" ->
            :blocked

          Enum.any?(
            [p["product_name"], p["product_name_it"], p["ingredients_text"], record["name"]],
            &match?({"blocked", _}, Barcode.classify(&1))
          ) ->
            :review

          not clear_unit?(p) ->
            :review

          Enum.any?(tags, &(&1 in @conflicts)) or Enum.any?(allergens, &(&1 in @animals)) ->
            :review

          true ->
            draft
            |> Map.merge(%{
              "name" => nonempty(draft["name"], record["name"]),
              "brand" => nonempty(draft["brand"], record["brand"]),
              "store" => record["store"],
              "also_at" => record["also_at"] || %{},
              "index_source" => record["source"],
              "estimated" => true,
              "vegan_label" => label,
              "id" => "off-" <> code
            })
            |> admit()
        end

      {:ok, %{"status" => 0}} ->
        :review

      _ ->
        {:error, :format}
    end
  end

  # Do not silently interpret an unknown or contradictory unit as grams.
  defp clear_unit?(p) do
    quantity = if is_binary(p["quantity"]), do: p["quantity"], else: ""
    reported = if is_binary(p["product_quantity_unit"]), do: p["product_quantity_unit"], else: ""

    units =
      Regex.scan(~r/\d\s*(kg|g|ml|cl|l|litri|litro)\b/iu, quantity, capture: :all_but_first)
      |> List.flatten()

    dimensions =
      for u <- [reported | units], u != "", uniq: true do
        case String.downcase(String.trim(u)) do
          mass when mass in ~w(g kg) -> :mass
          volume when volume in ~w(ml cl l litri litro) -> :volume
          _ -> :unknown
        end
      end

    dimensions in [[:mass], [:volume]]
  end

  defp nonempty("", default), do: default
  defp nonempty(value, _), do: value

  def admit(f) do
    ingredients = f["ingredients"]
    {verdict, _} = Barcode.classify(ingredients)

    cond do
      verdict == "blocked" ->
        :blocked

      not is_binary(f["name"]) or not is_binary(ingredients) or not is_binary(f["brand"]) ->
        :review

      String.contains?(String.downcase(f["name"] <> " " <> ingredients), "seitan") ->
        :blocked

      String.length(String.trim(ingredients)) not in 2..2500 or
        String.length(f["name"]) not in 2..145 or String.length(f["brand"]) > 100 ->
        :review

      not String.match?(ingredients, ~r/\p{L}{3}/u) or String.match?(ingredients, @missing) or
          String.contains?(ingredients, ["…", "...", "<", ">"]) ->
        :review

      not valid_macros?(f) or f["unit"] not in ["g", "ml"] ->
        :review

      not is_binary(Barcode.normalize(f["barcode"])) ->
        :review

      verdict != "compatible" and f["vegan_label"] != true ->
        :review

      true ->
        food = f |> Map.drop(["reason", "verdict", "vegan_label"]) |> Map.put("discovered", true)
        {:ok, food}
    end
  end

  def valid_macros?(f) do
    p = f["protein"]
    c = f["carbs"]
    fat = f["fat"]
    k = f["kcal"]

    Enum.all?([p, c, fat], &(is_number(&1) and &1 >= 0 and &1 <= 100)) and
      is_number(k) and k > 0 and k <= 950 and p + c + fat <= 102 and
      abs(k - (4 * p + 4 * c + 9 * fat)) <= max(40, k * 0.25)
  end

  # Keep the original id for voting, recipes, diary and stock.
  def tokens(f) do
    name = String.downcase("#{f["brand"]} #{f["name"]}") |> String.replace(~r/[^\p{L}\d]+/u, "")

    pack = f["pack"]
    size = if is_number(pack) and pack == round(pack), do: round(pack), else: pack

    [f["barcode"], f["source"], "#{name}/#{size}#{f["unit"]}"]
    |> Enum.reject(&(&1 in [nil, ""]))
  end

  def known(foods), do: foods |> Map.values() |> Enum.flat_map(&tokens/1) |> MapSet.new()
  def known?(seen, food), do: Enum.any?(tokens(food), &MapSet.member?(seen, &1))
end
