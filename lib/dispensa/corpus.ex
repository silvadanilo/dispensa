defmodule Dispensa.Corpus do
  @moduledoc """
  The approved recipes that can prove a substitution. A source is one version of
  one recipe: the dishes written by hand in `priv/recipes.json` and
  `priv/ideas.json`, listed in `priv/corpus.json`, and the external ones that
  were reviewed and approved (`Dispensa.Sources`), each with its id and
  revision. Nothing made by a model, only imported or voted by a person is ever
  a source.

  An internal source holds a digest of its ingredients, amounts and steps: a
  recipe that changes stops counting until somebody reads it again. A source in `withdrawn`
  stops counting too. An external one carries its `ingredients` in the manifest
  instead. Past meals never depend on any of this.

  The editor writes two things the files do not say: `taste`, sweet or savoury,
  and `blended`, the forms that are blended into a cream in that recipe.

  A recipe may name a food in general, «latte vegetale»: the form is then one of
  `generics/0`, and it is evidence for each product of that kind, as candidate or
  beside it. A precise name is evidence for itself alone.

  Under
  `incompatible` go the documented clashes, as `{candidate, with, taste}`.
  """
  alias Dispensa.{Bands, Kitchen, Sources}

  @reason "abbinamento da verificare"

  # What the cook chooses when a recipe names only the kind. No coconut milk and
  # no flavoured drink or yogurt; «crema vegetale» is left out, it holds coconut.
  @generics %{
    "generico:bevanda vegetale" => [
      "bevanda di soia",
      "bevanda di avena",
      "bevanda di riso",
      "bevanda di mandorla",
      "bevanda di avena e mandorla",
      "bevanda di riso e mandorle",
      "bevanda di riso e nocciola",
      "bevanda di nocciola",
      "bevanda di farro",
      "bevanda di miglio",
      "bevanda di origine vegetale"
    ],
    "generico:yogurt vegetale" => ["soia fermentata bianca", "yogurt vegetale"],
    "generico:panna vegetale" => [
      "panna vegetale",
      "crema da cucina vegetale",
      "crema di riso da cucina"
    ],
    "generico:frutta secca" => ["frutta secca", "anacardi"],
    "generico:crema di frutta secca" => [
      "crema di arachidi",
      "crema di mandorle",
      "crema di anacardi",
      "crema di nocciole",
      "crema di noci",
      "crema di frutta secca",
      "crema di frutta a guscio"
    ],
    "generico:legumi" => ["ceci", "lenticchie", "fagioli", "fagioli neri", "piselli", "fave"],
    "generico:fagioli" => ["fagioli", "fagioli neri"],
    "generico:verdura a foglia" => ["insalata", "spinaci", "cavolo nero", "bieta"]
  }
  # Two names the catalogue has for the same food.
  @same %{
    "yogurt di soia" => "soia fermentata bianca",
    "yogurt di soia bianco" => "soia fermentata bianca",
    "bevanda di mandorle" => "bevanda di mandorla"
  }

  # Families that hold different foods: coconut milk and soy cream, rice flour and
  # wheat flour. The name of the product tells them apart, by role; nil is the role
  # of what no menu uses, and a recipe can name all the same.
  @named %{
    syrup: [{"sciroppo d’acero", ~r/^(?!.*\b(agave|gusto|aroma)\b).*\b(acero|maple)\b/iu}],
    yogurt: [
      {"soia fermentata bianca",
       ~r/^(?!.*\b(cocco|vanigli\w*)\b)(?=.*\b(soia|soya|sojasun|yosoi)\b).*\b(bianc\w*|naturale|classic)\b/iu}
    ],
    cooking_cream: [
      {"crema di cocco", ~r/(?:crema|panna) di cocco|coconut cream/iu},
      {"latte di cocco", ~r/latte di cocco|coconut milk/iu},
      {"besciamella", ~r/besciamella/iu},
      # A cream of soy is the «panna di soia» of the recipes.
      {"panna vegetale", ~r/cucina a base di soia|soya cuisine|\bsoya? cream\b/iu},
      {"crema da cucina vegetale", ~r/creme cuisine|^crema vegetale da cucina\b/iu}
    ],
    flour: [
      {"farina di avena", ~r/^farina\b.*\bavena\b(?!.*gusto)/iu},
      {"farina di riso", ~r/^farina di riso\b/iu},
      {"farina di grano saraceno", ~r/^farina\b.*\bsaraceno\b/iu},
      {"farina di farro", ~r/^farina\b.*\bfarro\b/iu},
      {"farina di quinoa", ~r/^farina\b.*\bquinoa\b/iu},
      {"farina di miglio", ~r/^farina\b.*\bmiglio\b/iu},
      {"farina di amaranto", ~r/^farina\b.*\bamaranto\b/iu},
      {"farina di lenticchie", ~r/^farina\b.*\blenticchie\b/iu},
      {"farina di piselli", ~r/^farina\b.*\bpiselli\b/iu},
      {"farina di soia", ~r/^farina\b.*\bsoia\b/iu},
      {"farina senza glutine", ~r/^farina senza glutine$/iu},
      {"semolino", ~r/\bsemolino\b/iu},
      {"semola", ~r/\bsemola\b(?!.*saraceno)/iu}
    ],
    dry_grain: [{"semolino", ~r/\bsemolino\b/iu}, {"semola", ~r/\bsemola\b/iu}],
    meal: [
      {"farina di mandorle", ~r/farina di mandorl/iu},
      {"farina di castagne", ~r/^farina di castagne/iu},
      {"farina di nocciole", ~r/^farina di nocciole/iu},
      {"farina di cocco", ~r/^farina di cocco/iu},
      {"farina di semi di lino", ~r/^farina di semi di lino/iu}
    ],
    nuts: [{"farina di mandorle", ~r/farina di mandorl/iu}],
    coconut: [{"cocco grattugiato", ~r/^cocco\b/iu}],
    dried_fruit: [
      {"datteri",
       ~r/^(?!.*\b(farcit\w*|ricopert\w*|cioccolat\w*|con(?! nocciolo))\b)(?:(?:frutta snack|noberasco|medjoul|bio) )?datter(i|oni)\b/iu},
      {"mirtilli rossi essiccati", ~r/^mirtill\w* ross/iu},
      {"bacche di goji", ~r/^(?:bacche|baie) d[ie] goji/iu},
      {"albicocche secche", ~r/albicocche (?:secche|denocciolate|ess\w+|extra)/iu}
    ],
    # Plain spreads and cheeses, apart from the creams of vegetables or with sugar.
    savory_spread: [
      {"stracchino vegetale", ~r/strac(?:chetto|chicco|chino)/iu},
      {"formaggio spalmabile",
       ~r/^(?!.*\b(?:ceci|pomodor\w*|basilico|barbabietola|melanzane|olive|zucca|rafano|funghi|tartufo|mango|curry)\b).*(?:spalmabile|spalmarisella|philadelphia)/iu}
    ],
    soft_cheese: [
      {"ricotta vegetale", ~r/freshicotta/iu},
      {"feta vegetale", ~r/alla greca|\bfeta\b/iu},
      {"stracchino vegetale", ~r/strac(?:chetto|chicco|chino)/iu}
    ],
    sweet_spread: [
      {"crema di anacardi", ~r/100%.*\banacardi\b/iu},
      {"crema di nocciole",
       ~r/^(?!.*\b(?:cacao|cioccolato)\b).*(?:100% (?:crema di )?nocciol|pura pasta di nocciol|crema di nocciole tostate)/iu},
      {"crema spalmabile al cacao",
       ~r/^(?!.*\b(?:arachidi|pistacchio|protein\w*|proteica)\b).*(?:(?:crema|spalmabile).*(?:cacao|cioccolat|ciocco\b|nocciole e cacao)|(?:cacao|\bnocciole).*crema|spalmabile alle nocciole|\bnocciolata\b|chocobella)/iu}
    ],
    strips: [{"salsiccia vegetale", ~r/salsicc/iu}],
    dip: [
      {"salsa barbecue", ~r/\b(?:barbecue|bbq)\b/iu},
      {"guacamole", ~r/guacamole/iu}
    ],
    soluble: [{"caffè solubile", ~r/^caff[eèé] sol/iu}],
    kimchi: [{"kimchi", ~r/kimchi/iu}],
    pickled: [{"kimchi", ~r/kimchi/iu}, {"crauti", ~r/^(?:\w+ )?crauti\b/iu}],
    chestnuts: [{"castagne", ~r/^castagn/iu}],
    pastry_dough: [
      {"pasta fillo", ~r/\b(fillo|phyllo)\b/iu},
      {"pasta brisée", ~r/bris[eéè]/iu},
      {"pasta sfoglia", ~r/^(?:pasta )?sfoglia\b/iu}
    ],
    nil: [
      {"castagne", ~r/^castagne crude$/iu},
      {"panna da montare", ~r/\bda montare\b/iu},
      {"vino bianco", ~r/^vino bianco\b/iu}
    ]
  }

  # The other way round, looked up once for every ingredient a swap is judged on.
  @generic_of (for {generic, forms} <- @generics, form <- forms, reduce: %{} do
                 acc -> Map.update(acc, form, [generic], &[generic | &1])
               end)

  @doc "The generic forms, each with the forms it is evidence for."
  def generics, do: @generics

  @doc "Whether `form` is among `forms`, by itself or by its generic name."
  def covers?(forms, form),
    do: form in forms or Enum.any?(Map.get(@generic_of, form, []), &(&1 in forms))

  @doc "What to say of a swap without proof."
  def reason, do: @reason

  @doc "The manifest as written."
  def manifest, do: read("corpus.json")

  @doc """
  The corpus to check against: the version and the sources that count, each with
  its `variants`, lists of forms that stand together in the recipe. `withdrawn`
  adds ids to those of the manifest.
  """
  def current(withdrawn \\ []) do
    key = {__MODULE__, :current}

    corpus =
      case :persistent_term.get(key, nil) do
        nil -> tap(build(with_external(manifest())), &:persistent_term.put(key, &1))
        corpus -> corpus
      end

    if withdrawn == [], do: corpus, else: withdraw(corpus, withdrawn)
  end

  defp with_external(manifest) do
    external = Sources.manifest_entries(Sources.approved())
    Map.update!(manifest, "sources", &(&1 ++ external))
  end

  @doc """
  What the editor wrote of a source, even one that no longer counts as proof:
  its `taste` and the forms `blended` in it. Nil for a recipe nobody read.
  """
  def dish(id) do
    key = {__MODULE__, :dishes}

    dishes =
      case :persistent_term.get(key, nil) do
        nil -> tap(dishes(manifest()), &:persistent_term.put(key, &1))
        dishes -> dishes
      end

    dishes[id]
  end

  defp dishes(manifest) do
    for s <- manifest["sources"], into: %{} do
      taste = if s["taste"] == "sweet", do: :sweet, else: :savoury
      {s["id"], %{taste: taste, blended: MapSet.new(s["blended"] || [])}}
    end
  end

  @doc """
  The form of a product: its family, or its own name where the family is broader
  than what a recipe says. One that nothing classifies is a form of its own: only a
  recipe with that very product speaks of it.
  """
  def form(food) do
    info = Bands.info(food)
    named(@named[info.role], food["name"]) || info.family || "id:#{food["id"]}"
  end

  defp named(nil, _), do: nil

  defp named(names, name) do
    name = to_string(name)
    Enum.find_value(names, fn {form, words} -> name =~ words && form end)
  end

  @doc "A corpus without some sources."
  def withdraw(corpus, ids),
    do: %{corpus | sources: Enum.reject(corpus.sources, &(&1.id in ids))}

  @doc "The corpus of a manifest."
  def build(manifest) do
    recipes = recipes()
    withdrawn = manifest["withdrawn"] || []

    sources =
      for s <- manifest["sources"],
          s["id"] not in withdrawn,
          variants = variants(s, recipes[s["id"]]),
          do: %{
            id: s["id"],
            revision: s["revision"],
            taste: s["taste"],
            blended: MapSet.new(s["blended"] || []),
            variants: variants
          }

    %{
      version: manifest["version"],
      sources: sources,
      incompatible: manifest["incompatible"] || []
    }
  end

  @doc """
  Whether `candidate`, a form such as "tofu vellutato", may take a place in a
  dish. `context` holds `:with`, the forms that characterise the dish, `:taste`
  and `:blended`. A recipe confirms when the candidate and all of `:with` stand
  together in it, with the same taste and the candidate used the same way. Pairs
  found in different recipes do not count, and a dish with nothing that
  characterises it cannot be confirmed.

  The answer counts the distinct sources with the candidate (`containing`), the
  pertinent ones and those that confirm, whose ids are in `sources`. `status` is
  `:confirmed`, `:untested` or `:excluded`.
  """
  def check(context, candidate, corpus \\ nil) do
    corpus = corpus || current()
    wanted = Enum.map(context.with, &kind/1) |> Enum.uniq()
    candidate = kind(candidate)
    taste = to_string(context.taste)

    containing = Enum.filter(corpus.sources, &with_all(&1, [candidate]))

    pertinent =
      Enum.filter(
        containing,
        &(&1.taste == taste and covers?(&1.blended, candidate) == context.blended)
      )

    confirming =
      if wanted == [],
        do: [],
        else: Enum.filter(pertinent, &with_all(&1, [candidate | wanted]))

    status =
      cond do
        clash?(corpus, candidate, wanted, taste) -> :excluded
        confirming != [] -> :confirmed
        true -> :untested
      end

    %{
      status: status,
      reason: if(status != :confirmed, do: @reason),
      containing: length(containing),
      pertinent: length(pertinent),
      confirming: length(confirming),
      sources: confirming |> Enum.map(& &1.id) |> Enum.sort(),
      version: corpus.version
    }
  end

  # Most versions miss one of the forms: find that out before pairing them up.
  defp with_all(source, forms) do
    forms = Enum.uniq(forms)

    Enum.any?(source.variants, fn variant ->
      Enum.all?(forms, &covers?(variant, &1)) and apart?(forms, variant)
    end)
  end

  # Each form takes an ingredient of its own: one «latte vegetale» is one drink,
  # not the soy one and the almond one together.
  defp apart?([], _), do: true

  defp apart?([form | rest], variant) do
    names = [form | Map.get(@generic_of, form, [])]
    Enum.any?(variant, &(&1 in names and apart?(rest, List.delete(variant, &1))))
  end

  defp clash?(corpus, candidate, wanted, taste) do
    Enum.any?(corpus.incompatible, fn c ->
      c["candidate"] == candidate and c["with"] in wanted and c["taste"] == taste
    end)
  end

  # Wheat pasta or pasta of pulses, a dish of pasta is one. Forms of tofu are not.
  defp kind("pasta" <> _), do: "pasta"
  defp kind(form), do: Map.get(@same, form, form)

  # --------------------------------------------------------------- sources

  @doc "The digest of a recipe of this repository, as the manifest keeps it."
  def digest(recipe) do
    data = [amounts(recipe), recipe["steps"]]

    :crypto.hash(:sha256, Jason.encode!(data))
    |> binary_part(0, 9)
    |> Base.url_encode64()
  end

  @doc "The recipes of this repository by source id."
  def recipes do
    for {collection, file} <- [{"recipes", "recipes.json"}, {"ideas", "ideas.json"}],
        recipe <- read(file),
        into: %{},
        do: {"#{collection}:#{recipe["id"]}", recipe}
  end

  defp amounts(%{"items" => %{} = items}),
    do: items |> Enum.sort() |> Enum.map(&Tuple.to_list/1)

  defp amounts(%{"items" => items}),
    do: for(i <- items, do: for(o <- [i | i["or"] || []], do: [o["id"], o["g"]]))

  # The products of each place of a recipe: the one written and its stand-ins.
  defp places(%{"items" => %{} = items}),
    do: items |> Map.keys() |> Enum.sort() |> Enum.map(&[&1])

  defp places(%{"items" => items}),
    do: for(i <- items, do: [i["id"] | for(o <- i["or"] || [], do: o["id"])])

  # «a|b» is one ingredient the recipe leaves to the cook: one version each.
  defp variants(%{"ingredients" => forms}, _) do
    Enum.reduce(forms, [[]], fn form, versions ->
      for version <- versions, one <- String.split(form, "|"), do: version ++ [kind(one)]
    end)
  end

  defp variants(_, nil), do: nil

  # Each vegetable that can stand in an idea makes one more version of it, with
  # the others as they are. Two of them are never in the same dish.
  defp variants(%{"digest" => digest}, recipe) do
    if digest(recipe) == digest do
      places = places(recipe)
      base = Enum.map(places, &hd/1)

      versions =
        for {[_ | others], i} <- Enum.with_index(places),
            other <- others,
            do: List.replace_at(base, i, other)

      for ids <- [base | versions], do: Enum.map(ids, &catalogued/1)
    end
  end

  defp variants(_, _), do: nil

  defp catalogued(id), do: kind(form(Kitchen.catalog("catalog")[id] || %{"id" => id}))

  defp read(file),
    do: :dispensa |> Application.app_dir("priv/#{file}") |> File.read!() |> Jason.decode!()
end
