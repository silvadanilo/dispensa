defmodule Dispensa.Discovery.RetailPasta do
  @moduledoc """
  Identify plain dry durum pasta for a generic dry-weight estimate.
  The pasta shape, composition and evidence of drying must agree.
  """
  alias Dispensa.Discovery.ArchiveRecovery

  @ordinary ~r/^(?:spaghetti|spaghettini|spaghettoni|bucatini|linguine|bavette|trenette|vermicelli|capellini|fidelini|tagliatelle|fettuccine|fusilli|fusilloni|penne|pennette|pennoni|mezze penne|mezze maniche|mezzi rigatoni|rigatoni|mezzi paccheri|paccheri|farfalle|tortiglioni|elicoidali|calamarata|pipe|sedani|sedanini|conchiglie|conchiglioni|maccheroni|millerighe|mafaldine|ziti|casarecce|orecchiette|cavatelli|trofie|strozzapreti|cortecce|busiate|reginette|radiatori|mezze zite|ruote|gemelli|pennine|gigli|farfalloni|gnocchetti sardi|gnocchi|lumache|malloreddus|succhietti|pasta mista)$/u
  @small ~r/^(?:pastina|capellini spezzati|ditali|ditalini|risoni|stelline|farfalline|anellini|tempestine|filini|freg[uo]la(?: tostata)?)$/u
  @durum ~r/\bpasta (?:secca )?di semola di grano duro(?: biologica)?/u
  @semolina ~r/^(?:ingredienti )?(?:100% ?)?semola di grano duro(?: 100%)?(?: biologic[oa])?(?: acqua)?(?: paese di coltivazione del grano italia paese di molitura italia)?$/u

  def identify(%{"name" => name, "unit" => "g"} = row) when is_binary(name) do
    with true <- row["storage"] in [nil, "unknown", "pantry"],
         true <- row["weight_basis"] in [nil, "net", "edible", "dry"],
         false <- row["sales_name_conflict"] == true,
         true <- is_nil(row["sales_name"]) or is_binary(row["sales_name"]),
         panel when is_binary(panel) <- row["ingredients"],
         true <- clean(ArchiveRecovery.without_traces(panel)) =~ @semolina,
         form = title(name, row["brand"]),
         sale = clean(row["sales_name"]),
         true <- compatible_sale?(sale, form),
         true <- dry?(row, sale, form) do
      cond do
        form =~ @small -> {:small_pasta, "pastina"}
        form in ["lasagne", "lasagne secche"] -> {:lasagne, "sfoglia secca"}
        form =~ @ordinary -> {:pasta, "pasta di grano duro"}
        true -> nil
      end
    else
      _ -> nil
    end
  end

  def identify(_), do: nil

  # The last aisle distinguishes semolina soup shapes from the egg pasta
  # sharing their parent aisle. A refrigerated department always wins.
  defp dry?(row, sale, form) do
    categories =
      [row["category"], row["retail_category"]]
      |> Enum.reject(&(&1 in [nil, ""]))
      |> Enum.map(&String.downcase/1)

    explicit = sale =~ ~r/\bpasta secca di semola\b/u

    (categories != [] or explicit or (sale != "" and row["storage"] == "pantry")) and
      Enum.all?(categories, fn path ->
        leaf = path |> String.split("/") |> List.last() |> String.trim()

        not (path =~ ~r/fresch|fresc[ao]|surgel|gastronomia|ripien|integral|piatti pronti|condit/u) and
          case leaf do
            "pastina di semola" ->
              form =~ @small

            "pasta secca" ->
              true

            "lasagne" ->
              form in ["lasagne", "lasagne secche"] and (explicit or row["storage"] == "pantry")

            "pasta" <> suffix when suffix in ["", " speciale", " di grano", " di semola"] ->
              explicit or row["storage"] == "pantry" or path =~ ~r/\bdispensa\b/u

            _ ->
              false
          end
      end)
  end

  # A retailer can concatenate the shape with the legal description.
  # Any remaining words must describe that same shape, never a filling.
  defp compatible_sale?("", _), do: true

  defp compatible_sale?(sale, form) do
    case String.split(sale, @durum) do
      [before, suffix] ->
        Enum.all?([before, suffix], &(shape(String.trim(&1)) in ["", form]))

      _ ->
        false
    end
  end

  defp title(name, brand) do
    name
    |> clean()
    |> String.replace_prefix(clean(brand) <> " ", "")
    |> String.replace(~r/ \d+ ?(?:g|gr|kg)$/u, "")
    |> String.replace(~r/ di gragnano(?: igp)?$/u, "")
    |> String.replace(~r/ n ?\d{1,3}$/u, "")
    |> shape()
  end

  defp shape(text) do
    text
    |> String.replace(~r/^pasta (?!mista$)/u, "")
    |> String.replace(~r/ (?:rigat[ei]|lisci[ae]?|lisce)$/u, "")
    |> String.replace(~r/^malloreddus sardi$/u, "malloreddus")
    |> String.replace(~r/^(freg[uo]la) sarda\b/u, "\\1")
    |> String.replace("caserecce", "casarecce")
  end

  defp clean(text) do
    (text || "")
    |> String.downcase()
    |> String.replace(~r/[^\p{L}0-9%]+/u, " ")
    |> String.trim()
  end
end
