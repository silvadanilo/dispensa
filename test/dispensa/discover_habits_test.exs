defmodule Dispensa.DiscoverHabitsTest do
  @moduledoc "Discovery intentions and explanations anchored in what someone has eaten or voted."
  use ExUnit.Case, async: true
  import Dispensa.DiscoverFixtures
  alias Dispensa.{Discover, Habits, Kitchen, Tools}

  @today ~D[2027-01-13]
  setup_all do
    c = context()
    known = Map.merge(c.recipes, c.liked["recipes"])
    used = for {_, recipe} <- known, {id, _} <- recipe["items"], into: MapSet.new(), do: id

    foods = Map.reject(c.foods, fn {id, food} -> food["archive"] == true and id not in used end)
    Map.put(c, :reviewed_foods, foods)
  end

  describe "what a person already likes" do
    defp votes(c, id, vote), do: put_in(c.empty, ["recipe_ratings", id], vote)
    defp ids(dishes), do: for(d <- dishes, do: d.recipe["id"])

    test "a voted dish never served is itself, and not a variant or a surprise", c do
      # Its foods are in no menu and not at home.
      for {id, slot} <- [{"mousse", "snack"}, {"budino-chia", "breakfast"}, {"piadina", "lunch"}],
          recipe = c.recipes[id],
          vote <- [4, 5] do
        body = c |> votes(id, vote) |> Tools.put("frullatore", true)
        slot = if slot in recipe["slots"], do: slot, else: hd(recipe["slots"])
        habits = Habits.build(body, c.recipes, c.foods, slot, @today)
        [liked] = habits.liked
        traits = Habits.traits(recipe, recipe["items"], c.foods, slot)
        assert Habits.compare(traits, liked.traits, habits.seen).steps == 0

        for intent <- [:new, :surprise],
            {:ok, %{dishes: dishes}} <- [find(c, body, intent, slot: slot, home: false)],
            do: refute(id in ids(dishes))

        # Its foods are known, and still in no menu.
        assert habits.menus == MapSet.new()
        refute Enum.empty?(habits.seen)
      end
    end

    test "one breakfast is enough to discover another", c do
      for id <- ["off", "porridge-pera", "mini-cake"], recipe = c.recipes[id] do
        assert dishes(c, votes(c, recipe["id"], 5), :new, slot: "breakfast") != []
      end

      reviewed = %{c | foods: c.reviewed_foods}

      for {id, %{"slots" => ["breakfast"]}} <- Enum.take(Enum.sort(c.recipes), 12) do
        assert [_ | _] = dishes(reviewed, votes(c, id, 5), :new, slot: "breakfast"), id
      end
    end

    test "what is only at home or voted was not in a menu", c do
      body = %{c.empty | "stock" => %{"tg-alpro-soia-fermentata-bianca" => 500}}
      for dish <- dishes(c, body, :safe), do: refute(dish.why =~ "Già nei tuoi menù")
    end

    # Many searches, on a machine that runs other tests too.
    @tag timeout: 180_000
    test "every reason is a fact, in words that agree with any food", c do
      # Keep the whole catalogue for one history. The other scenarios test
      # the wording, with reviewed staples and the products in their recipes.
      foods =
        Map.reject(c.foods, fn {id, food} ->
          food["archive"] == true and food["discovered"] == true and
            not is_map_key(c.reviewed_foods, id)
        end)

      kitchens = [
        {c.empty, %{c | foods: foods}},
        {c.liked, c},
        {votes(c, "mousse", 4), %{c | foods: foods}}
      ]

      for {body, c} <- kitchens, slot <- Kitchen.slots() do
        habits = Habits.build(body, c.recipes, c.foods, slot, @today)

        dishes =
          for intent <- Discover.intents(),
              {:ok, %{dishes: dishes}} <- [find(c, body, intent, slot: slot, reuse: false)],
              dish <- dishes,
              do: dish

        assert dishes != [], slot

        for %{why: why} = dish <- dishes do
          refute why =~
                   ~r/c’è|preparat(?!o per pancake)|questo è|la base è| in un[ao]? (?!minuto)|  /,
                 why

          assert why =~ ~r/\A\p{Lu}.*\.\z/u, why
          traits = Habits.traits(dish.recipe, items(dish), c.foods, slot)
          mine = MapSet.put(traits.beside, traits.core)

          for [_, food] <- Regex.scan(~r/(?:invece di|, senza) ([^.]+)\./u, why),
              do: refute(food in mine, "#{dish.recipe["name"]}: #{why}")

          for [_, food] <- Regex.scan(~r/anche qui ritrovi ([^.,]+)[.,]/u, why),
              do: assert(food in mine, "#{dish.recipe["name"]}: #{why}")

          for [_, food] <- Regex.scan(~r/Già nei tuoi menù degli ultimi mesi: ([^.]+)\./u, why),
              do: assert(food in habits.menus, why)
        end
      end
    end

    test "a pancake is not a porridge, and scrambled tofu is nothing to spread", c do
      form = &Habits.traits(%{"id" => "x", "name" => &1}, &2, c.foods, "breakfast").form
      oats = %{"avena" => 50, "banana" => 100}
      assert form.("Pancake di avena", oats) != form.("Porridge con banana", oats)
      bread = %{"pane" => 80, "tofu" => 100}
      assert form.("Tofu strapazzato con pane", bread) != form.("Pane con hummus", bread)
    end
  end
end
