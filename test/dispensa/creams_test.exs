defmodule Dispensa.CreamsTest do
  @moduledoc "The creams of silken tofu for a snack, with the tofu still to buy."
  use ExUnit.Case, async: true

  alias Dispensa.{Bands, Kitchen, Kitchens, Pieces, Times, Tools}

  @today ~D[2027-01-13]
  @week "2027-01-11"
  @ids ~w(crema-cacao crema-fondente)

  setup_all do
    foods = Kitchen.catalog("catalog")
    recipes = Kitchen.catalog("recipes")

    body =
      Kitchen.initial() |> Kitchens.planned(%{}, @today) |> Tools.put("frullatore", true)

    %{foods: foods, recipes: recipes, body: body}
  end

  defp creams(c, body, options \\ []) do
    options = Keyword.merge([count: :all, minutes: :any], options)

    for d <- Kitchen.ideas(body, @week, "3-snack", c.foods, c.recipes, @today, options),
        d.recipe["template"] in @ids,
        do: Map.put(d, :items, d.meal["items"] || d.recipe["items"])
  end

  test "both can be bought, and the doses keep their proportions", c do
    creams = creams(c, c.body)
    assert creams |> Enum.map(& &1.recipe["template"]) |> Enum.uniq() |> Enum.sort() == @ids

    for %{items: items} <- creams, tofu = items["silken"] do
      assert tofu in 119..234
      if q = items["cacao"], do: assert_in_delta(q / tofu, 8 / 170, 0.012)
      if q = items["sciroppo"], do: assert_in_delta(q / tofu, 14 / 170, 0.02)
      if q = items["fondente"], do: assert_in_delta(q / tofu, 24 / 180, 0.03)
    end

    assert Enum.any?(creams, &(map_size(&1.items) == 2))
  end

  test "the work is active, the fridge is not", c do
    for %{recipe: recipe} <- creams(c, c.body) do
      assert Times.needed(recipe) == 10
      assert recipe["total"] > 30
      assert {:chilling, _} = Times.rest(recipe)
      assert Enum.any?(recipe["steps"], &(&1 =~ "frigorifero"))
    end

    assert creams(c, c.body, minutes: nil) == []
  end

  test "an unknown blender keeps them out until a search can ask", c do
    unknown = Tools.put(c.body, "frullatore", nil)
    assert creams(c, unknown) == []
    asked = creams(c, unknown, ask_tools: true)
    assert asked != []
    for d <- asked, do: assert(Tools.to_confirm(unknown, d.recipe) == ["frullatore"])
    assert creams(c, Tools.put(c.body, "frullatore", false), ask_tools: true) == []
  end

  test "shops, votes, avoided foods and the pantry decide", c do
    only = fn store ->
      %{c.body | "stores" => %{"preferred" => [store], "strict" => true}}
    end

    assert creams(c, only.("Lidl")) == []
    assert creams(c, only.("Esselunga")) != []
    assert creams(c, put_in(c.body, ["ratings", "silken"], 1)) == []
    assert creams(c, put_in(c.body, ["plan", "avoid"], ["tofu vellutato"])) == []
    assert creams(c, c.body, home: true) == []

    home = Map.put(c.body, "stock", %{"silken" => 400, "cacao" => 80, "sciroppo" => 200})
    assert [_ | _] = found = creams(c, home, home: true)
    for d <- found, do: assert(Map.keys(d.items) -- ~w(silken cacao sciroppo) == [])
  end

  test "only vegan products are bought for them", c do
    for d <- creams(c, c.body), {id, _} <- d.items do
      assert Dispensa.Planner.suggestible_food?(id, c.foods[id])
    end
  end

  test "silken tofu and yogurt do not take each other's place", c do
    kitchen = %{foods: c.foods, slot: "snack", body: c.body}
    yogurt = Enum.find(Map.keys(c.foods), &(Bands.info(c.foods[&1]).role == :yogurt))
    tofu = for %{id: id} <- options(kitchen, "silken", 170), do: id
    cups = for %{id: id} <- options(kitchen, yogurt, 125), do: id

    for id <- tofu, do: assert(Bands.info(c.foods[id]).role == :silken)
    assert cups != []
    refute "silken" in cups
  end

  defp options(kitchen, id, qty) do
    context = Pieces.context(kitchen)
    Pieces.options(context, %{id => qty}, id)
  end
end
