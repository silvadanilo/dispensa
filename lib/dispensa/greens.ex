defmodule Dispensa.Greens do
  @moduledoc """
  Vegetables and the time there is to cook. Who is in a hurry wants the ones that
  somebody already prepared, who has time prefers the fresh ones.
  """
  alias Dispensa.{Season, Storage}

  # Minutes up to which the vegetables should be ready to use.
  @hurry 15

  # To wash, peel and cut, unless the name says that somebody did it.
  @fresh ~w(fresh_vegetable raw_vegetable vegetable tomato carrot potatoes)a
  @salad ~w(salad leaves)a
  @prepared ~w(vegetable_stew seasoned_vegetable seasoned_mushrooms ready_vegetable
               green_beans artichokes corn pickled kimchi frozen_vegetable frozen_spinach
               frozen_mushrooms breaded_vegetable)a

  @formats [
    {"loose", "Da banco"},
    {"packed", "Fresche confezionate"},
    {"frozen", "Surgelate"},
    {"preserved", "In conserva"},
    {"ready", "Già preparate"}
  ]
  def formats, do: @formats
  def exclusions(values), do: for({key, _} <- @formats, key in List.wrap(values), do: key)

  @produce @fresh ++
             @salad ++
             @prepared ++
             ~w(squash roasted_squash cook_veg soffritto warm_potatoes oven_potatoes)a
  @mixed ~w(curry_rice warm_grain warm_rice quinoa_mix stewed_legume curry)a
  # Classify the product as bought. Cooking it in a recipe does not change this.
  def format(food, info) do
    role = info.role
    name = food["name"] || ""

    cond do
      role in [:sundried_tomato, :dried_mushrooms, :sauce, :tomato_paste] ->
        "preserved"

      (role in @mixed or info.band == "U") and
          Dispensa.Vegetables.named_in?("#{name} #{food["ingredients"]}") ->
        if Storage.of(food) == :frozen, do: "frozen", else: "ready"

      role not in @produce ->
        nil

      role in [:frozen_vegetable, :frozen_spinach, :frozen_mushrooms] or
          Storage.of(food) == :frozen ->
        "frozen"

      role in [:pickled, :kimchi] or food["weight_basis"] == "drained" or
          name =~ ~r/lattina|vetro|vasett|salamoia|sgocciolat|sott.aceto|sott.olio/iu ->
        "preserved"

      role in @prepared or role in [:roasted_squash, :warm_potatoes, :oven_potatoes, :soffritto] or
        Season.kept?(food) or
          name =~ ~r/al vapore|arrostiti/iu ->
        "ready"

      name =~ ~r/busta|lavat|confezion/iu ->
        "packed"

      Season.loose?(food, info) and is_nil(food["barcode"]) ->
        "loose"

      true ->
        "packed"
    end
  end

  @doc "Whether the minutes of a meal, nil without a limit, leave no time for fresh vegetables."
  def hurry?(minutes), do: is_integer(minutes) and minutes <= @hurry

  @doc "`:fresh` to clean and cook, `:prepared` when somebody did it, nil when it is no vegetable."
  def kind(food, info) do
    cond do
      info.role in @prepared -> :prepared
      info.role not in (@fresh ++ @salad) -> nil
      Season.kept?(food) -> :prepared
      info.role in @salad and bagged?(food) -> :prepared
      true -> :fresh
    end
  end

  # Leaves in a bag are washed and cut, a head of lettuce is not.
  defp bagged?(%{"name" => name} = food) do
    pack = food["pack"]
    name =~ ~r/lavat/i or (is_number(pack) and not (name =~ ~r/lattuga/i))
  end
end
