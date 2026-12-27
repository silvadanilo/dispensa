defmodule Dispensa.Sources.Page do
  @moduledoc """
  What is read of a sitemap and of a recipe page: the schema.org Recipe JSON-LD,
  else the ingredients written in the text (`Dispensa.Sources.Text`).
  """
  alias Dispensa.Sources.Text

  @doc "`{:index, urls}` for a sitemap of sitemaps, `{:urls, urls}` for one of pages."
  def sitemap(xml) do
    kind = if String.contains?(xml, "<sitemapindex"), do: :index, else: :urls

    urls =
      for [_, url] <- Regex.scan(~r/<loc>\s*(?:<!\[CDATA\[)?\s*([^<\]\s]+)/, xml),
          do: unescape(url)

    {kind, urls ++ italian(xml)}
  end

  # A multilingual sitemap may give the Italian pages only as alternates.
  defp italian(xml) do
    for [tag] <- Regex.scan(~r/<[^<>]*\bhreflang=["']it(?:-it)?["'][^<>]*>/i, xml),
        [_, url] <- [Regex.run(~r/\bhref=["']([^"']+)["']/, tag)],
        do: unescape(url)
  end

  @doc """
  The first Recipe with ingredients in the JSON-LD of a page, else what its text
  says, or nil.
  """
  def recipe(html) do
    case structured(html) do
      nil -> Text.recipe(html)
      %{"recipeCategory" => category} = recipe when category not in [nil, "", []] -> recipe
      recipe -> Map.put(recipe, "recipeCategory", section(html))
    end
  end

  @doc "The categories a page says it belongs to, as one text."
  def section(html) do
    case Regex.run(~r/"articleSection"\s*:\s*(\[[^\]]*\]|"(?:[^"\\]|\\.)*")/, html) do
      [_, json] -> json |> decode() |> text() |> unescape()
      nil -> meta_sections(html)
    end
  end

  defp decode(json) do
    case Jason.decode(json) do
      {:ok, value} -> value
      _ -> ""
    end
  end

  defp meta_sections(html) do
    ~r/<meta\b[^>]*property=["']article:section["'][^>]*content="([^"]*)"/i
    |> Regex.scan(html, capture: :all_but_first)
    |> Enum.map_join(" ", &unescape(hd(&1)))
  end

  defp structured(html) do
    ~r/<script[^>]*type\s*=\s*["']?application\/ld\+json["']?[^>]*>(.*?)<\/script>/is
    |> Regex.scan(html)
    |> Enum.find_value(fn [_, block] ->
      case Jason.decode(String.trim(block)) do
        {:ok, data} -> find(data)
        _ -> nil
      end
    end)
  end

  defp find(list) when is_list(list), do: Enum.find_value(list, &find/1)

  defp find(%{} = map) do
    if "Recipe" in List.wrap(map["@type"]) and match?([_ | _], map["recipeIngredient"]),
      do: map,
      else: map |> Map.values() |> Enum.find_value(&find/1)
  end

  defp find(_), do: nil

  @doc "Every text inside a JSON-LD value, joined."
  def text(value) when is_binary(value), do: value
  def text(list) when is_list(list), do: Enum.map_join(list, " ", &text/1)
  def text(%{} = map), do: text(Enum.map(~w(name text itemListElement), &(map[&1] || "")))
  def text(_), do: ""

  @entities %{
    "amp" => "&",
    "lt" => "<",
    "gt" => ">",
    "quot" => "\"",
    "apos" => "'",
    "nbsp" => " ",
    "rsquo" => "’",
    "lsquo" => "‘",
    "ldquo" => "“",
    "rdquo" => "”",
    "ndash" => "–",
    "mdash" => "—",
    "hellip" => "…",
    "agrave" => "à",
    "egrave" => "è",
    "eacute" => "é",
    "igrave" => "ì",
    "ograve" => "ò",
    "ugrave" => "ù",
    "frac12" => "½",
    "frac14" => "¼",
    "frac34" => "¾"
  }

  @doc "Without the HTML entities that sites leave in their data."
  def unescape(text) do
    Regex.replace(~r/&(#x?[0-9a-fA-F]+|\w+);/, text, fn
      whole, "#x" <> hex -> char(hex, 16, whole)
      whole, "#" <> digits -> char(digits, 10, whole)
      whole, name -> Map.get(@entities, name, whole)
    end)
  end

  defp char(digits, base, whole) do
    case Integer.parse(digits, base) do
      {n, ""} when n in 32..0xD7FF or n in 0xE000..0x10FFFF -> <<n::utf8>>
      _ -> whole
    end
  end
end
