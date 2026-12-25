# MIX_ENV=test mix run --no-start scripts/verify_equivalents.exs tmp/varianti.json
# Shared catalogue only. No account data, prices, votes, or live calls.
alias Dispensa.{Bands, Equivalents, Kitchen}

[path] = System.argv()
foods = Kitchen.catalog("catalog")
info = Bands.index(foods)

rows =
  for {id, %{eligible: true, roles: roles}} <- info,
      food = foods[id],
      {role, label} <- roles,
      uniq: true do
    {_, unit, basis, variant} = Equivalents.variant(role, label, food)

    %{
      id: id,
      nome: food["name"],
      marca: food["brand"],
      ruolo: role,
      variante: if(is_tuple(variant), do: Tuple.to_list(variant), else: variant),
      unita: unit,
      base: basis,
      diretto: Equivalents.estimate(food, :direct),
      ricetta: Equivalents.estimate(food, :recipe)
    }
  end
  |> Enum.sort_by(&{&1.ruolo, &1.variante, &1.id})

groups = Enum.group_by(rows, &{&1.ruolo, &1.variante, &1.unita, &1.base})
multiple = Enum.count(groups, fn {_, group} -> length(group) > 1 end)
products = Enum.uniq_by(rows, & &1.id)
scored = Enum.count(products, &is_number(&1.diretto))
File.write!(path, Jason.encode!(rows))
IO.puts("#{length(products)} prodotti, #{scored} con stima, #{multiple} gruppi con alternative")
