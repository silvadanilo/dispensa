defmodule Dispensa.Product do
  def stores, do: Dispensa.Stores.labels()
  def uid, do: "my-" <> Base.url_encode64(:crypto.strong_rand_bytes(12), padding: false)

  def number(v, min, max) when is_binary(v) do
    case Float.parse(String.replace(v, ",", ".")) do
      {q, ""} when q >= min and q <= max ->
        if q == round(q), do: round(q), else: Float.round(q, 2)

      _ ->
        nil
    end
  end

  def number(_, _, _), do: nil

  def from_form(p, draft) do
    ingredients = String.trim(p["ingredients"] || "")
    name = String.trim(p["name"] || "")
    brand = String.trim(p["brand"] || "")
    {v, reason} = Dispensa.Barcode.classify(ingredients)
    pack = number(p["pack"], 1, 50000)

    optional = Dispensa.Nutrients.personal(p)

    macros =
      Map.new(~w(kcal protein carbs fat), fn k ->
        {k, number(p[k], 0, if(k == "kcal", do: 1000, else: 100))}
      end)

    cond do
      draft["verdict"] == "blocked" ->
        {:error, draft["reason"]}

      v == "blocked" ->
        {:error, reason}

      String.contains?(String.downcase(name <> " " <> ingredients), "seitan") ->
        {:error, "Il seitan è escluso dai tuoi menù."}

      p["confirmed"] != "yes" or ingredients == "" ->
        {:error, "Controlla gli ingredienti e conferma che il prodotto è vegano."}

      not (String.length(name) in 2..90 and String.length(brand) <= 80 and
             String.length(ingredients) <= 3000 and p["unit"] in ~w(g ml) and
               p["store"] in stores()) ->
        {:error, "Verifica nome, ingredienti, negozio e unità."}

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
        {:ok,
         Map.merge(Map.merge(macros, optional), %{
           "id" => uid(),
           "name" => name,
           "brand" => brand,
           "store" => p["store"],
           "unit" => p["unit"],
           "pack" => pack,
           "ingredients" => ingredients,
           "estimated" => false,
           "gluten" => p["gluten"] == "yes",
           "source" => draft["source"] || "Etichetta personale",
           "barcode" => draft["barcode"]
         })}
    end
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
