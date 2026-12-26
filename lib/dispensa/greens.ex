defmodule Dispensa.Greens do
  @moduledoc """
  Vegetables and the time there is to cook. Who is in a hurry wants the ones that
  somebody already prepared, who has time prefers the fresh ones.
  """
  alias Dispensa.Season

  # Minutes up to which the vegetables should be ready to use.
  @hurry 15

  # To wash, peel and cut, unless the name says that somebody did it.
  @fresh ~w(fresh_vegetable raw_vegetable vegetable tomato carrot potatoes)a
  @salad ~w(salad leaves)a
  @prepared ~w(vegetable_stew seasoned_vegetable seasoned_mushrooms ready_vegetable
               green_beans artichokes corn pickled kimchi frozen_vegetable frozen_spinach
               frozen_mushrooms)a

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
