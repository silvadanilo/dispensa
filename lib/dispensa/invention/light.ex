defmodule Dispensa.Invention.Light do
  @moduledoc """
  Breakfasts and snacks in «Inventa un piatto»: which products of the catalogue
  suit them, and how the list for the model is shared among the kinds of food. A
  snack can also be the sweet after dinner.

  The pieces are those of `Dispensa.Breakfasts`, plus what the menus cannot
  compose and a cook can: silken tofu, chickpea flour, flakes, sliced tofu.
  Lunches and dinners share their list among the bands of a plate instead.
  """
  alias Dispensa.Breakfasts

  # Places of each kind among the products to buy. A kind with few products
  # leaves its places to the others.
  @groups %{
    creamy: {22, ~w(yogurt coffee_yogurt silken plant_dessert)a},
    drinks:
      {16,
       ~w(drink choc_drink fruit_juice orange_juice shake coffee beverage infusion hot_cocoa water soluble)a},
    cereals:
      {20,
       ~w(oats flakes porridge_mix cereal puffed bran meal batter flour popping baking_yeast baking_starter)a},
    breads: {22, ~w(bread sweet_bread rusks frisella cakes choc_cakes crackers mini_cake)a},
    fresh_fruit: {18, ~w(fruit fresh_fruit banana)a},
    other_fruit:
      {12, ~w(puree dates dried_fruit crunchy_fruit chestnuts raw_chestnuts coconut stew_fruit)a},
    spreads: {12, ~w(peanut nut_spread sweet_spread powder)a},
    sweeteners:
      {14,
       ~w(jam compote maple cocoa chocolate sugar sweetener_blend erythritol bake_sweet syrup cinnamon vanilla)a},
    nuts: {14, ~w(nuts cashews pistachios trail_mix savory_nuts)a},
    protein: {8, ~w(protein_powder crispies)a},
    savoury:
      {22, ~w(hummus savory_spread avocado tomato carrot edamame lupini slices chickpea_flour
          roasted_chickpeas roasted_broad_beans roasted_soy roasted_pulses chips)a},
    treats: {12, ~w(cookies biscuit bar pastry ice_cream candy)a}
  }
  @group for {group, {share, roles}} <- @groups,
             role <- roles,
             into: %{},
             do: {role, {group, share}}

  # Not in the morning, unless they are at home or the person asks for them.
  @not_breakfast ~w(ice_cream candy chips savory_nuts)a

  # Worth using when they are already at home: scrambled tofu, a chickpea cream.
  @at_home ~w(tofu smoked_tofu herb_tofu ready_tofu legume pulse salad leaves wrap flatbread
              pan_bread starch seeds savory_seeds tahini olives oil lemon cooking_cream pesto
              hummus_powder fruit_powder)a

  @doc "Whether a product is worth buying for this meal, from its `Bands.info/1`."
  def suits?(%{role: role}, slot),
    do: is_map_key(@group, role) and not (slot == "breakfast" and role in @not_breakfast)

  @doc """
  Whether a product at home can be used. One without a known role is something the
  person added: they know what it is for.
  """
  def usable?(%{role: role}),
    do: is_nil(role) or is_map_key(@group, role) or role in @at_home

  @doc "The kind of a product that `suits?/2`, and the places of that kind."
  def group(%{role: role}), do: Map.fetch!(@group, role)

  @doc false
  # For the tests: a new piece of a breakfast has to find its kind.
  def left_out, do: Breakfasts.roles() -- (Map.keys(@group) ++ @at_home)
end
