defmodule Dispensa.Imports.Recovery do
  @moduledoc """
  Store-specific leads for unresolved receipt lines. Only the public catalogue
  and public product words are indexed. Leads never enter the normal match,
  stock, or meal pipelines. They are editable drafts until explicitly saved.
  """
  alias Dispensa.{Barcode, Stores}
  alias Dispensa.Discovery.NameSearch

  @drafts Path.expand("../../../priv/discovery/drafts.json", __DIR__)
  @external_resource @drafts
  @partial Jason.decode!(File.read!(@drafts))
  @stop ~w(del della dell delle degli con per senza alla allo dai da dei gli nel una uno con sul gr kg ml conf pezzi euro italiano italiana)
  @generic ~w(bio biologico biologica biologici biologiche naturale naturali vegetale vegetali vegan vegano vegana zero zuccheri zucchero senza confezione extra fresco fresca freschi fresche gusto classico classica grandi grande piccolo piccola gran xxl)
  @variants [
    ~w(naturale affumicato),
    ~w(rosso bianco verde nero),
    ~w(dolce salato),
    ~w(tostato crudo),
    ~w(fresco surgelato),
    ~w(zuccherato zero)
  ]
  @extra ~w(aranciata limonata chinotto pompelmo bibita tonica gassosa cola biscotti grissini crostini croutons soffritto lenticchie lasagne tagliatelle fusilli sedanini arance pere pesche mandarini mele susine cachi mango avocado carciofi fagiolini champignons funghi finocchi cetrioli zucchine carote porri insalata lattuga valeriana peperoni peperoncino zero zuccheri surgelati passata spremuta polpette)

  def index(snapshot) do
    pending =
      for {_, entry} <- snapshot.candidates do
        entry |> Map.drop(~w(check due preview)) |> Map.merge(entry["preview"] || %{})
      end

    leads = @partial ++ pending
    public = leads ++ Map.values(snapshot.foods)

    words =
      for f <- public,
          w <- tokens(f["name"]) ++ tokens(f["brand"]),
          into: MapSet.new(@extra),
          do: w

    by_shop =
      for f <- leads, shop <- Stores.outlets(f), reduce: %{} do
        acc ->
          item = {f, tokens(f["name"]), tokens(f["brand"])}
          Map.update(acc, shop, [item], &[item | &1])
      end

    %{words: words, shops: by_shop}
  end

  # An explicit search can use a new name outside the public dictionary.
  # Display the exact cleaned query before asking the user to send it.
  def manual(text) when is_binary(text) and byte_size(text) <= 120 do
    terms = tokens(text)

    if Regex.match?(~r/\A[\p{L} '’.-]+\z/u, text) and not Barcode.blocked?(text) and
         "seitan" not in terms and Enum.any?(terms, &(byte_size(&1) >= 4 and &1 not in @generic)),
       do: Enum.take(terms, 4),
       else: []
  end

  def manual(_), do: []

  defp tokens(value) do
    (value || "")
    |> String.downcase()
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{M}+/u, "")
    |> String.split(~r/[^a-z]+/u, trim: true)
    |> Enum.filter(&(byte_size(&1) in 3..28 and &1 not in @stop))
    |> Enum.uniq()
  end

  # Send only exact words that also occur in public product data. Never
  # transmit a receipt line, account identifiers, prices or an OCR image.
  def plan(rows, known, store, index, seen \\ MapSet.new()) do
    if store in Stores.retailers() do
      for %{key: key, match: :none, lines: [_ | _], product: product} <- rows,
          !known[key] && !product["barcode"] && !product["barcode_candidate"],
          name = product["name"],
          not Barcode.blocked?(name),
          terms = tokens(name),
          "seitan" not in terms,
          into: %{} do
        words = Enum.filter(terms, &MapSet.member?(index.words, &1))
        specific = Enum.reject(words, &(&1 in @generic))

        query =
          if Enum.any?(specific, &(byte_size(&1) >= 4)) do
            Enum.take(specific ++ Enum.filter(words, &(&1 == "zero")), 4)
          else
            []
          end

        size = pack_size(name)
        drafts = rank(Map.get(index.shops, store, []), terms, store, size, seen)
        {key, %{terms: terms, query: query, drafts: drafts, size: size}}
      end
    else
      %{}
    end
  end

  def search(store, words) do
    service = Application.get_env(:dispensa, __MODULE__, NameSearch)
    service.search(store, words)
  end

  def merge(plan, store, hits, foods) do
    options =
      for f <- hits,
          store in Stores.outlets(f),
          is_binary(Barcode.normalize(f["barcode"])),
          do: {f, tokens(f["name"]), tokens(f["brand"])}

    seen = for {_, f} <- foods, f["barcode"], into: MapSet.new(), do: f["barcode"]

    (rank(options, plan.terms, store, plan.size, seen) ++ plan.drafts)
    |> Enum.reject(&MapSet.member?(seen, &1["barcode"]))
    |> Enum.uniq_by(&(&1["barcode"] || &1["source"]))
    |> Enum.take(4)
  end

  # Keep sizes local. Do not select one size from two or treat a decimal
  # quantity as two separate numbers. No format is assumed on a loose item.
  defp pack_size(name) do
    case Regex.scan(
           ~r/\b(\d{1,5}(?:[.,]\d{1,3})?)\s*(kg|gr|g|l|ml|cl)\b/iu,
           String.downcase(name)
         ) do
      [] ->
        nil

      [[_, n, u]] ->
        {count, ""} = Float.parse(String.replace(n, ",", "."))

        {unit, factor} =
          %{
            "kg" => {"g", 1000},
            "gr" => {"g", 1},
            "g" => {"g", 1},
            "l" => {"ml", 1000},
            "ml" => {"ml", 1},
            "cl" => {"ml", 10}
          }[u]

        {unit, count * factor}

      _ ->
        :ambiguous
    end
  end

  defp compatible?(nil, _), do: true
  defp compatible?(:ambiguous, _), do: false
  defp compatible?({unit, n}, f), do: unit == f["unit"] and n == f["pack"]

  defp rank(options, terms, store, size, seen) do
    for {f, name, brand} <- options,
        not MapSet.member?(seen, f["barcode"]),
        compatible?(size, f),
        not Enum.any?(@variants, &conflict?(&1, terms, name)),
        matches = Enum.filter(terms, &matches?(&1, name ++ brand)),
        length(matches) * 3 >= 2 * length(terms),
        Enum.any?(matches, &(&1 not in @generic and byte_size(&1) >= 4 and matches?(&1, name))),
        f["verdict"] != "blocked",
        not Barcode.blocked?(f["name"]),
        not Barcode.blocked?(f["ingredients"]),
        "seitan" not in name do
      {{-length(matches), length(name), f["name"], f["barcode"]}, Map.put(f, "store", store)}
    end
    |> Enum.sort()
    |> Enum.take(4)
    |> Enum.map(&elem(&1, 1))
  end

  defp matches?(term, words) do
    term in words or (byte_size(term) >= 4 and Enum.any?(words, &String.starts_with?(&1, term)))
  end

  defp conflict?(group, terms, name) do
    a = Enum.filter(group, &(&1 in terms))
    b = Enum.filter(group, &(&1 in name))
    a != [] and b != [] and a != b
  end
end
