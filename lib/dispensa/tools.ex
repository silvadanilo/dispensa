defmodule Dispensa.Tools do
  @moduledoc """
  The equipment of a kitchen. The state is private and has three values: the
  tool is there, it is not, or the person never said. A dish that needs a tool
  known to be missing is never proposed. When nobody said, the old dishes behave
  as before and the ones with `"tools"` written in the recipe ask first.

  What a dish needs comes from its `"tools"`, when the technique declares them, or
  from its steps. Each need is a list of tools that do the same job: "in
  friggitrice ad aria o in forno" is one need with two answers, and "in padella
  o in forno" is no need at all, because everybody has a pan. Neither is a
  microwave that only heats what is already cooked: a pan does it as well. An air
  fryer does the job of an oven, because a dish is a serving or two.

  A scale and a freezer are not here: every dish has weights, and no step asks
  to freeze anything.
  """
  alias Dispensa.DynamicRecipes.Components
  alias Dispensa.Plates

  @tools [
    {"frullatore", "Frullatore", "Anche a immersione"},
    {"forno", "Forno", "Anche un fornetto"},
    {"microonde", "Microonde", "Per scaldare e cuocere a vapore"},
    {"friggitrice", "Friggitrice ad aria", "Per piccole dosi fa anche da forno"}
  ]
  @ids Enum.map(@tools, &elem(&1, 0))

  # Only verbs and the tool itself: "frutta frullata" and "patate al forno" are
  # products, and the paper that lines a tray is no oven. "Al forno" is an
  # instruction when a verb of cooking holds it, in the same clause.
  @words [
    {"frullatore",
     ~r/\b(?:frulla(?:l[oaie]|ne|ndo|re|rl[oaie])?|frullatore|mixer|minipimer)\b/iu},
    {"forno", ~r/(?<!carta )(?<!al )\bforno\b|\binforn(?:a|al[oaie]|are|arl[oaie]|ando)\b/iu},
    {"microonde", ~r/(?<!da )\bmicroonde\b/iu},
    {"friggitrice", ~r/\bfriggitrice(?: ad aria)?\b/iu}
  ]
  @baking ~r/\b((?:cuoc|arrost|gratin|dora|rosol|tost|pass|finisc|termin|complet|prosegu|mett)\p{L}*(?: (?!(?:e|ed|con|poi|mentre)\b)[\p{L}’'\d]+){0,5}?) al forno\b(?! in p)/iu
  @heating ~r/\b(?:ri)?scald(?:a|al[oaie]|are|arl[oaie]|ando)\b|\bintiepidis\p{L}+/iu
  # What is made in the microwave, also when the same sentence heats something.
  @making ~r/(?<!già )\b(?:cuoc|cott|less|sciogl|scongel|vapore)/iu
  @token ~r/<([a-z]+)>/
  # Two tools joined by "o", with at most a few words in between.
  @joined ~r/<([a-z]+)>(?: ben caldo)?,? (?:o|oppure) (?:[\p{L}’]+ ){0,2}<([a-z]+)>/u
  @other_way ~r/<[a-z]+>,? (?:o|oppure)\b|\b(?:o|oppure) (?:[\p{L}’]+ ){0,2}<[a-z]+>/u

  @doc "The tools a dish can need, as `{id, name, note}`."
  def all, do: @tools

  @doc "The name of a tool, in Italian."
  def name(id), do: with({_, name, _} <- List.keyfind(@tools, id, 0), do: name)

  @doc "The name inside a sentence: il frullatore."
  def the("friggitrice"), do: "la friggitrice ad aria"
  def the(id), do: "il #{String.downcase(name(id))}"

  @doc "Some tools in a sentence: frullatore, forno."
  def names(ids), do: Enum.map_join(ids, ", ", &String.downcase(name(&1)))

  @doc "What this kitchen said: `true` for a tool that is there, `false` for one that is not."
  def get(body),
    do: Map.filter(body["tools"] || %{}, fn {id, has} -> id in @ids and is_boolean(has) end)

  @doc "Write whether a tool is there. Nil forgets the answer."
  def put(body, tool, nil) when tool in @ids do
    case Map.delete(body["tools"] || %{}, tool) do
      left when left == %{} -> Map.delete(body, "tools")
      left -> Map.put(body, "tools", left)
    end
  end

  def put(body, tool, has) when tool in @ids and is_boolean(has),
    do: Map.put(body, "tools", Map.put(body["tools"] || %{}, tool, has))

  @doc "The needs of a recipe, each a list of tools of which one is enough."
  def needed(%{"tools" => tools}) when is_list(tools), do: Enum.map(tools, &List.wrap/1)

  def needed(%{"steps" => steps}) when is_list(steps),
    do: steps |> Enum.flat_map(&read/1) |> Enum.uniq()

  def needed(_), do: []

  @doc "The tools that this kitchen does not have and the dish cannot do without."
  def missing(body, recipe) do
    case get(body) do
      has when has == %{} -> []
      has -> for need <- needed(recipe), Enum.all?(need, &(has[&1] == false)), do: hd(need)
    end
  end

  @doc "The tools to ask about: the dish needs them and nobody said whether they are there."
  def unknown(body, recipe) do
    has = get(body)

    for need <- needed(recipe),
        not Enum.any?(need, &has[&1]),
        tool = Enum.find(need, &(not is_map_key(has, &1))),
        do: tool
  end

  @doc "Among `unknown/2`, those to confirm before the dish enters a menu."
  def to_confirm(body, %{"tools" => tools} = recipe) when is_list(tools),
    do: unknown(body, recipe)

  def to_confirm(_, _), do: []

  @doc """
  The recipes with those this kitchen cannot cook out of every proposal. Meals keep
  theirs. Without `ask?`, when nobody is there to answer, those to confirm are out too.
  """
  def usable(recipes, body, ask?) do
    absent? = Enum.any?(get(body), fn {_, has} -> not has end)

    out? =
      &((absent? and missing(body, &1) != []) or (not ask? and to_confirm(body, &1) != []))

    Map.new(recipes, fn {id, r} -> {id, if(out?.(r), do: Map.put(r, "slots", []), else: r)} end)
  end

  @doc "The culinary roles that this kitchen cannot prepare as a piece of a plate."
  def unusable_roles(body) do
    if Enum.any?(get(body), fn {_, has} -> not has end) do
      for role <- Plates.roles(),
          step = Components.prep(Plates.component(role), "%"),
          missing(body, %{"steps" => [step]}) != [],
          into: MapSet.new(),
          do: role
    else
      MapSet.new()
    end
  end

  # ---------------------------------------------------------------- reading

  # A sentence can hold more than one action: "o" joins the ways to do one of them.
  @next ~r/,? (?:e|ed) (?!(?:in|al|nel|con|se)\b)|,? poi |, (?!(?:in|al|nel|con|o|oppure)\b)/u

  defp read(step) do
    for sentence <- String.split(step, ~r/[.;:]\s/),
        sentence = Regex.replace(@baking, sentence, "\\1 in forno"),
        text =
          Enum.reduce(@words, sentence, fn {id, word}, t -> Regex.replace(word, t, "<#{id}>") end),
        need <- text |> String.split(@next) |> Enum.flat_map(&needs/1),
        not (need == ["microonde"] and text =~ @heating and not (text =~ @making)),
        do: need
  end

  defp needs(text) do
    tools = for [_, id] <- Regex.scan(@token, text), uniq: true, do: id

    case {tools, Regex.run(@joined, text)} do
      {[], _} -> []
      {_, [_, a, a]} -> [same_job(a)]
      {_, [_, a, b]} -> [Enum.sort_by([a, b], &rank/1)]
      _ -> if text =~ @other_way, do: [], else: Enum.map(tools, &same_job/1)
    end
  end

  defp same_job("forno"), do: ~w(forno friggitrice)
  defp same_job(tool), do: [tool]

  # An oven is more common than an air fryer: ask about it first.
  defp rank(id), do: Enum.find_index(@ids, &(&1 == id))
end
