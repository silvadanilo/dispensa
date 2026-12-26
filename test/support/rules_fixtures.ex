defmodule Dispensa.RulesFixtures do
  @moduledoc "Shared synthetic kitchens and helpers for taste-rule integration tests."
  alias Dispensa.{Kitchen, Kitchens, Rules}

  @today ~D[2027-01-11]
  @week "2027-01-11"

  def catalog do
    %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
  end

  def menu_context do
    c = catalog()
    curated = Map.reject(c.foods, fn {_, food} -> food["archive"] == true end)
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Dispensa.Repo)

    try do
      Map.merge(c, %{menu: Kitchens.with_menu(kitchen(), @today), curated: curated})
    after
      Ecto.Adapters.SQL.Sandbox.checkin(Dispensa.Repo)
    end
  end

  def kitchen, do: Kitchens.planned(Kitchen.initial(), %{}, @today)

  def rule(body, about, feel, more \\ %{}) do
    attrs = Map.merge(%{"about" => about, "feel" => feel}, more)
    {:ok, body} = Rules.add(body, attrs, @today)
    body
  end

  def composed(body, foods, recipes, seed \\ 3) do
    body
    |> put_in(["weeks", @week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})
    |> Kitchen.fill_missing(@week, foods, recipes, @today)
  end

  def dishes(body, recipes) do
    known = Map.merge(recipes, body["recipes"])

    for {key, meal} <- Kitchen.meals(body, @week) do
      {key, Kitchen.recipe(meal, known), Kitchen.items(meal, known)}
    end
  end

  def items(dish), do: dish.meal["items"] || dish.recipe["items"]
end
