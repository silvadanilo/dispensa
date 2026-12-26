defmodule Dispensa.RulesSearchTest do
  use ExUnit.Case, async: true
  import Dispensa.RulesFixtures

  alias Dispensa.{Bands, Discover, Ideas, Invention, Kitchen, Offers, Pieces, Planner, Rules}

  @today ~D[2027-01-11]
  @week "2027-01-11"

  setup_all do: menu_context()
  setup do: Ecto.Adapters.SQL.Sandbox.checkout(Dispensa.Repo)

  describe "the searches" do
    test "the other dishes of a meal weigh the soft tastes and leave out the hard ones", ctx do
      %{foods: foods, recipes: recipes} = ctx

      find =
        &Kitchen.ideas(&1, @week, "2-dinner", foods, recipes, @today, count: 40, minutes: :any)

      place = fn body, list ->
        rules = body |> rule("tofu", "never") |> Rules.active(@today)

        Enum.find_index(
          list,
          &match?({:out, _}, Rules.verdict(rules, &1.recipe, items(&1), "dinner", foods))
        )
      end

      plain = find.(ctx.menu)
      assert is_integer(place.(ctx.menu, plain))

      # Still there for who wants it that evening.
      less = find.(rule(ctx.menu, "tofu", "less"))
      assert place.(ctx.menu, less) >= place.(ctx.menu, plain)
      assert place.(ctx.menu, find.(rule(ctx.menu, "tofu", "never"))) == nil
    end

    test "the offers, the words and the saved dishes follow", %{
      foods: foods,
      recipes: recipes,
      menu: menu
    } do
      date = ~D[2027-01-13]
      ask = %{home: false, with: [], query: "tofu"}
      body = rule(menu, "tofu", "never", %{"slot" => "dinner"})
      dish = Map.values(recipes) |> Enum.find(&(&1["id"] == "riso-spinaci"))
      {:ok, body} = Invention.save_recipe(body, dish, nil, @today)

      offers = Offers.find(body, date, "dinner", foods, recipes, @today, ask)
      rules = Rules.active(body, date)

      for {_, list} <- offers,
          dish <- list,
          do:
            assert({:ok, _, _} = Rules.verdict(rules, dish.recipe, items(dish), "dinner", foods))

      body = rule(body, "tempeh", "never", %{"slot" => "dinner"})
      assert Offers.barred(body, foods, "tempeh", {date, "dinner"}) == :never
      assert Offers.barred(body, foods, "tempeh", {date, "lunch"}) == nil
      lunch = Offers.find(body, date, "lunch", foods, recipes, @today, ask)
      assert Enum.any?(lunch.saved, &(&1.recipe["id"] == "riso-spinaci"))
    end

    test "a proposal is checked again when it is chosen", %{
      foods: foods,
      recipes: recipes,
      menu: menu
    } do
      date = ~D[2027-01-13]
      catalog = %{foods: foods, recipes: recipes, today: @today}

      {:ok, %{dishes: dishes}} =
        Discover.find(menu, date, "dinner", foods, recipes, @today, :new, reuse: false)

      dish = Map.put(hd(dishes), :version, 1)
      choose = &Discover.choose(%{body: &1, version: 1}, dish, {date, "dinner"}, catalog)
      assert {:ok, _} = choose.(menu)

      topic = hd(Rules.topics(dish.recipe, items(dish), foods))
      body = rule(menu, topic["about"], "never", %{"slot" => "dinner"})
      assert {:error, {:taste, _}} = choose.(body)
      assert {:ok, _} = choose.(rule(menu, topic["about"], "less"))
    end

    test "what makes curious comes before in «Fammi scoprire»", ctx do
      %{curated: foods, recipes: recipes} = ctx

      find =
        &Discover.find(&1, ~D[2027-01-13], "dinner", foods, recipes, @today, :new,
          count: 40,
          reuse: false
        )

      place = fn {:ok, %{dishes: dishes}} ->
        Enum.find_index(dishes, fn dish ->
          Enum.any?(items(dish), fn {id, _} ->
            "falafel" in Rules.kinds(Bands.info(foods[id]), foods[id])
          end)
        end)
      end

      before = place.(find.(ctx.menu))
      curious = place.(find.(rule(ctx.menu, "falafel", "curious")))
      assert is_integer(curious)
      assert before == nil or curious <= before
    end

    test "the arrows skip what is excluded at that meal", %{foods: foods, menu: menu} do
      items = %{"tempeh" => 150, "funghi" => 150, "riso" => 70}
      body = rule(menu, "tofu", "never", %{"slot" => "dinner"})

      tofu? = fn place ->
        %{body: body, foods: foods, month: 1, limit: 40, place: place}
        |> Pieces.alternatives(items, "tempeh")
        |> Enum.any?(&("tofu" in Rules.kinds(&1.info, &1.food)))
      end

      refute tofu?.({@today, "dinner"})
      assert tofu?.({@today, "lunch"})
    end

    test "another brand in an idea is judged by the steps of the idea", %{
      foods: foods,
      menu: menu
    } do
      {ideas, _} = Ideas.candidates(menu, foods, %{month: 1})

      {_, wrap} =
        Enum.find(ideas, fn {_, r} -> r["template"] == "idea-piadina-tofu-affumicato-hummus" end)

      old = Enum.find(Map.keys(wrap["items"]), &(foods[&1]["name"] =~ ~r/tofu affumicato/i))
      brands = Ideas.alternatives(wrap, wrap["items"], old, menu, foods, %{month: 1})
      assert brands != []

      ids = fn form, recipe ->
        %{
          body: rule(menu, "tofu", "never", %{"form" => form}),
          foods: foods,
          month: 1,
          place: {@today, "dinner"},
          recipe: recipe
        }
        |> Pieces.choices(wrap["items"], old, [old | brands])
        |> Enum.filter(&(&1 in brands))
      end

      # The wrap has it in slices, a plate put together here has it diced.
      assert ids.("cubetti", wrap) == brands
      assert ids.("fette", wrap) == []
      assert ids.("cubetti", nil) == []
    end

    test "the arrows do not make a refused dish again", %{foods: foods, menu: menu} do
      items = %{"tempeh" => 150, "funghi" => 150, "riso" => 70}
      to = &%{body: &1, foods: foods, month: 1, limit: 40, place: {@today, "dinner"}}
      ids = &for(o <- Pieces.alternatives(to.(&1), items, "tempeh"), do: o.id)
      [first | _] = plain = ids.(menu)

      dish = %{
        "name" => "Quel piatto",
        "foods" => [first, "funghi", "riso"],
        "slot" => "dinner"
      }

      refused = rule(menu, "dish:quello", "pause", Map.put(dish, "days", 14))
      assert first not in ids.(refused)
      assert plain -- ids.(refused) == [first]
      assert first in ids.(rule(menu, "dish:quello", "less", dish))

      # «Mai più» about a dish at every meal is its vote.
      voted = fn vote, slots ->
        recipe = %{
          "id" => "quello",
          "slots" => slots,
          "items" => Map.new(dish["foods"], &{&1, 9})
        }

        menu
        |> put_in(["recipes", "quello"], recipe)
        |> put_in(["recipe_ratings", "quello"], vote)
      end

      assert plain -- ids.(voted.(1, ["lunch", "dinner"])) == [first]
      assert first in ids.(voted.(2, ["lunch", "dinner"]))
      assert first in ids.(voted.(1, ["snack"]))
    end

    test "the pantry search puts last what is wanted less often", %{foods: foods, menu: menu} do
      dishes =
        for {id, food} <- [{"uno", "riso"}, {"due", "sedanini"}] do
          %{
            "id" => id,
            "name" => id,
            "slots" => ["dinner"],
            "mode" => "cook",
            "total" => 20,
            "items" => %{"tofu-affumicato" => 150, food => 80},
            "steps" => ["Cuoci."]
          }
        end

      search = fn body ->
        Planner.portion_plan(foods, dishes, %{
          requested: [{2, "dinner"}],
          stock_only: true,
          stock: %{"tofu-affumicato" => 400, "riso" => 400, "sedanini" => 400},
          tastes: Rules.active(body, @today)
        })[{2, "dinner"}].id
      end

      for {id, food} <- [{"due", "riso"}, {"uno", "sedanini"}] do
        about = hd(Rules.kinds(Bands.info(foods[food]), foods[food]))
        assert search.(rule(menu, about, "less")) == id
      end
    end

    test "the pantry search finds no excluded dish", %{foods: foods, recipes: recipes, menu: menu} do
      body =
        Map.put(menu, "stock", %{
          "tofu-affumicato" => 360,
          "riso" => 500,
          "funghi" => 450,
          "olio" => 500
        })

      search = &Kitchen.stock_meal(&1, @week, foods, recipes, {{2, "dinner"}, "any", []}, @today)
      assert {:ok, offer, _} = search.(body)
      assert is_map_key(offer.items, "tofu-affumicato")

      case search.(rule(body, "tofu", "never")) do
        {:ok, offer, _} -> refute is_map_key(offer.items, "tofu-affumicato")
        {:error, reason} -> assert reason == :unavailable
      end
    end

    test "a dish of the person is refused with its reason", %{foods: foods, menu: menu} do
      dish = %{
        "id" => "inv",
        "items" => %{"tofu-affumicato" => 180},
        "steps" => ["Taglia il tofu a cubetti."]
      }

      kitchen = %{foods: foods, stock: %{}, home: false, date: @today, slot: "dinner"}
      body = rule(menu, "tofu", "never", %{"form" => "cubetti"})

      assert {:taste, %{"form" => "cubetti"}} =
               Invention.obstacle(dish, Map.put(kitchen, :body, body))

      assert Invention.obstacle(dish, Map.put(kitchen, :body, menu)) == nil
    end
  end
end
