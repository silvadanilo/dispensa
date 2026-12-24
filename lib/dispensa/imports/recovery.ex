defmodule Dispensa.Imports.Recovery do
  @moduledoc """
  Store-specific product identities and optional online leads. The identity
  can be linked before the nutrition panel is available. Preview values
  remain separate from the foods used by stock and meal calculations.
  """
  alias Dispensa.{Barcode, Stores}
  alias Dispensa.Discovery.NameSearch
  alias Dispensa.Imports.Review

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

  @size ~r/\b(\d{1,5}(?:[.,]\d{1,3})?)\s*(kg|gr|g|l|ml|cl)\b/iu
  @local_sources for %{"source" => "https://" <> _} = f <- @partial,
                     is_nil(f["barcode"]),
                     do: f["source"]
  @receipt_sources for %{"source" => source, "receipt_only" => true} <- @partial,
                       into: MapSet.new(),
                       do: source
  @preview_fields ~w(source reason ingredients gluten unit pack nutrition_checked kcal protein carbs fat) ++
                    Dispensa.Nutrients.keys()

  # Only catalogue-specific URLs are stable keys. In particular, never
  # merge unrelated personal products using the default label as a source.
  def identity_id(f) do
    cond do
      code = Barcode.normalize(f["barcode"]) ->
        "raw-" <> code

      MapSet.member?(@receipt_sources, f["source"]) and f["receipt_only"] != true ->
        nil

      # A curated card can replace its former receipt reference entirely.
      # Keep the old source key without leaving a second card in drafts.
      is_nil(f["barcode"]) and
          (f["source"] in @local_sources or
             (f["former_receipt_identity"] == true and match?("https://" <> _, f["source"]))) ->
        "raw-local-" <> Review.fingerprint(f["source"])

      true ->
        nil
    end
  end

  def identities(snapshot, foods) do
    base = base_identities()

    if foods === base.foods and snapshot.candidates === base.candidates do
      base.identities
    else
      build_identities(snapshot, foods)
    end
  end

  defp base_identities do
    key = {__MODULE__, :base_identities}

    case :persistent_term.get(key, nil) do
      nil ->
        snap = Dispensa.Discovery.base_snapshot_data()
        ids = build_identities(snap, snap.foods)
        data = %{foods: snap.foods, candidates: snap.candidates, identities: ids}
        :persistent_term.put(key, data)
        data

      data ->
        data
    end
  end

  defp build_identities(snapshot, foods) do
    codes =
      for {_, f} <- foods, code = Barcode.normalize(f["barcode"]), into: MapSet.new(), do: code

    sources = for {_, f} <- foods, f["source"], into: MapSet.new(), do: f["source"]

    pending =
      for {code, f} <- snapshot.candidates,
          is_binary(code) and code == f["barcode"],
          not MapSet.member?(codes, code),
          f["check"] not in ["blocked", "duplicate"],
          do: f

    local = Enum.reject(@partial, &(!&1["receipt_only"] && MapSet.member?(sources, &1["source"])))

    for f <- pending ++ local,
        id = identity_id(f),
        preview = f["preview"] || %{},
        is_map(preview),
        is_binary(f["name"]) and String.trim(f["name"]) != "",
        f["verdict"] != "blocked" and preview["verdict"] != "blocked",
        ingredients = preview["ingredients"] || f["ingredients"] || "",
        not Barcode.blocked?(f["name"]) and not Barcode.blocked?(ingredients),
        into: %{} do
      # Nutritional metadata must not overwrite the actual product, chain
      # or barcode. Never infer grams from a missing measurement.
      unit = preview["unit"] || f["unit"]
      pack = preview["pack"] || f["pack"]

      identity =
        f
        |> Map.take(~w(name brand store source barcode receipt_only sources article_codes))
        |> Map.merge(%{
          "id" => id,
          "also_at" => f["also_at"] || %{},
          "preview" => Map.take(preview, @preview_fields),
          "reason" => preview["reason"] || f["reason"],
          "ingredients" => ingredients,
          "unit" => if(unit in ~w(g ml), do: unit),
          "pack" => if(unit in ~w(g ml) and is_number(pack) and pack > 0, do: pack)
        })
        |> Map.reject(fn {_, value} -> is_nil(value) end)

      {id, identity}
    end
  end

  # Resolve against the independent identity index even if the same
  # description has candidates in the nutritional catalogue.
  def suggestions(rows, identities, store) do
    if store in Stores.retailers() do
      options = Map.filter(identities, fn {_, f} -> store in Stores.outlets(f) end)

      products =
        for %{key: key, product: p, lines: [_ | _]} = row <- rows,
            row.match != :excluded and p["expense_only"] != true and
              is_nil(p["barcode_candidate"]),
            not Barcode.blocked?(p["name"]),
            product = measured(p),
            do: Map.put(product, "key", key)

      # Review handles abbreviations and brand, store, variant and size
      # conflicts. Supply one line per key to select its receipt matcher.
      lines = for p <- products, do: %{"key" => p["key"], "paid_cents" => 0}
      doc = %{"products" => products, "receipt" => %{"lines" => lines}}

      for r <- Review.rows(doc, options, %{}, store),
          r.candidates != [],
          is_nil(r.product["barcode"]) or r.match == :barcode,
          terms = tokens(r.product["name"]),
          ids =
            Enum.reject(r.candidates, fn id ->
              item = identities[id]
              name = tokens(item["name"])
              # Do not show an ingredient warning on a generic or partial match.
              (item["receipt_only"] == true and name -- terms != []) or
                Enum.any?(@variants, &conflict?(&1, terms, name))
            end),
          ids != [],
          into: %{},
          do: {r.key, Enum.take(ids, 4)}
    else
      %{}
    end
  end

  # Separate printed sizes from the name for this search only. Review can
  # then rule out conflicting known packs while allowing an unknown size.
  defp measured(p) do
    text =
      Regex.replace(
        ~r/\b(kg|gr|g|l|ml|cl)\s*(\d{1,5}(?:[.,]\d{1,3})?)\b/iu,
        p["name"],
        "\\2 \\1"
      )

    case pack_size(text) do
      nil ->
        p

      :ambiguous ->
        nil

      {unit, pack} ->
        if (is_nil(p["unit"]) or p["unit"] == unit) and (is_nil(p["pack"]) or p["pack"] == pack) do
          name = String.replace(text, @size, " ")
          Map.merge(p, %{"name" => name, "unit" => unit, "pack" => pack})
        end
    end
  end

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
      for f <- leads, !f["receipt_only"], shop <- Stores.outlets(f), reduce: %{} do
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
         Enum.any?(terms, &(byte_size(&1) >= 4 and &1 not in @generic)),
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

  # Include page references both on arrival and on refresh. Two different
  # receipt rows can have outstanding drafts from the same OFF page.
  def seen(foods) do
    for {_, food} <- foods,
        value <- [food["barcode"], food["source"]],
        value,
        into: MapSet.new(),
        do: value
  end

  def seen?(seen, f) do
    MapSet.member?(seen, f["barcode"]) or
      (NameSearch.page_reference?(f) and MapSet.member?(seen, f["source"]))
  end

  def merge(plan, store, hits, foods) do
    options =
      for f <- hits,
          store in Stores.outlets(f),
          is_binary(Barcode.normalize(f["barcode"])) or
            (NameSearch.page_reference?(f) and f["source"] not in @local_sources),
          do: {f, tokens(f["name"]), tokens(f["brand"])}

    seen = seen(foods)

    (rank(options, plan.terms, store, plan.size, seen) ++ plan.drafts)
    |> Enum.reject(&seen?(seen, &1))
    |> Enum.uniq_by(&(&1["barcode"] || &1["source"]))
    |> Enum.take(4)
  end

  # Keep sizes local. Do not select one size from two or treat a decimal
  # quantity as two separate numbers. No format is assumed on a loose item.
  defp pack_size(name) do
    case Regex.scan(@size, String.downcase(name)) do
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

        {unit, Dispensa.Product.round_qty(count * factor)}

      _ ->
        :ambiguous
    end
  end

  defp compatible?(nil, _), do: true
  defp compatible?(:ambiguous, _), do: false
  defp compatible?({unit, n}, f), do: unit == f["unit"] and n == f["pack"]

  defp rank(options, terms, store, size, seen) do
    for {f, name, brand} <- options,
        not seen?(seen, f),
        compatible?(size, f),
        not Enum.any?(@variants, &conflict?(&1, terms, name)),
        matches = Enum.filter(terms, &matches?(&1, name ++ brand)),
        length(matches) * 3 >= 2 * length(terms),
        Enum.any?(matches, &(&1 not in @generic and byte_size(&1) >= 4 and matches?(&1, name))),
        f["verdict"] != "blocked",
        not Barcode.blocked?(f["name"]),
        not Barcode.blocked?(f["ingredients"]) do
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
