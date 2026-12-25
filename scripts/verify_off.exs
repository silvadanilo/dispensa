# MIX_ENV=test mix run --no-start scripts/verify_off.exs tmp/off-meals.jsonl
# Try each archive product in the bundled catalogue. Only synthetic data.
alias Dispensa.{Bands, Kitchen, Kitchens, Menu, Offers, Plates}

[path | opts] = System.argv()
true = opts in [[], ["--valutati"]]
Application.put_env(:dispensa, Menu, [])
Bands.start()
foods = Kitchen.catalog("catalog")
recipes = Kitchen.catalog("recipes")
today = ~D[2027-01-11]
base = Kitchens.planned(Kitchen.initial(), %{"stores" => [], "favour" => []}, today)
index = Bands.index(foods)

IO.inspect({map_size(index), Enum.count(index, fn {_, i} -> i.eligible end)},
  label: "Catalogo e idonei"
)

trial = fn id, role, band ->
  slots =
    cond do
      Plates.role?(role) -> ~w(dinner lunch snack breakfast)
      band == "C" -> ~w(snack breakfast dinner lunch)
      true -> ~w(breakfast snack dinner lunch)
    end

  Enum.find_value(slots, fn slot ->
    offers =
      Offers.find(base, today, slot, foods, recipes, today, %{
        query: "",
        with: [id],
        home: false
      })

    Enum.find_value(offers.shop, fn idea ->
      recipe = idea.recipe
      items = Kitchen.items(idea.meal, %{recipe["id"] => recipe})

      if is_number(items[id]) and items[id] > 0 do
        %{
          slot: slot,
          name: recipe["name"],
          amount: items[id],
          unit: foods[id]["unit"],
          minutes: recipe["total"]
        }
      end
    end)
  end)
end

%{"items" => archive} =
  "priv/discovery/off-20261222.json.gz" |> File.read!() |> :zlib.gunzip() |> Jason.decode!()

reviewed = opts == ["--valutati"]
file = if reviewed, do: "off_valutati", else: "off_auto"
generated = Jason.decode!(File.read!("priv/products/#{file}.json"))

codes =
  if reviewed,
    do: MapSet.new(generated, &String.replace_prefix(&1["id"], "off-", "")),
    else: MapSet.new(archive, & &1["code"])

for %{"id" => "off-" <> code = id} = food <- generated do
  ^food = Map.fetch!(foods, id)
  barcode = if reviewed and code == "80417927", do: "8076809546478", else: code
  true = code in codes and food["barcode"] == Dispensa.Barcode.normalize(barcode)
  true = index[id].eligible == (food["manual_only"] != true)
end

selected = MapSet.new(generated, & &1["id"])

products =
  for {id, food} <- foods,
      code = if(id in selected, do: String.replace_prefix(id, "off-", ""), else: food["barcode"]),
      code in codes,
      do: {code, id}

results =
  products
  |> Enum.sort()
  |> Task.async_stream(
    fn {code, id} ->
      %{eligible: eligible, role: role, band: band} = index[id]
      dish = if eligible, do: trial.(id, role, band)
      %{code: code, id: id, generated: id in selected, eligible: eligible, role: role, dish: dish}
    end,
    max_concurrency: 6,
    timeout: :infinity
  )
  |> Enum.map(fn {:ok, result} -> result end)

for {name, rows} <- Enum.group_by(results, &if(&1.generated, do: :generated, else: :existing)) do
  IO.inspect({name, length(rows), Enum.count(rows, & &1.eligible), Enum.count(rows, & &1.dish)},
    label: "Gruppo, prodotti, idonei, con un piatto su richiesta"
  )

  IO.inspect(Enum.frequencies_by(Enum.reject(rows, & &1.dish), & &1.role), label: "Senza piatto")
end

File.write!(path, Enum.map(results, &[Jason.encode!(&1), "\n"]))
if reviewed, do: true = Enum.all?(results, &(&1.eligible == not is_nil(&1.dish)))
