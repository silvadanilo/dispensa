defmodule Dispensa.MenuSearchTest do
  @moduledoc """
  What depends on how long the menu is searched. The other tests search much less
  than the app, enough to check the rules but not how good a week is: these use
  the search of the app, and run alone because that setting is shared.
  """
  use ExUnit.Case, async: false

  alias Dispensa.{Bands, Greens, Kitchen, Kitchens, Menu, Planner, Plates, Stores, Times}

  # A future Monday: every day of the week is still to eat.
  @today ~D[2027-01-11]
  @week "2027-01-11"

  setup_all do
    short = Application.get_env(:dispensa, Menu)
    Application.put_env(:dispensa, Menu, [])
    on_exit(fn -> Application.put_env(:dispensa, Menu, short) end)
    c = %{foods: Kitchen.catalog("catalog"), recipes: Kitchen.catalog("recipes")}
    Map.put(c, :empty_weeks, for(seed <- 1..3, do: week(c, %{}, seed)))
  end

  # What is eaten at each meal of a week for a person who has accepted a plan.
  defp week(c, stock, seed \\ 1) do
    body =
      Kitchen.initial()
      |> Kitchens.planned(%{}, @today)
      |> Map.put("stock", stock)
      |> put_in(["weeks", @week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})

    body = Kitchen.compose(body, @week, c.foods, c.recipes, @today)
    known = Map.merge(c.recipes, body["recipes"])
    for {key, meal} <- Kitchen.meals(body, @week), do: {key, Kitchen.items(meal, known)}
  end

  test "fresh food already at home is used before it goes off", c do
    stock = %{"tofu-affumicato" => 540, "tg-bonduelle-ratatouille" => 750}
    # One draw can go either way whenever the catalogue changes: look at four.
    weeks = for seed <- 1..4, do: week(c, stock, seed)

    for {id, home} <- stock do
      used = for meals <- weeks, do: Enum.sum(for {_, items} <- meals, q = items[id], do: q)
      kept = Enum.count(used, &(&1 >= home * 0.6))
      assert kept >= 3, "#{id}: #{inspect(used)} g su #{home}"
    end
  end

  test "a favourite product gets a turn without stock or a vote on a particular recipe", c do
    preferred = Stores.defaults(:home)["preferred"]
    # Lidl can be a preferred shop or an extra stop. Falafel can vary
    # in weight, while the cutlets must stay whole.
    for {id, shops, sizes} <- [
          {"cotolette-vemondo", preferred, [100, 200]},
          {"cotolette-vemondo", ~w(Esselunga Tigros), [100, 200]},
          {"off-4056289451893", preferred, 90..150}
        ] do
      body =
        Kitchen.initial()
        |> Kitchens.planned(%{"stores" => shops}, @today)
        |> Kitchen.rating("ratings", id, 5, c.recipes, @today)

      assert body["stock"] == %{} and body["recipe_ratings"] == %{}

      # Nine weeks in ten have it: one draw alone can miss.
      weeks =
        for {meals, known} <- redraws(c, body, 3),
            do: for({_, meal} <- meals, q = Kitchen.items(meal, known)[id], do: q)

      assert Enum.count(weeks, &(&1 != [])) >= 2, "#{id}: #{inspect(weeks)}"
      assert Enum.all?(Enum.concat(weeks), &(&1 in sizes))
    end
  end

  # A preference gives a product a turn, not a place in every redraw.
  defp redraws(c, body, count) do
    for seed <- 1..count, do: redraw(c, body, seed)
  end

  defp redraw(c, body, seed) do
    week =
      body
      |> put_in(["weeks", @week], %{"meals" => %{}, "modes" => %{}, "seed" => seed})
      |> Kitchen.fill_missing(@week, c.foods, c.recipes, @today)

    meals = Kitchen.meals(week, @week)
    assert map_size(meals) == 28
    {meals, Map.merge(c.recipes, week["recipes"])}
  end

  test "the labelled falafel can be picked before a first vote at a preferred shop", c do
    id = "off-4056289451893"
    shops = Stores.defaults(:home)["preferred"]
    body = Kitchens.planned(Kitchen.initial(), %{"stores" => shops}, @today)
    refute body["ratings"][id]
    food = c.foods[id]
    assert Enum.all?(Plates.sizes(food, Bands.info(food)), &(&1 in 90..150))

    # About two weeks in five have it: keep the original search limit, but
    # stop once an unvoted falafel is actually chosen. The voted-product test
    # above also checks the portions across several weeks.
    portions =
      Enum.find_value(1..12, fn seed ->
        {meals, known} = redraw(c, body, seed)
        found = for {_, meal} <- meals, q = Kitchen.items(meal, known)[id], do: q
        if found != [], do: found
      end)

    assert [_ | _] = portions
    assert Enum.all?(portions, &(&1 in 90..150))
  end

  test "a cold gazpacho with pulses can be chosen in a 1,800 kcal week", c do
    id = "off-8055118488006"
    fields = %{Kitchens.fields() | "sex" => "female", "weight" => 65, "height" => 160}
    plan = %{"stores" => ~w(Tigros Esselunga), "kcal" => 1800, "protein" => 95}

    body =
      Kitchen.initial()
      |> Kitchens.planned(plan, @today, fields)
      |> Kitchen.rating("ratings", id, 5, c.recipes, @today)

    assert body["targets"]["kcal"] == 1800
    assert body["plan"]["maintenance"] > 1800

    # Gazpacho is occasional. Measure the distribution across twelve weeks
    # so a single pair of meals does not decide the majority salt check.
    servings =
      for {meals, known} <- redraws(c, body, 12),
          {slot, meal} <- meals,
          items = Kitchen.items(meal, known),
          items[id] do
        assert String.ends_with?(slot, ["-lunch", "-dinner"])
        assert items[id] in [100, 150]
        assert Enum.join(known[meal["id"]]["steps"]) =~ "gazpacho freddo"
        roles = for {code, _} <- items, do: Bands.info(c.foods[code]).role
        assert Enum.any?(roles, &(&1 in [:legume, :pulse, :edamame]))
        refute :oil in roles
        day = String.to_integer(String.first(slot))

        portions =
          for {key, m} <- meals, String.starts_with?(key, "#{day}-"), do: Kitchen.items(m, known)

        {day, portions}
      end

    assert servings != []

    salts =
      for {_, portions} <- servings do
        Enum.sum(
          for items <- portions, {code, q} <- items, g = c.foods[code]["salt"], do: g * q / 100
        )
      end

    # Salt is a soft limit: a day can go over the reference of 5 g, up to a third
    # at no cost. Most days stay there, and none goes far beyond.
    assert Enum.max(salts) <= 7.5
    assert Enum.count(salts, &(&1 <= 6.5)) * 2 > length(salts)

    for {day, portions} <- servings do
      totals = Enum.map(portions, &Planner.totals(c.foods, &1))
      kcal = Enum.at(body["plan"]["days"], day)
      assert_in_delta Enum.sum(Enum.map(totals, & &1.kcal)), kcal, kcal * 0.08
      protein = Enum.sum(Enum.map(totals, & &1.protein))
      assert Float.round(protein / body["targets"]["protein"], 2) >= 0.8
    end
  end

  test "little time brings prepared vegetables, more time mostly fresh ones", c do
    body = Kitchens.planned(Kitchen.initial(), %{}, @today)

    # One plate more or less can decide a single week: look at three.
    kinds =
      for week <- c.empty_weeks,
          {key, items} <- week,
          [day, slot] = String.split(key, "-"),
          slot in ~w(lunch dinner),
          time = Kitchen.meal_mode(body, @week, {String.to_integer(day), slot}),
          {id, _} <- items,
          kind = Greens.kind(c.foods[id], Bands.info(c.foods[id])),
          do: {Greens.hurry?(Times.limit(time)), kind}

    count = fn hurry?, kind -> Enum.count(kinds, &(&1 == {hurry?, kind})) end
    assert count.(true, :prepared) >= 9
    assert count.(true, :fresh) <= 3
    assert count.(false, :fresh) > count.(false, :prepared)

    # What is at home is used also when there is little time.
    meals = week(c, %{"fr-broccoli" => 600, "tofu-affumicato" => 360, "sedanini" => 500})
    assert Enum.any?(meals, fn {_, items} -> is_map_key(items, "fr-broccoli") end)
  end

  test "lunches and dinners hardly ever repeat in a week, and never on the same day", c do
    meals =
      Map.new(hd(c.empty_weeks), fn {key, items} -> {key, items |> Map.keys() |> Enum.sort()} end)

    days = for day <- 0..6, do: {meals["#{day}-lunch"], meals["#{day}-dinner"]}
    for {lunch, dinner} <- days, do: assert(lunch != dinner)

    mains = Enum.flat_map(days, &Tuple.to_list/1)
    assert Enum.all?(mains)
    assert mains |> Enum.uniq() |> length() >= 11
  end

  test "a week is varied also without the written recipes", c do
    {:ok, body} = Kitchen.generate(Kitchen.initial(), @week, c.foods, %{}, :all, @today)

    for {slot, least} <- [{"breakfast", 2}, {"lunch", 5}, {"dinner", 5}] do
      ids = for i <- 0..6, do: Kitchen.meals(body, @week)["#{i}-#{slot}"]["id"]
      assert ids |> Enum.uniq() |> length() >= least
    end
  end
end
