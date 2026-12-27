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

  def staple_type(raw) do
    tags = List.wrap(raw["categories_tags"])

    type =
      cond do
        "en:dry-pastas" in tags and "en:durum-wheat-pasta" in tags -> "dry_durum_pasta"
        "en:olive-oils" in tags -> "olive_oil"
        "en:rices" in tags -> "rice"
        true -> nil
      end

    allowed = if type == "dry_durum_pasta", do: ["en:gluten"], else: []

    if type && is_integer(raw["last_modified_t"]) &&
         Enum.all?(List.wrap(raw["allergens_tags"]), &(&1 in allowed)) &&
         raw["ingredients_text"] == "" && raw["ingredients_text_all"] == [] &&
         raw["generic_name_all"] == [] && raw["product_name_all"] == [raw["product_name"]] &&
         not Screen.conflicting?(raw) &&
         not Enum.any?(tags ++ List.wrap(raw["labels_tags"]), &Regex.match?(@contradiction, &1)) do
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
