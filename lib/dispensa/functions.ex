defmodule Dispensa.Functions do
  @moduledoc """
  What a food can do on a plate. A tin of chickpea curry is a protein for the
  engine that pairs four pieces, and a poor one: seven grams a serving. On a bowl
  of rice it is a sauce, and a good one.

  Each culinary role has a card: the functions it can have, with the grams of a
  serving in each. Cards belong to roles and not to products, so a new product
  that the catalogue recognises is ready for every dish that wants its function.
  `Dispensa.Schemes` writes dishes with these functions.

  * `sauce`: dresses a base;
  * `tasty`: a protein that brings its own flavour;
  * `pulse`: legumes to scatter in a bowl;
  * `cooked`, `fresh`: a vegetable served warm, or raw;
  * `cream`: binds the rest;
  * `crisp`: a small crunchy or sour note;
  * `base`: what fills the plate;
  * `ready`, `sandwich`, `batter`: a salad already dressed, ready sandwiches,
    chickpea flour.
  """
  alias Dispensa.{Bands, Finder, Kitchen, Planner, Plates}

  @cards %{
    "sauce" => %{
      curry: 215,
      stewed_legume: 200,
      vegetable_stew: 185,
      seasoned_mushrooms: 150,
      ready_sauce: 120
    },
    "tasty" => %{
      tofu: 130,
      smoked_tofu: 130,
      herb_tofu: 130,
      ready_tofu: 130,
      tempeh: 120,
      strips: 110,
      falafel: 110,
      patty: 100,
      soy_burger: 110,
      microwave_burger: 100,
      slices: 60
    },
    "pulse" => %{legume: 150, pulse: 150, edamame: 130, lupini: 80},
    "cooked" => %{
      vegetable: 200,
      fresh_vegetable: 200,
      frozen_vegetable: 200,
      ready_vegetable: 200,
      frozen_spinach: 200,
      frozen_mushrooms: 200,
      seasoned_mushrooms: 150,
      seasoned_vegetable: 120,
      green_beans: 180,
      artichokes: 120
    },
    "fresh" => %{salad: 60, leaves: 60, tomato: 150, raw_vegetable: 120},
    "cream" => %{hummus: 50, savory_spread: 25, tahini: 15, avocado: 60, mayo: 15},
    "crisp" => %{
      pickled: 60,
      kimchi: 60,
      corn: 90,
      seeds: 12,
      savory_seeds: 12,
      savory_nuts: 20
    },
    "base" => %{
      pasta: 70,
      fresh_pasta: 100,
      rice: 70,
      warm_rice: 125,
      curry_rice: 200,
      grain: 125,
      warm_grain: 125,
      farro: 125,
      quinoa_mix: 150,
      dry_grain: 60,
      buckwheat: 60,
      couscous: 60,
      polenta: 60,
      mash: 50,
      gnocchi: 200,
      filled_pasta: 125,
      potatoes: 250,
      warm_potatoes: 180,
      oven_potatoes: 200,
      bread: 70,
      wrap: 100,
      flatbread: 90,
      frisella: 60
    },
    "ready" => %{ready_meal: 220},
    "sandwich" => %{sandwich: 150},
    "batter" => %{chickpea_flour: 80}
  }

  # Kinds that can do more than the others of their role.
  @kinds %{{"crisp", "germogli"} => %{fresh_vegetable: 80, ready_vegetable: 80}}

  # Words in the name of the products that can do it. Chia is no topping.
  @like %{{"crisp", "semi"} => "mix|zucca|girasole|sesamo"}

  @doc "The functions, in alphabetical order."
  def all, do: @cards |> Map.keys() |> Enum.sort()

  @doc "The grams of a serving when a food of this `Bands.info/1` has a function, or nil."
  def dose(function, info),
    do: get_in(@kinds, [{function, info.family}, info.role]) || @cards[function][info.role]

  @doc "The functions that a food can have, by its `Bands.info/1`."
  def of(info), do: Enum.filter(all(), &dose(&1, info))

  @doc """
  The kinds of food of the bundled catalogue with a function, as
  `%{family, roles, id, doses, like}`: `id` is the product that stands for the kind,
  `like` the words to look for in the name of the others, if any.
  `roles` keeps only some of them, as strings.
  """
  def kinds(function, roles \\ nil) do
    for {{^function, family}, foods} <- table(),
        foods = Enum.filter(foods, &wanted?(&1, roles, @like[{function, family}])),
        foods != [] do
      {_, id} = foods |> Enum.map(fn {id, f, _} -> {rank(f), id} end) |> Enum.min()
      doses = Map.new(foods, fn {_, _, i} -> {to_string(i.role), dose(function, i)} end)
      roles = doses |> Map.keys() |> Enum.sort()
      %{family: family, id: id, doses: doses, roles: roles, like: @like[{function, family}]}
    end
    |> Enum.sort_by(& &1.family)
  end

  defp wanted?({_, food, info}, roles, like) do
    (roles == nil or to_string(info.role) in roles) and
      (like == nil or Finder.plain(food["name"]) =~ Regex.compile!(like))
  end

  # A product with a known shop and a full label speaks for its kind.
  defp rank(f), do: {f["store"] in [nil, "Altro"], f["estimated"] == true}

  defp table do
    key = {__MODULE__, :table}

    case :persistent_term.get(key, nil) do
      nil -> tap(build(), &:persistent_term.put(key, &1))
      table -> table
    end
  end

  defp build do
    for {id, food, info} <- usable(Kitchen.catalog("catalog")), function <- of(info) do
      {{function, info.family}, {id, food, info}}
    end
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  @doc """
  The products of lunches and dinners that no card describes, by role: what to
  look at when the catalogue grows. Dressings are not dishes and are left out.
  """
  def without(foods \\ Kitchen.catalog("catalog")) do
    for {id, _, info} <- usable(foods), info.band in ~w(P V B U), of(info) == [] do
      {info.role, id}
    end
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  @doc "The products that can be proposed at lunch or dinner, with their `Bands.info/1`."
  def usable(foods) do
    index = Bands.index(foods)

    for {id, food} <- foods,
        info = index[id],
        info.eligible and Plates.role?(info.role) and is_binary(info.family),
        is_nil(food["duplicate_of"]),
        Planner.suggestible_food?(id, food),
        do: {id, food, info}
  end
end
