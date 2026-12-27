defmodule Dispensa.Product do
  def stores, do: Dispensa.Stores.labels()
  def uid, do: "my-" <> Base.url_encode64(:crypto.strong_rand_bytes(12), padding: false)

  def number(v, min, max) when is_binary(v) do
    trimmed = v |> String.trim() |> String.replace(",", ".")

    if Regex.match?(~r/\A\d+(?:\.\d+)?\z/, trimmed) do
      case Float.parse(trimmed) do
        {q, ""} when q >= min and q <= max ->
          if q == round(q), do: round(q), else: Float.round(q, 2)

        _ ->
          nil
      end
    end
  end

  def number(_, _, _), do: nil

  def round_qty(n) when is_integer(n), do: n

  def round_qty(n) when is_float(n) do
    r = Float.round(n, 4)
    if r == round(r), do: round(r), else: r
  end

  def round_qty(other), do: other

  def from_form(p, draft) do
    ingredients = String.trim(p["ingredients"] || "")
    name = String.trim(p["name"] || "")
    brand = String.trim(p["brand"] || "")
    pack = number(p["pack"], 1, 50000)
    raw_barcode = String.trim(p["barcode"] || "")

    barcode =
      if raw_barcode == "",
        do: draft["barcode"],
        else: Dispensa.Barcode.normalize(raw_barcode)

    optional = Dispensa.Nutrients.personal(p)

    macros =
      Map.new(~w(kcal protein carbs fat), fn k ->
        {k, number(p[k], 0, if(k == "kcal", do: 1000, else: 100))}
      end)

    cond do
      not (String.length(name) in 2..90 and String.length(brand) <= 80 and
             String.length(ingredients) <= 3000 and p["unit"] in ~w(g ml) and
               p["store"] in stores()) ->
        {:error, "Verifica nome, ingredienti, negozio e unità."}

      raw_barcode != "" and is_nil(barcode) ->
        {:error, "Controlla le cifre del codice a barre."}

      Enum.any?(Map.values(macros), &is_nil/1) or (p["pack"] not in [nil, ""] and is_nil(pack)) ->
        {:error, "Verifica le quantità e i quattro valori per 100 g o ml."}

      Enum.any?(Map.values(optional), &is_nil/1) ->
        {:error, "Verifica i valori facoltativi per 100 g o ml. Lascia vuoti quelli sconosciuti."}

      Enum.any?(
        ~w(saturated omega3),
        &(is_number(optional[&1]) and optional[&1] > macros["fat"] + 0.01)
      ) or
          (is_number(optional["sugars"]) and optional["sugars"] > macros["carbs"] + 0.01) ->
        {:error, "Controlla grassi saturi, omega-3 e zuccheri rispetto ai macro."}

      true ->
        # Read from Open Food Facts: it holds for that barcode only.
        kept = if barcode == draft["barcode"], do: Map.take(draft, ["storage"]), else: %{}

        {:ok,
         macros
         |> Map.merge(optional)
         |> Map.merge(kept)
         |> Map.merge(%{
           "id" => uid(),
           "manual_only" => true,
           "name" => name,
           "brand" => brand,
           "store" => p["store"],
           "unit" => p["unit"],
           "pack" => pack,
           "ingredients" => ingredients,
           "estimated" => false,
           "gluten" => p["gluten"] == "yes",
           "source" => draft["source"] || "Etichetta personale",
           "barcode" => barcode
         })}
    end
  end
end

defmodule Dispensa.LinkWorker do
  use Oban.Worker, queue: :catalog, max_attempts: 1
  @impl true
  def perform(%Oban.Job{args: %{"url" => url, "topic" => topic}}) do
    result = Dispensa.Links.lookup(url)
    Phoenix.PubSub.broadcast(Dispensa.PubSub, topic, {:preview, topic, result})
  end
end

defmodule Dispensa.LookupWorker do
  use Oban.Worker, queue: :catalog, max_attempts: 1
  @impl true
  def perform(%Oban.Job{args: %{"code" => code, "topic" => topic} = args}) do
    result =
      if args["candidate"] == true,
        do: Dispensa.Discovery.Off.lookup(code),
        else: Dispensa.Barcode.lookup(code)

    Phoenix.PubSub.broadcast(Dispensa.PubSub, topic, {:preview, topic, result})
  end
end
