defmodule Dispensa.Sweets do
  @moduledoc """
  How often a person wants a sweet snack, in `body["sweets"]`:

  * `"days"`: "0", "1-2", "3-4" or "5-7" days a week;
  * `"place"`: "snack", in the afternoon, or "dinner", after dinner;
  * `"made"`: "home" for sweets made or put together at home, "any" for those of a
    packet too.

  Without it the menus are those of always. It is a wish and not a limit: the week
  moves towards it, and energy, budget and votes still count. Sweet is what a dish
  is, a dessert, biscuits, chocolate, something with cocoa, and says nothing about
  how good it is for anybody. Fruit, yogurt and bread with jam are not counted.
  """
  alias Dispensa.Bands

  @days %{"0" => {0, 0}, "1-2" => {1, 2}, "3-4" => {3, 4}, "5-7" => {5, 7}}
  @places ~w(snack dinner)
  @made ~w(any home)

  @packet ~w(plant_dessert ice_cream pastry cookies biscuit candy mini_cake bar choc_cakes)a
  @other ~w(chocolate cocoa sweet_spread)a
  # Chocolate that is melted or blended became something else.
  @worked ~r/\b(?:frull|sciogl|fond[ei]|cuoc|inforn|impast|mescola|amalgam)/iu

  @doc "The choice of this kitchen, or nil."
  def get(body) do
    case body["sweets"] do
      %{"days" => days} = s when is_map_key(@days, days) ->
        %{
          "days" => days,
          "place" => if(s["place"] in @places, do: s["place"], else: "snack"),
          "made" => if(s["made"] in @made, do: s["made"], else: "any")
        }

      _ ->
        nil
    end
  end

  @doc "Change one or more of the three answers. Without the days there is no choice."
  def put(body, %{"days" => none}) when none in [nil, ""], do: Map.delete(body, "sweets")

  def put(body, changes) do
    next = Map.merge(body["sweets"] || %{}, Map.take(changes, ~w(days place made)))

    case get(%{"sweets" => next}) do
      nil -> body
      sweets -> Map.put(body, "sweets", sweets)
    end
  end

  @doc "The days a week, from and to."
  def range(%{"days" => days}), do: @days[days]

  @doc "Whether new sweet snacks go after dinner."
  def after_dinner?(body), do: get(body)["place"] == "dinner" and get(body)["days"] != "0"

  @doc "`:home` or `:packet` for a sweet dish, nil for the others."
  def kind(recipe, items, foods) do
    roles = for {id, _} <- items, food = foods[id], do: Bands.info(food).role

    cond do
      Enum.any?(roles, &(&1 in @packet)) -> :packet
      not Enum.any?(roles, &(&1 in @other)) -> nil
      :chocolate in roles and not worked?(recipe) -> :packet
      true -> :home
    end
  end

  defp worked?(recipe), do: Enum.any?(recipe["steps"] || [], &(&1 =~ @worked))

  @doc "Whether a dish is a sweet."
  def sweet?(recipe, items, foods), do: kind(recipe, items, foods) != nil
end
