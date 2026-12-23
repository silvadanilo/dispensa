defmodule Dispensa.Discovery.Amazon do
  @moduledoc """
  A rotating public Amazon.it search. Results are leads, never catalogue
  foods. Comparison values belong to the named reference, not the ASIN.
  """
  alias Dispensa.{Barcode, Plan, Stores}
  alias Dispensa.Discovery.Ranking

  @queries [
    "bistecche di soia",
    "semi di canapa decorticati",
    {:fresh, "tofu al naturale"},
    "semi di chia",
    "granulare di soia",
    "seitan al naturale",
    "fiocchi di soia",
    {:fresh, "seitan al naturale"},
    "lievito alimentare in scaglie"
  ]
  @kinds [
    {"bistecche", ~r/\bbistecche di soia\b/iu,
     ~r/^farina di soia parzialmente degrassata e ristrutturata, acqua$/iu},
    {"granulare", ~r/\b(?:granulare di soia|soia granulare)\b/iu,
     ~r/^(?:farina di )?soia(?: degrassata)?$/iu},
    {"fiocchi", ~r/\bfiocchi di soia\b/iu, ~r/^(?:fiocchi di )?soia(?: decorticata)?$/iu},
    {"canapa", ~r/\bsemi di canapa decorticati\b/iu,
     ~r/^semi di canapa(?: decorticati)?(?: \(cannabis sativa l\.\))?$/iu},
    {"chia", ~r/\bsemi di chia\b/iu, ~r/^semi di chia(?: \(salvia hispanica\))?$/iu},
    {"tofu", ~r/\btofu (?:al )?naturale\b/iu,
     ~r/^acqua, (?:semi di )?soia(?: \(\d{1,2}%\))?(?:, (?:coagulante: )?(?:cloruro di magnesio|solfato di calcio|nigari))?$/iu},
    {"seitan", ~r/\bseitan (?:al )?naturale\b/iu,
     ~r/^(?:acqua, glutine di (?:frumento|grano)|glutine di (?:frumento|grano), acqua)(?:, sale)?$/iu},
    {"lievito", ~r/\blievito (?:alimentare|nutrizionale)\b/iu,
     ~r/^lievito (?:alimentare|nutrizionale)(?: inattivo)?$/iu}
  ]
  @references %{
    "tofu" => {"off-8012666040292", 100},
    "granulare" => {"kr-granulare-di-soia-bio-1-kg", 30},
    "fiocchi" => {"kr-fiocchi-di-soia-bio-2-kg", 30},
    "canapa" => {"kr-semi-di-canapa-decorticati-bio-1-kg", 10},
    "chia" => {"kr-semi-di-chia-bio-1-kg", 10}
  }
  @link ~r"\[\*\*([^\]\n]{3,300})\*\*\]\(https://www\.amazon\.it/(?:[-\w%]+/)*dp/([A-Z0-9]{10})(?=[/?#)])"u
  @initial "priv/discovery/amazon.json"
  @external_resource @initial
  @seed @initial |> File.read!() |> Jason.decode!()
  @fresh "almBrandId=QW1hem9uIEZyZXNo&"

  def items(state), do: state["items"] || @seed
  def url(asin), do: "https://www.amazon.it/dp/" <> asin
  def id(asin), do: "amazon-" <> asin

  def search_term(input) do
    case Regex.run(
           ~r"\Ahttps://(?:www\.)?amazon\.it/(?:[-\w%]+/)*dp/([A-Z0-9]{10})(?:[/?#]|\z)"u,
           String.trim(input)
         ) do
      [_, asin] -> asin
      _ -> String.slice(input, 0, 90)
    end
  end

  def scan(old, cursor, get) do
    {query, fresh} =
      case Enum.at(@queries, rem(cursor, length(@queries))) do
        {:fresh, query} -> {query, true}
        query -> {query, false}
      end

    scope = if fresh, do: "i=amazonfresh&" <> @fresh, else: ""
    path = "s?k=" <> URI.encode_www_form(query) <> "&" <> scope <> "language=it_IT"
    checked = old["checked"] || []

    with {:ok, page} <- page(get, path),
         {:ok, links} <- links(page, fresh) do
      batch =
        links
        |> Enum.filter(fn [title, _] -> kind(title) != nil end)
        |> Enum.map(&List.last/1)
        |> Enum.uniq()
        |> Enum.sort_by(
          fn asin -> Enum.find_index(checked, &(&1 == asin)) || length(checked) end,
          :desc
        )
        |> Enum.take(4)

      Enum.reduce_while(batch, {:ok, items(old), checked}, fn asin, {:ok, rows, history} ->
        brand = if fresh, do: @fresh, else: ""

        case page(get, "dp/#{asin}?#{brand}language=it_IT") do
          {:ok, detail} ->
            if exact_asin?(asin, detail) do
              rows = update(rows, asin, detail, fresh)
              history = [asin | List.delete(history, asin)] |> Enum.take(120)
              {:cont, {:ok, Map.take(rows, history ++ Map.keys(@seed)), history}}
            else
              {:halt, {:partial, :layout, rows, history}}
            end

          {:error, reason} ->
            {:halt, {:partial, reason, rows, history}}
        end
      end)
    end
  end

  # Fresh can show links from other departments after its empty state.
  defp links(page, fresh) do
    cond do
      fresh and page =~ ~r/^## Nessun risultato per la ricerca in Amazon Fresh\.\s*$/m ->
        {:ok, []}

      true ->
        case Regex.scan(@link, page, capture: :all_but_first) do
          [] -> {:error, :layout}
          links -> {:ok, links}
        end
    end
  end

  defp update(rows, asin, detail, fresh) do
    # A Fresh search alone is not evidence that the offer is from Fresh.
    sellers =
      Regex.scan(~r/^(?:Venduto da|Sold by):?[ \t\n]+([^\n]+)$/imu, detail,
        capture: :all_but_first
      )
      |> List.flatten()
      |> Enum.uniq()

    from_fresh = sellers in [["AmazonFresh"], ["Amazon Fresh"]]

    cond do
      fresh and not from_fresh ->
        if sellers != [] and rows[asin]["store"] == "Amazon Fresh",
          do: Map.delete(rows, asin),
          else: rows

      item = parse_product(detail) ->
        item = if from_fresh, do: Map.put(item, "store", "Amazon Fresh"), else: item
        Map.put(rows, asin, enrich(asin, item))

      true ->
        Map.delete(rows, asin)
    end
  end

  defp enrich(asin, item) do
    with %{"title" => title} = previous <- @seed[asin],
         true <- item["name"] == title and item["type"] == previous["type"] do
      Map.merge(item, Map.take(previous, ~w(brand pack reason name manufacturer_source)))
    else
      _ -> item
    end
  end

  defp page(get, path) do
    with {:ok, raw} <- get.(path),
         {:ok, %{"status" => "completed", "statusCode" => 200, "markdown" => text}} <-
           Jason.decode(raw),
         true <- is_binary(text) and byte_size(text) in 1..500_000 do
      {:ok, text}
    else
      {:error, reason} when is_atom(reason) -> {:error, reason}
      _ -> {:error, :layout}
    end
  end

  defp kind(title) do
    # A comparison in the title is not an ingredient. Still check the rest
    # of the title and every ingredient declaration independently.
    description = String.replace(title, ~r/\balternativa vegetale alla carne\b/iu, "")

    if not Barcode.blocked?(description) and
         not Regex.match?(
           ~r/https?:|@|[<>]|\d{9}|animali|cosmetic|mangime|capsule|lettiera|riepilogo del prodotto|\bolio di semi\b/iu,
           title
         ) do
      case Enum.filter(@kinds, fn {_, pattern, _} -> Regex.match?(pattern, title) end) do
        [match] -> match
        _ -> nil
      end
    end
  end

  # Require the exact ASIN, a matching product heading and, for ranking,
  # simple ingredients. The listing title alone cannot qualify a product.
  @doc false
  def parse(asin, text) do
    if exact_asin?(asin, text), do: parse_product(text)
  end

  # Amazon's details appear as a bullet or a flattened table. Product
  # links elsewhere on the page (e.g. similar items) are not identifiers.
  @asin ~r/^(?:- \*\*ASIN\*\*:|(?:- )?ASIN|\| ASIN \|)\s+([A-Z0-9]{10})(?:[ \t]+(?:Media recensioni|\|))?[ \t\r]*$/m
  @ingredients ~r/^\x23{2,6} (?:Ingredienti|Ingredients):?[ \t\r]*\n(.*?)(?=^\* \* \*|^\x23{1,6} |\z)/imsu

  defp exact_asin?(asin, text) do
    ids = Regex.scan(@asin, text, capture: :all_but_first)
    Enum.uniq(ids) == [[asin]]
  end

  defp parse_product(text) do
    with [title] <-
           Regex.scan(~r/^# ([^\n]{3,300})$/mu, text, capture: :all_but_first)
           |> List.flatten()
           |> Enum.reject(&String.starts_with?(&1, "Riepilogo del prodotto:"))
           |> Enum.filter(fn title ->
             Enum.any?(@kinds, fn {_, re, _} -> Regex.match?(re, title) end)
           end)
           |> Enum.uniq(),
         {type, _, allowed} <- kind(title),
         false <- Regex.match?(~r/^(?:\x23{2,6} )?(?:Ingredienti|Ingredients):[ \t]*\S/imu, text),
         sections <- Regex.scan(@ingredients, text, capture: :all_but_first),
         true <- sections != [] or not Regex.match?(~r/\b(?:ingredienti|ingredients)\b/iu, text),
         labels =
           Enum.map(sections, fn [label] ->
             label
             |> String.replace("\\*", "")
             |> String.trim()
             |> String.split(~r/\n+/u, trim: true)
           end),
         true <- Enum.all?(labels, &compatible?(&1, allowed)) do
      name =
        title |> String.replace("\\|", "·") |> String.split(" · ") |> hd() |> String.slice(0, 90)

      item = %{"name" => name, "type" => type, "date" => Date.to_iso8601(Date.utc_today())}

      case labels do
        [] ->
          Map.put(
            item,
            "reason",
            "Ingredienti non riportati. Controlla la composizione e gli allergeni sulla confezione."
          )

        [[first | _] | _] ->
          traces = labels |> Enum.flat_map(&tl/1) |> Enum.uniq()
          Map.put(item, "ingredients", Enum.join([first | traces], "\n"))
      end
    else
      _ -> nil
    end
  end

  defp compatible?([], _), do: false

  defp compatible?([text | traces], allowed) do
    clean =
      text
      |> String.trim()
      |> String.trim_trailing(".")
      |> String.trim_trailing("*")
      |> String.replace(~r/^100\s*%\s*/, "")
      |> String.replace(~r/\s+(?:bio|biologic[ioa]|biologici)(?: di qualità superiore)?$/iu, "")
      |> String.trim_trailing(".")

    Regex.match?(allowed, clean) and length(traces) <= 1 and
      Enum.all?(traces, &Regex.match?(~r/^Può contenere: [\p{L} ,.-]{1,160}$/iu, &1))
  end

  def store(row), do: row["store"] || "Amazon"

  def draft(asin, row) do
    row
    |> Map.take(~w(name brand type pack ingredients reason manufacturer_source date))
    |> Map.merge(%{
      "asin" => asin,
      "store" => store(row),
      "source" => url(asin),
      "unit" => "g",
      "gluten" => row["type"] == "seitan"
    })
  end

  # Never copy a comparable food's nutrition, barcode or pack to the draft.
  def rank(rows, foods, body) do
    preferred = body["stores"]["preferred"] || []
    shops = if body["stores"]["strict"], do: preferred, else: []

    pairs =
      for {asin, row} <- rows,
          is_binary(row["ingredients"]) and row["ingredients"] != "" and is_nil(row["reason"]),
          !body["ratings"][id(asin)],
          {ref, grams} <- [reference(row["type"], foods)],
          is_map(ref),
          !ref["duplicate_of"] && !ref["manual_only"],
          !body["ratings"][ref["id"]],
          Map.get(body["stock"], ref["id"], 0) == 0,
          offer = draft(asin, row),
          not Stores.outside?(offer, shops) do
        comparable = Map.take(ref, ~w(kcal protein carbs fat fiber salt))

        food =
          offer
          |> Map.merge(comparable)
          |> Map.merge(%{
            "estimated" => true,
            "id" => id(asin),
            "reference" => ref["source"],
            "reference_name" => ref["name"],
            "grams" => grams
          })

        {food, nil}
      end

    avoided =
      Plan.containing(Map.new(pairs, fn {f, _} -> {f["id"], f} end), body["plan"]["avoid"])

    pairs
    |> Enum.reject(fn {row, _} -> row["id"] in avoided end)
    |> Enum.sort_by(
      fn {row, _} -> {Stores.preferred?(row, preferred), row["date"], row["asin"]} end,
      :desc
    )
    |> Enum.uniq_by(fn {row, _} -> row["type"] end)
    |> Ranking.rank(body["targets"], body["profile"]["goal"], body["ratings"], foods)
  end

  defp reference("bistecche", _) do
    {%{
       "id" => "bistecche-soia",
       "name" => "Bistecche di soia (guida Tibiona)",
       "kcal" => 318,
       "protein" => 50.5,
       "carbs" => 19.2,
       "fat" => 0.65,
       "fiber" => 16.7,
       "salt" => 0.01,
       "source" => "https://tibiona.it/blog/bistecche-di-soia"
     }, 30}
  end

  defp reference(type, foods) do
    case @references[type] do
      {id, grams} -> {foods[id], grams}
      nil -> nil
    end
  end
end
