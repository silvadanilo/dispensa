defmodule Dispensa.MealPreferencesTest do
  use ExUnit.Case, async: true
  alias Dispensa.{Breakfasts, Kitchen, Kitchens, Plan, Planner}
  alias Dispensa.Discovery.Suggestions

  setup_all do: %{foods: Kitchen.catalog("catalog")}

  test "purchase format is independent of cooking and fruit", %{foods: foods} do
    plan = %{"excluded_greens" => ~w(frozen packed preserved ready)}

    sample =
      Map.take(
        foods,
        ~w(fr-zucchine fr-lattuga carote mela insalata off-7018792957702 off-8003170052420 off-8052789530775 cf-8008705013617 off-20968588 cf-3560070710232 cf-8005695008609 off-8002330021689 off-8001120024718)
      )

    assert Plan.excluded(sample, plan) ==
             MapSet.new(
               ~w(insalata off-7018792957702 off-8003170052420 off-8052789530775 cf-8008705013617 off-20968588 cf-3560070710232 cf-8005695008609 off-8002330021689 off-8001120024718)
             )

    assert Plan.excluded(sample, %{"excluded_greens" => ["preserved"]}) ==
             MapSet.new(["cf-8005695008609", "off-8003170052420"])

    assert Plan.excluded(sample, nil) == MapSet.new()
  end

  test "frozen breaded vegetables respect the purchase format filter", %{foods: foods} do
    ids = ~w(cf-8003495535219 cf-8003495532539)
    sample = Map.take(foods, ids)
    assert Plan.excluded(sample, %{"excluded_greens" => ["frozen"]}) == MapSet.new(ids)
    assert Plan.excluded(sample, %{"excluded_greens" => ["ready"]}) == MapSet.new()
  end

  test "declared traces match both direct and indexed exclusions", %{foods: foods} do
    id = "off-8011515955558"
    assert id in Plan.containing(foods, ["soia"])
    assert id in Plan.containing(Map.take(foods, [id]), ["soia"])
  end

  test "fruit smoothies require more than five minutes", %{foods: foods} do
    dishes = Breakfasts.candidates(Map.take(foods, ~w(mela latte-avena avena burro)), %{})
    smoothies = for {_, r} <- dishes, r["template"] == "colazione-frullato", do: r
    assert smoothies != []

    for r <- smoothies do
      refute Planner.fits_total?(r["total"], 5)
      assert Planner.fits_total?(r["total"], 15)
    end
  end

  test "a savoury breakfast wins against sweet stock when it fits", %{foods: foods} do
    today = ~D[2026-12-28]

    body =
      Kitchen.initial()
      |> Kitchens.planned(%{"breakfast" => "salata", "stores" => []}, today)
      |> Map.put("stock", %{"banana" => 500, "avena" => 500, "latte-avena" => 1000})

    week = Kitchen.week_id(today)
    {:ok, next} = Kitchen.generate(body, week, foods, Kitchen.catalog("recipes"), :all, today)
    recipes = Map.merge(Kitchen.catalog("recipes"), next["recipes"])

    for day <- 0..6 do
      m = Kitchen.meals(next, week)["#{day}-breakfast"]
      assert Kitchen.recipe(m, recipes)["name"] =~ ~r/hummus|pomodor|tofu|salat/iu
    end
  end

  test "a new brand needs a measurable nutritional lead", %{foods: foods} do
    first = "off-8001863006521"
    other = "off-8016323026513"
    pair = Map.take(foods, [first, other])
    body = Kitchen.initial({:user, 1}) |> Map.put("stock", %{first => 200})
    assert Suggestions.best(body, pair) == []
    changed = Map.merge(pair[first], %{"salt" => 1.5})
    assert [pick] = Suggestions.best(body, Map.put(pair, first, changed))
    assert pick.food["id"] == other
    assert hd(pick.reasons) =~ "nutrizionale"
    assert Suggestions.best(body, Map.put(pair, first, Map.put(changed, "estimated", true))) == []
  end
end
