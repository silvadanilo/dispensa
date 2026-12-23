# MIX_ENV=test mix run --no-start scripts/verify_off.exs tmp/off-meals.jsonl
# Try each generated barcode in the real meal search. Only synthetic data.
alias Dispensa.{Bands, Kitchen, Kitchens, Menu, Offers, Plates}

[path] = System.argv()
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

trial = fn %{"id" => id, "barcode" => code} = food ->
  ^food = Map.fetch!(foods, id)
  %{eligible: true, role: role, band: band} = index[id]

  slots =
    cond do
      Plates.role?(role) -> ~w(dinner lunch snack breakfast)
      band == "C" -> ~w(snack breakfast dinner lunch)
      true -> ~w(breakfast snack dinner lunch)
    end

  dish =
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
            unit: food["unit"],
            minutes: recipe["total"]
          }
        end
      end)
    end)

  %{code: code, role: role, dish: dish}
end

results =
  File.read!("priv/products/off_auto.json")
  |> Jason.decode!()
  |> Task.async_stream(trial, max_concurrency: 6, timeout: :infinity)
  |> Enum.map(fn {:ok, result} -> result end)

IO.inspect(Enum.count(results, & &1.dish), label: "Con un piatto su richiesta")
IO.inspect(Enum.frequencies_by(Enum.reject(results, & &1.dish), & &1.role), label: "Senza piatto")
File.write!(path, Enum.map(results, &[Jason.encode!(&1), "\n"]))
