# What the recipes read of the sites (the cache of `mix dispensa.sources`) would
# prove if approved, and what the approved ones prove, against the internal
# corpus alone. Offline, nothing is written and nothing gets approved. With
# `--candidates FILE` it writes there, to be reviewed, the recipes behind each
# swap that only they would prove.
#
#     MIX_ENV=test mix run --no-start scripts/measure_sources.exs
#
# A swap is a technique, a role, an alternative role and the form that would
# fill it. It counts as proven when some dish the technique could make with it
# is confirmed by `Dispensa.Substitutions.technique/4`, the rule of the app: the
# whole dish (every other written role), or any dish it cannot do without.
alias Dispensa.{Corpus, Kitchen, Sources, Substitutions}
alias Dispensa.DynamicRecipes.{Ingredients, Pantry, Templates}

Application.ensure_all_started(:jason)

foods = Kitchen.catalog("catalog")
groups = Ingredients.group(foods, %{}, true)
registry = Sources.registry()
manifest = Corpus.manifest()

records =
  for source <- Sources.allowed(registry),
      {_, %{} = facts} <- Sources.cached(source["id"]),
      {%{} = record, _} <- [Sources.Record.from(facts, source, "-")],
      do: record

approved = Sources.approved(Sources.records(Sources.read("priv/imported_recipes.json"), registry))

with_records = fn records ->
  Corpus.build(Map.update!(manifest, "sources", &(&1 ++ Sources.manifest_entries(records))))
end

internal = Corpus.build(manifest)
wider = with_records.(records)
kept = with_records.(approved)

kind = fn
  "pasta" <> _ -> "pasta"
  form -> form
end

# One product for each form a role can take in a technique.
forms = fn template, role ->
  for {food, label} <- Map.get(groups, role, []),
      Templates.accepts?(template.id, role, label),
      reduce: %{} do
    acc -> Map.put_new(acc, kind.(Corpus.form(food)), food["id"])
  end
end

present = fn
  present, roles, {:at_least, n, choices} ->
    Enum.count(choices, &present.(present, roles, &1)) >= n

  _, roles, choices ->
    Enum.any?(List.wrap(choices), &(&1 in roles))
end

subsets = fn list -> Enum.reduce(list, [[]], fn x, acc -> acc ++ Enum.map(acc, &[x | &1]) end) end

techniques = Enum.uniq_by(Templates.all() ++ Pantry.extras(), & &1.id)

swaps =
  for template <- techniques,
      {base, alternatives} <- Pantry.alternatives(template.id),
      role <- alternatives,
      not Pantry.written?(template.id, role),
      not Keyword.has_key?(template.roles, role),
      {form, id} <- forms.(template, role) do
    others = for {other, _} <- template.roles, other != base, do: other

    %{
      template: template,
      role: role,
      form: form,
      id: id,
      tofu: Substitutions.guarded?(role),
      others: Map.new(others, &{&1, forms.(template, &1)})
    }
  end

proof = fn swap, corpus, mode ->
  requirements = Pantry.requirements(swap.template)

  corpus.sources
  |> Enum.flat_map(& &1.variants)
  |> Enum.filter(&Corpus.covers?(&1, swap.form))
  |> Enum.flat_map(fn variant ->
    found =
      for {role, by_form} <- swap.others,
          {_, id} <- [Enum.find(by_form, fn {form, _} -> Corpus.covers?(variant, form) end)],
          do: %{id: id, role: role}

    case mode do
      :whole ->
        if length(found) == map_size(swap.others), do: [found], else: []

      :any ->
        Enum.filter(subsets.(found), fn parts ->
          roles = [swap.role | Enum.map(parts, & &1.role)]
          Enum.all?(requirements, &present.(present, roles, &1))
        end)
    end
  end)
  |> Enum.uniq()
  |> Enum.find_value(fn parts ->
    parts = [%{id: swap.id, role: swap.role} | parts]
    context = %{foods: foods, corpus: corpus}

    [{_, result}] = Substitutions.technique(swap.template, parts, [swap.role], context)
    if result.status == :confirmed, do: result.sources
  end)
end

name = &"#{&1.template.id}: #{&1.role} = #{&1.form}"

IO.puts(
  "sources: #{length(internal.sources)} internal, #{length(records)} read, #{length(approved)} approved"
)

for {title, set} <- [
      {"tofu (blocked until proven)", Enum.filter(swaps, & &1.tofu)},
      {"all technique alternatives", swaps}
    ],
    mode <- [:whole, :any] do
  before = Enum.filter(set, &proof.(&1, internal, mode))
  later = Enum.filter(set, &proof.(&1, wider, mode))
  now = Enum.filter(set, &proof.(&1, kept, mode))

  IO.puts(
    "\n#{title}, #{mode} dish: #{length(set)} swaps, proven #{length(before)} internal, " <>
      "#{length(later)} with all read, #{length(now)} with the approved"
  )

  if mode == :any or title =~ "tofu" do
    for swap <- later -- before do
      mark = if swap in now, do: "approved", else: "not approved"
      IO.puts("  + #{name.(swap)} (#{mark})")
    end
  end
end

with ["--candidates", file] <- System.argv() do
  unproven = Enum.reject(swaps, &proof.(&1, internal, :any))

  lines =
    for record <- records,
        one = %{internal | sources: Corpus.build(%{manifest | "sources" => Sources.manifest_entries([record])}).sources},
        swap <- unproven,
        proof.(swap, one, :any),
        do: Jason.encode!(%{"swap" => name.(swap), "tofu" => swap.tofu, "record" => record})

  File.write!(file, Enum.map(lines, &[&1, "\n"]))
end
