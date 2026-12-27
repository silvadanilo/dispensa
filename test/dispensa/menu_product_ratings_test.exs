defmodule Dispensa.MenuProductRatingsTest do
  @moduledoc "Weekly product-rating rules, shop selection, and portions."
  use ExUnit.Case, async: true
  import Dispensa.MenuFixtures
  alias Dispensa.{Kitchen, Menu}

  @today ~D[2027-01-11]

  setup_all do: context()

  test "two favourite products can take turns according to last week's meals", c do
    # Exercise the production search budget. The shortened test search
    # can stop before it resolves the competition between favourite meals.
    Dispensa.TestOptions.put(Dispensa.Menu, [])

    cutlet = "cotolette-vemondo"
    seitan = "off-8012666072514"
    body = put_in(c.body, ["ratings"], %{cutlet => 5, seitan => 5})

    for {last, next} <- [{cutlet, seitan}, {seitan, cutlet}] do
      meal = %{"id" => "previous", "items" => %{last => 100}}
      previous = %{"meals" => %{"0-lunch" => meal}}
      voted = body |> put_in(["weeks", "2027-01-04"], previous) |> empty(2)
      week = compose(c, voted)
      assert next in products(dishes(c, week))
      assert week["weeks"]["2027-01-04"] == previous
      assert compose(c, voted) == week
    end
  end

  test "a product vote cannot override the plan, strict shops or a whole serving", c do
    c = curated(c)
    id = "cotolette-vemondo"
    voted = c.body |> put_in(["ratings", id], 5) |> empty(1)
    strict = put_in(voted, ["stores", "strict"], true)
    avoided = put_in(voted, ["plan", "avoid"], ["glutine"])
    cleared = Kitchen.rating(voted, "ratings", id, 0, c.recipes, @today)
    assert compose(c, cleared) == compose(c, empty(c.body, 1))

    for body <- [strict, put_in(strict, ["stock", id], 50), avoided] do
      refute id in products(dishes(c, compose(c, body)))
    end

    # One cutlet already at home can be served without shopping at Lidl.
    stocked = put_in(strict, ["stock", id], 100)
    week = compose(c, stocked)
    assert for({_, _, items} <- dishes(c, week), q = items[id], do: q) == [100]
    assert week["stock"] == stocked["stock"]
    refute id in products(dishes(c, compose(c, put_in(stocked, ["ratings", id], 1))))
  end

  test "a favourite from an excluded shop can only use the stock left for the week", c do
    id = "cotolette-vemondo"
    greens = "tg-bonduelle-ratatouille"
    foods = Map.take(c.foods, [id, greens])
    dinner = {0, "dinner"}
    lunch = {1, "lunch"}
    later = {2, "lunch"}

    # No other protein can hide a missing portion. One double dinner needs
    # two cutlets, both still good the following day.
    opts = %{
      stores: %{"preferred" => ["Tigros"], "strict" => true},
      ratings: %{id => 5, greens => 5},
      requested: [dinner, lunch, later],
      mirror: %{dinner => lunch},
      stock: %{id => 200},
      month: 1
    }

    assert %{meals: meals} = Menu.plan(foods, [], opts)
    assert map_size(meals) == 2
    assert meals[dinner].items[id] == 100
    assert meals[lunch] == meals[dinner]

    expired = Map.put(opts, :expiries, %{id => 0})
    assert Menu.plan(foods, [], expired).meals == %{}

    saved = %{"id" => "saved", "slots" => [], "items" => %{id => 100}}
    fixed = Map.put(opts, :locks, %{later => "saved"})
    assert Map.keys(Menu.plan(foods, [saved], fixed).meals) == [later]
    eaten = Map.put(fixed, :consumed_keys, [later])
    assert map_size(Menu.plan(foods, [saved], eaten).meals) == 3

    single = %{fixed | requested: [dinner], mirror: %{}}
    assert [%{meals: choice}] = Menu.choices(foods, [saved], single, 1)
    assert choice[dinner].items[id] == 100
    assert Menu.choices(foods, [saved], put_in(single, [:stock, id], 100), 1) == []
  end
end
