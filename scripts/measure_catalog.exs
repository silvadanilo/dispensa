# MIX_ENV=test mix run --no-start scripts/measure_catalog.exs
# Run in a fresh VM. Only bundled data and a synthetic kitchen are used.
alias Dispensa.{
  Bands,
  Discovery,
  Equivalents,
  Finder,
  Imports,
  Kitchen,
  Kitchens,
  Offers,
  Plan,
  Planner
}

alias Dispensa.DynamicRecipes.Ingredients

measure = fn step ->
  bytes = :persistent_term.info().memory
  IO.puts("#{step} — #{Float.round(bytes / 1_048_576, 1)} MiB")
end

today = ~D[2027-01-11]
recipes = Kitchen.catalog("recipes")
snapshot = Discovery.base_snapshot_data()
foods = Kitchen.catalog("catalog")
body = Kitchens.planned(Kitchen.initial(), %{}, today)

for catalog <- [foods, snapshot.foods] do
  Bands.index(catalog)
  Plan.containing(catalog, ["soia"])
  Ingredients.group(catalog, %{})
  Ingredients.group(catalog, %{}, true)

  Enum.each(catalog, fn {id, food} ->
    Planner.suggestible_food?(id, food)
    Equivalents.estimate(food, :direct)
    Equivalents.estimate(food, :recipe)
  end)
end

eligible = Enum.count(Bands.index(foods), fn {_, i} -> i.eligible and i.roles != [] end)
measure.("Catalogo (#{map_size(foods)} prodotti, #{eligible} idonei con ruolo)")

week = Kitchen.week_id(today)
menu = Kitchen.compose(body, week, foods, recipes, today)
measure.("Menù (#{map_size(Kitchen.meals(menu, week))} pasti)")

Finder.search(foods, "tofu")
Offers.barred(body, foods, "tofu")
measure.("Ricerca")

Imports.Recovery.identities(snapshot, snapshot.foods)
Imports.Identities.resolve(%{"receipt_aliases" => %{"test" => "test"}}, foods)
measure.("Scontrini")
