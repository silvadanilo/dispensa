defmodule CarrefourSitemap do
  @moduledoc "Offline only. Read product locations, ignoring image links and other extensions."
  alias Dispensa.Discovery.Carrefour

  @ns ~c"http://www.sitemaps.org/schemas/sitemap/0.9"
  @path [~c"loc", ~c"url", ~c"urlset"]

  def parse(xml) do
    with true <- byte_size(xml) in 1..55_000_000 and String.valid?(xml),
         false <- String.contains?(xml, ["<!DOCTYPE", "<!ENTITY", <<0>>]),
         {:ok, {[], _, urls}, rest} <-
           :xmerl_sax_parser.stream(xml, event_fun: &event/3, event_state: {[], [], []}),
         true <- String.trim(rest) == "" and urls != [] do
      {:ok, urls}
    else
      _ -> {:error, :format}
    end
  end

  defp event({:startElement, ns, name, _, _}, _, {path, _, urls}),
    do: {[if(ns == @ns, do: name) | path], [], urls}

  defp event({:characters, chars}, _, {@path, parts, urls}),
    do: {@path, [chars | parts], urls}

  defp event({:endElement, _, _, _}, _, {@path, parts, urls}) do
    url = parts |> Enum.reverse() |> IO.chardata_to_string() |> String.trim()
    {tl(@path), [], [url | urls]}
  end

  defp event({:endElement, _, _, _}, _, {[_ | path], _, urls}), do: {path, [], urls}
  defp event(_, _, state), do: state

  def compare(urls, foods) do
    links =
      for url <- urls, {code, slug} <- [Carrefour.listing(url)], uniq: true, do: {code, slug, url}

    by_code = Enum.group_by(links, &elem(&1, 0))
    cards = Enum.group_by(foods, &Carrefour.key(&1["barcode"]))

    results =
      for {code, matches} <- by_code, food <- Map.get(cards, code, []) do
        status =
          case {matches, cards[code]} do
            {[{_, slug, _}], [_]} -> Carrefour.check(food, slug)
            _ -> :ambiguous
          end

        %{
          code: food["barcode"],
          name: food["name"],
          brand: food["brand"],
          pack: food["pack"],
          unit: food["unit"],
          status: status,
          urls: Enum.sort(Enum.map(matches, &elem(&1, 2)))
        }
      end

    {map_size(by_code), Enum.sort_by(results, & &1.code)}
  end

  # A missing URL never erases a previous observation or advances its date.
  def merge(previous, results, date) do
    prior = Map.new(previous, fn [code, _, _] = row -> {code, row} end)

    Enum.reduce(results, prior, fn result, acc ->
      case result do
        %{status: :verified, code: code, urls: [url]} -> Map.put(acc, code, [code, date, url])
        %{code: code} -> Map.delete(acc, code)
      end
    end)
    |> Map.values()
    |> Enum.sort()
  end
end
