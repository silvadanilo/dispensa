defmodule Dispensa.Schemes do
  @moduledoc """
  Dishes written by function, in `priv/schemes.json`: "a base, a ready sauce, a
  tasty protein, something fresh". `Dispensa.Functions` says which foods can take
  each place, and `Dispensa.Ideas` cooks the result like the dishes of its book.

  A scheme becomes one idea for every combination of the places marked `each`,
  such as chickpea curry with smoked tofu. The other places stay open and take
  turns. Only foods that go together are combined: any pair judged below zero in
  `Dispensa.Pairings`, or two strong cuisines, leave the combination out.

  `brief` is the same dish `without` one place, for who has no time to wash and
  slice: it has its own name and last step.

  Nothing here names a product. When the catalogue gains a new kind of ready
  sauce, the dishes with that sauce exist without writing them.
  """
  alias Dispensa.{Bands, Functions, Kitchen, Pairings, Plates}

  @path Path.expand("../../priv/schemes.json", __DIR__)
  @external_resource @path
  @schemes @path |> File.read!() |> Jason.decode!()
  @prefix "idea-f-"

  def written, do: @schemes

  @doc "Every idea that comes from a scheme, by ID."
  def all do
    key = {__MODULE__, :all}

    case :persistent_term.get(key, nil) do
      nil -> tap(build(), &:persistent_term.put(key, &1))
      ideas -> ideas
    end
  end

  def scheme?(@prefix <> _), do: true
  def scheme?(_), do: false

  defp build do
    table = Pairings.table(%{})
    for scheme <- @schemes, idea <- ideas(scheme, table), into: %{}, do: {idea["id"], idea}
  end

  defp ideas(scheme, table) do
    {each, open} = Enum.split_with(scheme["slots"], & &1["each"])

    for chosen <- combinations(each, table),
        rest = open_places(open, chosen, table),
        rest != nil do
      %{
        "id" => @prefix <> Enum.map_join([scheme["id"] | families(chosen)], "-", &slug/1),
        "scheme" => scheme["id"],
        # The food this combination was made for: each one gets its turn.
        "about" => chosen |> List.first() |> then(&(&1 && elem(&1, 1).family)),
        "name" => scheme["name"],
        "why" => scheme["why"],
        "seasoning" => scheme["seasoning"],
        "steps" => [scheme["serve"]],
        "brief" => scheme["brief"],
        "items" => Enum.map(chosen, fn {slot, kind} -> item(slot, [kind]) end) ++ rest
      }
    end
  end

  defp combinations(slots, table) do
    Enum.reduce(slots, [[]], fn slot, found ->
      for chosen <- found, kind <- kinds(slot), together?(kind, chosen, table) do
        chosen ++ [{slot["slot"], kind}]
      end
    end)
  end

  # nil when nothing can take one of the places.
  defp open_places(slots, chosen, table) do
    found =
      for slot <- slots,
          do: {slot["slot"], Enum.filter(kinds(slot), &together?(&1, chosen, table))}

    # What is the only choice of its place decides the alternatives of the others:
    # beside lettuce the grain is not rice.
    only = for {slot, [kind]} <- found, do: {slot, kind}

    items =
      for {slot, kinds} <- found do
        case Enum.filter(kinds, &together?(&1, List.keydelete(only, slot, 0), table)) do
          [] -> nil
          kinds -> item(slot, kinds)
        end
      end

    if Enum.all?(items), do: items
  end

  defp kinds(slot) do
    for kind <- Functions.kinds(slot["take"], slot["roles"]),
        slot["families"] == nil or kind.family in slot["families"],
        kind.family not in (slot["not"] || []),
        do: %{kind | doses: Map.merge(kind.doses, Map.take(slot["doses"] || %{}, kind.roles))}
  end

  defp families(chosen), do: Enum.map(chosen, fn {_, kind} -> kind.family end)

  defp together?(kind, chosen, table),
    do: Enum.all?(chosen, fn {_, other} -> suits?(info(kind.id), info(other.id), table) end)

  defp info(id), do: Bands.info(Kitchen.catalog("catalog")[id])

  @doc "Whether two foods, as `Bands.info/1`, can meet in a dish written by function."
  def suits?(a, b, table) do
    cuisines = for i <- [a, b], c = Plates.cuisine(i.role), uniq: true, do: c

    a.family != b.family and length(cuisines) < 2 and
      Pairings.score(table, a.family, b.family) >= 0
  end

  defp item(slot, [kind | others]) do
    first = choice(kind)

    first
    |> Map.put("slot", slot)
    |> Map.merge(if others == [], do: %{}, else: %{"or" => Enum.map(others, &choice/1)})
  end

  defp choice(kind) do
    role = to_string(info(kind.id).role)

    %{
      "id" => kind.id,
      "g" => kind.doses[role],
      "doses" => kind.doses,
      "roles" => kind.roles,
      "like" => kind.like
    }
  end

  defp slug(text) do
    text
    |> String.normalize(:nfd)
    |> String.replace(~r/[^A-Za-z0-9 -]/u, "")
    |> String.downcase()
    |> String.replace(" ", "-")
  end
end
