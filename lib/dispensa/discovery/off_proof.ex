defmodule Dispensa.Discovery.OffProof do
  @moduledoc "Additional evidence for OFF labels without a transcribed ingredient list."
  alias Dispensa.Discovery.{ArchiveForms, ArchivePhotos, Screen}

  @path Path.expand("../../../priv/discovery/off-photo-readings-20261227.json", __DIR__)
  @external_resource @path
  @readings @path |> File.read!() |> Jason.decode!()

  def reading(%{"code" => code, "last_modified_t" => rev}) do
    case @readings[code] do
      %{"revision" => ^rev} = read -> read
      _ -> nil
    end
  end

  def reading(_), do: nil

  def correct_panel(raw) do
    case reading(raw) do
      %{"ingredients" => panel, "sales_name" => name} = read ->
        original = raw["ingredients_text"]

        cond do
          original == "" and raw["ingredients_text_all"] == [] and
              read["ocr_table_after_panel"] != true ->
            Map.merge(raw, %{
              "ingredients_text" => panel,
              "ingredients_text_all" => [panel],
              "generic_name" => name
            })

          read["ocr_table_after_panel"] == true and is_binary(original) and
              String.starts_with?(original, panel <> ". 100 g ") ->
            Map.merge(raw, %{
              "ingredients_text" => panel,
              "generic_name" => name,
              "ingredients_text_all" =>
                Enum.map(raw["ingredients_text_all"], fn
                  ^original -> panel
                  text -> text
                end),
              "ingredients_n" => 1,
              "unknown_ingredients_n" => 0
            })

          true ->
            raw
        end

      _ ->
        raw
    end
  end

  def verified_panel?(raw, text) do
    case reading(raw) do
      %{"ingredients" => ^text} ->
        raw["ingredients_text"] == text and raw["ingredients_text_all"] == [text] and
          "en:vegan" in List.wrap(raw["labels_tags"]) and
          "en:vegan" in List.wrap(raw["ingredients_analysis_tags"]) and
          not Screen.conflicting?(raw)

      _ ->
        false
    end
  end

  def tables, do: @readings

  @contradiction ~r/egg|uovo|uova|oeuf|œuf|fresh|fresc|chilled|frozen|farcit|ripien|stuffed|flavoured|aromat|ready|prepar|sauce|meals|gluten-free|without-gluten|no-gluten|corn-pasta|spelt|kamut|legume|instant|noodles|alcol|pet-food|baby-food|butter|milk|cheese|fish|meat|dairy|honey|squid|cuttlefish|nero-di-seppia/iu

  @pantry_conflict ~r/egg|uovo|uova|oeuf|œuf|fresh|fresc|chilled|stuffed|flavoured|aromat|ready|prepar|meals|pet-food|baby-food|butter|milk|cheese|fish|meat|dairy|honey|sweet-snacks|dessert|chocolate|confection|spreads|soup|beverages-preparations|pasta-sauces|snack-bars|mixes|coated|flavored|seasoned|in-oil/iu

  defp pantry_type(tags) do
    has = fn keys -> Enum.any?(keys, &(&1 in tags)) end
    canned = "en:canned-foods" in tags
    frozen = "en:frozen-foods" in tags

    dried = has.(~w(en:dried-chickpeas en:dried-lentils en:dried-beans en:dried-products))

    cond do
      (frozen or canned) and dried ->
        nil

      frozen and not canned and
          has.(~w(en:green-peas en:green-beans en:frozen-green-beans en:frozen-green-peas)) ->
        "frozen_greens"

      frozen ->
        nil

      canned and
          has.(~w(en:canned-legumes en:canned-peas en:canned-chickpeas en:canned-common-beans)) ->
        "canned_pulses"

      has.(
        ~w(en:tomatoes-and-their-products en:canned-tomatoes en:tomato-pulps en:strained-tomatoes en:peeled-tomatoes)
      ) and "en:dried-tomatoes" not in tags ->
        "tomato_preserve"

      canned ->
        nil

      has.(~w(en:dried-chickpeas en:dried-lentils en:dried-beans)) ->
        "dried_pulses"

      has.(~w(en:nuts en:peanuts en:almonds en:hazelnuts en:pistachios en:walnuts en:cashew-nuts)) ->
        "whole_nuts"

      "en:quinoa" in tags ->
        "quinoa"

      has.(~w(en:seeds en:sesame-seeds en:pumpkin-seeds en:poppy-seeds en:chia)) ->
        "oilseeds"

      has.(~w(en:dried-fruits en:dates en:dried-figs)) ->
        "dried_fruit"

      "en:durum-wheat-semolinas-for-couscous" in tags ->
        "dry_couscous"

      has.(~w(en:wheat-flours en:durum-wheat-semolinas en:wheat-semolinas)) ->
        "wheat_flour"

      true ->
        nil
    end
  end

  def staple_type(raw) do
    tags = List.wrap(raw["categories_tags"])

    type =
      cond do
        "en:dry-pastas" in tags and "en:durum-wheat-pasta" in tags -> "dry_durum_pasta"
        "en:olive-oils" in tags -> "olive_oil"
        "en:rices" in tags -> "rice"
        true -> nil
      end

    conflict = if type, do: @contradiction, else: @pantry_conflict
    type = type || pantry_type(tags)

    allowed =
      case type do
        t when t in ["dry_durum_pasta", "wheat_flour", "dry_couscous"] ->
          ["en:gluten"]

        "whole_nuts" ->
          if String.starts_with?(String.downcase(raw["product_name"] || ""), "arachid"),
            do: ["en:peanuts"],
            else: ["en:nuts"]

        _ ->
          []
      end

    signals = tags ++ List.wrap(raw["labels_tags"])

    gluten_conflict =
      type in ~w(wheat_flour dry_couscous) and
        Enum.any?(signals, &Regex.match?(~r/gluten-free|without-gluten|no-gluten/iu, &1))

    if type && not gluten_conflict && is_integer(raw["last_modified_t"]) &&
         Enum.all?(List.wrap(raw["allergens_tags"]), &(&1 in allowed)) &&
         raw["ingredients_text"] == "" && raw["ingredients_text_all"] == [] &&
         raw["generic_name_all"] == [] && raw["product_name_all"] == [raw["product_name"]] &&
         not Screen.conflicting?(raw) &&
         not Enum.any?(signals, &Regex.match?(conflict, &1)) do
      type
    end
  end

  def label(raw) do
    labels = List.wrap(raw["labels_tags"])
    tags = List.wrap(raw["ingredients_analysis_tags"])
    code = raw["code"]
    rev = raw["last_modified_t"]
    mark = ArchiveForms.mark(labels)

    cond do
      raw["ingredients_text"] != "" or List.wrap(raw["ingredients_text_all"]) != [] ->
        nil

      "en:vegan" not in labels or "en:vegan" not in tags or Screen.conflicting?(raw) ->
        nil

      not is_integer(rev) ->
        nil

      ArchivePhotos.claim(code, rev) != nil ->
        %{
          "vegan_claim" => "confezione",
          "label_photo" => ArchivePhotos.url(code),
          "claim_revision" => rev,
          "note" => "Dicitura vegana letta sulla foto OFF."
        }

      mark != nil ->
        %{
          "vegan_mark" => mark,
          "claim_revision" => rev,
          "note" => "Marchio #{mark} riportato da OFF."
        }

      true ->
        nil
    end
  end
end
