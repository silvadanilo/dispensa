defmodule Dispensa.CookingTrialTest do
  use ExUnit.Case, async: true
  alias Dispensa.{CookingTrial, Kitchen}

  @week "2026-12-21"
  @key "0-snack"
  @values %{
    "active" => "6",
    "cook" => "14",
    "total" => "18",
    "yield_g" => "102",
    "texture" => "right"
  }

  setup do
    input = Map.put(Kitchen.initial(), "stock", %{"avena" => 40, "banana" => 80})

    {:ok, offer, draft} =
      Kitchen.stock_meal(
        input,
        @week,
        Kitchen.catalog("catalog"),
        %{},
        {{0, "snack"}, "cook", []},
        ~D[2026-12-21]
      )

    logged = Kitchen.toggle_done(draft, @week, @key, draft["recipes"])
    %{logged: logged, draft: draft, id: offer.recipe["id"], items: offer.items}
  end

  test "only the logged dynamic serving accepts observations, without changing any other data",
       c do
    assert {:error, _} = CookingTrial.save(c.draft, @week, @key, c.id, @values)
    assert {:error, _} = CookingTrial.save(c.logged, @week, @key, "bogus", @values)
    assert {:error, _} = CookingTrial.save(c.logged, @week, "1-snack", c.id, @values)

    assert {:error, _} =
             CookingTrial.save(Map.put(c.logged, "recipes", %{}), @week, @key, c.id, @values)

    {:ok, saved} =
      CookingTrial.save(c.logged, @week, @key, c.id, Map.put(@values, "notes", "unused"))

    trial = %{"active" => 6, "total" => 18, "cook" => 14, "yield_g" => 102, "texture" => "right"}
    assert saved == put_in(c.logged, ["weeks", @week, "meals", @key, "trial"], trial)
    assert {:ok, ^saved} = CookingTrial.save(saved, @week, @key, c.id, @values)
    assert CookingTrial.save(saved, @week, @key, c.id, :delete) == {:ok, c.logged}
    assert Kitchen.toggle_done(saved, @week, @key, saved["recipes"]) == c.draft

    assert CookingTrial.previous(saved, c.id, c.items, ~D[2026-12-22]) == %{
             date: ~D[2026-12-21],
             trial: trial
           }

    refute CookingTrial.previous(saved, c.id, c.items, ~D[2026-12-21])
    refute CookingTrial.previous(saved, c.id, Map.put(c.items, "banana", 79), ~D[2026-12-22])
    refute CookingTrial.previous(saved, "other", c.items, ~D[2026-12-22])
    assert {:ok, next} = Kitchen.generate(saved, @week, Kitchen.catalog("catalog"), %{})
    assert Kitchen.meals(next, @week)[@key]["trial"] == trial
  end

  test "partial observations are allowed, overlapping work never implies a fake total", c do
    save = fn input -> CookingTrial.save(c.logged, @week, @key, c.id, input) end

    for bad <- [
          nil,
          "invalid",
          %{},
          %{"texture" => "bad"},
          %{"active" => "5.0"},
          %{"cook" => []},
          %{"active" => "5\n"},
          %{"yield_g" => "10001"},
          %{"total" => "0"},
          %{"total" => "1441"},
          %{"active" => "6", "total" => "5"},
          %{"cook" => "6", "total" => "5"}
        ] do
      assert {:error, _} = save.(bad), inspect(bad)
    end

    {:ok, saved} = save.(%{"cook" => "12", "active" => "", "total" => "", "texture" => ""})
    assert Kitchen.meals(saved, @week)[@key]["trial"] == %{"cook" => 12}
  end
end
